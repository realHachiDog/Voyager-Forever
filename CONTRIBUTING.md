# Contributing to Voyager: Forever

Thank you for helping improve **Voyager: Forever**! Whether you are reporting a bug, fixing a translation, or opening a pull request, please follow the guidelines below.

## Core Principles

1. **Zero External Libraries:**
   - Do **not** add external WoW libraries (`Ace3`, `LibStub`, `LibDeflate`, `CallbackHandler`, etc.).
   - Use pure **Lua 5.1** and native **WoW: Forever (`16001`)** APIs only.
   - Optional third-party addon integrations (Quartz, ElvUI, InFlight, GuildLedger_Nav, Polestar, Leatrix Maps, Mapster, LDB) must always remain strictly runtime-detected and non-required.

2. **Localization Parity (11 Locales):**
   - All user-facing strings live under `Locales/*.lua`.
   - When adding, renaming, or removing a localization key in `Locales/enUS.lua`, keep **exact key parity** across all 11 locale files.
   - Translation fixes and improvements are always welcome!

3. **Respect Secret Values & Taint Rules:**
   - On WoW: Forever (`16001`), certain API values may be protected or returned as secret values. Guard string/comparison operations safely and avoid tainting Blizzard UI frames.

## Testing Changes In-Game

Before opening a pull request:

1. Reload the UI (`/reload`) on **WoW: Forever (`16001`)** and check for Lua errors (e.g., via BugSack / BugGrabber).
2. Test the affected feature in the game world (boat/zeppelin dock, Deeprun Tram, Flight Master, world map, or Settings window).
3. If your change touches an optional integration (Quartz, ElvUI/Tukui, InFlight, GuildLedger_Nav, Polestar, Leatrix Maps, Mapster), verify behavior both **with** and **without** that addon loaded.

## Opening a Pull Request

- Keep PRs focused on one bug fix, translation update, or feature at a time.
- Do not commit local screenshots, logos, build artifacts, or editor configs (`.vscode/`, `z_asset/`).
- Complete the checklist in the PR template and briefly describe how you tested the change.

## Reporting Bugs & Suggesting Features

Please use the provided **Issue Templates** under the **Issues** tab so reports include the addon version, active integrations, reproduction steps, and any Lua error trace.
