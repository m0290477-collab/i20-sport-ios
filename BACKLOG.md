# i20 Sport — backlog (next release)

## Build 7 (2026-11-28) — shipped in one release build
Done: collapsing header + pinned tabs with per-tab scroll memory · page tint cross-fade while swiping · referee / venue / coach
pages (coach photo when the free data has one, our monogram/stadium art otherwise, missing fields hidden) · lineup header
(formation, coach, XI average age + value, referee, venue + weather) · tappable lineup players, bench, form rows, people rows ·
minute badge on live rows · calendar jump-to-date on Home · live pitch (approximate, from momentum + events, labelled
illustrative, redrawn only on new data) · Highlights tab after full time: our 2D goal replay from shot data + official
league/club video (relay verifies the channel via oEmbed and that embedding is allowed; sandboxed web view, every
navigation/new window blocked) · fan player ratings + "Who will win?" (relay, one per phone) · team comparison radar +
last-10 stats + W/D/L · key angle (on-device model when available, template otherwise; Arabic = template) · Transfer
Center (completed moves only) · Lineup Builder (7 formations, team pre-fill, share image) · Predict game with private
leagues (nickname + 6-letter code, 3/1 points, no money) · team honours with our own trophy art (4 trophy images redrawn
so none resembles an official design) · no Apple names in UI copy.
Skipped: light theme (whole UI is hand-tuned for black; not safe to ship untested) · player honours (no free data source).

Scope freeze agreed with the owner on 2026-11-28 for build 5. Everything below is **not started** in this
release (or exists only behind a `FeatureFlags` switch that is off). Free data only, perf/heat rules apply.

## Extras approved 2026-11-28 (second batch)
- On-device AI match summary (Foundation Models, iOS 26, availability-checked, template fallback), Arabic + English
- Spoken goal commentary (AVSpeechSynthesizer, toggle)
- Team theme accent + alternate app icons (4–6 colourways of the current icon)
- Venue weather via Open-Meteo through the relay (match info currently shows the match-centre weather when present)
- VoiceOver live score announcements
- Offline replays: cache finished games' timelines for Time Machine
- Spotlight indexing (teams/players/games), interactive widgets (follow/unfollow, next/prev) with App Intents
- Shortcuts automations, iMessage extension (score card, no URLs), SharePlay watch party
- Apple Watch app + complication + goal haptics, iPad layout

## Owner backlog list (third batch)
Match: penalty shootout tracker · VAR decision log · substitution impact · xPts · live "if it ends now" table ·
heat zones · pass-network-lite · pace meter · travel distance · kickoff countdown everywhere.
Teams/players: depth chart · age curve · form sparkline · milestones tracker · birthday badges · honours cabinet ·
stadium page · rivalry pages.
Personal: favourite-team home theme · daily streak · predictions with friends + leaderboard (relay, no money) ·
"my season" · game notes · kickoff reminders (5/15/60 min) · density setting · haptic profiles.
System: multi-game Live Activity · Lock Screen widgets (circular/inline/rectangular) · StandBy night mode ·
Action Button shortcut · Handoff · iPad split view · Mac (Designed for iPad).
Legends: era filter · greatest XI builder · daily trivia · records board.
Accessibility: Dynamic Type audit · VoiceOver labels audit · high-contrast · colour-blind palettes.

## Notification kinds held back (data not reliable in the free feed)
- Soccer: penalty missed/saved, lineups announced, yellow cards
- NBA: big run, player milestones, end of quarter
- NHL: power-play goal (feed does not mark strength on the scoreboard)
- Tennis: set won (per-set completion not verified live)
- F1: lead change (live running order not verified)

## Build 8 (coded 2026-11-28, not released)
- Leagues: 121 in one flat list (95 new, off by default). ESPN-covered ones verified from the sandbox; Arab/North African
  leagues (Iraqi Stars League, Egyptian PL, Qatar SL, UAE PL, Botola Pro, Kuwait PL, Algerian L1, Tunisian L1) come from
  the relay (`server/fmsb.js`, keys `soccer/fm.<id>`). Dropped (no free data): MotoGP, EuroLeague, IPL/PSL (no games now).
- Onboarding v2: welcome → leagues → teams → favourite players (photos). Followed players: Home row + relay alerts
  (goal, red card, full-time rating). Customize → Your Players.
- Moments tab (soccer from match-centre events; other sports from scoring/key plays): player photo + stat line,
  2D replay for goals with shot data, 6 preset reactions, heat meter, 8 preset chants (EN/AR), Moment of the match
  vote at full time, share image (rendered on demand), hottest moment on the Live Activity (relay `b8.js`).
- Widgets: My Team (small + Lock Screen circular/rectangular/inline), Today (medium), League table (large, configurable).
- Match Day: opt-in toggle (Settings → Notifications); relay sends push-to-start ~1 h before a followed team's game.
- Voice: "Score of <team>", "Next game of <team>" phrases; shortcut parameters refresh when teams change.
- NOT done: Watch app + complications (needs a watchOS target, App ID com.i20i.sport.watchkitapp and signing in CI).
- Relay changes need deploying to /opt/i20-relay (relay.js, fmsb.js, b8.js, Dockerfile) before the app's new
  relay features work: Arab leagues, Moments counts, player alerts, Match Day.

## Performance diagnosis — owner-reported hangs, heavy images, slow opens (2026-12-01, at build 24 / eb99f23)

Owner's report from his phone: the app hangs/freezes, images are heavy and don't open quickly, and everything is slow to open. Read-only code diagnosis (nothing changed). Ranked by likely impact — please fix in this order:

1. **Every request (data + images) goes through the one relay first, with long fall-back timeouts.** `Shared/Upstream.swift` rewrites every allow-listed host to the relay (`https://i24i.com/srv/` primary, `https://srv.irqus.com/i20/` fallback — `Shared/RelayHost.swift`). `ESPNClient.getFast` waits up to 6 s on the relay before falling back to the direct source; `Upstream.data` allows 8 s. When the relay is slow or cold, every screen open and every first-time image pays that latency — matches the "everything is slow" report. After a failure the relay is skipped for only 60 s (`Upstream.Gate`), so the penalty recurs. Fix direction: shorten relay timeouts / race relay vs direct; move image traffic off the relay path.
2. **Launch gate holds the splash while a prefetch burst saturates the connection pool.** `App/Views/LaunchGate.swift`: gate shows min 0.35 s / max 1.2 s while `prefetch()` fires scoreboards for up to 10 home leagues + every followed-team league × (today + upcoming + yesterday) + 8 crest downloads, all through a 6-connections-per-host pool; `RootView.swift:505` then loads "upcoming" boards for up to 12 more followed leagues. The first screen queues behind the burst. Fix direction: cut the prefetch set (today only); release the gate on first data.
3. **Image resizer is bypassed on the biggest pictures — full-resolution downloads.** `ImageCache.sizedURL` (`App/Services/ImageCache.swift:156`) rewrites only when `maxPixel < 600` and the URL has no query string. Player headshots at exactly 600 px (`App/Views/B10/PlayerP2.swift:195`) miss the guard → full ESPN headshot PNGs download whole (build-17 note in code: 600×436, 232 KB vs 19 KB resized ≈ 12×). Source URLs are the largest variant by construction (`Shared/Models.swift:286` builds `…/headshots/soccer/players/full/<id>.png`). Legends heroes decode at up to 2,400 px (`App/Views/Legends/LegendsV2.swift`) and on a relay-mirror miss fall back to the original multi-MB Wikimedia file. Stadium art at 1,100 px (`App/Views/B10/PeopleC1R1S1.swift:334`). The cache itself is sound (NSCache 400 items/96 MB, ~200 MB disk, in-flight dedup, off-main-thread downsampling decode) — the waste is download bytes + decode size at these classes. Fix direction: bucket-based resizing with no <600 cliff, handle query URLs, cap hero decode near screen size × scale.
4. **Opening one game fans out into competing fetches.** `App/Views/GameDetailView.swift` loads its own detail + MatchCenter + video + story, plus `prefetchDetail` for up to 4 neighbouring games (each a full summary fetch + parse) on the same 6-connection pool and relay; `DataStore.prewarmFinished` also auto-loads detail + story + videos for up to 3 newly-finished followed games during live polling. Fix direction: defer neighbour prefetch until the open page's own data + images land; drop finished-game prewarm to detail-only.
5. **Legends screens carry the heaviest compositing stack.** `LegendsV2.swift:47-95`: full-frame `blur(radius: 19.5)` + saturation backdrop under the photo, then saturation/contrast and a softLight gradient overlay, optional Ken Burns drift; duel view adds `blur(radius: 23.5)` (line 473) — all over images decoded at up to 2,400 px (see 3). Game-page header keeps the tinted radial-gradient washes (`GameDetailView.swift:342-375`, mitigated by `.drawingGroup()`) and an `.ultraThinMaterial` bar (line 1218). Fix direction: pre-blur the backdrop once at decode size (or a static tint); drop whole-stack saturation/contrast during paging.
6. **Splash crop (owner's screenshot: green bands top/bottom).** The splash is a single baked raster — `splash.png` is 1320×2868 px (440×956 pt), the only variant in `Splash.imageset`. `LaunchGateView` (`LaunchGate.swift:128-138`) draws `Image("Splash")` at intrinsic point size — no `.resizable()`, no `.scaledToFill()` — centered over `Color("LaunchBG")`; the system launch screen (`Config/App-Info.plist`: `UIImageName=Splash`, `UIImageRespectsSafeAreaInsets=false`) centers it the same way. Any size mismatch guarantees bands or clipping. Note: the repo asset exactly matches the owner's 1320×2868 screen, so on his phone the shipped build's asset or iOS's cached launch-screen snapshot likely differs from the repo PNG — worth a delete/reinstall check. Fix direction: draw the splash as a resizable fill, or rebuild it from the background colour + vector ball/wordmark.
7. **Update churn — re-verified as mostly FIXED; residuals are second-order.** Per-key observation (`App/Services/Slices.swift`), relay diffs (`DataStore.applyDiffs`) and hash/ETag gating (`ResponseMemo`) mean polls no longer rebuild whole pages. Residuals: every successful scoreboard fetch re-encodes the whole board to `DiskCache` (the "upcoming" board is a 7-day range capped at 300 games); `apply()` walks all games on the main actor per poll; `prefs.didSet` calls `WidgetCenter.reloadAllTimelines()` on any prefs write; `TeamLogo.candidates` (`Components.swift:196-205`) tries a speculative "-dark" crest URL first (one wasted relay round-trip per crest with no dark variant, first display only).

Not verifiable from code alone: relay latency on the owner's network (cause 1 vs 2 ranking needs a device-side trace — the app already ships `PerfRecorder`/`PerfHooks`, a perf-session export from his phone would settle it); the shipped IPA's splash asset vs the repo PNG (cause 6); actual payload sizes for his followed leagues.
