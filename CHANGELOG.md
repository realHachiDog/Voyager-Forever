### Voyager: Forever — v1.0.0

- **Initial Release:** Standalone, zero-dependency, 100% invisible P2P live timetable synchronization for **World of Warcraft: Forever (`16001`)**.
- **Covered Transports:** All Classic & Forever Boats, Zeppelins, Airships (Valanaar Skydocks), and dual-track Deeprun Tram (with automatic sister-track seeding).
- **v1.6 Epidemic Gossip Engine (`VYF1`):**
  - 100% invisible communication over `GUILD`, `PARTY`/`RAID`, `YELL` (~300 yd), `WHISPER`, and `BNSendGameData` (cross-faction & cross-layer bridge).
  - Account-wide Shared DB for zero-packet Alt sync on the same ruleset.
  - 3-Tier Trust Hierarchy (Local Tier 1 with 45m decay, Guild/BNet Tier 2, Public Tier 3 with 2-peer `VERIFIED` quorum & 4-peer emergency post-restart override).
  - Trickle `k = 2` on all `YELL` hops, Pending-Set Delta Coalescing, Contention-Based Geographic Relay (3-hop capital waves), and Echo-Confirmed Store-Carry-Forward for isolated docks (Durotar/Tirisfal Zeppelin towers & Stormwind Harbor).
  - 2-hour hard TTL (`FRESH` / `STALE` / `EXPIRED`), Silent Drift Zeroing (`>= 20 min` newer), and `/vf drift` millisecond period-calibration telemetry.
  - 6 hard transport-layer Circuit Breakers making broadcast storms and infinite loops physically impossible.
- **UI & Map Integrations:**
  - Draggable **City Timetable Card** with live 1s countdowns, walking/mounted ETA, catchability badges, and sighting freshness age.
  - Smooth **Ride & Dock Timer Bar** with **Deeprun Tram Platform Status Pill** (Track 1 / Track 2 swap warning).
  - **OpenMapAPI v5 Integration** (live 1s ticking timetables inside OpenMap Boat/Zeppelin hover tooltips + Show-menu toggle) and native Blizzard World Map dock pins fallback.
- **Public Lua API (`_G.VoyagerForeverAPI` v1):** Strictly read-only facade with shallow-copied returns and `RegisterCallback` / `UnregisterCallback` for WeakAuras and companion addons.
- **Full Localization:** English (`enUS`), Hungarian (`huHU`), and German (`deDE`).
