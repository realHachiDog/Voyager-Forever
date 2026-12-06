# How P2P Sync Works

Voyager: Forever builds live timetables automatically with **zero chat spam** and **zero external servers** by combining its own invisible peer-to-peer network (`VYF1`) with passive read-only compatibility for popular companion addons.

---

## 1. Invisible P2P Network (`VYF1`)
Whenever you ride a boat, zeppelin, airship, or the Deeprun Tram, Voyager calibrates the vessel's exact cycle timing automatically and shares that tiny compressed packet (`≤ 240 bytes`) silently in the background across:

- **Guild (`GUILD`)** — Instant, storm-free sharing (`k=1` echo suppression) with guildmates.
- **Party / Raid / Instance (`PARTY`, `RAID`, `INSTANCE_CHAT`)** — Shares fresh timings with your group.
- **Battle.net Friends (`BNSendGameData`)** — Bridges fresh schedules across layers and factions with online Battle.net friends (strictly isolated by realm ruleset: Normal / PvP / RP / HC).
- **Nearby Players (`YELL` Addon Channel)** — Invisible proximity gossip in cities and harbors so even unguilded players and different guilds benefit from each other's rides.

### Safety, Privacy & Zero Lag
- **Zero Chat Output:** All communication uses hidden WoW addon message prefixes — nothing is ever printed in public chat.
- **Combat Silence:** Proximity broadcasts are completely paused during `InCombatLockdown()`.
- **Strict Rate Limits:** Hourly caps, 45-second minimum spacing, 60-second silence windows when overhearing peers, and 6-character table-hash digests (`0 bytes` exchanged when timetables already match).
- **3-Tier Trust & Quorum:**
  - **Tier 1 (`Local`):** Your own rides (highest trust).
  - **Tier 2 (`Guild/BNet`):** Verified guildmates and Battle.net friends.
  - **Tier 3 (`Public`):** Proximity peers — requires **2+ independent peers** in agreement before promoting a schedule, preventing false or spoofed timers.
- **2-Hour Hard TTL:** All measurements expire automatically after 2 hours so minor server-clock drift never accumulates into inaccurate countdowns.

---

## 2. Passive Read-Only Compatibility (Day-One Data!)
Even if you are the only Voyager user in your guild, Voyager also **passively listens** (read-only, sending **zero bytes** on their channels) to live transit broadcasts from:

1. **Polestar (`PolestarT1`)** — Guild, Party, and Raid broadcasts.
2. **Guild Ledger: Forever (`GLF2` `TRANSIT_SIGHT`)** — Guild broadcasts.

Any fresh schedule picked up from guildmates or party members running Polestar or Guild Ledger immediately updates your Voyager timetable and feeds into Voyager's own `VYF1` mesh.

*(Both Voyager P2P Sync and Passive External Sync can be disabled independently in Settings → P2P Sync & Compatibility if you prefer strictly local-only mode.)*
