---
title: "Tutorial: Turn Ruby objects into art (to_art)"
description: "Turn Ruby numbers, arrays, hashes and your own classes into pictures with to_art. Seven short steps take a week of step counts to a moving picture where different data has a different form."
---

Every Ruby object can turn itself into text with `to_s`. Load the drawing gem **asobi**, and numbers, strings, arrays, and hashes gain **`to_art`**—a way to turn themselves into pictures. Your own classes can have one, too.

In this tutorial, you will start with a single day of walking (a number), grow it into a week (an array and a hash), build your own `Week` class, and finish with twelve weeks of data where every week's shape and motion reflect its numbers. If you have seen Ruby arrays and a simple class before, you know enough—no graphics experience required.

Every sketch below runs directly in the browser [playground](playground). To run Ruby on your own computer instead, see [how to install asobi](guide#install). All step counts here are made-up sample numbers (in hundreds of steps, so `118` means 11,800 steps)—you can swap in your own data as you go.

## 1. Turn a number into a picture

Start with one day: `118` (11,800 steps). By itself, `118.to_art` draws a circle of radius 118. Pass a shape with `as:`, and the number becomes the size of that shape instead (half of its longer side equals 118).

```ruby
require "asobi"

leaf = ellipse(8, 20).repeat(24).change_each do |line, t|
  line.scale(1 - t).rotate(t * 70).outlined(hsl(35 - t * 170, 95, 66), width: 0.07)
end

show 118.to_art(as: leaf), on: "#0a0e24", paper: [300, 300]
```

![A single leaf built from 24 nested ellipses shifting from amber to violet on a deep navy background](art)

- `leaf` stacks 24 narrow ellipses, shrinking and rotating each inner copy slightly. `t` runs from `0` at the outer edge to just under `1` at the centre, shifting the `hsl` colour from warm amber outside to deep violet inside.
- `paper: [300, 300]` fixes the canvas size. Without it, asobi scales a single picture to fill the whole screen, hiding the size difference when you change the number.

**Try it:** Change `118` to `62` and watch the leaf shrink.

## 2. Turn an array into a picture

Put a whole week of step counts into an array and call `.to_art(as: leaf)` in the exact same way. Each number becomes its own leaf, laid out in a row; `as:` applies to every item.

```ruby
require "asobi"

leaf = ellipse(8, 20).repeat(24).change_each do |line, t|
  line.scale(1 - t).rotate(t * 70).outlined(hsl(35 - t * 170, 95, 66), width: 0.07)
end
week = [62, 84, 51, 97, 73, 142, 118]

show week.to_art(as: leaf), on: "#0a0e24"
```

![Seven leaves sized according to daily step counts, standing side by side in a row](art)

Changed here: we added the `week` array and passed `week.to_art(as: leaf)` to `show` (dropping `paper:` so all seven leaves fit side by side).

**Try it:** Replace the numbers in `week` with your own seven days. A day with `0` draws nothing.

## 3. Give the numbers names with a hash

Turn the array into a hash, and `to_art` builds a two-column table: keys on the left, values as pictures on the right.

```ruby
require "asobi"

leaf = ellipse(8, 20).repeat(24).change_each do |line, t|
  line.scale(1 - t).rotate(t * 70).outlined(hsl(35 - t * 170, 95, 66), width: 0.07)
end
week = { Mon: 62, Tue: 84, Wed: 51, Thu: 97, Fri: 73, Sat: 142, Sun: 118 }

show week.to_art(as: leaf.rotate(90)).colored(:orange), on: "#0a0e24"
```

![A two-column table with orange labels Mon through Sun on the left and horizontal leaves on the right](art)

Changed here: `week` is now a hash, and `show` adds `.rotate(90)` and `.colored(:orange)`.

- `leaf.rotate(90)` lays each leaf on its side so the rows stay compact.
- `.colored(:orange)` only paints elements that do not already have a colour—so the leaves keep their amber-to-violet lines while the day labels turn orange.

**Try it:** Rename `Mon:`, `Tue:`, and the rest to any labels you like.

## 4. Choose the arrangement

Switch `week` back to an array. `to_art` arranges an array in a row by default, and chaining an arrangement word after it lets you lay the same items out however you want.

```ruby
require "asobi"

leaf = ellipse(8, 20).repeat(24).change_each do |line, t|
  line.scale(1 - t).rotate(t * 70).outlined(hsl(35 - t * 170, 95, 66), width: 0.07)
end
week = [62, 84, 51, 97, 73, 142, 118]

show week.to_art(as: leaf).in_ring(120, facing_out: true), on: "#0a0e24"
```

![Seven leaves arranged around a circle, pointing outward from Monday at the top clockwise](art)

New here: `.in_ring(120, facing_out: true)`. `in_ring` places Monday at the top and continues clockwise around a circle; `facing_out: true` points the tips of the leaves outward.

**Try it:** Replace `.in_ring(120, facing_out: true)` with `.in_spiral(spacing: 110)` to lay the week out in a spiral.

## 5. Write to_art in your own class

So far, changing a number only changed a leaf's *size*. When you want your data to determine the *shape itself*, write a class with a `to_art` method.

`Week` wraps seven daily step counts. Its `to_art` works in three simple stages: **place seven points → connect them into a smooth loop → stack 40 shrinking, twisting copies**.

```ruby
require "asobi"

class Week
  def initialize(steps)
    @steps = steps
  end

  def to_art
    points = @steps.each_with_index.map do |n, day|
      Complex.polar(n, day * 2 * Math::PI / 7).rect
    end
    outline = path(*points, closed: true, smooth: true).rotate(-90)
    outline.repeat(40).change_each do |line, t|
      line.scale(1 - t).rotate(t * 150).outlined(hsl(35 - t * 170, 95, 66), width: 0.8)
    end
  end
end

show Week.new([62, 84, 51, 97, 73, 142, 118]), on: "#0a0e24"
```

![A single week rendered as 40 nested, twisting contours in amber to violet, whose outer silhouette bulges toward the higher-step days](art)

Walking through the three stages:

1. **Place seven points (`Complex.polar(...).rect`):** Like plotting a radar chart, we divide a full circle (`2 * Math::PI`) into seven even angles and push each day's point outward by its step count `n`. `Complex.polar(distance, angle).rect` is built right into Ruby—it converts "this far out, at this angle" into `[x, y]` coordinates.
2. **Connect them smoothly (`path`):** `path(*points, closed: true, smooth: true)` joins the seven points in order (`*points` unpacks the array into individual arguments), closes the loop (`closed: true`), and rounds the corners (`smooth: true`). Since angle `0` points to the right, `.rotate(-90)` turns the outline 90 degrees counter-clockwise so Monday sits at the top.
3. **Stack 40 copies (`repeat(40).change_each`):** The exact same nested-line recipe as the leaf in step 1. The outermost amber contour is the raw silhouette of that week's steps.

Notice that the last line is simply `show Week.new(...)`—`show` calls `to_art` automatically on any object you give it.

If you pass an object whose class does not define `to_art`, asobi tells you right away:

```text
#<Walk:0x0000…> (Walk) can't become a picture yet. Give its class a to_art method, like:  def to_art = circle(radius: 10)
```

**Try it:** Pass `[112, 30, 118, 28, 124, 35, 90]` (a long walk every other day) to see the shape turn into three wings.

## 6. Turn an array of objects into one picture

Create twelve `Week` instances and put them in an array. An array of your own objects responds to `.to_art` and arrangement words just like an array of numbers.

```ruby
require "asobi"

class Week
  def initialize(steps)
    @steps = steps
  end

  def to_art
    points = @steps.each_with_index.map do |n, day|
      Complex.polar(n, day * 2 * Math::PI / 7).rect
    end
    outline = path(*points, closed: true, smooth: true).rotate(-90)
    outline.repeat(40).change_each do |line, t|
      line.scale(1 - t).rotate(t * 150).outlined(hsl(35 - t * 170, 95, 66), width: 0.8)
    end
  end
end

weeks = [
  [52, 48, 55, 50, 47, 56, 51],
  [41, 38, 45, 40, 52, 128, 96],
  [112, 30, 118, 28, 124, 35, 90],
  [96, 104, 92, 101, 98, 12, 18],
  [74, 62, 20, 0, 0, 8, 26],
  [30, 42, 48, 61, 70, 82, 95],
  [58, 44, 61, 52, 40, 187, 22],
  [36, 108, 40, 122, 33, 131, 44],
  [148, 162, 171, 155, 180, 166, 139],
  [35, 40, 88, 92, 51, 60, 102],
  [64, 142, 58, 49, 71, 176, 63],
  [62, 84, 51, 97, 73, 142, 118]
].map { |steps| Week.new(steps) }

show weeks.to_art.in_ring(190), on: "#0a0e24"
```

![Twelve Week objects arranged in a ring, each showing a distinct silhouette shaped by its walking pattern](art)
Week 1 is at the top, continuing clockwise.

Week 1 sits at the top, followed clockwise by weeks 2 through 12. Even-paced weeks (like weeks 1 and 9) come out round; a week with one huge day (like week 7) stretches sharply in that direction; a quiet week with zero-step days (week 5) shrinks and folds inward.

**Try it:** Replace `.in_ring(190)` with `.in_grid(columns: 4)` to lay all twelve weeks out without overlapping so you can compare them one by one.

## 7. Make it move at the speed of the data

Finally, make each week breathe at a speed driven by its total steps. Just add one `.pulse(...)` line inside `to_art`.

```ruby top
require "asobi"

class Week
  def initialize(steps)
    @steps = steps
  end

  def to_art
    points = @steps.each_with_index.map do |n, day|
      Complex.polar(n, day * 2 * Math::PI / 7).rect
    end
    outline = path(*points, closed: true, smooth: true).rotate(-90)
    outline.repeat(40).change_each do |line, t|
      line.scale(1 - t).rotate(t * 150).outlined(hsl(35 - t * 170, 95, 66), width: 0.8)
        .pulse(every: 2400.0 / @steps.sum, to: 1 + 2 * t)
    end
  end
end

weeks = [
  [52, 48, 55, 50, 47, 56, 51],
  [41, 38, 45, 40, 52, 128, 96],
  [112, 30, 118, 28, 124, 35, 90],
  [96, 104, 92, 101, 98, 12, 18],
  [74, 62, 20, 0, 0, 8, 26],
  [30, 42, 48, 61, 70, 82, 95],
  [58, 44, 61, 52, 40, 187, 22],
  [36, 108, 40, 122, 33, 131, 44],
  [148, 162, 171, 155, 180, 166, 139],
  [35, 40, 88, 92, 51, 60, 102],
  [64, 142, 58, 49, 71, 176, 63],
  [62, 84, 51, 97, 73, 142, 118]
].map { |steps| Week.new(steps) }

show weeks.to_art.in_ring(190), on: "#0a0e24"
```

![A ring of twelve weeks whose inner contours pulse outward, faster for weeks with more steps](art)

- `every: 2400.0 / @steps.sum` makes active weeks pulse faster: week 9 (highest total) cycles in about 2 seconds, while week 5 (lowest total) takes about 13 seconds.
- `to: 1 + 2 * t` keeps the outermost contour (`t = 0`) anchored at `1` while the inner contours swell outward the furthest.

**Note:** A week of seven zeros makes `2400.0 / 0` infinite, so step 7 stops with an error about `every`. Through step 6, an all-zero week simply leaves an empty spot.

**Try it:** Replace `.pulse(every: 2400.0 / @steps.sum, to: 1 + 2 * t)` with `.pulse(to: 1 + 2 * t).by(:slider, :open)` to get an `open` slider and expand or contract the weeks by hand.

## What becomes what

Here is what `to_art` handles out of the box in asobi 0.5.0:

| Object | Picture |
|---|---|
| Number (`8`, `2.5`, `1/3r`) | A circle of that radius, or the shape passed via `as:` |
| Negative number | The same size, drawn as an outline only |
| `0`, `nil` | Nothing (empty picture) |
| String or Symbol | Its text |
| Array or Range (`1..5`) | Each element drawn and placed in a row |
| Array of arrays | A table (one inner array per row) |
| Hash | A two-column table (keys on the left, values on the right) |
| Your own class | Whatever its `to_art` method returns |

Good to know:

- `true` and `false`, dates and times, `Set`, and a `Struct` without `to_art` cannot be drawn directly (you get the message from step 5). Convert them first with `to_s` or `to_a`.
- Endless ranges (`1..`) cannot be drawn. An array that contains itself can: where it comes round again, you get one circular arrow.
- The only method asobi adds to Ruby's built-in classes that you call on objects is `to_art` (drawing words like `circle` and `path` also become available anywhere, like `puts`). If you want neither added to your environment, use `require "asobi/pure"` and call `Asobi.art(8)` and `Asobi.circle(10)` explicitly.

## What you made

From a single number, you built a moving visual portrait of twelve weeks of data. All that changed along the way was *what* you passed in and *what* you wrote inside `to_art`. Try defining your own class for something you care about—books you read, practice sessions, or song lengths.

- **Read next:** [Make your own class a picture](guide#own_class) in Getting started (adding `include Asobi::Art` lets you call `week.spin` directly)
- **Word reference:** [`to_art`](reference#to_art) / [`path`](reference#path) / [`pulse`](reference#pulse) / [`hsl`](reference#hsl)
- **Saving:** In the playground, still sketches (steps 1–6) export with "Save SVG", and the animated sketch (step 7) exports with "Save HTML".
