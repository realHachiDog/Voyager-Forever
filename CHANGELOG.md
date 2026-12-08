### Voyager: Forever — v1.0.2

- **New — Favorites Tab (`★`), Floating Favorites HUD (Edit Mode) & WeakAuras API:**
  - Added a **Favorites (`★`)** tab (`Local | ★ | All`, `/vf fav`, and **`Shift-Click`** on the Minimap or World Map button) to pin any route direction account-wide.
  - Added an optional **Favorites HUD Bar (Edit Mode)** toggle in Settings: displays your starred routes as a sleek, click-through WeakAura-style floating HUD with live countdowns and zero-taint **Blizzard HUD Edit Mode** repositioning (`EditMode.Enter` / `EditMode.Exit`).
  - Added read-only Public API support for WeakAuras and companion addons: `VoyagerForeverAPI:GetFavorites()`, `IsFavorite(serviceId, side)`, and the `FT_FAVORITES_UPDATED` event.
- **New — Departure & Flight Landing Sound Alerts:** Added two independent built-in WoW sound selectors with instant click-to-preview in both Blizzard Settings and `/vf settings`:
  - **Departure Sound** (*Boat Docking Warning* default, plus *Alarm Clock 2*, *Alarm Clock 3*, *Map Ping*, *Dwarf / Gnome Bell*, or *Off*) with an adjustable **Alert Lead Time** slider (`0s–60s`, default `20s`) — plays only while waiting on a boat, zeppelin, or airship dock (excluded for Deeprun Tram and city hubs).
  - **Flight Landing Sound** (*Off* by default) — plays your chosen alert the moment your Flight Master taxi lands.
- **New — Public Proximity Sync (`YELL`) Toggle:** Added a Danger Zone setting (with confirmation dialog) to disable public proximity `YELL` sync while keeping **Guild, Party/Raid, and Battle.net** sync active.
- **UI Polish — Custom Modern Scrollbar, Crisp Icons, Larger Map Pins & Animations:**
  - Replaced the legacy Blizzard scrollbar in the Timetable Card with a sleek, custom 6px gold/slate scrollbar that auto-hides when not needed.
  - Added crisp Phosphor vector icons across the UI (filled/outline stars, route carets, dropdown carets, close `×`, and a quick Settings sliders shortcut button in the Timetable Card header) and enlarged World Map dock pins (`30×30`) with subtle dark backing and hover glow.
  - Added `0.22s` GPU Fade-In/Fade-Out to `/vf settings`, pixel-snapped `1px` borders across all UI scales (Timetable Card, Settings, Onboarding), automatic dropdown mutual exclusion, hover highlights on mode tabs, dynamic tab & Onboarding badge widths, 2-line wrapping on Settings labels, and clean Latin fallback names for RU/KR/CN/TW on Latin game clients.
- **Localization & Packaging Improvements:** Expanded OpenMap tooltip vehicle matching to all 11 supported languages, added language-independent capital city `uiMapID` matching (`HUB_MAP_MATCHES`), and added `## X-Wago-ID: aND92Y6o` for Wago.io / WowUp auto-updates.
- **Code Quality (Ketho WoW API Audit):** Fixed `Card:ShowMode("local")` on login, `UnitFullName` realm capture, and `C_BattleNet.SendGameData` / Classic global fallbacks (`0` leaked globals, `0` deprecated APIs, `0` undefined-global warnings).

---

### Voyager: Forever — v1.0.1

- **Bug Fix — Local Timetable Row Tooltip Trust Tier:** Fixed `TimetableCard` reading `item.tier` instead of `item.trustTier`, so Local City Timetable row tooltips now accurately display `Local`, `Guild/BNet`, or `Public` instead of always showing `Public`.
- **Bug Fix — Combat While Riding Boats/Tram:** Keep `lastCarriedAt` refreshed while in combat (`InCombatLockdown`) during an active ride so dueling or fighting on a boat/tram for >12s no longer falsely marks the ride as abandoned when combat ends.
- **Bug Fix — Aborted Flight Duration Guard:** Added a `>= 50%` minimum duration guard before saving learned `flightTimes`, preventing disconnects or mid-flight teleports from overwriting accurate flight durations with truncated times.
- **Performance Polish — Idle Tooltip Ticker Cleanup:** Properly cancel `hoverTicker` (`WorldMapPins`) and `hubTooltipTicker` (`TransitTimerBar`) as soon as the cursor leaves a pin/pier badge or the tooltip closes.
- **New — Prominent World Refresh (`ShardTransferImminentFrame`) Banner:** Automatically detects when Blizzard's World Refresh countdown is active on a closing shard, hides misleading dock countdown bars while waiting at any pier (even with zero timetable data), and displays a prominent amber warning banner showing the live World Refresh countdown (*"World refresh in N Minutes"*) plus *"Ships may be delayed until World Refresh finishes"* — with full-width adaptive winter snowdrift — then seamlessly restores normal boat timers the moment the refresh completes. Also shown in the Timetable Card footer.

---

### Voyager: Forever — v1.0.0

Initial public release of **Voyager: Forever** — standalone, zero-dependency, live P2P boat, zeppelin, airship, Deeprun Tram, and Flight Master timetables for **World of Warcraft: Forever (`16001`)**.

#### Highlights
- **Live City & World Timetables (`/vf`, `/vf all`):** Local zone-aware timetable with walking/mount catchability ETA, categorized World Timetable, dynamic Deeprun Tram `(Track 1) / (Track 2)` labels, `On board!` status, and explanatory measurement-age tooltips (`< 45m` Fresh, `45–120m` Estimate, `2h` hard TTL).
- **Pier-Accurate Stacked Timer Bars:** Custom-mapped multi-point pier and tower polygons across Eastern Kingdoms, Kalimdor, and Valanaar Skydocks with smooth GPU Fade-In/Fade-Out animations, multi-route stacking, Deeprun Tram Platform Status Pill, and numbered Minimap Pier Badges (`1 / 2 / 3`) with live ticking tooltips.
- **Standalone Flight Master Timer & Map ETA:** Smooth fade-in/out flight countdown bar, Dijkstra multi-hop duration estimation, automatic per-route flight-time learning, and zero-taint Flight Map hover ETA tooltips.
- **Invisible P2P Epidemic Gossip (`VYF1`) + Passive Compatibility:** Background schedule sharing across `GUILD`, `PARTY`, `RAID`, `INSTANCE_CHAT`, Battle.net (`BNSendGameData` with ruleset isolation), and proximity `YELL` (with 3-tier trust, multi-peer quorum, 6 circuit breakers, and Echo-Confirmed Store-Carry-Forward), plus 100% passive read-only harvesting from **Polestar** (`PolestarT1`) and **Guild Ledger: Forever** (`GLF2`).
- **World Map & OpenMapAPI v5 Integration:** Native Blizzard World Map dock pins (auto-yielding to OpenMap), live 1-second ticking timetables injected into OpenMap Boat/Zeppelin/Airship tooltips, and a star-able OpenMap Show menu toggle.
- **Modular Settings & First-Run Welcome Wizard:** 16 independent feature toggles organized into 4 sections (including a P2P Sync Danger Zone confirmation and optional GPU-accelerated Seasonal Winter Snowfall for Dec–Jan) inside both **Blizzard Settings → AddOns** and `/vf settings`, plus a 3-mode Welcome Wizard (`/vf welcome`).
- **Localization & Public API:** Full localization in 11 languages (`enUS`, `huHU`, `deDE`, `frFR`, `esES`/`esMX`, `itIT`, `ptBR`, `ruRU`, `koKR`, `zhCN`, `zhTW`) with an in-game Language Switcher in Settings, plus the strictly read-only `_G.VoyagerForeverAPI` v1.
