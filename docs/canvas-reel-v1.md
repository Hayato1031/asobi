# Canvas Reel v1

A Canvas Reel is a picture written as JSON. It can move, react to clicks, keys, sound and MIDI, listen to OSC, and send it. asobi's Ruby writes one for every sketch, and asobi's player draws it in the browser. No Ruby runs while it plays.

This page is for people who want to write Reels themselves: a port to another language, an editor, an exporter. It says what the player accepts, what each part means, and which parts you can depend on.

- [The smallest Reel](#the-smallest-reel)
- [Play it](#play-it)
- [A fuller Reel](#a-fuller-reel)
- [Fields of the Reel](#fields-of-the-reel)
- [Coordinates](#coordinates)
- [Tables: colours, shapes and looks](#tables-colours-shapes-and-looks)
- [Nodes: the scene](#nodes-the-scene)
- [Time](#time)
- [Motion](#motion)
- [Reactions](#reactions)
- [OSC](#osc)
- [MIDI](#midi)
- [Screen effects, grain and song](#screen-effects-grain-and-song)
- [Limits](#limits)
- [When a Reel is refused](#when-a-reel-is-refused)
- [What you can depend on](#what-you-can-depend-on)
- [Changes](#changes)

## The smallest Reel

```json
{
  "asobi": "canvas", "v": 1,
  "view": [-50, -50, 100, 100],
  "background": [255, 255, 255, 1],
  "fps": 60,
  "colors": [[220, 20, 60, 1]],
  "gradients": [],
  "looks": [{ "fill": 0 }],
  "shapes": [["circle", 20]],
  "fonts": [],
  "shared": [],
  "scene": ["draw", 0, 0],
  "code": null,
  "error": null
}
```

<img src="canvas-reel/smallest.png" alt="A crimson disc in the middle of a white square." width="240">

`["draw", 0, 0]` draws shape 0 with look 0. Look 0 fills with colour 0. Colours, looks and shapes are each written once in a table, and everything else points to them by their place in it, counted from 0.

All 14 fields are required, even when a table is empty.

**The other examples on this page show only the fields that differ.** Put them over the smallest Reel to get a whole one. In JavaScript: `{ ...smallest, ...example }`. asobi's tests run every example on this page this way.

## Play it

Take these files from [`lib/asobi/web/`](../lib/asobi/web) of one asobi release (a tag, such as `v0.6.0`). They are plain scripts with no dependencies, under the [MIT licence](../LICENSE): keep its notice with them.

| File | What it does | Needed |
|---|---|---|
| `check.js` | `AsobiCheck.reel(value)` answers a clean copy of a Reel, or throws | yes |
| `paint.js` | draws a checked Reel on a canvas | yes |
| `player.js` | the player: the clock, reactions, sound, buttons | yes |
| `screen.js` | screen effects | only for Reels with `screen` |

```html
<!doctype html>
<meta charset="utf-8">
<div id="stage" style="width: 480px; height: 480px"></div>
<script src="check.js"></script>
<script src="paint.js"></script>
<script src="player.js"></script>
<script>
  const reel = REEL; // the JSON above
  const player = AsobiPlayer.mount(document.getElementById("stage"));
  if (player.update(reel) !== reel) console.log("refused: the reason is in the console");
</script>
```

| Call | What it does |
|---|---|
| `AsobiPlayer.mount(element, options)` | puts a player in an element that has a width and a height, and answers it |
| `player.update(reel)` | checks the Reel and shows it. Answers the Reel on screen: your own object when it was accepted, the one before it (or `null`) when it was refused |
| `player.destroy()` | takes the player out of the page |

`update` never restarts the clock. Give it a new Reel as often as you like and the motion goes on from where it was.

Options of `mount`, all optional:

| Option | Default | Meaning |
|---|---|---|
| `controls` | `true` | `false` leaves out the buttons and the sliders |
| `knobs` | as `controls` | `true` shows the sliders even without the buttons |
| `keys` | `true` | `false` turns off the player's own keys (`c` `r` `f` `m` `p` `l`). Keys that a Reel reacts to always work |
| `sound` | `true` | `false`: no sound and no microphone |
| `code` | `true` | `false` leaves out the button that shows `code` |
| `language` | `"auto"` | `"en"` or `"ja"`, for the player's own words |
| `song` | none | a function from the Reel's `song.src` to the URL to play ([Song](#song)) |
| `image` | none | a function from a photo's `src` to the URL to read, or `null` for no picture ([Photos](#photos)). Since 0.5.0 |

To show an error where the picture is, call `update({ error: "what went wrong", code: null })`. The last good picture stays behind it. This is a message to the player and not a Reel, so `AsobiCheck.reel` refuses it.

## A fuller Reel

Sixteen petals are one shape, drawn sixteen times. The two rings turn against each other. A click on the middle makes it swell and plays a sound.

```json
{
  "view": [-60, -60, 120, 120],
  "background": [11, 10, 24, 1],
  "colors": [[92, 60, 255, 1], [255, 64, 160, 1], [255, 196, 92, 1], [255, 240, 214, 1]],
  "gradients": [["linear", 0, 0, 0, -46, [0, 1, 2]]],
  "looks": [{ "fill_gradient": 0 }, { "fill": 3 }],
  "shapes": [
    ["path", [0, 0, 0, 2, 15, -12, 13, -36, 0, -46, 2, -13, -36, -15, -12, 0, 0, 4], "nonzero"],
    ["circle", 6]
  ],
  "shared": [
    ["look", { "alpha": 0.8, "blend": "screen" }, ["draw", 0, 0]],
    ["group", [
      ["use", 0],
      ["place", [0.7071, 0.7071, -0.7071, 0.7071, 0, 0], ["use", 0]],
      ["place", [0, 1, -1, 0, 0, 0], ["use", 0]],
      ["place", [-0.7071, 0.7071, -0.7071, -0.7071, 0, 0], ["use", 0]],
      ["place", [-1, 0, 0, -1, 0, 0], ["use", 0]],
      ["place", [-0.7071, -0.7071, 0.7071, -0.7071, 0, 0], ["use", 0]],
      ["place", [0, -1, 1, 0, 0, 0], ["use", 0]],
      ["place", [0.7071, -0.7071, 0.7071, 0.7071, 0, 0], ["use", 0]]
    ]]
  ],
  "scene": ["group", [
    ["word", { "is": "spin", "every": 24 }, ["use", 1], [-46, -46, 92, 92]],
    ["word", { "is": "spin", "every": 16, "clockwise": false },
      ["place", [0.5543, 0.2296, -0.2296, 0.5543, 0, 0], ["use", 1]], [-28, -28, 56, 56]],
    ["react", { "turn": "click", "sound": "pop" },
      ["word", { "is": "pulse", "every": 0.6, "to": 1.6 },
        ["look", { "effects": [["glow", 2]], "region": [-14, -14, 28, 28] }, ["draw", 1, 1]],
        [-23, -23, 46, 46]]]
  ]]
}
```

<img src="canvas-reel/flower.png" alt="On near black, two rings of eight see-through petals, pink at the root and gold at the tip, around a glowing cream disc." width="360">

## Fields of the Reel

A Reel holds these fields and no others. An unknown field is an error, never ignored. The order of fields does not matter.

| Field | Required | Value | When left out |
|---|---|---|---|
| `asobi` | yes | `"canvas"` | |
| `v` | yes | `1` | |
| `view` | yes | `[x, y, width, height]`: the part of the plane to show. Width and height are 0 or more; at 0 nothing is drawn | |
| `background` | yes | a colour. `[0, 0, 0, 0]` is see-through | |
| `fps` | yes | `60`. The player does not read it: it draws at the screen's own rate | |
| `colors` | yes | table of colours | |
| `gradients` | yes | table of gradients | |
| `looks` | yes | table of looks | |
| `shapes` | yes | table of shapes | |
| `fonts` | yes | table of fonts | |
| `shared` | yes | table of nodes to draw more than once ([`use`](#nodes-the-scene)) | |
| `scene` | yes | the node to draw. `["group", []]` draws nothing | |
| `code` | yes | source code to show over the picture when someone asks for it, or `null` | |
| `error` | yes | `null` | |
| `frames` | no | table of [frames parts](#frames). Never empty | no frames parts |
| `tracks` | no | table of [tracks](#tracks): numbers that change from frame to frame. Since 0.5.0 | no tracks |
| `images` | no | table of [photos and logos](#photos). 1 to 16. Since 0.5.0 | no photos |
| `tempo` | no | how fast [beats](#beats) go, and what they follow. Since 0.6.0 | no motion is in beats |
| `values` | no | what the reactions use: [sliders, switches, bands, OSC addresses and MIDI names](#values) | none are used |
| `sends` | no | the [OSC messages it sends](#sending). 1 to 16. Since 0.5.0 | it sends nothing |
| `grain` | no | film grain, 0 to 1. asobi's `grain: true` is 0.12 | no grain |
| `screen` | no | [screen effects](#screen-effects) | none |
| `controls` | no | `false`: hide the player's buttons for this Reel | the buttons show |
| `song` | no | [a song](#song) | no song |
| `pending` | no | `true`: this is a quick first look and the whole Reel is on its way. The player shows a small dot, and does not put a first look over a whole Reel | this Reel is whole |

Numbers are any finite JSON numbers. asobi's Ruby rounds positions and sizes to 3 decimals and leaves times as they are; you do not have to.

## Coordinates

- x grows to the right and **y grows down**, as in SVG and Canvas.
- Units are your own. The player scales `view` to fit inside its element without stretching it, and centres it, like SVG's `xMidYMid meet`.
- `background` covers the whole element. Things outside `view` can show where the element is wider or taller than `view`.
- Angles are in degrees. A positive angle turns clockwise on the screen.
- A circle, an ellipse and a photo have their centre at (0, 0). Put them somewhere else with `move` or `place`.

## Tables: colours, shapes and looks

### Colours

`[r, g, b, a]`: `r`, `g` and `b` are whole numbers from 0 to 255, `a` is from 0 (see-through) to 1. Names such as `"red"` and strings such as `"#ff0000"` are refused.

### Gradients

| Gradient | Meaning |
|---|---|
| `["linear", x1, y1, x2, y2, [colour, ...]]` | from (x1, y1) to (x2, y2) |
| `["radial", cx, cy, r, [colour, ...]]` | from the centre (cx, cy) out to radius r, 0 or more |

- 2 to 16 colours, each a number in `colors`, spread evenly from start to end. Past the ends, the end colours go on.
- Coordinates are those of the shape that uses the gradient.
- Between two colours the browser mixes in sRGB. asobi's Ruby adds colours in between, mixed in Oklab, to keep the middle from going grey.

### Shapes

| Shape | Meaning |
|---|---|
| `["circle", r]` | a circle around (0, 0) |
| `["ellipse", rx, ry]` | an ellipse around (0, 0) |
| `["rect", x, y, width, height]` | (x, y) is the top left corner |
| `["path", [number, ...], rule]` | any outline. `rule` is `"nonzero"` or `"evenodd"` |
| `["text", words, size, font, origin, x, y]` | words, in font number `font`. A weight and a spacing can follow, since 0.6.0 |
| `["image", photo, width, height]` | [photo](#photos) number `photo`, around (0, 0). Since 0.5.0 |

Radii, widths, heights and sizes are greater than 0.

A path is one flat list. Each command is a number, followed by its own numbers:

| Command | Followed by | Meaning |
|---|---|---|
| `0` | `x, y` | move to |
| `1` | `x, y` | line to |
| `2` | `x1, y1, x2, y2, x, y` | cubic curve to (x, y) |
| `3` | `x1, y1, x, y` | quadratic curve to (x, y) |
| `4` | | close |

Start every path with `0`. This is a triangle:

```json
{ "shapes": [["path", [0, 0, -20, 1, 18, 12, 1, -18, 12, 4], "nonzero"]] }
```

A text's `origin` says which point of the words sits at (x, y): `"center"`, `"left"`, `"right"`, `"top"`, `"bottom"`, `"top_left"`, `"top_right"`, `"bottom_left"` or `"bottom_right"`. The `bottom` ones put the baseline at y. The words are one line, from 1 to 10,000 characters.

Since asobi 0.6.0 a text can have two more entries, both or neither: `["text", words, size, font, origin, x, y, weight, spacing]`. `weight` is how thick the letters are, from 1 to 1000 (400 is ordinary, 700 bold). `spacing` is added between the letters, in your units, and can be negative: write 400 or 0 for the one you do not need. A browser adds the spacing after every letter, the last one too, and the player does not take that back. To keep the words in place, add half of `spacing` to x for `"center"`, `"top"` and `"bottom"`, and all of it for the three origins on the right. Safari before 18.4 draws the words without the spacing.

### Fonts

A font is a list of 1 to 32 names, the first choice first: `["Menlo", "monospace"]`. Write names without quotes. They hold letters, digits, spaces, `_`, `-` and `.`, and nothing else. The player does not load fonts: the page or the computer must have them, so end with a general name such as `"sans-serif"`.

```json
{
  "fonts": [["Helvetica Neue", "sans-serif"]],
  "shapes": [["text", "Hello", 24, 0, "center", 0, 0]]
}
```

### Looks

A look says how to paint a shape: a fill, a line or both. The fill is painted first.

| Field | Value |
|---|---|
| `own` | `true`: a [photo](#photos)'s own colours. For an `image` only. Since 0.5.0 |
| `fill` | a colour |
| `fill_gradient` | a gradient |
| `fill_shift` | `true`: the colour of the nearest [`shift_color`](#motion) above |
| `stroke` | a colour |
| `stroke_gradient` | a gradient |
| `stroke_shift` | `true`, like `fill_shift` |
| `width` | the line's width, greater than 0. Required with a line, refused without one |

Use at most one `fill…` (or `own`) and one `stroke…`. Line ends and corners are round.

```json
{ "looks": [{ "fill": 0, "stroke": 1, "width": 3 }], "colors": [[255, 210, 60, 1], [30, 30, 60, 1]] }
```

### Photos

Since asobi 0.5.0. `images` lists the picture files a Reel shows, 1 to 16 of them, each as `{ "id": ..., "src": ..., "turn": ... }`. The shape `["image", 0, 60, 40]` is the first one, 60 wide and 40 high.

```json
{
  "images": [{ "id": "0123456789ab", "src": "assets/cat.jpg" }],
  "shapes": [["image", 0, 60, 40]],
  "looks": [{ "own": true, "stroke": 0, "width": 2 }]
}
```

With `"own": true` the photo keeps its colours. With a `fill…` instead, all that shows of it is painted in that colour or gradient, and what is see-through stays see-through: a black logo can be gold.

- `id` is 12 characters from `0` to `9` and `a` to `f`, another one for each file.
- `src` is one of these four and nothing else, because a Reel can come from a stranger:
  - `assets/` and a file name that ends in `.png`, `.jpg`, `.jpeg` or `.svg`
  - `user/` and the `id`
  - `/image/` and the `id`
  - a `data:image/…;base64,…` URI (`png`, `jpeg` or `svg+xml`)
- `turn` can be left out. It is one of EXIF's numbers for how the camera was held, from 2 to 8, and the player turns the photo by it. Browsers already turn a photo whose EXIF says so. So write `turn` only for a file without EXIF: asobi's Ruby takes it out of the file, with the place and the date in it. The width and height of the shape are those after the turn.

Until the file is there, nothing is drawn in its place. When a file cannot be read, its place stays empty, and the player says so once, in a small note and in the console. A click hits the whole rectangle.

To read a photo from anywhere else, write one of the first three and let your page choose the URL: `mount(element, { image: (src) => "/pictures/cat.jpg" })`. Take one on your own site, or a `blob:` or `data:` URL: browsers do not let a page record or change pictures of another site.

An SVG file is only a picture: nothing in it runs, and it loads no other files. It needs a `width` and a `height`. The player makes pixels of it once, as many as they say and at most 2,048 a side, so write large ones there (asobi's Ruby does).

## Nodes: the scene

A node is a list that starts with its kind. `scene` is one node, and nodes hold other nodes.

| Node | Meaning |
|---|---|
| `["draw", shape, look]` | one shape, with one look |
| `["group", [node, ...]]` | several nodes, the last on top. One node or more since 0.5.3, two or more before |
| `["move", x, y, node]` | the node, moved |
| `["place", [a, b, c, d, e, f], node]` | the node under a transform: x′ = a·x + c·y + e, y′ = b·x + d·y + f, as in Canvas and SVG |
| `["look", {...}, node]` | the node as one layer: see-through, with effects, or blended (below) |
| `["use", n]` | part `n` of `shared` |
| `["word", {...}, node, room]` | the node in [motion](#motion) |
| `["frames", part, every, delay, room]` | [an animation, frame by frame](#frames) |
| `["frames", part, every, delay, room, node]` | the same, with a picture for its holes |
| `["hole"]` | inside a frame only: draws the `frames` node's own node |
| `["react", {...}, node]` | the motion right below follows [a click, a key, a sound or a value](#reactions) |
| `["later", seconds, node]` | the node as it was this many seconds ago. Greater than 0. Trails are made of these |
| `["tiles", [node, ...]]` | two or more nodes whose light is added up in one layer. asobi uses it with `tile` for the slices of a kaleidoscope, so that no seam shows |

A group with one node is drawn as the node itself, except when it is faded: by an `alpha` around it, or by the word `fade` or `flash`. Then the group fades finished, as one layer. A node on its own fades before its `effects`, and keeps its `blend`. `["group", []]` is allowed only as the whole `scene`.

### Shared parts

A shared part can `use` only the parts before it in the table, so a loop cannot be written. A reaction inside a shared part is one reaction: a click on any copy moves them all.

### The `look` node

| Field | Value | When left out |
|---|---|---|
| `alpha` | greater than 0, less than 1 | 1 |
| `sheet` | `[gradient, x, y, width, height]`: paint this rectangle with the gradient, only where the node is. Make it cover the node | the node's own colours |
| `effects` | 1 to 4 effects, in order | none |
| `blend` | `"screen"`, `"multiply"`, `"overlay"`, `"lighten"`, `"darken"` or `"difference"` | drawn over what is below |
| `region` | `[x, y, width, height]`: the space the layer needs. **Required with `sheet` or `effects`, refused without them** | |

They apply in this order: the node, `sheet`, `alpha`, `effects`, `blend`. A fade around the `look` (another `alpha`, or the word `fade` or `flash`) counts with its own `alpha`, unless there is a `group` between them: a group is faded as a whole, after everything in it.

| Effect | Meaning |
|---|---|
| `["glow", spread]` | the node over a blur of itself |
| `["glow", spread, colour]` | the same, with the blur in one colour |
| `["blur", spread]` | the node blurred. `spread` is 0 or more |
| `["shadow", right, down, spread, colour]` | a blurred copy in one colour, below the node |
| `["clip", node]` | only what is inside the other node's shape |
| `["tile", node]` | the same as `clip`, for a slice inside `tiles` |

`spread` is the standard deviation of the blur, as in SVG's `stdDeviation` and CSS's `blur()`. It is measured in the node's own coordinates, so it grows when the node is scaled.

What falls outside `region` may be cut off. Give it the node's own space and about 3 × `spread` more on each side, and for a shadow the offset too.

```json
{
  "background": [10, 10, 20, 1],
  "scene": ["look", { "alpha": 0.9, "effects": [["glow", 4]], "region": [-34, -34, 68, 68] }, ["draw", 0, 0]]
}
```

## Time

The page has one clock, in seconds. It starts with the first player on the page and only goes forward (`p` pauses it).

Every motion has its own loop. At clock time `t`, a motion with `every` and `delay` is at

    phase = the fractional part of (t − delay) / every

so `phase` goes from 0 up to 1 and starts again. Motions with different `every` never have to line up, and nothing jumps however long it plays. `["later", s, node]` takes `s` from `t` for everything below it.

### Beats

Since asobi 0.6.0. A loop can be some beats long instead of some seconds, and the beats can follow music. `tempo` says how:

```json
{
  "tempo": { "bpm": 128, "osc": "/beat" },
  "scene": ["word", { "is": "pulse", "every": { "beats": 2 }, "peak": 1, "to": 1.6 }, ["draw", 0, 0], [-32, -32, 64, 64]],
  "values": { "osc": ["/beat"] }
}
```

- Write `{ "beats": n }` in the place of the seconds of `every`, in a word or a `frames` node. `n` is greater than 0. The `delay` and the `peak` of that motion are then numbers of beats too.
- `tempo.bpm` is beats a minute, greater than 0. A Reel with a motion in beats needs a `tempo`.
- With nothing to follow, `n` beats are `n × 60 / bpm` seconds, and the picture is the same as with those seconds written.

`tempo` can name one thing to follow, and one only:

| Field of `tempo` | Each of these is a beat |
|---|---|
| `"osc": "/beat"` | a message to this [OSC](#osc) address. It has to be in `values.osc` too |
| `"key": "t"` | a press of this key, to tap the tempo by hand |
| `"midi": "clock"` | 24 messages of MIDI Clock, from any [MIDI](#midi) input. It is not in `values.midi` |

A player that follows has two clocks. Motions in seconds stay on the page's clock. For a motion in beats, `t` is the place in the music, counted in beats: `phase = the fractional part of (t − delay) / every`, all three in beats. Every motion in beats reads the same place, so they stay together, and a picture opened later is where the others are. A `later` of `s` seconds takes `s × bpm / 60` beats from it.

How asobi's player finds that place:

- Until the first beat comes, it goes at `bpm`.
- The last 4 beats (24 messages of MIDI Clock) give the speed, from 20 to 400 beats a minute. A beat that is lost does not matter much.
- A whole number sent with an OSC message says which beat it is. `0 1 2 3 0 1 2 3` is fine: it goes on counting. After a gap, a number more than 15 lower is a new start. The same number every time counts as no number. A number far ahead means that the music moved: the picture goes there, and the speed stays. After a rest, it starts again at the number that comes.
- MIDI Clock says where the music is, too: Start is beat 0, Song Position goes to its place, and Continue goes on from where it was stopped. After Stop, the picture keeps moving. When two inputs send a clock, the first one is followed, and the other only after the first has been silent for a second.
- A difference of up to a beat is made good over one beat, so nothing jumps or goes back. More than that is put right at once (with MIDI Clock, more than a fifth of a beat).
- When the beats stop coming, it goes on at the last speed.
- While the picture is paused, its beat stands. When it goes on, it is where the music is by then.

A reaction rests when everything it moves is over, what is in seconds and what is in beats.

### Room

`word` and `frames` end with a `room`, `[x, y, width, height]`: a rectangle that holds the node at every moment of its loop, in the coordinates outside the motion. The player uses it to size layers and to find what a click hits. If it is too small, a moving picture inside a `look` can be cut off and clicks can miss. Too large is only slower.

A circle of radius 6 that sits 20 to the right and spins needs `[-26, -26, 52, 52]`.

## Motion

```json
{
  "scene": ["word", { "is": "spin", "every": 4 },
    ["move", 20, 0, ["draw", 0, 0]], [-40, -40, 80, 80]]
}
```

Fields of every word:

| Field | Required | Value | When left out |
|---|---|---|---|
| `is` | yes | the word | |
| `every` | yes | seconds for one loop, greater than 0, or [beats](#beats) | |
| `delay` | no | seconds, greater than 0. Beats, when `every` is in beats; `peak` too | 0 |
| `ease` | no | `"smooth"`, `"linear"`, `"snap"` or `"bounce"` | the word's own way, below |
| `peak` | no | for [a value](#values) only: the time in the loop that the value 1 stands for. Greater than 0, at most `every` | `every` |

The words. `s` is a swell, out and back once a loop: `s = (1 − cos(2π · phase)) / 2`.

| Word | Required | Optional | What it does |
|---|---|---|---|
| `spin` | | `clockwise` | turns `360 · phase` degrees around (0, 0). `"clockwise": false` turns the other way; `true` is refused, leave it out |
| `sway` | `by` | | turns `by · sin(2π · phase)` degrees |
| `pulse` | `to` | `height` | scales by `1 + (to − 1) · s`. `height` is the same for up and down only; without it both follow `to`. 0 or more |
| `orbit` | `radius` | | goes round a circle, clockwise from the top. It moves the node and does not turn it. 0 or more |
| `bounce` | `height` | | jumps up by `height · 4 · phase · (1 − phase)` |
| `drift` | `dx`, `dy` | | moves by `(dx · s, dy · s)` |
| `fade` | `to` | `from` | opacity goes from `from` (1 if left out) to `to` and back, with `s`. 0 to 1 |
| `flash` | `from`, `to` | | opacity jumps to `to` and falls back to `from` as `(1 − phase)²`. At phase 0 it is `from`. 0 to 1 |
| `shift_color` | `from`, `to` | `more` | changes the colour of every look below it with `fill_shift` or `stroke_shift` |

- `spin`, `sway`, `pulse` turn and scale around (0, 0). To turn around another point, put the word inside a `move` and move the node back.
- `ease` changes how the way is travelled. `"linear"` is even, `"smooth"` starts and ends slowly, `"snap"` does it all in the first quarter, `"bounce"` lands like a ball. Words that go out and back use it on each half. With an `ease`, `sway` starts at `−by` and goes to `by`.
- `shift_color` with `from` and `to` (numbers in `colors`) goes out and back. With `"more": [colour, ...]` it goes through all of them in turn and round again. Colours mix in Oklab, the short way round.
- For people who ask their system for less motion, `flash` is a quarter as strong.

A colour that changes:

```json
{
  "colors": [[40, 90, 255, 1], [255, 60, 150, 1]],
  "looks": [{ "fill_shift": true }],
  "scene": ["word", { "is": "shift_color", "every": 3, "from": 0, "to": 1 }, ["draw", 0, 0], [-20, -20, 40, 40]]
}
```

### Frames

Use frames for a motion that no word can say. `frames` is a table of parts, and a part has 1 to 3,600 frames.

`["frames", part, every, delay, room]` plays a part once every `every` seconds (or [beats](#beats)): at `phase` it shows frame `floor(phase × number of frames)`. Here `delay` is always written, and can be 0.

A part is written in one of two ways. The short way, since 0.5.0, writes each thing once, with the frames it is there for:

```json
{
  "tracks": ["1fy+[8[8[8", "2!V-!"],
  "shapes": [["circle", [0]], ["circle", 4]],
  "frames": [{ "n": 4, "items": [
    [0, 3, ["draw", 0, 0]],
    [1, 3, ["move", [1], 0, ["draw", 1, 0]]]
  ] }],
  "scene": ["frames", 0, 1, 0, [-12, -12, 24, 24]]
}
```

Four frames. The first circle's radius is 10, 10.5, 11 and 11.5. The second circle comes in the second frame, and its x is 0, 0.25 and 0.5.

| Field of a part | Required | Value |
|---|---|---|
| `n` | yes | the number of frames, 1 to 3,600 |
| `items` | yes | a list of items, `[first, last, node]`. It can be empty |
| `between` | no | `true`: a [value](#values) also shows what is between two frames |

- An item is there from frame `first` to frame `last`, both included. Frames count from 0, so `0 ≤ first ≤ last < n`.
- A frame draws the items that are there, in the order of the list, the last on top. With none there, it draws nothing.
- `[k]` in the place of a number means "the number of [track](#tracks) `k` now": its first number in the item's first frame, then the next one in each frame after it.

`[k]` can stand here:

| Where | In the place of |
|---|---|
| nodes of an item | the x and y of a `move`; the six numbers of a `place`; in a `look`, its `alpha`, the four numbers of its `sheet`, any number of its `effects` and of its `region` |
| `shapes` | any number: a radius, a size, a place, the width and height of a photo, the numbers of a path (not its commands) |
| `colors` | `r`, `g`, `b` and `a` |
| `gradients` | the numbers before the list of colours |
| `looks` | `width` |
| `shared` | the same as in the nodes of an item |

And nowhere else: not in the place of an entry's number in a table, not in the fields of a `word`, a `react`, a `later` or a `frames` node, not in a `room`, not in `scene` and not in whole frames.

**A track is exactly as long as the item it is in:** `last − first + 1` numbers. So are all the tracks in the colours, gradients, looks, shapes and shared parts that the item uses. An entry with tracks can be used by many items of that length, and by nothing else.

The numbers of a track keep the rules of their place. A radius is greater than 0 in every frame, an `alpha` never passes 1, and `r`, `g` and `b` are whole numbers.

The long way writes every frame whole. A part is then a list of frames, and a frame is a list of nodes, which can be empty. It means the same, and every release that plays version 1 reads it:

```json
{
  "frames": [[
    [["draw", 0, 0]],
    [["move", 10, 0, ["draw", 0, 0]]],
    [["move", 20, 0, ["draw", 0, 0]]]
  ]],
  "scene": ["frames", 0, 0.5, 0, [-20, -20, 60, 40]]
}
```

A `["hole"]` in a frame draws the node given at the end of the `frames` node. The picture is then written once, not in every frame, and its own motion keeps its own loop. Give a node exactly when the frames have holes.

```json
{
  "frames": [[
    [["hole"]],
    [["move", 0, -15, ["hole"]]]
  ]],
  "scene": ["frames", 0, 1, 0, [-20, -35, 40, 55], ["draw", 0, 0]]
}
```

A frame can use frames parts before its own. When a shared part uses frames part `k`, frames parts up to `k` can use only the shared parts before that one. Writing each part after the parts it uses is enough.

Reactions in a part are told apart by their order. In each frame the `react` nodes count from 0 as they are written, an outer one before those inside it and those in a `look` before those in its `effects`, and the same number in another frame is the same reaction: a click on it goes on from frame to frame. What it reacts to is read once, where the number is met first, so a reaction to something else needs another number: a `react` around a `draw` that nobody sees can keep a number that a frame has nothing for. In an item, a `react` keeps the number it has in the item's first frame for as long as the item is there.

### Tracks

A track is a list of numbers, one for each frame, written as a short string. Read it like this:

1. The first character is a digit from `0` to `5`. The digit modulo 3 is the *way*, 0, 1 or 2. With `0`, `1` and `2` the numbers are in thousandths; with `3`, `4` and `5` they are whole, for `r`, `g` and `b`.
2. After it come whole numbers, 0 or more. Each character is worth 0 to 89: take the characters from `!` (33) to `~` (126) in the order of ASCII, without `"`, `<`, `>` and `\`. So `!` is 0, `#` is 1 and `~` is 89.
3. A whole number is in base 45, its lowest digit first. A character worth 45 or more is a digit plus 45, and more digits follow. A character worth less than 45 is the last digit.
4. A whole number `n` stands for a difference `d`: `n / 2` when `n` is even, `−(n + 1) / 2` when it is odd. So 0, 1, 2, 3, 4 stand for 0, −1, 1, −2, 2.
5. The whole number after a space is not a difference. It says how many more times the last difference comes.
6. Each difference makes one `x`. In way 0, `x = d`. In way 1, `x = a + d`. In way 2, `x = 2a − b + d`. Here `a` is the `x` before this one and `b` the one before that, both 0 at the start. The number is `x / 1000`, or `x` when they are whole.

| Track | Numbers |
|---|---|
| `1fy+[8[8[8` | 10, 10.5, 11, 11.5 |
| `2!V-! '` | 0, 0.25, 0.5, 0.75, 1, 1.25, 1.5, 1.75 |
| `4a-! &` | 255, 255, 255, 255, 255, 255 |
| `0!#$` | 0, -0.001, 0.001 |

The same in JavaScript:

```js
function readTrack(text) {
  const digit = Number(text[0]), numbers = [];
  let i = 1, a = 0, b = 0, d = 0;
  const whole = () => {
    for (let n = 0, place = 1; ; place *= 45) {
      const c = text.charCodeAt(i++), v = c - 33 - (c > 34) - (c > 60) - (c > 62) - (c > 92);
      if (v < 45) return n + v * place;
      n += (v - 45) * place;
    }
  };
  while (i < text.length) {
    let times = 1;
    if (text[i] === " ") {
      i++;
      times = whole();
    } else {
      const n = whole();
      d = n % 2 ? -(n + 1) / 2 : n / 2;
    }
    for (; times > 0; times--) {
      const x = [d, a + d, 2 * a - b + d][digit % 3];
      numbers.push(digit < 3 ? x / 1000 : x);
      [a, b] = [x, a];
    }
  }
  return numbers;
}
```

This reads tracks that `AsobiCheck` has passed. It refuses a track with any other character, one cut short in the middle of a whole number, a space with no difference before it, and an `x` outside −2,147,483,648 to 2,147,483,647.

To write a track, take any way: it changes the length of the string and not the numbers. Way 1 without spaces is always right. Way 2 is shorter for smooth curves, and way 0 for numbers that jump about. Write no more characters than a number needs.

## Reactions

`["react", {...}, node]` takes the motion right below it off the page's clock. "Right below" is the first `word` or `frames` on each way down, through `group`, `move`, `place`, `look`, `later`, `use` and `tiles`. Motions inside that one stay on the page's clock, so a flower can keep turning while a click makes it swell. A `react` inside another takes care of its own part.

| `turn` | Required | Optional | What the motion does |
|---|---|---|---|
| `click` | | `toggle`, `sound`, `note`, `send` | plays once when someone clicks or touches the node |
| `hover` | | `once`, `sound`, `note`, `send` | loops while the pointer is over the node. With `once`, plays once each time the pointer comes over it |
| `key` | | `key`, `toggle`, `sound`, `note`, `send` | plays once when the key goes down. Without `key`, any key |
| `beat` | `from` | `sound`, `note`, `send` | plays once on each beat of `"mic"` or `"music"` |
| `osc` | `osc` | `sound`, `note`, `send` | plays once for each message to this [OSC](#osc) address. Since 0.4.1 |
| `midi` | `midi` | `toggle`, `sound`, `note`, `send` | plays once each time this pad, key or button is hit, over [MIDI](#midi). Since 0.6.0 |
| `value` | one source | see [Values](#values) | follows a value from 0 to 1 |

- Before and after it plays, the node rests as it is at time 0.
- A click hits what is drawn: the fill or the line of the topmost shape, or the box of a text or a photo. Being see-through does not matter.
- `key` is one character (`"a"`, `" "`) or a name from `KeyboardEvent.key` (`"Enter"`, `"ArrowUp"`). Capitals do not matter. `"space"` is the space bar.
- `"toggle": true` is a switch: on with one press, off with the next. On, the motion loops. Off, it finishes its loop and rests. A toggle on `key` needs its `key`, and the key must be in `values.toggles`, as must the name of a toggle on `midi`. `false` is refused, leave it out.
- `"once": true` is for `hover` only. The motion plays to its end when the pointer leaves, and starts again when the pointer comes back, also while it plays (but not within 0.06 s, so a bundle of thin lines plays once). The pointer has to be over the node as it is at rest, wherever its motion has brought it: a string that swings does not play itself. A fast pointer plays all it passes: the player looks at every pixel of its way, at up to 32 places a frame, so only a very fast pointer can miss a thin line. `false` is refused, leave it out. Since 0.5.0.
- `sound` is `"pop"`, `"kick"`, `"snare"`, `"hat"`, `"clap"` or `"bell"`. `note` is a MIDI number from 0 to 127. Use one or the other. Browsers allow sound and the microphone only after a first click or key.
- `send` is the place of a message in [`sends`](#sending), from 0. The message goes out at the moment the sound would play. Since 0.5.0.

```json
{
  "scene": ["react", { "turn": "click", "sound": "pop" },
    ["word", { "is": "pulse", "every": 0.6, "to": 1.6 }, ["draw", 0, 0], [-32, -32, 64, 64]]]
}
```

### Values

`"turn": "value"` puts the motion at a place in its loop: at value `v`, time `v × peak` (`peak` is `every` if left out). A frames part shows frame `round(v × (number of frames − 1))`.

A part with `"between": true` draws the items of that same frame, but with numbers in between: those of the frames on both sides of `v × (number of frames − 1)`, mixed in proportion. Before its first frame and after its last, an item stays at the numbers it has there. `between` does nothing to a part that the clock plays.

For a word that goes out and back, such as `pulse`, set `peak` to half of `every`. Then 1 is the far end, not back at the start.

Exactly one source:

| Source | Value | Goes with |
|---|---|---|
| `from` | `"mouse_x"` or `"mouse_y"`: the pointer, from the left or top edge of `view` to the other. `"mic"` or `"music"`: how loud it is | for sound, `what` or `band` |
| `slider` | the slider of this name, from 0, or from its place in `starts`. The player draws it | |
| `key` | 1 when the key goes down, back to 0 in half a second | `toggle`: 0 and 1 in turn, gliding for half a second |
| `beat` | `"mic"` or `"music"`: 1 on each beat, back to 0 in half a second | |
| `osc` | the last number sent to this [OSC](#osc) address. Since 0.4.1 | `lo` and `hi`, or `hit` |
| `midi` | a knob, or how hard a key is held, over [MIDI](#midi). Since 0.6.0 | `hit`, and with it `toggle` |
| any of these | | `curve` |

- `what` listens to one side of the sound: `"low"`, `"mid"`, `"high"` or `"pitch"`.
- `band` listens to one of `values.bands` narrow bands, counted from 0, the lowest first.
- `curve` reads the value along a line: 2 to 61 numbers from 0 to 1, evenly spaced. The first is for the value 0 and the last for 1; between two of them the line is straight. `[1, 0]` turns the value around, and with `[0, 0.5]` it goes half the way. A player does no sums, so asobi's Ruby writes `by(low * 0.5)` like this. Since 0.5.0.

**Whatever the reactions use must be declared in `values`, and nothing else.** What [`screen`](#screen-effects) and [`sends`](#sending) use counts too. The player makes its sliders from this list.

| Field of `values` | Value |
|---|---|
| `sliders` | the names of all sliders in use, in the order to show them. 1 to 16 |
| `starts` | where each of these sliders starts, from 0 to 1, in the same order: one number for each. Only with `sliders`; leave it out when all start at 0. A slider follows it until someone moves it. Since 0.5.0 |
| `toggles` | the keys and the [MIDI](#midi) names of all switches in use. 1 to 16 |
| `bands` | how many bands the sound is split into, 1 to 64. Exactly when a `band` is in use |
| `osc` | the OSC addresses in use, that of [`tempo`](#beats) too. 1 to 16. Since 0.4.1 |
| `midi` | the [MIDI](#midi) names in use. 1 to 32. Since 0.6.0 |

A slider's name starts with a letter, then has letters, digits, spaces, `_` and `-`, up to 32 characters. Letters of any language will do.

```json
{
  "scene": ["react", { "turn": "value", "slider": "size" },
    ["word", { "is": "pulse", "every": 1, "peak": 0.5, "to": 2 }, ["draw", 0, 0], [-40, -40, 80, 80]]],
  "values": { "sliders": ["size"] }
}
```

The same slider, half way when the picture opens:

```json
{
  "scene": ["react", { "turn": "value", "slider": "size" },
    ["word", { "is": "pulse", "every": 1, "peak": 0.5, "to": 2 }, ["draw", 0, 0], [-40, -40, 80, 80]]],
  "values": { "sliders": ["size"], "starts": [0.5] }
}
```

The other way round, big at the left end and small at the right:

```json
{
  "scene": ["react", { "turn": "value", "slider": "size", "curve": [1, 0] },
    ["word", { "is": "pulse", "every": 1, "peak": 0.5, "to": 2 }, ["draw", 0, 0], [-40, -40, 80, 80]]],
  "values": { "sliders": ["size"] }
}
```

## OSC

Since asobi 0.4.1. A Reel says which addresses it listens to, in `values.osc`. An address starts with `/` and goes on with letters, digits, `_`, `.`, `-` and `/`, up to 64 characters in all. Only the same address matches; there are no patterns.

| Reaction | What it does |
|---|---|
| `{ "turn": "osc", "osc": "/kick" }` | plays the motion once for each message |
| `{ "turn": "value", "osc": "/bass" }` | follows the number sent, held between 0 and 1. It is 0 until one comes |
| `{ "turn": "value", "osc": "/note", "lo": 0, "hi": 127 }` | turns `lo` to `hi` into 0 to 1. Both or neither, and not the same number. `lo` can be the larger one |
| `{ "turn": "value", "osc": "/kick", "hit": true }` | 1 at each message, back to 0 in half a second. Not together with `lo` and `hi` |

```json
{
  "scene": ["react", { "turn": "value", "osc": "/note", "lo": 0, "hi": 127 },
    ["word", { "is": "drift", "every": 2, "peak": 1, "dx": 0, "dy": -30 }, ["draw", 0, 0], [-20, -50, 40, 70]]],
  "values": { "osc": ["/note"] }
}
```

A browser cannot receive OSC. asobi's live view (`asobi sketch.rb`) receives it and hands it to the page. If you host the player yourself, your page has to hand it over, today with `player.osc({ a: "/note", v: 64 })`, or without `v` for a message with no number. For [beats](#beats), `t` can say when the message came, in seconds since 1970: `player.osc({ a: "/beat", t: 1798600000.123 })`. This call is [not covered](#what-you-can-depend-on) yet.

### Sending

Since asobi 0.5.0. `sends` lists the messages a picture sends, 1 to 16 of them. Each is a list: an address, then 0 to 8 values, each written as the fields of a `value` reaction, without a `curve`.

| Message | When it goes out |
|---|---|
| a reaction has its place as `send` | each time the reaction happens, with its values as they are at that moment |
| no reaction does, and it has values | when its values change |
| no reaction does, and it has no values | at the starts of a loop. asobi's Ruby keeps the times, so the player only shows the address |

```json
{
  "scene": ["react", { "turn": "click", "send": 0 },
    ["word", { "is": "pulse", "every": 0.6, "to": 1.6 }, ["draw", 0, 0], [-32, -32, 64, 64]]],
  "sends": [["/note", { "turn": "value", "from": "mouse_x" }], ["/cutoff", { "turn": "value", "slider": "cutoff" }]],
  "values": { "sliders": ["cutoff"] }
}
```

A browser cannot send OSC either. In asobi's live view the page tells Ruby the place in `sends` and the values, each from 0 to 1, and Ruby sends the message. The rest is not in the Reel: the numbers and texts that go with it, the sums done with the values, and where it goes. Everywhere else the picture plays as it is and nothing is sent.

## MIDI

Since asobi 0.6.0. A picture can follow the knobs, pads and keys of a MIDI controller. The browser listens to it (Web MIDI), so this works wherever the player runs, also in a saved page. A Reel names what it follows, in `values.midi`:

| Name | What it is |
|---|---|
| `"cc:21"` | the knob, fader or button that sends control change 21. 0 to 127 |
| `"note:36"` | the pad or key 36. 0 to 127 |
| `"note:*"` | any pad or key |
| `"pitch"` | how high the last key was |

A name hears every channel. To hear one of the 16, put it at the end: `"cc:21@2"`, `"note:*@10"`. Numbers are written without zeros in front.

| Reaction | What it does |
|---|---|
| `{ "turn": "midi", "midi": "note:36" }` | plays the motion once for each hit |
| `{ "turn": "value", "midi": "cc:21" }` | follows the knob: 0 to 127 becomes 0 to 1. It is 0 until someone turns it |
| `{ "turn": "value", "midi": "note:36" }` | how hard the key is held, and 0 when it is let go |
| `{ "turn": "value", "midi": "pitch" }` | the number of the last key: 0 to 127 becomes 0 to 1 |
| `{ "turn": "value", "midi": "note:36", "hit": true }` | 1 at each hit, back to 0 in half a second. With `toggle`, 0 and 1 in turn, as with a `key` |

A hit is a key going down. For a `cc:` name, it is the number going up past the middle, from 63 or less to 64 or more. `pitch` has no hits, and `note:*` has nothing but hits: without `hit`, it is refused in a `value`.

```json
{
  "scene": ["group", [
    ["react", { "turn": "midi", "midi": "note:36", "sound": "kick" },
      ["word", { "is": "pulse", "every": 0.6, "to": 1.6 }, ["draw", 0, 0], [-32, -32, 64, 64]]],
    ["react", { "turn": "value", "midi": "cc:21" },
      ["word", { "is": "drift", "every": 2, "peak": 1, "dx": 30, "dy": 0 }, ["draw", 0, 0], [-20, -20, 70, 40]]]]],
  "values": { "midi": ["note:36", "cc:21"] }
}
```

asobi's player asks the browser for MIDI only when a Reel uses it, and never for SysEx. Where the page is allowed already, it connects by itself. Otherwise it says "click to connect MIDI", and asks at the first click or key. It hears every input that is plugged in, now or later. When one is unplugged, its keys are let go, and its knobs keep their last value. The page has to be on `https`, on `127.0.0.1` or `localhost`, or a file on the computer (not in Firefox), and Safari has no Web MIDI. Firefox lists only the devices that were there when it started. Where MIDI cannot be used, the picture plays on, its MIDI values stay 0, and the player says why, once. The key `L` shows the reason too, the names in use with their values, and the last knob, pad or key that was touched.

## Screen effects, grain and song

### Screen effects

`screen` changes the whole picture, background and all. It needs `screen.js` and WebGL; without them the picture is drawn without effects.

| Field | Effect |
|---|---|
| `feedback` | the last screen, a little bigger and turned, below the new one |
| `pixelated` | large square pixels |
| `glitch` | strips slide sideways and colours tear |
| `chromatic` | red and blue drift apart towards the edges |
| `crt` | an old TV: curved glass and scan lines |

Each is a strength from 0 to 1, or the fields of a `value` reaction (its `curve` too). They always apply in the order of this table. At least one is needed.

```json
{
  "screen": { "crt": 0.5, "glitch": { "turn": "value", "slider": "glitch" } },
  "values": { "sliders": ["glitch"] }
}
```

### Song

`{ "id": ..., "src": ..., "volume": ... }` plays in a loop after the first click or key. `volume` is 0 to 1, and 1 when left out. `"music"` in a reaction means this song and the player's own sounds.

- `id` is 12 characters from `0` to `9` and `a` to `f`. The same `id` in the next Reel lets the song go on without a break.
- `src` is one of these four and nothing else, because a Reel can come from a stranger:
  - `assets/` and a file name
  - `user/` and the `id`
  - `/song/` and the `id`
  - a `data:audio/…;base64,…` URI (`mpeg`, `wav`, `mp4`, `aac`, `ogg`, `flac` or `webm`)

To play a song from anywhere else, write one of the first three and let your page choose the URL: `mount(element, { song: (src) => "https://example.com/my.mp3" })`.

```json
{ "song": { "id": "0123456789ab", "src": "assets/beat.mp3", "volume": 0.8 } }
```

## Limits

A Reel past any of these is refused. The names are the constants of `AsobiCheck`.

| Limit | At most | Counted as |
|---|---|---|
| `MAX_NODES` | 200,000 | nodes drawn in one frame. A shared part counts each time it is used; a frames part counts as its largest frame |
| `MAX_DEPTH` | 1,000 | nodes inside nodes |
| `MAX_WORK` | 20,000,000 | numbers of paths and characters of texts drawn in one frame, every copy counted |
| `MAX_CHARS` | 20,000,000 | about the length of the JSON. The `src` of the song and of the photos is not counted here |
| `MAX_TEXT` | 10,000 | characters in one text |
| `MAX_FONT` | 100 | characters in one font name |
| `MAX_NAMES` | 32 | names in one font |
| `MAX_FRAMES` | 3,600 | frames in one frames part |
| `MAX_ALL_FRAMES` | 7,200 | frames in all parts together |
| `MAX_TRACKED` | 8,000,000 | numbers in all tracks together. Counted before they are read |
| `MAX_BANDS` | 64 | bands |
| `MAX_SONG` | 28,000,000 | characters of `song.src` |
| `MAX_IMAGE` | 14,000,000 | characters of one photo's `src` |

Characters are counted as JavaScript counts them (`"…".length`), so most emoji are 2.

These are safety limits, not a promise of speed. Large see-through layers, blurs and thousands of letters slow a picture down long before 200,000 nodes.

## When a Reel is refused

`AsobiCheck.reel(value)` throws an `AsobiCheckError`. The player shows a short note at the bottom of the picture and writes the error to the console. Nothing is repaired or skipped: a Reel passes whole or not at all.

While you develop, call `AsobiCheck.reel` yourself. `check.js` also loads in Node:

```js
const { reel } = require("./check.js");
reel(JSON.parse(text)); // a copy, or an error that says why
```

The messages are short and do not say where. When a big Reel is refused, try its parts one at a time. In this table, each example goes over the smallest Reel.

| Message (after `Canvas reel: `) | An example | What to do |
|---|---|---|
| `no view in the reel` | leave out `view` | write all 14 required fields |
| `an unknown field in the reel` | `{ "title": "My picture" }` | take the field out, or use a newer `check.js` |
| `bad v` | `{ "v": 2 }` | `v`, `asobi`, `fps`, `error`, `controls` and `pending` each have one allowed value |
| `bad list` | `{ "colors": ["red"] }` | a list was expected, of a certain length. Colours are `[r, g, b, a]` |
| `bad value (a)` | `{ "colors": [[220, 20, 60, 255]] }` | the letter is the kind of value, see below. Here: alpha is 0 to 1 |
| `bad draw` | `{ "scene": ["draw", 1, 0] }` | the shape or the look is not in its table, or a look with `own` is on a shape that is no photo |
| `bad node` | `{ "scene": ["rotate", 45, ["draw", 0, 0]] }` | no such node |
| `bad group` | `{ "scene": ["move", 5, 0, ["group", []]] }` | a group has one node or more (two or more before 0.5.3) |
| `bad look` | `{ "looks": [{ "stroke": 0 }] }` | a line needs a `width`, and a `width` needs a line |
| `bad look node` | `{ "scene": ["look", { "effects": [["blur", 2]] }, ["draw", 0, 0]] }` | `effects` and `sheet` need a `region` |
| `a look node is empty` | `{ "scene": ["look", {}, ["draw", 0, 0]] }` | write the node without the `look` |
| `bad use` | `{ "shared": [["use", 0]] }` | a shared part uses only the parts before it |
| `bad word` | `{ "scene": ["word", { "is": "wobble", "every": 1 }, ["draw", 0, 0], [-20, -20, 40, 40]] }` | no such word, or `peak` is more than `every` |
| `bad beats` | `{ "scene": ["word", { "is": "spin", "every": { "beats": 4 } }, ["draw", 0, 0], [-20, -20, 40, 40]] }` | beats are greater than 0, and need a `tempo` |
| `bad tempo` | `{ "tempo": { "bpm": 120, "osc": "/beat", "key": "t" } }` | a `bpm`, and one thing to follow at most |
| `no to in a word` | `{ "scene": ["word", { "is": "pulse", "every": 1 }, ["draw", 0, 0], [-20, -20, 40, 40]] }` | give the word its required fields |
| `a shift look outside shift_color` | `{ "looks": [{ "fill_shift": true }] }` | put the shape inside a `shift_color` |
| `bad frames` | `{ "frames": [] }` | leave `frames` out when there are none |
| `bad item` | `{ "frames": [{ "n": 2, "items": [[0, 2, ["draw", 0, 0]]] }] }` | the first and last frame count from 0, so the last is less than `n` |
| `a track out of place` | `{ "tracks": ["1!!"], "scene": ["move", [0], 0, ["draw", 0, 0]] }` | tracks go in items, each exactly as long as its item |
| `bad frames node` | `{ "frames": [[[["hole"]]]], "scene": ["frames", 0, 1, 0, [0, 0, 9, 9]] }` | the part is not in the table, or a node is given without holes, or the other way round |
| `bad hole` | `{ "scene": ["hole"] }` | holes go inside frames |
| `bad react` | `{ "scene": ["react", { "turn": "value" }, ["draw", 0, 0]] }` | a value has exactly one source, and a `curve` 2 to 61 numbers. `sound` and `note`, or `what` and `band`, do not go together. A [MIDI](#midi) name is a value, a hit or both |
| `an unknown field in a react` | `{ "scene": ["react", { "turn": "hover", "key": "a" }, ["draw", 0, 0]] }` | that `turn` does not take the field, or `check.js` is older than the field |
| `bad values` | `{ "scene": ["react", { "turn": "value", "slider": "size" }, ["draw", 0, 0]] }` | declare what the reactions use in `values`, and only that |
| `bad starts` | `{ "values": { "starts": [0.5] } }` | `starts` has one number for each of the `sliders` |
| `bad screen` | `{ "screen": { "crt": { "turn": "click" } } }` | a strength is 0 to 1 or a `value` |
| `bad sends` | `{ "sends": ["/note"] }` | 1 to 16 lists, each an address and up to 8 `value`s |
| `bad song` | `{ "song": { "id": "0123456789ab", "src": "https://example.com/a.mp3" } }` | see [Song](#song) |
| `bad image` | `{ "images": [{ "id": "0123456789ab", "src": "https://example.com/cat.jpg" }] }` | see [Photos](#photos) |
| `bad images` | `{ "images": [] }` | 1 to 16 photos. Leave `images` out when there are none |
| `an error reel` | `{ "error": "oops" }` | `error` is `null` in a picture |

The letter in `bad value (…)`:

| Letter | The value should be |
|---|---|
| `n` | a finite number |
| `p` | a number greater than 0 |
| `z` | a number, 0 or more |
| `a` | a number from 0 to 1 |
| `A` | a number between 0 and 1, neither of the two |
| `b` | a whole number from 0 to 255 (red, green or blue) |
| `l` | a number of seconds greater than 0 (`later`) |
| `c` | a colour: its place in `colors` |
| `g` | a gradient: its place in `gradients` |
| `f` | a font: its place in `fonts` |
| `s` | a photo: its place in `images` |
| `O` | a text's origin |
| `_` | a text's weight: from 1 to 1000 |
| `R` | `"nonzero"` or `"evenodd"` |
| `B` | a blend |
| `W` | words, 1 to 10,000 characters |
| `m` | a font's name, without quotes |
| `Z` | a string or `null` (`code`) |
| `I` | the `id` of a song or a photo |
| `Y` | the `src` of a song or a photo |
| `+` | a photo's `turn`, 2 to 8 |
| `t` | `true`, or the field left out |
| `x` | `false`, or the field left out (`clockwise`) |
| `k` | a key |
| `o` | the name of a sound |
| `e` | `"mic"` or `"music"` |
| `u` | `"mouse_x"`, `"mouse_y"`, `"mic"` or `"music"` |
| `h` | `"low"`, `"mid"`, `"high"` or `"pitch"` |
| `d` | a band: less than `values.bands` |
| `q` | a MIDI note, 0 to 127 |
| `j` | a number of bands, 1 to 64 |
| `r` | a slider's name |
| `v` | an ease |
| `&` | a message: its place in `sends` |
| `/` | an OSC address |
| `~` | a [MIDI](#midi) name |
| `#` | a [track](#tracks) |

## What you can depend on

**While `v` is 1, the format only grows.**

Version 1 may end before asobi 1.0: a release can move to `"v": 2` and stop playing version 1. The changelog will say so. The files you copied go on playing your Reels, so nothing breaks until you update them.

Covered:

- As long as asobi plays version 1, a Reel that passes `AsobiCheck.reel` in one release passes in the later ones, and means the same.
- New fields, nodes and names may be added. None is taken away, renamed or given another meaning, and limits only go up. A change that cannot keep to this gets `"v": 2`.
- In the player, `AsobiPlayer.mount` with the options on this page, `player.update` and `player.destroy`.

There is one exception. If something in a Reel turns out to harm the people who open it, a later release may refuse it. The changelog will say so.

Not covered:

- **A new Reel in an old player.** `v` stays 1 when something is added, so `v` does not tell you whether a player knows a field. An older `check.js` refuses what it does not know. The [changes](#changes) say what came when.
- The words of the error messages, and the letters.
- The exact pixels. Drawing gets faster and bugs get fixed, and fonts and blurs differ between browsers.
- Everything else in the files: the other calls of the player (`osc`, `lost`, `hands`, `lead`, `follow`, `hold`, `takes`, `state`), all of `AsobiPaint` and `AsobiScreen`, and anything called `_internals`. Projects do use some of these. They work in the release you copied; look again before you update.

So keep `check.js`, `paint.js`, `player.js` and `screen.js` together from one release, and update them together. Write only the fields you need, and your Reels play in more places.

asobi's Ruby writes Reels too, but how it writes them is not covered: which shapes share a table, which motions become frames, how numbers are rounded. The same sketch can give a different Reel in the next release.

## Changes

| Release | What was added |
|---|---|
| 0.4.0 | the first Canvas Reel |
| 0.4.1 | OSC: `"turn": "osc"`; the `osc` source of a `value`, with `lo`, `hi` and `hit`; `values.osc` |
| 0.5.0 | frames parts written as `items`, with `between`; `tracks`, and `[k]` in the place of a number; sending OSC: `sends`, and `send` in a reaction; `once` in a `hover`; `curve` in a `value`; `values.starts`; photos: `images`, the shape `image`, `own` in a look, and the player's option `image` |
| 0.5.3 | a `group` with one node |
| 0.6.0 | beats: `tempo`, and `{ "beats": n }` as the `every` of a word or a `frames` node; MIDI: `"turn": "midi"`; the `midi` source of a `value`, with `hit` and `toggle`; `values.midi`; the `weight` and `spacing` of a `text` |

The other kind of Reel, a list of SVG frames without `"asobi": "canvas"`, is what asobi 0.3 and earlier write, and what `renderer: :svg` still does. This page is not about it.
