# Changelog

## v12 (non figée)
- Graphe d'états ACU : la fuite (RUN) l'emporte désormais sur l'OC. Un OC émis après l'ordre de fuite dans le même cycle M28 passait et vidait la file, annulant le repli (partie 28266701, audit_trace : `Move:Runa` + `OC` toutes les 2 s, ACU à 100 % PV au contact d'une cinquantaine d'ennemis, mort 6 s après le début de la perte de PV ; même schéma pour le second ACU). L'OC est ignoré tant que l'état est RUN ; il repasse dès que la menace a disparu. Non testé en jeu.

## v11
- Graphe d'états ACU : la surcharge (OC) devient un état. Tant qu'une OC est en cours, les ordres de recul/approche/zone/récupération du même cycle M28 sont rejetés (partie 28250491 : ACUKit et OC alternaient toutes les 2 s). Levé quand la file est vide ou la menace partie ; la fuite reste prioritaire. Pas testé en jeu.
- CI : l'artefact de build contient le dossier du mod, plus un zip dans le zip de GitHub (le zip de release est inchangé).
- Graphe d'états de l'ACU (`AcuStateGraph`, `AcuKiteMargin` dans M28Config.lua, actif) : les ordres d'ACU passant par `IssueTracked*` sont filtrés par une machine à états pilotée par événements (TRAVAIL, TRAJET, ATTAQUE, RECUL, FUITE, ECO, SURCHARGE), sans minuteur. Supprime l'alternance recul/approche à la limite de portée, le changement de zone en boucle (verrou de zone jusqu'à l'arrivée/file vide) et les conflits récupération/trajet ; FUITE et SURCHARGE passent toujours. Schéma : docs/acu-state-graph.puml. Unités non-ACU : une lecture de table. Banc (Lua 5.0, ns/appel) : non-ACU 1100 -> ~80, ACU ~600-700. Seuils = valeurs de départ ; pas testé en jeu.
- Diagnostic : `AcuOrderTrace` (M28Config.lua, actif) enveloppe les fonctions `IssueTracked*` de M28Orders et note, pour les ACU seulement, quelle fonction M28 (fichier:ligne, description) a émis chaque ordre dans `oUnit.WAFL_OrderLog`. LLM Commander l'ajoute à sa trace `acu_cmd`. Aucune décision modifiée. Raison : les ACU alternent surcharge et repli vers la base toutes les ~2 s, même sans LLM Commander (parties 28248271, 28248547).

## v10
- CI : vérifie que tous les `.lua` du mod se chargent sous Lua 5.0 (version du moteur de FA, compilée depuis lua/lua tag v5.0) avec `tools/check_lua50.sh`.
- SNAPSHOT 20261207 : les IA DLAI construisent des stations de recherche [WAFL] (StationBuild/StationMax… dans M28Config.lua) ; un ingénieur M28 libre reçoit l'ordre via M28Orders.IssueTrackedBuild + refbSpecialMicroActive. Non testé en jeu.
- Dons de mex conditionnels, signal allié refusé < 1:4, leviers LLM Commander (WAFL_ACUPushUntil, WAFL_EcoUntil).
- Historique détaillé avant import : voir ETAT.md du projet Mods FAF.
