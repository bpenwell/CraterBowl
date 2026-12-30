# Sound effect credits

In-match cues played by `src/game/components/sfx.gd` (#543). Every source is **CC0 1.0** (public
domain dedication, https://creativecommons.org/publicdomain/zero/1.0/): commercial use and
redistribution are allowed and credit is optional. We credit the authors anyway. Licences were
checked on each sound's own page on 2026-11-30.

| File | Cue | Source | Author | Edit |
|---|---|---|---|---|
| whistle.ogg | end of a play | [Referee whistle blow, gymnasium](https://freesound.org/people/SpliceSound/sounds/218318/) (Freesound 218318, mirrored on [Wikimedia Commons](https://commons.wikimedia.org/wiki/File:218318_splicesound_referee-whistle-blow-gymnasium.wav)) | SpliceSound | 0.07-1.35 s: the blast plus a short tail, faded out; mono Vorbis q5 |
| huddle_clap.ogg | huddle break | [Hand Clap](https://freesound.org/people/stuntstudio/sounds/421711/) (Freesound 421711, HQ preview) | stuntstudio | the second of four claps (0.965-1.30 s), faded out; mono Vorbis q5 |
| catch.ogg | catch, interception, kick catch | `impactSoft_medium_000` from [Impact Sounds](https://kenney.nl/assets/impact-sounds) | Kenney (kenney.nl) | unchanged |
| tackle.ogg | tackle, sack | `impactPunch_heavy_000` from [Impact Sounds](https://kenney.nl/assets/impact-sounds) | Kenney (kenney.nl) | unchanged |
| kick.ogg | kick | `impactPunch_medium_000` from [Impact Sounds](https://kenney.nl/assets/impact-sounds) | Kenney (kenney.nl) | unchanged |
| throw.ogg | throw | `swish-1.wav` from [Swishes Sound Pack](https://opengameart.org/content/swishes-sound-pack) | artisticdude | mono Vorbis q5 |

## Original cues (#876, #893)

The big-event cues and the two button sounds are original to Crater Bowl: `tools/sfx/synth_cues.gd` synthesizes each one from
sine partials and seeded noise (no samples or third-party recordings) and writes 16-bit mono WAV at
22.05 kHz. They are dedicated to the public domain under CC0 1.0 like the rest of this folder. To change
one, edit its recipe and re-run `godot --headless --path . -s res://tools/sfx/synth_cues.gd` (fixed
seed, so an unchanged recipe writes the same bytes).

| File | Cue | Recipe |
|---|---|---|
| incomplete.wav | incompletion (with the whistle) | three dull bounces under a soft falling tone |
| big_hit.wav | tackle at 15+ yd/s closing speed, instead of tackle.ogg | pad crack, sub thump, crunch, second body |
| touchdown.wav | touchdown | brass-like G4 C5 E5 lead-in, held C major chord, timpani, cymbal wash |
| interception.wav | interception (after catch.ogg) | short diminished stab, then a lower held one that sags, timpani |
| fumble.wav | fumble (after tackle.ogg) | five off-beat ball bounces under a two-note trill |
| explosion.wav | Chaosball explosion (with the whistle) | sub-bass boom, darkening noise blast, debris crackle |
| ui_tick.wav | button hover / nav focus (#893, `src/ui/ui_sounds.gd`, UI bus) | 2.4 kHz ping gone in a few ms over a tiny noise click |
| ui_click.wav | button press (#893, UI bus) | two quick rising blips a fifth apart (A5, E6) |

`crowd_bed.wav` (the crowd bed, #875, played by `src/game/components/crowd.gd` on the Crowd bus) is original too:
`tools/sfx/crowd_bed.py` synthesizes it, with no samples. Provenance: `ASSETS.md`.

Optional in-game attribution line: `Sound effects: SpliceSound, stuntstudio (freesound.org), Kenney (kenney.nl), artisticdude (opengameart.org), all CC0.`
