# i20 Sport — iOS

Fast, dark, team-coloured live scores for iPhone (iOS 18+), built in SwiftUI with **zero third-party packages** and **$0 data** (public endpoints only, no keys, no subscriptions).

- Bundle ids: app `com.i20i.sport`, widgets `com.i20i.sport.widgets`, App Group `group.com.i20i.sport`
- Display name: **i20 Sport** · Support: https://i20i.com · Privacy: https://i20i.com/privacy (page to be published)
- Own wordmark and icon (green "i20"). No Apple names, icons or Apple TV buttons (App Store guideline 4.1).
- **No news anywhere** in the app (by design).

## Build

```bash
brew install xcodegen
xcodegen generate          # creates I20Sport.xcodeproj from project.yml
open I20Sport.xcodeproj    # pick your team for both targets, run on a device/simulator
```

Targets: `I20Sport` (app) and `I20Widgets` (WidgetKit extension: Home Screen widgets + Live Activity/Dynamic Island). Both use the App Group for prefs, disk cache and logo files.

## Architecture (speed first)

| Piece | File | What it does |
|---|---|---|
| ESPN client | `Shared/ESPNClient.swift` | Scoreboard, summary (game page), standings, teams, team schedule/roster. Lenient JSON reader (`Shared/JSON.swift`) so ESPN type changes don't break decoding. |
| DataStore | `App/Services/DataStore.swift` | One `@Observable` store. Disk copy shown instantly (stale-while-revalidate), parallel fetches (`TaskGroup`), request coalescing, TTLs (live 10 s, today 60 s, yesterday 30 min, standings 30 min, teams 7 days). Polls **only live games, only while visible** (12 s). |
| Disk cache | `Shared/DiskCache.swift` | JSON envelopes in the App Group, pruned after 14 days. App opens instantly offline. |
| Images | `App/Services/ImageCache.swift` | Memory + disk, off-main decode, de-duplicated downloads. |
| Player photos | `App/Services/PlayerPhotos.swift` | FotMob public image → ESPN headshot → numbered dot. FotMob id found once by name (public search suggest) and remembered. |
| Live Activities | `App/Services/LiveActivityManager.swift`, `Widgets/GameLiveActivity.swift` | Start/stop per game, auto-start for chosen teams/leagues, updates from app polling + `BGAppRefreshTask`. `PushRelay.endpoint` hook ready for a free push relay later. |
| Widgets | `Widgets/ScoresWidget.swift` | Small / Medium (6 games) / Large (16 games), My Teams or a league (App Intent config). Spoiler mode respected. |
| Legends | `App/Services/LegendsService.swift`, `App/Resources/legends.json` | 27 legends, 10 sports, 12 head-to-heads. Live upgrades from NHL/MLB/ESPN. |
| Strings | `Shared/Strings.swift` | English + Arabic table, instant in-app switch, full RTL (`layoutDirection`). Pitch, linescores and scores stay LTR on purpose. |

## Screens

- **Navigation**: no tab bar. Top-right glass capsule shows the current page; it morphs (matched geometry) into a glass menu with Settings (gear) and Edit. Swipe sideways between Search · Home · My Teams · Legends · each followed league. Each page tints the whole screen in its colour.
- **Home / My Teams / League**: Yesterday | Today | Upcoming card, sections per league, game rows (logos, condensed scores, loser dimmed, followed-team star + glow, records/odds pre-game, MLB bases), pinned day title on scroll, pull to refresh, empty + offseason states ("<League> Returns Next Season", "Follow Your Teams").
- **Game page**: sheet, swipe left/right to neighbouring games (edges peek), shrinking header on scroll, two-team diagonal gradient, Live Activity + Share buttons, scorers line. Tabs by sport: Stats (odds card, linescore, team-stat bars), Play-By-Play (All/Key, team-coloured edge bars), Lineup (formation pitch with photos, cards, goals, sub arrows; bench + subs), Box Score, Table (both teams highlighted), Series.
- **Standings**: per conference/group, zone colour bars, dashed zone dividers, legend ("1-4: Champions League"), followed teams highlighted; tap a team → team page.
- **Team page** (our addition): schedule, results, roster, standing summary, follow, spoiler toggle, Live Activity auto-start.
- **Customize**: followed leagues/teams on top, drag to reorder (Edit), full-row tap targets, drill into a league's teams.
- **Search**: Browse Sports grid; results grouped Games · Teams · Leagues with follow stars.
- **Settings**: language (System/English/العربية), Hide All Scores, goal haptics, Live Activities per team/league, show odds + American/Decimal/Fractional, support/privacy links, data sources.
- **Legends**: Messi vs Ronaldo pinned as the live pair, 11 more head-to-heads with the winning value in gold and a gold ring on the overall edge, filter by sport, full profiles (bio, live age, career path, grouped titles, key numbers with as-of dates and sources, records, photo credit + licence).

## Data sources (all free, no key)

| Data | Endpoint |
|---|---|
| Scores, odds (DraftKings via ESPN), situations | `https://site.api.espn.com/apis/site/v2/sports/{sport}/{league}/scoreboard?dates=YYYYMMDD[-YYYYMMDD]` |
| Game page (stats, plays, lineups, box score, embedded table, series) | `…/{sport}/{league}/summary?event={id}` |
| Standings | `https://site.api.espn.com/apis/v2/sports/{sport}/{league}/standings` |
| Teams / team / schedule / roster | `…/{sport}/{league}/teams`, `/teams/{id}`, `/teams/{id}/schedule` (+`?fixture=true` for soccer fixtures), `/teams/{id}/roster` |
| LeBron live career totals | `https://site.web.api.espn.com/apis/common/v3/sports/basketball/nba/athletes/1966/stats` |
| Ovechkin live | `https://api-web.nhle.com/v1/player/8471214/landing` |
| Ohtani live | `https://statsapi.mlb.com/api/v1/people/660271/stats?stats=career&group=hitting,pitching` |
| Soccer player photos | `https://apigw.fotmob.com/searchapi/suggest?term=…` → `https://images.fotmob.com/image_resources/playerimages/{id}.png` |
| Legend photos | Wikimedia Commons (free licences; author + licence credited on each profile) |
| Bios / figures | Wikipedia (permalinked revision per legend, read 2026-11-28) |

All ESPN endpoints and shapes above were checked against live responses on 2026-11-28 by compiling `Shared/` with Swift 6.0.3 on Linux and running it against the API (scoreboards for EPL/NBA/NFL/F1, summaries for soccer/NBA/NFL, standings EPL/NBA/NHL/MLS, team pages Real Madrid/Chiefs). These are unofficial public endpoints: they can change without notice — the lenient JSON layer and disk cache soften that.

## Legends (Scripts/gen_legends.py → App/Resources/legends.json)

Rules: exact numbers only (no "900+"); living legends = documented base with as-of date + live production; retired = sources cross-checked where a second source exists; disputed figures flagged; boxing shown as dated documented snapshots (no live feed).
Regenerate after editing figures: `python3 Scripts/gen_legends.py` (asserts 27 legends / 12 matchups / 10 sports and that every matchup row has data).

## Signing in Codemagic

1. Codemagic → Add application → GitHub → `m0290477-collab/i20-sport-ios` (Codemagic reads `codemagic.yaml`).
2. `ios-simulator` works immediately (unsigned).
3. For `ios-release`:
   - Apple Developer: create App ID `com.i20i.sport` (capabilities: **App Groups**, Push Notifications optional) and `com.i20i.sport.widgets` (**App Groups**); create App Group `group.com.i20i.sport` and tick it on both App IDs.
   - App Store Connect: create the app "i20 Sport" with bundle id `com.i20i.sport`; put its numeric Apple ID in `APP_STORE_APPLE_ID` in `codemagic.yaml`.
   - Codemagic → Teams → Integrations → App Store Connect API key; put its name in place of `APP_STORE_CONNECT_KEY_NAME`.
   - Codemagic → environment group `appstore_credentials`: `CERTIFICATE_PRIVATE_KEY` (an RSA private key for the distribution certificate) and `APPLE_TEAM_ID`.
   - Push a tag `v1.0.0` → signed IPA → TestFlight.

## Live updates (how fast, honestly)

- **Foreground, direct**: lists poll every ~5 s while something is live (60 s otherwise), the open live game page every ~2 s, both with ±15 % jitter and exponential back-off on errors/429, paused in the background. Identical responses are skipped without decoding (the feed sends no ETag; its CDN caches 5–8 s, so that is the real freshness floor). Soccer minute ticks locally between polls.
- **Relay (deployed)**: `server/` runs on the owner's VPS at `https://srv.irqus.com/i20/` (Docker stack `i20-relay`, loopback-only, nginx `/i20/`). It polls centrally every 1.5 s for live leagues and pushes `changed` events over SSE; the app refreshes just that league/game immediately and relaxes its own list polling to 15 s while connected. If the relay is down the app falls back to direct polling automatically. Health: `https://srv.irqus.com/i20/health`.
- **Background / Lock Screen**: without APNs, widgets and Live Activities only update when iOS grants background time (typically every 15+ min). The relay already contains the APNs sender (Live Activity push-to-update + goal alerts); it is **off** until the `.p8` key is configured (see server/README.md). The app then also needs the Push Notifications capability (`aps-environment`) in the App ID + entitlements.

## Feature list (v1)

Scores · game sheet (Facts / Commentary / Lineup / Table / Stats / H2H for soccer; Stats / Play-by-Play / Box Score / Series / Table for US sports) · ratings on the pitch with event icons + legend, player of the match, injured & suspended with expected return, predicted lineup label, momentum graph, shot map with xG, top stats (soccer match-centre data via the relay) · win probability · 30-second catch-up · instant animated moment cards (shareable as MP4) · full-time stats recap · official short clips listed in the game JSON (≤150 s, inline) · community "Who will win?" vote (relay, one per device) · watch-party emoji bursts (relay) · stream-delay sync with "goal just happened on my TV" calibration · Time Machine replay (1×/10×/60×) · live table during the matchday · what-if simulator · team pages (schedule, results, roster, calendar export, goal alerts, spoiler mode, Live Activity auto-start) · player pages (bio, injury status, season/career, last 10, splits, awards, compare) · spoiler mode · Arabic/English RTL · Siri/Shortcuts · widgets (scores S/M/L, countdown, StandBy/Lock Screen) · Control Center control · Live Activities + Dynamic Island · While You Slept morning card + notification · share image cards · Legends (45 legends, 14 sports, 18 head-to-heads, timeline slider, on this day, custom compare, quiz) · Credits & Licenses screen.

The UI shows no data-provider names. Photo credits required by the free licences are in Settings → Credits & Licenses.

## Known limits / next steps

- Not built in v1 (stubbed/omitted): watchOS app + complication, iPad multi-game split view, predictions/bracket game with friends, Legend DNA, i20 Wrapped, player radar charts and heatmaps (no free per-player attribute/heatmap data wired), team of the week / league top-scorer tables, trend sentences ("unbeaten in 8"), market values (only present in the match-centre JSON; not shown), direct Instagram Stories deep link (needs a Facebook App ID; the system share sheet works), Sofascore data, YouTube highlights (dropped by owner).
- The match-centre data comes from an unofficial public JSON through the relay; it can change or be blocked. The app degrades to the basic game data.


See the hand-off notes in the repo's first commit message and the list below: