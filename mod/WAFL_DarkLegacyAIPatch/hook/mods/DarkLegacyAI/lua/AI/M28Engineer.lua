
--------------------------------------------------------------------------------
-- DarkLegacyAI Coop Patch - v10-SNAPSHOT
-- Hook de /mods/DarkLegacyAI/lua/AI/M28Engineer.lua : don d'extracteurs et de
-- centrales hydro aux coequipiers humains, par conversion de faction.
--
-- Demande de Wafèlmolt (03/12) : les humains prennent la carte moins vite, et
-- l'IA alliee finit avec la majorite des extracteurs et hydros.
--
-- Version 1 (liberation + reservation de l'emplacement) abandonnee apres la
-- partie 28212625 : M28 a une solution de secours (test moteur
-- CanBuildStructureAt) qui contournait la reservation ; l'IA reconstruisait
-- en 30-60 s et liberait de nouveau (68 liberations, meme emplacement 18 fois).
--
-- Condition du don (07/12, partie 28232936 : 4 mex donnes entre 4:54 et 7:58
-- pendant que le revenu de l'IA stagnait, le receveur ne produisant pas
-- d'armee) : on ne donne que si le revenu masse du donneur est en hausse
-- (>= ShareRiseMinPct % sur ShareRiseWindow s), ou si le receveur manque
-- vraiment de masse (stock < ShareNeedStoredMax et revenu < ShareNeedIncomeRatio
-- x celui du donneur). Sans historique (1re passe) : pas de don.
--
-- Version 2 (validee par Wafèlmolt) : conversion directe. Toutes les
-- ShareInterval secondes (option de lobby DLAIP_MexShare), pour chaque equipe
-- qui a des humains et des IA DarkLegacy :
--   * on compte les extracteurs (puis les hydros) termines de chaque membre ;
--   * si l'IA qui en a le plus en a au moins ShareMinGap de plus que l'humain
--     qui en a le moins, elle lui donne celui qui est le plus proche de sa
--     base (termine, pas en upgrade, en bonne sante, hors du coeur de base de
--     l'IA, sans ennemi proche) : le batiment de l'IA disparait et
--     l'equivalent de la faction du joueur apparait au meme endroit, deja
--     construit, a lui. Les stockages de masse adjacents suivent.
--   * le tier est plafonne a ce que le joueur a recherche dans ResearchMode
--     (RSR_Control.BuildLocked) ; l'IA donne d'abord ceux dont le tier est
--     deja debloque chez le joueur. Jamais au-dela du T3 (Infinite Mass
--     Extractors etc. : cout > ShareMaxMassCost). Si le tier baisse, la
--     difference de masse est rendue a l'IA (rien n'est perdu pour l'equipe).
--   * au plus un don par equipe et par passe.
-- Pourquoi pas un don direct (ChangeUnitArmy) : une unite d'une autre faction
-- ou non recherchee est supprimee ou ne peut plus evoluer chez le receveur.
-- LLM Commander est prevenu a chaque don :
--   WAFL_LLM_Event('mex_gift', { army, to, x, z, kind, bp, tech, storages })
--------------------------------------------------------------------------------
do
    local DP_Cfg = import('/mods/DarkLegacyAI/lua/M28Config.lua').DLAIPatchCfg or {}
    local PREFIX = '[DLAIPatch] '

    local function Choice(raw, values, default)
        if raw == nil then return default end
        local s = tostring(raw)
        for i = 1, table.getn(values) do
            if values[i] == s then return s end
        end
        local n = tonumber(raw)
        if n ~= nil then
            n = math.floor(n + 0.5)
            if n >= 1 and n <= table.getn(values) then return values[n] end
        end
        return default
    end

    local function IsSharingAI(b)
        return b and b.BrainType ~= 'Human' and (b.DLAICfg or b.M28AI) and true or false
    end

    local function IsCivil(i)
        return ArmyIsCivilian and ArmyIsCivilian(i)
    end

    local function StartPos(b)
        local x, z = b:GetArmyStartPos()
        return x or 0, z or 0
    end

    local function Dist2(x1, z1, x2, z2)
        local dx, dz = x1 - x2, z1 - z2
        return dx * dx + dz * dz
    end

    ---------------------------------------------------------------- equivalents
    -- batiments de base par faction (index GetFactionIndex : 1 UEF, 2 Aeon,
    -- 3 Cybran, 4 Seraphim) ; sinon recherche par categories (Nomads...)
    local tPrefix = { 'ueb', 'uab', 'urb', 'xsb' }
    local tSuffix = { mex = { '1103', '1202', '1302' }, hydro = { '1102' }, storage = { '1106' } }
    local tFactionCat = { 'UEF', 'AEON', 'CYBRAN', 'SERAPHIM', 'NOMADS' }
    local tKindCat = { mex = 'MASSEXTRACTION', hydro = 'HYDROCARBON', storage = 'MASSSTORAGE' }
    local tTechCat = { 'TECH1', 'TECH2', 'TECH3' }
    local tCache = {}

    local function FindBP(iFaction, sKind, iTech)
        local sKey = iFaction .. sKind .. iTech
        if tCache[sKey] ~= nil then return tCache[sKey] or nil end
        local sFound = false
        local p = tPrefix[iFaction]
        local s = tSuffix[sKind][iTech]
        if p and s and __blueprints[p .. s] then
            sFound = p .. s
        else
            local sFac = tFactionCat[iFaction]
            if sFac then
                local tIds = {}
                for id, bp in pairs(__blueprints) do
                    local h = type(id) == 'string' and type(bp) == 'table' and bp.CategoriesHash
                    if h and h.STRUCTURE and h[tKindCat[sKind]] and h[tTechCat[iTech]] and h[sFac]
                        and string.lower(id) == id and not h.EXPERIMENTAL then
                        table.insert(tIds, id)
                    end
                end
                table.sort(tIds) -- ordre identique sur toutes les machines
                if tIds[1] then sFound = tIds[1] end
            end
        end
        tCache[sKey] = sFound
        return sFound or nil
    end

    local function Locked(iArmy, sBP)
        local bLocked = false
        pcall(function()
            local M = rawget(_G, 'RSR_Control')
            if M and M.BuildLocked then bLocked = (M.BuildLocked(iArmy, sBP) == true) end
        end)
        return bLocked
    end

    -- bp a creer pour le receveur : tier <= iTech, le plus haut non verrouille
    local function TargetBP(oTo, sKind, iTech)
        local iFaction = oTo:GetFactionIndex()
        local iArmy = oTo:GetArmyIndex()
        for t = iTech, 1, -1 do
            local sBP = FindBP(iFaction, sKind, t)
            if sBP and not Locked(iArmy, sBP) then return sBP, t end
        end
        return nil
    end

    local function TechOf(u)
        local h = u:GetBlueprint().CategoriesHash or {}
        if h.EXPERIMENTAL then return nil end
        if h.TECH3 then return 3 elseif h.TECH2 then return 2 elseif h.TECH1 then return 1 end
        return nil
    end

    ---------------------------------------------------------------- choix
    local function BuiltList(b, cat)
        local tOut = {}
        local t = b:GetListOfUnits(cat, false, true)
        if t then
            for _, u in ipairs(t) do
                if u and not u.Dead and u:GetFractionComplete() >= 1 then table.insert(tOut, u) end
            end
        end
        return tOut
    end

    local function EnemyNear(oBrain, pos, fRadius)
        local t = oBrain:GetUnitsAroundPoint(categories.MOBILE + categories.DEFENSE, pos, fRadius, 'Enemy')
        if t then
            for _, u in ipairs(t) do
                if u and not u.Dead then return true end
            end
        end
        return false
    end

    -- choisit le batiment du donneur a donner au receveur, ou nil
    local function PickUnit(oDonor, tUnits, oTo, sKind)
        local dx, dz = StartPos(oDonor)
        local tx, tz = StartPos(oTo)
        local fCore = (DP_Cfg.ShareKeepCoreRadius or 50)
        fCore = fCore * fCore
        local fMaxCost = DP_Cfg.ShareMaxMassCost or 6000
        local oBest, iBestLoss, fBest, iBestId, sBestBP
        for _, u in ipairs(tUnits) do
            local bp = u:GetBlueprint()
            local iTech = TechOf(u)
            local ok = iTech and ((bp.Economy and bp.Economy.BuildCostMass) or 0) <= fMaxCost
                and not u:IsUnitState('Upgrading') and not u:IsUnitState('BeingReclaimed')
                and u:GetHealth() >= u:GetMaxHealth() * 0.95
            if ok then
                local p = u:GetPosition()
                if Dist2(p[1], p[3], dx, dz) > fCore and not EnemyNear(oDonor, p, DP_Cfg.ShareSafeRadius or 60) then
                    local sBP, iNewTech = TargetBP(oTo, sKind, iTech)
                    if sBP then
                        local iLoss = iTech - iNewTech -- tiers perdus a la conversion
                        local f = Dist2(p[1], p[3], tx, tz)
                        local iId = tonumber(u.EntityId) or 0
                        if not oBest or iLoss < iBestLoss
                            or (iLoss == iBestLoss and (f < fBest or (f == fBest and iId < iBestId))) then
                            oBest, iBestLoss, fBest, iBestId, sBestBP = u, iLoss, f, iId, sBP
                        end
                    end
                end
            end
        end
        return oBest, sBestBP
    end

    ---------------------------------------------------------------- conversion
    local function Convert(u, sBP, iTo)
        local p = u:GetPosition()
        local x, y, z = p[1], p[2], p[3]
        u:Destroy()
        local oNew
        pcall(function() oNew = CreateUnitHPR(sBP, iTo, x, y, z, 0, 0, 0) end)
        return oNew
    end

    local function Gift(iDonor, oDonor, u, sBP, iTo, sKind)
        local oTo = ArmyBrains[iTo]
        local p = u:GetPosition()
        local x, z = p[1], p[3]
        local iOldTech = TechOf(u) or 1
        local sOld = u:GetBlueprint().BlueprintId or '?'

        -- stockages de masse adjacents (au donneur, termines)
        local tStorages = {}
        if sKind == 'mex' then
            local t = GetUnitsInRect(Rect(x - 3, z - 3, x + 3, z + 3))
            if t then
                for _, s in ipairs(t) do
                    if s and not s.Dead and s:GetAIBrain() == oDonor and s:GetFractionComplete() >= 1
                        and EntityCategoryContains(categories.MASSSTORAGE * categories.STRUCTURE, s) then
                        table.insert(tStorages, s)
                    end
                end
            end
        end

        local _, iNewTech = TargetBP(oTo, sKind, iOldTech)
        -- tier plafonne : la difference de masse est rendue a l'IA
        local fOld = (u:GetBlueprint().Economy or {}).BuildCostMass or 0
        local tNewBP = __blueprints[sBP]
        local fNew = (tNewBP and tNewBP.Economy and tNewBP.Economy.BuildCostMass) or 0
        local fRefund = math.max(0, fOld - fNew)
        local oNew = Convert(u, sBP, iTo)
        if not oNew then
            LOG(PREFIX .. 'don : echec de creation de ' .. sBP .. ' pour ' .. tostring(oTo.Nickname))
            return false
        end
        if fRefund > 0 then pcall(function() oDonor:GiveResource('Mass', fRefund) end) end
        local iStorages = 0
        local sStorageBP = TargetBP(oTo, 'storage', 1)
        if sStorageBP then
            for _, s in ipairs(tStorages) do
                if Convert(s, sStorageBP, iTo) then iStorages = iStorages + 1 end
            end
        end
        LOG(PREFIX .. 'don : ' .. tostring(oDonor.Nickname) .. ' donne un ' .. sKind .. ' (' .. math.floor(x) .. ','
            .. math.floor(z) .. ') a ' .. tostring(oTo.Nickname) .. ' : ' .. sOld .. ' -> ' .. sBP
            .. (iStorages > 0 and (' + ' .. iStorages .. ' stockage(s)') or '')
            .. (fRefund > 0 and (', ' .. math.floor(fRefund) .. ' masse rendue a l\'IA') or ''))
        local f = rawget(_G, 'WAFL_LLM_Event')
        if f then
            pcall(f, 'mex_gift', { army = iDonor, to = iTo, x = x, z = z, kind = sKind, bp = sBP,
                tech = iNewTech or 1, storages = iStorages })
        end
        return true
    end

    -- historique du revenu masse des donneurs : tIncome[armee] = { {t, revenu}, ... }
    local tIncome = {}
    local tNoGiftLogged = {}

    local function MassIncome(b)
        local ok, v = pcall(function() return b:GetEconomyIncome('MASS') end)
        return (ok and tonumber(v)) or 0
    end

    local function RecordIncome(i, b)
        local t = tIncome[i]
        if not t then t = {} tIncome[i] = t end
        local iNow = GetGameTimeSeconds()
        table.insert(t, { iNow, MassIncome(b) })
        -- on garde ~2 fenetres
        local iKeep = (DP_Cfg.ShareRiseWindow or 60) * 2 + 60
        while table.getn(t) > 2 and iNow - t[1][1] > iKeep do table.remove(t, 1) end
    end

    local function DonorRising(i)
        local t = tIncome[i]
        if not t or table.getn(t) < 2 then return false end
        local iWin = DP_Cfg.ShareRiseWindow or 60
        local tNow = t[table.getn(t)]
        local tRef
        for k = table.getn(t) - 1, 1, -1 do
            if tNow[1] - t[k][1] >= iWin then tRef = t[k] break end
        end
        if not tRef or tRef[2] <= 0 then return false end
        return tNow[2] >= tRef[2] * (1 + (DP_Cfg.ShareRiseMinPct or 5) / 100)
    end

    local function ReceiverStarved(oTo, oDonor)
        local ok, f = pcall(function() return oTo:GetEconomyStoredRatio('MASS') end)
        if not ok or not f or f >= (DP_Cfg.ShareNeedStoredMax or 0.10) then return false end
        return MassIncome(oTo) < MassIncome(oDonor) * (DP_Cfg.ShareNeedIncomeRatio or 0.6)
    end

    local function SharePass()
        local tKinds = {
            { 'mex', categories.MASSEXTRACTION * categories.STRUCTURE },
            { 'hydro', categories.HYDROCARBON * categories.STRUCTURE },
        }
        local iN = table.getn(ArmyBrains)
        local tTeamDone = {}
        for i = 1, iN do
            local b = ArmyBrains[i]
            if b and not b:IsDefeated() and not IsCivil(i) and not tTeamDone[i] then
                -- membres de l'equipe de i (par index)
                local tMembers = {}
                for j = 1, iN do
                    local bj = ArmyBrains[j]
                    if bj and not bj:IsDefeated() and not IsCivil(j) and (j == i or IsAlly(i, j)) then
                        table.insert(tMembers, j)
                        tTeamDone[j] = true
                    end
                end
                local bDone = false
                for k = 1, table.getn(tKinds) do
                    if bDone then break end
                    local sKind, cat = tKinds[k][1], tKinds[k][2]
                    local tList, iTo, iToCount, iDonor, iDonorCount = {}, nil, nil, nil, nil
                    for _, j in ipairs(tMembers) do
                        local bj = ArmyBrains[j]
                        tList[j] = BuiltList(bj, cat)
                        local c = table.getn(tList[j])
                        if bj.BrainType == 'Human' then
                            if not iToCount or c < iToCount then iTo, iToCount = j, c end
                        elseif IsSharingAI(bj) then
                            if not iDonorCount or c > iDonorCount then iDonor, iDonorCount = j, c end
                        end
                    end
                    if iDonor and sKind == 'mex' then RecordIncome(iDonor, ArmyBrains[iDonor]) end
                    local bCond = true
                    if iTo and iDonor and iDonorCount - iToCount >= (DP_Cfg.ShareMinGap or 2) then
                        bCond = DonorRising(iDonor) or ReceiverStarved(ArmyBrains[iTo], ArmyBrains[iDonor])
                        if not bCond and not tNoGiftLogged[iDonor] then
                            tNoGiftLogged[iDonor] = true
                            LOG(PREFIX .. 'don : ' .. tostring(ArmyBrains[iDonor].Nickname)
                                .. ' garde ses ' .. sKind .. ' (revenu pas en hausse, ' .. tostring(ArmyBrains[iTo].Nickname)
                                .. ' pas a sec)')
                        elseif bCond then
                            tNoGiftLogged[iDonor] = nil
                        end
                    end
                    if bCond and iTo and iDonor and iDonorCount - iToCount >= (DP_Cfg.ShareMinGap or 2) then
                        local u, sBP = PickUnit(ArmyBrains[iDonor], tList[iDonor], ArmyBrains[iTo], sKind)
                        if u then
                            bDone = Gift(iDonor, ArmyBrains[iDonor], u, sBP, iTo, sKind)
                        end
                    end
                end
            end
        end
    end

    -- appelee par hook/lua/simInit.lua au debut de partie
    function DLAIPatchStartMexShare()
        local o = ScenarioInfo.Options or {}
        local sMode = Choice(o.DLAIP_MexShare, { 'on', 'off' }, 'on')
        if sMode == 'off' then return end
        local bHuman, bAI = false, false
        for i, b in ipairs(ArmyBrains) do
            if b.BrainType == 'Human' then bHuman = true elseif IsSharingAI(b) then bAI = true end
        end
        if not (bHuman and bAI) then return end
        ForkThread(function()
            WaitSeconds(DP_Cfg.ShareStartSeconds or 300)
            LOG(PREFIX .. 'don des extracteurs et hydros actif (conversion de faction)')
            while true do
                local ok, err = pcall(SharePass)
                if not ok then LOG(PREFIX .. 'erreur don : ' .. tostring(err)) end
                WaitSeconds(DP_Cfg.ShareInterval or 30)
            end
        end)
    end

    ---------------------------------------------------------------------------
    -- v10-SNAPSHOT (07/12, partie 28237069) : les IA construisent des stations
    -- de recherche [WAFL] (rs?0101). M28 ne connait pas ce batiment : sans
    -- ordre explicite, les IA n'en posaient jamais. Toutes les StationInterval
    -- s, si l'energie est en surplus et que la recherche n'est pas bloquee,
    -- un ingenieur INACTIF (jamais l'ACU) pose une station T1 pres de la base,
    -- jusqu'a StationMax par IA. Un seul ordre a la fois par IA.
    ---------------------------------------------------------------------------
    local M28Orders = import('/mods/DarkLegacyAI/lua/AI/M28Orders.lua')
    local M28UnitInfo = import('/mods/DarkLegacyAI/lua/AI/M28UnitInfo.lua')
    local tStationPrefix = { 'rsu', 'rsa', 'rsr', 'rss' }
    local tStationOrder = {}

    local function StationBP(b)
        local sBP = tStationPrefix[b:GetFactionIndex()]
        sBP = sBP and (sBP .. '0101')
        return sBP and __blueprints[sBP] and sBP or nil
    end

    local function StationSpot(b, oEng, sBP, fx, fz)
        for _, r in ipairs({ 12, 18, 24, 30, 38 }) do
            for a = 0, 7 do
                local ang = a * 0.7853982
                local x, z = fx + r * math.cos(ang), fz + r * math.sin(ang)
                local pos = { x, GetTerrainHeight(x, z), z }
                local ok, can = pcall(function() return b:CanBuildStructureAt(sBP, pos) end)
                if ok and can then return pos end
            end
        end
        return nil
    end

    local function StationPass()
        for i, b in ipairs(ArmyBrains) do
            if b and not b:IsDefeated() and not IsCivil(i) and IsSharingAI(b) then
                local sBP = StationBP(b)
                if sBP and not Locked(i, sBP) then
                    local tHave = b:GetListOfUnits(categories.RESEARCHSTATION, false) or {}
                    local iNow = GetGameTimeSeconds()
                    local fE = b:GetEconomyStoredRatio('ENERGY') or 0
                    local fM = b:GetEconomyStoredRatio('MASS') or 0
                    local iMax = DP_Cfg.StationMax or 3
                    if table.getn(tHave) < iMax and fE >= (DP_Cfg.StationMinEnergy or 0.7)
                        and fM >= (DP_Cfg.StationMinMass or 0.15)
                        and iNow - (tStationOrder[i] or -1000) >= (DP_Cfg.StationRetry or 90) then
                        local fx, fz = StartPos(b)
                        local oBest, fBest
                        for _, e in ipairs(b:GetListOfUnits(categories.ENGINEER * categories.MOBILE - categories.COMMAND, false) or {}) do
                            if not e.Dead and e:GetFractionComplete() >= 1 and e.M28Active
                                and not e[M28UnitInfo.refbSpecialMicroActive]
                                and not e:IsUnitState('Building') and not e:IsUnitState('Repairing')
                                and not e:IsUnitState('Reclaiming') and not e:IsUnitState('Capturing')
                                and not e:IsUnitState('Attached') then
                                local px, _, pz = unpack(e:GetPosition())
                                local d = Dist2(px, pz, fx, fz)
                                if d < 80 * 80 and (not fBest or d < fBest) then oBest, fBest = e, d end
                            end
                        end
                        if oBest then
                            local pos = StationSpot(b, oBest, sBP, fx, fz)
                            if pos then
                                tStationOrder[i] = iNow
                                -- drapeau de micro M28 : M28Engineer ne reassigne pas l'ingenieur
                                oBest[M28UnitInfo.refbSpecialMicroActive] = true
                                M28Orders.IssueTrackedBuild(oBest, pos, sBP, false, 'WAFLStation', true)
                                LOG(PREFIX .. 'station : ' .. tostring(b.Nickname) .. ' pose ' .. sBP
                                    .. ' (' .. (table.getn(tHave) + 1) .. '/' .. iMax .. ')')
                                ForkThread(function()
                                    local iEnd = GetGameTimeSeconds() + (DP_Cfg.StationMaxSeconds or 150)
                                    WaitSeconds(15)
                                    while not oBest.Dead and GetGameTimeSeconds() < iEnd
                                        and (oBest:IsUnitState('Building') or oBest:IsUnitState('Moving') or not oBest:IsIdleState()) do
                                        WaitSeconds(5)
                                    end
                                    if not oBest.Dead then
                                        oBest[M28UnitInfo.refbSpecialMicroActive] = false
                                    end
                                end)
                            end
                        end
                    end
                end
            end
        end
    end

    function DLAIPatchStartStationBuild()
        if DP_Cfg.StationBuild == false then return end
        local o = ScenarioInfo.Options or {}
        if tostring(o.RSR_Economy or 'rp') == 'resources' then return end
        ForkThread(function()
            WaitSeconds(DP_Cfg.StationStartSeconds or 240)
            LOG(PREFIX .. 'construction de stations de recherche par les IA active')
            while true do
                local ok, err = pcall(StationPass)
                if not ok then LOG(PREFIX .. 'erreur stations : ' .. tostring(err)) end
                WaitSeconds(DP_Cfg.StationInterval or 20)
            end
        end)
    end
end
