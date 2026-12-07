-- DarkLegacyAI Coop Patch - options de lobby (section "AI Options").
-- "default" = index dans values (1 = premier). FAF enregistre le texte de
-- la valeur dans ScenarioInfo.Options ; le sim accepte aussi l'index.
AIOpts = {
    {
        default = 1,
        label = "DLAIPatch : bonus de recherche IA",
        help = "Points de recherche (ResearchMode) en plus pour les IA, en % de leur revenu de recherche normal (masse/s x coefficient RM). 0 = aucun bonus. Sans effet en économie RM 'resources'.",
        key = 'DLAIP_AiRpBonus',
        value_text = "+%s %%",
        value_help = "Bonus de recherche IA : +%s %%",
        values = {
            '0', '25', '50', '100',
        },
    },
    {
        default = 1,
        label = "DLAIPatch : IA concernées par le bonus",
        help = "enemies = IA ennemies des joueurs humains. allies = IA alliées des joueurs. all = toutes les IA.",
        key = 'DLAIP_AiRpTarget',
        value_text = "%s",
        value_help = "Bonus de recherche pour : %s",
        values = {
            'enemies', 'allies', 'all',
        },
    },
    {
        default = 1,
        label = "DLAIPatch : minimum naval des IA",
        help = "Quand la flotte ennemie dépasse celle de l'équipe (joueurs compris), l'IA priorise la marine ; quand l'ennemi a des sous-marins et que l'équipe manque d'anti-sous-marin, une unité navale sur deux devient anti-sous-marine. allies = IA alliées des joueurs seulement. all = toutes les IA. off = désactivé.",
        key = 'DLAIP_NavyFloor',
        value_text = "%s",
        value_help = "Minimum naval : %s",
        values = {
            'allies', 'all', 'off',
        },
    },
    {
        default = 1,
        label = "DLAIPatch : don des extracteurs",
        help = "Quand une IA alliée a nettement plus d'extracteurs (ou d'hydros) qu'un coéquipier humain, elle lui donne celui qui est le plus proche de sa base, converti dans sa faction (tier limité à sa recherche), avec les stockages adjacents. on = actif. off = désactivé.",
        key = 'DLAIP_MexShare',
        value_text = "%s",
        value_help = "Don des extracteurs : %s",
        values = {
            'on', 'off',
        },
    },
}
