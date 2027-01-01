# Player manual test

Open `test/web/fixture.html` directly in a browser (`file://` works; no server needed).

It mounts `lib/asobi/web/player.js` full-window and plays a hand-written 60-frame, 30 fps Reel
(a rotating ring of circles). Three buttons at the bottom left drive the checks.

What to look for:

- Idle: only the picture, centred, filling the window. No controls visible.
- Move the mouse: "record" and "code" appear top-right and fade after about 2.5 s. The picture does not move.
- Press `c` (or click "code"): a semi-transparent code overlay appears; press again to hide it.
- "swap reel": the ring changes (6 -> 3 circles) but the rotation continues from the same moment (no jump back to frame 0).
- "send error": a red panel appears at the bottom; the previous picture keeps animating behind it.
  Line breaks in the message are preserved.
- "clear error": the panel disappears.
- "send preview": the ring stops on its first frame (a motion's quick preview, `"pending": true`).
  After about half a second a small grey dot fades in and breathes at the top left. Three seconds
  later the whole reel arrives: the ring turns again and the dot is gone. While the dot shows,
  pressing `r` does not record; a note says to try again in a moment.
  "send error" while the dot shows also removes it.
- Press `r` (or click "record"): a red dot shows top-left. Press `r` again: `asobi.mp4` or `asobi.webm` downloads.
  Check that it plays and shows the animation on the background colour.

- "reactions" (or `?react=1`): a Reel with every kind of reacting part. Check each one:
  - Click (or tap) one red dot: only that dot swells once, then rests. Click it again while it
    plays: it starts over. The dot in the middle of the square is a copy too (a part inside a part).
  - Hover the blue square: it turns while the pointer is on it and stops (back to its first
    picture) when the pointer leaves. Hovering the middle dot keeps the square turning.
  - Press `a`: the small gold bar top left flashes once. Holding `a` does not repeat it. Other
    keys do nothing (`c`, `r` and `f` still work as shortcuts).
  - Move the pointer: the green marker on the top edge follows left..right, the one on the right
    edge follows top..bottom. Make the window much wider than tall: the markers reach their ends
    at the edges of the picture, not of the window.
  - A small "click to listen" hint shows at the bottom. Click the picture and allow the
    microphone: the hint goes away; the four bars (vol, low, high, pitch) follow the sound and the
    big pink ring flashes on each beat (play music with a clear kick). Silence: every bar goes
    fully down. Refuse the microphone instead (or block it in the site settings and reload): a
    short note says so once, then the bars stay down.
  - Without a microphone: tick "pretend sound" in the panel top left and move the sliders; "beat"
    sends one beat. The line at the end of the panel shows what the player hears now.
  - Press `f`: the player goes full screen; `f` or Esc leaves.
  - `?react=1&controls=0` (a Reel with `"controls": false`): moving the mouse shows no buttons.
  - Press `r`, play with the dots and the square, press `r` again: the video shows the reactions.
  - "swap reel" while listening: the microphone stays on, the clock goes on.

- "sound" (or `?sound=1`): asobi's own sound. A song (a 120 BPM loop made in the page, as a data URI)
  and parts that sound. Use speakers or headphones:
  - "click for sound" shows at the bottom. Click anywhere: the loop starts and the hint goes away.
  - Each of the 8 dots in the ring makes one of the six sounds when clicked (pop, kick, snare, hat,
    clap, bell, then pop and bell again); the 8 small squares in the middle play c4 d4 e4 f4 g4 a4 b4 c5.
    One click is one sound.
  - The big ring flashes on each kick of the song with a soft hat. It must not trigger itself: the
    hats follow the song's kicks and stop when the song stops ("sound, no song").
  - `s` plays a kick and flashes the gold bar. The two bars (vol, low) follow the song.
  - `m`: "muted" shows; the speakers go silent while the bars and the ring go on. `m` again: "sound on".
  - `r` while the loop plays (muted or not): the video has the sound.
  - "swap reel" (or "reactions") stops the song; "sound" again starts it from its start.

Query strings for forcing states (used for headless screenshots):
`?code=1`, `?error=1`, `?swap=1`, `?dark=1`, `?notools=1`, `?pending=1` (sends a preview and keeps it),
`?react=1` (the reactions reel), `&controls=0` (that reel with `"controls": false`), `?sound=1` (the sound reel).

# Player checks without a browser

`player-check.js` loads `lib/asobi/web/player.js` in plain Node and checks the parts that need no
page (through `AsobiPlayer._internals`, a test hook): markers replaced by numbered copies (also
nested, out-of-range frames, a cycle), copies stopping at 200,000 elements or 20,000,000
characters (bombs drawn only that far, the same edges as the playground's checker), value ->
frame, a one-time play, the beat detector on made-up
onset series (120 BPM kicks give 20 beats in 10 s, hats and wobbles give none, never closer than
0.2 s), and the sound levels (silence and a quiet room are exactly 0, fast attack and slower
release, pitch of a sweep rises from near 0 to near 1). With a second argument (the same
`nested.json` as `safe-reel-check.js`), every copy of those Reels must be drawn. With a third
(`{ name: { reels, on } }`), it shows Canvas reels one after another, as saves do in the live view,
and says how far each reaction is in each: one switched on goes on in the next Reel wherever it is
there.

    node test/web/player-check.js lib/asobi/web/player.js [nested.json] [kept.json]

Its `beat` answers (`test/beat_clock_test.rb`) are the clock of a beat from outside: made-up hits,
late by a few ms, lost, doubled or changing tempo, and how far the line drawn through them is from
the beat, that it does not go back, and what a hand and a stage page pass between them.

It also checks the plain parts of asobi's own sound: which parts sound (the six names and notes;
never a value part, never an unknown name) and which song a Reel plays (volume absent means 1).

`pending-check.js` mounts the player on a tiny pretend page (no browser) and feeds it Reels as the
live view does while a motion is being made (`test/live_test.rb` runs it): a first look
(`"pending": true`) shows at once over nothing or over another first look; over a whole Reel it is
held back, so the motion, its reacting parts and its song go on and only the wait dot lights, until
the whole Reel swaps in; an error puts the dot out and keeps the picture moving; a first look after
an error takes the error away. It also checks what the live view's pages use: `sound: false` (no
song, no microphone, no audio context, no hint), `code: false` (`c` does nothing), `takes(key)`,
`hold(markup)`, and that a click a moment after the frame's clock still plays its part. Its last part
(`test/hovered_test.rb`) is `when_hovered`, frame by frame: strokes, thin lines, fingers, a pause, a
new Reel, another window; and the copies of an SVG Reel, which the same code hovers. After that come
photos: read where the page's `image:` says, and drawn when they come, also paused or being recorded;
and one that cannot be read, which the player says once in its small note, never without buttons or on a
stage (`test/notice_test.rb`; `player-check.js` does the same with songs that cannot be played).

    node test/web/pending-check.js lib/asobi/web/player.js

`stage-check.mjs` (run by `test/site_test.rb`) loads the stage window's modules from a built site,
where the live view's shared ones (`code.js` and the rest, from `lib/asobi/web`) sit beside them.
Among other things, parts at rest (`restFrame`) stop where the player's copies stop, and every copy
of the nested Reels in `frames.json` is drawn:

    node test/web/stage-check.mjs _site/assets/VERSION/stage/svgframe.js frames.json

With `--saved` (run by `test/live_test.rb`), it opens a page that `save("x.html")` wrote, from the disk,
in headless Chrome: the page's sliders show once the mouse moves, and moving one (set, or clicked on
its track) drives the part it turns; the area in the given colour shows how far the part moved:

    node test/web/stage-check.mjs --saved rehearsal.html 255,105,180

`send-check.mjs` (run by `test/live_send_test.rb`) opens the page of a live view that is running, in
headless Chrome, and does there what the test tells it on standard input (a click, a key, some
JavaScript, leaving), while the test hears the OSC that the live view then sends. `test/notice_test.rb`
opens a photo and a song there that Chrome cannot read:

    node test/web/send-check.mjs http://127.0.0.1:4567/

`write-check.mjs` (run by `test/live_write_page_test.rb`) does the same for writing over the picture
(`lib/asobi/web/write.js`): it opens the page with the key behind the `#` (`ASOBI_BROWSER=0 asobi
FILE.rb` says that address), and presses keys, moves the mouse, enters Japanese as an input method
does, and goes full screen, as the lines on its standard input say. Its head lists them.

    node test/web/write-check.mjs "http://127.0.0.1:4567/#KEY"

`test/midi_page_test.rb` drives the same script to play from a MIDI controller (`by(:midi, ...)`,
`on_midi`, `bpm on_midi(:clock)`): in the live view, in its stage window and in a page that `save`
wrote. The controller is a stand-in put into the page (`navigator.requestMIDIAccess` answers with it),
so none has to be plugged in; everything after it is the real page, down to the pixels.
`test/midi_player_test.rb` tests the player's side of it without a browser (refusals, unplugging, two
clocks, stopping and starting again), and `test/settings_test.rb` the playground and a shared link.

`hovered-check.mjs` (run by `test/hovered_test.rb`) strokes five bars of `when_hovered` in such a page,
with the mouse and with a finger, and says what played there and in its stage window, and when:

    node test/web/hovered-check.mjs http://127.0.0.1:4567/

`photos-pixels.mjs` (run by `test/live_test.rb`) looks for the photo of a sketch in such a page, its side
view and its stage window, in a page of another address, where it must not show, and in a saved page
opened with the network cut:

    node test/web/photos-pixels.mjs http://127.0.0.1:4567/ PHOTO_ID SONG_ID saved.html

Headless example:

    "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless --disable-gpu \
      --window-size=800,600 --virtual-time-budget=3000 --screenshot=out.png \
      "file://$PWD/test/web/fixture.html?error=1&notools=1"

# Sound checks in headless Chrome

`sound-check.mjs` runs the player in headless Chrome (Node 24, no packages; Chrome at the usual macOS
place or `CHROME=/path`). It serves a page, the player and test songs (made in the script; the song
URL answers `Range` like the live server), and sends real clicks and key presses over the DevTools
protocol, so the browser's "sound only after a click" rule is the real one. `rake test` does not
run it (it needs Chrome and takes about a minute).

    node test/web/sound-check.mjs lib/asobi/web/player.js
    node test/web/sound-check.mjs lib/asobi/web/player.js --slow   # +70 s: the context is kept, then closed

It prints the measurements as JSON, then one `ok` / `FAIL` line per expectation, and exits 1 on a
failure. What it checks: a Reel without sound makes no audio context and records video only, with
the same file type as before; a song (data URI and URL) waits for a click ("click for sound"),
loops, and the "music" analysis beats twice a second on a 120 BPM loop; update() with the same song
id goes on (also after a preview and through an error Reel), another id switches, no song stops it,
two players share one song; one sound per click on one of 12 copies, per key press on 12 copies
(none on auto-repeat), per hover entry (not per loop), per beat, one each for nested click parts;
20 at once start but at most 16 sound; `on_beat(:music).sounding(:kick)` does not trigger itself;
each of the six sounds and a note rendered offline (peak, length, frequencies; a4 at 440 Hz),
16 at once under full scale; mute silences the speakers (measured after the mute gain) while the
analysis goes on, and says so; a part asking for `m` takes the key; a recording has the sound (also
while muted); refusing the microphone keeps asobi's sound; no errors in the console.
Temporary files (the Chrome profile) go in `TMPDIR` and are removed at the end.

# Playground checks without a browser

`rake test` runs small Node scripts here (they are skipped when `node` is not installed):

- `worker-check.js` runs `ruby-worker.js` with a pretend Ruby engine: a motion's whole Reel is made
  in slices with `{ id, working: true }` between them; a newer request stops the build (`skipped`);
  a failing engine answers `{ id, fatal }`. With `v` in the address hash the worker asks for its two
  own scripts with `?v=<v>` (not the CDN file); a `v` that is not hex is ignored. A song or a photo is
  offered before the run sent after it; reading a photo is answered with its copy.
- `reach-check.mjs` (run by `test/playground_test.rb`) is what somebody else's sketch can do: in headless
  Chrome, with the site's own headers and the real `ruby-worker.js`, a pretend engine tries the stage
  window's channel, the network, databases and more workers. All of it has to be stopped.

      node test/web/reach-check.mjs _site

- `sonic-pi-check.js` (run by `test/site_test.rb`) plays the pads and the beat of the Sonic Pi page
  (`site/assets/sonic-pi.js`) with a pretend page, clock and sound: when each drum is heard and seen,
  also where the sound starts late, never starts or goes away.
- `beside-check.mjs` opens the playground in headless Chrome, with a pretend worker that answers each
  code at once, and goes through Undo (typing, Start again) and "Keep beside" (swap, undo, a reload, a
  mistake, sliders, `P`). It looks at the pixels in the middle of both pictures. `test/beside_test.rb`
  runs it.
- `view-check.mjs` opens the page a shared link leads to (`view.html`) in headless Chrome, with a
  pretend worker (no ruby.wasm, no network): the code and the line that grows while Ruby comes down,
  then the picture and Remix; the changed sketch, its shared link and the way back; an error, a frame
  that is not asobi's, a crash and a sketch that never ends; one of the site's own examples (no
  worker at all); links without a sketch. Links that say how the sketch is set (`&set=`: sliders,
  switches, pads) are followed to the picture, Remix, the address, a reload, Share, a stage window
  and another link in the same tab. `test/view_test.rb` runs it and is skipped without Chrome.
- `playground-check.js` runs `playground.js` (with the site's `sketch-engine.js`) on a pretend page with a pretend worker: after Ruby
  breaks (`{ id, fatal }` or a worker `error` event) the page starts a fresh worker, shows a short
  message, does not run the crashed code again by itself, runs the newest waiting edit, and stops
  (no loop) when the fresh worker cannot start. The worker is started at `ruby-worker.js?v=<workerVersion>`
  with the same `v` in the hash. A worker answer whose frame is not asobi's own SVG
  reaches the player as an error Reel with the `blocked` text, never as frames; odd worker messages
  are ignored; on http/https a worker that cannot start never leads to Ruby on the page (only on
  `file://`).
  Its `canvas` mode (run with `node --experimental-vm-modules`, from `test/playground_canvas_test.rb`)
  sends Canvas reels: each reaches the player only as the copy `check.js` gives back; a reel `check.js`
  refuses shows the `blocked` text and draws nothing; "Save SVG" asks the worker for `{ type: "svg" }`
  and "Save HTML" carries `check.js` and `paint.js` (and `screen.js` for a reel with a screen).
  Its `photos` mode (`test/playground_test.rb`) gives the page photos: where in the code each goes, that
  only the copies are shown, saved and sent to the stage window, what is refused and why, and a crash.
- `photos-check.mjs` (run by `test/playground_test.rb`) does the same in headless Chrome, as a hand does
  it: files chosen with the button and dropped, in the playground (with its stage window, a saved page
  opened from the disk, and a reload) and on the page a shared link opens. It looks at the photos'
  colours on every canvas (they show the right way round), for the words hidden in the photos in
  everything the pages made, for a photo read twice or asked for where it is not, and at the buttons
  on small and large screens.
  The worker is a pretend one, which answers like `pretend-files.js`.

      node test/web/photos-check.mjs _site input.json
- `safe-reel-check.js` checks `site/assets/safe-reel.js`, the playground's checker for what an
  engine sends (a link can carry any Ruby, and that Ruby can change how asobi writes SVG). Every
  Reel in the built site's `reels/` must pass with the same frames and parts; a list of attacks
  (event handlers, `<script>`, `<foreignObject>`, `href`, `url(https://…)`, CSS escapes, entities,
  comments, odd spacing and quotes) must not pass `markup`; `reel` rejects non-objects, missing
  frames, a part named `__proto__`, a `url(…)` background and a bad view, drops a song from
  elsewhere (keeping the picture), and keeps only `error` and `code` of an error Reel. Copies of
  copies (`<use>`, and reacting parts inside reacting parts) must not add more than 200,000
  elements or 20,000,000 characters to a frame: bombs (depth 20 doubling, three levels of 100,
  long text, a part that holds itself, `<use>` in definitions inside definitions or drawn where
  they stand, a definition's id on another element) are refused, and a Reel right at the limits
  passes while one more copy does not (parts 32 deep pass, 33 do not: the player stops at 32). With a third argument, a JSON list of `{ name, reel }`
  (reacting parts inside reacting parts, made by asobi: `test/site_test.rb` writes it), every one
  of those Reels must pass too.

      node test/web/safe-reel-check.js _site/assets/VERSION/safe-reel.js _site/reels [nested.json]

- `ruby-string-check.js` checks how `ruby-engine.js` hands a sketch to Ruby without the js gem
  (which needs `'unsafe-eval'`): `rubyString(text)` is `["<hex>"].pack("H*").force_encoding("UTF-8")`
  with hex digits only between the quotes, for ASCII, Japanese, emoji, quotes, backslashes, `#{}`,
  newlines and an empty string; `test/site_test.rb` also evals each one in Ruby and compares.
  And how it hands over a photo: its bytes go straight into the memory of a pretend ruby.wasm (which
  grows meanwhile) and the copy's come out of it.

      node test/web/ruby-string-check.js _site/assets/VERSION/ruby-engine.js

- `ruby-wasm-check.js` (run by `test/playground_test.rb`) checks how `ruby-engine.js` takes ruby.wasm
  in: two of its bytes are changed on the way to the compiler (`RUBY_WASM["patch"]` in
  `site/build.rb`: Ruby 4.0 then does not take 256 MB that it does not need). With a pretend file and
  a pretend download: cut one byte at a time, in and around the place and anywhere, only these bytes
  change and progress is told the same; another file at the place, or one that ends too soon, stays as
  it is, with one word in the console; browsers without `compileStreaming` or `TransformStream`, and
  those where compiling on the way fails, get the same in one piece.

      node test/web/ruby-wasm-check.js _site/assets/VERSION/ruby-engine.js '{"at":…,"was":"…","now":"…"}'

- `parts-check.mjs` (run by `test/parts_test.rb`) opens a built site in headless Chrome from a
  server where some of the site's parts (`assets/VERSION/`) are a 404 for a while, or for good, as
  they are for some seconds after a deploy: the page opens itself again (`again.js`) until they are
  there, at most four times; Ruby's worker and `screen.js` are asked for again without that; and a
  stage window whose modules are gone opens itself again in the same view.

      node test/web/parts-check.mjs _site reel.json

# Playground crash, by hand (real ruby.wasm)

These steps use `JS.eval` from a sketch (ruby.wasm's js gem, which runs `Function(code)`). The
deployed site's Content-Security-Policy (`_headers`, no `'unsafe-eval'`) stops that, so the sketch
only gets an `EvalError`: do this on a plain local server that sends no headers, for example
`rake site`, then `ruby -run -e httpd _site -p 8000` (or `python3 -m http.server -d _site`).
The engine no longer loads the js gem itself, so the sketch asks for it (`require "js"`).

Open `http://localhost:8000/playground.html` and paste this sketch. It leaves Ruby broken the way a
crash inside ruby.wasm did (the sketch lock stays held, so every later run would fail with
`ThreadError: deadlock; recursive locking`) and makes the worker report a fatal failure:

```ruby
require "js"
m = Mutex.new
m.lock
Asobi::Sketch.instance_variable_set(:@mutex, m)
JS.eval(%q{ var post = self.postMessage; self.postMessage = function (m) { post.call(self, m);
  if (m.pending) { self.postMessage = post; post.call(self, { id: m.id, fatal: "RuntimeError: unreachable (simulated)" }); } }; })
show circle(radius: 3).spin
```

What to look for: the picture area says Ruby stopped and was started again; the status line shows
"Loading Ruby…" then "Ruby is ready". Change the code to `show circle(radius: 5).spin`: it runs.
For a worker `error` event instead, replace the `JS.eval` line with
`JS.eval(%q{ setTimeout(function () { throw new Error("simulated"); }, 0); })`.

# Phase 0 measuring sticks (pixels and speed)

Two tools for comparing renderers (SVG now, Canvas later). Node built-ins only; Chrome at the usual
macOS place, as `google-chrome` / `chromium` on Linux, or `CHROME=/path`. Temporary output goes under
`tmp/pixels/` and `tmp/bench/`.

## Pixel comparison: `pixels.mjs`

    node test/web/pixels.mjs A B [--size 512x512] [--scale 1] [--threshold 8] [--required 99.5] [--report tmp/pixels/report.html]

`A` and `B` are an SVG file, a frame of a reel JSON drawn the way the player draws it (`reel.json@40`;
make one with `ruby docs/readme/tools/reel.rb sketch.rb reel.json`), or a Canvas reel (`X.canvas.json`)
painted by `lib/asobi/web/paint.js` (`--grain on|off`, `--filter off` blurs as where `ctx.filter` is
missing; an SVG next to a Canvas reel is drawn over the reel's background). Both are drawn into a canvas in
headless Chrome (from a Blob made in the page, so the canvas stays readable), then compared per pixel.
It prints JSON (`fractionWithin`, `maxDiff`, `meanDiff`, `overThreshold`, `bboxOver`) and writes an HTML
report with A, B and a diff map (white = same, red = different, amplified). Exit code 0 when at least
`--required` percent of the pixels differ by no more than `--threshold` (of 255, largest channel), 1 when
not, 2 on bad input or no Chrome. A new kind of picture (a Canvas reel drawn by a new painter) is one
entry in `LOAD` (Node: file to spec) and one in `DRAW` (page: spec into a canvas) in `pixels.mjs`.
`test/pixels_test.rb` runs it on a tiny pair (skipped without node or Chrome).

## The Canvas painter against SVG: `pixels-corpus.mjs` (`rake pixels`)

    rake canvas_fixtures                    # the Canvas reels and SVGs of tmp/canvas (examples and kinds)
    rake pixels                             # every one at device scale 1 and 2, about 10 s
    node test/web/pixels-corpus.mjs --only kinds/glow --paint other-paint.js

Each pair is compared by what it has: words or photos 99 % of pixels within 32/255, glow, blur or shadow
99 % within 16/255, anything else 99.5 % within 8/255; a picture with grain without it, plus the grain's
mean and standard deviation against the SVG's. Pictures with effects are also painted as where `ctx.filter`
is missing. Writes `tmp/pixels/summary.json` and `tmp/pixels/report.html` (worst first, with the images of the
worst 16). `test/paint_test.rb` checks the painter in plain Node on fake canvases (`paint-check.js`), and that
a reel of items and tracks asks a canvas for exactly what the same reel in whole frames does (`same-check.js`).
`test/image_canvas_test.rb` does the same with photos that come when they are told to (`photo-check.js`).

## The painter's shortcuts: `shortcuts-check.mjs` (`test/shortcuts_test.rb`)

    VERBOSE=1 ruby -Ilib -Itest test/shortcuts_test.rb                    # without a GPU, as CI has it
    VERBOSE=1 SHORTCUTS=--gpu ruby -Ilib -Itest test/shortcuts_test.rb    # with one

Pictures made to catch the shortcuts of `paint.js` that must change no picture (DESIGN.md section 18: no
layer for see-through shapes that share no pixel, letters that stay copied from a sheet), each drawn by the
painter, by the same painter without them, and by one that takes them blindly, to see that a mistake would
show. At most 0.02 % of the pixels (0.1 % where there are only letters) are more than 8/255 apart.
`paint-check.js` (`test/paint_test.rb`) counts which picture goes which way.

## Words in effects: `word-areas-check.mjs` (`test/word_areas_test.rb`)

    node test/web/word-areas-check.mjs pictures.json

Paints each picture of a list (specs of `pixels.mjs`) and prints where its ink ends on each side. asobi
cannot measure words, so the area an effect may paint is worked out from how wide letters can be; the test
paints words with a glow, blur, shadow, sheet of gradient or as a window, and the same words without, and
no ink may be lost, whatever fonts the machine has.

## Painter speed: `paint-bench.mjs`

    node test/web/paint-bench.mjs [--draws 30] [--paint other-paint.js]

Still grids of 1,000 / 5,000 / 20,000 circles, in one colour and in five, and three blurred pictures (a
canvas shadow and two blurs, also as where `ctx.filter` is missing), drawn by the painter in headless Chrome
at 1280 x 800 and 2560 x 1600 pixels: prepare, the first draw, then the median draw (commands only) and
flush (until the pixels are there).

## Speed page: `bench.mjs`

    node test/web/bench.mjs                 # headless Chrome, 2 s warm-up + 10 s per workload, about 2.5 min
    node test/web/bench.mjs --visible       # a real Chrome window (headful, real GPU): the one for real numbers
    node test/web/bench.mjs --only spin-5000,example-hanabi --seconds 5

It makes the reels with `bench-reels.rb` (grids of 1,000 / 5,000 / 10,000 / 20,000 circles, still and
spinning in a 2 s loop, plus `examples/showcase/hanabi.rb` and `examples/kaleidoscope_lace.rb`; build time
and size go to `tmp/bench/manifest.json`; a reel over 60 s or 200 MB is dropped and said so), plays each in
the real `lib/asobi/web/player.js` through `bench.html`, and prints a table (p50 / p95 / p99 frame interval,
long frames over 1.5x the display interval, estimated dropped frames, time in the innerHTML set and in the
player's whole rAF callback, JS heap after a collection). The full numbers are written to
`tmp/bench/results-headless.json` / `results-visible.json`. For `--visible`, leave the window in front and
the machine quiet while it runs. `--rebuild` makes the reels again; `--warm S` and `--seconds S` change the times.

# Screen effects (`screen.js`)

The five screen effects of a Canvas reel (DESIGN.md section 16, "④ の細部") run on one WebGL context
per page. The tools open a page under the site's Content-Security-Policy (`screen-page.mjs`: no eval, no
inline script, no blob: worker) in headless Chrome through `chrome-lib.mjs`.

## Checks: `screen-check.mjs` (`test/screen_effects_test.rb`)

    node test/web/screen-check.mjs [path/to/screen.js]

Each effect at 0.25, 0.6 and 1 on a smooth test pattern (with a transparent border, to show the background
laid under it) against a reference written in plain JS (the formulas of "④ の細部", sampled as WebGL's
LINEAR filter does, rounded to 8 bits after each pass): every pixel within 2/255. Also: drawing twice gives
the same pixels; all strengths 0 copy the source with no WebGL call; a strength 0 skips its pass; the fixed
order; glitch's pattern from the step only; two targets of different sizes with their own feedback;
`reset()`; a lost context (`WEBGL_lose_context`: `draw` answers false, then works once restored); crt's
band (it moves with t and comes round every 7 s); chromatic's curve (0.5 and 1 against A's formula at 0.5
and 1.6, red and blue moved half as far again at 1, at least); `prefers-reduced-motion` (glitch a quarter as
strong, its pattern changing at most twice a second; crt with no band, the same pixels at another t);
without WebGL, `AsobiScreen.ok` is false. Exit code 0 when all pass, 1 on a failure, 2 without Chrome, 3
without WebGL (the Ruby test skips on 2 and 3).

## Looks: `screen-look.mjs`

    node test/web/screen-look.mjs REEL.json T "crt=0.6,glitch=0.5" OUT.png [WIDTH HEIGHT]

The frame at T seconds painted by `paint.js` (with grain, as a recording has it) at WIDTH x HEIGHT (default
1280 x 720), with the effects named, as a PNG. With feedback the second before T is drawn first at 60 fps.
Make a reel with `Asobi::Reel.json(Asobi::Reel.of(picture, renderer: :canvas))`, or a sketch's with
`Asobi::Reel.json(Asobi::Sketch.evaluate("sketch.rb"))`.

## Speed: `screen-bench.mjs`

    node test/web/screen-bench.mjs              # headless Chrome
    node test/web/screen-bench.mjs --visible    # a real Chrome window: the one for real numbers

All five effects on a new 1920 x 1080 picture every frame, 600 frames at `true` and at 1, then each effect
alone: `draw()` until its WebGL work is done (a one-pixel readPixels), the GPU's own time
(`EXT_disjoint_timer_query`) and the frame interval, p50 / p95 / max; then the time a frame costs when
frames are drawn back to back. `--size WxH` and `--frames N` change the picture and the count. For
`--visible`, leave the window in front and the machine quiet while it runs (about a minute).
