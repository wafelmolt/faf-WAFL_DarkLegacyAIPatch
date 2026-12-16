--------------------------------------------------------------------------------
-- DarkLegacyAI Coop Patch - ACU order state graph + order trace
-- Hook of /mods/DarkLegacyAI/lua/AI/M28Orders.lua.
--
-- Why: ACUs of M28/DLAI AIs alternate between contradictory orders every ~2 s
-- (games 28248271, 28248547, 28250254; also with AIs LLM Commander does not
-- pilot): kite (ACUKit) vs approach (ACUAM), a different target zone (ACMLZ*) each
-- cycle, reclaim (M28Engineer ReclLZSeg) vs zone move, flee (Run*) vs attack.
-- The ACU never commits to a task.
--
-- What: every IssueTracked* order given to a COMMAND unit is classified by its
-- description and passed through a small state graph kept in oUnit.WAFL_ACUState.
-- A transition the graph forbids is DROPPED (the order in progress continues).
-- Transitions follow EVENTS, not timers:
--   * threat near / gone (armed enemies within a radius of the ACU)
--   * order queue empty (the current task is complete)
--   * distance hysteresis between kite and approach
-- Diagram: docs/acu-state-graph.puml. Diagnostic: every attempt and drop goes to
-- oUnit.WAFL_OrderLog ("<kind>:<desc>@file:line", "DROP:" prefix when dropped),
-- read and cleared by LLM Commander in its acu_cmd trace.
-- Switches: DLAIPatchCfg.AcuOrderTrace (trace), DLAIPatchCfg.AcuStateGraph (filter).
--
-- Cost: this runs for EVERY order of EVERY unit (hundreds of engineers). The hot path
-- for a non-ACU unit is one table read on its UnitId (cached per blueprint), no
-- allocation, no engine call. Only the 4 ACUs pay for the graph; their engine queries
-- (threat, order queue) run at most once per ACU and game second.
--------------------------------------------------------------------------------
do
    local DP_Cfg = import('/mods/DarkLegacyAI/lua/M28Config.lua').DLAIPatchCfg or {}
    local DP_UnitInfo = import('/mods/DarkLegacyAI/lua/AI/M28UnitInfo.lua')
    if DP_Cfg.AcuOrderTrace or DP_Cfg.AcuStateGraph then
        local ORDER_LOG_MAX = 8
        local tAcuCat = categories.COMMAND
        local tIsAcu = {}   -- UnitId -> true / false, filled on first sight of a blueprint

        ----------------------------------------------------------------------
        -- classes: order description -> state class (cached per kind and description)
        ----------------------------------------------------------------------
        local tExact = {
            ACUAM = 'ATK', ACUAtcM = 'ATK', ACUAtM = 'ATK', ACUAtcNM = 'ATK', ACUAT = 'ATK', ACUBl = 'ATK',
            ACUAShlM = 'ATK', ACUAShlA = 'ATK', ACUMacu = 'ATK', EarlyEnBlM = 'ATK', RebuildEnM = 'ATK',
            ACUKit = 'KITE',
            CURun = 'RUN', CCRun = 'RUN', CUExRun = 'RUN', ACUIgnMRetr = 'RUN', RetrSh = 'RUN', RetrCSh = 'RUN',
            ACUTelSh = 'RUN', ACUCampFacR = 'RUN',
            MoveToNBL = 'TRAVEL', FindValidLoc = 'TRAVEL',
            ReclLZSeg = 'ECO', ACUAsPwr = 'ECO',
            ACUComplB = 'WORK', M2NH = 'WORK', M2H = 'WORK', W4C = 'WORK',
        }
        local tKindClass = { OC = 'OC', Build = 'WORK', MoveBuild = 'WORK', Upgrade = 'WORK', Enh = 'WORK' }
        local tClassCache = {}   -- [kind][desc] -> class

        local function Classify(sKind, sDesc)
            local c = tKindClass[sKind]
            if c then return c end
            if not sDesc then return 'OTHER' end
            local tK = tClassCache[sKind]
            if not tK then tK = {} tClassCache[sKind] = tK end
            c = tK[sDesc]
            if c then return c end
            c = tExact[sDesc]
            if not c then
                local s3 = string.sub(sDesc, 1, 3)
                if s3 == 'Run' then c = 'RUN'
                elseif s3 == 'ACM' or string.sub(sDesc, 1, 8) == 'MoveToWZ' then c = 'TRAVEL'
                else c = 'OTHER' end
            end
            tK[sDesc] = c
            return c
        end

        ----------------------------------------------------------------------
        -- the graph. st = per-ACU state table. Events are plain arguments (no table, no closure):
        --   bThreat  armed enemies near the ACU      bEmpty  the ACU has no order left
        --   px, pz   the ACU position                tx, tz  the target position of the order (or nil)
        -- Returns true to let the order through, false to drop it.
        ----------------------------------------------------------------------
        local function Decide(st, cls, sDesc, tx, tz, px, pz, bThreat, bEmpty, fMargin)
            local s = st.s
            -- events: leave combat when the threat is gone, leave a task when it is complete
            if not bThreat and (s == 'ATK' or s == 'KITE' or s == 'RUN' or s == 'OC') then
                s = 'IDLE' st.dIn, st.dIn2, st.tx = nil, nil, nil
            end
            -- an OC leaves the state once its queue is empty, but not in the second it was issued (the event may predate it)
            if bEmpty and (s == 'ECO' or s == 'TRAVEL' or s == 'WORK' or s == 'RUN' or (s == 'OC' and st.evT ~= st.ocT)) then s = 'IDLE' end
            if s == 'IDLE' then st.zone = nil end
            st.s = s

            if cls == 'OTHER' then return true end
            -- OC is a state: kite / approach / zone / eco orders issued by M28 in the same cycle must not replace the shot
            -- RUN wins: an OC issued after the flee order in the same cycle clears the queue and cancels the retreat
            -- (game 28266701: Run + OC every 2 s, 2 ACU dead at full HP-to-0 in ~6 s)
            if cls == 'OC' then
                if s == 'RUN' then return false end
                st.s = 'OC' st.ocT = st.evT
                return true
            end
            if cls == 'RUN' then st.s = 'RUN' st.zone = nil return true end
            if cls == 'KITE' then
                if s == 'RUN' or s == 'OC' then return false end
                -- distance to the last attack target, squared (no sqrt on the hot path)
                local d2 = st.tx and ((px - st.tx) * (px - st.tx) + (pz - st.tz) * (pz - st.tz))
                -- from ATK: only once as close to the last target as when we last kited
                if s == 'ATK' and st.dIn2 and d2 and d2 > st.dIn2 then return false end
                if s ~= 'KITE' then st.dIn2, st.dIn = d2, d2 and math.sqrt(d2) or nil end
                st.s = 'KITE'
                return true
            end
            if cls == 'ATK' then
                if s == 'RUN' or s == 'OC' then return false end
                if s == 'KITE' and st.dIn and tx then
                    local fLim = st.dIn + fMargin
                    if (px - tx) * (px - tx) + (pz - tz) * (pz - tz) <= fLim * fLim then return false end
                end
                st.s = 'ATK'
                if tx then st.tx, st.tz = tx, tz end
                return true
            end
            if cls == 'TRAVEL' then
                if s == 'ECO' or s == 'RUN' or s == 'OC' then return false end
                if s == 'TRAVEL' and st.zone and st.zone ~= sDesc then return false end
                st.s = 'TRAVEL' st.zone = sDesc
                return true
            end
            if cls == 'ECO' then
                if s == 'ATK' or s == 'KITE' or s == 'RUN' or s == 'TRAVEL' or s == 'OC' then return false end
                st.s = 'ECO'
                return true
            end
            -- WORK: always allowed (M28 builds / upgrades have their own safety logic)
            st.s = 'WORK'
            return true
        end

        ----------------------------------------------------------------------
        -- engine events, refreshed at most once per ACU and game second
        ----------------------------------------------------------------------
        local tThreatCat = categories.DIRECTFIRE + categories.INDIRECTFIRE + categories.EXPERIMENTAL

        local function RefreshEvents(oUnit, st, iNow)
            local p = oUnit:GetPosition()
            local fR = 30 + (oUnit[DP_UnitInfo.refiDFRange] or 30)
            st.evThreat = (oUnit:GetAIBrain():GetNumUnitsAroundPoint(tThreatCat, p, fR, 'Enemy') or 0) > 0
            local q = oUnit:GetCommandQueue()
            st.evEmpty = (q == nil) or table.getn(q) == 0
            st.evT = iNow
        end

        local function Log(oUnit, sTag)
            local tLog = oUnit.WAFL_OrderLog
            if not tLog then tLog = {} oUnit.WAFL_OrderLog = tLog end
            local iN = table.getn(tLog)
            local tLast = tLog[iN]
            if tLast and tLast.tag == sTag then
                tLast.n = tLast.n + 1
            else
                table.insert(tLog, { tag = sTag, n = 1, t = math.floor(GetGameTimeSeconds()) })
                if iN + 1 > ORDER_LOG_MAX then table.remove(tLog, 1) end
            end
        end

        -- True when a move from (px, pz) to (tx, tz) takes the ACU farther from a valid refuge than it already is
        -- and ends more than `leash` away from it. Pure function (tools/test_acu_refuge.lua).
        function WAFLAcuLeashDrop(tRef, iNow, px, pz, tx, tz, leash)
            if not (tRef and tRef[4] and iNow < tRef[4]) then return false end
            local dNow = math.sqrt((px - tRef[1]) * (px - tRef[1]) + (pz - tRef[2]) * (pz - tRef[2]))
            local dTgt = math.sqrt((tx - tRef[1]) * (tx - tRef[1]) + (tz - tRef[2]) * (tz - tRef[2]))
            return dTgt > dNow and dTgt > leash
        end

        -- graph decision + trace for one ACU order; pcall'd by Gate (an error must never block an order)
        local function Run(oUnit, sKind, sDesc, pos, t, sSrc)
            local bAllow = true
            if DP_Cfg.AcuStateGraph then
                local st = oUnit.WAFL_ACUState
                if not st then st = { s = 'IDLE' } oUnit.WAFL_ACUState = st end
                local iNow = math.floor(GetGameTimeSeconds())
                if st.evT ~= iNow then RefreshEvents(oUnit, st, iNow) end
                local cls = Classify(sKind, sDesc)
                -- the position is only read where a distance is compared (kite / approach)
                local px, pz, tx, tz
                if cls == 'KITE' or cls == 'ATK' then
                    local p = oUnit:GetPosition()
                    px, pz = p[1], p[3]
                    if pos then tx, tz = pos[1], pos[3] end
                end
                bAllow = Decide(st, cls, sDesc, tx, tz, px, pz, st.evThreat, st.evEmpty, DP_Cfg.AcuKiteMargin or 12)
                -- leash: while LLM Commander holds a refuge for this ACU (it is besieged), the only reasons to move
                -- away are attack, kite, flee and OC; navigation, work and eco moves that take it farther from the
                -- refuge are dropped (no roaming while it is in danger)
                if bAllow and pos and (cls == 'TRAVEL' or cls == 'WORK' or cls == 'ECO') and DP_Cfg.AcuRefuge then
                    local tRef = oUnit:GetAIBrain().WAFL_Refuge
                    if tRef then
                        local p = oUnit:GetPosition()
                        if WAFLAcuLeashDrop(tRef, GetGameTimeSeconds(), p[1], p[3], pos[1], pos[3], DP_Cfg.AcuLeash or 60) then
                            bAllow = false
                        end
                    end
                end
            end
            if DP_Cfg.AcuOrderTrace then
                local sWhere = (t and (string.gsub(sSrc, '^.*[/\\]', '') .. ':' .. tostring(t.currentline or 0))) or '?'
                Log(oUnit, (bAllow and '' or 'DROP:') .. sKind .. ':' .. tostring(sDesc or '-') .. '@' .. sWhere)
            end
            return bAllow
        end

        -- Called only for ACUs and for blueprints not seen yet. Returns true to let the order through.
        -- Level 1 = Gate, 2 = the wrapper, 3 = the M28 caller.
        local function Gate(oUnit, sKind, sDesc, pos)
            local sId = oUnit and oUnit.UnitId
            if sId then
                local b = tIsAcu[sId]
                if b == nil then
                    b = EntityCategoryContains(tAcuCat, sId) and true or false
                    tIsAcu[sId] = b
                end
                if not b then return true end
            else
                return true
            end
            if oUnit.Dead then return true end
            -- the M28 caller (level 3) is only looked up for the trace; the one nested IssueTracked call in
            -- M28Orders (TransportLoad -> Move) never concerns an ACU
            local t, sSrc = nil, '?'
            if DP_Cfg.AcuOrderTrace and debug and debug.getinfo then
                t = debug.getinfo(3, 'Sl')
                -- a caller that did `return IssueTracked...()` is a tail call: take the level above
                if t and t.short_src == '(tail call)' then t = debug.getinfo(4, 'Sl') end
                sSrc = t and tostring(t.short_src or '?') or '?'
            end
            local bOk, bAllow = pcall(Run, oUnit, sKind, sDesc, pos, t, sSrc)
            if not bOk then return true end
            return bAllow
        end

        -- Lua 5.0: no select and no unpack(list, i, j), so fixed parameter lists, exactly the arity of each wrapped function.
        -- Hot path: `tIsAcu[id] ~= false` is one table read; Gate runs only for ACUs and unseen blueprints.
        local fMove, fAgg, fAtkMove, fAtk, fOC = IssueTrackedMove, IssueTrackedAggressiveMove, IssueTrackedAttackMove, IssueTrackedAttack, IssueTrackedOvercharge
        local fGuard, fRepair, fReclaim, fBuild, fMoveBuild = IssueTrackedGuard, IssueTrackedRepair, IssueTrackedReclaim, IssueTrackedBuild, IssueTrackedMoveAndBuild
        local fUpg, fEnh = IssueTrackedUpgrade, IssueTrackedEnhancement

        -- position orders pass b (target position) so the kite/approach hysteresis can measure it
        -- LLM Commander refuge (brain.WAFL_Refuge = { x, z, safety, untilS }, posed by the bridge): a flee order
        -- (description starting with 'Run') of an ACU goes there instead of M28's closest friendly base.
        -- Pure function (tested off game, tools/test_acu_refuge.lua). Absent or expired: M28 unchanged.
        function WAFLAcuRefuge(tRef, iNow, sDesc)
            if tRef and tRef[4] and iNow < tRef[4] and string.sub(sDesc or '', 1, 3) == 'Run' then return tRef[1], tRef[2] end
        end
        local function RefugeTarget(a, e, b)
            if not DP_Cfg.AcuRefuge or tIsAcu[a and a.UnitId] ~= true then return b end
            local bOk, x, z = pcall(function()
                local oBrain = a:GetAIBrain()
                return WAFLAcuRefuge(oBrain and oBrain.WAFL_Refuge, GetGameTimeSeconds(), e)
            end)
            if bOk and x then return { x, GetTerrainHeight(x, z), z } end
            return b
        end
        if fMove then function IssueTrackedMove(a, b, c, d, e, f) if tIsAcu[a and a.UnitId] ~= false then b = RefugeTarget(a, e, b) if not Gate(a, 'Move', e, b) then return end end return fMove(a, b, c, d, e, f) end end
        if fAgg then function IssueTrackedAggressiveMove(a, b, c, d, e, f) if tIsAcu[a and a.UnitId] ~= false and not Gate(a, 'AggMove', e, b) then return end return fAgg(a, b, c, d, e, f) end end
        if fAtkMove then function IssueTrackedAttackMove(a, b, c, d, e, f) if tIsAcu[a and a.UnitId] ~= false and not Gate(a, 'AtkMove', e, b) then return end return fAtkMove(a, b, c, d, e, f) end end
        if fAtk then function IssueTrackedAttack(a, b, c, d, e) if tIsAcu[a and a.UnitId] ~= false and not Gate(a, 'Attack', d) then return end return fAtk(a, b, c, d, e) end end
        if fOC then function IssueTrackedOvercharge(a, b, c, d, e) if tIsAcu[a and a.UnitId] ~= false and not Gate(a, 'OC', d) then return end return fOC(a, b, c, d, e) end end
        if fGuard then function IssueTrackedGuard(a, b, c, d, e) if tIsAcu[a and a.UnitId] ~= false and not Gate(a, 'Guard', d) then return end return fGuard(a, b, c, d, e) end end
        if fRepair then function IssueTrackedRepair(a, b, c, d, e) if tIsAcu[a and a.UnitId] ~= false and not Gate(a, 'Repair', d) then return end return fRepair(a, b, c, d, e) end end
        if fReclaim then function IssueTrackedReclaim(a, b, c, d, e, f) if tIsAcu[a and a.UnitId] ~= false and not Gate(a, 'Reclaim', d) then return end return fReclaim(a, b, c, d, e, f) end end
        if fBuild then function IssueTrackedBuild(a, b, c, d, e, f) if tIsAcu[a and a.UnitId] ~= false and not Gate(a, 'Build', e) then return end return fBuild(a, b, c, d, e, f) end end
        if fMoveBuild then function IssueTrackedMoveAndBuild(a, b, c, d, e, f, g, h) if tIsAcu[a and a.UnitId] ~= false and not Gate(a, 'MoveBuild', g) then return end return fMoveBuild(a, b, c, d, e, f, g, h) end end
        if fUpg then function IssueTrackedUpgrade(a, b, c, d) if tIsAcu[a and a.UnitId] ~= false and not Gate(a, 'Upgrade', d) then return end return fUpg(a, b, c, d) end end
        if fEnh then function IssueTrackedEnhancement(a, b, c, d) if tIsAcu[a and a.UnitId] ~= false and not Gate(a, 'Enh', d) then return end return fEnh(a, b, c, d) end end

        LOG('[DLAIPatch] ACU order hook active: state graph ' .. tostring(DP_Cfg.AcuStateGraph or false)
            .. ', trace ' .. tostring(DP_Cfg.AcuOrderTrace or false))
    end
end
