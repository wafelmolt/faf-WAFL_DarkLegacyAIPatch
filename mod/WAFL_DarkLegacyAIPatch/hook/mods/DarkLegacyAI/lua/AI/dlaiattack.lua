--------------------------------------------------------------------------------
-- DarkLegacyAI Coop Patch - v10 (snapshot 07/12)
-- Hook de /mods/DarkLegacyAI/lua/AI/dlaiattack.lua : duree de garde d'un ordre.
--
-- PingOrder(aiBrain, tPos, sOrder) fixe en dur iHold = 150 s pour 'hold' et
-- 'defend' : le poing arrive, patrouille sur place 150 s sans chasser. Chaque
-- ordre defendre/tenir de LLM Commander immobilisait donc le groupe d'attaque
-- (game_28215468 : 63 ordres, 0 frappe).
--
-- 4e argument optionnel : iHoldOverride (secondes). Sans lui, comportement
-- inchange (150 s : pings des joueurs humains). Un 2e ordre pendant une garde
-- remplace l'etat du poing (LaunchFist prend aussi les unites deja marquees
-- pour un signal), donc la garde precedente s'arrete.
-- tFists et LaunchFist sont des locaux du fichier d'origine : on atteint
-- tFists par debug.getupvalue ; si indisponible, la duree reste 150 s.
--------------------------------------------------------------------------------
do
    local PREFIX = '[DLAIPatch] '
    local fOrig = PingOrder
    local tFistsRef = false -- false = pas encore cherche, nil = introuvable

    local function FindFists()
        if tFistsRef ~= false then return tFistsRef end
        tFistsRef = nil
        pcall(function()
            local fGet = debug and debug.getupvalue
            if not fGet then return end
            local fLaunch
            for i = 1, 60 do
                local sName, v = fGet(fOrig, i)
                if sName == nil then break end
                if sName == 'LaunchFist' then fLaunch = v break end
            end
            if not fLaunch then return end
            for i = 1, 200 do
                local sName, v = fGet(fLaunch, i)
                if sName == nil then break end
                if sName == 'tFists' and type(v) == 'table' then tFistsRef = v return end
            end
        end)
        if tFistsRef == nil then
            LOG(PREFIX .. 'garde des ordres : tFists inaccessible, duree par defaut (150 s)')
        end
        return tFistsRef
    end

    -- 07/12 (partie 28232936) : 7 poings 'ALLY SIGNAL' de 4-6 unites contre
    -- 27-150 ennemis. DLAI ne refuse qu'a 15 % ; on refuse a < SignalMinRatio
    -- (1:4). Seuls les pings humains (sans 4e argument) : les ordres de
    -- LLM Commander (4e argument) ne sont pas touches.
    local function Outgunned(aiBrain)
        local iOur, iEnemy = 0, 0
        local cat = categories.LAND * categories.MOBILE - categories.ENGINEER
        local iMe = aiBrain:GetArmyIndex()
        iOur = aiBrain:GetCurrentUnits(cat)
        for _, b in ArmyBrains do
            local i = b:GetArmyIndex()
            if i ~= iMe and not b:IsDefeated() and not (ArmyIsCivilian and ArmyIsCivilian(i))
                and (b.M28Team or i) ~= (aiBrain.M28Team or iMe) and IsEnemy(iMe, i) then
                iEnemy = iEnemy + b:GetCurrentUnits(cat)
            end
        end
        local fMin = (import('/mods/DarkLegacyAI/lua/M28Config.lua').DLAIPatchCfg or {}).SignalMinRatio or 0.25
        return iEnemy > 0 and iOur < iEnemy * fMin, iOur, iEnemy
    end

    if type(fOrig) == 'function' then
        function PingOrder(aiBrain, tPos, sOrder, iHoldOverride)
            if iHoldOverride == nil then
                -- levier eco de LLM Commander (WAFL_EcoUntil) : pas de poing sur signal d'allie
                -- pendant la priorite economie (groupes sacrifies en petits paquets, 07/12)
                local iEco = aiBrain.WAFL_EcoUntil
                if iEco ~= nil and iEco > GetGameTimeSeconds() then
                    LOG(PREFIX .. 'signal allie refuse : ' .. (aiBrain.Nickname or 'IA') .. ' en priorite economie')
                    return false
                end
                local bOk, bOut, iOur, iEnemy = pcall(Outgunned, aiBrain)
                if bOk and bOut then
                    LOG(PREFIX .. 'signal allie refuse : ' .. (aiBrain.Nickname or 'IA') .. ' armee ' .. tostring(iOur)
                        .. ' vs ennemi ' .. tostring(iEnemy) .. ' (< 1:4)')
                    return false
                end
            end
            local bSent = fOrig(aiBrain, tPos, sOrder)
            if bSent == true and type(iHoldOverride) == 'number' and iHoldOverride > 0 then
                pcall(function()
                    local tFists = FindFists()
                    local tState = tFists and tFists[aiBrain:GetArmyIndex()]
                    if tState and tState.iHold ~= nil and tState.holdUntil == nil then
                        tState.iHold = iHoldOverride
                        LOG(PREFIX .. 'garde : ' .. (aiBrain.Nickname or 'IA')
                            .. ' tient ' .. iHoldOverride .. ' s (au lieu de 150)')
                    end
                end)
            end
            return bSent
        end
    end
end
