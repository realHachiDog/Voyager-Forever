# Voyager: Forever

**Live, zero-dependency, invisible P2P Boat, Zeppelin, Airship, Deeprun Tram & Flight Master Timetables for World of Warcraft: Forever (`Interface 16001`).**

Voyager: Forever brings real-time arrival/departure countdowns, pier-accurate dock timers, Flight Master duration bars, optional Quartz/ElvUI/InFlight/LDB integrations, and year-round interactive pixel-art seasonal dioramas — all written in pure Lua 5.1 with **zero external libraries**, **zero chat spam**, and **zero Blizzard frame taint**.

- **CurseForge:** https://www.curseforge.com/wow/addons/voyager-forever
- **Wiki & Full Guides:** https://github.com/realHachiDog/Voyager-Forever/wiki

---

## Key Features

### 1. Live Boats, Zeppelins, Airships & Deeprun Tram Timetables
- **Local, ★ Favorites & World Timetables (`/vf`, `/vf fav`, `/vf all`):** Switch between nearby city routes (with walking/mount catchability ETA), your account-wide starred routes (`Shift-Click` Minimap/Map button), and the full categorized world timetable (Alliance Boats, Horde Zeppelins, Neutral Boats, Valanaar Airships, Deeprun Tram).
- **Floating Favorites HUD (Edit Mode):** Optional click-through floating HUD displaying starred routes with live countdowns and zero-taint **Blizzard HUD Edit Mode** repositioning.
- **Exact Pier & Tower Polygon Detection:** Custom-mapped multi-point pier polygons across Stormwind Harbor, Auberdine, Rut'theran Village, Menethil Harbor, Theramore, Southshore, Valanaar Skydocks, Dalaran Sky Enclave, Mulgore Skywatcher Plateau, Ratchet, Booty Bay, Steamwheedle Port, Powderfuse Port, Orgrimmar, Undercity, and Grom'gol Zeppelin Towers.
- **Smooth Stacked Timer Bars & World Refresh Banner:** Displays 1–3 stacked countdown bars at multi-route hubs, switches seamlessly to your live ride bar once aboard, and automatically replaces misleading dock timers with a prominent amber **World Refresh** (`ShardTransferImminentFrame`) warning banner when a shard refresh is imminent.
- **Deeprun Tram Track 1 / Track 2 Calibration:** Live Minimap track lines (green = arriving next, red = opposite track), a Platform Status Pill (native or Quartz-styled), sister-route fallback, and exact `58.63s` ride calibration.
- **Multi-Hub Minimap Pier Badges (`1 / 2 / 3`):** Numbered Minimap markers with live 1-second ticking hover tooltips and 3-tier freshness indicators.

### 2. Standalone Flight Master Timer, Map ETA & Sound Alerts
- **Flight Countdown Bar & Dijkstra Multi-Hop ETA:** Tracks active gryphon/wyvern/hippogryph flights, predicts multi-hop durations on Flight Map hover, and learns exact per-route durations account-wide (with a `>= 50%` minimum duration guard).
- **Departure & Flight Landing Sound Alerts:** Built-in WoW SoundKit selectors with instant click-to-preview and an adjustable **Alert Lead Time** slider (`0s–60s`, default `20s`), restricted to single-route piers so shared hubs never spam alarms.

### 3. Invisible P2P Epidemic Gossip (`VYF1`) & 3-Tier Freshness
- **100% Silent Background Sync:** Shares schedules across `GUILD`, `PARTY`, `RAID`, `INSTANCE_CHAT`, Battle.net friends (`BNSendGameData`, ruleset-isolated), and optional proximity `YELL` addon channels *(toggleable in Settings)*.
- **Dual TTL & 3-Color Accuracy Indicators:**
  - **Green (`< 45m`):** Fresh measurement (`~0-3s` expected drift).
  - **Amber (`45–120m`):** Older estimate (`~5-10s` drift).
  - **Red (`2–6h`):** Rough local-only estimate (`±20s+` drift possible; **never relayed** into `VYF1` — P2P relay stays strictly capped at **2 hours**, and any fresher ride/peer update replaces it immediately).
- **Passive Read-Only Harvesting:** Silently listens to **Polestar** (`PolestarT1` + read-only local `PolestarDB.transit`), **Guild Ledger: Forever** (`GLF2` + read-only local `GuildLedgerForeverDB`), and low-trust **Tier 3** **DockWatch2** reports (never relayed).
- **Anti-Spoof Protection:** 3-tier trust, `2+` peer quorum for public sightings, combat lockdown silence, hourly Yell cap, and Trickle echo suppression.

### 4. Optional Addon Integrations (Zero Bundled Libraries)
- **Quartz (`Quartz3`):** Transit countdowns as Quartz Mirror bars (with localized `[Boarding]` tag), Flight Master durations on the Quartz Player cast bar, and a Quartz-styled Deeprun Tram Platform Pill (`useQuartzBars`).
- **ElvUI / Tukui:** Runtime backdrop, border, and bar texture skinning (`skinElvUI`).
- **InFlight:** Read-only `InFlightDB` duration lookup and automatic flight bar yielding while keeping learning & landing sounds (`enableInFlightCompat`).
- **LibDataBroker (`LDB`):** Live data source & hover tooltip for Titan Panel, ChocolateBar, Bazooka, and ElvUI DataTexts.
- **Dock Navigation Bridge:** `Shift-Click` Timetable Card rows or World Map dock pins to set a waypoint via **GuildLedger_Nav** or **Polestar_Nav** (`enableNavClick`).
- **OpenMapAPI v5, Leatrix Maps & Mapster:** Live 1-second OpenMap tooltips with auto-yielding native pins, plus Leatrix/Mapster canvas resize/zoom inverse-scale pin compensation.

### 5. Year-Round Interactive Seasonal UI & Modular Settings
- **Interactive Pixel-Art Seasonal Dioramas:** 100% pure-Lua (`WHITE8x8`, zero image assets, zero CPU when idle) day/night scenes for **Winter**, **New Year's**, **Spring**, **Summer**, **Autumn**, and **Halloween**, controlled via **Settings → Seasonal UI Decorations** or `/vf season <theme>`.
- **Fully Modular Settings & First-Run Wizard:** Configure timers, map pins, addon integrations, sound alerts, seasonal themes, and P2P sync independently in **ESC → Settings → AddOns → Voyager: Forever** or `/vf settings` (re-open setup anytime via `/vf welcome`).
- **11 Full Locales + In-Game Language Switcher:** `enUS`, `huHU`, `deDE`, `frFR`, `esES`/`esMX`, `itIT`, `ptBR`, `ruRU`, `koKR`, `zhCN`, and `zhTW` at exact key parity.

---

## Slash Commands

| Command | Description |
| :--- | :--- |
| `/vf` or `/voyager` | Toggle Local City Timetable |
| `/vf fav` | Open Favorites (`★`) Timetable |
| `/vf all` or `/vf world` | Open Categorized World Timetable |
| `/vf settings` | Open Voyager Settings window |
| `/vf welcome` | Re-open the Welcome / Mode Selection Wizard |
| `/vf season <theme>` | Preview or switch the active Seasonal UI theme |
| `/vf status` | Show synced route count (`fresh` / `stale` / `rough`) & telemetry |
| `/vf drift` | Print server-clock drift telemetry between repeated rides |
| `/vf reset` | Reset Timetable Card, Timer Bar & Minimap button positions |
| `/vf clear` | Clear local cached sightings for the current ruleset |
| `/vf testbar` | Preview the Boat Timer Bar for 25 seconds |

---

## Public Lua API (`_G.VoyagerForeverAPI`)

Companion addons and WeakAuras can safely query live timetables and favorites via the strictly read-only `_G.VoyagerForeverAPI` (version `1`):

```lua
local api = _G.VoyagerForeverAPI
if api then
    local arrSec, depSec, isTimed, tier, routeId, ageSec = api:GetNextArrival("boat-stormwind-auberdine", "a")
    local favs = api:GetFavorites()
    local starred = api:IsFavorite("boat-stormwind-auberdine", "a")
end
```

Allowlisted callback events: `FT_TIMETABLE_UPDATED`, `FT_CALIBRATED`, `FT_BOARDING_STARTED`, `FT_FAVORITES_UPDATED`. See the [Public Lua API Wiki](https://github.com/realHachiDog/Voyager-Forever/wiki/Public-Lua-API) for full documentation.

---

## Zero Dependencies & Privacy
- **Zero external libraries** (`LibDeflate`, `Ace3`, `AceComm`, etc. are not used — pure Lua 5.1 + native WoW: Forever `16001` APIs).
- **Zero chat output** — all P2P communication uses hidden WoW addon message prefixes (`VYF1`).
- **Zero Blizzard frame taint** — safe in combat, raids, and alongside Polestar, OpenMap, Quartz, ElvUI, InFlight, and Guild Ledger: Forever.
