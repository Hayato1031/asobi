---
title: "Tutorial: A music visualizer in Ruby"
description: "Make a picture that moves with your own song, in Ruby. The bass swells one big string, the treble shakes the fine ones. Try it all in your browser."
---

In this tutorial, you will build a picture that reacts to music using **asobi**, a Ruby gem for drawing and animating visuals. The idea is simple: **treat a song as a bundle of vibrating strings**. Low sounds drive a big, slow string; high sounds drive fine, fast ones. By the end, you will drop in your own song.

You do not need any background in audio or wave maths. Every sketch below runs straight in the browser [playground](playground). If you prefer running Ruby on your own computer, [install asobi](guide#install) first.

## 1. Draw two strings

Start without sound, just building the shape. Picture the blur of a plucked guitar string: `string(1)` is a big string with one hump, and `string(8)` is a fine string with eight.

```ruby
require "asobi"

def string(humps)
  half = wave(470, 120 / Math.sqrt(humps), humps / 2.0)
  half = half.outlined(hsl(humps * 5, 100, 55), width: 0.3)
  pairs = (half + half.flip).repeat(16)
  pairs.change_each do |pair, t|
    pair.scale(height: Math.cos(Math::PI * t))
  end
end

low = string(1)
high = string(8)

art = low + high
show art.glowing(2), on: :black, paper: [480, 270]
```

![A wide black canvas showing a large glowing red string with one arch overlapping a fine golden string with eight arches](art)

`string(humps)` is a small helper that draws a bundle of lines with `humps` arches. **You do not need to study the maths inside it right now**—just treat `string(n)` as a tool that draws a string. If you are curious about what each line does:

- `wave(length, height, waves)` draws one wavy line. Dividing the height by `Math.sqrt(humps)` keeps higher strings slightly shorter; `humps / 2.0` gives the right number of full waves, since each wave has one peak and one trough.
- `hsl(humps * 5, 100, 55)` picks the colour: small numbers give red, and larger ones shift toward gold.
- `(half + half.flip).repeat(16)` pairs the wave with its upside-down twin, stacks 16 copies, and scales their heights smoothly with `Math.cos(Math::PI * t)`. Because both ends meet at a single point, the stack looks like the blur of a vibrating string.
- `paper: [480, 270]` fixes a widescreen 16:9 canvas so that when the strings swell in the next step, you actually see them grow rather than auto-shrinking to fit.

**Try it:** Change the `8` in `string(8)` to `3` or `12` to see both the number of humps and the colour change.

## 2. Play a song, and let the bass swell the big string

Now add `play "beat.wav"` to play a song, and hook the big red string up to its bass. `beat.wav` is a four-second drum loop built right into the playground.

**Click the picture once to start the sound.** Browsers block audio until you click or tap on the page, so the strings stay still until you click.

```ruby
require "asobi"

play "beat.wav"

def string(humps)
  half = wave(470, 120 / Math.sqrt(humps), humps / 2.0)
  half = half.outlined(hsl(humps * 5, 100, 55), width: 0.3)
  pairs = (half + half.flip).repeat(16)
  pairs.change_each do |pair, t|
    pair.scale(height: Math.cos(Math::PI * t))
  end
end

low = string(1).pulse(height: 2.1, width: 1).by(:music, :low)
high = string(8)

art = low + high
show art.glowing(2), on: :black, paper: [480, 270]
```

![The big red string swells on every kick drum](art)
Click the picture to hear it and see it move right here.

New here: the `play "beat.wav"` line, and `.pulse(height: 2.1, width: 1).by(:music, :low)` at the end of `low`.

- `pulse(height: 2.1, width: 1)` defines a motion that stretches vertically up to 2.1 times while keeping the width unchanged.
- `by(:music, :low)` ties that motion to the strength of the song's bass (from 0 to 1): quiet bass leaves the string at its normal size; strong bass swells it up to 2.1 times.

![Left: before playback; right: on a kick drum, the big red string swells tall](bass.webp)
Left: before the song starts. Right: on a kick drum. (The bar underneath is an indicator added for this article to show the audio level the picture is hearing.)

**Try it:** Click the picture, then press `L` (clicking the picture first ensures `L` doesn't get typed into the editor). A live meter pops up at the bottom right showing bass, middle, and treble bars plus a beat lamp. Press `L` again to hide it.

## 3. Let the treble shake the fine string

Give the fine golden string the same motion, changing only what it listens to: `:high` for treble instead of `:low`.

```ruby
require "asobi"

play "beat.wav"

def string(humps)
  half = wave(470, 120 / Math.sqrt(humps), humps / 2.0)
  half = half.outlined(hsl(humps * 5, 100, 55), width: 0.3)
  pairs = (half + half.flip).repeat(16)
  pairs.change_each do |pair, t|
    pair.scale(height: Math.cos(Math::PI * t))
  end
end

low = string(1).pulse(height: 2.1, width: 1).by(:music, :low)
high = string(8).pulse(height: 2.1, width: 1).by(:music, :high)

art = low + high
show art.glowing(2), on: :black, paper: [480, 270]
```

![The big red string and the fine golden one swell on different sounds](art)

New here: `.pulse(height: 2.1, width: 1).by(:music, :high)` on the `high` line.

Now the kick drum swells the big red string while the hi-hat (the crisp "tss") swells the fine golden one. Bass and treble move independently.

![Left: the kick drum swells the red string; right: the hi-hat swells the golden string](treble.webp)
Left: the kick drum. Right: the hi-hat.

**Try it:** Change `:high` to `:mid` (mid-range frequencies). Because `beat.wav` is mostly kick and hi-hat, the middle band only spikes briefly right as each kick starts.

## 4. Light up a net on the beat

Next, add something that triggers **only on a beat** (a sudden low thump). We line up 40 tall ellipses along the curve of the string to form a net, and light it up with `flash.on_beat(:music)`.

```ruby
require "asobi"

play "beat.wav"

def string(humps)
  half = wave(470, 120 / Math.sqrt(humps), humps / 2.0)
  half = half.outlined(hsl(humps * 5, 100, 55), width: 0.3)
  pairs = (half + half.flip).repeat(16)
  pairs.change_each do |pair, t|
    pair.scale(height: Math.cos(Math::PI * t))
  end
end

low = string(1).pulse(height: 2.1, width: 1).by(:music, :low)
high = string(8).pulse(height: 2.1, width: 1).by(:music, :high)

hoops = ellipse(16, 250).outlined(:moccasin, width: 0.4).repeat(40)
net = hoops.change_each do |hoop, t|
  tall = Math.sin(Math::PI * t)
  hoop.scale(height: tall).move(right: 470 * t - 235)
end
beat = net.flash.on_beat(:music)

art = low + high + beat
show art.glowing(2), on: :black, paper: [480, 270]
```

![A net along the strings lights up on every beat](art)

New here: the lines from `hoops` through `beat`, and `+ beat` in `art`.

- `470 * t - 235` spreads the 40 hoops across the width from left (`-235`) to right (`+235`), while `Math.sin(Math::PI * t)` makes them tallest in the middle and tiny at the ends, matching the envelope of the string.
- `flash` stays invisible at rest, flares bright on cue, and fades back out.
- **`by` vs. `on_beat`:** `by` tracks the volume continuously, moment by moment. `on_beat` fires a motion once each time a beat hits.

![Left: the net lights up brightly on a beat; right: the net fades away right after the beat](beat.webp)
Left: on the beat (when the `on_beat` dot at bottom right lights up). Right: just after the beat.

**Try it:** Change `net.flash` to `net.flash(every: 1)` so the flash takes a full second to fade out.

## 5. Split the sound into eight, for eight strings

Instead of just bass and treble, split the music into eight frequency bands and give every band its own string.

```ruby
require "asobi"

play "beat.wav"

def string(humps)
  half = wave(470, 120 / Math.sqrt(humps), humps / 2.0)
  half = half.outlined(hsl(humps * 5, 100, 55), width: 0.3)
  pairs = (half + half.flip).repeat(16)
  pairs.change_each do |pair, t|
    pair.scale(height: Math.cos(Math::PI * t))
  end
end

strings = by(:music, bands: 8).map.with_index(1) do |band, humps|
  string(humps).pulse(height: 2.1, width: 1).by(band)
end

hoops = ellipse(16, 250).outlined(:moccasin, width: 0.4).repeat(40)
net = hoops.change_each do |hoop, t|
  tall = Math.sin(Math::PI * t)
  hoop.scale(height: tall).move(right: 470 * t - 235)
end
beat = net.flash.on_beat(:music)

art = strings.reduce(:+) + beat
show art.glowing(2), on: :black, paper: [480, 270]
```

![Eight strings, each swelling with its own band of the sound](art)

Changed here: the `low` and `high` lines became the three-line `strings` block, and `art` now uses `strings.reduce(:+)`.

- `by(:music, bands: 8)` returns a list of eight audio values ordered from lowest to highest frequency.
- `.map.with_index(1)` numbers each band starting from 1 instead of 0 (`humps` = 1 to 8), connecting the lowest band to `string(1)`, the next to `string(2)`, up to `string(8)`.
- `strings.reduce(:+)` stacks all eight strings on top of each other into one picture.

From this point on, the shape of the picture directly reflects the sound of the track. On `beat.wav`, the kick drives strings 1 through 4 and the hi-hat drives strings 6 through 8, while the fifth string in between barely moves.

![Left: eight strings swelling on the lower bands during a kick; right: swelling on the upper bands during a hi-hat](bands.webp)
Left: the kick drum. Right: the hi-hat.

**Try it:** Change `bands: 8` to `bands: 12` to build twelve strings across twelve bands.

## 6. Turn the strings

Until now, the lines inside each string have been frozen in place. Two tiny edits inside `string` make every bundle spin around its axis.

```ruby top
require "asobi"

play "beat.wav"

def string(humps)
  half = wave(470, 120 / Math.sqrt(humps), humps / 2.0)
  half = half.outlined(hsl(humps * 5, 100, 55), width: 0.3)
  pairs = (half + half.flip).repeat(16)
  pairs.animate(8.0 / humps) do |pair, t|
    pair.scale(height: Math.cos(Math::PI * t))
  end.one_by_one
end

strings = by(:music, bands: 8).map.with_index(1) do |band, humps|
  string(humps).pulse(height: 2.1, width: 1).by(band)
end

hoops = ellipse(16, 250).outlined(:moccasin, width: 0.4).repeat(40)
net = hoops.change_each do |hoop, t|
  tall = Math.sin(Math::PI * t)
  hoop.scale(height: tall).move(right: 470 * t - 235)
end
beat = net.flash.on_beat(:music)

art = strings.reduce(:+) + beat
show art.glowing(2), on: :black, paper: [480, 270]
```

Changed here: inside `string`, `pairs.change_each` became `pairs.animate(8.0 / humps)`, and `.one_by_one` was added after `end`.

- `animate(seconds)` loops `t` from 0 to just under 1 over the given duration. Animating `Math.cos(Math::PI * t)` over time—and staggering the 16 pairs with `.one_by_one`—makes each string appear to revolve in 3D.
- Because the duration is `8.0 / humps` seconds, strings with more humps turn faster: string 1 makes half a turn in 8 seconds, while string 8 makes half a turn in 1 second. Now the bass is big and slow, and the treble is fine and fast.
- In the playground, preparing this animation can take a few seconds before playback begins.

![Diagram highlighting one line on string 1 and one on string 8 in white at 0, 0.25, and 0.75 seconds to show the different rotation speeds](turns.webp)
Comparing rotation speed: one line of string 1 and one of string 8 are highlighted in white at 0, 0.25, and 0.75 seconds (the white highlight is only for this diagram, not in the code above).

**Try it:** Change `8.0` to `3.0` to speed up all eight strings.

## 7. Play your own song

Finally, try your own music.

In the playground, click "Choose song" at the top—or drag and drop an audio file straight onto the page. The `play` line updates automatically to your file's name. Click the picture to start listening.

Good to know before you choose a file:

- **Supported formats:** `.mp3`, `.wav`, `.m4a`, `.aac`, `.ogg`, `.oga`, `.opus`, `.flac`, `.webm`
- **Privacy:** Your file is never uploaded. It stays inside that browser tab, so if you reload the page you will need to choose it again.
- **File size:** There is no size limit for playback. If you use "Save HTML" to bundle the sketch and song into a single standalone page, the song can be up to 20 MB.
- **Sharing:** A "Share" link carries only the code, not your audio file.
- **Local files only:** Streaming services and `https://…` audio links do not work; it must be a file on your device.

On your own computer, place the song in the same folder as your Ruby script and put its filename in `play`:

```ruby sketch
require "asobi"

play "my-song.mp3"

def string(humps)
  half = wave(470, 120 / Math.sqrt(humps), humps / 2.0)
  half = half.outlined(hsl(humps * 5, 100, 55), width: 0.3)
  pairs = (half + half.flip).repeat(16)
  pairs.animate(8.0 / humps) do |pair, t|
    pair.scale(height: Math.cos(Math::PI * t))
  end.one_by_one
end

strings = by(:music, bands: 8).map.with_index(1) do |band, humps|
  string(humps).pulse(height: 2.1, width: 1).by(band)
end

hoops = ellipse(16, 250).outlined(:moccasin, width: 0.4).repeat(40)
net = hoops.change_each do |hoop, t|
  tall = Math.sin(Math::PI * t)
  hoop.scale(height: tall).move(right: 470 * t - 235)
end
beat = net.flash.on_beat(:music)

art = strings.reduce(:+) + beat
show art.glowing(2), on: :black, paper: [480, 270]
```

Only the `play` line changed.

![Four moments from another track with drums and melody: top left full mix, top right melody, bottom left drums, bottom right quiet passage](song.webp)
Four moments from another track with drums and a melody (top left: full mix, top right: melody, bottom left: drums, bottom right: quiet passage).

**Recording a video:** Click the picture and press `R` to start recording. Press `R` again to stop and download a video file with the audio included. Before sharing a recording publicly, make sure you have the rights to use the track.

## What you made

You now have a music visualizer with separate motion for bass, treble, frequency bands, and beats. Swap the track, and the same code draws an entirely different set of shapes.

Read next:

- More reactive visuals: [Make it react](guide#react) in Getting started
- Editing live and projecting on a second screen: [the live chapter](guide#live)
- Word reference: [`play`](reference#play) / [`by`](reference#by) / [`on_beat`](reference#on_beat)
