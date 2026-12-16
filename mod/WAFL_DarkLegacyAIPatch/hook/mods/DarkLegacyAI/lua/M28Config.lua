--------------------------------------------------------------------------------
-- DarkLegacyAI Coop Patch - v7
-- Hook de /mods/DarkLegacyAI/lua/M28Config.lua (ajoute a la fin du fichier).
--
-- Tous les reglages du patch sont ici. Les autres hooks les lisent via
-- import('/mods/DarkLegacyAI/lua/M28Config.lua').DLAIPatchCfg
--------------------------------------------------------------------------------
DLAIPatchCfg = {
    -- DLAI v27 a coupe tout le combat de M28 (M28VanillaUnitControl = true) :
    -- plus de repli, de regroupement, de defense de zone, d'AA mobile,
    -- de gestion aerienne et navale. Les unites partent par paquets de 6+
    -- toutes les 45 s vers la base ennemie (88 % des vagues expirent sans
    -- arriver dans le log du 29/11).
    -- true = on rend la main a M28 (et la passe "vanilla" DLAI s'arrete).
    RestoreM28Combat     = true,

    -- ACU
    AcuSafety            = true,  -- active les regles ci-dessous
    AcuNeverForceAggro   = true,  -- ignore bACUAggressive (style rush) qui
                                  -- remettait l'ACU en attaque a >= 50 % de vie
    AcuMinUpgradesToPush = 3,     -- upgrades terminees avant de pousser (DLAI : 1 a 3)
    AcuFleeHealthShield  = 0.60,  -- fuite sous 60 % (vie + bouclier) avec ennemis proches
    AcuLateGameSeconds   = 1200,  -- apres 20 min : l'ACU ne reste pas dans une zone
    AcuLateThreatRatio   = 1.0,   -- ou la menace ennemie depasse celle des allies x ratio
    AcuRefuge            = true,  -- v13 : une fuite d'ACU va au refuge pose par LLM Commander (brain.WAFL_Refuge), base la plus proche sinon
    AcuLeash             = 60,    -- distance (unites) au-dela de laquelle un ACU qui a un refuge n'a plus le droit de s'en eloigner (hors attaque, fuite, OC)
    AcuTimeToDeath       = true,  -- v13 : fuite quand le temps avant mort estime (PV+bouclier / degats subis par s)
                                  -- est inferieur au temps pour rejoindre une zone sure, sauf si l'ACU peut tuer
                                  -- ses assaillants avant (DPS de l'ACU + allies de la zone)
    AcuEscapeMargin      = 1.5,   -- marge de securite sur le temps de fuite (temps avant mort < fuite x marge)
    AcuSafeDistance      = 30,    -- a moins de cette distance d'une base alliee, l'ACU est considere en zone sure
    AcuPushThreatRatio   = 3.0,   -- 07/12 : levier acu de LLM Commander (WAFL_ACUPushUntil) : fuite
                                  -- seulement si menace ennemie > alliee x ce ratio (PV bas : inchange)
    AcuHpFirstSeconds    = 1200,  -- avant 20 min, les ameliorations de PV/bouclier/regeneration faisables
                                  -- passent en tete de la liste d'upgrades de l'ACU
    AcuPushMinUpgrades   = 1,     -- ... et seuil d'upgrades avant de pousser
    AcuOrderTrace        = true,  -- diagnostic: journal of the M28 orders given to ACUs (hook AI/M28Orders.lua)
    AcuStateGraph        = true,  -- ACU order state graph: drops contradictory M28 orders (hook AI/M28Orders.lua)
    AcuKiteMargin        = 12,    -- distance hysteresis (game units) between ACU kite and approach
    AcuNoSuicide         = true,  -- v4 : jamais de charge-suicide sur un ACU ennemi
                                  -- (l'explosion tue aussi les ACU allies proches)

    -- Upgrades d'ACU (v2)
    AcuUpgradeFix        = true,  -- les upgrades faisables (recherche ResearchMode)
                                  -- passent avant les bloquees
    AcuFullTree          = true,  -- Legacy ACU : tout l'arbre apres le kit du style
    AcuPoorMassIncome    = 12,    -- sous ce revenu de masse/s ...
    AcuExpensiveStepMass = 8000,  -- ... les etapes plus cheres passent apres

    -- Bonus de recherche IA : options de lobby DLAIP_AiRpBonus / DLAIP_AiRpTarget
    -- (section AI Options), voir hook/lua/simInit.lua

    -- Minimum naval (v5) : option de lobby DLAIP_NavyFloor (allies / all / off)
    NavyMinEnemyMass     = 1500,  -- flotte ennemie minimale (masse) pour reagir
    NavyRatio            = 1.0,   -- priorise la marine si ennemie > equipe x ratio
    NavyMinEnemySubMass  = 600,   -- sous-marins ennemis minimum (masse)
    NavyAntiSubRatio     = 1.0,   -- anti-sous-marin si equipe < sous-marins ennemis x ratio

    -- Unites de soutien (v10-SNAPSHOT) : boucliers et stealth mobiles suivent
    -- l'armee de l'IA elle-meme (unites de combat terrestres T2+), plus son
    -- economie. Au-dela du ratio, l'usine passe au choix suivant de M28.
    SupportCap           = true,
    ShieldPerCombat      = 6,     -- 1 bouclier mobile pour 6 unites de combat T2+
    StealthPerCombat     = 8,     -- 1 stealth mobile pour 8 unites de combat T2+
    SupportMinimum       = 2,     -- toujours autorises jusqu'a 2 de chaque

    -- Don des extracteurs et hydros (v10-SNAPSHOT) : option de lobby
    -- DLAIP_MexShare (on / off), voir hook/mods/DarkLegacyAI/lua/AI/M28Engineer.lua
    -- Le batiment de l'IA est converti dans la faction du joueur (+ stockages adjacents).
    ShareStartSeconds    = 300,   -- pas de don avant 5 min
    ShareInterval        = 30,    -- une passe toutes les 30 s (1 don max par equipe)
    ShareMinGap          = 2,     -- l'IA en a au moins 2 de plus que l'humain
    ShareKeepCoreRadius  = 50,    -- l'IA garde ce qui est a moins de 50 de sa base
    ShareSafeRadius      = 60,    -- pas de don avec un ennemi a moins de 60
    ShareMaxMassCost     = 6000,  -- jamais au-dela (T3 vanilla = 4600 ; Infinite Mass Extractors exclus)
    ShareRiseWindow      = 60,    -- le don exige un revenu masse du donneur en hausse sur >= 60 s...
    ShareRiseMinPct      = 5,     -- ...d'au moins 5 %
    ShareNeedStoredMax   = 0.10,  -- ...ou un receveur a sec (stock masse < 10 %) et au revenu < 60 % de celui du donneur
    ShareNeedIncomeRatio = 0.6,
    -- stations de recherche [WAFL] posees par les IA (M28Engineer.lua)
    StationBuild         = true,  -- false = IA sans stations
    StationStartSeconds  = 240,   -- pas avant 4 min
    StationInterval      = 20,    -- une passe toutes les 20 s
    StationRetry         = 90,    -- 90 s mini entre deux ordres d'une meme IA
    StationMaxSeconds    = 150,   -- l'ingenieur est rendu a M28 au plus tard apres 150 s
    StationMax           = 3,     -- stations T1 max par IA (amelioration en T2 hors perimetre)
    StationMinEnergy     = 0.7,   -- stock d'energie >= 70 %
    StationMinMass       = 0.15,  -- stock de masse >= 15 %
    SignalMinRatio       = 0.25,  -- signal allie humain refuse si notre armee < 1/4 de l'ennemie

    Debug                = false, -- logs detailles
}

if DLAIPatchCfg.RestoreM28Combat then
    M28VanillaUnitControl = false
end

LOG('[DLAIPatch] v10-SNAPSHOT charge : combat M28 ' .. (DLAIPatchCfg.RestoreM28Combat and 'RALLUME' or 'laisse coupe')
    .. ', securite ACU ' .. tostring(DLAIPatchCfg.AcuSafety))
