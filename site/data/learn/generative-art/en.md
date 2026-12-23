---
title: "Tutorial: Generative art in Ruby"
description: "Start from one petal, then repeat it, mirror it, add chance and make it turn: a moving kaleidoscope in six lines of Ruby, right in your browser."
---

In generative art, you do not draw the picture directly. Instead, you **write a rule, and let the rule make the picture**. In one widely cited view, the rule does not even have to be a program: repeating textile patterns and geometric tiling belong to the same tradition ([Philip Galanter, 2003](https://www.philipgalanter.com/downloads/ga2003_paper.pdf)).

In this tutorial, we use **asobi**—a Ruby gem for drawing and animating pictures—to build a moving kaleidoscope from a single petal. We add three rules one by one: repeat, mirror, and a controlled bit of chance. You do not need any background in art or maths.

Every program below runs as it is in the browser [playground](playground), with nothing to install. If you prefer to run Ruby on your own computer, [install asobi](guide#install) first.

## 1. Draw one petal

Start with the single shape we will build everything from. `petal(70, 22)` makes a petal 70 long and 22 wide. `outlined` removes the fill so only a thin cyan line remains, and `glowing(1)` gives the line a soft glow.

```ruby
require "asobi"

leaf = petal(70, 22).outlined(:cyan, width: 0.5)
show leaf.glowing(1), on: :black
```

![A single glowing cyan petal outline on a black background](art)

- A `petal` starts at the centre and points straight up, so it is ready to be fanned into a flower in the next step.
- Glow effects show up best against a dark background, so we pass `on: :black` to `show`.

**Try it:** Change `22` to `50` in `petal(70, 22)` for a wider, plumper petal.

## 2. Repeat it into a flower

Now add the first rule: **repeat**. `repeat(24)` makes 24 copies of the petal, and `in_fan` turns each copy a little further around the centre. You still drew only one shape—the rest comes from the rule.

```ruby
require "asobi"

leaf = petal(70, 22).outlined(:cyan, width: 0.5)
flower = leaf.repeat(24).in_fan
show flower.colored(from: :cyan, to: :hotpink, around: true).glowing(1), on: :black
```

![Twenty-four petals fanned around the centre in a cyan-to-pink gradient](art)

New here: the `flower = ...` line, and `.colored(...)` inside `show`. `colored(from: :cyan, to: :hotpink, around: true)` runs a gradient from cyan in the middle to pink at the rim (`around: true` means centre to outside).

**Try it:** Change `24` in `repeat(24)` to `8` or `60` to see how the density changes.

## 3. Mirror it into a kaleidoscope

Add the second rule: **mirror**. `kaleidoscope(6)` cuts one thin wedge out of the picture, pairs it with its mirror image, and lays six pairs around the circle. Because each slice meets its own reflection, the lines join cleanly across the seams, much like a real kaleidoscope.

```ruby
require "asobi"

leaf = petal(70, 22).outlined(:cyan, width: 0.5)
flower = leaf.repeat(24).in_fan
lace = flower.move(up: 60, right: 14).kaleidoscope(6)
show lace.colored(from: :cyan, to: :hotpink, around: true).glowing(1), on: :black
```

![The resulting six-fold cyan-to-pink kaleidoscope pattern](art)

New here: the `lace = ...` line, and passing `lace` to `show` instead of `flower`.

- The wedge that `kaleidoscope(6)` cuts out starts at the centre and lies **just right of straight up** (the pink triangle below).
- If the flower stayed dead centre, only its middle would sit at the tip of the wedge. Shifting it slightly with `move(up: 60, right: 14)` puts a different part of the flower inside the wedge, creating an intricate lace pattern once mirrored.

![The shifted flower with a pink wedge showing the slice cut out just right of straight up](slice.webp)
The slice that gets cut out (in pink)

## 4. Change the numbers

Keep the rule exactly the same and change one number at a time. Try swapping the `lace = ...` line from step 3 with each of the lines below, **one at a time**, and compare the results:

```ruby
lace = flower.move(up: 60, right: 14).kaleidoscope(3)
lace = flower.move(up: 20, right: 14).kaleidoscope(6)
lace = flower.move(up: 95, right: 14).kaleidoscope(6)
```

- `kaleidoscope(3)` uses three mirrored pairs instead of six, forming three overlapping blooms.
- Moving the flower less (`up: 20`) packs the centre tightly; moving it further (`up: 95`) opens a ring-shaped hole in the middle.

![Three variations side by side: kaleidoscope(3), up: 20, and up: 95](numbers.webp)
From left to right: `kaleidoscope(3)`, `up: 20`, and `up: 95`

## 5. Add chance

Add the third rule: **chance**. Until now, all 24 petals have been the exact same size. With `change_each`, we resize each petal individually and let `noise` choose the size for us.

```ruby
require "asobi"

leaf = petal(70, 22).outlined(:cyan, width: 0.5)
leaves = leaf.repeat(24).change_each { |one, _, i| one.scale(2 * noise(i, seed: 1)) }
flower = leaves.in_fan
lace = flower.move(up: 60, right: 14).kaleidoscope(6)
show lace.colored(from: :cyan, to: :hotpink, around: true).glowing(1), on: :black
```

Changed here: we split the flower into `leaves = ...` and `flower = leaves.in_fan`, inserting `.change_each`.

- `{ |one, _, i| ... }` receives three things for each copy: the petal itself (`one`), its position from 0 to just under 1 (unused here, so we write `_`), and its index (`i`, from 0 to 23).
- `noise` returns a number between 0 and 1 for each index, and neighbouring petals get unrelated numbers. Multiplying by `2` scales each petal between 0 and 2 times its original size.
- `seed` is the number of the chance. With `seed: 1`, you get the exact same picture every time, on any computer. Change it to `seed: 2` and the same rule creates a brand-new pattern. When you find a seed you like, that picture is yours.

![Nine kaleidoscope variations arranged in a 3x3 grid for seed: 1 through seed: 9](seeds.webp)
From top left across: `seed: 1` to `seed: 9`

**Try it:** Replace `seed: 1` with `2`, `7`, or any whole number you like to browse different patterns.

## 6. Make it move

Now add `.spin(every: 24)` to the flower so it makes one full turn every 24 seconds. We also switch to `seed: 7`, which gives a clear contrast between long and short petals.

```ruby
require "asobi"

leaf = petal(70, 22).outlined(:cyan, width: 0.5)
leaves = leaf.repeat(24).change_each { |one, _, i| one.scale(2 * noise(i, seed: 7)) }
flower = leaves.in_fan.spin(every: 24)
lace = flower.move(up: 60, right: 14).kaleidoscope(6)
show lace.colored(from: :cyan, to: :hotpink, around: true).glowing(1), on: :black
```

![A kaleidoscope pattern that opens and closes as the petals turn past the mirrors](art)

Changed here: `seed: 1` became `seed: 7`, and `.spin(every: 24)` was added to the `flower` line.

Only the flower in front of the mirrors turns. Because the mirrors (`kaleidoscope(6)`) stay still, different petals pass through the wedge as it spins—so the pattern itself opens, closes, and reshapes continuously.

**Try it:** Move `.spin(every: 24)` from `flower` to the end of `kaleidoscope(6)`. Now the pattern stays fixed and the whole picture simply rotates. **The order of the words is part of the rule, too.**

## 7. New numbers, new work

Finally, keep the exact six lines from step 6—do not add a single line—and change only the numbers.

```ruby top
require "asobi"

leaf = petal(90, 40).outlined(:cyan, width: 0.5)
leaves = leaf.repeat(18).change_each { |one, _, i| one.scale(2 * noise(i, seed: 2)) }
flower = leaves.in_fan.spin(every: 24)
lace = flower.move(up: 30, right: 40).kaleidoscope(8)
show lace.colored(from: :cyan, to: :hotpink, around: true).glowing(1), on: :black
```

Changing just these five parameters turns the same six lines into completely different works—from open lotus-like forms to delicate lace and sharp starbursts.

![Four distinct kaleidoscope works generated from the same six lines of code](works.webp)
Top left is the code above. The table has the numbers for the other three.

| Piece | `petal` | `repeat` | `seed` | `move` | `kaleidoscope` |
|---|---|---|---|---|---|
| Top right | `60, 60` | `16` | `3` | `up: 70, right: 20` | `7` |
| Bottom left | `90, 50` | `30` | `11` | `up: 60, right: 10` | `4` |
| Bottom right | `120, 10` | `60` | `5` | `up: 80, right: 20` | `4` |

## What you made

Six lines of rules now generate as many pictures as you like. You did not just draw one picture—you built the system that makes them.

- **Keep it:** Click "Save HTML" in the playground to save a self-contained moving page. For still pictures (without motion), "Save SVG" is available instead.
- **Share it:** Use "Share" to get a link that moves on the other person's screen, too.
- **Run locally:** [Install asobi](guide#install)
- **Next example:** [Kaleidoscope lace](examples/kaleidoscope-lace)
