# Sound credits (internal — not shown in the app)

Every i20 alert sound is cut from real recordings released under **CC0 1.0 (public domain dedication)** on Freesound.
Licence checked on each sound's page (link to creativecommons.org/publicdomain/zero) on 2026-11-28. Source = the public HQ preview of each sound.
Processing (Scripts/sounds/build_sounds.py): trim, high-pass 80 Hz, gentle low-pass (whistles 3.2 kHz), 3–20 ms fade-in, exponential fade-out, ≤1.5 s,
loudness to about −30 LUFS with sample peak capped at −18 dBFS (impulsive sounds are peak-limited, so they measure quieter). 16-bit PCM CAF, 44.1 kHz mono.

| File | Sound | Sources | Length | LUFS* | Peak dBFS |
|---|---|---|---|---|---|
| i20_bat.caf | bat crack + crowd swell | [Bat_hit2 by hashtagsmcgee](https://freesound.org/people/hashtagsmcgee/sounds/851452/) (CC0); [goalloop.wav by huubjeroen](https://freesound.org/people/huubjeroen/sounds/113698/) (CC0) | 1.32 s | -36.3 | -18.0 |
| i20_bell.caf | round bell | [Boxing Bell/Trip Gong by friendlyjoe](https://freesound.org/people/friendlyjoe/sounds/871008/) (CC0) | 1.4 s | -31.7 | -18.0 |
| i20_buzzer.caf | low short buzzer | [Buzzer Sound by rabeladdie](https://freesound.org/people/rabeladdie/sounds/828060/) (CC0) | 0.6 s | -31.4 | -18.0 |
| i20_chime.caf | soft metal ping (default / player rating / fallback) | [sonido-20-raqueta-contra-poste.mp3 by apovedq](https://freesound.org/people/apovedq/sounds/585747/) (CC0) | 0.6 s | -33.4 | -18.0 |
| i20_crowd.caf | soft crowd swell | [Short Crowd Cheer.flac by qubodup](https://freesound.org/people/qubodup/sounds/182571/) (CC0) | 1.35 s | -32.4 | -18.0 |
| i20_engine.caf | distant race-car pass | [Distant Loud Sports Car Vroom by Mr_KeybOred](https://freesound.org/people/Mr_KeybOred/sounds/377148/) (CC0) | 1.3 s | -31.5 | -18.0 |
| i20_full.caf | referee whistle, 3 blasts (last longer) | [Pfiff_whistle.wav by tommorawe](https://freesound.org/people/tommorawe/sounds/19825/) (CC0) | 1.22 s | -30.0 | -23.6 |
| i20_goal.caf | ball into the net + short crowd swell | [hockey net by Luisa_Sanchez](https://freesound.org/people/Luisa_Sanchez/sounds/816988/) (CC0); [Soccer stadium Oehh 2.wav by Sandermotions](https://freesound.org/people/Sandermotions/sounds/494361/) (CC0) | 1.37 s | -35.7 | -18.0 |
| i20_half.caf | referee whistle, 2 short blasts | [Pfiff_whistle.wav by tommorawe](https://freesound.org/people/tommorawe/sounds/19825/) (CC0) | 0.68 s | -30.0 | -23.3 |
| i20_kick.caf | ball kick thump | [Soccer Ball Kick by bittermelonheart](https://freesound.org/people/bittermelonheart/sounds/555042/) (CC0) | 0.35 s | -40.6 | -18.0 |
| i20_kickoff.caf | referee whistle, 1 short blast | [Pfiff_whistle.wav by tommorawe](https://freesound.org/people/tommorawe/sounds/19825/) (CC0) | 0.42 s | -30.0 | -22.7 |
| i20_pop.caf | tennis ball pop | [Tennis-Ball-Hit by kletton97](https://freesound.org/people/kletton97/sounds/710041/) (CC0) | 0.4 s | -41.1 | -18.0 |
| i20_puck.caf | puck hit + post ping + very muted low horn | [Hockey Ball.wav by PerMagnusLindborg](https://freesound.org/people/PerMagnusLindborg/sounds/324246/) (CC0); [sonido-20-raqueta-contra-poste.mp3 by apovedq](https://freesound.org/people/apovedq/sounds/585747/) (CC0); [Fog Horn 1.wav by 1UpArcade](https://freesound.org/people/1UpArcade/sounds/316977/) (CC0) | 1.1 s | -38.8 | -18.0 |
| i20_red.caf | whistle + card flick | [Pfiff_whistle.wav by tommorawe](https://freesound.org/people/tommorawe/sounds/19825/) (CC0); [1cards.wav by bigmac4029](https://freesound.org/people/bigmac4029/sounds/120508/) (CC0) | 0.54 s | -30.0 | -21.6 |
| i20_swish.caf | basketball net swish | [Basketball Swish by vhschool2019](https://freesound.org/people/vhschool2019/sounds/716930/) (CC0) | 0.5 s | -36.4 | -18.0 |
| i20_var.caf | quick double whistle | [Pfiff_whistle.wav by tommorawe](https://freesound.org/people/tommorawe/sounds/19825/) (CC0) | 0.32 s | -30.0 | -21.7 |

*Integrated loudness measured with ffmpeg ebur128 on the file padded with 1 s of silence (so sub-400 ms files can be gated).
