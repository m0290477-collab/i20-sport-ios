# Build 30 (coded 2026-12-01 on b24, compile-checked only, not released)
- Live pitch: the game page's Pitch tab is now "Live pitch" (right after Summary) and a small live pitch sits on top of a
  live soccer game's Summary (tap → tab). Drawn only from the relay's match data: pressure zone + attack arrow + pressure
  strip from momentum, real shot positions (last 10 min bright, goals ringed gold), a 0–90' key-events line (goals,
  cards, VAR, shot ticks), shots / on target / xG per side. Shown once ANY feed exists; a "Partial data" chip + a line
  naming what the match sends when momentum, shots or events are missing. No ball-tracking feed exists → never claimed.
- Onboarding: welcome → leagues → teams → players → Notifications (last). New "Alerts you get": Goals, Line-ups,
  Kick-off, Full time, Red cards, wired to prefs.alertKinds / prefs.lineupAlerts (same as Settings → Alerts); system
  default sound only. Skip on leagues/teams/players jumps to Notifications. Upgraders who never saw it: startStep 4.
- Speed / links: team Overview reads ahead its top scorer + injured/suspended players (PlayerLoader.warm, 8, after 0.6 s);
  top scorer card opens his page by source id; injury rows without an id are plain text; club Overview shows the head
  coach from relay /pp/team?id=<free-data team id> (mc/team teamId) and opens the coach page by that id. US-sport
  coaches are not shown (no coach page exists for that id space).
- Legends: Cricket (Wisden Cricketers of the Century, 2000: Bradman, Sobers, Hobbs, Warne, Richards) and Rugby (Radio
  Times 2023 top 5: Lomu, McCaw, Carter, Wilkinson, O'Driscoll) with epithets, trophy cabinet, records, moments, career,
  numbers in all 5 languages (legend data now carries tr/fr/es maps). Fixed: women's #6 "Sun Yat-sen" → Sun Wen.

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
