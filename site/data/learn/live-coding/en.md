---
title: "Tutorial: Live coding visuals in Ruby"
description: "Change Ruby code while the picture keeps moving. Start with one number, then add a tempo, a knob and a key, put the picture on a second screen and record it, all in the browser."
---

Live coding is a performance where you edit code on the fly while the picture keeps moving. In this tutorial, you will use **asobi**—a Ruby gem for drawing and animating visuals—to evolve a moving tunnel of lines step by step without ever stopping playback.

You do not need any live coding experience. Every step—from editing a number to adding tempo, a knob, a key trigger, a projector window, and video recording—works right in the browser [playground](playground).

If you prefer writing in your own code editor, [install asobi](guide#install) and run `asobi sketch.rb`. The picture updates the same way every time you save.

## 1. Get a picture moving

Open the playground, clear the sample code, and paste this in. Forty nested triangles shrink into the distance and rock from side to side.

```ruby
require "asobi"

gate = polygon(3, 640).outlined(:springgreen, width: 1.6)
gates = gate.repeat(40).change_each { |one, t| one.scale(0.02**t) }
tunnel = gates.sway(every: 12, by: 60).one_by_one(gap: 0.02)

show tunnel.glowing(2), on: :black, paper: [480, 270]
```

![A green triangular tunnel swaying gently from side to side](art)

- `polygon(3, 640)` draws a triangle of radius 640—much larger than the canvas `paper: [480, 270]`, so the closest triangle frames the edge of the screen like the mouth of a tunnel.
- `one.scale(0.02**t)` shrinks each layer from full size at the front (`t = 0`) down to `0.02` at the back, giving a smooth sense of depth.
- `sway(every: 12, by: 60)` rocks 60 degrees left and right over 12 seconds. Adding `one_by_one(gap: 0.02)` delays each deeper triangle by 0.02 seconds.

**Try it:** Change `polygon(3, 640)` to `polygon(4, 640)` for a square tunnel.

## 2. Change one number

While the tunnel is moving, change `gap: 0.02` to `gap: 0.12`.

```ruby
require "asobi"

gate = polygon(3, 640).outlined(:springgreen, width: 1.6)
gates = gate.repeat(40).change_each { |one, t| one.scale(0.02**t) }
tunnel = gates.sway(every: 12, by: 60).one_by_one(gap: 0.12)

show tunnel.glowing(2), on: :black, paper: [480, 270]
```

![A green tunnel twisted by the longer delay between its layers](art)

About half a second after you stop typing, the new picture takes over and the tunnel twists deeper as the delay between layers grows.

Notice that **the animation never jumps back to zero**. The clock above the canvas keeps counting forward uninterrupted.

![Before the edit (7.6s), right after (8.0s), and continuing (10.0s), with a green vertical marker where the code updated](edit.webp)
Before, just after, and following the edit (the vertical green line marks the moment the code updates).

**Try it:** Change `gap: 0.12` to `gap: 0.3` for an even tighter twist.

## 3. Add a line

Next, duplicate the moving tunnel, flip it upside down, recolour it teal, and layer the two together. If an error pops up while you are partway through typing a line, just keep typing—the picture keeps running.

```ruby
require "asobi"

gate = polygon(3, 640).outlined(:springgreen, width: 1.6)
gates = gate.repeat(40).change_each { |one, t| one.scale(0.02**t) }
tunnel = gates.sway(every: 12, by: 60).one_by_one(gap: 0.12)
twin = tunnel.flip.colored(:teal, all: true)

show (tunnel + twin).glowing(2), on: :black, paper: [480, 270]
```

![A flipped teal tunnel layered over the green tunnel](art)

New here: the `twin = ...` line, and `+ twin` inside `show`.

- `flip` mirrors the tunnel vertically, and `colored(:teal, all: true)` repaints all 40 lines inside it (`all: true` overrides the `:springgreen` already painted on each layer).

**Try it:** Change `:teal` to `:dodgerblue` for a bright blue second tunnel.

## 4. Move on the beat

To stay locked to music, switch from seconds to beats. Put `bpm 120` at the top (120 beats per minute, so 1 beat is 0.5 seconds), and add a pulse of white light that races down the tunnel on every beat.

```ruby
require "asobi"

bpm 120
gate = polygon(3, 640).outlined(:springgreen, width: 1.6)
gates = gate.repeat(40).change_each { |one, t| one.scale(0.02**t) }
tunnel = gates.sway(beats: 24, by: 60).one_by_one(gap: 0.12)
twin = tunnel.flip.colored(:teal, all: true)
light = gates.colored(:white, all: true).flash(beats: 1, ease: :snap)
  .one_by_one(gap: beats(0.025))

show (tunnel + twin + light).glowing(2), on: :black, paper: [480, 270]
```

![White triangular flashes racing from front to back on every beat](art)

Four small updates here:

- Added `bpm 120` at the top.
- Replaced `every: 12` (12 seconds) with `beats: 24` (24 beats). At 120 BPM, 24 beats is still 12 seconds, so the motion transitions seamlessly without jumping.
- Built `light` and added `+ light` in `show`. `flash(beats: 1, ease: :snap)` flashes crisp white once per beat and fades sharply, while `one_by_one(gap: beats(0.025))` sends the flash rippling from front to back.

**Try it:** Change `bpm 120` to `bpm 90` to slow down both the sway and the flashes. Because changing `bpm` alters the duration of the 24-beat sway, the shape jumps once on that edit—if you want smooth transitions during a live set, pick your tempo before you start.

## 5. Keep a knob ready

During a performance, you will not always have both hands free to type. Add an on-screen knob (slider) that you can grab at any time.

```ruby top
require "asobi"

bpm 120
turn = by(:slider, :turn)
gate = polygon(3, 640).outlined(:springgreen, width: 1.6)
gates = gate.repeat(40).change_each { |one, t| one.scale(0.02**t) }
tunnel = gates.sway(beats: 24, by: 60).one_by_one(gap: 0.12)
twin = tunnel.flip.colored(:teal, all: true).spin.by(turn)
light = gates.colored(:white, all: true).flash(beats: 1, ease: :snap)
  .one_by_one(gap: beats(0.025))

show (tunnel + twin + light).glowing(2), on: :black, paper: [480, 270]
```

![Dragging the turn knob at the bottom right rotates only the teal tunnel](art)
The `turn` knob at the bottom right works here on this page, too.

New here: `turn = by(:slider, :turn)`, and `.spin.by(turn)` at the end of `twin`.

- `by(:slider, :turn)` places a knob named `turn` at the bottom right of the picture (move your mouse over the picture if the controls are hidden).
- Dragging it spins only the teal tunnel (`twin`).
- **The knob keeps its value across edits**—when you change your code later, it stays right where you left it.

**Try it:** Add `, chromatic: turn` at the end of the `show` line (`paper: [480, 270], chromatic: turn`). Now the same knob splits the RGB colours as it turns the tunnel.

## 6. Make a mistake on purpose

The biggest fear in live coding is breaking the screen with a typo. Test it right now on purpose.

We want the white flash to fire only when you press the `a` key by adding `.when_pressed("a")` to `light`. Deliberately drop an `s` and type `.when_presed("a")` instead.

A red bar appears at the bottom of the picture:

```text
play.rb:10  asobi has no when_presed (did you mean when_pressed?). Write it like circle.pulse.when_pressed("a")
```

It points straight to the line number and suggests the right word—and **the last working picture keeps moving the whole time**. Fix the spelling to `.when_pressed("a")`, and the red bar disappears as the updated visual takes over.

```ruby
require "asobi"

bpm 120
turn = by(:slider, :turn)
gate = polygon(3, 640).outlined(:springgreen, width: 1.6)
gates = gate.repeat(40).change_each { |one, t| one.scale(0.02**t) }
tunnel = gates.sway(beats: 24, by: 60).one_by_one(gap: 0.12)
twin = tunnel.flip.colored(:teal, all: true).spin.by(turn)
light = gates.colored(:white, all: true).flash(beats: 1, ease: :snap)
  .one_by_one(gap: beats(0.025)).when_pressed("a")

show (tunnel + twin + light).glowing(2), on: :black, paper: [480, 270]
```

**Before you press `a`:** Click the picture once first, so the key press goes to the picture rather than typing `a` into the code editor.

![Left and middle: the tunnel keeps animating even with the red error bar for when_presed; right: fixed to when_pressed and triggered with the a key](mistake-en.webp)
Left: right after the typo (43.2s). Middle: still animating with the error shown (44.6s). Right: fixed, with the `a` key firing the white flash (49.5s).

**Try it:** Change `.when_pressed("a")` to `.when_pressed("a", toggle: true)` so pressing `a` switches the flashing on and off.

## 7. Show only the picture, and record it

Leave the code from step 6 as it is—only change how you present it:

- **Full screen:** Click the picture, then press `f`.
- **Projector (second screen):** Click "Stage window" above the picture and drag the new window onto your second display. It opens showing your picture and code in a 3D sunset scene; in that window, press:
  1. `0` for the flat picture
  2. `C` to hide the code
  3. `F` for full screen

  Any code edits, knob turns, and key triggers in your main window carry straight over, with no knobs or buttons shown to the audience.
- **Record video:** Click the picture and press `r` to start recording; press `r` again to stop and download a video file. Knobs and buttons are not included in the recording.

![Playground with editor and knob in front; clean Stage window showing only the visuals behind it](windows-en.webp)
Your playground controls in front; the audience-facing Stage window behind.

### Good to know

- **On your own computer:** With `asobi sketch.rb`, `F` is for performing on one screen. The picture fills it, and you write over the picture: `Enter` to write, `⌘+Enter` (`Ctrl+Enter` on Windows and Linux) to run it and save your file, and `Esc` to stop writing. Then `C` hides the code, and `F` leaves.
- **Phones and tablets:** The "Stage window" button does not appear on touch devices without a mouse.
- **Audio in Stage window:** The Stage window stays silent; sound plays only from your main window.
- **OSC and MIDI:** The browser playground cannot receive OSC messages from tools like Sonic Pi. To connect over OSC, run asobi locally on your computer. The knobs and pads of a MIDI controller do work here, in Chrome, Edge and Firefox ([how](guide#controls)).
- **Reserved keys:** asobi uses `f`, `r`, `c`, `m`, `P`, and `L` for its own controls, so pick other keys for `when_pressed`. Avoid the space bar in the playground as well, since it can scroll the page.

## What you made

Starting from a single number edit, you added tempo, a live knob, a key trigger, and a projector output—without stopping the picture once. Ten lines of Ruby now give you a playable visual instrument.

Read next:

- [Getting started: Show it live, and record it](guide#live)
- [Getting started: Play it by hand](guide#controls) (more on knobs and keys)
- [Tutorial: asobi × Sonic Pi](integrations/sonic-pi) (perform together with live-coded music)
- [Tutorial: asobi × MIDI controllers and DAWs](integrations/midi) (play a picture with knobs and pads)
