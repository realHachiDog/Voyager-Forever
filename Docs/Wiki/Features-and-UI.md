# Features & UI Guide

## 1. Local City Timetable (`/vf`) & World Timetable (`/vf all`)
Switch seamlessly between **Local** and **All** right from the top-right header tabs (the window stays anchored at the top-left with a unified 440px width, so the header never jumps under your cursor).

- **Local City Timetable:** Automatically detects every boat, zeppelin, airship, or Deeprun Tram near your current city/zone and calculates:
  - Live **1-second ticking arrival & departure countdowns**
  - **Walk / Mount ETA** based on your current distance and speed
  - **Catchability Status:** *Boarding! You can make it!*, *Easy to catch*, *Hurry! Tight departure*, *Can't make it*, or *On board!*
- **World Timetable (`/vf all`):** Categorized overview of every **Alliance Boat**, **Horde Zeppelin**, **Neutral Boat**, **Valanaar Airship**, and **Deeprun Tram** across Azeroth.
- **Measurement Age Tooltips:** Hover any route row to see how old the measurement is (`Fresh` under 45m, `Estimate` 45–120m marked in parentheses like `(52m)`), its source (`Local`, `Guild/BNet`, or `Public`), and why Voyager expires readings after 2 hours to prevent clock drift.

---

## 2. Smart Pier & Dock Timer Bars
- **Automatic Fade-In / Fade-Out:** Step onto a pier, harbor dock, zeppelin tower, or Deeprun Tram platform and a sleek countdown bar smoothly fades in (`0.35s`); step off and it fades away cleanly.
- **Stacked 1–3 Multi-Route Bars:** At busy multi-route hubs (**Auberdine**, **Menethil Harbor**, **Orgrimmar / Undercity / Grom'gol Zeppelin Towers**), Voyager stacks all departing routes neatly so you can see every boat or zeppelin at once.
- **Live Ride Progress:** Once aboard, the bar automatically switches into your live ride progress countdown until arrival.
- **Draggable Position:** Drag the bar anywhere on screen; reset anytime via `/vf reset` or Settings.

---

## 3. Minimap Pier Badges (`1 / 2 / 3`) & Deeprun Tram Tracks
- **Numbered Minimap Pier Badges:** On multi-route hubs (Auberdine `1/2/3`, Menethil `1/2`, Orgrimmar `1/2`, Undercity `1/2`, Grom'gol `1/2`), Voyager places clean numbered badges directly on your Minimap. Badges turn **green** while boarding and show a live 1-second ticking countdown on hover.
- **Deeprun Tram Track 1 & Track 2 Overlay:** Inside the Deeprun Tram, Voyager draws green (next train) and red (other track) rail indicators on your Minimap and displays a **Platform Status Pill** beneath the timer bar warning you if the next train is arriving on the opposite platform.

---

## 4. Standalone Flight Master Timer & Flight Map ETA
- **Flight Map Hover Durations:** Hover over any destination at a Flight Master to see the estimated multi-hop flight duration before clicking.
- **Automatic Learning:** After your first flight on a route, Voyager saves the exact measured flight time account-wide (with safety checks so disconnected or aborted flights never corrupt your learned times).
- **Smooth In-Flight Countdown Bar:** Counts down your remaining flight time with smooth GPU Fade-In / Fade-Out animations.

---

## 5. World Map & OpenMapAPI v5 Integration
- **Native Blizzard World Map:** Displays live boat & zeppelin dock pins with 1-second ticking hover tooltips (click a pin to jump to the destination zone) plus a compact circular Timetable button in the top-left corner.
- **OpenMap Integration:** When **OpenMap** is active, Voyager automatically yields its native pins to OpenMap, injects live 1-second ticking countdowns directly into OpenMap's Boat, Zeppelin, and Airship hover tooltips, and adds a star-able **City Timetable** toggle to OpenMap's Show menu.

---

## 6. Seasonal Winter Snowfall (Dec 1 – Jan 31)
During December and January, Voyager adds a subtle, **100% GPU-accelerated** snowfall effect above the Timetable Card, Timer Bar, and Welcome Wizard (with zero Lua `OnUpdate` overhead and zero FPS impact). It can be toggled off anytime in **Settings → Buttons & Windows**.
