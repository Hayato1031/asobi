# asobi examples

Each file is a complete Ruby sketch. From the repository root, try the flower first.

```sh
ruby exe/asobi examples/flower.rb
```

A browser opens with a spinning flower. Edit the sketch and save to see your changes. Press Ctrl-C in the terminal to stop.
With the gem installed, you can also run `asobi examples/flower.rb` or `ruby examples/flower.rb`.

| file | what it shows |
|---|---|
| `flower.rb` | a petal, copied and fanned out |
| `night_sky.rb` | glowing stars that twinkle, and a glowing full moon |
| `dot_wave.rb` | a wave of bouncing dots (`one_by_one`) |
| `ring_pulse.rb` | a ring of dots that pulse one by one |
| `rings.rb` | concentric rings |
| `sequence.rb` | a number sequence as stars (`to_art` with `as:`) |
| `typography.rb` | a word, letter by letter |
| `tiles.rb` | a grid pattern (`change_each`) |
| `hearts.rb` | bouncing hearts that change colour |
| `planets.rb` | your own `Planet` class, made a picture with `to_art` |
| `spiral.rb` | a sunflower-seed spiral |
| `neon_flower.rb` | glow, screen blending, a trail and film grain |
| `kaleidoscope_lace.rb` | kaleidoscope lace for a VJ set: threads that drift with `noise(loop: t)`, mirrored by `kaleidoscope`, pulsing at `bpm 128` |
| `wormhole.rb` | a neon tunnel that bends with `noise`, with waves of colour in beats (`shift_color(beats: 4)`) |
| `aurora.rb` | blurred, screen-blended waves |
| `paper_cutouts.rb` | paper cut-outs with soft shadows |
| `through_a_heart.rb` | gradient stripes seen through a heart-shaped window (`clipped_by`) |
| `chimes.rb` | a ring of notes to click, and a bell (`when_clicked`, `sounding`) |
| `knob_flower.rb` | a lace flower to play with two knobs (`by(:slider, :twist)`, `by(:slider, :open)`) |
| `crt_radar.rb` | a radar on an old CRT screen; press g to jam it (`crt:`, `glitch: when_pressed("g", toggle: true)`) |
| `crown.rb` | a crown of 36 rings, each rising with its band of the song (`by(:music, bands: 36)`) |
| `twist.rb` | 36 squares that spin on every kick while the screen glitches (`ease: :snap`, `glitch: on_beat(:music)`) |
| `bloom.rb` | flat outlines that become a deep flower under the mouse; the bass opens it and the high notes twist it (sums with `by(:mouse_x)`) |
| `marbles.rb` | a photo of glass marbles in a kaleidoscope, in six lines (`image`) |
| `harp.rb` | a harp of light: draw the mouse across the strings, and each rings to its end (`when_hovered`, `sounding`) |
| `ridges.rb` | ridges that rise on the beat and run to the far end; the beat can come from Sonic Pi (`bpm on_osc("/beat"), start: 120`) |
| `ribbon.rb` | a ribbon of 46 threads to bend, twist and spread with the knobs of a MIDI controller (`by(:midi, cc: 21)`), on the beat of a DAW (`bpm on_midi(:clock)`) |

`crown.rb`, `twist.rb`, `bloom.rb` and `marbles.rb` play `beat.wav`, the four-second drum loop next to them (the same file as in `reactions/`). Click the page once to let the sound start.

## Showcase

Bigger pieces live in `showcase/`. Run Silk with `ruby exe/asobi examples/showcase/silk.rb`.

| file | what it shows |
|---|---|
| [`showcase/silk.rb`](showcase/silk.rb) | 210 ellipses sway in sequence like rippling silk. Move `fold` and `open` to shape the folds. |
| [`showcase/hanabi.rb`](showcase/hanabi.rb) | fans of sparks that open one by one and leave streaks |
| `showcase/phyllotaxis.rb` | 400 seeds on a sunflower spiral (`in_spiral`) |
| `showcase/type_rings.rb` | letters on three rings, turning against each other |
| `showcase/orbits.rb` | your own `Planet` class with glowing tails (`to_art`, `trail`) |
| `showcase/seigaiha.rb` | the Japanese wave pattern with a tide of colour (`shift_color`) |
| `showcase/bubble_sort.rb` | every swap of a bubble sort, drawn as it happens |

## Reactions and sound

Pieces in `reactions/` react to clicks, keys, the pointer, sound, OSC and MIDI, and some make sound. Click the page once to let sound start. Run one with `ruby exe/asobi examples/reactions/instrument.rb`.

| file | what it shows |
|---|---|
| `reactions/click_and_hover.rb` | flowers that open when clicked, stars that turn while the pointer is over them |
| `reactions/follow_the_pointer.rb` | a picture that turns and changes colour with the pointer (`by(:mouse_x)`, `by(:mouse_y)`) |
| `reactions/mic_vj.rb` | a VJ sketch that follows the microphone (`by(:mic, :low)`, `on_beat`) |
| `reactions/instrument.rb` | bars that play notes when clicked, and drums on the keys a, s, d, f (`sounding`) |
| `reactions/music_vj.rb` | a VJ sketch that plays its own loop and follows it (`play`, `by(:music, :low)`, `on_beat(:music)`) |
| `reactions/self_portrait.rb` | a sketch that reads its own code and draws it: every line is a ring of letters, and the music sweeps a light over it |
| `reactions/bloom.rb` | a flower that becomes a deep shape under the mouse: values in sums (`by(:mouse_x) - 0.5`), and the music opens and twists it |
| `reactions/marbles.rb` | a photo of glass marbles in a kaleidoscope (`image`); the mouse slides it behind the mirrors |
| `reactions/harp.rb` | a harp of light: move the pointer across the strings (`when_hovered`), and Sonic Pi plays each one (`sending`). Run it with `asobi`, then paste the Sonic Pi code at the top of the file |
| `reactions/sonic_pi.rb` | a lace flower that moves with Sonic Pi over OSC: the bass opens the petals, every kick jumps the beads and glitches the screen (`by(:osc, "/bass")`, `on_osc("/kick")`). Run it with `asobi`, then paste the Sonic Pi code at the top of the file |
| `reactions/ridges.rb` | ridges on the beat of Sonic Pi, at any tempo (`bpm on_osc("/beat")`): the bass lifts them, the snare glitches the screen, and what reaches the far end rings a bell in Sonic Pi (`sending`). Run it with `asobi`, then paste the Sonic Pi code at the top of the file |
| `reactions/ribbon.rb` | a ribbon to play with a MIDI controller: three knobs bend, twist and spread it, a pad glitches the screen, and it follows the clock of a DAW (`by(:midi, cc: 21)`, `on_midi(note: 36)`, `bpm on_midi(:clock)`). How to find the numbers of your own knobs is at the top of the file |

リポジトリのルートで `ruby exe/asobi examples/flower.rb` を実行すると、ブラウザに回転する花が表示されます。コードを書き換えて保存すると、表示も更新されます。[日本語の使い方](../README.ja.md)
