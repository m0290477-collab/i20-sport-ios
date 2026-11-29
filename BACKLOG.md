# i20 Sport — backlog (next release)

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
