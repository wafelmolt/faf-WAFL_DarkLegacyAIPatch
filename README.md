# [WAFL] DarkLegacyAI Coop Patch

Patch de DarkLegacyAI (M28) pour la coop FAF, par Wafèlmolt : hooks, le mod d'origine n'est pas modifié.

- combat M28 rallumé, ACU plus prudents, upgrades d'ACU compatibles ResearchMode
- bonus de recherche IA (option de lobby, désactivé par défaut)
- don d'extracteurs et d'hydros aux coéquipiers humains (conversion de faction)
- construction de stations de recherche [WAFL] par les IA
- leviers `acu` / `eco` pour LLM Commander

Source : `mod/WAFL_DarkLegacyAIPatch/` (installer ce dossier dans `mods/`). Réglages : `hook/mods/DarkLegacyAI/lua/M28Config.lua`.
Version : `version` de `mod_info.lua`. Les archives non validées sont `vN-SNAPSHOT.aaaammjj+SHA` (CI : artefact du run).

## License
CC BY-NC-SA 4.0, see `LICENSE`: this patch targets DarkLegacyAI (CC BY-NC-SA 4.0), so it is not MIT. Copyright (c) 2026 Wafèlmolt.

## Credits
- **Dark Legacy** and **Research Mode**: by lllDarkSidelll (DarkSide), original author; used with their permission, with attribution.
- **DarkLegacyAI (DLAI)**: DarkSide's fork of GongAI / M28AI (CC BY-NC-SA 4.0); credit goes to the authors of GongAI and M28AI as well.
