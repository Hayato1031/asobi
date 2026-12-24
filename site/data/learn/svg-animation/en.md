---
title: "Tutorial: SVG animation in Ruby"
description: "Draw a crest in Ruby, move it, and save it. Still pictures and single moments become .svg files, motion becomes an .html page, and four lines of CSS turn a still into one animated .svg."
---

In this tutorial, you will draw a geometric crest with the Ruby gem **asobi**, animate it so it opens and closes, and save your work to files.

Before we start, here is what asobi 0.4.2 can and cannot write to `.svg`:

- **Still pictures and single moments:** Saved as `.svg` files.
- **asobi animations (`spin`, `drift`, etc.):** Saved as standalone **`.html` pages**, not `.svg`. Trying to save a moving picture as `.svg` raises an error.
- **One self-contained animated `.svg` file:** In step 7, we take a still `.svg` written by asobi and **add four lines of CSS by hand**. asobi's own motion is not automatically converted into CSS.

You can preview steps 1 through 6 right in the browser [playground](playground). Writing files directly from Ruby (steps 4 through 7) requires running Ruby on your own computer—see [how to install asobi](guide#install).

## 1. A bundle of five arcs

Start with the building block of the crest: a bundle of five curved lines. `arc(radius, from:, to:)` draws part of a circle as a stroke. Angles start at **0 degrees straight up** and run clockwise, so `180` to `360` draws the left half of a circle (from bottom clockwise to top).

```ruby
require "asobi"

def cord(color, from, to)
  lines = [30, 36, 42, 48, 54].map do |r|
    arc(r, from: from, to: to).outlined(color, width: 3.6)
  end
  lines.reduce(:+)
end

red = cord("#d9412b", 180, 360)
show red, on: "#f5efe2"
```

![Five concentric red arcs forming a left semicircle bundle on a warm cream background](art)

- `cord` is a helper method of our own. Give it a colour and start/end angles, and it stacks five concentric arcs (`lines.reduce(:+)`) into one bundle. We will reuse it in every step.
- `on: "#f5efe2"` sets a warm, paper-like background.

**Try it:** Change `180` to `120` in `cord("#d9412b", 180, 360)` for longer arcs.

## 2. Six of them make a crest

Shift the bundle up from the centre, make six copies, and turn them evenly around the middle.

```ruby
require "asobi"

def cord(color, from, to)
  lines = [30, 36, 42, 48, 54].map do |r|
    arc(r, from: from, to: to).outlined(color, width: 3.6)
  end
  lines.reduce(:+)
end

red = cord("#d9412b", 180, 360).move(up: 70).repeat(6).in_fan
show red, on: "#f5efe2"
```

![Six red arc bundles arranged radially around the centre like a pinwheel](art)

New here: `.move(up: 70).repeat(6).in_fan` on the `red` line. Moving the bundle off-centre before fanning it around creates a ring-like crest.

**Try it:** Change `repeat(6)` to `repeat(5)` for a five-fold crest.

## 3. A second colour behind

Add the right-hand arcs in dark blue (`"#1f2a44"`) and place them behind the red ones. With `ink + red`, whatever comes later sits on top.

Inside `cord`, we also draw a **wider line in the colour of the paper** underneath every coloured arc. That leaves a crisp gap wherever lines cross, making the overlapping weave clear.

```ruby
require "asobi"

def cord(color, from, to)
  lines = [30, 36, 42, 48, 54].map do |r|
    line = arc(r, from: from, to: to)
    line.outlined("#f5efe2", width: 7.5) + line.outlined(color, width: 3.6)
  end
  lines.reduce(:+)
end

red = cord("#d9412b", 180, 360).move(up: 70).repeat(6).in_fan
ink = cord("#1f2a44", 0, 170).move(up: 70).repeat(6).in_fan
show ink + red, on: "#f5efe2"
```

![Red and dark blue arc bundles woven together with clean paper-coloured gaps at every crossing](art)

Changed here: the wider paper-coloured underlay (`width: 7.5`) inside `cord`, the new `ink` line, and `show ink + red`.

- The dark blue arcs stop at `170` degrees rather than `180` so their tips don't peek out past the red ends near the middle.

**Try it:** Change `repeat(6)` to `repeat(8)` in both `red` and `ink`.

## 4. Add a circle and save it as .svg

Put a thin ring (`frame`) around the outside to finish the crest, and write it to `crest.svg` with `save`.

```ruby
require "asobi"

def cord(color, from, to)
  lines = [30, 36, 42, 48, 54].map do |r|
    line = arc(r, from: from, to: to)
    line.outlined("#f5efe2", width: 7.5) + line.outlined(color, width: 3.6)
  end
  lines.reduce(:+)
end

red = cord("#d9412b", 180, 360).move(up: 70).repeat(6).in_fan
ink = cord("#1f2a44", 0, 170).move(up: 70).repeat(6).in_fan
frame = circle(134).outlined("#1f2a44", width: 3.6)
crest = frame + ink + red
crest.save("crest.svg", on: "#f5efe2")
show crest, on: "#f5efe2"
```

![The finished red and dark blue crest enclosed by a dark blue circle](art)

New here: `frame`, `crest`, and `crest.save(...)`.

If you open `crest.svg` in a text editor, you will see plain XML like this (shortened and formatted for reading):

```xml
<svg xmlns="http://www.w3.org/2000/svg" viewBox="..." width="512" height="512" ...>
  <rect ... fill="#f5efe2"/>
  <g fill="none" stroke="#1f2a44" stroke-width="3.6"><circle r="134"/></g>
  <g transform="translate(0 -70)">
    <g fill="none" stroke="#1f2a44" stroke-width="3.6"><path d="M 0 -30 C ..."/></g>
  </g>
  ...
</svg>
```

`rect` is the paper, `circle` is the outer ring, and each `path` is one arc. Because SVG stores **shapes rather than pixels**, the edges stay razor-sharp at any zoom level. This crest contains 120 arcs (60 coloured plus 60 paper-coloured underlays) in about 25 KB—or around 1.3 KB with gzip.

**In the playground:** `save` in code does not download a file to your machine. Click the "Save SVG" button on the page instead.

![A close-up of crest.svg above four scaled versions showing crisp edges at every size](sizes.webp)
The same `crest.svg` shown zoomed in and at four different sizes.

**Try it:** Pass `on: nil` to `save` to leave out the background rectangle so the area behind the crest is transparent (the paper-coloured underlays behind the strokes stay).

## 5. Make it move

Now make the crest breathe open and closed. `drift` moves smoothly in a given direction and returns.

```ruby top
require "asobi"

def cord(color, from, to)
  lines = [30, 36, 42, 48, 54].map do |r|
    line = arc(r, from: from, to: to)
    line.outlined("#f5efe2", width: 7.5) + line.outlined(color, width: 3.6)
  end
  lines.reduce(:+)
end

red = cord("#d9412b", 180, 360).move(up: 14).drift(up: 56, every: 6).repeat(6).in_fan
ink = cord("#1f2a44", 0, 170).move(up: 14).drift(up: 56, every: 6).repeat(6).in_fan
frame = circle(134).outlined("#1f2a44", width: 3.6)
crest = frame + ink + red
show crest, on: "#f5efe2"
```

![A closed crest that opens outward and comes back](art)

Changed here: `.move(up: 70)` became `.move(up: 14).drift(up: 56, every: 6)` on both `red` and `ink`, and the `save` line was removed.

- Starting tightly closed (`up: 14`), each bundle slides outward by `56` and back every 6 seconds. At full expansion (`14 + 56 = 70`), it matches the crest from step 4.
- Because `drift` is applied to a single bundle *before* `repeat(6).in_fan`, all six bundles expand outward along their own directions.

**Saving the animation:** On your own computer, add this line just above `show`:

```ruby
crest.save("crest.html", on: "#f5efe2")
```

`crest.html` is a self-contained web page that plays automatically in a browser. Because asobi's player is bundled inside, it comes to about 155 KB. In the playground, that line does not write a file—click "Save HTML" on the page instead.

If you try to save this moving picture as `crest.svg`, asobi stops with an error and writes no file:

```text
Use motion.save("flower.html") to save the animation or motion.at(0).save("still.svg") to save one frame. You gave "crest.svg".
```

**Try it:** Add `.spin(every: 18)` at the end of the `red` line so only the red bundles slowly rotate.

## 6. Take moments out as .svg

Any single moment of an animation is a still picture, which means it *can* be saved as `.svg`. `crest.at(seconds)` freezes the motion at that exact timestamp.

Here we sample nine moments between 0 and 3 seconds, arrange them in a 3×3 grid, and save the contact sheet as `moments.svg`.

```ruby
require "asobi"

def cord(color, from, to)
  lines = [30, 36, 42, 48, 54].map do |r|
    line = arc(r, from: from, to: to)
    line.outlined("#f5efe2", width: 7.5) + line.outlined(color, width: 3.6)
  end
  lines.reduce(:+)
end

red = cord("#d9412b", 180, 360).move(up: 14).drift(up: 56, every: 6).repeat(6).in_fan
ink = cord("#1f2a44", 0, 170).move(up: 14).drift(up: 56, every: 6).repeat(6).in_fan
frame = circle(134).outlined("#1f2a44", width: 3.6)
crest = frame + ink + red

moments = [0, 0.7, 1, 1.25, 1.5, 1.75, 2, 2.3, 3].map { |second| crest.at(second) }
sheet = moments.to_art.in_grid(3, gap: 14)
sheet.save("moments.svg", on: "#f5efe2")
show sheet, on: "#f5efe2"
```

![A 3x3 grid of nine frozen SVG frames from 0 to 3 seconds showing the crest opening smoothly](art)

New here: the four lines starting at `moments`.

- To save a single frame to its own file, write `crest.at(2).save("still.svg", on: "#f5efe2")`.
- Because the outer `frame` never changes size, every frame exports at the exact same scale.

**Try it:** Adjust the list of timestamps in `[0, 0.7, 1, ...]` to capture different moments.

## 7. Add CSS for one animated .svg

An SVG file can contain a `<style>` tag with CSS animations. That lets you turn a still `.svg` exported by asobi into a single animated `.svg` file.

`to_svg` returns the exact same SVG text that `save` writes. We insert four lines of CSS right before the closing `</svg>` tag and save the result as `moving.svg` (run this step on your own computer).

```ruby local
require "asobi"

def cord(color, from, to)
  lines = [30, 36, 42, 48, 54].map do |r|
    line = arc(r, from: from, to: to)
    line.outlined("#f5efe2", width: 7.5) + line.outlined(color, width: 3.6)
  end
  lines.reduce(:+)
end

red = cord("#d9412b", 180, 360).move(up: 14).repeat(6).in_fan
ink = cord("#1f2a44", 0, 170).move(up: 14).repeat(6).in_fan
frame = circle(134).outlined("#1f2a44", width: 3.6)
crest = frame + ink + red

css = <<~CSS
  path { animation: open 3s ease-in-out infinite alternate }
  @keyframes open { to { transform: translateY(-56px) } }
  svg > g > g:last-child { animation: turn 18s linear infinite }
  @keyframes turn { to { transform: rotate(360deg) } }
CSS
svg = crest.to_svg(on: "#f5efe2")
File.write("moving.svg", svg.sub("</svg>", "<style>#{css}</style></svg>"))
show crest, on: "#f5efe2"
```

**To see it move:** `show` only displays the still crest—open the generated `moving.svg` file in your browser instead.

The four lines of CSS drive two separate animations:

- **Open and close (`open`):** Shifts every `path` outward by 56 and back every 3 seconds. Because asobi exports the arcs as `<path>` elements and the outer ring as a `<circle>`, the ring stays still while all the arcs expand.
- **Spin only the red layer (`turn`):** In `frame + ink + red`, `red` comes last, making it `svg > g > g:last-child`. SVG elements default to rotating around `(0, 0)`, which is where asobi centres the drawing—so the red bundles rotate cleanly around the middle once every 18 seconds.

This motion comes purely from the CSS you added, separate from step 5's `drift`, and the file stays compact at around 25 KB.

![The arcs open and close while only the red bundles rotate](moving.svg)
The finished `moving.svg`, placed on this page with `<img>`.

**Try it:** Change `18s` to `9s` to spin the red bundles twice as fast.

## Put it in a web page

How you embed the file depends on what kind of output you saved:

| Embed method | Still `.svg` | `.svg` with CSS | `.html` |
|---|---|---|---|
| `<img src="moving.svg" width="300">` | shows | animates | no |
| CSS `background-image` | shows | animates | no |
| Inline SVG pasted into HTML | shows | animates (with caution) | no |
| `<iframe src="crest.html">` | - | - | animates and scales to fit |

- For `.svg` files, `<img>` is the simplest and safest option.
- If you paste a CSS-animated `.svg` inline into an HTML page, a broad rule like `path { ... }` will also match every other SVG on that page. Using `<img>` keeps the CSS scoped inside the file.
- Putting an `.svg` inside an `<iframe>` will not scale it down to fit the box, cropping part of the image. Use `<img>` for `.svg`.

## What does not go into an .svg

Keep these limits in mind when exporting to `.svg`:

- **asobi's own motion** (`spin`, `drift`, `one_by_one`, etc.): Save an `.html` page, or pull out still frames with `at`.
- **Screen effects** (`crt:`, `glitch:`, etc.): Saving an `.svg` with screen effects raises an error. They work as expected in `.html`.
- **Clicks, other reactions, and sound:** Saving an interactive picture as `.svg` succeeds without error, producing a still picture in its resting state.
- **Fonts:** `text` elements keep their text and font name, not the font file itself. If a viewer's computer lacks that font, it falls back to another. Pure shape artwork like this crest has no font dependencies.

You may also see a `renderer: :svg` option in asobi. That only changes how an animation is drawn inside the browser—the saved file is still `.html`, not an animated `.svg` (and for this crest, it grew the `.html` file to about 5.6 MB).

## What you made

Starting from a bundle of five arcs, you produced four kinds of output: a still `.svg`, a self-playing `.html`, a grid of frozen `.svg` moments, and a compact CSS-animated `.svg`.

Read next:

- Motion words one by one: [Getting started: Make it move](guide#move)
- Full details on `save`: [`save` in the reference](reference#save)
