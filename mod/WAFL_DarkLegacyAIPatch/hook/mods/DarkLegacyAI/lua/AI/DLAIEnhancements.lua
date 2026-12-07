--------------------------------------------------------------------------------
-- DarkLegacyAI Coop Patch - v2
-- Hook de /mods/DarkLegacyAI/lua/AI/DLAIEnhancements.lua : upgrades d'ACU.
--
-- M28 prend toujours la 1re entree de la liste (reftPreferredUpgrades[1])
-- et recalcule la liste toutes les 30 s dans le meme ordre. Avec
-- ResearchMode, une upgrade de niveau 2 demande la recherche tier2 et une
-- de niveau 3+ la recherche tier3 (IsEnhanceBlocked). Si la 1re entree
-- est bloquee, l'ACU ne prend plus rien : c'est ce qui laisse les ACU IA
-- a 1-2 upgrades pendant que ceux des joueurs prennent tout l'arbre.
--
-- Le patch, apres BuildACUPath de DLAI :
--   1. met en tete les upgrades dont la prochaine etape est faisable
--      maintenant (ordre du kit conserve), les bloquees passent derriere ;
--   2. economie faible : les etapes tres cheres (RAS a 12 800 de masse...)
--      passent apres les etapes abordables ;
--   3. Legacy ACU (G*L0001) : ajoute en fin de liste tout le reste de
--      l'arbre, du moins cher au plus cher, pour que l'ACU continue de
--      monter une fois le kit du style termine.
--------------------------------------------------------------------------------
do
    local DP_Cfg = import('/mods/DarkLegacyAI/lua/M28Config.lua').DLAIPatchCfg or {}
    local DP_Economy = import('/mods/DarkLegacyAI/lua/AI/M28Economy.lua')
    local PREFIX = '[DLAIPatch] '

    local DP_RM = false -- false = pas encore cherche, nil = absent
    local function ResearchControl()
        if DP_RM == false then
            DP_RM = nil
            local M = rawget(_G, 'RSR_Control')
            if type(M) ~= 'table' then
                local ok, mod = pcall(import, '/mods/researchmode/modules/sim/control.lua')
                if ok then M = mod end
            end
            if type(M) == 'table' and type(M.IsEnhanceBlocked) == 'function' then
                DP_RM = M
            end
        end
        return DP_RM
    end

    local function Has(oACU, s)
        local ok, b = pcall(function() return oACU:HasEnhancement(s) end)
        return ok and b
    end

    -- etape la plus proche de la racine qui manque encore pour obtenir s
    local function NextMissingStep(oACU, tEnh, s)
        local cur, missing, guard = s, nil, 0
        while cur and guard < 12 do
            if Has(oACU, cur) then break end
            missing = cur
            local e = tEnh[cur]
            cur = e and e.Prerequisite
            guard = guard + 1
        end
        return missing
    end

    local function IsBlocked(RM, iArmy, tEnh, sStep)
        if not RM or not sStep then return false end
        local ok, b = pcall(RM.IsEnhanceBlocked, iArmy, sStep, tEnh[sStep])
        return ok and b == true
    end

    local function StepCost(tEnh, s)
        local e = tEnh[s]
        return (e and e.BuildCostMass) or 0
    end

    local tLastLog = {}

    local DP_OrigBuildACUPath = BuildACUPath
    function BuildACUPath(aiBrain, oACU)
        local tPath = DP_OrigBuildACUPath(aiBrain, oACU)
        if not DP_Cfg.AcuUpgradeFix then return tPath end
        local ok, tNew = pcall(function()
            local oBP = oACU:GetBlueprint()
            local tEnh = oBP and oBP.Enhancements
            if not tEnh then return tPath end
            local sId = string.lower(oACU.UnitId or '')
            local bLegacy = string.find(sId, '^g[eras]l0001$') ~= nil

            -- liste de depart : kit DLAI
            local tList, tSeen = {}, {}
            -- nil = depart sous l'eau / pas de chemin terrestre : M28 de base
            if not tPath then return tPath end
            for i = 1, table.getn(tPath) do
                if not tSeen[tPath[i]] then
                    tSeen[tPath[i]] = true
                    table.insert(tList, tPath[i])
                end
            end

            -- 3. reste de l'arbre Legacy ACU, du moins cher au plus cher
            if bLegacy and DP_Cfg.AcuFullTree then
                local tRest = {}
                for k, v in pairs(tEnh) do
                    if type(k) == 'string' and type(v) == 'table' and v.BuildCostMass
                        and not tSeen[k] and string.sub(k, 1, 6) ~= 'Remove' then
                        table.insert(tRest, k)
                    end
                end
                -- tri total (cout puis nom) : meme ordre sur toutes les machines,
                -- quel que soit l'ordre de pairs()
                table.sort(tRest, function(a, b)
                    local ca, cb = StepCost(tEnh, a), StepCost(tEnh, b)
                    if ca ~= cb then return ca < cb end
                    return a < b
                end)
                for i = 1, table.getn(tRest) do
                    tSeen[tRest[i]] = true
                    table.insert(tList, tRest[i])
                end
            end
            if table.getn(tList) == 0 then return tPath end

            -- 1. + 2. tri : faisable/abordable, faisable/cher, bloque
            local RM = ResearchControl()
            local iArmy = aiBrain:GetArmyIndex()
            local iMass = aiBrain[DP_Economy.refiGrossMassBaseIncome] or 0
            local bPoor = iMass < (DP_Cfg.AcuPoorMassIncome or 12)
            local iExpensive = DP_Cfg.AcuExpensiveStepMass or 8000
            local tNow, tPricey, tLater = {}, {}, {}
            for i = 1, table.getn(tList) do
                local s = tList[i]
                local sStep = NextMissingStep(oACU, tEnh, s)
                if sStep == nil then
                    -- deja possedee : retiree (M28 recalcule la liste
                    -- quand la 1re entree est deja possedee)
                elseif IsBlocked(RM, iArmy, tEnh, sStep) then
                    table.insert(tLater, s)
                elseif bPoor and StepCost(tEnh, sStep) > iExpensive then
                    table.insert(tPricey, s)
                else
                    table.insert(tNow, s)
                end
            end
            -- 4. debut de partie : l'ACU a peu de PV (puissant mais fragile, cible des blobs rapides et des
            --    ACU kamikazes). Les ameliorations de PV, de bouclier ou de regeneration FAISABLES passent
            --    avant les autres jusqu'a AcuHpFirstSeconds ; ordre relatif conserve.
            if GetGameTimeSeconds() < (DP_Cfg.AcuHpFirstSeconds or 1200) and table.getn(tNow) > 1 then
                local tHp, tRest = {}, {}
                for i = 1, table.getn(tNow) do
                    local s = tNow[i]
                    local e = tEnh[NextMissingStep(oACU, tEnh, s) or s] or {}
                    local bHp = e.NewHealth ~= nil or e.NewRegenRate ~= nil or e.ShieldMaxHealth ~= nil
                        or e.ACUAddHealth ~= nil or string.find(string.lower(s), 'armor', 1, true) ~= nil
                        or string.find(string.lower(s), 'damagestab', 1, true) ~= nil
                        or string.find(string.lower(s), 'shield', 1, true) ~= nil
                    table.insert(bHp and tHp or tRest, s)
                end
                tNow = {}
                for i = 1, table.getn(tHp) do table.insert(tNow, tHp[i]) end
                for i = 1, table.getn(tRest) do table.insert(tNow, tRest[i]) end
            end
            local tOut = {}
            for i = 1, table.getn(tNow) do table.insert(tOut, tNow[i]) end
            for i = 1, table.getn(tPricey) do table.insert(tOut, tPricey[i]) end
            for i = 1, table.getn(tLater) do table.insert(tOut, tLater[i]) end

            local sKey = tostring(oACU.EntityId)
            local sSig = table.getn(tNow) .. '/' .. table.getn(tPricey) .. '/' .. table.getn(tLater) .. ':' .. tostring(tOut[1])
            if DP_Cfg.Debug or tLastLog[sKey] ~= sSig then
                tLastLog[sKey] = sSig
                LOG(PREFIX .. 'upgrades ACU ' .. tostring(aiBrain.Nickname) .. ' ' .. sId
                    .. ' : ' .. table.getn(tNow) .. ' faisables, ' .. table.getn(tPricey) .. ' trop cheres, '
                    .. table.getn(tLater) .. ' bloquees par la recherche ; suivante = ' .. tostring(tOut[1]))
            end
            return tOut
        end)
        if ok then return tNew end
        LOG(PREFIX .. 'erreur tri upgrades ACU (liste DLAI conservee) : ' .. tostring(tNew))
        return tPath
    end
end
