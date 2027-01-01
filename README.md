<div align="center">

<img src="docs/readme/header.png" alt="asobi" width="100%">

**English** · [日本語](README.ja.md)

# Object to Art. Art to Object.

**asobi (Japanese for “play”) is a zero-dependency creative coding gem for making geometric pictures and looping animations in Ruby.**<br>
Turn Ruby values and your own classes into pictures with `to_art` — **Object to Art**. Keep, compose, and animate every picture as an immutable Ruby object — **Art to Object**.

[![Gem Version](https://img.shields.io/gem/v/asobi?color=ff4d6d&label=gem)](https://rubygems.org/gems/asobi)
[![Downloads](https://img.shields.io/gem/dt/asobi?color=f6c177&label=downloads)](https://rubygems.org/gems/asobi)
[![Ruby 3.2 or newer](https://img.shields.io/badge/Ruby-%E2%89%A5%203.2-cc342d?logo=ruby&logoColor=white)](https://www.ruby-lang.org/)
[![MIT License](https://img.shields.io/badge/license-MIT-8b9cf7)](LICENSE)
[![PRs welcome](https://img.shields.io/badge/PRs-welcome-3fb950)](#issues-and-pull-requests)
[![Featured in Ruby Weekly #827](https://img.shields.io/badge/featured%20in-Ruby%20Weekly%20%23827-e0475b)](https://rubyweekly.com/issues/827)

<a href="https://asobi.myura.me/playground"><img src="https://img.shields.io/badge/%E2%96%B6%20Try%20it%20in%20your%20browser-ff4d6d?style=for-the-badge" alt="Try it in your browser" height="36"></a>
<a href="https://asobi.myura.me/guide"><img src="https://img.shields.io/badge/Guide-20232e?style=for-the-badge" alt="Guide" height="36"></a>
<a href="https://asobi.myura.me/reference"><img src="https://img.shields.io/badge/Reference-20232e?style=for-the-badge" alt="Reference" height="36"></a>
<a href="https://asobi.myura.me/examples"><img src="https://img.shields.io/badge/Examples-20232e?style=for-the-badge" alt="Examples" height="36"></a>
<a href="https://asobi.myura.me/#film"><img src="https://img.shields.io/badge/32--second%20film-20232e?style=for-the-badge" alt="32-second film" height="36"></a>

<br>

<a href="examples/showcase/silk.rb"><img src="docs/readme/media/silk.gif" alt="Silk. Fine ivory and red lines ripple like folds of fabric around a shifting opening on a black background." width="100%"></a>

</div>

**Silk** starts with one ellipse. Arrange 210 copies in a ring and let each sway a little after its neighbour. Ripples travel through the folds. The `fold` and `open` sliders move automatically in the GIF. [Try moving them yourself in the playground][silk].

[silk]: https://asobi.myura.me/playground#code=cmVxdWlyZSAiYXNvYmkiCmxlYWYgPSBlbGxpcHNlKDY0LCAyNDApLm91dGxpbmVkCiAgLmNvbG9yZWQoOmNvcm5zaWxrLCAiI2ZmMWM0NiIsIGFuZ2xlOiAwLCBhbGw6IHRydWUpCiAgLnN3YXkoYnk6IDEzOSkuYnkoOnNsaWRlciwgOmZvbGQpCnNpbGsgPSAobGVhZiAqIDIxMCkuY2hhbmdlX2VhY2ggZG8gfGxpbmUsIHR8CiAgcmlzZSA9IDM5ICsgNTQgKiBNYXRoLnNpbig0ICogTWF0aDo6UEkgKiB0KQogIGxpbmUubW92ZSh1cDogMTYxIC0gcmlzZSkuZHJpZnQodXA6IHJpc2UpLmJ5KDpzbGlkZXIsIDpvcGVuKQplbmQuaW5fZmFuLnN3YXkoNi40LCBieTogMzkpLm9uZV9ieV9vbmUoNi40IC8gNzApCnNob3cgc2lsay5nbG93aW5nLCBvbjogOmJsYWNrLCBwYXBlcjogWzgzMiwgNjI0XQo

```ruby
require "asobi"
leaf = ellipse(64, 240).outlined
  .colored(:cornsilk, "#ff1c46", angle: 0, all: true)
  .sway(by: 139).by(:slider, :fold)
silk = (leaf * 210).change_each do |line, t|
  rise = 39 + 54 * Math.sin(4 * Math::PI * t)
  line.move(up: 161 - rise).drift(up: rise).by(:slider, :open)
end.in_fan.sway(6.4, by: 39).one_by_one(6.4 / 70)
show silk.glowing, on: :black, paper: [832, 624]
```

## Made with asobi

Every piece below is one Ruby file that runs as it is. Select a picture to read its code.

<table>
<tr>
<td align="center" width="50%"><a href="examples/showcase/tunnel.rb"><img src="docs/readme/media/tunnel.gif" alt="Thin cyan, magenta and gold hexagons rush out of a dark centre, twisting, while a light sweeps round a fan of violet rays." width="100%"></a></td>
<td align="center" width="50%"><a href="examples/showcase/lace.rb"><img src="docs/readme/media/lace.gif" alt="Hundreds of hairline ellipses in cyan, violet and pink fold into ribbons that wave around the centre." width="100%"></a></td>
</tr>
<tr>
<td align="center"><b><a href="examples/showcase/tunnel.rb">Neon tunnel</a></b><br>24 hexagons fly out <code>one_by_one</code> · 7 lines</td>
<td align="center"><b><a href="examples/showcase/lace.rb">Lace</a></b><br>132 hairline ellipses folding in waves · 6 lines</td>
</tr>
<tr>
<td align="center" width="50%"><a href="examples/reactions/bloom.rb"><img src="docs/readme/media/bloom.gif" alt="A hundred and thirty thin outlines, orange at the heart through pink and violet to blue, make a deep flower with six petals. It bends toward the moving mouse and twists with the music." width="100%"></a></td>
<td align="center" width="50%"><a href="examples/reactions/marbles.rb"><img src="docs/readme/media/marbles.gif" alt="A photo of glass marbles, mirrored eight ways, makes red and blue flowers that change shape as the photo slides." width="100%"></a></td>
</tr>
<tr>
<td align="center"><b><a href="examples/reactions/bloom.rb">Into the flower</a></b><br>130 flat outlines, moved by sums with <code>by(:mouse_x)</code> · 22 lines</td>
<td align="center"><b><a href="examples/reactions/marbles.rb">Marbles in a kaleidoscope</a></b><br>a photo, <code>image("marbles.jpg")</code>, folded by eight mirrors · 8 lines</td>
</tr>
<tr>
<td align="center" width="50%"><a href="examples/showcase/poster.rb"><img src="docs/readme/media/poster.gif" alt="Eight rings of cyan and pink letters reading RUBY IS PLAY, ASOBI and あそび surround a glowing あそび; waves of light run round them." width="100%"></a></td>
<td align="center" width="50%"><a href="examples/showcase/led_wall.rb"><img src="docs/readme/media/led_wall.gif" alt="A wall of 2,040 small round lights, pink to gold, turns a three-armed spiral of light." width="100%"></a></td>
</tr>
<tr>
<td align="center"><b><a href="examples/showcase/poster.rb">Type poster</a></b><br>840 letters on eight rings, lit by waves · 14 lines</td>
<td align="center"><b><a href="examples/showcase/led_wall.rb">LED wall</a></b><br>2,040 lights, each a moment behind the next · 8 lines</td>
</tr>
<tr>
<td align="center" colspan="2"><a href="examples/reactions/self_portrait.rb"><img src="docs/readme/media/self_portrait.gif" alt="On the left, the Ruby source of the sketch. On the right, that same source set in glowing rings of letters around a pink heart, with bands of light sweeping round to the music." width="100%"></a></td>
</tr>
<tr>
<td align="center" colspan="2"><b><a href="examples/reactions/self_portrait.rb">Self-portrait</a></b><br>reads its own code and draws every line as a ring of letters that follows the music · 18 lines</td>
</tr>
</table>

<p align="center">♡ Enjoy playing with asobi? <a href="https://github.com/sponsors/Hayato1031">Sponsor its development</a></p>

## Contents

- [Made with asobi](#made-with-asobi)
- [How asobi thinks](#how-asobi-thinks)
- [Run your first sketch](#run-your-first-sketch)
- [Why asobi](#why-asobi)
- [Key features](#key-features)
- [Sketch gallery](#sketch-gallery)
- [Every word at a glance](#every-word-at-a-glance)
- [Export and record](#export-and-record)
- [Use asobi from an existing Ruby program](#use-asobi-from-an-existing-ruby-program)
- [FAQ](#faq) · [Documentation](#documentation) · [Development](#development) · [Issues and pull requests](#issues-and-pull-requests)

## How asobi thinks

<table>
<tr>
<td width="50%" valign="top"><b>Object to Art</b><br>Numbers become discs, strings become type, arrays and ranges become visual rows, and your own classes gain visual form through <code>to_art</code>. Once converted, they behave like any other picture.</td>
<td width="50%" valign="top"><b>Art to Object</b><br>Every picture is an immutable Ruby object. Hold it in a variable, pass it to a method, or reuse it across a composition — <code>flower.scale(0.6)</code> returns a new flower and leaves the original unchanged, with no <code>setup</code> or <code>draw</code> loop to wire up.</td>
</tr>
<tr>
<td width="50%" valign="top"><b>Reads like English</b><br><code>petal.repeat(8).in_fan.colored(:crimson, :navy)</code> reads from left to right: repeat a petal eight times, fan the copies out, colour them crimson and navy.</td>
<td width="50%" valign="top"><b>Zero dependencies</b><br>You write only Ruby. Run <code>gem install asobi</code> and <code>asobi</code> to live-code in your browser with automatic reload, or run sketches straight in the <a href="https://asobi.myura.me/playground">browser playground</a>.</td>
</tr>
</table>

## Run your first sketch

For a local sketch, you'll need **Ruby 3.2 or newer** and a browser. Run these commands in the folder where you'd like to keep your sketch. New to Ruby or the terminal? [Every step from an empty computer](https://asobi.myura.me/guide#install), for Mac, Windows and Linux.

```sh
gem install asobi
asobi
```

asobi creates `play.rb` with the sketch below and opens the spinning flower in your browser. If `play.rb` already exists, it opens that sketch.

<table>
<tr>
<td>

```ruby
require "asobi"

flower = petal.repeat(8).in_fan.colored(:crimson, :navy)
show flower.spin(every: 8)
```

</td>
<td align="center" width="230"><img src="docs/readme/media/play.gif" alt="A flower of eight crimson and navy petals turns slowly." width="200"></td>
</tr>
</table>

**Try a change.** In `play.rb`, change `repeat(8)` to `repeat(12)` and save. Four more petals appear in the browser. Change `every: 8` to `every: 2` and the flower completes a turn in two seconds. Press Ctrl-C in the terminal to stop the preview.

<details>
<summary>Open another sketch or choose a port</summary>

To open another sketch, pass its path to `asobi`, for example `asobi sketch.rb`. A file that contains `require "asobi"` and calls `show` also runs with `ruby sketch.rb`. Add `--no-open` to the `asobi` command to open the URL printed in the terminal yourself. The server looks for a free port starting at 4567. Use `--port 5000` to start the search at 5000. A sketch that listens for OSC uses port 4568; `--osc 9000` picks another, and `--osc-lan` also takes OSC from other devices on your network. A sketch that sends OSC sends to port 4560; `--osc-to 9000` picks another.

</details>

## Why asobi

Here is one picture: 6×6 square tiles, rotating and shrinking, in two colors. This is all of it in asobi.

```ruby
require "asobi"
tiles = square(18).repeat(36).change_each { |s, t| s.rotate(t * 90).scale(1 - t * 0.5) }
show tiles.in_grid(6, gap: 4).colored(:tomato, :navy)
```

And this is the same picture in p5.js, written out in full.

```javascript
function setup() {
  createCanvas(400, 400);
  angleMode(DEGREES);
  rectMode(CENTER);
  noStroke();
  noLoop();
}

function draw() {
  background(255);
  translate(width / 2, height / 2);
  const n = 6, size = 18, step = size + 4;
  const origin = ((n - 1) * step) / 2;
  for (let i = 0; i < 36; i++) {
    const t = i / 36;
    push();
    translate((i % n) * step - origin, Math.floor(i / n) * step - origin);
    rotate(t * 90);
    fill(i % 2 === 0 ? "tomato" : "navy");
    square(0, 0, size * (1 - t * 0.5));
    pop();
  }
}
```

In asobi, `in_grid` does the layout, `change_each` does the gradual change, and `colored(:tomato, :navy)` alternates the two colors. [Open the asobi version in the playground](https://asobi.myura.me/playground#code=cmVxdWlyZSAiYXNvYmkiCnRpbGVzID0gc3F1YXJlKDE4KS5yZXBlYXQoMzYpLmNoYW5nZV9lYWNoIHsgfHMsIHR8IHMucm90YXRlKHQgKiA5MCkuc2NhbGUoMSAtIHQgKiAwLjUpIH0Kc2hvdyB0aWxlcy5pbl9ncmlkKDYsIGdhcDogNCkuY29sb3JlZCg6dG9tYXRvLCA6bmF2eSkK) and change a number to see what moves.

## Key features

To try each example in this section, keep `require "asobi"` at the top of `play.rb` and replace the lines beneath it.

### Arrange and combine shapes

`repeat` makes copies in the same spot. `in_fan` turns them around a shared centre. With `a + b`, the second picture sits on top, so a small circle added last becomes the centre of the flower. `scale(0.6)` returns a smaller flower, and `beside` puts the two side by side as one picture.

<table>
<tr>
<td>

```ruby
petals = petal(40, 16).repeat(8).in_fan.colored(:crimson, :navy)
flower = petals + circle(5).colored(:gold)
show flower.beside(flower.scale(0.6), gap: 12)
```

</td>
<td align="center" width="270"><img src="docs/readme/media/compose.png" alt="A large and a small flower side by side, each with crimson and navy petals around a gold centre." width="240"></td>
</tr>
</table>

Lengths are relative to the other shapes in the sketch, and the preview fits the drawing to the screen. Angles are measured in degrees clockwise, so `rotate(90)` makes a quarter turn.

### Line pictures up by an edge, and pick from a group

Rows and columns line pictures up by their middles. `align: :bottom` stands them all on one line instead, and a list of numbers becomes a bar chart. A group is also a list, so you can pick from it: `chart.last(3)` is the last three bars, still standing where they were, and still a picture you can paint.

<table>
<tr>
<td>

```ruby
bars = [3, 7, 4, 9, 6, 2, 8].map { |n| rect(10, n * 8) }.to_art
chart = bars.in_row(gap: 4, align: :bottom).colored(:teal)
show chart + chart.last(3).colored(:gold)
```

</td>
<td align="center" width="270"><img src="docs/readme/media/align.png" alt="Seven bars of different heights stand on one line like a bar chart: the first four teal, the last three gold." width="240"></td>
</tr>
</table>

`in_column` takes `align: :left` or `:right`, and `beside` and `above` take `align:` too. `take`, `drop`, `first(3)`, `[2..4]` and `select { }` pick like `last(3)`. To turn or stretch around a point of the picture other than its centre, name it: `needle.rotate(30, around: :bottom)` turns a needle around its foot, and `bar.scale(height: 2, from: :bottom)` grows a bar upwards.

### Object to Art: turn Ruby values into pictures

With `to_art`, any Ruby value becomes a shape: numbers become discs, strings and symbols become typography, arrays and ranges become visual rows in element order, and arrays of arrays and hashes become tables whose columns line up. Pass `as:` to use each number as the size of another shape — here the Fibonacci sequence becomes a row of growing stars that you can colour and set in motion.

<table>
<tr>
<td>

```ruby
fib = [1, 1, 2, 3, 5, 8, 13, 21]
stars = fib.to_art(as: star).colored(:gold, :orange)
show stars.spin(every: 4).one_by_one, on: :black
```

</td>
<td align="center" width="270"><img src="docs/readme/media/to_art.gif" alt="Eight gold and orange stars in a row on black, from small to large, each turning a little after the one before." width="240"></td>
</tr>
</table>

### Art to Object: give your own class a visual form

Define `to_art` to return the picture for an instance, and you can pass any domain object directly to `show`. Include `Asobi::Art` when you want the reverse direction too — calling composition and animation methods like `spin` or `beside` straight on the object itself.

<table>
<tr>
<td>

```ruby
class Flower
  include Asobi::Art

  def initialize(count, color)
    @count = count
    @color = color
  end

  def to_art
    petal.repeat(@count).in_fan.colored(@color)
  end
end

show Flower.new(7, :coral).spin(every: 4)
```

</td>
<td align="center" width="230"><img src="docs/readme/media/own_class.gif" alt="A flower of seven coral petals turns." width="200"></td>
</tr>
</table>

### Ask for motion by name

Motion comes from words too: `spin`, `pulse`, `sway`, `orbit`. The dots below swell to twice their size and return over two seconds. Placing `one_by_one` after `pulse` offsets the start of each dot's motion, sending a pulse around the ring. For a motion of your own, write it in an `animate` block. To keep time with music, write `bpm 128` at the top: every motion word then also counts in beats, so `pulse(beats: 1)` swells once on every beat. The beat can come [from Sonic Pi, a DAW or your finger](#follow-the-beat-of-your-music) too.

<table>
<tr>
<td>

```ruby
dots = circle(5).repeat(24).in_ring.colored(:gold, :orange)
show dots.pulse(every: 2, to: 2).one_by_one, on: :black
```

</td>
<td align="center" width="230"><img src="docs/readme/media/one_by_one.gif" alt="A ring of gold and orange dots on black. A swelling pulse travels around the ring." width="200"></td>
</tr>
</table>

### Glow, trails and blending

Effects chain the same way. `trail(4)` keeps four fainter copies of where the picture just was. `glowing` lights its edges, and `blended(:screen)` brightens the places where shapes overlap. Pass `grain: true` to `show` for film grain over the whole picture.

<table>
<tr>
<td>

```ruby
petals = petal(50, 18).repeat(8).in_fan.colored(:deeppink, :cyan)
glow = petals.spin(every: 4).trail(4).glowing.blended(:screen)
show glow, on: :black, grain: true
```

</td>
<td align="center" width="230"><img src="docs/readme/media/effects.gif" alt="A glowing pink and cyan flower spins on black, leaving a short trail." width="200"></td>
</tr>
</table>

### Photos and logos

`image("marbles.jpg")` is a picture like any other. Move it, repeat it, spin it, or put it in a kaleidoscope. It takes a PNG, JPG or SVG file of up to 10 MB, looked for from the folder of the sketch. The longer side is 100; give `image("marbles.jpg", 200)`, `width:` or `height:` for another size. `image("logo.png").colored(:hotpink)` paints every part of a logo that you can see.

```ruby
marbles = image("marbles.jpg", 200).rotate(by(:mouse_x) * 90).move(right: 40, up: 50)
show marbles.kaleidoscope(8).spin(every: 30), on: :black
```

`marbles.jpg` is in [examples/reactions](examples/reactions/). Copy it next to your sketch, or use a photo of your own. A saved `.html` or `.svg` file carries the photo inside. Cameras write notes into a photo, such as where and when it was taken. asobi leaves them out of the copy it shows and saves. In the playground, pick your own photo with **Choose file**, or drop it on the page, and its name goes into the code. The photo stays in that tab and does not go into a share link.

### Put an effect on the whole screen

One word in `show` lays an effect over the whole screen, background and all: `crt:` turns it into an old TV, `chromatic:` pulls red, green and blue apart, `glitch:` breaks it up, `pixelated:` draws it in big square pixels, and `feedback:` lays each frame over a bigger, turned copy of the one before. `true` picks a strength that suits the effect, a number from 0 to 1 sets your own, and a value moves it while the picture plays. Here the bass of the song swells the flower, and every beat pulls the colours apart.

```ruby
play "beat.wav"
petals = petal(50, 18).repeat(12).in_fan.colored(:hotpink, :cyan)
flower = petals.spin(every: 8).pulse(to: 1.3).by(:music, :low)
show flower.glowing, on: :black, crt: true, chromatic: on_beat(:music), feedback: 0.3
```

The effects cover the picture but not the knobs or the meter on top of it, and they are drawn with WebGL. A recording and a page saved with `save("x.html", crt: true)` keep them; a still `.svg` file does not.

### Keep time, wander, and mirror

A sketch for a VJ set. `bpm 128` sets the tempo: `animate(beats: 8)` loops every two bars, and `pulse(beats: 1)` kicks on every beat. Inside, `noise` gives each wavy thread a height and an angle that drift smoothly, and with `loop: t` they come back exactly where they started, so the loop has no seam. `kaleidoscope(6)` cuts the slice just right of straight up and lays it round in six mirrored pairs: three threads become lace that keeps changing shape.

```ruby
bpm 128
lace = wave.repeat(3).animate(beats: 8) do |threads, t|
  threads.change_each do |_, _, i|
    height = 6 + 24 * noise(i, loop: t, radius: 0.35, seed: 2)
    angle = -6 + 42 * noise(i, 4, loop: t, radius: 0.35, seed: 2)
    wave(80, height, 3).outlined(:white, width: 0.4).rotate(90).move(up: 40 + i * 10).rotate(angle)
  end
end
show lace.kaleidoscope(6).colored(from: :cyan, to: :hotpink, around: true).glowing(2).pulse(beats: 1, to: 1.04), on: :black
```

<p align="center"><img src="docs/readme/media/kaleidoscope.gif" alt="On black, three wavy threads mirrored six ways make hairline lace, cyan at the centre through light violet to hot pink at the edge. The lace keeps changing shape and swells a little on every beat." width="320"></p>

The gradient from cyan to hot pink is mixed in the Oklab colour space, so its middle is a clear light violet, not grey; `shift_color` mixes the same way. Change `bpm`, a number inside `noise` or the `6` of `kaleidoscope` while it plays: the live view keeps the old lace moving until the new one is ready. This is [examples/kaleidoscope_lace.rb](examples/kaleidoscope_lace.rb), and it moves on the [examples page](https://asobi.myura.me/examples/kaleidoscope-lace).

### React to clicks, the pointer and sound

Write who drives a motion after it, and a click, the pointer or sound turns it instead of the clock. `when_clicked` plays the motion once on a click, and `when_pressed("a")` once when the key is pressed. `when_hovered` plays it once each time the pointer comes over the picture, and goes on to the end after the pointer leaves. `while_hovered` plays it only while the pointer is there, and stops when it leaves. On a touch screen, a sliding finger works as the pointer. `by` picks a moment of the motion from a value: `by(:mouse_x)` follows the pointer from left to right.

```ruby
dot = circle(8).colored(:deeppink)
dots = dot.pulse(to: 2).when_clicked.repeat(8).in_ring(60)
needle = star(radius: 30).colored(:gold).spin.by(:mouse_x)
show dots + needle, on: :black
```

Only the dot you click swells, and the star turns as the pointer moves across. A picture that reacts is still a picture, so you can arrange it or set it in motion again. No Ruby runs in the browser, so a saved HTML file reacts in the same way.

Pictures can follow sound too. This sketch is for VJ use: it moves with what the microphone hears.

```ruby
burst = star(points: 8, radius: 60, inner: 24).colored(:deeppink)
bass = burst.pulse(to: 1.6).by(:mic, :low).spin(every: 8)
kick = ring(radius: 90, thickness: 3).colored(:cyan).pulse(every: 0.4, to: 1.3).on_beat
show bass.on(kick).glowing, on: :black, controls: false
```

`by(:mic, :low)` swells the star with the strength of the bass. `:mid` and `:high` follow the middle and high sounds, `:pitch` follows how high the sound is, and with no second word it follows the volume. `on_beat` plays the motion once on every beat. Browsers open the microphone only after a click, so click the page once. `controls: false` hides the record and code buttons, and **F** fills the screen.

### Sums with what moves

Written on its own, not after a motion, `by` is a value: a number from 0 to 1 that changes as the picture plays. `on_beat`, `on_osc("/kick")`, `on_midi(note: 36)` and `when_pressed("1")` on their own are values too. You can do sums with a value, and write the result where a picture word takes a number, as in `circle(10 + low * 40)`. The sums are `+ - * / **`, `abs` and `clamp(0, 30)`. The browser does them while the picture plays, so Ruby does not run again.

```ruby
x = by(:mouse_x) - 0.5
y = by(:mouse_y) - 0.5
rings = (1..20).map do |i|
  color = hsl(180 + i * 8, 80, 65)
  circle(104 - i * 5).outlined(color, width: 0.6).move(right: x * i * 6, down: y * i * 6)
end
show rings.reduce(:+), on: :black
```

Move the mouse, and twenty thin rings slide into a tunnel. A value can also set a screen effect (`glitch: by(:music, :low) * 0.5`) or drive a motion (`flower.pulse.by(low * 2)`). There it stays between 0 and 1. One value can move many things, so keep it in a variable.

Some places need something that stays the same: a count (`repeat(low * 10)`), a time (`spin(every: low)`), the numbers of a motion word (`pulse(to: low)`) and the background. One number follows one value; only `move` can take one value for right and another for down. Ruby's own words cannot use a value either: `Math.sin(low)`, `low.round` and `low > 0.5` stop. In each case the error says what to write instead. Only `if low` (always true) and `"#{low}"` (the text of the code) pass without a word.

### Split a song into bands

With `bands:`, a `by` value splits the sound into bands, from the lowest notes to the highest, and gives one value for each, so a spectrum takes four lines. `map` hands each bar its band, `pulse(height: 4, from: :bottom)` grows a bar up from its foot, and `to_art(align: :bottom, gap: 2)` stands the bars on one line.

```ruby
play "beat.wav"
bar = rect(6, 40).pulse(height: 4, from: :bottom)
bars = by(:music, bands: 32).map { |band| bar.by(band) }
show bars.to_art(align: :bottom, gap: 2).colored(from: :cyan, to: :hotpink), on: :black, crt: true
```

`:mic` works too, for a spectrum of the room, with up to 64 bands. Each band is a value like any other: give it to a motion with `by`, or to a screen effect, as in `glitch: by(:music, bands: 32).first`.

### Make sound

`play` plays a song file in a loop, and `sounding` plays a sound each time a reaction starts.

```ruby
play "beat.wav"
notes = [:c4, :e4, :g4, :c5]
keys = notes.map { |note| circle(18).colored(:gold).pulse(to: 1.4).when_clicked.sounding(note) }
beat = ring(radius: 90, thickness: 3).colored(:cyan).pulse(every: 0.4, to: 1.2).on_beat(:music)
show keys.to_art.in_row(gap: 16).on(beat), on: :black
```

Click the gold circles to hear C, E, G and C. Write a note as `:c4` or `"C#4"`. There are also six named sounds: `:pop`, `:kick`, `:snare`, `:hat`, `:clap` and `:bell`. asobi makes all of them in the browser, so you need no sound files.

`by(:music)` and `on_beat(:music)` listen to the sound asobi itself plays. The ring in this sketch jumps on each beat of the song, so pictures can follow music without a microphone.

`beat.wav` is a four-second loop in [examples/reactions](examples/reactions/). To use your own song, put the file in the same folder as the sketch and change the name. When you edit and save the sketch, the same song keeps playing without a break. Sound starts after you click the page once, and **M** mutes it.

### Play it by hand: knobs, switches and a meter

`by(:slider, :size)` puts a knob named size at the bottom right of the picture, from 0 to 1. It starts at 0; `by(:slider, :size, start: 0.5)` starts it halfway. `when_pressed("1", toggle: true)` switches a motion on and off with each press; switched off, it finishes the turn it is in, then rests. Written on its own, a switch is a value, so it can switch a screen effect too.

```ruby
size = by(:slider, :size)
flower = petal(40, 16).repeat(8).in_fan.colored(:hotpink, :gold).pulse(to: 2.5).by(size)
show flower.spin(every: 2).when_pressed("1", toggle: true), on: :black,
     glitch: when_pressed("g", toggle: true)
```

Drag the knob to swell the flower, press **1** to start and stop the spin, and press **G** for the glitch. Knobs show in the live view, the playground, a saved HTML page and the website's pages, even with `controls: false`. **P** pauses the whole picture and its song while the knobs still work, and **L** shows a meter of the sound the picture hears, to check the microphone before a set. The Stage window shows no knobs, but follows yours.

### Play together with other music tools: OSC

OSC is a simple way for music tools to send each other short messages: an address such as `/kick`, with numbers or words. Sonic Pi, TidalCycles, Strudel, TouchOSC and Ableton (through Max for Live or TouchOSC) can send them. `by(:osc, "/bass")` is a value from 0 to 1, the first number sent to the address `/bass`; `on_osc("/kick")` jumps to 1 on every message to `/kick` and falls back in half a second. Both work in a screen effect too, and `ring.flash.on_osc("/kick")` plays a motion once for every message.

```ruby
bass = by(:osc, "/bass")
flower = petal(40, 16).repeat(8).in_fan.colored(:hotpink, :gold).pulse(to: 2.5).by(bass)
show flower.spin(every: 6), on: :black, glitch: on_osc("/kick")
```

In Sonic Pi, send to port 4568, where the live view listens (no other setup). The [Sonic Pi page](https://asobi.myura.me/integrations/sonic-pi) has a demo to try in the browser and every step:

```ruby
use_bpm 120
use_osc "127.0.0.1", 4568
live_loop :beat do
  osc "/kick"
  osc "/bass", rand
  sleep 1
end
```

`by(:osc, "/note", in: 0..127)` turns a note number into 0 to 1. Press **L** to see which addresses arrive, and with what number. A message the sketch does not use is named in the terminal. Add `--osc-lan` to take OSC from a phone or a tablet on the same network, on a network you trust. The playground and a saved HTML page take no OSC, so there the values stay at 0. A bigger piece is in [examples/reactions/sonic_pi.rb](examples/reactions/sonic_pi.rb).

asobi can send OSC too. Write `.sending("/step")` after a motion, and `/step` goes out each time the loop starts. With `one_by_one`, every copy sends when its own turn starts, with its number, counting from 0. After a reaction such as `when_clicked` or `when_hovered`, it sends at that moment: `.when_clicked.sending("/note", 60)`. `send_osc "/cutoff", by(:slider, :cutoff) * 70 + 60` sends a value each time it changes.

Messages go to Sonic Pi on the same computer (127.0.0.1, port 4560). To send them elsewhere, run `asobi sketch.rb --osc-to 9000`, or `--osc-to 192.168.1.5:9000` for another device. Only the command can choose this, not the sketch, so a sketch someone gave you cannot quietly send messages around your network. The playground and a saved HTML page send nothing, and the picture still moves. Press **L** to see where the messages go, and to which addresses.

Both ways at once: each step of the ring plays a note in Sonic Pi, and Sonic Pi's kick swells the outer ring. Run the sketch with `asobi`, then paste the second code into Sonic Pi and press Run.

```ruby
dots = circle(5).colored(:hotpink).repeat(16).in_ring(70)
kick = ring(radius: 90, thickness: 3).colored(:cyan)
show dots.flash(beats: 4).one_by_one.sending("/step") + kick.scale(1 + on_osc("/kick") * 0.4), on: :black
```

```ruby
use_bpm 120
use_osc "127.0.0.1", 4568
live_loop :steps do
  use_real_time
  i, = sync "/osc*/step"
  synth :pluck, note: scale(:e3, :minor_pentatonic, num_octaves: 3)[i]
  osc "/kick" if i % 4 == 0
end
```

<p align="center"><a href="examples/reactions/harp.rb"><img src="docs/readme/media/harp.gif" alt="Fifteen strings of light, from amber to cyan, stand side by side on black. As the pointer passes, each string swings open and slowly comes to rest." width="480"></a></p>

This [harp of light](examples/reactions/harp.rb) is `when_hovered` and `sending` together: draw the pointer across the strings, and Sonic Pi plays each one.

### Follow the beat of your music

`bpm` (beats per minute) can take its beats from outside while the picture plays. A motion you wrote in beats, with `beats:` or `beats(4)`, then follows the music, and so does the gap of its `one_by_one` or `trail`. A motion in seconds stays as it is, and so does its gap.

```ruby
bpm on_osc("/beat"), start: 128
dots = circle(5).colored(:hotpink).repeat(16).in_ring(70)
middle = star(radius: 24).colored(:gold).pulse(beats: 1, to: 1.5)
show dots.flash(beats: 4).one_by_one + middle, on: :black
```

In Sonic Pi, send a message on every beat. `tick` counts them, so the picture also knows which beat it is:

```ruby
use_osc "127.0.0.1", 4568
live_loop :beat do
  use_bpm 128
  osc "/beat", tick
  sleep 1
end
```

Change 128 to 140 there and press Run: the picture catches up in about four beats. When Sonic Pi stops, the picture goes on at the last speed.

| Write | The beat comes from |
| --- | --- |
| `bpm on_osc("/beat")` | Sonic Pi, or anything that sends one OSC message on each beat |
| `bpm on_midi(:clock)` | a DAW (music software), a drum machine or DJ software that sends MIDI clock |
| `bpm when_pressed("t")` | you: tap the key in time with the music |

`start:` is the tempo until the first beat comes, and 120 if you leave it out. Press **L** to see the tempo and where it comes from.

### Play it from a MIDI controller

MIDI is how knobs, pads and keyboards talk to a computer. `by(:midi, cc: 21)` follows a knob or a fader, from 0 to 1. `on_midi(note: 36)` plays a motion once each time you hit a pad or a key.

```ruby
size = by(:midi, cc: 21)
flower = petal(40, 16).repeat(8).in_fan.colored(:hotpink, :gold).spin(every: 8)
halo = ring(radius: 90, thickness: 3).colored(:cyan).flash.on_midi(note: 36)
show flower.scale(0.5 + size) + halo, on: :black
```

Plug the controller in, click the picture once, and allow MIDI when the browser asks. Every controller has its own numbers: press **L**, touch a knob or a pad, and its number shows, like `cc 21 0.50`. Write that number in your code. `on_midi(note: 36, toggle: true)` makes a pad a switch, and one picture can follow up to 32 knobs, pads and keys.

It works in Chrome, Edge and Firefox, in the live view and the playground, and in Chrome and Edge also in a saved HTML page. Safari has no MIDI: there the picture plays on without it. The [MIDI page](https://asobi.myura.me/integrations/midi) has more.

### Save the file, see the change

While a sketch runs, asobi watches its file. Save it in your editor and the picture in the browser is replaced without a page reload. The animation clock keeps running, so you can tune a number while watching the motion. While a new motion is being built, the old one keeps playing and a small dot lights up in the corner; the new one, with its song, takes over the moment it is ready.

| In the live preview | What happens |
| --- | --- |
| Press **0** | The picture alone, filling the window. This is how the preview starts. |
| Press **1** or **3** | Your code beside the picture: code on the left, picture on the right (in a tall window, the picture on top). |
| Press **C** | Show or hide the code. Alone with the picture, it lies over it, and the lines you just changed light up. |
| Press **F** | [Perform](#perform-write-over-the-picture): the picture fills the screen, and nothing else shows. Press again to leave. |
| Press **Enter**, or click the code | Write the code right there. |
| Press **⌘+Enter** (**Ctrl+Enter** on Windows and Linux) | Save what you wrote to your file, and run it. |
| Press **Esc**, or click the picture | Stop writing. The code stays, and the keys work as keys again. |
| Press **Ctrl+Shift+H** | Hide the code at once, or bring it back, also while you write. |
| Press **Tab** | Show or hide your controls: the tempo, the knobs, and the keys the picture uses. While you write, Tab indents. |
| Press **R**, then **R** again | Start recording, then download the clip as MP4 or WebM in a supported browser. The clip includes the sound asobi plays. |
| Press **M** | Mute the sound asobi plays. Press again to hear it. |
| Press **P** | Pause the whole picture, its song and the sound it follows; the knobs still work. Press again to go on from there. |
| Press **L** | Show or hide a small meter of what the picture hears: the sound (low, mid and high, and a lamp for the beat), the tempo, each OSC address it listens to or sends to, and what comes from your MIDI controller. |
| Move the mouse | A small bar appears at the top for a few seconds, with the same choices and a **Stage window** button. |
| Select **Stage window** | A second, clean window for a projector: the same picture and code, no buttons, and no sound, so the song plays once, from your own window. Pictures that react still move on the stage. It shows no knobs, but follows yours. |
| Save a sketch with an error | The last picture stays visible, with the error message underneath. The message includes an example of how to fix it. |

### Perform: write over the picture

One screen is enough for a live set. Press **F**, and the picture fills the screen. The keys you need show at the bottom for a few seconds, and then nothing covers the picture, not even when the mouse moves. Press **Enter** and write: your code lies over the picture, and **⌘+Enter** (or **Ctrl+Enter**) runs it. A mistake stops nothing. The last picture plays on, and the error is a line or two at the bottom. MIDI and OSC work while you write.

What you run is saved to your file. If the file was changed in your editor in the meantime, asobi asks before it writes over it. You can write like this in the window as well, without **F**. In full screen, Chrome and Edge keep **Esc** for asobi; other browsers leave full screen with it, so click the picture there to stop writing.

Only the window asobi opened can write, and only to the sketch you started. It holds a key that is new each time you run `asobi`. On Linux, or with `--no-open`, open the address in the terminal, the one with `#` and the key at its end, and keep it to yourself. The playground, a saved HTML page and the Stage window never write to your files.

## Sketch gallery

Each piece is a single Ruby file. Select a picture to read its code. From a checkout of the repository, run one with a command such as `asobi examples/showcase/phyllotaxis.rb`.

<table>
<tr>
<td align="center" width="33%"><a href="examples/showcase/phyllotaxis.rb"><img src="docs/readme/media/phyllotaxis.gif" alt="Four hundred seeds, shading from gold to pink, sit on a sunflower spiral and swell in a wave from the centre outwards." width="100%"></a></td>
<td align="center" width="33%"><a href="examples/showcase/type_rings.rb"><img src="docs/readme/media/type_rings.gif" alt="On cream paper, English and Japanese letters form three rings that turn against each other around a beating red heart." width="100%"></a></td>
<td align="center" width="33%"><a href="examples/showcase/orbits.rb"><img src="docs/readme/media/orbits.gif" alt="Four planets with fading tails circle a glowing sun." width="100%"></a></td>
</tr>
<tr>
<td align="center"><b><a href="examples/showcase/phyllotaxis.rb">Sunflower seeds</a></b><br>400 circles placed with <code>in_spiral</code> · 3 lines</td>
<td align="center"><b><a href="examples/showcase/type_rings.rb">Type rings</a></b><br>letters set <code>in_ring</code>, one by one · 12 lines</td>
<td align="center"><b><a href="examples/showcase/orbits.rb">Orbits</a></b><br>your own <code>Planet</code> drawn through <code>to_art</code> · 10 lines</td>
</tr>
</table>

<table>
<tr>
<td align="center" width="33%"><a href="examples/showcase/moire.rb"><img src="docs/readme/media/moire.gif" alt="Two sets of fine cyan-to-pink rings overlap; one circles and breathes, and curved moiré stripes ripple across the frame." width="100%"></a></td>
<td align="center" width="33%"><a href="examples/showcase/seigaiha.rb"><img src="docs/readme/media/seigaiha.gif" alt="Seigaiha, the Japanese wave pattern, in indigo lines. Pale blue washes through it row by row." width="100%"></a></td>
<td align="center" width="33%"><a href="examples/showcase/bubble_sort.rb"><img src="docs/readme/media/bubble_sort.gif" alt="A row of shuffled, many-coloured bars swaps neighbours again and again until the bars stand in order of length." width="100%"></a></td>
</tr>
<tr>
<td align="center"><b><a href="examples/showcase/moire.rb">Moiré</a></b><br>two sets of rings, one moving with <code>orbit</code> · 4 lines</td>
<td align="center"><b><a href="examples/showcase/seigaiha.rb">Seigaiha</a></b><br>overlapping rings and a tide of <code>shift_color</code> · 7 lines</td>
<td align="center"><b><a href="examples/showcase/bubble_sort.rb">Bubble sort</a></b><br>every swap of an array, drawn with <code>to_art</code> · 12 lines</td>
</tr>
</table>

Two more: [Galaxy](examples/showcase/galaxy.rb), 1,100 seeds that wind into arms, and [Spectrum without a song](examples/showcase/spectrum.rb), 240 bars that leap, each on its own beat.

The examples on the website can be edited right in the browser. Select an animation, then **Open in playground**.

| Flower | Through a heart |
| :---: | :---: |
| [![Crimson and navy petals turn around a gold centre.](docs/readme/flower.gif)](https://asobi.myura.me/examples/flower) | [![Red and gold stripes rotate behind a heart-shaped window.](docs/readme/through_a_heart.gif)](https://asobi.myura.me/examples/through-a-heart) |
| [`in_fan`](examples/flower.rb) | [`clipped_by`](examples/through_a_heart.rb) |
| **Night sky** | **Wormhole** |
| [![Gold stars twinkle beside a glowing full moon.](docs/readme/night_sky.gif)](https://asobi.myura.me/examples/night-sky) | [![Thin neon rings make a tunnel that bends this way and that, while waves of cyan and pink run through them.](docs/readme/wormhole.gif)](https://asobi.myura.me/examples/wormhole) |
| [`fade`](examples/night_sky.rb) | [`noise`](examples/wormhole.rb) |

Find more in the [examples folder](examples/README.md) and on the [examples page](https://asobi.myura.me/examples).

## Every word at a glance

Look up arguments and defaults in the [method reference](https://asobi.myura.me/reference). When you leave out a number, asobi uses one that fits.

| To do this | Words |
| --- | --- |
| **Start with a shape** | `circle` `ellipse` `rect` `square` `triangle` `polygon` `star` `line` `text` |
| **Playful shapes** | `heart` `petal` |
| **Photos and logos** | `image("cat.jpg")` (PNG, JPG, SVG), with a size, `width:` or `height:` |
| **Draw lines** | `arc` `wave` `ring` `path` |
| **Layer and combine** | `+` `on` `under` `beside` `above` `repeat` (`*`), and `align:` to line two pictures up by an edge |
| **Arrange** | `in_row` `in_column` `in_grid` `in_ring` `in_fan` `in_spiral` `scattered` `change_each`, and `in_row(align: :bottom)` or `to_art(align: :bottom, gap: 2)` for a bar chart |
| **Pick from a group** | `take` `drop` `first(n)` `last(n)` `[1..3]` `select` `reject`: a group that stays where it was, still a picture, even while it moves |
| **Transform** | `move` `rotate` `scale` `mirror` `flip`, and `rotate(30, around: :bottom)` or `scale(2, from: :bottom)` around a point you name |
| **Colour** | `colored` `outlined` `stroke` `opacity` `hsl`, and `colored(from: :gold, to: :crimson)` for a gradient, mixed in Oklab so its middle stays bright |
| **Add effects** | `glowing` `blurred` `blended` `shadowed` `clipped_by` `kaleidoscope` `trail`, and `grain: true` in `show` |
| **Set in motion** | `spin` `pulse` `sway` `orbit` `fade` `flash` `bounce` `drift` `shift_color` `animate` `one_by_one`, and `bpm` with `beats:` (or `beats(4)`) to count in beats |
| **Follow a beat from outside** | `bpm on_osc("/beat")`, `bpm on_midi(:clock)` or `bpm when_pressed("t")`, with `start:` for the tempo until it comes |
| **Shape a motion** | `ease:` (`:smooth` `:linear` `:snap` `:bounce`) for how it speeds up and slows down, `shift_color(:magenta, :cyan, :gold)` to go round three colours or more, and `pulse(height: 4, from: :bottom)` to grow one way from a point |
| **Vary smoothly** | `noise(x, y)` for a smooth random number from 0 to 1, and `noise(x, loop: t)` inside `animate` for a loop with no seam |
| **React** | `when_clicked` `while_hovered` `when_hovered` `when_pressed` `on_beat`, and `by` to follow a value (`:mouse_x` `:mouse_y` `:mic` `:music`), with `by(:music, bands: 32)` for a value per band |
| **Sums with values** | `+ - * / **`, `abs` and `clamp` on `by(...)`, `on_beat`, `on_osc`, `on_midi` and `when_pressed` values, written where a number goes |
| **Play by hand** | `by(:slider, :size)` for a knob (`start:` for where it begins), `toggle: true` on `when_pressed` and `when_clicked` for a switch, and `by(...)`, `on_beat` or `when_pressed("1")` on their own for a value to share; **P** to pause and **L** for a sound meter |
| **Play from MIDI** | `by(:midi, cc: 21)` for a knob or a fader, `by(:midi, note: 36)` for how hard a pad is held, `on_midi(note: 36)` for a hit (and with `toggle: true`, a switch); **L** to see the numbers |
| **Listen to OSC** | `by(:osc, "/bass")` and `by(:osc, "/note", in: 0..127)` for a value, `on_osc("/kick")` for a jump (or after a motion, to play it once); `asobi --osc N` and `--osc-lan`; **L** to see what arrives |
| **Send OSC** | `sending("/step")` after a motion or a reaction, `send_osc` for a value; `asobi --osc-to N`; **L** to see where it goes |
| **Make sound** | `play` for a song, `sounding` for effect sounds and notes |
| **Turn values into pictures** | `to_art` on numbers, arrays, ranges, hashes, strings and symbols, and the `to_art` you define in your own class |
| **Effects on the screen** | `crt:` `chromatic:` `glitch:` `pixelated:` `feedback:` in `show`, each `true`, a strength from 0 to 1, or a value |
| **Show and save** | `show` (`on:` for the background, `paper:` for page dimensions, `controls: false` for no buttons), `save` for SVG or HTML, `at` for one moment of a motion, and `renderer: :svg` to draw as 0.3 did |

## Export and record

Use `save` to write a still picture as SVG or a playable animation as a self-contained HTML file. You can open the HTML file directly in a browser. The example writes both files to the current directory, then shows the same animation live.

```ruby
flower = petal.repeat(8).in_fan.colored(:crimson, :navy)
motion = flower.spin(every: 4)

flower.save("flower.svg")
motion.save("flower.html")
show motion
```

To save a particular frame, use `motion.at(1).save("frame.svg")` for the picture one second into the loop. For a video, press **R** in the live preview to record.

A picture that reacts keeps reacting in the saved HTML file. A song you `play` is stored inside the file too (up to 20 MB), so one file carries the picture and its sound. Knobs work there as well, and so do screen effects: `motion.save("flower.html", crt: true)`. An SVG file holds the still picture from before any reaction, with no effects.

## Use asobi from an existing Ruby program

Load `asobi/pure` to keep shape names under `Asobi` and leave Ruby's built-in classes untouched. Save the following as `export.rb` and run `ruby export.rb` from the same folder. It writes three navy stars to `stars.svg`.

```ruby
require "asobi/pure"

stars = Asobi.art([3, 1, 4], as: Asobi.star)
stars.colored(:navy).save("stars.svg")
```

## Documentation

| To do this | Go to |
| --- | --- |
| Learn **Object to Art / Art to Object** step by step | [Guide](https://asobi.myura.me/guide) ([Markdown](https://asobi.myura.me/guide.md)) |
| Look up shapes, layouts, motion, and defaults | [Method reference](https://asobi.myura.me/reference) ([Markdown](https://asobi.myura.me/reference.md)) |
| Try asobi in the browser without installing it | [Playground](https://asobi.myura.me/playground) |
| Read complete one-file sketches | [Examples](examples/README.md) |
| Give AI coding agents full API context | [llms.txt](https://asobi.myura.me/llms.txt) · [llms-full.txt](https://asobi.myura.me/llms-full.txt) · [SKILL.md](https://asobi.myura.me/.well-known/agent-skills/asobi/SKILL.md) |
| Draw with asobi's player from another language | [Canvas Reel v1, the JSON format](docs/canvas-reel-v1.md) |
| See why asobi is designed this way | [Design article on DEV](https://dev.to/myura1031/what-if-every-ruby-object-answered-toart-designing-an-easy-fast-fun-creative-coding-gem-3apk) · [Design notes (Japanese)](DESIGN.md) · [Design article on Qiita (Japanese)](https://qiita.com/Myura/items/2b672011114817439ac5) |
| See what changed in each release | [Changelog](CHANGELOG.md) |

## FAQ

**Q: What is asobi?**

asobi (Japanese for “play”) is a zero-dependency Ruby 3.2+ gem for creative coding, generative SVG art, and looping animations that can react to clicks, the pointer, keys, a microphone, or a song. You can run sketches locally with live browser reload or try them in the browser playground powered by ruby.wasm.

**Q: What does “Object to Art. Art to Object.” mean?**

Object to Art means any Ruby value—numbers, strings, arrays, hashes, or your own classes defining `to_art`—can become a picture. Art to Object means the returned picture is itself an immutable Ruby object (`Asobi::Art`), so you can store it in variables, pass it to methods, put it back into arrays, and chain layouts or animations without canvas state bugs.

**Q: How is asobi different from p5.js, Processing, or Ruby 2D?**

p5.js and Processing draw imperatively inside `setup` and `draw` loops with mutable canvas state (`fill`, `translate`, `push`/`pop`), and Ruby 2D mutates drawable objects on an SDL window. asobi has no canvas state and no native library dependencies: every shape and motion is an immutable Ruby value composed with English-like words.

**Q: Can asobi react to clicks, music, or a microphone, and can it make sound?**

Yes. A word after a motion says who turns its frames instead of the clock: `when_clicked`, `while_hovered`, `when_pressed("a")`, `on_beat`, and `by(:mouse_x)`, `by(:mic, :low)` or `by(:music)`. `play "song.mp3"` plays a song in a loop, and `sounding(:kick)` or `sounding(:c4)` after a reaction plays a drum sound or a note made in the browser, with no sound files. Editing the code does not restart the song, so it suits live coding and VJ sets, and a saved HTML page still reacts and carries its song.

**Q: How does asobi draw in the browser, and can I still get the 0.3 drawing?**

Since 0.4.0, the browser draws asobi's pictures with Canvas 2D, and screen effects with WebGL. Your sketch never touches a canvas: pictures stay immutable Ruby values, and Ruby sends each motion to the browser as words and numbers, so every part loops on its own period, with no cut at a minute. `save("x.svg")` and `to_svg` still write the same SVG as before. For a sketch that needs the 0.3 way, write `show art, renderer: :svg` or `save("x.html", renderer: :svg)`: it makes exactly what 0.3.0 made, byte for byte, but knobs, switches, values, bands and screen effects do not work there.

**Q: Do I need external tools like ImageMagick, SDL, or Node.js?**

No. asobi uses only the Ruby standard library (Ruby 3.2 or newer). Run `gem install asobi` and `asobi` to start live coding in your browser, or open the online playground with zero installation.

**Q: How do I turn my own Ruby class into art, and what formats can I export?**

Define a `to_art` method returning any asobi picture on your class (and optionally `include Asobi::Art` to call methods like `spin` or `colored` directly on instances). You can save stills as clean SVG files with `save` (`art.svg`), save looping animations as standalone HTML (`art.html`), or record MP4/WebM video in the live browser view.

## Development

From the repository root, use `ruby exe/asobi examples/flower.rb` to try changes to the library. Run the following commands to test the library and build the documentation site locally.

```sh
bundle install
bundle exec rake test
bundle exec rake site:local
```

`rake site` builds clean links (`/docs`) for a web server; `rake site:local` keeps `.html` in the links so the pages also work when opened straight from the disk. Open `_site/index.html` in a browser for English or `_site/ja/index.html` for Japanese. Editing and running code in the playground requires an internet connection to load its Ruby WebAssembly runtime from a CDN.

The suite checks the library and CLI, builds the site with test data, and runs the sketches from the gallery and both READMEs. To rebuild the GIFs in this README, use the scripts in [docs/readme/tools](docs/readme/tools).

## Issues and pull requests

Issues are welcome in English or Japanese. For a bug, a small sketch that shows the problem helps us reproduce it. For an idea, tell us what you'd like to draw or animate. [Open an issue](https://github.com/Hayato1031/asobi/issues/new/choose)

Want to fix a bug, improve the docs, or share a sketch? [Fork asobi](https://github.com/Hayato1031/asobi/fork), make your change on a branch in your fork, and open a pull request against `Hayato1031/asobi:main`. English and Japanese are both welcome. For a larger change, an issue is a good place to discuss the idea first.

Made something with asobi? I’d love to see it! If you’ve used it for a live show, an exhibition, an event, or a commercial project, even a quick [note about how you used it](https://myura.me/en/contact/) would make my day. Commercial use is welcome. No prior permission is needed, and getting in touch is entirely optional.

For talks, events, press, or private inquiries that don't belong in a public issue, please use the [contact form](https://myura.me/en/contact/).

## License

[MIT](LICENSE) · [RubyGems](https://rubygems.org/gems/asobi) · [Official website](https://asobi.myura.me/) · [Contact](https://myura.me/en/contact/) · [llms.txt](https://asobi.myura.me/llms.txt)
