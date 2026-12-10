[Français](README.fr.md)

# [WAFL] DarkLegacyAI Coop Patch

Patch for DarkLegacyAI (M28) for FAF co-op, by Wafèlmolt: hooks only, the original mod is not modified.

- M28 combat re-enabled, more cautious ACUs, ACU upgrades compatible with ResearchMode
- AI research bonus (lobby option, off by default)
- gifting of mass extractors and hydros to human teammates (faction conversion)
- construction of [WAFL] research stations by the AIs
- `acu` / `eco` levers for LLM Commander

Source: `mod/WAFL_DarkLegacyAIPatch/` (install this folder in `mods/`). Settings: `hook/mods/DarkLegacyAI/lua/M28Config.lua`.
Version: `version` in `mod_info.lua`. Unvalidated archives are `vN-SNAPSHOT.yyyymmdd+SHA` (CI: run artifact).

## Credits
- **Dark Legacy** and **Research Mode**: by lllDarkSidelll (DarkSide), original author; used with their permission, with attribution.
- **DarkLegacyAI (DLAI)**: DarkSide's fork of GongAI / M28AI (CC BY-NC-SA 4.0); credit goes to the authors of GongAI and M28AI as well.

## License
CC BY-NC-SA 4.0, see `LICENSE`: this patch targets DarkLegacyAI (CC BY-NC-SA 4.0), so it is not MIT. Copyright (c) 2026 Wafèlmolt.
