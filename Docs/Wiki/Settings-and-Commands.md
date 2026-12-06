# Settings & Slash Commands

## Modular Settings Panel
Open Voyager Settings via **ESC → Settings → AddOns → Voyager: Forever**, **`Ctrl+Click`** on the Minimap/World Map button, or **`/vf settings`**. Every setting has an explanatory hover tooltip.

### 1. Timers & HUD
- **Boat, Zeppelin & Tram Timer Bar** — Floating countdown bar while riding boats, zeppelins, airships, or the Deeprun Tram.
- **Auto-Show Timer Bar at Docks** — Automatically show arrival countdowns while waiting on piers and zeppelin towers.
- **Show Bar When No Timetable Data** *(Default: Off)* — Keep dock bars hidden when no live schedule is available yet.
- **Deeprun Tram Platform Pill** — Shows Track 1 / Track 2 status and warns when the next train arrives on the opposite track.
- **Flight Master Countdown Bar** — Smooth fade-in/out flight duration bar (works independently of the Boat/Tram bar).
- **Flight Map Hover ETA Tooltip** — Displays estimated and learned flight times on Flight Master map nodes.

### 2. Map & Minimap
- **World Map Dock Pins (Native Map)** — Boat/zeppelin pins on Blizzard's native World Map (auto-yields to OpenMap).
- **OpenMap Boat & Zeppelin Tooltips** — Live 1-second ticking countdowns injected into OpenMap tooltips.
- **Minimap Pier Badges (1 / 2 / 3)** — Numbered dock markers with hover countdowns on multi-route hubs.
- **Deeprun Tram Minimap Tracks (1 / 2)** — Green/red rail overlays inside the Deeprun Tram.

### 3. Buttons & Windows
- **World Map Timetable Button** — Circular shortcut button in the top-left of the World Map.
- **Minimap Shortcut Button** — Draggable circular button around the Minimap border.
- **Open Timetable on Login** *(Default: Off)* — Automatically open the Local City Timetable upon logging in.
- **Seasonal Winter Snowfall (Dec – Jan)** — Toggle the GPU-accelerated winter snowfall effect.

### 4. P2P Sync & Compatibility *(Danger Zone)*
- **Voyager P2P Network Sync (`VYF1`)** — Invisible background sharing with other Voyager players.
- **Passive Sync (Polestar & Guild Ledger)** — Silently receive live schedules from guild/party mates using Polestar or Guild Ledger.

### Language & Utilities
- **Interface Language:** `Auto (Game Client)` or manually pick from **11 built-in languages** (`enUS`, `huHU`, `deDE`, `frFR`, `esES`/`esMX`, `itIT`, `ptBR`, `ruRU`, `koKR`, `zhCN`, `zhTW`).
- **Reset Window Positions** — Resets Timetable Card, Timer Bar, and Minimap button back to defaults.
- **Run Welcome Wizard** — Re-opens the 3-mode Setup Wizard (`/vf welcome`).

---

## Slash Commands

| Command | Action |
| :--- | :--- |
| `/vf` or `/voyager` | Toggle Local City Timetable |
| `/vf all` or `/vf world` | Open Categorized World Timetable |
| `/vf settings` | Open Voyager Settings window |
| `/vf welcome` | Open the First-Run Welcome / Mode Selection Wizard |
| `/vf status` | Print synced route count, freshness & network telemetry |
| `/vf drift` | Print server-clock drift telemetry between repeated rides |
| `/vf reset` | Reset Timetable Card, Timer Bar & Minimap button positions |
| `/vf clear` | Clear local cached sightings for the current ruleset |
| `/vf testbar` | Preview the Boat Timer Bar for 25 seconds |
