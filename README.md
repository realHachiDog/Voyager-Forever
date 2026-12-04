# Voyager: Forever

Live, zero-chat, zero-dependency P2P timetables for **Boats, Zeppelins, Airships & the Deeprun Tram** in **World of Warcraft: Forever (`16001`)**.

## Features
- **Zero-Effort Local Calibration:** Simply ride or board any transport — Voyager automatically calibrates exact millisecond cycle phases using consensus clustering (`GetServerTime()`).
- **100% Invisible P2P Epidemic Sync (`VYF1`):** Shares live schedules across `GUILD`, `PARTY`/`RAID`, `YELL` (3-hop city waves), `WHISPER`, and `BNSendGameData` (cross-layer & cross-faction bridge) with zero chat messages, zero chat bubbles, and zero custom channel slots.
- **Anti-Drift & Self-Healing:** 2-hour TTL (`FRESH` / `STALE` / `EXPIRED`), silent drift zeroing, Echo-Confirmed Store-Carry-Forward for isolated docks (Durotar/Tirisfal towers & Stormwind Harbor), and `/vf drift` period telemetry.
- **City Timetable Card & Ride Timer Bar:** Draggable departure board with live 1s countdowns, walking/mounted ETA, catchability badges, and a Deeprun Tram Track 1/2 platform indicator.
- **OpenMapAPI v5 & Native World Map Support:** Live ticking boat/zeppelin hover tooltips in OpenMap, plus clean native World Map dock pins when OpenMap is not installed.
- **Public Lua API (`_G.VoyagerForeverAPI` v1):** Safe read-only API for WeakAuras and companion addons.
- **Zero External Libraries:** Pure Lua 5.1 + native WoW `16001` APIs (`C_EncodingUtil`).

## Slash Commands
- `/vf` or `/voyager` — Toggle the City Timetable Card
- `/vf status` — Show calibrated routes, freshness, and network stats
- `/vf drift` — Show measured per-cycle server drift telemetry (from local Tier 1 observations ≥ 1h apart)
- `/vf reset` — Reset Timetable Card & Timer Bar positions

## License & Third-Party Credits
Licensed under **GNU GPL-3.0**. Static transport route geometry and cycle models incorporate community data from **CMaNGOS** and **Polestar** (GPL-3.0).
