# Voyager: Forever

**Live, zero-dependency, invisible P2P Boat, Zeppelin, Airship, Deeprun Tram & Flight Master Timetables for World of Warcraft: Forever (`Interface 16001`).**

Voyager: Forever brings real-time arrival/departure countdowns, pier-accurate dock timers, Flight Master duration bars, and native World Map / OpenMap integrations — all written in pure Lua 5.1 with **zero external libraries**, **zero chat spam**, and **zero Blizzard frame taint**.

---

## Key Features

### 1. Live Boats, Zeppelins, Airships & Deeprun Tram Timetables
- **Local City Timetable (`/vf`) & Categorized World Timetable (`/vf all`):** Switch between nearby city routes (with walking/mount catchability ETA) and the full categorized world timetable (Alliance Boats, Horde Zeppelins, Neutral Boats, Valanaar Airships, Deeprun Tram).
- **Exact Pier & Tower Polygon Detection:** Custom-mapped multi-point pier polygons for Stormwind Harbor, Auberdine, Rut'theran Village, Menethil Harbor, Theramore, Southshore, Valanaar Skydocks, Dalaran Sky Enclave, Mulgore Skywatcher Plateau, Ratchet, Booty Bay, Steamwheedle Port, Powderfuse Port, Orgrimmar, Undercity, and Grom'gol Zeppelin Towers.
- **Smooth GPU Fade-In / Fade-Out Stacked Timer Bars:** Displays 1–3 stacked arrival/departure bars while waiting at multi-route hubs (e.g., Auberdine's 3-boat pier or Menethil's 2-boat pier) and switches seamlessly to your live ride progress bar once aboard.
- **Deeprun Tram Track 1 / Track 2 Overlay:** Live Minimap track lines (green = arriving next, red = opposite track) plus a Platform Status Pill under the timer bar that warns you if the next train is arriving on the other track.
- **Multi-Hub Minimap Pier Badges (`1 / 2 / 3`):** Numbered Minimap markers with live 1-second ticking hover tooltips on every multi-route harbor and zeppelin tower.

### 2. Standalone Flight Master Timer & Map ETA
- **Smooth Flight Countdown Bar:** Automatically tracks your gryphon, wyvern, or hippogryph flight with smooth GPU Fade-In/Fade-Out animations.
- **Flight Map Hover ETA Tooltip:** Hovering over any destination on the Flight Master map displays estimated multi-hop duration (Dijkstra shortest-path) and automatically learns exact per-route flight times after your first flight.

### 3. Invisible P2P Epidemic Gossip Network (`VYF1`) + Passive Compatibility
- **100% Silent Background Sync:** Automatically shares and receives fresh boat, zeppelin, airship, and tram schedules via `GUILD`, `PARTY`, `RAID`, `INSTANCE_CHAT`, Battle.net friends (`BNSendGameData`, strictly ruleset-isolated), and proximity `YELL` addon channels.
- **Passive Read-Only Compatibility:** Silently picks up live schedules shared by guild and party members running **Polestar** (`PolestarT1`) or **Guild Ledger: Forever** (`GLF2`) — sending **zero** packets to their channels so your timetable fills up rapidly even on day one.
- **Anti-Drift & Anti-Spoof Protection:**
  - **2-Hour Hard TTL:** Measurements older than 2 hours automatically expire to prevent server-clock drift. Readings aged 45–120 minutes are clearly marked in parentheses (e.g. `(52m)`) with an explanatory hover tooltip.
  - **3-Tier Trust & Quorum:** Local rides (`Tier 1`) and Guild/BNet peers (`Tier 2`) are trusted immediately; public `YELL` sightings require multi-peer quorum (`2+` peers) before promotion.
  - **6 Hard Circuit Breakers:** Combat lockdown silence, hourly Yell cap, `k=2` / `k=1` Trickle echo suppression, 60-second unsolicited silence window, and Major Version Sunset.

### 4. Map Integrations & Fully Modular Settings
- **Native Blizzard World Map Dock Pins:** Live boat/zeppelin icons with 1-second ticking hover tooltips (automatically yields when OpenMap is active).
- **OpenMapAPI v5 Integration:** Injects live 1-second ticking timetables directly into OpenMap's Boat, Zeppelin, and Airship hover tooltips, plus adds a star-able **City Timetable** toggle to OpenMap's Show menu.
- **Fully Modular Settings Panel:** Available in both **Blizzard Settings → AddOns → Voyager: Forever** and `Ctrl+Click` / `/vf settings`. Every single feature (Timer Bar, Dock Auto-Show, Untimed Bar, Tram Pill, Flight Timer, Flight Map ETA, World Map Pins, OpenMap Tooltips, Minimap Pier Badges, Tram Minimap Tracks, Map/Minimap Buttons, P2P Sync, and Passive External Sync) can be toggled independently.
- **First-Run Welcome Wizard:** Choose between **Boats & Tram Only**, **Full Voyager (All)**, or **Flight Timer Only** on first login (`/vf welcome` anytime).
- **11 Full Locales + In-Game Language Switcher:** English (`enUS`/`enGB`), Hungarian (`huHU`), German (`deDE`), French (`frFR`), Spanish (`esES`/`esMX`), Italian (`itIT`), Portuguese (`ptBR`), Russian (`ruRU`), Korean (`koKR`), Simplified Chinese (`zhCN`), and Traditional Chinese (`zhTW`) — auto-detected from your game client or manually selectable in Settings.

---

## Slash Commands

| Command | Description |
| :--- | :--- |
| `/vf` or `/voyager` | Toggle Local City Timetable |
| `/vf all` | Open Categorized World Timetable |
| `/vf settings` | Open Voyager Settings window |
| `/vf welcome` | Re-open the Welcome / Mode Selection Wizard |
| `/vf status` | Show synced route count, freshness & network telemetry |
| `/vf drift` | Print server-clock drift telemetry between repeated rides |
| `/vf reset` | Reset Timetable Card, Timer Bar & Minimap button positions |
| `/vf clear` | Clear local cached sightings for the current ruleset |

---

## Public Lua API (`_G.VoyagerForeverAPI`)

Companion addons and WeakAuras can safely query live timetables via the strictly read-only `_G.VoyagerForeverAPI` (version `1`):

```lua
local api = _G.VoyagerForeverAPI
if api then
    local info = api:GetNextArrival("boat-stormwind-auberdine", "a")
    -- info = { arrSec, depSec, isTimed, tier, routeId, ageSec }
end
```

---

## Zero Dependencies & Privacy
- **Zero external libraries** (`LibDeflate`, `Ace3`, `AceComm`, etc. are not used — pure Lua 5.1 + native `C_EncodingUtil`).
- **Zero chat output** — all P2P communication uses hidden WoW addon message prefixes (`VYF1`).
- **Zero Blizzard frame taint** — safe in combat, raids, and alongside Polestar, OpenMap, TomTom, and Guild Ledger: Forever.
