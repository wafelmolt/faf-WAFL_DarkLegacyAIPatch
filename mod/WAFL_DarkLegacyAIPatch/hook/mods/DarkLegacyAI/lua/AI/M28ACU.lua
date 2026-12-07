--------------------------------------------------------------------------------
-- DarkLegacyAI Coop Patch - v4
-- Hook de /mods/DarkLegacyAI/lua/AI/M28ACU.lua : ACU plus prudents.
--
--   * GetACUOrder : DLAI remet refbUseACUAggressively = true a chaque cycle
--     pour le style rush (bACUAggressive) des que l'ACU a >= 50 % de vie,
--     ce qui annule la sortie du mode agressif decidee par M28. Le patch
--     masque bACUAggressive pendant l'appel.
--   * DLAIEnhancements.iBattleGate : nombre minimal d'upgrades avant que
--     l'ACU ait le droit de pousser (DLAI : 1 a 3 selon le style).
--   * DoesACUWantToRun : M28 garde ses propres raisons de fuir ; le patch
--     en ajoute deux, pensees pour les Legacy ACU (10 000 PV + boucliers
--     de 50 000 a 150 000) :
--       - vie + bouclier sous AcuFleeHealthShield avec des ennemis proches
--       - menace ennemie de la zone > menace alliee x ratio, hors base
--   * v4 - AcuNoSuicide : plus de charge-suicide sur un ACU ennemi
--     (DoesACUWantToSuicideIntoEnemyACU, mode snipe, HaveACUSnipeAction).
--     Partie du 30/11 : l'ACU de Jaime a recu l'ordre de repli
--     (691 vs 0) puis est alle au contact de l'ACU d'AzKite ; son
--     explosion a tue les ACU des deux joueurs.
--
-- Les fichiers hook sont executes dans l'environnement du module : les
-- globales de M28ACU (refiUpgradeCount...) sont visibles, pas ses locales
-- (d'ou les import ci-dessous).
--------------------------------------------------------------------------------
do
    local DP_Cfg = import('/mods/DarkLegacyAI/lua/M28Config.lua').DLAIPatchCfg or {}
    local DP_Map = import('/mods/DarkLegacyAI/lua/AI/M28Map.lua')
    local DP_UnitInfo = import('/mods/DarkLegacyAI/lua/AI/M28UnitInfo.lua')
    local DP_Enh = import('/mods/DarkLegacyAI/lua/AI/DLAIEnhancements.lua')

    local PREFIX = '[DLAIPatch] '
    local tLastRunLog = {}  -- EntityId -> heure du dernier log de fuite

    -- 07/12 (partie 28232936) : l'ACU de Damian est reste a moins de 107 de sa base (immobile 9 min,
    -- PV 100 %, 5 repliages « menace ennemie > alliee 0 »). LLM Commander (levier acu) pose
    -- aiBrain.WAFL_ACUPushUntil (heure de jeu en s) : tant qu'il court, la menace ennemie doit
    -- depasser AcuPushThreatRatio x l'alliee pour fuir (PV bas : fuite inchangee) et le seuil
    -- d'upgrades avant de pousser tombe a AcuPushMinUpgrades.
    local function PushActive(aiBrain)
        local iUntil = aiBrain and aiBrain.WAFL_ACUPushUntil
        return iUntil ~= nil and iUntil > GetGameTimeSeconds()
    end

    if DP_Cfg.AcuSafety then
        ------------------------------------------------------------------
        -- 1) mode agressif force (style rush)
        ------------------------------------------------------------------
        local DP_OrigGetACUOrder = GetACUOrder
        function GetACUOrder(aiBrain, oACU)
            local tCfg = aiBrain and aiBrain.DLAICfg
            if DP_Cfg.AcuNoSuicide and oACU then
                oACU[refbACUSnipeModeActive] = false
            end
            local vSaved = nil
            if DP_Cfg.AcuNeverForceAggro and tCfg and tCfg.bACUAggressive then
                vSaved = tCfg.bACUAggressive
                tCfg.bACUAggressive = nil
            end
            local r = DP_OrigGetACUOrder(aiBrain, oACU)
            if vSaved ~= nil then
                tCfg.bACUAggressive = vSaved
            end
            return r
        end

        ------------------------------------------------------------------
        -- 2) seuil d'upgrades avant de pousser
        ------------------------------------------------------------------
        if DP_Enh and DP_Enh.iBattleGate then
            local DP_OrigGate = DP_Enh.iBattleGate
            DP_Enh.iBattleGate = function(aiBrain)
                local iGate = DP_OrigGate(aiBrain) or 2
                local tCfg = aiBrain and aiBrain.DLAICfg
                if tCfg and tCfg.sStyle == 'easy' then return iGate end
                if PushActive(aiBrain) then return math.min(iGate, DP_Cfg.AcuPushMinUpgrades or 1) end
                local iMin = DP_Cfg.AcuMinUpgradesToPush or iGate
                if iMin > iGate then return iMin end
                return iGate
            end
        end

        ------------------------------------------------------------------
        -- 3) raisons de fuite supplementaires
        ------------------------------------------------------------------
        local function ExtraReasonToRun(tLZTeamData, oACU)
            if not tLZTeamData or not oACU or oACU.Dead then return nil end
            -- en base : les defenses et la logique M28 de base s'en chargent
            if tLZTeamData[DP_Map.subrefLZbCoreBase] then return nil end
            -- tentative d'assassinat en cours : on laisse M28 decider
            -- (sauf si les suicides sont interdits)
            if oACU[refbACUSnipeModeActive] and not DP_Cfg.AcuNoSuicide then return nil end

            local iEnemy = tLZTeamData[DP_Map.subrefTThreatEnemyCombatTotal] or 0
            local iAlly = tLZTeamData[DP_Map.subrefLZTThreatAllyCombatTotal] or 0
            local bEnemiesNear = iEnemy > 0 or tLZTeamData[DP_Map.subrefbEnemiesInThisOrAdjacentLZ]
            if not bEnemiesNear then return nil end

            local fHS = DP_UnitInfo.GetUnitHealthAndShieldPercent(oACU)
            if fHS < (DP_Cfg.AcuFleeHealthShield or 0.6) then
                return 'vie+bouclier ' .. math.floor(fHS * 100) .. '%'
            end

            local fRatio = DP_Cfg.AcuLateThreatRatio or 1.0
            local bPush = false
            pcall(function() bPush = PushActive(oACU:GetAIBrain()) end)
            if bPush then
                -- marge fixee par LLM Commander selon le risque (fragilite de debut de partie, danger, PV) :
                -- aiBrain.WAFL_ACUPushRatio (1,0 a 3,0) ; repli sur la config
                local fPushRatio = DP_Cfg.AcuPushThreatRatio or 3.0
                local oBrain
                pcall(function() oBrain = oACU:GetAIBrain() end)
                if oBrain and type(oBrain.WAFL_ACUPushRatio) == 'number' then
                    fPushRatio = oBrain.WAFL_ACUPushRatio
                end
                fRatio = fRatio * fPushRatio
            elseif GetGameTimeSeconds() < (DP_Cfg.AcuLateGameSeconds or 1200) then
                fRatio = fRatio * 1.5  -- debut de partie : un peu plus de marge
            end
            if iEnemy > 0 and iEnemy > iAlly * fRatio then
                return 'menace ennemie ' .. math.floor(iEnemy) .. ' > alliee ' .. math.floor(iAlly)
            end
            return nil
        end

        local DP_OrigWantToRun = DoesACUWantToRun
        function DoesACUWantToRun(iPlateau, iLandZone, tLZData, tLZTeamData, oACU)
            local bRun = DP_OrigWantToRun(iPlateau, iLandZone, tLZData, tLZTeamData, oACU)
            if bRun then return bRun end
            local ok, sWhy = pcall(ExtraReasonToRun, tLZTeamData, oACU)
            if ok and sWhy then
                local iNow = GetGameTimeSeconds()
                local iId = oACU.EntityId or 0
                if DP_Cfg.Debug or (tLastRunLog[iId] or -100) + 30 <= iNow then
                    tLastRunLog[iId] = iNow
                    local sNick = '?'
                    pcall(function() sNick = oACU:GetAIBrain().Nickname end)
                    LOG(PREFIX .. 'ACU ' .. tostring(sNick) .. ' se replie (' .. sWhy .. ')')
                end
                return true
            end
            return bRun
        end

        ------------------------------------------------------------------
        -- 4) pas de suicide sur un ACU ennemi (v4)
        ------------------------------------------------------------------
        if DP_Cfg.AcuNoSuicide then
            local tSuicideLog = {}
            local function NoteBlocked(oACU, sWhat)
                local iId = (oACU and oACU.EntityId) or 0
                local iNow = GetGameTimeSeconds()
                if (tSuicideLog[iId] or -100) + 60 <= iNow then
                    tSuicideLog[iId] = iNow
                    local sNick = '?'
                    pcall(function() sNick = oACU:GetAIBrain().Nickname end)
                    LOG(PREFIX .. 'ACU ' .. tostring(sNick) .. ' : ' .. sWhat .. ' bloque (AcuNoSuicide)')
                end
            end
            local DP_OrigSuicide = DoesACUWantToSuicideIntoEnemyACU
            function DoesACUWantToSuicideIntoEnemyACU(oACU, iTeam, iPlateauOrZero, iLandOrWaterZone, tLZOrWZTeamData)
                local bWanted = DP_OrigSuicide(oACU, iTeam, iPlateauOrZero, iLandOrWaterZone, tLZOrWZTeamData)
                if oACU then oACU[refbACUSnipeModeActive] = false end
                if bWanted then NoteBlocked(oACU, 'suicide sur ACU ennemi') end
                return false
            end
            function SuicideACUIntoSnipeTarget(oACU, oSnipeTarget)
                if oACU then oACU[refbACUSnipeModeActive] = false end
                NoteBlocked(oACU, 'charge snipe')
                return nil
            end
            function HaveACUSnipeAction(oACU, iTeam, iPlateauOrZero, iLandOrWaterZone, tLZOrWZData, tLZOrWZTeamData)
                return false
            end
        end

        LOG(PREFIX .. 'securite ACU active (seuil ' .. tostring(DP_Cfg.AcuMinUpgradesToPush)
            .. ' upgrades, fuite < ' .. tostring(DP_Cfg.AcuFleeHealthShield) .. ')')
    end
end
