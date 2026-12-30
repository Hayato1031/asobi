# Changelog

## 0.6.0

For playing live. A picture keeps the beat of the music outside, follows the knobs and pads of a MIDI controller, and you can write the code right over it, in full screen. The design is in DESIGN.md, section 19.

- New words:
  - `bpm` takes its beats from outside while the picture plays. `bpm on_osc("/beat")` counts one OSC message as one beat, so a `live_loop` in Sonic Pi sets the pace; a number sent with it (`osc "/beat", tick`) says which beat it is. `bpm on_midi(:clock)` follows the MIDI clock of a DAW, a drum machine or DJ software, and `bpm when_pressed("t")` a key that you tap. What is written in beats (`beats:`, `beats(4)`) follows, and what is written in seconds stays. `start:` is the tempo until the first beat comes: `bpm on_osc("/beat"), start: 128` (120 without it). When the tempo changes, the picture catches up in about four beats, without a jump. When the beats stop, it goes on at the last speed.
  - `by(:midi, cc: 21)` is a knob or a fader as a value from 0 to 1, `by(:midi, note: 36)` is how hard a pad or a key is held, and `by(:midi, :pitch)` how high the last key was. They go wherever `by(:slider, ...)` goes.
  - `on_midi(note: 36)` after a motion plays it once each time that pad is hit, `on_midi` alone any pad or key, and `on_midi(cc: 41)` a button that sends a control number. With `toggle: true` a pad is a switch. On its own, `on_midi(...)` is a value, like `on_osc(...)`. `channel: 10` hears one of the 16 channels. One picture can follow 32 knobs, pads and keys.
  - MIDI works in Chrome, Edge and Firefox, in the live view and the playground, and in Chrome and Edge also in a saved `.html`. Click the picture once, and the browser asks. Safari has no MIDI. Where it cannot be used, the picture plays on without it and says why, once.
- **Changed, please check your sketches:**
  - `F` in the live view is for performing. It still fills the screen with the picture, but moving the mouse there no longer brings up the bar, the buttons and the knobs. `Tab` shows the tempo, the knobs and the keys instead, and the arrow keys turn the knobs. The bar calls it "Perform" (it was "Full screen"). In the playground, a saved `.html` and the Stage window, `F` is full screen as before.
  - The code in the live view can be written, not only read. A click on it starts writing; before, the click went through to the picture behind it (hide the code with `C` to click there). `Enter` and `Tab` are keys of the live view now, unless your picture uses them.
  - `beats(4)` remembers that it is beats. It counts, compares and prints as the same number of seconds, `beats(4) * 2` is `beats(8)`, and `spin(every: beats(8))` is the same as `spin(beats: 8)`. But it is no longer a `Float`: `beats(4).is_a?(Float)` is false. `beats(4).to_f` is one.
- Fixed: a picture whose size follows a value (`rect(8, 10 + low * 40)`) grows and turns around its own foot, in `scale(..., from: :bottom)`, `rotate(..., around: :bottom)` and `pulse(..., from: :bottom)`. A low bar was held by the foot of the highest one and slid while it grew, most often after `one_by_one`. Now it is drawn as if you had written the number, and the other named points (`:top`, `:center` ...) are right too. In a row, a ring or a grid it is still placed by the room of the biggest one. A picture that gets its size from one value and its place from another keeps the old way, and so does a whole group (`bars.in_row.pulse(height: 2, from: :bottom)`): with `one_by_one` each bar has its own foot.
- Fixed: pictures that follow a value and move one by one to a beat (`bars.pulse(height: 2, from: :bottom).one_by_one.on_osc("/beat")`, a ring that a knob makes wider) are quick to save. 24 dots took more than a second for each save, and more than 60 were an error. This goes for `on_osc`, `on_midi`, `on_beat`, `when_pressed` and `by`. A click on such a group is still slow, or an error, when the pictures are many and their middles move with the value, or when a line that swells with the value is written after the motion. The error says what to write.
- Fixed: some mistakes ended the live view, and saving again changed nothing: a method that calls itself without an end, `exit` in a block, `raise SecurityError`, an error with text in another encoding. They are errors like any other now, and the first two say what to write.
- Fixed: a mistake in a file your sketch requires is told with the name and the line of that file (`parts.rb:2`). It was the line of the sketch that called it.
- Fixed: a recording shows every picture you save while it runs. One that began with a still picture kept that picture to its end.
- Fixed: `Space` after a click on ● Record stopped the recording, also in a saved `.html` and on the site. A button you click keeps no keys now.
- Fixed: a recording of a see-through picture is see-through. A still one, and one drawn as SVG, was solid after a few frames.
- Fixed: `grain` was not to be seen on a canvas 540, 270 or 135 pixels long.
- Fixed: your own `animate` with `one_by_one` or `trail` after it, and then a value (`dots.animate(2) { ... }.one_by_one.by(:mouse_x)`), goes one by one in the browser too. All went together there, and only the `.svg` was right.
- Fixed: the microphone closes 30 seconds after the last picture that hears it, however often you save meanwhile. And refusing it no longer stops the song of the picture you show next.
- Fixed: a Stage window goes on playing `on_osc(...)` motions while the tab of the live view is hidden.
- Fixed: `show` in a `Thread`, or inside a block, started a second asobi after `Ctrl-C`.
- Fixed: a picture that follows one value, with an effect, and then gets a colour or a line from another (`wave(80, 10 + by(:mouse_y) * 20).glowing.colored(hsl(by(:mouse_x) * 300))`) is drawn. It was "stack level too deep".
- Fixed: `kaleidoscope` shows a picture away from the middle whose size or place follows a value (`circle(6 + by(:slider, :size) * 14).move(right: 20).kaleidoscope(8)`). It was blank at most of the values.
- Fixed: `kaleidoscope` was blank for some still pictures away from the middle, too: `star(5, 25).move(right: 30).kaleidoscope(5)`, two dots one over the other. The slice that looked had only an empty corner of the picture's box. The same for words (`text("asobi").move(right: 20).kaleidoscope(6)`), and next to a `space` or a picture with `opacity(0)`.
- Fixed: a group made bigger and then outlined (`(circle + star).scale(4).outlined(:navy, width: 3)`) was cut at the edges of the window, the `.svg` and the `.html`. Its line is made bigger with it, and the room for it was not. The same for a picture that moves, and for one that a motion, a value or a click makes bigger.
- Fixed: `if __FILE__ == $0` around `show`, as in many Ruby files, is true in a sketch. With `ruby flower.rb` the picture went away at the first save, and with `asobi flower.rb` there was none.
- Fixed: `gets` in a sketch started with `asobi flower.rb` reads what you type. It read the lines of the sketch.
- Fixed: in a group where only some pictures follow a value, all of them react. Those that follow one went on by themselves, and only the others waited for the beat or the click.
- Fixed, in the live view, with files that your sketch requires: one that was broken or missing when asobi started is watched now, so mending it brings the picture back. A class in one that failed halfway is no "superclass mismatch" after you mend it. A method you delete there is gone (the old picture went on until you started asobi again). And a save made while asobi was starting is not missed.
- Fixed, in what is sent with `sending`: a motion of your own in the group (`Asobi.motion`) no longer silences the messages of the others, `1` and `1.0` are two messages, a second `sending` on a motion replaces the first also with `colored` or another word between, and a beat goes out once when a save falls on it.
- Fixed: a word that takes a group apart after a reaction (`stars.spin.pulse.when_pressed("a").bounce.one_by_one`) keeps the reaction. The key, the pad or the click did nothing, and no word was said. Where it cannot be kept (`in_grid`, or a second `one_by_one`, after `when_pressed`), there is an error now that tells which word to write first, so a sketch that ran without its reaction may stop there.
- Fixed: one press, click, beat or hover plays each motion of a group once, also when they are not equally long and one of them follows a value. The short one went on until the longest was over. Such pictures are smaller to save, too.
- Fixed: a line or a glow around a group that moves with `one_by_one` (`row.glowing(8).pulse(to: 2).one_by_one`) counts for its size. What you put `beside` it was drawn over the glow. The same for a `kaleidoscope` of pictures side by side that move into the first slice later, and one kaleidoscope of another cut some of it off.
- Fixed: the saved `.svg` of pictures put together that follow a slider shows each of them where it starts, and a row whose pictures overlap a lot (`in_row(gap: -30)`) stays in the middle.
- Fixed: a photo or a song that is replaced by another file of the same size and time is read again, and so is a photo whose link leads to another file now. While an editor swaps the sketch file, its photos are still looked for in its folder.
- Fixed: `Asobi::Reel.of(picture)` saved as an `.html` has its song in it. The page asked the live view for it, which was not there.
- Fixed: `text` takes words in any encoding. Those read from a Shift_JIS file came out as other letters, or as an error of Ruby's.
- Fixed: a picture saved inside the block of a motion was blank when it reacts to something. `scattered` moved its dots when two motions were drawn at once in two threads. `shift_color(:currentcolor, :red)` could not be saved as a still picture. A Hash with `"frames"` in it was taken for a Reel. A length or a tempo too small for a number (`spin(every: 1r / 10**400)`) is an error, not a broken page.
- Errors teach how to write the line, not only which value fits. Ruby alone used to answer: "wrong number of arguments (given 3, expected 0..1)". Now you read what is wrong and an example that works, in English or Japanese:
  - too many or too few numbers (`circle(100, 100, 20)`), and a name that a word does not have (`spin(speed: 2)`).
  - a word for pictures on a list or a number (`[circle, square].in_row` needs `.to_art` first), and a colour without its colon (`colored(red)`).
  - words of p5.js and Sonic Pi (`background`, `fill`, `live_loop`), full-width characters such as `）`, and `animate { |t| ... }`, where the picture comes first.
  - "Did you mean" no longer suggests words that have nothing to do with a picture (`redo` for `red`). The errors of your own methods and of other libraries read as before.
- Live view:
  - `Enter`, or a click on the code, starts writing over the picture or beside it. `⌘+Enter` (`Ctrl+Enter` on Windows and Linux) saves what you wrote to your file and runs it, `Esc` stops writing, and `Ctrl+Shift+H` hides the code at once. While you write, the keys of the picture rest, and MIDI and OSC go on.
  - A mistake does not stop the picture. In full screen, and wherever the code shows, the error is a short text at the bottom, with the number of the line.
  - If the file was changed elsewhere while you were writing, asobi says so and writes nothing. Run it once more to put yours in its place, or click to read the file instead.
  - Only the window asobi opened can write, and only to the one sketch you started. It holds a key that is new for every run and is never in the page itself. With `--no-open`, the address in the terminal has the key after its `#`, and on Linux you open that address yourself: the window asobi opens there only reads. Other windows, other sites, and pages that show asobi in a frame are refused. Keep an address with a key to yourself.
  - Tabs that earlier runs of asobi left open come back by themselves, as before, but three at most in one browser. The others say so, and show the picture again when you reload them. With six of them, a browser has no connection left for what you write.
  - `L` shows the tempo and where the beat comes from, and for a picture that uses MIDI, the devices, the names it follows and what came last (`cc 21 0.50`). That is how to find the number of a knob.
- The Reel format of the Canvas renderer has beats, `tempo` and MIDI, still as version 1: only additions, and a sketch without them writes the same Reel as 0.5.3. A sketch that uses `beats:` or `beats(4)` writes them, so if you copied the files of the player into a page of your own, take the new ones before you show such a Reel there: older ones refuse it. [docs/canvas-reel-v1.md](docs/canvas-reel-v1.md) says what each field means and how the player finds the beat.
- The browser files stay under their size limit, now 115,000 bytes (it was 103,000), and the editor over the picture has a limit of its own, 10,300 bytes, because only the live view loads it. A saved page is a little bigger: one circle is 178 KB (it was 167). Still no dependencies.

## 0.5.3

Fixes and no new words. **A picture with a glow or a shadow looks different in the browser while it fades:** it looks as the saved SVG always did.

- **Changed, please check your sketches:** `fade` and `flash` after `glowing` or `shadowed`. A picture is made see-through first, then it gets its glow or shadow, and then it is blended. The browser faded the finished picture with its glow instead. Now a glowing picture stays brighter as it fades, and a shadow shows through the faded picture. To have a picture darker, let it fade further: `fade(to: 0.05)`. A group (`a + b`, `repeat`) still fades as a whole, finished, with the glows and blends inside it, and now a group of one does too (`dot.blended(:multiply).repeat(1).opacity(0.5)`). `opacity` on a picture was right before.
- Fixed: `fade` and `flash` around a block of `animate` keep the blend of the pictures in it, as in `dot.animate { |c| c.blended(:multiply) }.fade`. Each frame has its own blend.
- Fixed: words in a `kaleidoscope` keep their ends. Letters were cut off where asobi had guessed a word to be narrower than it is. How big such a picture is, and where it stands, does not change.
- Fixed: one picture picked from a group (`first`, `last`, `[0]`) keeps the look that moves. `dots.shift_color(:red, :blue).first` lost its colour in a saved SVG, and `dots.fade.first` stood still.
- Fixed: a motion keeps what you gave it. Changing a list or a String after `shift_color(from, to)`, `scattered(over:)` or `in_row(align:)` changed the picture, or was an error.
- Fixed: `bounds` hold the whole line of a picture stretched one way. `circle(10).outlined(:red, width: 10).scale(width: 4)` was said to be 100 wide and 40 high, and is 120 and 30. In a row such a picture takes the room it needs now, and its line is no longer cut off at the edge of the view.
- Fixed: `glowing`, `blurred` and `shadowed` on a group are stretched with it, as they are on one picture since 0.5.2. `dots.blurred(2).scale(width: 4)` was blurred by the same amount both ways.
- Fixed: in a saved SVG, a blended picture with a motion and an effect after it (`dot.blended(:screen).spin.blurred(2)`) no longer changes its look for the one moment when the motion is back at its start.
- Fixed: a key that turns a value and sends it as OSC sends the value after the press, wherever the two parts stand in the picture. It could send the one before.
- Fixed: an OSC address that you take out of a sketch and put back starts from 0 in every window. The windows that were open kept its old number, and a new one did not.
- Fixed: a player that joins a page where the song could not be played says so too, in `player.lost`.
- The Reel format gets one addition: a `group` may have one node. asobi writes it only for a group of one picture with a glow, a shadow or a blend. If you copied the files of the player into a page of your own, take the new ones before you show such a Reel there: older ones refuse it.
- The browser files stay under their size limit of 103,000 bytes, and are a little smaller than in 0.5.2. Still no dependencies.

## 0.5.2

Fixes and no new words. The first of them began with [Rostrum](https://github.com/motive-rb/Rostrum), which makes slides with asobi and had worked around these on its own. They were asobi's to fix, for everyone. Thank you!

- Fixed: a window shows what it draws. `photo.clipped_by(circle(15).outlined(:navy, width: 6))` showed the whole disc, and now it shows the ring. A line, a see-through shape and a colour that fades out work as windows too, and a click inside the ring no longer counts.
- Fixed: words that move slowly no longer hop from pixel to pixel against the shapes that move with them. With up to eight such words in a picture they move just as smoothly as the shapes; with more, by quarters of a pixel. Words that stand still are drawn as before.
- Fixed: `glowing`, `blurred` and `shadowed` are stretched with the picture. `card.shadowed(6).scale(width: 0.25, height: 1)` had a shadow too wide and too short.
- Fixed: words with `glowing`, `shadowed` or `blurred` keep their ends, in the browser and in a saved SVG. Words with many wide letters, such as "SUMMER", were cut off at both sides. A `kaleidoscope` of words can still be cut.
- Fixed: words that grow or shrink stay in the middle as they do, and no longer move up and down by half a pixel.
- Fixed: a song that you stop with P while it is still loading plays when you press P again. It stayed silent until you loaded the page again. A song that you change and save while it is stopped plays too.
- Fixed: `opacity`, `fade` and `flash` after `blended` keep the blend. It went away as soon as the picture became see-through.
- Fixed: words that move and fade, such as `text("WOW").bounce.fade`, keep their ends in the browser, and a click finds the ends too.
- Fixed: a picture is its effects in the order you write them. `square.glowing(4).clipped_by(circle)` could be drawn as `square.clipped_by(circle).glowing(4)` when a sketch had both.
- Fixed: a group cut by a window that reacts (`dots.clipped_by(circle.pulse.on_beat)`) in a block of `animate`, stopped with an error from inside asobi. So did pictures picked from a glowing group that follows a value, or all of the group was drawn for one of them.
- Fixed: a block of `animate` that moves its picture with a variable from outside is an error every time you ask for a frame, not only the first.
- Fixed: a String that you gave to `when_pressed`, `on_beat` or `text(font:)` is yours again. Changing it later changed the picture, or was an error.
- Fixed: holding R down no longer records one video after another.
- New: when the browser cannot read a photo or play the song, a small note says so, once. Before, the photo's place stayed empty and nothing was said. A page that embeds the player finds their ids in `player.lost`.
- The browser files stay under their size limit, now 103,000 bytes (it was 99,000). Still no dependencies. The Reel format does not change.

## 0.5.1

Six fixes and no new words. **Some sketches that ran before stop with an error now:** the ones where a block of `animate` moves its picture with a variable from outside the block.

- **Changed, please check your sketches:** a block of `animate` that moves its picture by changing a variable outside the block is an error now, in the live view, in the playground and when you save. If you only ever saved such a sketch as `.html`, it looked as you meant, and it has to be changed all the same. In the live view the same sketch could jump, because frames are not always made in the order you see them, and nothing said so. Use `t`, which goes from 0 to 1 over the motion:

  ```ruby
  # an error now
  x = 0
  show circle(9).animate { |c| x += 1; c.move(right: x) }

  # write this
  show circle(9).animate { |c, t| c.move(right: t * 120) }
  ```

  A block that only counts, keeps something for later, or uses `rand` works as before. asobi does not notice every such block: not one that changes a global variable (`$x += 1`), for example. There too, use `t`.
- Fixed: a moving picture painted again in an `animate` block keeps moving. In `star.spin.animate { |s| s.colored(:red) }.when_clicked` the star stood still until the click; now it spins, and the click plays the block alone. Colours, lines and opacity written after `animate` are the same.
- Fixed: a block may react to something else in another frame. With `c.pulse.when_pressed(t < 0.5 ? "a" : "b")` in `animate`, "b" did nothing in the browser.
- Fixed: after a save, what was switched on stays on in the part it was on in, also when you add, remove or move other parts. It went by number, so a new part behind it took its place.
- Fixed: `start:` of a slider in one sketch no longer moves the slider of a picture made by another sketch before.
- Fixed: `show [circle(2), circle(5).pulse]`, a list with something in motion, was an error. It is now the moving picture `to_art` makes.
- The browser files stay under their size limit, now 99,000 bytes (it was 98,000). Still no dependencies. The Reel format does not change.

## 0.5.0

Numbers can move now: do sums with a value and write the result where a number goes. asobi also takes photos and logos, sends OSC to Sonic Pi and other tools, and draws heavy pictures faster. The design is in DESIGN.md, section 18.

- New words:
  - Sums with values. `by(...)`, `on_beat`, `on_osc(...)` and `when_pressed(...)` written on their own are values from 0 to 1. With `+ - * / **`, `abs` and `clamp` you can write them where a picture word takes a number: `circle(10 + low * 40)`, `hsl(low * 360, 90, 60)`, `glitch: low * 0.5`, `flower.pulse.by(low * 2)`. The browser does the sums as the picture plays, without running Ruby again. Counts, times, the numbers of a motion word, the colours of `shift_color` and the background still take what stays the same, and one number follows one value (`move` can take one for right and another for down).
  - `by(:slider, :size, start: 0.5)` sets where a knob begins. A shared link keeps only the knobs someone has moved.
  - `image("cat.jpg")` is a PNG, JPG or SVG file as a picture, with the same words as any other: `image("cat.jpg", 80)`, `width:` and `height:`, and `colored` to paint a logo. Up to 10 MB a file. asobi leaves what a camera wrote into the photo, such as where and when it was taken, out of every copy it shows or saves. An SVG that draws its own parts more often than a browser can take is an error, and not a tab that dies.
  - `.sending("/note", 60)` after a motion or a reaction sends OSC: each time the loop starts (with `one_by_one`, every copy, with its number), or each time the picture reacts. `send_osc "/cutoff", by(:slider, :cutoff)` sends a value when it changes.
  - `when_hovered` plays a motion once, to its end, each time the pointer comes over the picture, so strings can be plucked by moving across them. `while_hovered` is unchanged.
- Writings whose meaning changes:
  - Sums with a value, and a value where a number goes, were teaching errors. Now they work.
  - Where Ruby has to know the number (`Math.sin(low)`, `low > 0.5`, `low.round`, `repeat(low * 10)`), the error says why and what to write. `if low` is always true, and `"#{low}"` is the text of the code.
  - A number so large that it would fill the computer's memory, such as `repeat(100_000_000)` or `arc(to: 1e300)`, is an error right away. So is a repeat of a repeat of a repeat that makes more than 400,000,000 characters of SVG.
- Live view:
  - OSC goes to Sonic Pi on this computer (127.0.0.1, port 4560). `asobi sketch.rb --osc-to 9000` or `--osc-to 192.168.1.5:9000` sends it elsewhere. A sketch cannot choose this, so one you were given cannot send into your network by itself. The playground and a saved `.html` page send nothing.
  - Key `L` also shows where OSC goes, and the addresses the picture sends to.
  - A saved file is noticed sooner, and a new save stops the work on the old one.
  - A page of another site cannot show your sketch's photos or play its songs, nor find out which are there. When it shows the live view itself in a frame, no OSC goes out from there.
  - Nothing that connects to it and falls silent can stop it from answering, and a browser tab that sleeps no longer has every picture saved meanwhile kept for it.
- Playground:
  - "Choose song" is now "Choose file": pick a photo, a logo or a song, or drop it on the page, and its name goes into the code. The file stays in that tab. A share link does not carry it, and asks whoever opens it to choose a photo.
  - It runs Ruby 4.0 (it was 3.4), which builds a picture about a fifth faster.
- Security: on the website, a sketch from a shared link reaches nothing but the picture it makes. Its Ruby could use the browser's JavaScript, and so ask a playground open in another tab for the code in it.
- Faster, on one Mac, against 0.4.2:
  - 300 dots moved by hand in `animate` for 12 seconds: after a save, the first picture shows in 0.17 seconds (it was 0.44) and the whole motion in 1.4 (it was 4.6). The Reel is 0.4 MB (it was 8.3).
  - In a 1440 × 900 window at twice the resolution, a frame of `poster.rb` takes 12 ms (it was 118) and one of `tunnel.rb` 12 (it was 85). Every example keeps up with 60 frames a second; four did not.
  - `galaxy.rb` has 60 frames a second. It was too big for that, and had 30.
  - `animate` is lighter: your block runs once a frame, and not more, so a block that counts its own calls sees fewer of them.
  - Motions you draw yourself and pictures with many points are built and sent to the browser in less time and space.
  - Saving a picture of many added together (`dots.reduce(:+)`) as `.svg` takes little memory: 0.12 GB for 5,000 dots (it was 1.4).
  - Many see-through shapes, and many letters that stay still, draw faster. The pictures look the same (a few edges differ too little to see).
- Fixed: in an `animate` block, a second look on a moving picture (`f.stroke(:white).colored(:red)`) was lost on screen, and `all: true` with two colours painted everything in the first one.
- Fixed: one moving picture used twice in two colours, each with a glow, came out in the first colour both times; a second `glowing` on a moving group added to the first instead of taking its place.
- Fixed: after `animate`, colours, lines and opacity were lost with `.by(…)`, and copies of one moving picture in a row, in different colours, all got the same colour.
- Fixed: glows, blurs and shadows put on a moving picture inside an `animate` block did not show in the browser.
- Fixed: a moving, glowing group put into a row or a ring (`dots.spin.glowing.in_row`) stayed one picture and was not arranged.
- Fixed: a `kaleidoscope` of a picture beside the middle showed only crumbs, or nothing. It now looks toward the picture; one over the middle looks as before.
- Fixed: a mistyped count or size stops with an error that shows what to write, instead of using up the memory.
- Saved pages carry a bigger drawer: one circle is 162 KB (it was 149). The browser files stay under their size limit, now 98,000 bytes. Still no dependencies.
- The Reel format (see [docs/canvas-reel-v1.md](docs/canvas-reel-v1.md)): `v` stays 1 and every Reel that played before still plays. It gains parts written once with the numbers that move as lists (`items`, `tracks`, `between`), values that move numbers (`curve`, `values.starts`), photos (`images`, the `image` shape, `own`), OSC to send (`sends`, `send`) and `once` for `when_hovered`.
- New examples, in the gallery and in `examples/`: `bloom.rb`, a flower that opens into a deep shape under the mouse; `marbles.rb`, a photo of marbles in a kaleidoscope; and `harp.rb`, a harp of light to play with the mouse. `examples/reactions/` has a finer version of each, and there Sonic Pi plays the harp.

## 0.4.2

Fixes only: no new words, and every picture 0.4.1 could draw looks the same. The live view hears Sonic Pi 5.1 however you write its address, and three kinds of sketch that stopped with an error now run.

- Fixed: things that hold themselves become a picture instead of stopping with `SystemStackError`. After `row = [6, 9, 12]` and `row << row`, `row.to_art` is three discs and an arrow that goes round and back, in the place where Ruby writes `[...]`. It works for arrays, hashes and your own classes, also when they come back to themselves through others (a parent and its children), and with `as:`, `gap:` and `align:`. The arrow takes colours like any other picture. A list that is only used in two places is drawn in both, as before, and no other picture changes.
- Fixed: a chain of `+` can be as long as you like. `dots.reduce(:+)` of a few thousand pictures stopped with `SystemStackError`, and 32 were enough to stop the playground's Ruby. The picture and its SVG are the same as before.
- Fixed: in the live view and the playground, a sketch sees Ruby's own classes and not the ones inside asobi. `Random.new(24)` stopped there with "undefined method 'new' for module Asobi::Random", and a class `Room` of your own in a helper file was taken for asobi's. A variable of yours called `code` no longer takes the place of the sketch in the code shown beside the picture.
- Fixed: the live view no longer shows "never calls show" for a moment when an editor empties the file before it writes it. A file that has just become empty or gone gets up to a second to come back.
- Fixed: the live view hears OSC sent to `"localhost"` by Sonic Pi 5.1 on macOS. Sonic Pi sends it to `::1` (IPv6) only, and asobi listened on `127.0.0.1` only, so nothing arrived and nothing said so. asobi now listens on `::1` too, at the same port. Where there is no `::1`, or its port is taken, it goes on with `127.0.0.1`. `--osc-lan` opens nothing new to the network: over IPv6, asobi hears only this computer.
- Fixed: the Sonic Pi code in the READMEs, the guide, the reference and `examples/reactions/sonic_pi.rb`, and the terminal's note, say `use_osc "127.0.0.1", 4568`, which reaches asobi 0.4.1 too. The code also sets `use_bpm 120` and counts its sleeps in beats: Sonic Pi 5 starts at 120 bpm where it was 60, so the old code ran twice as fast as meant.
- New examples: `examples/reactions/drums.rb`, three drums from Sonic Pi that move a lace, with the Sonic Pi code to paste at the top, and `examples/showcase/silk.rb`, 210 ellipses that ripple like cloth, with two sliders. In `examples/reactions/sonic_pi.rb` the beads now jump on the kick, not half a beat after it.
- New document: [docs/canvas-reel-v1.md](docs/canvas-reel-v1.md) describes the JSON asobi gives the browser, for people who write it from another language or tool. While its `v` is 1 the format only grows; before asobi 1.0 a release may move to `"v": 2` and stop playing version 1, and this file will say so.

## 0.4.1

asobi listens for OSC. Sonic Pi, TidalCycles, Strudel, TouchOSC and Ableton (through Max for Live or TouchOSC) can send it, and a picture's values, motions and screen effects follow it in the live view, without running Ruby again. The design is in DESIGN.md, section 17.

- New words:
  - `by(:osc, "/bass")` is a value from 0 to 1: the first number sent to the address `/bass`, and 0 until one comes. `by(:osc, "/note", in: 0..127)` turns another range into 0 to 1 (`in: 127..0` turns it the other way round). `in:` goes only with `:osc`.
  - `on_osc("/kick")` is a value that jumps to 1 when a message comes to the address, with a number or without, and falls back to 0 in half a second, as `on_beat` does. After a motion, `ring.flash.on_osc("/kick")` plays the motion once for every message, and `flower.drift(up: 30).by(:osc, "/bass")` follows a value, as `by(:mouse_x)` does. Both also work in a screen effect: `show art, glitch: on_osc("/kick"), crt: by(:osc, "/crt")`, and as `Asobi.by(:osc, ...)` and `Asobi.on_osc(...)` inside a class and with `require "asobi/pure"`.
  - An address starts with `/` and has only letters, digits, `_`, `-`, `.` and `/`, up to 64 characters, and only the same address matches. A picture listens to up to 16 addresses. A wrong address, range or a seventeenth address is a teaching error in English or Japanese, and so is `renderer: :svg`, as for the other values.
- Live view: when a sketch uses OSC, `asobi sketch.rb` listens on UDP port 4568, next to the live view's 4567, and says so in the terminal. It passes on only the addresses the picture uses, to the browser window and the stage window alike; the terminal tells you once when an address arrives that the sketch does not use. The terminal's notes are in English or Japanese. asobi reads the first number of a message (an int, a float, a double, a 64-bit int, or true and false), also inside bundles, and ignores the arguments after it.
- `asobi --osc N` listens on port N instead. `asobi --osc-lan` also takes OSC from other devices on the network (a phone with TouchOSC), and the terminal shows the address to send to. Use it only on a network you trust.
- Key `L` shows, besides the sound meter, a line for each OSC address the picture listens to, with the last number that came and a lamp that lights when a message arrives.
- The playground and a saved `.html` page take no OSC: there, every OSC value stays 0, and nothing breaks. Run the sketch with `asobi` to see it follow.
- Fixed: on macOS 27.3 the live view could not find a free port, because `Socket.tcp(connect_timeout:)` can return a connected socket for a port that refused. asobi asks the socket itself now.
- Still no dependencies: OSC is read with Ruby's own `UDPSocket`, and the browser files stay under their size limit.
- New example: `examples/reactions/sonic_pi.rb`, a lace flower that plays to Sonic Pi, with the Sonic Pi code to paste at the top. The guide's chapter "Play it by hand" goes on to OSC, and the reference has `on_osc` and `in:` under `by`. Both READMEs describe it.

## 0.4.0

asobi now draws on a canvas, and you can play a picture by hand: knobs, switches, a pause key, a sound meter and effects over the whole screen, for live coding and VJ sets. New words shape a motion (`ease:`), go round three colours or more, split a song into bands and pick from a group while it moves. The design is in DESIGN.md, section 16.

- Drawing:
  - The browser draws with Canvas 2D by default: in the live view, saved `.html` pages, the playground, the website and the stage window. Ruby sends a motion as its parts, each with its words and numbers (and frames only for the parts that need them, like `animate`), instead of 30 SVG frames a second, and the browser draws every frame at the screen's own rate. A recording of a moving picture takes the canvas as it is, at 60 fps.
  - Every part of a motion loops on its own period. 0.3 made one loop as long as the least common multiple of the periods and cut it at 60 seconds, so some combinations jumped; now `spin(every: 7)` with `pulse(every: 11)` never jumps, however long it plays.
  - `renderer: :svg` is the way back: `show art, renderer: :svg` and `save("x.html", renderer: :svg)` make the same Reel as 0.3.0, byte for byte (30 fps, up to 900 frames, cut at 60 seconds). Knobs, switches, values, bands and screen effects cannot be drawn that way, so with `renderer: :svg` they are teaching errors. Any other `renderer:` is one too.
  - `save("x.svg")` and `to_svg` are unchanged: the same pure SVG as 0.3.0, with no effects.
  - The browser files in `lib/asobi/web/` gain `check.js` (checks a Reel before anything is drawn), `paint.js` (the drawer) and `screen.js` (the screen effects, loaded only by pages that use them). A saved `.html` page carries the drawer, so it is bigger: `circle(10)` alone is 147,071 bytes (65,326 in 0.3.0), and 167,008 with `crt: true`.
- Writings whose meaning changes (on purpose; none of the published sketches, examples or docs used them, and `renderer: :svg` turns the ones it cannot draw into teaching errors instead of drawing them differently):
  - A reaction word moves only the motion word right before it, as the English reads: `flower.spin.pulse.when_clicked` keeps turning and pulses once on a click. In 0.3 the click played both motions; write `flower.spin.when_clicked.pulse.when_clicked` for that. Such a picture is a `Motion` now, since it moves on the clock, so `to_svg` and `save("x.svg")` ask for a moment with `at`.
  - A reaction on pictures put together whose motions have different periods, `[a.spin, b.pulse].to_art.when_clicked`, plays each part once on its own period, then each rests. 0.3 played their whole common loop.
  - Moving pictures set side by side keep their places while they play: each takes the room of its biggest moment over the loop, as a reacting picture does, so in `[dot.pulse, tile].to_art` the tile no longer moves.
  - Picking from a group that reacts picks its pictures (`ring.pulse.when_clicked.take(3)` is three of them); 0.3 answered the whole group as one picture.
- Values: `by(...)`, `on_beat` and `when_pressed(...)` written on their own, not after a motion, are values from 0 to 1 that change in the browser as the picture plays, without running Ruby again. Keep one in a variable and give it to motions with `by`: `knob = by(:slider, :size)`, then `flower.pulse(to: 3).by(knob)`. `on_beat` and `when_pressed("1")` jump to 1 and fall back to 0 in half a second.
  - Inside a class that includes `Asobi::Art`, a bare `by` is still the picture's own word, so a value there is `Asobi.by(...)` (and `Asobi.on_beat`, `Asobi.when_pressed(...)`), the same as with `require "asobi/pure"`. A value written the other way there is a teaching error, not a `SystemStackError`.
  - Sums of values (`on_beat * knob`, `knob + 0.1`) and a value where a number goes (`pulse(to: knob)`, `circle(knob)`) are teaching errors that show the `by` way.
- Knobs: `by(:slider, :size)` puts a knob named size at the bottom right of the picture, a browser range input from 0 to 1 that starts at 0, in the live view, the playground, saved `.html` pages and the website's pages. A name is a symbol or a string of 1 to 32 characters that starts with a letter (`:大きさ` works); a picture has up to 16 knobs. A knob keeps its place by name when the sketch is rebuilt, and shows even with `controls: false`, like the keys a sketch reacts to.
- Switches: `when_pressed("1", toggle: true)` and `when_clicked(toggle: true)` switch a motion on and off with each press; switched off, it finishes the loop it is in, then rests. As a value, `by(when_pressed("1", toggle: true))` glides between 0 and 1 in half a second, to bring a scene in and out: `dust.fade(from: 0, to: 1).by(when_pressed("1", toggle: true))`. Every switch of one key goes on and off together; a picture has up to 16 switch keys. A switch with no key, `toggle:` that is not `true` or `false`, and `toggle:` on a word that has none are teaching errors.
- Keys: `P` pauses the whole picture (its clock, its reactions, its pointer and sound values and its song, and the stage window with it), and the knobs still work while it waits; `P` again goes on from there. `L` shows a small meter of the sound the picture hears: low, mid and high, and a lamp for the beat. Both work wherever the record key does (the live view, a saved `.html` page and the playground), in upper or lower case.
- Stage window: it draws on the same clock as your own window and follows its knobs, switches, pause, clicks and sound, also when it opens late. It shows no knobs. The website's stage page and its 3D stages draw from the canvas too, so a click or a beat shows in the same frame.
- Screen effects: `show art, crt:, chromatic:, glitch:, pixelated:, feedback:` lay an effect over the whole screen, background included, drawn with WebGL. Each takes `true` (feedback 0.5, pixelated 0.4, glitch 0.5, chromatic 0.5, crt 0.5), a number from 0 to 1, or a value: `glitch: on_beat(:music)`, `pixelated: by(:slider, :pixels)`, `glitch: when_pressed("g", toggle: true)` (a key or a switch turns an effect on fully).
  - They go on in one order, whatever order they are written in: feedback, pixelated, glitch, chromatic, and crt last. They cover the picture, not the knobs, the meter or the marks on top of it, and work in `save("x.html", crt: true)` and in recordings. A glitch breaks the same way in a recording and in the stage window.
  - Without WebGL, the picture is drawn with no effect and a small note says so, in English or Japanese. With the reduce-motion setting, glitch is a quarter as strong and changes at most twice a second, the crt band does not run, and `flash` dims only a quarter as far.
  - With `renderer: :svg`, and in `save("x.svg")` and `to_svg`, effects are teaching errors. A strength outside 0 to 1, or a whole list of bands, is one too.
- New words:
  - `ease:` on every motion word: `:smooth`, `:linear`, `:snap` (fast, then it waits) and `:bounce` (lands and bounces like a ball; it never goes past the end). Without it, every motion moves as before. `flower.spin(beats: 4, ease: :snap)` turns once in the first beat of four, then waits.
  - `shift_color` with three colours or more goes round them in the order listed, each with an equal share of the loop: `shift_color(:magenta, :cyan, :gold, beats: 3)`. Two colours work as before; three or more take no `from:` or `to:`.
  - `by(:music, bands: 32)` (or `:mic`; 1 to 64 bands) is a list of values from the lowest notes to the highest, one value per band: `by(:music, bands: 32).map { |band| bar.by(band) }`. One picture uses one number of bands, and `bands:` after a motion is a teaching error that shows the `map` way.
  - Picking from a group that moves: `take`, `drop`, `first`, `last`, `[]`, `select`, `filter` and `reject` work on a motion, and the motion carries on with the pictures picked: `ring.spin.take(6)`. A `select` block is asked once, about the pictures at the start of the loop.
  - `pulse(width:, height:, from:)` stretches one way and around a point, as `scale` does: `bar.pulse(height: 4, from: :bottom)` grows a bar up from its foot.
  - `to_art(align:, gap:)` on arrays, ranges and hashes lays them out as `in_row` does: `bars.to_art(align: :bottom, gap: 2)`.
- Playground: it draws on the canvas too, so knobs, switches, bands and effects work there. Save writes a still picture as `asobi.svg`, and a picture that moves or has effects or knobs as a standalone `asobi.html`, which plays offline, with its knobs, `P`, `L` and its song.
- Website and docs: the pages draw their moving, reacting and effect pictures on the canvas (each shows first as an SVG of its first moment), and a picture with knobs shows them right on the page. The guide has 14 chapters, with "Put an effect on the screen" and "Play it by hand", and paragraphs on bands, ease, three colours and picking from a moving group; the reference has knobs, switches, values, `P` and `L`, and the five screen effects as words of their own; the gallery grows from 18 to 22 pieces: a flower on two knobs, a radar on an old CRT screen (press g to jam it), a crown of rings that rise with the bands of the song, and squares that twist on every kick while the screen glitches. Both READMEs describe the effects, bands, knobs and switches, and how the browser draws now. Japanese readers find all of this in README.ja.md and the Japanese guide and reference.

## 0.3.0

A smaller, sharper vocabulary for live coding: motions in beats of a tempo, smooth looping noise, kaleidoscopes, vivid colour mixing, pictures lined up by their edges, real tables, and a live view that puts your code beside the picture and on a second screen.

- Removed words (breaking). Each has a plain replacement:
  - `grow` and `shrink`: use `scale` (`grow(to: 2)` is `scale(2)`, `shrink(to: 0.5)` is `scale(0.5)`).
  - `Numeric#turn` / `turns`: write degrees (`rotate(0.25.turn)` is `rotate(90)`). asobi now adds only `to_art` to Ruby's numbers, strings, symbols, ranges, arrays, hashes and nil.
  - `gray(50)`: use the CSS colour names `:gray`, `:silver`, `:dimgray` and so on, or `hsl(0, 0, 50)`. The colour `:gray` itself stays.
  - The shapes `moon`, `drop` and `cloud`. The night sky example now has a glowing full moon (`circle(20).colored(:ivory).glowing(8)`).
  - An old sketch that still uses one of these gets a teaching error in English or Japanese that names the replacement (`circle.grow(to: 3)` says to write `scale(3)`, `0.25.turn` says `rotate(90)`, `gray(30)` says `:gray` or `hsl(0, 0, 30)`, and `moon`, `drop` and `cloud` show a few shapes to build them from), in the live view, the playground and plain `ruby sketch.rb` alike. The words still do not exist: nothing answers to them.
- New words:
  - `bpm(tempo = nil)` sets the tempo in beats per minute (or answers it: 120 by default, and back to 120 at every run of a sketch, so one sketch's tempo never reaches the next). `beats(count = 1)` (also `beat`) answers the seconds that many beats take, for anywhere seconds go: `every: beats(4)`, `one_by_one(gap: beats(0.25))`, `trail(gap: beats(0.125))`, `Asobi.motion(beats(4))`.
  - Every motion word (`spin`, `pulse`, `sway`, `orbit`, `fade`, `flash`, `bounce`, `drift`, `shift_color`, `animate`) takes `beats:`: `flower.spin(beats: 16).pulse(beats: 1)`. Giving both `every:` and `beats:` is an error that says so.
  - `noise(x = 0, y = 0, z = 0, loop: nil, radius: 1, seed: nil)` answers a number from 0 to 1 that changes smoothly (simplex noise in pure Ruby). With `loop: t` it goes round and comes back exactly, so `animate(4) { |a, t| ... noise(i * 0.2, loop: t) ... }` loops without a seam; a bigger `radius:` changes more per loop. Without `seed:` it follows the run's seed, like `scattered`: steady while you edit, new at each start.
  - `kaleidoscope(slices = 6, mirror: true)` cuts the slice of a picture just right of straight up and lays it round the centre: with `mirror: true` each slice lies beside its mirror image, as in a real kaleidoscope, and the ring closes for any number of slices; `mirror: false` only turns them. The slices' windows meet edge to edge, and the slices are added up where they meet (each slice is a `<clipPath>` window drawn with `mix-blend-mode: plus-lighter`, all in one isolated group), so in Chrome and in WebKit (Safari's engine) no seam line shows in the page, even with see-through or glowing pictures inside; a viewer that ignores `plus-lighter` shows faint lines along the seams. The picture is written once per frame and every slice draws it with `<use>`, so a moving kaleidoscope is about as light as its picture: a spinning 8-petal flower in 6 pairs is 4.6 KB a frame and 1.2 MB for 8 seconds, not 17.7 KB and 4.3 MB. It works on motions (`star.orbit(30).kaleidoscope(8)`) and can itself be spun (`flower.kaleidoscope(6).spin(every: 8)`); a kaleidoscope of a kaleidoscope takes time in step with its depth (five levels of `kaleidoscope(12)` in 0.01 s, not about a minute). A picture placed anywhere still becomes a kaleidoscope: when nothing of it lies just right of straight up, the slice facing it shows it instead, so `circle(8).move(right: 20).kaleidoscope` is a ring of dots, not a blank screen.
- Anchors: `rotate(degrees, around:)` and `scale(..., from:)` take a point of the picture's own box (`:center`, `:top`, `:bottom`, `:left`, `:right`, `:top_left`, `:top_right`, `:bottom_left`, `:bottom_right`), `:origin` (the default, so nothing changes without it) or `[x, y]`: `needle.rotate(30, around: :bottom)`, `bar.scale(height: 2, from: :bottom)`.
- `in_row` and `beside` take `align: :top` or `:bottom`, and `in_column` and `above` take `align: :left` or `:right`, to line pictures up by an edge instead of their middles: `bars.in_row(gap: 4, align: :bottom)` is a bar chart. Unknown names are teaching errors that list the right ones (and say when a name belongs to the other direction).
- Picking from a group keeps it a picture: `select` / `filter` and `reject` (without a block, an Enumerator whose answer is still a group, as in `ring.select.with_index { |_, i| i.even? }`), `take`, `drop`, `first(n)`, `last(n)` and `many[1..3]` / `slice` answer a `Many` with the same style and every picture where it was, so `dots.take(5).colored(:gold)` and `dots[0..3].pulse` just work. `many[0]`, `first` and `last` answer one picture.
  - The picking words also work on a single picture, as a group of one (`circle.select.with_index { |_, i| i.even? }` no longer reaches Ruby's private `select`), and `take`, `drop`, `first(n)` and `last(n)` with a negative or fractional count teach (a whole number 0 or more, like `dots.take(3)`) instead of Ruby's "negative size". Motions are not included yet.
- Tables: `Hash#to_art` is two aligned columns (keys flush right against their values, values flush left), and an array of arrays is a real table: every column as wide as its widest cell, every row as tall as its tallest, cells centred. One-dimensional arrays and ranges are exactly as before.
- Words lined up by an edge line up exactly in the browser, in any font: in a column flush left or right, in a row flush top or bottom (words of any size stand on one baseline) and in a `Hash#to_art` table, each text is drawn from that edge (SVG `text-anchor="start"`/`"end"`, `dominant-baseline="text-before-edge"`/`"alphabetic"`), so only the far edge stays an estimate. Pictures that do not line words up by an edge give the same SVG, byte for byte.
- Colour mixing is now done in Oklab (in its polar form: lightness and chroma straight, hue the short way round), so the middles of `shift_color` and of gradients stay vivid instead of going grey: blue to yellow passes through turquoise, cyan to hot pink through light violet. Gradients carry extra stops only where they need them. Existing gradients and colour shifts look different on purpose.
- Live view (`asobi` / `ruby sketch.rb`):
  - A 2D stage: `0` shows the picture alone, filling the window (the default), and `1` or `3` puts the code beside it (code on the left, picture on the right; in a tall window, picture on top). `C` shows or hides the code: as subtitles over the picture, with the changed line lighting up, or as the code column. `F`, `R` and `M` work as before. A quiet bar with the same choices appears while the mouse moves.
  - The bar's "Stage window" opens `/stage`, a clean window for a projector with no buttons. It makes no sound: the song and the sounds play only in your own window, which sends the frames of reacting pictures to the stage, so clicks and the music still show there. Alone, the stage plays reacting parts at rest. `/#side` and `/stage#side` open side by side.
  - Non-stop reload: while an edit of a moving sketch is being built, the old motion keeps playing (and keeps reacting) and the wait dot lights; the new Reel, with its song, takes over the moment it is complete. Only the very first picture is shown early.
  - With `show ..., grain: true`, the grain is laid once over the whole window, so it runs on under the code and to the edges of a wide window, and costs nothing per frame; recordings still have it.
  - The browser files the live view and the website's stage window share (`flat.js`, `flat.css`, `grain.js`, `subtitles.js`, `side.js`, `code.js`, `tint.js`) now live once, in `lib/asobi/web/`, and the site build copies them, as it already did with `player.js`. The build refuses a second copy under `site/`.
  - Fixed: the first click that starts the sound no longer loses the clicked part's animation.
  - Fixed: `asobi "花火.rb"` in a folder with a non-ASCII name crashed with `Encoding::CompatibilityError` when no locale was set (LANG and LC_ALL unset); paths are now read as UTF-8.
  - Fixed: `asobi --port` with no number, or `--port abc`, said asobi didn't know `--port`; it now says the port needs a number, like `asobi --port 4600`.
  - Fixed: the code tint now matches the site's list of words (`motion.at(1)` is tinted; `width`, `height` and `svg` are not), and the page has its own icon, so the browser no longer logs a 404 for `/favicon.ico`.
  - `rake site:local` builds the site with `.html` links, for opening `_site/index.html` straight from the disk.
- The playground's checker of what its engine sends lets a kaleidoscope through (its windows as `<clipPath>` with `clip-path="url(#asobi-…)"` only, `style="isolation:isolate"` and `mix-blend-mode`, and `<use href="#asobi-…"/>` pointing only at a picture in the same frame), and refuses copies of copies that would make millions of elements.
- Fixed: copies inside copies can no longer multiply without end. A reacting part may hold markers of other parts, and the player drew every copy of every copy, so a Reel of a few hundred bytes could ask for millions of elements (since 0.2.0), and a crafted playground link could freeze the tab of whoever opened it. Now all that copies could add to a frame, through part markers and through `<use>` together, is counted in elements and in characters:
  - The playground's checker refuses a Reel whose copies could add more than 200,000 elements or 20,000,000 characters to any frame (counting each part by its frame that adds the most), a part that holds itself (through other parts too), parts nested more than 32 deep (where the player stops), a part marker inside a definition, and an id given to a definition and to another element as well. It also counts every `<use>`, wherever it stands: inside a definition written inside another one, or inside a definition drawn where it stands.
  - The player (live view, saved pages, playground) and the stage window (also across the frames it lays together to measure a picture) stop drawing copies at the same numbers, leaving the rest of the markers as they are, so copies cannot multiply without end in a Reel the checker never saw either.
  - Every Reel asobi makes stays far below the limits and is drawn exactly as before: reacting parts nested three deep add about 1,500 elements to a frame.
- Fixed: the stage window and the live view find asobi's grain in a frame in time that grows only with the frame. They look only at its end, where `SVG.grain` puts it, with plain forward string searches. A frame full of `<feTurbulence>` with no grain after it, which the playground's checker lets through, took 4 seconds at 240 KB and over a minute at 1 MB, so a crafted link could freeze an open stage window. The grain found in every Reel asobi makes is exactly the same as before.
- Website and docs: the reference has entries for `bpm`, `beats`, `noise` and `kaleidoscope`, new examples for anchors, `align:`, picking, tables and Oklab colours, and every motion word's `beats:`; the guide teaches `align:`, tempo, `noise` and `kaleidoscope`, and the live view's modes and stage window. The gallery gains two live-coding pieces: `kaleidoscope_lace.rb`, kaleidoscope lace at 128 bpm (now also on the home stage), and `wormhole.rb`, a neon tunnel that bends with noise. Both READMEs, `llms.txt` and the agent skill describe the new words, and the skill lists what was removed.

## 0.2.2

Smoother hit/flash animations, an opt-in way to repaint a whole group, a safer live view that follows local files, and downloads right from the playground.

- `fade` now accepts `from:` (e.g. `fade(from: 0, to: 1)`), replacing any opacity on the picture so a picture starting at `opacity(0)` can fade in (ideal with `by(:mic)` / `by(:music)`). Without `from:`, `fade` behaves exactly as before.
- New motion word `flash(every: 0.5, from: 0, to: 1)`: stays at `from` (invisible by default) at rest, jumps bright to `to` when triggered, and decays smoothly back to `from`—built for `on_beat`, `when_clicked`, and `when_pressed`. Following a value with `by(...)` would make it brightest at the faintest sound, so `by` on a motion with a flash in it raises an error that suggests `fade(from: 0, to: 1).by(:mic)` instead.
- `colored` and `shift_color` accept `all: true` to repaint everything inside a group: inner fill colours give way, line-only shapes (`line`, `arc`, `wave`, anything `outlined`) get their lines recoloured, and reacting parts are painted too. Without `all:`, colouring a group works exactly as in 0.2.1: a colour given to a group does not overwrite colours given to the pictures inside it. `dot.colored(:red).repeat(5).in_row.shift_color(:red, :gold, all: true)` shifts every dot.
- Live view (`asobi` / `lib/asobi/live.rb`):
  - Replaced `Thread#kill` during background animation builds with cooperative cancellation using `Sketch.finish_some` (`Reel.steps`).
  - Added the playground's time limits, so an endless loop shows an error instead of locking up the live view: 15 seconds to run a sketch up to its preview, and 60 seconds for any one slice of the whole-Reel build. A slow build that keeps making progress is never cut off.
  - Automatically watches and reloads local `.rb` files loaded via `require_relative` under the sketch's folder (never Ruby's own or gems' files, even when they live under that folder). Top-level classes and constants those files made are cleared before each reload, so helpers like `class Planet < Struct.new(:size)` reload cleanly.
- Playground: added a Save button that downloads still pictures as `asobi.svg` and moving, reacting, or song-playing sketches as standalone `asobi.html` (embedding `player.js` and the site's song as a data URI), built strictly from the `AsobiSafeReel`-verified Reel without relaxing the CSP.
- Docs: fixed `Hash#to_art` description in both READMEs (key-value tables, not palette swatches) and removed outdated `(silent for now)` comments in `lib/asobi/reaction.rb`.

## 0.2.1

A security fix for the live view, and clearer pages for people finding asobi.

- Security: the live view now answers only when it is asked for as `127.0.0.1` or `localhost`, so another web site cannot read the sketch through a made-up host name.
- Publishing asobi to RubyGems now requires multi-factor authentication.
- Both READMEs have a "Why asobi" section (one picture in asobi and in p5.js, side by side) and an FAQ, mention the Ruby Weekly feature, and link to the website without `.html`.
- The summary and description on RubyGems say creative coding, generative art and zero dependencies.

## 0.2.0

asobi now reacts and makes sound: a click, the pointer, a key, the microphone or a song can turn a motion, for live coding and VJ sets. Animations also build much faster.

- Reactions: a word after a motion says who turns its frames instead of the clock. `flower.pulse.when_clicked`, `flower.spin.while_hovered`, `flower.spin.when_pressed("a")`, `flower.pulse.on_beat` (the microphone), and `by` to pick the frame from a value: `flower.spin.by(:mouse_x)`, `by(:mouse_y)`, `flower.pulse.by(:mic)`, `by(:mic, :low)` (also `:mid`, `:high`, `:pitch`), and `by(:music)` for the sound asobi itself plays. The answer is a picture, so every word still works on it: `dot.pulse.when_clicked.repeat(12).in_ring` gives twelve dots that each react on their own, and `flower.pulse.by(:mic, :low).spin(every: 8)` spins by the clock while it swells with the bass. Frames are drawn ahead, so this also works in a saved `.html` page. Motions that go out and come back (pulse, sway, fade, bounce, drift, shift_color) follow a value on their way out only, so louder means bigger. Saved `.svg` files show the picture at rest.
- The player listens to the microphone after the first click or key press ("click to listen"), with automatic sensitivity, fast attack and slower release; silence is exactly 0, and beats come from sudden rises of the low frequencies. One microphone is shared by every player on the page.
- `show flower, controls: false` (also `save("flower.html", controls: false)`) never shows the record and code buttons, and `f` toggles full screen, for projecting and VJ use.
- asobi makes sound. `play "song.mp3"` plays a song in a loop while the sketch shows (`volume: 0.5` to turn it down), and `sounding` after a reaction plays a sound each time the reaction starts: `dot.pulse.when_clicked.sounding(:pop)`. Six named sounds (`:pop`, `:kick`, `:snare`, `:hat`, `:clap`, `:bell`) and notes (`:c4`, `:cs4`, `"Bb3"`) are made in the browser, with no files. `by(:music)` and `on_beat(:music)` follow what asobi plays, so `play "song.mp3"` with `star.pulse.by(:music, :low)` is a VJ sketch that needs no microphone.
- For live coding: editing the code does not restart the song, and a mistake in the code does not stop it. Removing the `play` line does.
- A saved `.html` page carries its song inside (up to 20 MB). Recordings include asobi's sound, as mp4 where the browser can. `m` mutes the speakers.
- On a page with many pictures, a picture makes sound only after you click that picture, so one example never starts another example's song.
- New examples in `examples/reactions/`: click and hover, the pointer, a microphone VJ sketch, an instrument you click and type on, and a VJ sketch that plays its own loop (`beat.wav`). The gallery gains `chimes.rb`, a ring of notes to click.
- Website: the reference has a new group, "React and sound" (`when_clicked`, `while_hovered`, `when_pressed`, `on_beat`, `by`, `sounding`, `play`), the guide has a new chapter, "Make it react", and pictures that react can be clicked right on the pages. The site and the playground ship one song, so `play "beat.wav"` works there; any other file name in the playground explains that your own songs play when asobi runs on your computer.
- Both READMEs describe reactions and sound.
- The gem's summary and description on RubyGems, the home page FAQ, and the files for AI readers (`llms.txt`, the agent skill) now describe reactions and sound.
- The gem no longer carries the README's pictures, so it stays small to install (about 130 KB instead of 2 MB).
- Animations build much faster. While one reel or SVG document is built, asobi reuses the boxes and SVG it has already worked out for the same picture, and a `trail` reuses earlier frames instead of drawing them again. The showcase fireworks (`hanabi.rb`) build in about an eighth of the time. The output is byte-for-byte the same as before, except for the next point.
- `trail` without `gap:` now leaves its copies 1/15 of a second apart (two frames at 30 fps; it was 0.05), so the trail is slightly longer and every copy is a frame that is drawn anyway. A `gap:` you write is used exactly as written.
- A moving sketch shows its first picture right away, in the live view and in the browser playground, while the rest of the motion is still being made. A small grey dot in the corner says the motion is on its way. Saving again (or typing again in the playground) before it is ready skips the out-of-date work, so the newest code always wins.
- Playground: a motion is now made in slices of about 80 ms, so a newer edit no longer waits for an older build: the old build is dropped and the new sketch shows its first picture at once. The output is byte-for-byte the same. `Asobi::Reel.steps(thing)` builds what `Reel.of` builds, a little at a time (`step(seconds)`, `done?`), and `Asobi::Sketch.finish_some(seconds)` is `Sketch.finish` in slices.
- Playground: if Ruby itself crashes inside ruby.wasm, the playground starts a fresh Ruby and keeps working without a page reload, and says what happened (English and Japanese). The sketch that crashed runs again only after it is edited.
- Fixed: a picture clipped by a window that shows nothing (`Asobi.nothing`, `[]`, `text("")`, or a window clipped away itself) was drawn unclipped, without the effects after the clip. It now draws nothing, as its bounds already said.
- The orbits showcase glows each planet once, after its trail, instead of glowing every trail copy. It plays at 60 fps instead of about 15 and builds twice as fast, with the same look. The README GIFs for hanabi and orbits are regenerated.
- Inside, what a picture is and how it is drawn are now separate. Pictures no longer write SVG themselves: the new `Asobi::Drawing` turns a picture into drawing instructions with every asobi rule already applied (gradient end points, the box each effect covers, blend always outermost), and `Asobi::SVG` is one renderer that follows them. `Asobi::Drawing.of(picture)` gives the same instructions as plain data for `JSON.generate`, ready for other renderers such as a future Canvas player. SVG output is byte-for-byte the same.
- The Reel can now carry `"parts"` (each reacting part's own frames, and who turns them) and `"controls": false`. A sketch without reactions gives exactly the same Reel as before.
- The Reel can carry `"song"`, and a part can carry `"sound"` or `"note"`. The live view serves the song at `/song/ID`. A sketch without sound gives exactly the same Reel as before.

## 0.1.1

- RubyGems links to the [official website](https://asobi.myura.me/), the [method reference](https://asobi.myura.me/reference), and the changelog for this version.
- The English and Japanese READMEs now start with `gem install asobi` and link to the browser playground and the short film [Your Objects](https://asobi.myura.me/#film).

## 0.1.0

- Initial release. Create pictures and looping animations with Ruby objects, preview sketches live with `asobi`, and export them as SVG or standalone HTML.
