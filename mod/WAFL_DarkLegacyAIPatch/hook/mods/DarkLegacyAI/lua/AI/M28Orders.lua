--------------------------------------------------------------------------------
-- DarkLegacyAI Coop Patch - ACU order trace (diagnostic only, no decision changed)
-- Hook of /mods/DarkLegacyAI/lua/AI/M28Orders.lua.
--
-- Why: ACUs of M28/DLAI AIs alternate between overcharge and "move to base"
-- orders every ~2 s (games 28248271 and 28248547, also with AIs that LLM
-- Commander does not pilot). The engine command queue does not say which M28
-- function issued an order. This hook wraps the IssueTracked* functions and, for
-- COMMAND units only, appends "<kind>:<desc>@<caller file:line>" to
-- oUnit.WAFL_OrderLog (last ORDER_LOG_MAX entries, consecutive duplicates
-- counted in .n). LLM Commander reads and clears it in its acu_cmd trace.
-- Entries are ATTEMPTS: M28 skips an order when it is already queued.
-- Switch: DLAIPatchCfg.AcuOrderTrace.
--------------------------------------------------------------------------------
do
    local DP_Cfg = import('/mods/DarkLegacyAI/lua/M28Config.lua').DLAIPatchCfg or {}
    if DP_Cfg.AcuOrderTrace then
        local ORDER_LOG_MAX = 8
        local tAcu = categories.COMMAND

        local function Note(oUnit, sKind, sDesc)
            -- level 1 = Note, 2 = the wrapper, 3 = the M28 caller (taken before pcall, which adds a C level)
            local t = nil
            if debug and debug.getinfo then t = debug.getinfo(3, 'Sl') end
            -- a caller that did `return IssueTracked...()` is a tail call: take the level above
            if t and t.short_src == '(tail call)' then t = debug.getinfo(4, 'Sl') end
            pcall(function()
                if not oUnit or oUnit.Dead or not EntityCategoryContains(tAcu, oUnit) then return end
                local sWhere = '?'
                if t then
                    local sSrc = tostring(t.short_src or '?')
                    -- nested call inside M28Orders itself: the outer wrapper already noted the real caller
                    if string.find(sSrc, 'M28Orders', 1, true) then return end
                    sWhere = string.gsub(sSrc, '^.*[/\\]', '') .. ':' .. tostring(t.currentline or 0)
                end
                local sTag = sKind .. ':' .. tostring(sDesc or '-') .. '@' .. sWhere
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
            end)
        end

        -- Lua 5.0: no select and no unpack(list, i, j), so fixed parameter lists (8 cover every wrapped function)
        local fMove, fAgg, fAtkMove, fAtk, fOC = IssueTrackedMove, IssueTrackedAggressiveMove, IssueTrackedAttackMove, IssueTrackedAttack, IssueTrackedOvercharge
        local fGuard, fRepair, fReclaim, fBuild, fMoveBuild = IssueTrackedGuard, IssueTrackedRepair, IssueTrackedReclaim, IssueTrackedBuild, IssueTrackedMoveAndBuild
        local fUpg, fEnh = IssueTrackedUpgrade, IssueTrackedEnhancement

        if fMove then function IssueTrackedMove(a, b, c, d, e, f, g, h) Note(a, 'Move', e) return fMove(a, b, c, d, e, f, g, h) end end
        if fAgg then function IssueTrackedAggressiveMove(a, b, c, d, e, f, g, h) Note(a, 'AggMove', e) return fAgg(a, b, c, d, e, f, g, h) end end
        if fAtkMove then function IssueTrackedAttackMove(a, b, c, d, e, f, g, h) Note(a, 'AtkMove', e) return fAtkMove(a, b, c, d, e, f, g, h) end end
        if fAtk then function IssueTrackedAttack(a, b, c, d, e, f, g, h) Note(a, 'Attack', d) return fAtk(a, b, c, d, e, f, g, h) end end
        if fOC then function IssueTrackedOvercharge(a, b, c, d, e, f, g, h) Note(a, 'OC', d) return fOC(a, b, c, d, e, f, g, h) end end
        if fGuard then function IssueTrackedGuard(a, b, c, d, e, f, g, h) Note(a, 'Guard', d) return fGuard(a, b, c, d, e, f, g, h) end end
        if fRepair then function IssueTrackedRepair(a, b, c, d, e, f, g, h) Note(a, 'Repair', d) return fRepair(a, b, c, d, e, f, g, h) end end
        if fReclaim then function IssueTrackedReclaim(a, b, c, d, e, f, g, h) Note(a, 'Reclaim', d) return fReclaim(a, b, c, d, e, f, g, h) end end
        if fBuild then function IssueTrackedBuild(a, b, c, d, e, f, g, h) Note(a, 'Build', e) return fBuild(a, b, c, d, e, f, g, h) end end
        if fMoveBuild then function IssueTrackedMoveAndBuild(a, b, c, d, e, f, g, h) Note(a, 'MoveBuild', g) return fMoveBuild(a, b, c, d, e, f, g, h) end end
        if fUpg then function IssueTrackedUpgrade(a, b, c, d, e, f, g, h) Note(a, 'Upgrade', d) return fUpg(a, b, c, d, e, f, g, h) end end
        if fEnh then function IssueTrackedEnhancement(a, b, c, d, e, f, g, h) Note(a, 'Enh', d) return fEnh(a, b, c, d, e, f, g, h) end end

        LOG('[DLAIPatch] ACU order trace active')
    end
end
