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
        -- 2b) v13 : fuite par temps avant mort estime
        --     (parties 28265575 / 28266701 / 28271025 : 4 ACU sur 4 morts sans ordre de fuite, les PV
        --      restent pleins pendant que le bouclier fond, puis 100 % -> 0 en 10 a 25 s)
        ------------------------------------------------------------------
        -- Logique pure, sans acces moteur (testee hors jeu, tools/test_acu_ttd.lua).
        --   st      etat par ACU { e = PV+bouclier au dernier releve, t = heure, d = degats subis par s (lisse), run = fuite engagee }
        --   e       PV + bouclier actuels         dps     DPS de l'ACU
        --   enemyHp PV cumules des assaillants armes a portee    allies  part de la zone tenue par les allies (>= 0)
        --   dist    distance a la zone sure       speed   vitesse de l'ACU
        --   margin  marge sur le temps de fuite   safe    distance consideree comme sure
        -- Renvoie un texte (raison) ou nil. Pas de seuil en % de PV : le critere est ttd (e / d) contre le temps
        -- de fuite, donc proportionnel aux PV et boucliers max (via e), au DPS subi (via d) et au DPS de l'ACU.
        function WAFLAcuTtdFlee(st, now, e, dps, enemyHp, allies, dist, speed, margin, safe)
            local dt = now - (st.t or now)
            if dt > 10 then
                -- releve trop ancien (l'ACU n'etait pas evalue : en base, etc.) : on repart de zero, sans estimation
                st.e, st.t, st.d, st.run = e, now, 0, nil
            elseif dt > 0 then
                local lost = math.max(0, (st.e or e) - e) / dt
                -- lissage exponentiel du degat subi (estimateur, pas un delai)
                st.d = (st.d == nil) and lost or (0.5 * st.d + 0.5 * lost)
                st.e = e
                st.t = now
            elseif st.e == nil then
                st.e = e st.t = now st.d = 0
            end
            -- arrivee en zone sure : la fuite est terminee
            if dist <= safe then st.run, st.ttd, st.esc, st.dist = nil, nil, nil, dist return nil end
            -- fuite engagee : on la tient jusqu'a l'arrivee (evite le va-et-vient quand les degats cessent)
            if st.run then return st.run end
            local d = st.d or 0
            st.dist = dist
            if d <= 0 or speed <= 0 then st.ttd, st.esc = nil, nil return nil end
            local ttd = e / d
            local esc = (dist - safe) / speed
            st.ttd, st.esc = ttd, esc
            if ttd >= esc * margin then return nil end
            -- riposte : l'ACU, aide des allies de la zone, detruit-il les assaillants avant de mourir ?
            if dps > 0 and enemyHp > 0 then
                local kill = enemyHp / (dps * (1 + allies))
                if kill * margin <= ttd then return nil end
            end
            st.run = 'temps avant mort ' .. math.floor(ttd) .. ' s < fuite ' .. math.floor(esc) .. ' s x ' .. margin
            return st.run
        end

        ------------------------------------------------------------------
        -- 3) raisons de fuite supplementaires
        ------------------------------------------------------------------
        -- Entrees moteur pour WAFLAcuTtdFlee (pcall : en cas d'erreur, pas de fuite supplementaire)
        local function TtdInputs(tLZTeamData, oACU, iEnemy, iAlly)
            local tBase = tLZTeamData[DP_Map.reftClosestFriendlyBase]
            -- refuge pose par LLM Commander (valide, non expire) : zone sure a la place de la base la plus proche
            local tRef = DP_Cfg.AcuRefuge and oACU:GetAIBrain().WAFL_Refuge
            if tRef and tRef[4] and GetGameTimeSeconds() < tRef[4] then tBase = { tRef[1], 0, tRef[2] } end
            if not tBase then oACU.WAFL_TtdInfo = 'sans base' return nil end
            local tPos = oACU:GetPosition()
            local iDist = math.sqrt((tPos[1] - tBase[1]) * (tPos[1] - tBase[1]) + (tPos[3] - tBase[3]) * (tPos[3] - tBase[3]))
            local iE = DP_UnitInfo.GetUnitCurHealthAndShield(oACU)
            -- DPS : armes directes et indirectes de l'ACU, hors AA, OC et mort (meme formule que l'audit LLM Commander)
            local iDps = 0
            for iW = 1, oACU:GetWeaponCount() do
                local tWB = oACU:GetWeapon(iW):GetBlueprint()
                if tWB and (tWB.Damage or 0) > 0 and not tWB.ManualFire and not tWB.NukeWeapon
                    and tWB.WeaponCategory ~= 'Death' and tWB.WeaponCategory ~= 'Anti Air' and tWB.Label ~= 'OverCharge'
                    and tWB.Label ~= 'DeathWeapon' and tWB.Label ~= 'DeathImpact' then
                    iDps = iDps + tWB.Damage * (tWB.MuzzleSalvoSize or 1) * (tWB.RateOfFire or 1)
                end
            end
            -- PV des assaillants armes dans la zone, a portee de l'ACU x 1,5 (au plus 60 unites)
            local iRange = (oACU[DP_UnitInfo.refiDFRange] or 30) * 1.5
            local iHp, iSeen = 0, 0
            for _, oEn in (tLZTeamData[DP_Map.subrefTEnemyUnits] or {}) do
                if iSeen >= 60 then break end
                if not oEn.Dead and (oEn[DP_UnitInfo.refiDFRange] or 0) > 0 then
                    local tE = oEn:GetPosition()
                    if math.abs(tE[1] - tPos[1]) <= iRange and math.abs(tE[3] - tPos[3]) <= iRange then
                        iHp = iHp + DP_UnitInfo.GetUnitCurHealthAndShield(oEn)
                        iSeen = iSeen + 1
                    end
                end
            end
            local iAllies = math.min(3, iAlly / math.max(iEnemy, 1))
            local iSpeed = (oACU:GetBlueprint().Physics or {}).MaxSpeed or 0
            return iE, iDps, iHp, iAllies, iDist, iSpeed
        end

        function DP_TtdReason(tLZTeamData, oACU, iEnemy, iAlly)
            local bOk, iE, iDps, iHp, iAllies, iDist, iSpeed = pcall(TtdInputs, tLZTeamData, oACU, iEnemy, iAlly)
            if not bOk then
                -- l'erreur est visible une fois par ACU : une fuite qui ne se declenche jamais en silence serait invisible
                oACU.WAFL_TtdInfo = 'erreur'
                if not oACU.WAFL_TtdErrLogged then
                    oACU.WAFL_TtdErrLogged = true
                    LOG(PREFIX .. 'AcuTimeToDeath : erreur ' .. tostring(iE))
                end
                return nil
            end
            if not iE then return nil end
            local tSt = oACU.WAFL_TtdState
            if not tSt then tSt = {} oACU.WAFL_TtdState = tSt end
            local sWhy = WAFLAcuTtdFlee(tSt, GetGameTimeSeconds(), iE, iDps, iHp, iAllies, iDist, iSpeed,
                DP_Cfg.AcuEscapeMargin or 1.5, DP_Cfg.AcuSafeDistance or 30)
            oACU.WAFL_TtdLast = sWhy  -- relu par la trace de LLM Commander
            -- derniere estimation (lue par la trace de LLM Commander) : PV+bouclier, degats/s, temps avant mort,
            -- temps de fuite, distance a la zone sure, riposte (PV assaillants, DPS de l'ACU)
            oACU.WAFL_TtdInfo = 'E=' .. math.floor(iE) .. ' d=' .. math.floor(tSt.d or 0)
                .. ' ttd=' .. (tSt.ttd and math.floor(tSt.ttd) or '-') .. ' esc=' .. (tSt.esc and math.floor(tSt.esc) or '-')
                .. ' dist=' .. math.floor(tSt.dist or iDist) .. ' foeHp=' .. math.floor(iHp) .. ' dps=' .. math.floor(iDps)
            return sWhy
        end

        local function ExtraReasonToRun(tLZTeamData, oACU)
            if not tLZTeamData or not oACU or oACU.Dead then return nil end
            -- en base : les defenses et la logique M28 de base s'en chargent
            if tLZTeamData[DP_Map.subrefLZbCoreBase] then oACU.WAFL_TtdInfo = 'base' return nil end
            -- tentative d'assassinat en cours : on laisse M28 decider
            -- (sauf si les suicides sont interdits)
            if oACU[refbACUSnipeModeActive] and not DP_Cfg.AcuNoSuicide then return nil end

            local iEnemy = tLZTeamData[DP_Map.subrefTThreatEnemyCombatTotal] or 0
            local iAlly = tLZTeamData[DP_Map.subrefLZTThreatAllyCombatTotal] or 0

            -- v13 : temps avant mort estime contre temps de fuite (indifferent aux ennemis dans la zone : les
            -- degats peuvent venir de plus loin, 28271025)
            if DP_Cfg.AcuTimeToDeath then
                local sWhy = DP_TtdReason(tLZTeamData, oACU, iEnemy, iAlly)
                if sWhy then return sWhy end
            end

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
