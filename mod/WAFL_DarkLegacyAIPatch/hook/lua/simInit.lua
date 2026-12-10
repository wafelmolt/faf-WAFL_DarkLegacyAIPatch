--------------------------------------------------------------------------------
-- DarkLegacyAI Coop Patch - v7
-- Hook de /lua/simInit.lua : bonus de points de recherche (ResearchMode)
-- pour les IA, reglable dans le lobby (section AI Options) :
--   DLAIP_AiRpBonus  : 0 / 25 / 50 / 100 % (defaut 0 = aucun bonus)
--   DLAIP_AiRpTarget : enemies / allies / all
--
-- ResearchMode donne a chaque armee masse/s x coefficient RM (option
-- RSR_RpIncomePct, 60 % dans les reglages de Wafèlmolt) en RP par seconde.
-- Le bonus ajoute ce meme revenu x pourcentage, toutes les 30 s, via
-- l'API publique RSR_Control.GrantCurrency.
--------------------------------------------------------------------------------
do
    local DP_OldBeginSession = BeginSession
    local INTERVAL = 30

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

    local function IsTargetArmy(iArmy, sTarget, tHumans)
        local brain = ArmyBrains[iArmy]
        if not brain or brain:IsDefeated() then return false end
        if brain.BrainType == 'Human' then return false end
        if ArmyIsCivilian and ArmyIsCivilian(iArmy) then return false end
        if sTarget == 'all' then return true end
        for _, iHuman in ipairs(tHumans) do
            if sTarget == 'enemies' and IsEnemy(iArmy, iHuman) then return true end
            if sTarget == 'allies' and IsAlly(iArmy, iHuman) then return true end
        end
        return false
    end

    local function ResearchBoostThread()
        local o = ScenarioInfo.Options or {}
        local iPct = tonumber(Choice(o.DLAIP_AiRpBonus, { '0', '25', '50', '100' }, '0')) or 0
        if iPct <= 0 then return end
        local sTarget = Choice(o.DLAIP_AiRpTarget, { 'enemies', 'allies', 'all' }, 'enemies')
        local sEco = Choice(o.RSR_Economy, { 'rp', 'resources' }, 'rp')
        if sEco == 'resources' then
            LOG('[DLAIPatch] economie ResearchMode "resources" : bonus de recherche IA sans objet')
            return
        end
        local fCoef = (tonumber(Choice(o.RSR_RpIncomePct,
            { '5', '10', '15', '20', '30', '40', '60', '80', '100', '150',
              '200', '250', '300', '400', '500' }, '40')) or 40) / 100
        -- v7 : GetEconomyIncome rend un revenu PAR TICK et RM le lit comme par
        -- seconde (RP 10 fois trop bas). Si ResearchPacingPatch corrige ce
        -- bug (option RPP_IncomeFix, defaut on), le revenu RP normal est
        -- 10 fois plus haut : le bonus suit pour rester un vrai pourcentage.
        local iMult = 1
        local bPacing = false
        for _, m in ipairs(__active_mods or {}) do
            if m.uid and string.find(m.uid, '9d7c2b41rpp', 1, true) then bPacing = true end
        end
        if bPacing and Choice(o.RPP_IncomeFix, { 'on', 'off' }, 'on') == 'on' then
            iMult = 10
        end
        local fPerMass = fCoef * iPct / 100 * iMult

        local RM = nil
        for i = 1, 60 do
            WaitSeconds(5)
            RM = rawget(_G, 'RSR_Control')
            if type(RM) == 'table' and type(RM.GrantCurrency) == 'function' then break end
            RM = nil
        end
        if not RM then
            LOG('[DLAIPatch] ResearchMode absent : pas de bonus de recherche IA')
            return
        end

        local tHumans = {}
        for i, brain in ipairs(ArmyBrains) do
            if brain.BrainType == 'Human' then table.insert(tHumans, i) end
        end
        LOG('[DLAIPatch] bonus de recherche IA actif : +' .. iPct .. ' % (' .. fPerMass
            .. ' RP par masse/tick), cible ' .. sTarget
            .. (iMult == 10 and ', aligne sur ResearchPacingPatch x10' or ''))

        while true do
            WaitSeconds(INTERVAL)
            for iArmy, brain in ipairs(ArmyBrains) do
                if IsTargetArmy(iArmy, sTarget, tHumans) then
                    local inc = 0
                    pcall(function() inc = brain:GetEconomyIncome('MASS') or 0 end)
                    local amount = math.floor(inc * fPerMass * INTERVAL)
                    if amount > 0 then
                        pcall(RM.GrantCurrency, iArmy, amount, 'DLAIPatch bonus IA')
                    end
                end
            end
        end
    end

    function BeginSession()
        DP_OldBeginSession()
        ForkThread(ResearchBoostThread)
        -- v5 : minimum naval (hook M28Factory), si DarkLegacyAI est charge
        local ok, mod = pcall(import, '/mods/DarkLegacyAI/lua/AI/M28Factory.lua')
        if ok and mod and mod.DLAIPatchStartNavyWatch then
            pcall(mod.DLAIPatchStartNavyWatch)
        end
        -- v10-SNAPSHOT : partage des extracteurs et hydros (hook M28Engineer)
        local ok2, mod2 = pcall(import, '/mods/DarkLegacyAI/lua/AI/M28Engineer.lua')
        if ok2 and mod2 and mod2.DLAIPatchStartMexShare then
            pcall(mod2.DLAIPatchStartMexShare)
        end
        if ok2 and mod2 and mod2.DLAIPatchStartStationBuild then
            pcall(mod2.DLAIPatchStartStationBuild)
        end
    end
end
