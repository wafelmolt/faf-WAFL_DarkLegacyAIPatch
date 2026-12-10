# Changelog

## v10 (non figée)
- Diagnostic : `AcuOrderTrace` (M28Config.lua, actif) enveloppe les fonctions `IssueTracked*` de M28Orders et note, pour les ACU seulement, quelle fonction M28 (fichier:ligne, description) a émis chaque ordre dans `oUnit.WAFL_OrderLog`. LLM Commander l'ajoute à sa trace `acu_cmd`. Aucune décision modifiée. Raison : les ACU alternent surcharge et repli vers la base toutes les ~2 s, même sans LLM Commander (parties 28248271, 28248547).
- CI : vérifie que tous les `.lua` du mod se chargent sous Lua 5.0 (version du moteur de FA, compilée depuis lua/lua tag v5.0) avec `tools/check_lua50.sh`.
- SNAPSHOT 20261207 : les IA DLAI construisent des stations de recherche [WAFL] (StationBuild/StationMax… dans M28Config.lua) ; un ingénieur M28 libre reçoit l'ordre via M28Orders.IssueTrackedBuild + refbSpecialMicroActive. Non testé en jeu.
- Dons de mex conditionnels, signal allié refusé < 1:4, leviers LLM Commander (WAFL_ACUPushUntil, WAFL_EcoUntil).
- Historique détaillé avant import : voir ETAT.md du projet Mods FAF.
