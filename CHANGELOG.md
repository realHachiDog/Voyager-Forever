### Voyager: Forever — v1.0.6

- **New — Anti-Ping-Pong Solo Whisper Peer Discovery & 1-Packet Multi-Channel Sync (`Core\GossipEngine.lua`, `Core\Database.lua`, `Core\Init.lua`, `UI\TimetableCard.lua`):**
  - Added bundled 1-packet `S` replies for `WHISPER`, `BNET`, and `PARTY`/`RAID`/`INSTANCE_CHAT` `REQ` messages (plus online `BNET` login `REQ`, `GROUP_ROSTER_UPDATE` `REQ`, and unguilded hub-zone `YELL` `REQ`).
  - Added faction+ruleset-scoped Voyager `peerBook` (`200` cap / `21d` TTL) and `probedPeers` (`3000` cap / `30d` TTL) with strict 1-RTT anti-ping-pong protections (`S` and `B` never trigger whisper replies, `2m` inbound reply cooldown, `10m` outbound REQ cooldown, `20m` contact cooldown, `6h` peer-book cooldown, `30m` pause on stranger probing after a reply or when `>= 5` routes are fresh), plus a secret-safe localized `CHAT_MSG_SYSTEM` filter for offline probes.
  - Added central ruleset (`|rs=`) and same-realm isolation across `BNET`, `WHISPER`, `PARTY`, `RAID`, and `INSTANCE_CHAT` (backwards-compatible with `v1.0.5` peers via same-realm fallback).
  - Added the **Solo Whisper Discovery** toggle (`enableWhisperDiscovery`) in Settings → Sync, new `/vf peers` diagnostic command, and extended `/vf status` output (`Peers`, `Whispers TX/RX`).
- **New — Appearance & Theme System (`Core\Theme.lua`, `Core\Database.lua`, `UI\TimetableCard.lua`, `UI\TransitTimerBar.lua`, `Modules\ElvUISkin.lua`):**
  - Added selectable **Frame Styles** (`Modern Flat` and `Blizzard Classic`) and **8 Color Themes** (`Voyager Classic`, `Class Color (Auto)`, `Alliance Royal`, `Horde Crimson`, `Midnight Obsidian`, `Emerald Grove`, `Tavern Parchment`, and `Custom` via the native `ColorPickerFrame`).
  - Wired live **Accent** tracking across tabs, hover highlights, scrollbar thumb, dropdown arrows/borders/highlights, slider thumb, section titles, divider lines, `FavHUD` accent strip, and `TimerBar` riding/waiting colors, with `Reset Theme` and automatic `ElvUISkin` yielding when a custom style/preset is selected.
  - Polished `Blizzard Classic` rendering (`WHITE8x8` background preventing double-darkening, `edgeSize = 28` / `insets = 8` windows, `edgeSize = 14` / `insets = 4` compact/bars, adjusted inner header/scroll/hint padding, theme-tinted Timetable row/header backgrounds, dark `BackdropTemplate` `Reset Theme` button, and fixed `SEASONAL UI DECORATIONS` ↔ `APPEARANCE & THEME` vertical spacing).
  - Fixed a Lua 5.1 multi-return `and` bug in `GetPlayerClassRGB()` so `Class Color (Auto)` reads the player's actual class token correctly.
- **New — Scrollable Blizzard Options Panel (`UI\TimetableCard.lua`):**
  - Wrapped the **ESC → Options → AddOns → Voyager: Forever** panel contents in a `ScrollFrame` with a custom 6px accent scrollbar (mouse wheel + drag support) so nothing overflows off the bottom.
  - Reparented all 5 dropdown menus to `UIParent` with `SetClampedToScreen(true)` and `OnHide` cleanup so menus never get clipped by the `ScrollFrame` or linger after closing.
- **New — Once-per-Session P2P New Version Detection (`Core\GossipEngine.lua`):**
  - Piggybacks `|v=<version>` onto outbound `VYF1` `S` packets (alongside existing `R` packets) with strict SemVer validation (`maj: 1–9`, `min: 0–99`, `pat: 0–999`), zero extra `YELL` traffic, and full backwards compatibility with `v1.0.0–v1.0.5`.
  - Prints a localized chat notification once per session when a newer version is observed, adds a throttled `k=1` suppressed `GUILD` `V` reply for older peers, and exposes `Gossip:GetHighestSeenVersion()`.
- **Bug Fix — OpenMap Tooltip Secret String Guard (`Modules\OpenMapBridge.lua`):**
  - Guarded `GameTooltipTextLeft1/2` and duplicate-check tooltip line reads with `issecretvalue` + `type(...) == "string"` checks so hovering action-bar spells or protected tooltips while the World Map is open never triggers an `attempt to perform string conversion on a secret string value` error in WoW: Forever (`16001`).
- **Localization:**
  - Updated all **11 supported languages** (`enUS`, `huHU`, `deDE`, `frFR`, `esES`, `itIT`, `ptBR`, `ruRU`, `koKR`, `zhCN`, `zhTW`) at exact `191/191` key parity (22 new keys for themes, version detection, and Solo Whisper Discovery).

---

### Voyager: Forever — v1.0.5

- **New — 3-Tier Freshness & Drift Indicators (Green / Amber / Red) with 6-Hour Local Retention (`Core\Database.lua`, `UI\TimetableCard.lua`, `Modules\WorldMapPins.lua`, `Modules\OpenMapBridge.lua`, `Core\Init.lua`):**
  - Extended local account-wide sighting retention to **6 hours (`21600s`)** while keeping P2P `VYF1` network relay strictly capped at **2 hours (`7200s`)** so stale schedules are never propagated to other players.
  - Added clear 3-tier color coding and expected drift guidance in tooltips across Local, Favorites (`★`), World Timetables, World Map pins, and OpenMap tooltips: **Green** (`< 45m`, `~0-3s` drift), **Amber** (`45-120m`, `~5-10s` drift), and **Red** (`2-6h`, rough local-only estimate, `±20s+` drift possible; immediately replaced by any fresher ride or peer update).
  - Updated `/vf status` to report `fresh`, `stale`, and `rough` route counts and updated all **11 supported languages** at exact `169/169` key parity.
- **New — Read-Only Local `PolestarDB.transit` / `GuildLedgerForeverDB` Imports & 2–6h Local Fallbacks (`Core\GossipEngine.lua`):**
  - On login (guarded by `enableExternalHarvest`), Voyager now performs strictly read-only lookups of `_G.PolestarDB.transit` and `_G.GuildLedgerForeverDB.guilds` (current realm only) to import fresh (`≤ 6h`) local sightings without writing to either addon or relaying old entries.
  - Incoming `GUILD` / `PARTY` / `RAID` `PolestarT1` and `GUILD` `GLF2` (`TRANSIT_SIGHT`) broadcasts aged `2–6h` are also stored locally as red rough estimates (never relayed into `VYF1`), eliminating blank timetables alongside Polestar or Guild Ledger.

---

### Voyager: Forever — v1.0.4

- **New — Quartz (Quartz3) Display Integration (`Modules\QuartzBridge.lua`):**
  - Renders boat, zeppelin, airship, Deeprun Tram, and dock countdowns as **Quartz Mirror** bars (with matching status colors and a localized `[Boarding]` title tag) and displays Flight Master durations on the **Quartz Player** cast bar (`Flight:BeginFlight`), automatically suppressing Voyager's own timer bar while keeping untimed routes and World Refresh warnings on the built-in bar.
  - Added a Quartz-styled **Deeprun Tram Platform Status Pill** (`VoyagerQuartzTramPill`) that matches Quartz's statusbar texture, font, scale, alpha, and grow direction.
- **New — Optional Addon Integrations (Zero Bundled Libraries):**
  - **LibDataBroker (`Modules\LDBBridge.lua`):** Live next-departure/active-ride text and hover timetable tooltip for Titan Panel, ChocolateBar, Bazooka, ElvUI DataTexts, and other LDB displays.
  - **Dock Navigation Bridge (`Modules\NavBridge.lua`):** `Shift-Click` on Timetable Card rows or World Map dock pins sets a dock waypoint via **GuildLedger_Nav** (`GuildLedgerAPI`) or **Polestar_Nav** (Blizzard User Waypoint).
  - **InFlight Cooperation (`Modules\FlightTracker.lua`):** Read-only `InFlightDB` flight duration lookup and automatic flight bar yielding when `InFlight` is active (preventing duplicate flight bars while keeping exact landing-time learning and landing sound alerts).
  - **ElvUI / Tukui Skinning (`Modules\ElvUISkin.lua`):** Optional runtime backdrop, border, and status bar texture matching across Voyager frames.
  - **Leatrix Maps & Mapster Compatibility (`Modules\WorldMapPins.lua`):** Canvas resize/zoom hooks, inverse-scale pin compensation, dynamic frame strata/level matching, and `Shift-Click` navigation synergy.
- **New — Low-Trust DockWatch Passive Harvester (`Core\GossipEngine.lua`):**
  - Silently harvests same-realm `DockWatch2` departure reports at strict **Tier 3** trust (never relayed into `VYF1`; 1 report = tentative on empty routes, 2+ witnesses cross-corroborate within `±5s` phase tolerance).
- **New — Addon Integrations Settings Section & Auto-Sized Settings Window (`UI\TimetableCard.lua`):**
  - Rebalanced the two-column Settings layout with dynamic frame height (fixing footer overlap) and added per-integration toggles (`useQuartzBars`, `skinElvUI`, `enableInFlightCompat`, `enableNavClick`).
  - Updated all **11 supported languages** (`enUS`, `huHU`, `deDE`, `frFR`, `esES`, `itIT`, `ptBR`, `ruRU`, `koKR`, `zhCN`, `zhTW`) at exact `167/167` key parity.
- **Bug Fix — Deeprun Tram Track Calibration & Countdown Speed (`Core\TransitEngine.lua`):**
  - Added `TRAM_SISTER_ROUTE` fallback in `soonest()` so expiring or missing sightings on one track never lock both tracks to Track 1.
  - Fixed Deeprun Tram ride duration from `73.6s` to the exact `58.63s` travel time (`totalDuration = 59`) so countdowns tick at exact 1:1 real seconds on both Voyager's timer bar and Quartz.

---

### Voyager: Forever — v1.0.3

- **New — Year-Round Interactive Pixel-Art Seasonal Decorations (`UI\SeasonalFX.lua`):**
  - Added a full suite of 100% pure-Lua (`WHITE8x8`, zero external libraries, zero `.tga`/`.png` assets, zero CPU when idle) interactive day/night seasonal dioramas adorning both the **Timetable Card** and **Dock Timer Bar** with clickless mouse interactivity:
    - **Winter (Dec–Jan):** GPU snowfall and adaptive full-width accumulating snowdrift.
    - **New Year's (Dec 31 – Jan 2):** 1px ballistic fireworks engine with 10 vibrant color palettes, drag & gravity parabolas, glitter trails, and staggered salvos of up to **8 rockets**.
    - **Spring – Day (Mar–May, 06:00–19:59):** Wind-rippled spring grass meadow, organically clumped swaying wildflowers (shedding golden pollen on mouse brush), drifting dandelion fluff, and interactive bumblebees & directional 4-frame circling butterflies (max 1 per flower, startled away by your cursor).
    - **Spring – Night (Mar–May, 20:00–05:59):** Moonlit layered pond with floating water-lilies, asymmetric leaning cattail reedbeds, and 7-layer radial-glow fireflies casting live reflections on the water (swirling with mouse breeze).
    - **Summer – Day (Jun–Aug, 06:00–19:59):** Warm pixel sand dune with starfish & shells, hybrid swaying palm trees with coconuts, drifting clouds, sunlit motes, and a clickless mouse-kickable beach ball.
    - **Summer – Night (Jun–Aug, 20:00–05:59):** Razor-sharp 1px classic A-frame camping tent (hover to toggle interior lantern), live 1px fluid-particle campfire with 8-layer clipped radial glow, mouse-breeze stoking & vivid rising embers, flickering firelight grass bounce, mossy sitting log, towering pine trees, twinkling stars & shooting stars.
    - **Autumn – Day & Night (Sep–Nov):** Plump overlapping pumpkins, a dense 4× autumn leaf carpet, and an interactive scurrying hedgehog carrying a random red apple, golden pear, or maple leaf (hover pumpkins to summon, block its path with your cursor to make it hop and turn around, kicking up leaves as it runs!). Daytime features tumbling autumn leaves; nighttime adds moonlit wet leaves and diagonal 1px splashing pixel rain.
    - **Halloween (Oct 18 – Nov 2):** Medieval dripping wax candle clusters with 8-layer radial bloom (brush cursor to snuff & toggle between Warm Medieval and Hallowed Green-Blue spectral flames with curling smoke) and upside-down hanging pixel bats with blinking eyes, autonomous flights, mouse-scare, tab-switch & toast-stack relocation, smooth fly-away exit, and mid-air recall.
- **New — Seasonal Theme Selector & Settings Section:**
  - Added a dedicated **Seasonal UI Decorations** section in both `/vf settings` and **Blizzard Settings → AddOns** with a persistent **Seasonal Theme** dropdown (*Automatic* or pin any seasonal, holiday, or day/night theme year-round), plus `/vf season <theme>` for instant previewing.
  - Updated all **11 supported languages** (`enUS`, `huHU`, `deDE`, `frFR`, `esES`, `itIT`, `ptBR`, `ruRU`, `koKR`, `zhCN`, `zhTW`) at exact `156/156` key parity.
- **Bug Fix — World Refresh Footer Text Overflow:** Anchored the Timetable Card footer (`hintText`) cleanly within the left/right card margins with single-line clipping (`SetWordWrap(false)`) and a length guard on the shard countdown prefix so long World Refresh warning messages never overflow outside the window frame.
- **Bug Fix — Multi-Pier Departure Sound Alert:**
  - Fixed departure alarm sounds firing while standing in shared multi-route dock zones (Auberdine, Menethil Harbor, Orgrimmar, Undercity, Grom'gol); departure alerts now play strictly when waiting on a single specific pier (`#dockList == 1`) and outside the post-disembark grace window.
- **Architecture & Performance:**
  - Extracted all seasonal engines into modular `UI\SeasonalFX.lua` with Lua 5.1 upvalue-safe builders, `O(1)` firework particle pool cursor, and Ketho WoW API / `lua-language-server` verification (`0` diagnostics in `SeasonalFX.lua`, `0` leaked globals).

---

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
