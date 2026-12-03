# Scratch

A clean, cross-platform golf companion app built with Flutter for **Android**, **iOS**, and **Web**. Track scores, fairways, greens in regulation, and GPS shot distances across real golf courses with cloud-backed round history.

## Current Features (v1)

- **Real Course Search & Tee Box Selection** — Look up courses via [OpenGolfAPI](https://opengolfapi.org), pick a tee box (e.g., Blue/White/Red) and 9- or 18-hole round length, and auto-fill hole-by-hole pars and yardages (with a **Custom Course** fallback for offline or unlisted courses).
- **Hole-by-Hole Scorecard** — Track score, par, yardage, fairways hit (automatically skipped on Par 3s), greens in regulation (GIR), and putts with live front-nine, back-nine, total score, and score-to-par calculations.
- **GPS Shot-by-Shot Distance Tracking** — Pick a club, tap **Start Shot** and **End Shot** at your ball to calculate distance in yards via GPS, and view or delete logged shots per hole.
- **Cloud Round History** — Automatically persists completed rounds, hole scores, and tracked shots to Supabase using silent anonymous authentication and Row Level Security (RLS), with read-only round summaries from history.

## Tech Stack

- **Flutter** — Cross-platform UI (Android, iOS, Web) with light and dark theme support
- **Riverpod 3** — State management (`Notifier` / `AsyncNotifier`)
- **Supabase** (`supabase_flutter`) — Postgres persistence, Row Level Security, and anonymous auth
- **OpenGolfAPI** — Real course search, tee boxes, and hole par/yardage lookup
- **Geolocator** — High-accuracy GPS coordinates and yardage distance calculations

## Local Setup

1. **Clone the repository**
   ```bash
   git clone https://github.com/ThePieman636/Scratch.git
   cd Scratch
   ```

2. **Configure environment variables**
   ```bash
   cp .env.example .env
   ```
   Fill in your `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`, and (optionally) `Scratch_Course_API_Key` in `.env`.

3. **Install dependencies**
   ```bash
   flutter pub get
   ```

4. **Run tests**
   ```bash
   flutter test
   ```

5. **Run the app**
   ```bash
   flutter run
   ```

## Roadmap (v2)

- **Multiplayer Rounds** — Track scores for playing partners in the same group
- **Expanded Stats & Analytics** — Scoring trends, handicap index estimation, club distance averages, and strokes-gained insights
- **Account Linking & Sync** — Upgrade anonymous sessions to full accounts for multi-device sync
- **Interactive Hole Maps** — GPS yardage to front/center/back of green and shot dispersion overlays
