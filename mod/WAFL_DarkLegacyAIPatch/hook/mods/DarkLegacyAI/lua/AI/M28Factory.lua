--------------------------------------------------------------------------------
-- DarkLegacyAI Coop Patch - v6
-- Hook de /mods/DarkLegacyAI/lua/AI/M28Factory.lua : minimum naval.
--
-- Partie du 30/11 : l'IA alliee n'a produit que 5 unites navales en 28 min,
-- contre 30 a 56 pour chaque IA ennemie. M28 ne reagit aux sous-marins que
-- dans la zone d'eau de chaque usine, et ne priorise la marine que pour la
-- personnalite "navy".
--
-- Toutes les 30 s, pour chaque IA concernee (option de lobby
-- DLAIP_NavyFloor : allies / all / off), on compare la masse navale mobile
-- de son equipe (joueurs compris) a celle de l'ennemi :
--   * flotte ennemie >= NavyMinEnemyMass et > notre flotte x NavyRatio
--     -> aiBrain[M28Overseer.refbPrioritiseNavy] = true (le reglage de la
--     personnalite M28 "navy" : plus d'usines navales, upgrades plus tot) ;
--     remis a sa valeur d'origine quand notre flotte suffit de nouveau.
--   * sous-marins ennemis > notre anti-sous-marin x NavyAntiSubRatio
--     -> une unite navale de combat sur deux est remplacee par une unite
--     ANTINAVY (sous-marin, chasseur de sous-marins, destroyer...).
--------------------------------------------------------------------------------
do
    local DP_Cfg = import('/mods/DarkLegacyAI/lua/M28Config.lua').DLAIPatchCfg or {}
    local DP_Overseer = import('/mods/DarkLegacyAI/lua/AI/M28Overseer.lua')
    local PREFIX = '[DLAIPatch] '

    local tNeedAntiSub = {}   -- [armee] = true si l'equipe manque d'anti-sous-marin
    local tSwapToggle = {}    -- [EntityId usine] = alternance 1 sur 2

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

    local function MassOf(brain, cat)
        local iMass = 0
        local tUnits = brain:GetListOfUnits(cat, false, true)
        if tUnits then
            for _, u in ipairs(tUnits) do
                if u and not u.Dead then
                    local bp = u:GetBlueprint()
                    iMass = iMass + ((bp and bp.Economy and bp.Economy.BuildCostMass) or 0)
                end
            end
        end
        return iMass
    end

    local function HasHumanAlly(iArmy)
        for i, b in ipairs(ArmyBrains) do
            if b.BrainType == 'Human' and i ~= iArmy and IsAlly(iArmy, i) then return true end
        end
        return false
    end

    local function NavyPass(sMode)
        local catNavy = categories.NAVAL * categories.MOBILE - categories.ENGINEER
        local catSubs = categories.NAVAL * categories.MOBILE * categories.SUBMERSIBLE
        local catAnti = categories.ANTINAVY * (categories.MOBILE + categories.STRUCTURE)

        -- masses par armee (une seule fois par passe)
        local tNavy, tSubs, tAnti = {}, {}, {}
        for i, b in ipairs(ArmyBrains) do
            if not b:IsDefeated() and not (ArmyIsCivilian and ArmyIsCivilian(i)) then
                tNavy[i] = MassOf(b, catNavy)
                tSubs[i] = MassOf(b, catSubs)
                tAnti[i] = MassOf(b, catAnti)
            end
        end

        for i, b in ipairs(ArmyBrains) do
            if b.DLAICfg and not b:IsDefeated() and (sMode == 'all' or HasHumanAlly(i)) then
                local iOurNavy, iOurAnti, iEnemyNavy, iEnemySubs = 0, 0, 0, 0
                -- parcours par index (ordre identique sur toutes les machines)
                for j = 1, table.getn(ArmyBrains) do
                    if tNavy[j] == nil then
                        -- armee vaincue ou civile : ignoree
                    elseif j == i or IsAlly(i, j) then
                        iOurNavy = iOurNavy + tNavy[j]
                        iOurAnti = iOurAnti + tAnti[j]
                    elseif IsEnemy(i, j) then
                        iEnemyNavy = iEnemyNavy + tNavy[j]
                        iEnemySubs = iEnemySubs + tSubs[j]
                    end
                end

                local sKey = DP_Overseer.refbPrioritiseNavy
                local bWant = iEnemyNavy >= (DP_Cfg.NavyMinEnemyMass or 1500)
                    and iEnemyNavy > iOurNavy * (DP_Cfg.NavyRatio or 1.0)
                local bCalm = iEnemyNavy < (DP_Cfg.NavyMinEnemyMass or 1500) * 0.5
                    or iOurNavy >= iEnemyNavy * 1.5
                if bWant and not b.DLAIPatchNavyOn then
                    b.DLAIPatchNavyOrig = b[sKey] or false
                    b.DLAIPatchNavyOn = true
                    b[sKey] = true
                    LOG(PREFIX .. 'marine : ' .. tostring(b.Nickname) .. ' priorise la flotte (ennemie '
                        .. math.floor(iEnemyNavy) .. ' vs equipe ' .. math.floor(iOurNavy) .. ')')
                elseif bCalm and b.DLAIPatchNavyOn then
                    b.DLAIPatchNavyOn = nil
                    b[sKey] = b.DLAIPatchNavyOrig
                    LOG(PREFIX .. 'marine : ' .. tostring(b.Nickname) .. ' revient a sa priorite normale (ennemie '
                        .. math.floor(iEnemyNavy) .. ' vs equipe ' .. math.floor(iOurNavy) .. ')')
                end

                local bAnti = iEnemySubs >= (DP_Cfg.NavyMinEnemySubMass or 600)
                    and iOurAnti < iEnemySubs * (DP_Cfg.NavyAntiSubRatio or 1.0)
                if bAnti ~= (tNeedAntiSub[i] == true) then
                    LOG(PREFIX .. 'marine : ' .. tostring(b.Nickname) .. (bAnti and ' renforce' or ' arrete de renforcer')
                        .. ' l\'anti-sous-marin (sous-marins ennemis ' .. math.floor(iEnemySubs)
                        .. ' vs anti-sous-marin equipe ' .. math.floor(iOurAnti) .. ')')
                end
                tNeedAntiSub[i] = bAnti or nil
            end
        end
    end

    -- appelee par hook/lua/simInit.lua au debut de partie
    function DLAIPatchStartNavyWatch()
        local o = ScenarioInfo.Options or {}
        local sMode = Choice(o.DLAIP_NavyFloor, { 'allies', 'all', 'off' }, 'allies')
        if sMode == 'off' then return end
        ForkThread(function()
            WaitSeconds(60)
            LOG(PREFIX .. 'minimum naval actif (' .. sMode .. ')')
            while true do
                local ok, err = pcall(NavyPass, sMode)
                if not ok then LOG(PREFIX .. 'erreur passe navale : ' .. tostring(err)) end
                WaitSeconds(30)
            end
        end)
    end

    local DP_OrigNavalBP = GetBlueprintToBuildForNavalFactory
    function GetBlueprintToBuildForNavalFactory(aiBrain, oFactory)
        local sBP, bEnhancement = DP_OrigNavalBP(aiBrain, oFactory)
        if bEnhancement or not sBP or not aiBrain or not oFactory then return sBP, bEnhancement end
        if not tNeedAntiSub[aiBrain:GetArmyIndex()] then return sBP, bEnhancement end
        local ok, sSwap = pcall(function()
            local bp = __blueprints[string.lower(sBP)]
            local h = bp and bp.CategoriesHash
            if not h or not h.MOBILE or not h.NAVAL or h.ENGINEER or h.ANTINAVY then return nil end
            local iId = oFactory.EntityId or 0
            tSwapToggle[iId] = not tSwapToggle[iId]
            if not tSwapToggle[iId] then return nil end
            return GetBlueprintThatCanBuildOfCategory(aiBrain,
                categories.ANTINAVY * categories.MOBILE * categories.NAVAL, oFactory)
        end)
        if ok and sSwap then
            if DP_Cfg.Debug then
                LOG(PREFIX .. 'marine : ' .. tostring(aiBrain.Nickname) .. ' ' .. sBP .. ' -> ' .. sSwap)
            end
            return sSwap, bEnhancement
        end
        return sBP, bEnhancement
    end
end

--------------------------------------------------------------------------------
-- v10-SNAPSHOT : boucliers et stealth mobiles proportionnels a l'armee.
--
-- Partie 28211118 : l'IA alliee spammait les boucliers mobiles. Dans M28, une
-- usine T2+ en fait tant que l'IA a plus de generateurs T2/T3 que de
-- boucliers, ou 1 bouclier pour 40 d'energie brute ; la seule limite liee a
-- l'armee compte la menace de toute l'equipe, humains compris. Avec l'eco
-- DLAI, le nombre de boucliers suivait donc l'economie.
--
-- Ici, tout choix d'usine passe par AdjustBlueprintForOverrides. Si le choix
-- est un bouclier (ou stealth) mobile et que l'IA en a deja assez pour sa
-- propre armee (1 pour ShieldPerCombat unites de combat T2+), on renvoie nil :
-- M28 traite ca comme "rien a construire pour cette condition" et passe a la
-- suivante. Pas de timer, pas de blocage : l'usine construit autre chose.
--------------------------------------------------------------------------------
do
    local DP_Cfg = import('/mods/DarkLegacyAI/lua/M28Config.lua').DLAIPatchCfg or {}
    local PREFIX = '[DLAIPatch] '

    if DP_Cfg.SupportCap ~= false then
        -- comme M28 : hors expes et hors tanks a bouclier (Obsidian, qui tirent)
        local catShield = categories.LAND * categories.MOBILE * categories.SHIELD
            - categories.EXPERIMENTAL - categories.DIRECTFIRE
        local catStealth = categories.LAND * categories.MOBILE * categories.STEALTHFIELD
            - categories.EXPERIMENTAL - categories.DIRECTFIRE
        -- armee a couvrir : combat terrestre T2+ (tir direct ou indirect), hors soutien
        local catArmy = categories.LAND * categories.MOBILE * (categories.DIRECTFIRE + categories.INDIRECTFIRE)
            - categories.TECH1 - categories.ENGINEER - categories.COMMAND - categories.SCOUT
            - categories.UNSELECTABLE - categories.UNTARGETABLE

        local function Kind(sBP)
            local bp = __blueprints[string.lower(sBP)]
            local h = bp and bp.CategoriesHash
            if not h or not h.LAND or not h.MOBILE or h.EXPERIMENTAL then return nil end
            if h.SHIELD and not h.DIRECTFIRE then return 'shield' end
            if h.STEALTHFIELD and not h.DIRECTFIRE then return 'stealth' end
            return nil
        end

        local DP_OrigAdjust = AdjustBlueprintForOverrides
        function AdjustBlueprintForOverrides(aiBrain, oFactory, sBPIDToBuild, tLZTeamData, iFactoryTechLevel)
            local sBP = DP_OrigAdjust(aiBrain, oFactory, sBPIDToBuild, tLZTeamData, iFactoryTechLevel)
            if not sBP or not aiBrain or aiBrain.BrainType == 'Human' then return sBP end
            local sKind = Kind(sBP)
            if not sKind then return sBP end
            local iPer, cat
            if sKind == 'shield' then
                iPer, cat = DP_Cfg.ShieldPerCombat or 6, catShield
            else
                iPer, cat = DP_Cfg.StealthPerCombat or 8, catStealth
            end
            local iHave = aiBrain:GetCurrentUnits(cat) or 0
            local iArmy = aiBrain:GetCurrentUnits(catArmy) or 0
            local iAllowed = math.max(DP_Cfg.SupportMinimum or 2, math.floor(iArmy / iPer))
            if iHave < iAllowed then return sBP end
            if DP_Cfg.Debug then
                LOG(PREFIX .. 'soutien : ' .. tostring(aiBrain.Nickname) .. ' saute ' .. sBP .. ' (' .. iHave
                    .. ' ' .. sKind .. ' pour ' .. iArmy .. ' unites de combat T2+, max ' .. iAllowed .. ')')
            end
            return nil
        end
    end
end
