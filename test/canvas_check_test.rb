# frozen_string_literal: true

require "test_helper"
require "json"
require "tmpdir"
require "fileutils"
require_relative "web/canvas-fuzz"
require_relative "../tools/canvas/whole"

# The check every Canvas reel passes before the browser draws it
# (lib/asobi/web/check.js; DESIGN.md section 16, "安全の境界"), in plain
# Node (test/web/canvas-check.js): every reel asobi makes passes as it is,
# none of a long list of broken ones does, the limits are canvas.rb's,
# counted its way, reels broken a little at random
# (test/web/canvas-fuzz.rb) are refused cleanly or pass whole, and stage 3's
# sliders and toggles, by a table and at random, and 0.5.0's items and tracks
# at random, are answered as their rules say.
#
# One Node run answers every test here. ASOBI_CHECK_CASES=DIR writes the
# reels into DIR and keeps them (for a look, or for the painter's tests).
class CanvasCheckTest < Minitest::Test
  SCRIPT = File.expand_path("web/canvas-check.js", __dir__)
  CHECK = File.expand_path("../lib/asobi/web/check.js", __dir__)
  MORE = %w[corpus kinds moving].map { File.expand_path("../tmp/canvas/#{_1}", __dir__) } # rake canvas_fixtures, when made
  ID = "0123456789ab"
  WAIT = 120 # seconds for the whole Node run: a hang fails, it does not wait forever
  CODE = "show circle\n# \"quotes\" \\ </script> 😀   tab\t end\n"
  FONTS = ["serif", "Menlo, monospace", "Hiragino Sans, sans-serif", "ui-monospace", "Noto_Sans.JP-2, system-ui",
           "ヒラギノ角ゴシック", "Courier New, Courier, monospace"].freeze
  # Font names for check.js and canvas.rb's rule to answer alike (none
  # longer than check.js's 100).
  FONT_NAMES = ["serif", "sans-serif", "ui-monospace", "Menlo", "Hiragino Sans", "Noto_Sans.JP-2", "ヒラギノ角ゴシック",
                "游ゴシック体", "한국어", "Ünïcödé", "Жук", "عربي", "é", "٣", "ｆｕｌｌ", "  spaced  ", " ", "-", "_", ".",
                "x" * 100, 'Menlo"', "'Menlo'", "a;b", "url(x)", "a,b", "a\nb", "a\tb", "a\u0000b", "a\u007fb", "a\\b",
                "a/b", "a{b", "<b>", "a b", "a　b", "a‍b", "😀", "Ⅻ", "a+b", "a@b", "a#b", "a%b", "a*b",
                "a!b", "a?b", "a=b", "a`b", "a~b", "a|b", "a^b", "a$b", "a&b", "a:b", "a[b]", "a(b)", "",
                "x" * 101, "𝒜" * 50, "𝒜" * 51].freeze
  # Slider names, [name, passes] (DESIGN.md section 16, "上限": a letter
  # first, then letters, marks, digits, spaces, _ and -, no space at the end,
  # 1 to 32 in UTF-16): the table values_test.rb holds Ruby to, then a few
  # more the rule answers.
  SLIDER_NAMES = [["size", true], ["大きさ", true], ["trail length", true], ["a_b-c", true], ["x1", true], ["constructor", true],
                  ["toString", true], ["a" * 32, true], ["𠀋" * 16, true],
                  ["", false], ["1size", false], ["_size", false], ["-size", false], ["size ", false], ["a<b", false], ["a.b", false],
                  ["__proto__", false], ["a" * 33, false], ["𠀋" * 17, false],
                  ["e\u0301", true], ["ｓｉｚｅ", true], ["a  b", true], ["x٣", true], ["Ünïcödé", true], [" size", false], ["a\tb", false],
                  ["a\nb", false], ["😀", false], ["٣x", false], ["a/b", false], ["a'b", false], ["a&b", false]].freeze
  VALUES_FUZZ = 3000
  ITEMS_FUZZ = 3000
  BEATS_FUZZ = 3000

  def reel(picture, **options) = Asobi::Reel.of(picture, renderer: :canvas, **options)

  def node
    found = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { File.join(_1, "node") }.find { File.executable?(_1) }
    found || skip("node is not installed")
  end

  def answers
    node_path = node
    self.class.instance_variable_get(:@answers) || self.class.instance_variable_set(:@answers, run_check(node_path))
  end

  # --- the reels --------------------------------------------------------------

  def pictures
    origins = %i[top_left top top_right left center right bottom_left bottom bottom_right]
    {
      "shapes" => [circle(8), ellipse(12, 7), rect(16, 10), triangle(14), ring(12, 4).colored(:teal), heart(20),
                   line(30).outlined(:navy, width: 3), arc(14).outlined(:crimson, width: 2)].to_art.in_row(gap: 4),
      "words" => origins.map.with_index do |a, i|
        Asobi.art(Asobi::Text.new(string: "Ag", size: 12, align: a)).move(right: i % 3 * 30, down: i / 3 * 24)
      end.reduce(:+),
      "fonts" => FONTS.map.with_index { |f, i| text("asobi 遊び 😀", size: 10, font: f).move(down: i * 12) }.to_art,
      "lined_words" => text("Ruby", size: 28).colored(:gold).stroke(:crimson, width: 1),
      "inherit" => [[circle(6), square(12).colored(:gold)].to_art.colored(:crimson), triangle(12),
                    [circle(5), circle(3)].to_art.outlined(:teal, width: 2)].to_art.colored(:navy),
      "place" => [rect(20, 8).rotate(30), square(10).scale(width: 2, height: 0.5), star(5, 8).move(right: 4).rotate(45)].to_art,
      "fade" => [circle(10).colored(:crimson).opacity(0.5), [circle(4), circle(4).move(right: 3)].to_art.opacity(0.5),
                 circle(12).colored(:gold).stroke(:navy, width: 6).opacity(0.6), circle(9).colored("#ff000080")].to_art,
      "gradients" => [circle(12).colored(from: :deeppink, to: :crimson), square(20).colored(from: :blue, to: :yellow, angle: 90),
                      circle(16).colored(from: :white, to: :navy, around: true), circle(8).colored(from: "#ff000080", to: :blue),
                      line(30).colored(from: :gold, to: :purple), circle(4).repeat(8).in_grid(4, gap: 3).colored(from: :deeppink, to: :teal)].to_art,
      "effects" => [circle(6).glowing(4), circle(6).glowing(6, color: :gold).blurred(1), square(10).shadowed(3, color: :navy),
                    square(16).shadowed(4, right: 2, blur: 4, opacity: 0.6).rotate(120).scale(1.5),
                    circle(3).repeat(9).in_grid(3, gap: 1).clipped_by(heart(20)),
                    star(5, 12).glowing(5).clipped_by(circle(10)), star(5, 12).clipped_by(circle(10)).glowing(5)].to_art,
      "blends" => %i[screen multiply overlay lighten darken difference].map.with_index do |b, i|
        circle(6).colored(:teal).move(right: i * 8).blended(b)
      end.to_art,
      "every_look" => [circle(8), square(12).move(right: 10)].to_art.colored(from: :orange, to: :purple).opacity(0.7)
                                                             .glowing(3).shadowed(2).blended(:multiply),
      "kaleidoscope" => star(5, 8).colored(:gold).move(right: 10).kaleidoscope(6).move(right: 12).kaleidoscope(4),
      "empty" => Asobi::Many.new([])
    }
  end

  # 1,000 deep, the most canvas.rb writes: a look and a group a level, and a move.
  def deepest
    deep = circle
    499.times { deep = Asobi::Many.new([deep, circle]).opacity(0.9) }
    deep.move(right: 1)
  end

  def twenty_thousand
    Asobi::Many.new(Array.new(20_000) do |i|
      (i.even? ? circle(1 + (i % 7)) : rect(2 + (i % 5), 3)).colored("hsl(#{i % 360}, 70%, 50%)").move(right: i % 200 * 5, down: i / 200 * 5)
    end)
  end

  # Reels asobi makes, every kind of thing in them, and the songs and photos as
  # the live view, a saved .html, the site and the playground give them.
  def good_reels(dir)
    wav = File.join(dir, "song.wav")
    File.binwrite(wav, "RIFF#{[40].pack("V")}WAVEfmt #{[16, 1, 1, 8000, 16_000, 2, 16].pack("VvvVVvv")}data#{[4].pack("V")}\0\0\0\0")
    song = Asobi::Song.new(path: wav, id: ID, volume: 0.5)
    live = reel(circle, song:)
    photos = CanvasFuzz.with_photos { |lying, clear, logo| [lying.(20), logo.(9).colored(:gold).stroke(:navy, width: 1), clear.(5)] }
    shown = reel(photos.to_art.in_row)
    from = ->(&src) { shown.merge("images" => photos.map { |photo| photo.art.file.then { |file| file.with(src: src.(file)).entry } }) }
    pictures.transform_values { reel(_1) }.merge(
      "page" => reel(circle, grain: true, paper: [800, 600], controls: false, code: CODE),
      "song-live" => live,
      "song-loud" => reel(circle, song: song.with(volume: 1)),
      "song-quiet" => reel(circle, song: song.with(volume: 0)),
      "song-saved" => live.merge("song" => song.entry(song.data_uri)),
      "song-site" => live.merge("song" => song.entry("assets/beat.wav")),
      "song-playground" => live.merge("song" => song.entry("user/#{ID}")),
      "photos-live" => shown,
      "photos-saved" => from.call(&:data_uri),
      "photos-site" => from.call { |file| "assets/a-1.b_c.#{file.kind}" },
      "photos-playground" => from.call { |file| "user/#{file.id}" },
      "nodes-200000" => reel(circle.repeat(199_999)),
      "depth-1000" => reel(deepest),
      "speed-20000" => reel(twenty_thousand),
      "work-20000000" => reel(text("x" * 10_000).repeat(2_000)),
      "caps" => reel(text("😀" * 5_000, font: ["𝒜" * 50, *Array.new(31) { "f#{_1}" }].join(", ")))
    ).merge(built_moving_reels)
  end

  # Moving and reacting pictures as canvas.rb writes them: every kind of
  # clock part (CanvasFuzz.moving_bases), a picture with every kind in it,
  # like the one whose reel test/clock_test.rb draws, and one with each of
  # stage 3's fields where it may be, like MOVING_VALUES below.
  def built_moving_reels
    dot = circle(3)
    red = circle(6).colored(:crimson)
    gold = square(8).colored(:gold)
    values = [red.pulse(every: 1, to: 3).by(Asobi.by(:slider, :size, start: 0.5)), red.fade(every: 1, from: 0, to: 1).by(Asobi.by(:slider, "大きさ")),
              red.orbit(radius: 10, every: 4).by(Asobi.by(:slider, "trail length")),
              red.move(right: 20).spin(every: 4).when_pressed("1", toggle: true), red.bounce(every: 1, height: 20).when_pressed("1").sounding(:kick),
              red.move(right: 20).spin(every: 7).pulse(every: 1, to: 1.5).when_pressed("ArrowUp", toggle: true).sounding(:e4),
              red.fade(every: 1, from: 0, to: 1).by(Asobi.when_pressed("2", toggle: true)), red.drift(up: 10, every: 1).by(Asobi.when_pressed("a")),
              red.pulse(every: 0.5, to: 1.4).by(Asobi.on_beat(:music)), red.fade(every: 0.25, from: 0, to: 1).by(Asobi.on_beat),
              (gold.spin(every: 2) + red.pulse(every: 3, to: 2)).when_clicked(toggle: true).sounding(:pop),
              red.orbit(radius: 20, every: 2).trail(3).when_clicked(toggle: true),
              red.pulse.by(Asobi.when_pressed("2", toggle: true)).orbit(radius: 5, every: 2).trail(2),
              circle(3).repeat(4).in_row.bounce(every: 1).one_by_one.when_pressed("1", toggle: true),
              [red.pulse.by(Asobi.when_pressed("3", toggle: true))].to_art.animate(1) { |p, t| p.move(right: 10 * t) }].to_art.in_grid(4, gap: 8)
    clock_test = [ellipse(8, 4).move(right: 20).pulse(every: 11, to: 1.5).spin(every: 7),
                  dot.animate(7) { |d, t| d.colored(hsl(360 * t, 80, 50)) },
                  dot.animate(11) { |d, _t| [d, star.spin(every: 5).move(down: 10)] },
                  circle(6).repeat(5).in_row.bounce(every: 7).one_by_one, circle(6).orbit(radius: 15, every: 11).trail(3),
                  ellipse(8, 4).move(right: 15).spin(every: 7).by(:mouse_x), ellipse(8, 4).pulse(every: 11, to: 2).by(:mouse_y),
                  circle(6).pulse(every: 7, to: 1.8).when_clicked].to_art.in_grid(3, gap: 10)
    # the screen effects (DESIGN.md section 16, ④): numbers, and values of every source
    screen = { "screen-numbers" => reel(red.pulse, crt: true, chromatic: 0.35, feedback: 0, pixelated: 1, glitch: 0.5),
               "screen-values" => reel(red.spin.when_pressed("c", toggle: true), crt: true, pixelated: Asobi.by(:slider, :pix),
                                       feedback: 0.25, glitch: Asobi.on_beat(:music), chromatic: Asobi.when_pressed("c", toggle: true)),
               "screen-sources" => reel(dot, feedback: Asobi.by(:mouse_x), crt: Asobi.by(:mic, :low), glitch: Asobi.when_pressed("g"),
                                        chromatic: Asobi.when_pressed("x", toggle: true), pixelated: Asobi.by(:music, :pitch)),
               "screen-still" => reel(red, grain: true, glitch: Asobi.on_beat, crt: Asobi.by(:slider, :scan)),
               # OSC (DESIGN.md section 17), as the Ruby side writes it
               "screen-osc" => reel([red.pulse(every: 1, to: 2).by(Asobi.by(:osc, "/bass")),
                                     gold.flash(every: 0.5).on_osc("/kick").sounding(:kick),
                                     red.spin(every: 2).by(Asobi.by(:osc, "/dirt/play.1_x-Y", in: 1..0.5)),
                                     red.fade(every: 1, from: 0, to: 1).by(Asobi.on_osc("/hat"))].to_art.in_row(gap: 4),
                                    glitch: Asobi.on_osc("/kick"), crt: Asobi.by(:osc, "/note", in: 0..127)),
               # what a picture sends over OSC (DESIGN.md section 18): reactions, loops and send_osc
               "sends" => reel([red.pulse.when_clicked.sending("/note", 60), gold.pulse.when_pressed("a").sounding(:kick).sending("/note", 60),
                                red.spin.when_clicked(toggle: true).sending("/on", Asobi.by(:mouse_x), "piano", Asobi.by(:slider, :size)),
                                dot.repeat(4).in_row.flash(every: 2).one_by_one.sending("/step")].to_art.in_row(gap: 4),
                               sends: [Asobi::Sending.of(:change, "/cutoff", [Asobi.by(:slider, :cutoff), Asobi.on_osc("/hat")])]),
               # sums with a value (DESIGN.md section 18): curves in by and in the effects, and where words take numbers
               "sums" => reel([red.pulse(every: 1, to: 3).by(Asobi.by(:mic, :low) * 0.5), gold.spin(every: 2).by(1 - Asobi.by(:slider, :size)),
                               red.fade(every: 1, from: 0, to: 1).by((Asobi.by(:osc, "/note", in: 0..127)**2).clamp(0.1, 1)),
                               red.move(right: 10 + (Asobi.when_pressed("s", toggle: true) * 20)),
                               circle(4 + (Asobi.by(:mouse_x) * 8)).colored(hsl(Asobi.on_beat * 360, 90, 60)).spin.when_clicked].to_art.in_row(gap: 4),
                              glitch: Asobi.by(:mic, :low) * 0.5, crt: 1 - Asobi.on_osc("/kick"), feedback: Asobi.by(:slider, :size) * 2) }
    CanvasFuzz.moving_bases.merge("moving-clock-test" => reel(clock_test), "moving-values" => reel(values), **screen).transform_keys { "built-#{_1}" }
  end

  # A reel with every kind of thing in it, for test/web/canvas-check.js to break.
  def base_reel
    song = Asobi::Song.new(path: "song.wav", id: ID, volume: 0.5)
    photos = CanvasFuzz.with_photos { |lying, clear, logo| [lying.(20), logo.(9).colored(:gold), clear.(9).stroke(:navy, width: 1)] }
    reel([circle(8), rect(16, 10).rotate(20), ring(12, 4), text("hi", font: "Menlo, monospace"), text("ho", weight: :bold, spacing: 3), line(20).outlined(:navy, width: 2),
          circle(6).colored(from: :white, to: :navy, around: true),
          [circle(8), square(12).move(right: 10)].to_art.colored(from: :blue, to: :yellow).opacity(0.7).glowing(3)
                                                 .shadowed(2).blended(:multiply),
          circle(6).glowing(6, color: :gold).blurred(1), star(5, 8).colored(:gold).move(right: 10).kaleidoscope(3), *photos].to_art.in_row(gap: 4),
         grain: 0.2, code: "show it\n", controls: false, song:)
  end

  # canvas.rb's rule for one name, as Canvas.font writes it.
  def font_name?(name) = name.match?(Asobi::Canvas::FONT_NAME) && Asobi::Canvas.length(name) <= Asobi::Canvas::MAX_FONT

  # --- moving reels by hand (DESIGN.md section 16, "② で足すもの"), fields in
  # the order check.js copies them, with notes and bands. canvas.rb writes
  # both now; no word makes a band before ⑤ (by(:music, bands: n)), and
  # sounding's notes go from 23 to 108, not out to check.js's 0 and 127.
  # test_canvas_rb_writes_the_hand_written_nodes holds the two to the same
  # format, a note and a band too ---------------------------------------------

  MOVING_FUZZ = 2000
  MOVING_SEED = CanvasFuzz::SEED + 2

  # Colours crimson gold navy teal black; looks: two fills, a line,
  # shift_color's fill, its fill and line, its line, a gradient, a fill with
  # shift_color's line.
  MOVING_TABLES = JSON.parse(<<~JSON)
    {"colors": [[220, 20, 60, 1], [255, 215, 0, 1], [0, 0, 128, 1], [0, 128, 128, 1], [0, 0, 0, 1]],
     "gradients": [["linear", -10, 0, 10, 0, [0, 1]]],
     "looks": [{"fill": 0}, {"fill": 1}, {"stroke": 2, "width": 2}, {"fill_shift": true},
               {"fill_shift": true, "stroke_shift": true, "width": 1}, {"stroke_shift": true, "width": 3},
               {"fill_gradient": 0}, {"fill": 3, "stroke_shift": true, "width": 1}],
     "shapes": [["circle", 6], ["rect", -4, -4, 8, 8], ["text", "hi", 16, 0, "center", 0, 0], ["path", [0, 0, 0, 1, 10, 0, 4], "nonzero"]],
     "fonts": [["serif"]]}
  JSON

  # Every word with its numbers; shift looks under shift_color, in a shared
  # part (looked at where it is used) and in a window.
  MOVING_WORDS = JSON.parse(<<~JSON)
    {"shared": [["group", [["draw", 0, 3], ["draw", 3, 5]]]],
     "scene": ["group", [
       ["word", {"is": "spin", "every": 7}, ["move", 20, 0, ["draw", 0, 0]], [-26, -26, 52, 52]],
       ["word", {"is": "spin", "every": 4, "delay": 0.5, "clockwise": false}, ["draw", 1, 1], [-5.657, -5.657, 11.314, 11.314]],
       ["word", {"is": "pulse", "every": 1, "to": 1.5}, ["draw", 0, 6], [-9, -9, 18, 18]],
       ["word", {"is": "pulse", "every": 0.46875, "to": 0}, ["draw", 2, 1], [-8, -8, 16, 16]],
       ["word", {"is": "sway", "every": 2, "by": -10}, ["draw", 1, 2], [-5.5, -5.5, 11, 11]],
       ["word", {"is": "orbit", "every": 4, "radius": 0}, ["draw", 0, 0], [-6, -6, 12, 12]],
       ["word", {"is": "orbit", "every": 4, "radius": 40}, ["draw", 0, 0], [-46, -46, 92, 92]],
       ["word", {"is": "fade", "every": 2, "to": 0.2}, ["draw", 3, 2], [-1, -1, 12, 2]],
       ["word", {"is": "fade", "every": 2, "from": 0, "to": 1}, ["draw", 0, 1], [-6, -6, 12, 12]],
       ["word", {"is": "flash", "every": 0.5, "from": 0.15, "to": 1}, ["draw", 0, 1], [-6, -6, 12, 12]],
       ["word", {"is": "bounce", "every": 1, "height": -20}, ["draw", 0, 0], [-6, -6, 12, 32]],
       ["word", {"is": "drift", "every": 4, "dx": 40, "dy": -3.5}, ["draw", 0, 0], [-6, -9.5, 52, 15.5]],
       ["word", {"is": "shift_color", "every": 4, "from": 4, "to": 1}, ["group", [["draw", 0, 3], ["draw", 1, 4]]], [-6, -6, 12, 12]],
       ["word", {"is": "shift_color", "every": 3, "delay": 1, "from": 2, "to": 3}, ["use", 0], [-6, -6, 16, 12]],
       ["word", {"is": "shift_color", "every": 2, "from": 0, "to": 3},
        ["look", {"alpha": 0.5, "effects": [["clip", ["draw", 0, 3]]], "region": [-6, -6, 12, 12]}, ["draw", 1, 7]], [-6, -6, 12, 12]],
       ["word", {"is": "pulse", "every": 1, "to": 1.2},
        ["word", {"is": "spin", "every": 7}, ["move", 20, 0, ["draw", 0, 0]], [-26, -26, 52, 52]], [-31.2, -31.2, 62.4, 62.4]],
       ["word", {"is": "spin", "every": 1e-9}, ["draw", 1, 1], [0, 0, 0, 0]],
       ["word", {"is": "spin", "every": 4, "ease": "snap"}, ["draw", 0, 0], [-6, -6, 12, 12]],
       ["word", {"is": "spin", "every": 4, "delay": 1, "peak": 2, "ease": "bounce", "clockwise": false}, ["draw", 0, 0], [-6, -6, 12, 12]],
       ["word", {"is": "pulse", "every": 1, "ease": "linear", "to": 2, "height": 4}, ["draw", 0, 0], [-12, -24, 24, 48]],
       ["word", {"is": "pulse", "every": 1, "to": 1, "height": 0}, ["draw", 0, 0], [-6, -6, 12, 12]],
       ["word", {"is": "pulse", "every": 1, "ease": "smooth", "to": 0.5}, ["draw", 0, 6], [-9, -9, 18, 18]],
       ["word", {"is": "sway", "every": 2, "delay": 1.948425131496025, "ease": "snap", "by": 20}, ["draw", 0, 0], [-6, -6, 12, 12]],
       ["word", {"is": "orbit", "every": 4, "ease": "bounce", "radius": 10}, ["draw", 0, 0], [-16, -16, 32, 32]],
       ["word", {"is": "fade", "every": 2, "ease": "linear", "to": 0.2}, ["draw", 0, 0], [-6, -6, 12, 12]],
       ["word", {"is": "flash", "every": 0.5, "ease": "bounce", "from": 0.15, "to": 1}, ["draw", 0, 0], [-6, -6, 12, 12]],
       ["word", {"is": "bounce", "every": 1, "ease": "bounce", "height": 20}, ["draw", 0, 0], [-6, -26, 12, 32]],
       ["word", {"is": "drift", "every": 4, "ease": "snap", "dx": 10, "dy": 5}, ["draw", 0, 0], [-6, -6, 22, 17]],
       ["word", {"is": "shift_color", "every": 4, "ease": "bounce", "from": 4, "to": 1}, ["group", [["draw", 0, 3], ["draw", 1, 4]]], [-6, -6, 12, 12]],
       ["word", {"is": "shift_color", "every": 6, "from": 0, "to": 1, "more": [2]}, ["draw", 0, 3], [-6, -6, 12, 12]],
       ["word", {"is": "shift_color", "every": 8, "ease": "snap", "from": 4, "to": 1, "more": [2, 3, 0, 4]}, ["draw", 0, 3], [-6, -6, 12, 12]],
       ["word", {"is": "shift_color", "every": 3, "ease": "linear", "from": 4, "to": 1, "more": []}, ["draw", 0, 3], [-6, -6, 12, 12]]]]}
  JSON

  # Every turn with what it may have, bands, and a trail (later) of a shared part.
  MOVING_REACT = JSON.parse(<<~JSON)
    {"shared": [["group", [["draw", 0, 0], ["draw", 1, 1]]]],
     "scene": ["group", [
       ["react", {"turn": "click", "sound": "pop"}, ["word", {"is": "pulse", "every": 1, "to": 1.5},
         ["word", {"is": "spin", "every": 7}, ["move", 20, 0, ["draw", 0, 0]], [-26, -26, 52, 52]], [-39, -39, 78, 78]]],
       ["react", {"turn": "click"}, ["word", {"is": "flash", "every": 0.5, "from": 0, "to": 1}, ["draw", 0, 0], [-6, -6, 12, 12]]],
       ["react", {"turn": "hover", "note": 60}, ["word", {"is": "pulse", "every": 1, "to": 1.2}, ["draw", 1, 1], [-4.8, -4.8, 9.6, 9.6]]],
       ["react", {"turn": "key", "key": "a", "sound": "kick"}, ["word", {"is": "bounce", "every": 1, "height": 20}, ["draw", 0, 0], [-6, -26, 12, 32]]],
       ["react", {"turn": "key", "key": " "}, ["word", {"is": "spin", "every": 2}, ["draw", 1, 1], [-5.657, -5.657, 11.314, 11.314]]],
       ["react", {"turn": "key", "key": "ArrowUp", "note": 0}, ["word", {"is": "drift", "every": 1, "dx": 0, "dy": -10}, ["draw", 0, 0], [-6, -16, 12, 22]]],
       ["react", {"turn": "key", "note": 127}, ["word", {"is": "fade", "every": 1, "to": 0}, ["draw", 0, 0], [-6, -6, 12, 12]]],
       ["react", {"turn": "key", "key": "😀"}, ["word", {"is": "sway", "every": 1, "by": 30}, ["draw", 1, 1], [-5.657, -5.657, 11.314, 11.314]]],
       ["react", {"turn": "beat", "from": "mic"}, ["word", {"is": "flash", "every": 0.25, "from": 0, "to": 1}, ["draw", 0, 0], [-6, -6, 12, 12]]],
       ["react", {"turn": "beat", "from": "music", "sound": "snare"}, ["word", {"is": "pulse", "every": 0.5, "to": 2}, ["draw", 0, 0], [-12, -12, 24, 24]]],
       ["react", {"turn": "value", "from": "mouse_x"}, ["word", {"is": "spin", "every": 4, "peak": 2}, ["draw", 1, 1], [-5.657, -5.657, 11.314, 11.314]]],
       ["react", {"turn": "value", "from": "mouse_y"}, ["word", {"is": "pulse", "every": 1, "peak": 0.5, "to": 2}, ["draw", 0, 0], [-12, -12, 24, 24]]],
       ["react", {"turn": "value", "from": "mic", "what": "low"}, ["word", {"is": "pulse", "every": 1, "peak": 1, "to": 1.5}, ["draw", 0, 0], [-9, -9, 18, 18]]],
       ["react", {"turn": "value", "from": "music", "what": "pitch"}, ["word", {"is": "orbit", "every": 4, "peak": 4, "radius": 10}, ["draw", 0, 0], [-16, -16, 32, 32]]],
       ["react", {"turn": "value", "from": "music", "band": 7}, ["word", {"is": "fade", "every": 1, "peak": 0.5, "to": 0.1}, ["draw", 0, 0], [-6, -6, 12, 12]]],
       ["react", {"turn": "value", "from": "mic", "band": 0}, ["word", {"is": "bounce", "every": 1, "height": 5}, ["draw", 0, 0], [-6, -11, 12, 17]]],
       ["react", {"turn": "hover", "once": true, "sound": "hat"}, ["word", {"is": "bounce", "every": 1, "height": 20}, ["draw", 0, 0], [-6, -26, 12, 32]]],
       ["react", {"turn": "click", "sound": "bell"}, ["later", 0.25, ["use", 0]]],
       ["look", {"alpha": 0.5}, ["later", 0.5, ["use", 0]]]]],
     "values": {"bands": 8}}
  JSON

  # The frames table: a part without holes (one frame empty), a part with
  # holes (one under shift_color), a part with a frames node, a use and two
  # holes in a frame, and a part a shared part uses (a trail of frames).
  MOVING_FRAMES = JSON.parse(<<~JSON)
    {"shared": [["group", [["draw", 0, 0], ["draw", 1, 1]]], ["frames", 3, 2, 0, [-6, -6, 12, 12]]],
     "frames": [
       [[["move", 0, 0, ["draw", 0, 0]]], [["move", 1, 0, ["draw", 0, 0]]], []],
       [[["move", 0, -1, ["hole"]]], [["place", [0.5, 0, 0, 0.5, 0, 0], ["hole"]], ["draw", 1, 1]],
        [["word", {"is": "shift_color", "every": 1, "from": 0, "to": 1}, ["hole"], [-6, -6, 12, 12]]]],
       [[["frames", 0, 1, 0, [0, 0, 7, 6]], ["look", {"alpha": 0.5}, ["hole"]]], [["use", 0], ["hole"], ["hole"]]],
       [[["draw", 0, 0]], [["draw", 1, 0]]]],
     "scene": ["group", [
       ["frames", 0, 2, 0, [-6, -6, 13, 12]],
       ["frames", 1, 4, 0.5, [-10, -10, 20, 20], ["word", {"is": "spin", "every": 7}, ["draw", 1, 1], [-5.657, -5.657, 11.314, 11.314]]],
       ["word", {"is": "shift_color", "every": 2, "from": 0, "to": 1}, ["frames", 1, 4, 1, [-10, -10, 20, 20], ["draw", 0, 3]], [-10, -10, 20, 20]],
       ["frames", 2, 1, 0, [-8, -8, 16, 16], ["draw", 1, 0]],
       ["later", 0.1, ["use", 1]],
       ["react", {"turn": "click"}, ["frames", 0, 2, 0, [-6, -6, 13, 12]]]]]}
  JSON

  # One frames part as a template for frames nodes of their own delay and
  # child (one_by_one), frames merged (led_wall), and a preview (pending).
  MOVING_TEMPLATE = JSON.parse(<<~JSON)
    {"frames": [
       [[["move", 0, -1, ["hole"]]], [["move", 0, -2, ["hole"]]], [["move", 0, -3, ["hole"]]], [["move", 0, -2, ["hole"]]]],
       [[["move", -10, 0, ["draw", 0, 0]], ["move", 0, 0, ["draw", 0, 1]], ["move", 10, 0, ["draw", 0, 0]]],
        [["move", -10, 0, ["draw", 0, 1]], ["move", 0, 0, ["draw", 0, 0]], ["move", 10, 0, ["draw", 0, 1]]]]],
     "scene": ["group", [
       ["move", -20, 0, ["frames", 0, 2, 0, [-6, -9, 12, 15], ["draw", 0, 0]]],
       ["move", -10, 0, ["frames", 0, 2, 0.5, [-4, -7, 8, 11], ["draw", 1, 1]]],
       ["move", 0, 0, ["frames", 0, 2, 1, [-6, -9, 12, 15], ["draw", 0, 0]]],
       ["move", 10, 0, ["frames", 0, 2, 1.5, [-7.2, -10.2, 14.4, 17.4], ["word", {"is": "pulse", "every": 1, "to": 1.2}, ["draw", 0, 0], [-7.2, -7.2, 14.4, 14.4]]]],
       ["look", {"sheet": [0, -16, -6, 32, 12], "effects": [["glow", 1]], "region": [-20, -10, 40, 20]}, ["frames", 1, 2, 0, [-16, -6, 32, 12]]]]],
     "pending": true}
  JSON

  # Stage 3's fields (DESIGN.md section 16, "Canvas リール v1"), each where
  # it may be: sliders, toggles of a key (one key in two reacts, one in a
  # shared part used twice, and a key's react that is no toggle) and of a
  # click (in a frame, around its hole), a value of a key and of a beat, a
  # trail switched by a toggle, and a band; values in the order canvas.rb
  # writes them, a react's fields as check.js copies them (turn key from
  # slider beat what band toggle sound note). canvas.rb writes the toggles
  # of a key node for node (the test below holds two of them to it); a
  # value's words here have no peak, as Ruby writes them (built-moving-values
  # is Ruby's own).
  MOVING_VALUES = JSON.parse(<<~JSON)
    {"shared": [["react", {"turn": "key", "key": "2", "toggle": true}, ["word", {"is": "spin", "every": 3}, ["draw", 1, 1], [-5.657, -5.657, 11.314, 11.314]]],
                ["word", {"is": "orbit", "every": 2, "radius": 20}, ["draw", 0, 0], [-26, -26, 52, 52]]],
     "frames": [[[["move", 0, -1, ["react", {"turn": "click", "toggle": true}, ["hole"]]]], [["move", 0, -2, ["react", {"turn": "click", "toggle": true}, ["hole"]]]]]],
     "scene": ["group", [
       ["react", {"turn": "value", "slider": "size"}, ["word", {"is": "pulse", "every": 1, "to": 3}, ["draw", 0, 0], [-18, -18, 36, 36]]],
       ["react", {"turn": "value", "slider": "大きさ"}, ["word", {"is": "fade", "every": 1, "peak": 1, "from": 0, "to": 1}, ["draw", 0, 1], [-6, -6, 12, 12]]],
       ["react", {"turn": "value", "slider": "trail length"}, ["word", {"is": "orbit", "every": 4, "peak": 4, "radius": 10}, ["draw", 0, 0], [-16, -16, 32, 32]]],
       ["react", {"turn": "key", "key": "1", "toggle": true}, ["word", {"is": "spin", "every": 4}, ["move", 20, 0, ["draw", 0, 0]], [-26, -26, 52, 52]]],
       ["react", {"turn": "key", "key": "1", "sound": "kick"}, ["word", {"is": "bounce", "every": 1, "height": 20}, ["draw", 0, 0], [-6, -26, 12, 32]]],
       ["react", {"turn": "key", "key": "ArrowUp", "toggle": true, "note": 64}, ["word", {"is": "pulse", "every": 1, "to": 1.5},
         ["word", {"is": "spin", "every": 7}, ["move", 20, 0, ["draw", 0, 0]], [-26, -26, 52, 52]], [-39, -39, 78, 78]]],
       ["react", {"turn": "value", "key": "2", "toggle": true}, ["word", {"is": "fade", "every": 1, "from": 0, "to": 1}, ["draw", 0, 0], [-6, -6, 12, 12]]],
       ["react", {"turn": "value", "key": "a"}, ["word", {"is": "drift", "every": 1, "dx": 0, "dy": -10}, ["draw", 0, 0], [-6, -16, 12, 22]]],
       ["react", {"turn": "value", "beat": "music"}, ["word", {"is": "pulse", "every": 0.5, "to": 1.4}, ["draw", 0, 0], [-8.4, -8.4, 16.8, 16.8]]],
       ["react", {"turn": "value", "beat": "mic"}, ["word", {"is": "flash", "every": 0.25, "from": 0, "to": 1}, ["draw", 0, 0], [-6, -6, 12, 12]]],
       ["react", {"turn": "click", "toggle": true, "sound": "pop"}, ["group", [
         ["word", {"is": "spin", "every": 2}, ["draw", 1, 1], [-5.657, -5.657, 11.314, 11.314]],
         ["word", {"is": "pulse", "every": 3, "to": 2}, ["draw", 0, 0], [-12, -12, 24, 24]]]]],
       ["react", {"turn": "click", "toggle": true}, ["group", [["use", 1], ["later", 0.1, ["use", 1]], ["look", {"alpha": 0.5}, ["later", 0.2, ["use", 1]]]]]],
       ["react", {"turn": "value", "from": "music", "band": 3}, ["word", {"is": "pulse", "every": 1, "peak": 1, "to": 1.5}, ["draw", 0, 0], [-9, -9, 18, 18]]],
       ["frames", 0, 2, 0, [-6, -8, 12, 14], ["word", {"is": "spin", "every": 7}, ["draw", 1, 1], [-5.657, -5.657, 11.314, 11.314]]],
       ["use", 0],
       ["move", 10, 0, ["use", 0]]]],
     "values": {"sliders": ["size", "大きさ", "trail length"], "toggles": ["1", "ArrowUp", "2"], "bands": 4}}
  JSON

  # The screen effects (DESIGN.md section 16, ④ の細部), each of the five:
  # a number, a slider only an effect uses, a beat, a switch only an effect
  # uses, and a sound's part; the picture's own slider and switch besides.
  MOVING_SCREEN = JSON.parse(<<~JSON)
    {"scene": ["group", [
       ["react", {"turn": "value", "slider": "size"}, ["word", {"is": "pulse", "every": 1, "to": 3}, ["draw", 0, 0], [-18, -18, 36, 36]]],
       ["react", {"turn": "key", "key": "1", "toggle": true}, ["word", {"is": "spin", "every": 4}, ["move", 20, 0, ["draw", 0, 0]], [-26, -26, 52, 52]]]]],
     "values": {"sliders": ["size", "pix"], "toggles": ["1", "c"]},
     "screen": {"feedback": 0.25, "pixelated": {"turn": "value", "slider": "pix"}, "glitch": {"turn": "value", "beat": "music"},
                "chromatic": {"turn": "value", "key": "c", "toggle": true}, "crt": {"turn": "value", "from": "mic", "what": "low"}}}
  JSON

  # 0.5.0's curves (DESIGN.md section 18): what a sum makes of a value, after
  # its source's fields and before a toggle, for a value of every source, in a
  # frame's react and in screen effects. Straight, it is 2 numbers; else 61
  # (built-sums has some). And where its sliders start.
  MOVING_CURVES = JSON.parse(<<~JSON)
    {"frames": [[[["move", 0, -1, ["react", {"turn": "value", "from": "mouse_y", "curve": [0.5, 1]}, ["hole"]]]], [["move", 0, -2, ["draw", 0, 0]]]]],
     "scene": ["group", [
       ["react", {"turn": "value", "slider": "size", "curve": [1, 0]}, ["word", {"is": "pulse", "every": 1, "to": 3}, ["draw", 0, 0], [-18, -18, 36, 36]]],
       ["react", {"turn": "value", "from": "mic", "what": "low", "curve": [0, 0.25, 1]}, ["word", {"is": "spin", "every": 4}, ["draw", 1, 1], [-5.657, -5.657, 11.314, 11.314]]],
       ["react", {"turn": "value", "from": "music", "band": 1, "curve": [0.25, 0.25]}, ["word", {"is": "fade", "every": 1, "from": 0, "to": 1}, ["draw", 0, 0], [-6, -6, 12, 12]]],
       ["react", {"turn": "value", "key": "1", "curve": [0.2, 0.8], "toggle": true}, ["word", {"is": "bounce", "every": 1, "height": 20}, ["draw", 0, 0], [-6, -26, 12, 32]]],
       ["react", {"turn": "value", "beat": "mic", "curve": [0, 0, 1]}, ["word", {"is": "pulse", "every": 1, "to": 2}, ["draw", 0, 0], [-12, -12, 24, 24]]],
       ["react", {"turn": "value", "osc": "/note", "lo": 0, "hi": 127, "curve": [1, 0.5]}, ["word", {"is": "pulse", "every": 1, "to": 2}, ["draw", 0, 0], [-12, -12, 24, 24]]],
       ["react", {"turn": "value", "osc": "/kick", "hit": true, "curve": [0, 1, 0]}, ["word", {"is": "pulse", "every": 1, "to": 2}, ["draw", 0, 0], [-12, -12, 24, 24]]],
       ["frames", 0, 2, 0, [-6, -8, 12, 14], ["word", {"is": "spin", "every": 7}, ["draw", 1, 1], [-5.657, -5.657, 11.314, 11.314]]]]],
     "values": {"sliders": ["size", "dirt"], "starts": [0.5, 0], "toggles": ["1"], "bands": 4, "osc": ["/note", "/kick"]},
     "screen": {"glitch": {"turn": "value", "slider": "dirt", "curve": [0, 0.5]}, "crt": {"turn": "value", "from": "mouse_x", "curve": [1, 0.75, 0.5]}}}
  JSON

  # 0.5.0's sends (DESIGN.md section 18): what a click, a key, an address and
  # a switch send (the message two of them share, one with values of the
  # mouse and of a slider), a loop's, and a send_osc's, with a slider, a
  # switch, a band and an address only it uses. A send comes last in a react.
  MOVING_SENDS = JSON.parse(<<~JSON)
    {"scene": ["group", [
       ["react", {"turn": "click", "send": 0}, ["word", {"is": "pulse", "every": 1, "to": 2}, ["draw", 0, 0], [-12, -12, 24, 24]]],
       ["react", {"turn": "key", "key": "a", "sound": "kick", "send": 1}, ["word", {"is": "spin", "every": 4}, ["draw", 1, 1], [-5.657, -5.657, 11.314, 11.314]]],
       ["react", {"turn": "osc", "osc": "/kick", "note": 60, "send": 0}, ["word", {"is": "bounce", "every": 1, "height": 20}, ["draw", 0, 0], [-6, -26, 12, 32]]],
       ["react", {"turn": "click", "toggle": true, "send": 1}, ["word", {"is": "fade", "every": 1, "from": 0, "to": 1}, ["draw", 0, 0], [-6, -6, 12, 12]]],
       ["react", {"turn": "value", "slider": "size"}, ["word", {"is": "pulse", "every": 1, "to": 3}, ["draw", 0, 0], [-18, -18, 36, 36]]],
       ["word", {"is": "spin", "every": 2}, ["draw", 1, 1], [-5.657, -5.657, 11.314, 11.314]]]],
     "sends": [["/note"], ["/at.2_x-Y", {"turn": "value", "from": "mouse_x"}, {"turn": "value", "slider": "size"}], ["/step"],
               ["/cutoff", {"turn": "value", "slider": "cutoff"}, {"turn": "value", "key": "c", "toggle": true},
                {"turn": "value", "from": "mic", "band": 3}, {"turn": "value", "osc": "/fader", "lo": 0, "hi": 127}]],
     "values": {"sliders": ["size", "cutoff"], "toggles": ["c"], "bands": 4, "osc": ["/kick", "/fader"]}}
  JSON

  # 0.4.1's OSC (DESIGN.md section 17): by(:osc) with and without in: (127..0
  # the other way, numbers of a Float), on_osc as a value and as a screen
  # effect, turn "osc" reacts with a sound, a note and none, an address of every
  # character an address may have, one only an effect uses; values.osc as Ruby
  # writes it (after sliders), each react's fields in check.js's order (turn key
  # from slider beat what band osc lo hi hit toggle sound note). Written by hand
  # until the Ruby side makes them (its reels are held to these where the parts meet).
  MOVING_OSC = JSON.parse(<<~JSON)
    {"scene": ["group", [
       ["react", {"turn": "value", "osc": "/bass"}, ["word", {"is": "pulse", "every": 1, "to": 2}, ["draw", 0, 0], [-12, -12, 24, 24]]],
       ["react", {"turn": "value", "osc": "/note", "lo": 0, "hi": 127}, ["word", {"is": "spin", "every": 4}, ["draw", 1, 1], [-5.657, -5.657, 11.314, 11.314]]],
       ["react", {"turn": "value", "osc": "/fader", "lo": 1, "hi": 0.5}, ["word", {"is": "fade", "every": 1, "from": 0, "to": 1}, ["draw", 0, 0], [-6, -6, 12, 12]]],
       ["react", {"turn": "value", "osc": "/kick", "hit": true}, ["word", {"is": "flash", "every": 0.5, "from": 0, "to": 1}, ["draw", 0, 0], [-6, -6, 12, 12]]],
       ["react", {"turn": "osc", "osc": "/kick", "sound": "kick"}, ["word", {"is": "pulse", "every": 0.5, "to": 1.4}, ["draw", 0, 0], [-8.4, -8.4, 16.8, 16.8]]],
       ["react", {"turn": "osc", "osc": "/snare", "note": 60}, ["word", {"is": "bounce", "every": 1, "height": 20}, ["draw", 0, 0], [-6, -26, 12, 32]]],
       ["react", {"turn": "osc", "osc": "/dirt/play.1_x-Y"}, ["word", {"is": "spin", "every": 2}, ["draw", 1, 1], [-5.657, -5.657, 11.314, 11.314]]],
       ["react", {"turn": "value", "slider": "size"}, ["word", {"is": "pulse", "every": 1, "to": 3}, ["draw", 0, 0], [-18, -18, 36, 36]]]]],
     "values": {"sliders": ["size"], "osc": ["/bass", "/note", "/fader", "/kick", "/snare", "/dirt/play.1_x-Y", "/crt"]},
     "screen": {"glitch": {"turn": "value", "osc": "/kick", "hit": true}, "crt": {"turn": "value", "osc": "/crt", "lo": -1.5, "hi": 1.5}}}
  JSON

  # 0.6.0's MIDI (DESIGN.md section 19): a knob, a key's strength and the
  # pitch as values, on one channel and on any; a pad as a value that falls and
  # as a switch; turn "midi" reacts with a sound, a note, a switch and none, of
  # one pad and of any; one name only an effect uses. values.midi as Ruby writes
  # it (last), the switches among the toggles.
  MOVING_MIDI = JSON.parse(<<~JSON)
    {"scene": ["group", [
       ["react", {"turn": "value", "midi": "cc:21"}, ["word", {"is": "pulse", "every": 1, "to": 2}, ["draw", 0, 0], [-12, -12, 24, 24]]],
       ["react", {"turn": "value", "midi": "note:127@16", "curve": [1, 0]}, ["word", {"is": "spin", "every": 4}, ["draw", 1, 1], [-5.657, -5.657, 11.314, 11.314]]],
       ["react", {"turn": "value", "midi": "pitch"}, ["word", {"is": "fade", "every": 1, "from": 0, "to": 1}, ["draw", 0, 0], [-6, -6, 12, 12]]],
       ["react", {"turn": "value", "midi": "note:36", "hit": true}, ["word", {"is": "flash", "every": 0.5, "from": 0, "to": 1}, ["draw", 0, 0], [-6, -6, 12, 12]]],
       ["react", {"turn": "value", "midi": "note:40", "hit": true, "toggle": true}, ["word", {"is": "fade", "every": 1, "from": 0, "to": 1}, ["draw", 0, 0], [-6, -6, 12, 12]]],
       ["react", {"turn": "midi", "midi": "note:36", "sound": "kick"}, ["word", {"is": "pulse", "every": 0.5, "to": 1.4}, ["draw", 0, 0], [-8.4, -8.4, 16.8, 16.8]]],
       ["react", {"turn": "midi", "midi": "note:*@10", "note": 60}, ["word", {"is": "bounce", "every": 1, "height": 20}, ["draw", 0, 0], [-6, -26, 12, 32]]],
       ["react", {"turn": "midi", "midi": "cc:41", "toggle": true}, ["word", {"is": "spin", "every": 2}, ["draw", 1, 1], [-5.657, -5.657, 11.314, 11.314]]],
       ["react", {"turn": "midi", "midi": "note:*"}, ["word", {"is": "spin", "every": 2}, ["draw", 1, 1], [-5.657, -5.657, 11.314, 11.314]]],
       ["react", {"turn": "value", "slider": "size"}, ["word", {"is": "pulse", "every": 1, "to": 3}, ["draw", 0, 0], [-18, -18, 36, 36]]]]],
     "values": {"sliders": ["size"], "toggles": ["note:40", "cc:41"], "midi": ["cc:21", "note:127@16", "pitch", "note:36", "note:40", "note:*@10", "cc:41", "note:*", "cc:0@1"]},
     "screen": {"glitch": {"turn": "value", "midi": "note:36", "hit": true}, "crt": {"turn": "value", "midi": "cc:0@1"}}}
  JSON

  # 0.5.0's items (DESIGN.md section 18, "コマの新しい書き方:リール"): a track wherever one may be (a node, every table,
  # a shared part), items born and gone in turn, and everything else a frame may hold among them; a part of whole
  # frames, one with nothing in it and one its numbers go between. Tracks 0 to 11 are 4 numbers, 12 and 13 are 3,
  # 14 is 2, and no item uses the last.
  def self.track(*numbers, way: 1, unit: 1000) = WholeReel.text(numbers.map { (_1 * unit).round }, way:, unit:)

  MOVING_ITEMS = {
    "tracks" => [track(10, 10.5, 11, 11.5), track(-3, 0, 3.25, 2, way: 0), track(220, 221, 0, 255, unit: 1), track(0.2, 0.4, 0.6, 0.8),
                 track(0, 0.5, 1, 0.5), track(1, 1, 1, 1, way: 2), track(255, 255, 255, 255, unit: 1, way: 0), track(6, 5, 4, 3, way: 2),
                 track(-30, -31, -32, -40), track(60, 62, 64, 80), track(0.001, 2_147_483.647, 0.001, 3), track(0, 0, 0, 0),
                 track(0, 0.25, 0.5, way: 2), track(4, 2, 8), track(-2_147_483.648, 2_147_483.647, way: 0), track(7)]
  }.merge(JSON.parse(<<~JSON)).freeze
    {"colors": [[220, 20, 60, 1], [255, 215, 0, 1], [0, 0, 128, 1], [0, 128, 128, 1], [0, 0, 0, 1], [[2], 0, [6], [4]], [1, 2, 3, [3]]],
     "gradients": [["linear", -10, 0, 10, 0, [0, 1]], ["linear", [1], [8], [9], 0, [0, 5, 1]], ["radial", [1], 0, [7], [0, 1]], ["linear", 0, 0, 9, 9, [6, 6]]],
     "looks": [{"fill": 0}, {"fill": 1}, {"stroke": 2, "width": 2}, {"fill_shift": true}, {"fill": 5}, {"fill": 5, "stroke": 6, "width": [7]},
               {"stroke_gradient": 1, "width": [0]}, {"fill_gradient": 2, "stroke_shift": true, "width": [5]}, {"fill_gradient": 3},
               {"own": true, "stroke": 5, "width": [7]}],
     "images": [{"id": "0123456789ab", "src": "/image/0123456789ab", "turn": 6}],
     "shapes": [["circle", 6], ["rect", -4, -4, 8, 8], ["circle", [0]], ["ellipse", [7], 3], ["rect", [1], [8], [9], [9]],
                ["path", [0, [1], [8], 1, 10, [0], 2, [1], 1, 2, [1], 3, [7], 3, [1], [1], 0, [11], 4], "evenodd"],
                ["text", "hi", [7], 0, "center", [1], [8]], ["circle", [13]], ["image", 0, [9], [7]], ["text", "ho", [7], 0, "center", 0, 0, [9], [8]]],
     "fonts": [["serif"]],
     "shared": [["group", [["draw", 0, 0], ["draw", 1, 1]]], ["move", [1], 0, ["group", [["draw", 2, 4], ["draw", 0, 0]]]], ["use", 1], ["draw", 7, 0]],
     "frames": [
       {"n": 4, "items": [
         [0, 3, ["draw", 2, 0]], [0, 3, ["draw", 0, 5]], [1, 3, ["move", [12], -2, ["draw", 7, 1]]], [0, 0, ["draw", 0, 0]], [3, 3, ["draw", 0, 1]],
         [0, 3, ["place", [[4], [1], 0, [5], [8], 5], ["group", [["draw", 3, 6], ["move", [1], [8], ["draw", 4, 2]], ["draw", 6, 8], ["draw", 9, 0]]]]],
         [0, 3, ["look", {"alpha": [3], "sheet": [1, [8], [8], [9], [9]], "effects": [["glow", [7]], ["glow", [4], 5], ["shadow", [1], [1], [7], 6], ["clip", ["draw", 5, 4]]],
                          "blend": "screen", "region": [[8], [8], [9], [9]]}, ["draw", 5, 1]]],
         [0, 3, ["look", {"effects": [["blur", [7]], ["tile", ["move", [1], 0, ["draw", 2, 0]]]], "region": [-20, [8], 40, 60]}, ["tiles", [["draw", 2, 4], ["draw", 0, 0]]]]],
         [0, 3, ["word", {"is": "spin", "every": 2}, ["move", [1], 0, ["draw", 2, 4]], [-20, -20, 40, 40]]],
         [0, 3, ["word", {"is": "shift_color", "every": 4, "from": 0, "to": 1}, ["draw", 2, 7], [-20, -20, 40, 40]]],
         [0, 3, ["react", {"turn": "click", "sound": "pop"}, ["word", {"is": "pulse", "every": 1, "to": 1.5}, ["draw", 2, 0], [-20, -20, 40, 40]]]],
         [0, 3, ["later", 0.1, ["use", 2]]], [0, 3, ["use", 1]], [1, 3, ["use", 3]], [2, 3, ["use", 0]], [1, 2, ["move", [14], 0, ["draw", 0, 0]]],
         [0, 3, ["draw", 8, 9]], [0, 3, ["look", {"effects": [["clip", ["draw", 8, 5]]], "region": [-40, -3, 80, 6]}, ["draw", 2, 0]]]]},
       [[["draw", 0, 0]], [], [["draw", 1, 1], ["draw", 0, 0]]],
       {"n": 3, "items": []},
       {"n": 4, "items": [
         [0, 3, ["move", [1], 0, ["hole"]]], [0, 1, ["hole"]], [2, 3, ["place", [0.5, 0, 0, 0.5, [14], 0], ["hole"]]],
         [0, 3, ["frames", 0, 2, 0, [-60, -60, 120, 120]]]]},
       {"n": 5, "items": [
         [1, 4, ["frames", 3, 4, 0.5, [-90, -90, 180, 180], ["move", [1], 0, ["draw", 2, 4]]]], [0, 4, ["frames", 1, 1, 0, [-6, -6, 12, 12]]]]},
       {"n": 2, "items": [[0, 1, ["move", [14], 0, ["draw", 0, 0]]]], "between": true}],
     "scene": ["group", [
       ["frames", 4, 6, 0, [-99, -99, 198, 198]],
       ["frames", 0, 2, 0.5, [-60, -60, 120, 120]],
       ["frames", 2, 1, 0, [0, 0, 1, 1]],
       ["react", {"turn": "value", "from": "music", "what": "low"}, ["frames", 5, 1, 0, [-50, -50, 100, 100]]]]]}
  JSON

  # 0.6.0's loops in beats (DESIGN.md section 19) beside loops in seconds: a
  # word's every, delay and peak, a frames node's every and delay, and the
  # tempo they follow, its address declared with the reacts'.
  MOVING_BEATS = JSON.parse(<<~JSON)
    {"tempo": {"bpm": 120, "osc": "/beat"},
     "frames": [[[["move", 0, -1, ["hole"]]], [["move", 0, -2, ["hole"]]]], [[["draw", 0, 0]], [["draw", 1, 0]]]],
     "scene": ["group", [
       ["word", {"is": "spin", "every": {"beats": 8}}, ["move", 20, 0, ["draw", 0, 0]], [-26, -26, 52, 52]],
       ["word", {"is": "pulse", "every": {"beats": 1}, "delay": 0.25, "to": 1.5}, ["draw", 0, 0], [-9, -9, 18, 18]],
       ["word", {"is": "spin", "every": 7}, ["word", {"is": "sway", "every": {"beats": 0.5}, "by": 10}, ["draw", 1, 1], [-6, -6, 12, 12]], [-6, -6, 12, 12]],
       ["react", {"turn": "value", "slider": "size"}, ["word", {"is": "pulse", "every": {"beats": 2}, "peak": 1, "to": 3}, ["draw", 0, 0], [-18, -18, 36, 36]]],
       ["react", {"turn": "key", "key": "1", "toggle": true}, ["group", [["word", {"is": "bounce", "every": {"beats": 1}, "height": 20}, ["draw", 0, 0], [-6, -26, 12, 32]],
                                                                       ["word", {"is": "pulse", "every": 3, "to": 2}, ["draw", 0, 0], [-12, -12, 24, 24]]]]],
       ["frames", 0, {"beats": 4}, 0.5, [-6, -9, 12, 15], ["draw", 0, 0]],
       ["frames", 1, {"beats": 3}, 0, [-6, -6, 12, 12]],
       ["later", 0.1, ["word", {"is": "orbit", "every": {"beats": 4}, "radius": 10}, ["draw", 0, 0], [-16, -16, 32, 32]]]]],
     "values": {"sliders": ["size"], "toggles": ["1"], "osc": ["/beat"]}}
  JSON

  # A moving reel in the order canvas.rb writes it: { name => reel }.
  def moving_reels
    { "words" => MOVING_WORDS, "react" => MOVING_REACT, "frames" => MOVING_FRAMES, "template" => MOVING_TEMPLATE,
      "values" => MOVING_VALUES, "screen" => MOVING_SCREEN, "osc" => MOVING_OSC, "sends" => MOVING_SENDS,
      "curves" => MOVING_CURVES, "items" => MOVING_ITEMS, "beats" => MOVING_BEATS, "midi" => MOVING_MIDI }.transform_values do |parts|
      reel = { "asobi" => "canvas", "v" => 1, "view" => [-40, -40, 80, 80], "background" => [255, 255, 255, 1], "fps" => 60 }
      %w[tempo tracks images].each { reel[_1] = parts[_1] if parts[_1] }
      reel.merge!(MOVING_TABLES, parts.slice(*MOVING_TABLES.keys), "shared" => parts.fetch("shared", []))
      reel["frames"] = parts["frames"] if parts["frames"]
      reel["scene"] = parts["scene"]
      %w[sends values screen].each { reel[_1] = parts[_1] if parts[_1] }
      reel.merge!("code" => nil, "error" => nil)
      reel["pending"] = true if parts["pending"]
      reel
    end
  end

  # What a change puts in a moving reel, besides CanvasFuzz's: the moving
  # reels' words, numbers at their limits and their nodes.
  MOVING_ODD = ["hole", "frames", "word", "react", "later", "shift_color", "spin", "click", "key", "beat", "value", "mic",
                "music", "mouse_x", "low", "pitch", "pop", "ArrowUp", "😀", 3_600, 3_601, 64, 65, 127, 128, 1e-9, ["hole"],
                ["later", 1, ["draw", 0, 0]], ["frames", 0, 1, 0, [0, 0, 1, 1]], { "is" => "spin", "every" => 1 },
                { "turn" => "value", "from" => "mic", "band" => 0 }, { "bands" => 8 },
                true, "size", "大きさ", "1", ["size"], ["1", "ArrowUp"], { "turn" => "value", "slider" => "size" },
                { "turn" => "key", "key" => "1", "toggle" => true }, { "turn" => "click", "toggle" => true },
                { "turn" => "hover", "once" => true }, { "turn" => "value", "beat" => "music" }, { "sliders" => ["size"] },
                { "toggles" => ["1"] },
                { "crt" => 0.6 }, { "glitch" => { "turn" => "value", "beat" => "mic" } }, 0.5, 1.5, -0.5,
                "osc", "/kick", "/bass", ["/kick"], { "turn" => "osc", "osc" => "/kick" }, { "turn" => "value", "osc" => "/bass" },
                { "turn" => "value", "osc" => "/note", "lo" => 0, "hi" => 127 }, { "turn" => "value", "osc" => "/kick", "hit" => true },
                { "osc" => ["/kick"] }, { "glitch" => { "turn" => "value", "osc" => "/kick", "hit" => true } },
                [["/note"]], ["/note", { "turn" => "value", "slider" => "size" }], { "turn" => "click", "send" => 0 },
                [1, 0], Array.new(61, 0.5), { "turn" => "value", "slider" => "size", "curve" => [0, 0.5] },
                [0.5], [0, 1, 0.33333], { "sliders" => ["size"], "starts" => [0.5] },
                [0], [1], [12], [15], "1fy+[8[8[8", "2!V-!", "4a-! $", "1! ", "1f", "0\"", { "n" => 1, "items" => [] }, [0, 0, ["draw", 0, 0]],
                { "n" => 4, "items" => [[0, 3, ["draw", 2, 0]]], "between" => true }, ["move", [1], 0, ["draw", 0, 0]],
                { "beats" => 1 }, { "beats" => 0.25 }, { "beats" => 0 }, { "bpm" => 120 }, { "bpm" => 60, "osc" => "/beat" }, { "bpm" => 60, "midi" => "clock" },
                { "bpm" => 60, "key" => "t" }, "clock", "/beat",
                "cc:21", "note:36", "note:*", "pitch", "cc:128", ["cc:21"], { "midi" => ["cc:21"] }, { "turn" => "midi", "midi" => "note:36" }, { "turn" => "midi", "midi" => "cc:41", "toggle" => true },
                { "turn" => "value", "midi" => "cc:21" }, { "turn" => "value", "midi" => "note:36", "hit" => true }].freeze
  MOVING_KEYS = %w[fill_shift stroke_shift is every delay peak clockwise turn key from what band sound note values pending
                   frames slider toggle beat sliders toggles screen feedback pixelated glitch chromatic crt osc lo hi hit
                   sends send curve starts tracks n items between tempo bpm beats midi].freeze

  # Moving reels broken at random: half by CanvasFuzz, half with one of the
  # above put in somewhere (and now and then one of CanvasFuzz's changes).
  def moving_cases
    random = Random.new(MOVING_SEED)
    bases = moving_reels.merge(CanvasFuzz.moving_bases.transform_keys { "built-#{_1}" })
    CanvasFuzz.cases(bases, count: MOVING_FUZZ / 2, seed: MOVING_SEED) + Array.new(MOVING_FUZZ / 2) do
      reel = CanvasFuzz.copy(bases.values.sample(random:))
      places = [reel]
      places.each { |v| places.concat((v.is_a?(Hash) ? v.values : v).select { _1.is_a?(Array) || _1.is_a?(Hash) }) }
      place = places.sample(random:)
      odd = CanvasFuzz.copy(MOVING_ODD.sample(random:))
      if place.is_a?(Hash) then place[random.rand(2).zero? ? MOVING_KEYS.sample(random:) : place.keys.sample(random:)] = odd
      elsif !place.empty? then place[random.rand(place.size)] = odd
      end
      CanvasFuzz.change(reel, random) if random.rand(3).zero?
      JSON.generate(reel)
    end
  end

  def write_cases(dir)
    FileUtils.mkdir_p(File.join(dir, "good"))
    good_reels(dir).each { |name, r| File.write(File.join(dir, "good", "#{name}.json"), Asobi::Reel.json(r)) }
    moving_reels.each { |name, r| File.write(File.join(dir, "good", "moving-#{name}.json"), JSON.generate(r)) }
    File.write(File.join(dir, "whole.json"), JSON.generate(WholeReel.of(moving_reels.fetch("items"))))
    File.write(File.join(dir, "base.json"), Asobi::Reel.json(base_reel))
    File.write(File.join(dir, "fonts.json"), JSON.generate(FONT_NAMES.map { [_1, font_name?(_1)] }))
    File.write(File.join(dir, "sliders.json"), JSON.generate(SLIDER_NAMES))
    File.write(File.join(dir, "cases.jsonl"), "#{CanvasFuzz.cases(CanvasFuzz.bases).join("\n")}\n")
    File.write(File.join(dir, "moving.jsonl"), "#{moving_cases.join("\n")}\n")
    File.write(File.join(dir, "values.jsonl"), "#{CanvasFuzz.values_cases(count: VALUES_FUZZ).join("\n")}\n")
    File.write(File.join(dir, "items.jsonl"), "#{CanvasFuzz.items_cases(count: ITEMS_FUZZ).join("\n")}\n")
    File.write(File.join(dir, "beats.jsonl"), "#{CanvasFuzz.beats_cases(count: BEATS_FUZZ).join("\n")}\n")
  end

  def run_check(node_path)
    dir = ENV["ASOBI_CHECK_CASES"] ? File.expand_path(ENV["ASOBI_CHECK_CASES"]) : Dir.mktmpdir("asobi-check")
    write_cases(dir)
    out, err, status = within(WAIT, node_path, SCRIPT, CHECK, dir, *MORE.select { File.directory?(_1) })
    assert status.success?, err
    JSON.parse(out)
  ensure
    FileUtils.rm_rf(dir) if dir && !ENV["ASOBI_CHECK_CASES"]
  end

  # Open3.capture3 that stops the command after +seconds+.
  def within(seconds, *command)
    Open3.popen3(*command) do |stdin, stdout, stderr, wait|
      stdin.close
      out = Thread.new { stdout.read }
      err = Thread.new { stderr.read }
      unless wait.join(seconds)
        Process.kill("KILL", wait.pid)
        flunk "#{File.basename(command[1])} ran for more than #{seconds} s"
      end
      [out.value.force_encoding(Encoding::UTF_8), err.value.force_encoding(Encoding::UTF_8), wait.value]
    end
  end

  # --- the answers --------------------------------------------------------------

  def test_the_limits_are_canvas_rb_s
    limits = answers["limits"]
    assert_equal Asobi::Canvas::MAX_NODES, limits["MAX_NODES"]
    assert_equal Asobi::Canvas::MAX_DEPTH, limits["MAX_DEPTH"]
    assert_equal Asobi::Canvas::MAX_CHARS, limits["MAX_CHARS"]
    assert_equal Asobi::Canvas::MAX_WORK, limits["MAX_WORK"]
    assert_equal Asobi::Canvas::MAX_TEXT, limits["MAX_TEXT"]
    assert_equal Asobi::Canvas::MAX_FONT, limits["MAX_FONT"]
    assert_equal Asobi::Canvas::MAX_NAMES, limits["MAX_NAMES"]
    biggest_song = "data:audio/mpeg;base64,".size + ((Asobi::Song::EMBED_LIMIT + 2) / 3 * 4)
    assert_operator limits["MAX_SONG"], :>=, biggest_song, "a song as big as a saved page takes fits"
    biggest_photo = "data:image/svg+xml;base64,".size + ((Asobi::ImageFile::LIMIT + 2) / 3 * 4)
    assert_operator limits["MAX_IMAGE"], :>=, biggest_photo, "a photo as big as image takes fits"
    assert_equal Asobi::Canvas::MAX_FRAMES, limits["MAX_FRAMES"]
    assert_equal Asobi::Canvas::MAX_ALL_FRAMES, limits["MAX_ALL_FRAMES"]
    assert_equal Asobi::Canvas::MAX_TRACKED, limits["MAX_TRACKED"]
    assert_equal Asobi::Canvas::MAX_BANDS, limits["MAX_BANDS"]
    assert answers["frozen"], "AsobiCheck cannot be changed"
  end

  def test_every_reel_asobi_makes_passes_as_it_is
    good = answers["good"]
    assert_equal pictures.size + 16 + built_moving_reels.size + moving_reels.size, good["count"]
    assert_empty good["refused"]
    assert_empty good["changed"], "the copy is the same reel"
    assert_empty good["shared"], "the copy is made of fresh plain objects"
  end

  def test_broken_reels_are_refused_and_nothing_else_breaks
    attacks = answers["attacks"]
    assert_operator attacks["count"], :>=, 200
    assert_empty attacks["broken"], "every attack could be made from base.json"
    assert_empty attacks["passed"]
    assert_empty attacks["odd"], "refused with AsobiCheckError, nothing else"
    assert_operator attacks["slowest"], :<, 1000, "ms"
    refute answers["polluted"], "Object.prototype and Array.prototype as they were"
  end

  # A group with one node is a group (0.5.3); tiles and an empty group are not.
  def test_a_group_of_one_passes
    script = <<~JS
      const AsobiCheck = require(process.argv[1]), reel = JSON.parse(require("fs").readFileSync(0, "utf8")), out = [];
      for (const scene of [["group", [["draw", 0, 0]]], ["group", [["group", [["draw", 0, 0]]]]], ["tiles", [["draw", 0, 0]]], ["move", 1, 1, ["group", []]]])
        try { out.push(JSON.stringify(AsobiCheck.reel({ ...reel, scene }).scene) === JSON.stringify(scene)); } catch (e) { out.push(e.message); }
      console.log(JSON.stringify(out));
    JS
    out, err, status = capture3_utf8(node, "-e", script, CHECK, stdin_data: JSON.generate(Asobi::Reel.of(circle, renderer: :canvas)))
    assert status.success?, err
    assert_equal [true, true, "Canvas reel: bad tiles", "Canvas reel: bad group"], JSON.parse(out)
  end

  def test_broken_moving_reels_are_refused
    moving = answers["moving"]
    assert_operator moving["count"], :>=, 250
    assert_empty moving["broken"], "every attack could be made from its moving reel"
    assert_empty moving["passed"]
    assert_empty moving["odd"], "refused with AsobiCheckError, nothing else"
    assert_operator moving["slowest"], :<, 1000, "ms"
  end

  def test_the_limits_count_as_canvas_rb_counts
    passed = ["asobi's 200,000 nodes", "asobi's 1,000 deep", "200,000 nodes with uses", "a part of 200,000 nodes",
              "1,000 deep", "a part 999 deep, used", "windows 1,000 deep", "20,000,000 to draw",
              "an unused part drawing 20,000,000", "a heavy path in 1,024 copies", "a text of 10,000", "a font name of 100",
              "32 names in a font",
              "20,000,000 characters", "a song of 20 MB inside", "4 photos of 10 MB inside", "a photo of 14,000,000 characters", "16 photos",
              "a frames part of 3,600", "7,200 frames in all", "200,000 nodes by the biggest frame", "200,000 nodes with holes",
              "199,999 nodes in frames used twice", "an unused frame of 200,000 nodes", "frames 1,000 deep",
              "a hole's child 1,000 deep", "words, reacts and laters 1,000 deep", "200,000 nodes with laters",
              "16 sends", "a send of 8 values", "a send of 0 values",
              "20,000,000 to draw with holes", "64 bands", "16 sliders", "16 toggles", "16 sliders and 16 toggles",
              "16 OSC addresses", "16 sliders, 16 toggles and 16 OSC addresses", "an OSC address of 64",
              "8,000,000 numbers in tracks", "items for 3,600 frames", "items for 7,200 frames in all", "200,000 nodes alive together",
              "150,000 nodes twice, not together", "items 1,000 deep", "items with 200,000 nodes in holes", "20,000,000 to draw alive together",
              "20,000,000 to draw beside items", "an empty table of tracks", "whole reds in thousandths", "x from -2^31 to 2^31 - 1"]
    edges = answers["edges"]
    assert_equal passed.sort, edges.select { |_, a| a == "passed" }.keys.sort
    assert_equal ["refused"], (edges.values - ["passed"]).uniq, edges.inspect
  end

  # A track's length is counted before its numbers take memory: one that says
  # it is a billion long, or eight million and one, never gets an array.
  def test_a_track_too_long_takes_no_memory
    tracked = answers["tracked"]
    assert_equal ["refused"], tracked["answers"].uniq, tracked.inspect
    assert_equal 0, tracked["asked"], "numbers asked for by the refused reels"
    assert_operator tracked["slowest"], :<, 200, "ms"
  end

  # The numbers check.js reads for paint.js are the ones the page's rules give (tools/canvas/whole.rb).
  def test_the_numbers_of_tracks_are_the_page_s
    moving_reels.fetch("items")["tracks"].zip(answers["numbers"]) { |text, numbers| assert_equal WholeReel.numbers(text), numbers, text }
  end

  # The same picture in whole frames, as canvas.rb wrote it before, passes too (and has no tracks).
  def test_items_read_back_into_whole_frames
    items = moving_reels.fetch("items")
    whole = WholeReel.of(items)
    refute_includes JSON.generate(whole), '"items"'
    refute whole.key?("tracks")
    assert_equal [4, 3, 3, 4, 5, 2], whole["frames"].map(&:size)
    assert_equal WholeReel.pictures(items, book = {}), WholeReel.pictures(whole, book)
    assert_equal "passed", answers["whole"]
  end

  # A frames node counts its biggest frame, each hole drawing its child:
  # random parts and children, the most nodes passing and 1 more refused.
  def test_frames_count_by_their_biggest_frame
    hull = answers["hull"]
    assert_equal 24, hull["count"]
    assert_empty hull["wrong"]
  end

  # +node+ with what its numbers point to in +reel+'s tables (the shape and
  # the look's colours of a draw, the part of a use), so that nodes of
  # reels with different tables compare.
  def resolved(node, reel)
    case node
    in ["draw", shape, look]
      ["draw", reel["shapes"][shape], reel["looks"][look].to_h { |k, v| [k, %w[fill stroke].include?(k) ? reel["colors"][v] : v] }]
    in ["use", part] then ["use", resolved(reel["shared"][part], reel)]
    in ["word", Hash => word, *rest] if word["is"] == "shift_color" # its colours, by value (the tables differ)
      colours = %w[from to].map { word[_1] } + word.fetch("more", [])
      ["word", word.except("from", "to", "more").merge("colours" => colours.map { reel["colors"][_1] }), *rest.map { resolved(_1, reel) }]
    in Array then node.map { resolved(_1, reel) }
    else node
    end
  end

  # The pictures behind some of the nodes written by hand above, and for a
  # band the react by(:music) makes, given one: canvas.rb writes them node
  # for node, and a band's values and a switch's key (no Node needed).
  def test_canvas_rb_writes_the_hand_written_nodes
    red = circle(6).colored(:crimson)
    spin = red.move(right: 20).spin(every: 7)
    music = Asobi::Clock.of(red.fade(every: 1, to: 0.1).by(:music))
    by_hand = moving_reels
    { ["words", 0] => spin, ["words", 6] => red.orbit(radius: 40, every: 4),
      ["words", 9] => circle(6).colored(:gold).flash(every: 0.5, from: 0.15), ["words", 15] => spin.pulse(every: 1, to: 1.2),
      # stage 5's: an ease, a height, a delay of a sway's ease, more colours. Not these three: a word with
      # delay and peak (only react makes them), the ease a word has of its own (canvas.rb leaves it out), and
      # more: [] (shift_color has two colours at least). Nor the shift_color of two colours written with a group
      ["words", 17] => red.spin(every: 4, ease: :snap), ["words", 19] => red.pulse(every: 1, to: 2, height: 4, ease: :linear),
      ["words", 20] => red.pulse(every: 1, to: 1, height: 0), ["words", 22] => red.sway(every: 2, by: 20, ease: :snap),
      ["words", 23] => red.orbit(radius: 10, every: 4, ease: :bounce), ["words", 24] => red.fade(every: 2, to: 0.2, ease: :linear),
      ["words", 25] => red.flash(every: 0.5, from: 0.15, ease: :bounce), ["words", 26] => red.bounce(every: 1, height: 20, ease: :bounce),
      ["words", 27] => red.drift(right: 10, down: 5, every: 4, ease: :snap),
      ["words", 29] => red.shift_color(:crimson, :gold, :navy, every: 6),
      ["words", 30] => red.shift_color(:black, :gold, :navy, :teal, :crimson, :black, every: 8, ease: :snap),
      ["react", 0] => spin.pulse(every: 1, to: 1.5).when_clicked.sounding(:pop),
      ["react", 2] => square(8).colored(:gold).pulse(every: 1, to: 1.2).while_hovered.sounding(:c4),
      ["react", 3] => red.bounce(every: 1, height: 20).when_pressed("a").sounding(:kick),
      ["react", 8] => red.flash(every: 0.25).on_beat(:mic), ["react", 11] => red.pulse(every: 1, to: 2).by(:mouse_y),
      ["react", 14] => music.with(fields: music.fields.merge(band: 7)),
      ["react", 16] => red.bounce(every: 1, height: 20).when_hovered.sounding(:hat),
      ["beats", 0] => red.move(right: 20).spin(beats: 8),
      ["beats", 3] => red.pulse(beats: 2, to: 3).by(Asobi.by(:slider, :size)),
      ["values", 3] => red.move(right: 20).spin(every: 4).when_pressed("1", toggle: true),
      ["values", 5] => red.move(right: 20).spin(every: 7).pulse(every: 1, to: 1.5).when_pressed("ArrowUp", toggle: true).sounding(:e4) }
      .each do |(name, at), picture|
        hand = by_hand[name]
        made = JSON.parse(Asobi::Reel.json(reel(picture)))
        assert_equal resolved(hand["scene"][1][at], hand), resolved(made["scene"], made), "#{name} #{at}"
        assert_equal hand["values"], made["values"], "#{name} #{at}" if made["scene"][1].key?("band")
        assert_equal({ "toggles" => [made["scene"][1]["key"]] }, made["values"], "#{name} #{at}") if made["scene"][1]["toggle"]
      end
  end

  def test_font_names_follow_canvas_rb_s_rule
    fonts = answers["fonts"]
    assert_equal FONT_NAMES.size, fonts["count"]
    assert_empty fonts["differ"]
  end

  def test_slider_names_follow_the_table
    sliders = answers["sliders"]
    assert_equal SLIDER_NAMES.size, sliders["count"]
    assert_empty sliders["differ"]
  end

  # Stage 3's fields at random (CanvasFuzz.values_cases): check.js answers
  # each as the rules written again in Ruby do, and what passes passes again.
  def test_sliders_and_toggles_at_random_answer_as_the_rules
    fuzz = answers["valuesFuzz"]
    assert_equal VALUES_FUZZ, fuzz["count"]
    assert_empty fuzz["differ"].first(5), "check.js answers as the rules in canvas-fuzz.rb"
    assert_empty fuzz["odd"], "refused with AsobiCheckError, nothing else"
    assert_empty fuzz["again"], "what passes passes again, the same"
    assert_empty fuzz["wrong"], "what passes declares exactly what it uses"
    assert_operator fuzz["passed"], :>, VALUES_FUZZ / 5
    assert_operator fuzz["refused"], :>, VALUES_FUZZ / 5
    assert_operator fuzz["slowest"], :<, 200, "ms"
  end

  # 0.5.0's items and tracks at random (CanvasFuzz.items_cases), as above.
  def test_items_at_random_answer_as_the_rules
    fuzz = answers["itemsFuzz"]
    assert_equal ITEMS_FUZZ, fuzz["count"]
    assert_empty fuzz["differ"].first(5), "check.js answers as the rules in canvas-fuzz.rb"
    assert_empty fuzz["odd"], "refused with AsobiCheckError, nothing else"
    assert_empty fuzz["again"], "what passes passes again, the same"
    assert_empty fuzz["wrong"], "what passes draws as the painter draws it"
    assert_operator fuzz["passed"], :>, ITEMS_FUZZ / 5
    assert_operator fuzz["refused"], :>, ITEMS_FUZZ / 5
    assert_operator fuzz["slowest"], :<, 200, "ms"
  end

  # 0.6.0's tempo and beats at random (CanvasFuzz.beats_cases), as above.
  def test_beats_at_random_answer_as_the_rules
    fuzz = answers["beatsFuzz"]
    assert_equal BEATS_FUZZ, fuzz["count"]
    assert_empty fuzz["differ"].first(5), "check.js answers as the rules in canvas-fuzz.rb"
    assert_empty fuzz["odd"], "refused with AsobiCheckError, nothing else"
    assert_empty fuzz["again"], "what passes passes again, the same"
    assert_empty fuzz["wrong"], "what passes has a tempo for its beats, and follows one thing"
    assert_operator fuzz["passed"], :>, BEATS_FUZZ / 5
    assert_operator fuzz["refused"], :>, BEATS_FUZZ / 5
    assert_operator fuzz["slowest"], :<, 200, "ms"
  end

  def test_reels_broken_at_random_are_refused_cleanly_or_pass_whole
    fuzz = answers["fuzz"]
    assert_equal CanvasFuzz::COUNT, fuzz["count"]
    assert_empty fuzz["odd"], "refused with AsobiCheckError, nothing else"
    assert_empty fuzz["again"], "what passes passes again, the same"
    assert_empty fuzz["wrong"], "what passes points only into its tables"
    assert_operator fuzz["passed"], :>, 0
    assert_operator fuzz["refused"], :>, 0
    assert_operator fuzz["slowest"], :<, 200, "ms"
  end

  def test_moving_reels_broken_at_random_are_refused_cleanly_or_pass_whole
    fuzz = answers["movingFuzz"]
    assert_equal MOVING_FUZZ, fuzz["count"]
    assert_empty fuzz["odd"], "refused with AsobiCheckError, nothing else"
    assert_empty fuzz["again"], "what passes passes again, the same"
    assert_empty fuzz["wrong"], "what passes draws as the painter draws it"
    assert_operator fuzz["passed"], :>, 0
    assert_operator fuzz["refused"], :>, 0
    assert_operator fuzz["slowest"], :<, 200, "ms"
  end

  def test_checking_20_000_shapes_takes_milliseconds
    speed = answers["speed"]
    assert_equal 20_000, speed["shapes"]
    assert_operator speed["milliseconds"], :<, 100, speed.inspect
  end

  def test_the_examples_rake_canvas_fixtures_made_pass_too
    skip "no tmp/canvas (rake canvas_fixtures)" unless MORE.any? { File.directory?(_1) }
    assert_operator answers["good"]["more"], :>, 0
  end
end
