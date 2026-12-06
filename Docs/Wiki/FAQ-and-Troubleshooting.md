# FAQ & Troubleshooting

### Why do some routes say "No timetable data"?
World of Warcraft does not expose boat or zeppelin timers through any client API — schedules must be observed by a player riding the route. Voyager only keeps measurements for **2 hours** to prevent server-clock drift. As soon as you ride a route once, or receive a live sighting from a guildmate, party member, Battle.net friend, or nearby player (including Polestar / Guild Ledger users), the live countdown appears immediately.

### What does the number in parentheses like `(52m)` mean?
That shows the **age of the last measurement** in minutes.
- **Under 45 minutes:** Marked as **Fresh** (highest accuracy, no warning tag).
- **45 to 120 minutes:** Marked in amber parentheses (e.g. `(52m)`) as a friendly reminder that minor server-clock drift can build up over time.
- **Over 120 minutes (2 hours):** Automatically expired so you never rely on outdated timers.

### Does Voyager work alongside Guild Ledger: Forever, Polestar, and OpenMap?
**Yes — 100% seamlessly:**
- **Guild Ledger: Forever:** Guild Ledger automatically yields its Travel/Flight HUD bar, Minimap Pier Badges, and Deeprun Tram Minimap Tracks to Voyager whenever both addons are enabled (zero duplicate bars or icons!).
- **OpenMap:** Voyager automatically yields its native World Map pins to OpenMap and injects live 1-second ticking timers straight into OpenMap's Boat, Zeppelin, and Airship tooltips.
- **Polestar:** Voyager passively reads live `PolestarT1` guild/party schedules without ever sending a single byte to Polestar's channel.

### Does Voyager cause lag, FPS drops, or chat spam?
**No.**
- Closed windows perform **zero** background drawing.
- All Fade-In/Fade-Out and Seasonal Snowfall animations run natively on WoW's C++ GPU `AnimationGroup` engine (**zero Lua `OnUpdate`**).
- All P2P packets are tiny (`≤ 240 bytes`), silent (hidden addon channels only), and strictly rate-limited with combat lockdown silence.

### How do I change the addon language?
Open **Settings → AddOns → Voyager: Forever** (or `/vf settings`), pick any of the 11 languages from the **Interface Language** dropdown, and click **Reload UI**.

### Can I disable a single feature I don't need?
Yes! Every single bar, tooltip, pin, Minimap badge, button, seasonal effect, and sync option has its own independent checkbox in **Settings → AddOns → Voyager: Forever**.
