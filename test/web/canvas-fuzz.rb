# frozen_string_literal: true

# Canvas reels broken a little at random, for the check every reel passes
# in the browser (lib/asobi/web/check.js) and for the painter after it. A
# case is one of a few small reels asobi made (CanvasFuzz.bases, and
# CanvasFuzz.moving_bases for moving pictures) with one to three changes: a
# value of another type, an item or a field taken out, put in or repeated,
# a number far too big, below 0 or written as a word, a field moved into
# another object, a part of the reel copied into another place. The same
# seed gives the same cases.
#
#   ruby -Ilib test/web/canvas-fuzz.rb OUT_DIR [COUNT] [SEED]
#
# writes OUT_DIR/bases/NAME.json (the reels the cases come from),
# OUT_DIR/cases.jsonl (a case's JSON on each line) and OUT_DIR/moving.jsonl
# (the same from the moving reels, with SEED + 1). test/canvas_check_test.rb
# runs the same kind of cases through check.js (test/web/canvas-check.js);
# a test of the painter can draw the ones check.js lets through.
require "json"

module CanvasFuzz
  SEED = 20_261_211
  COUNT = 3000

  # JSON that Ruby's JSON does not write: 1e999 reads as Infinity in a browser.
  Raw = Struct.new(:text) do
    def to_json(*) = text
  end

  # What a change puts in.
  ODD = [0, 1, -1, 0.5, 2, 255, 256, 1001, -0.001, 1e308, -1e308, 10**20, Raw.new("1e999"), Raw.new("-1e999"),
         Raw.new("-0"), Raw.new("1e-400"), "0", "1", "", "red", "center", "group", "draw", "use", "glow", "nonzero",
         "screen", "serif", "javascript:alert(1)", "/song/../x", nil, true, false, [], {}, [0], [0, 0, 0, 1],
         ["use", 0], ["draw", 0, 0], ["group", []], { "fill" => 0 }].freeze
  KEYS = %w[__proto__ constructor prototype toString fill width alpha region effects src volume x].freeze

  module_function

  # Small reels with every kind of node, shape, look and effect, a song,
  # grain and code: { name => reel }. Needs asobi loaded.
  def bases
    song = Asobi::Song.new(path: "song.wav", id: "0123456789ab", volume: 0.5)
    reel = ->(art, **options) { Asobi::Reel.of(art, renderer: :canvas, **options) }
    words = %i[top_left center bottom_right].map.with_index do |a, i|
      Asobi.art(Asobi::Text.new(string: "Ag", size: 12, align: a)).move(down: i * 14)
    end
    {
      "shapes" => reel.([circle(8), ellipse(12, 7), rect(16, 10).rotate(20), ring(12, 4), line(20).outlined(:navy, width: 2),
                         words.reduce(:+).colored(:crimson), text("hi", font: "Menlo, monospace")].to_art.in_row(gap: 4),
                        grain: 0.2, code: "show circle\n", controls: false, song:),
      "looks" => reel.([circle(8), square(12).move(right: 10)].to_art.colored(from: :blue, to: :yellow).opacity(0.7)
                                                             .glowing(3).shadowed(2).blended(:multiply)),
      "effects" => reel.([circle(6).glowing(4), circle(6).glowing(6, color: :gold).blurred(1),
                          circle(3).repeat(4).in_grid(2, gap: 1).clipped_by(heart(12)).blended(:screen)].to_art)
                       .merge("song" => song.entry("data:audio/wav;base64,UklGRiQAAABXQVZF")),
      "kaleidoscope" => reel.(star(5, 8).colored(:gold).move(right: 10).kaleidoscope(3).move(right: 12).kaleidoscope(2))
    }
  end

  # Small moving reels asobi made, with every kind of clock part: every
  # motion word, every turn of a react, a trail (laters of a shared part),
  # frames parts with holes and without, a template (one_by_one), frames
  # in a shared part, under a value, and a preview: { name => reel }.
  # Needs asobi loaded.
  def moving_bases
    reel = ->(art) { Asobi::Reel.of(art, renderer: :canvas) }
    red = circle(6).colored(:crimson)
    gold = square(8).colored(:gold)
    frames = [circle(2).repeat(6).in_grid(3, gap: 2).animate(0.25) { |l, t| l.colored(Asobi.hsl(360 * t, 80, 50)) },
              circle(3).repeat(4).in_row.animate(0.5) { |d, t| d.move(up: 6 * Math.sin(Math::PI * t)) }.one_by_one,
              circle(2).repeat(4).in_row.change_each { |d, t| d.scale(1 + t) },
              [circle(2), square(2).spin].to_art.in_row.animate(0.25) { |d, t| d.move(right: 5 * t) }.kaleidoscope(3)
                                         .animate(0.5) { |k, t| k.scale(1 + (t / 2)) },
              circle(4).spin(every: 3).animate(0.25) { |d, t| d.colored(t < 0.5 ? :crimson : :gold) },
              circle(4).pulse(every: 2, to: 2).animate(0.5) { |d, t| d.move(right: 10 * t) }.by(:mouse_x)].to_art.in_grid(3, gap: 10)
    {
      "moving-words" => reel.([red.move(right: 20).spin(every: 7).pulse(every: 1, to: 1.2), gold.spin(every: 4, clockwise: false),
                               red.orbit(radius: 40, every: 4), gold.outlined(:navy, width: 2).sway(every: 2, by: -10),
                               red.bounce(every: 1, height: 20), red.drift(right: 40, up: 3.5, every: 4),
                               text("hi").fade(every: 2, to: 0.2), gold.flash(every: 0.5, from: 0.15),
                               [red, gold.outlined(:teal, width: 1)].to_art.in_row.shift_color(:navy, :teal, every: 3, all: true),
                               star(5, 8).repeat(4).in_row.spin(every: 2).one_by_one].to_art.in_grid(4, gap: 8)),
      "moving-reacts" => reel.([red.move(right: 20).spin(every: 7).pulse(every: 1, to: 1.5).when_clicked.sounding(:pop),
                                gold.pulse(every: 1, to: 1.2).while_hovered,
                                red.bounce(every: 1, height: 20).when_pressed("a").sounding(:kick),
                                red.flash(every: 0.25).on_beat(:mic), gold.spin(every: 4).by(:mouse_x),
                                red.pulse(every: 1, to: 1.5).by(:mic, :low), heart(12).spin.pulse.when_clicked,
                                (red.spin(every: 2) + gold.pulse(every: 3)).when_clicked,
                                [red, gold].to_art.in_row.spin(every: 2).trail(3)].to_art.in_grid(3, gap: 8)),
      "moving-frames" => reel.(frames),
      "moving-preview" => Asobi::Reel.preview(frames, renderer: :canvas)
    }
  end

  # +count+ cases from +bases+ ({ name => reel }): the JSON of each.
  def cases(bases, count: COUNT, seed: SEED)
    random = Random.new(seed)
    reels = bases.values
    Array.new(count) do
      reel = copy(reels[random.rand(reels.size)])
      random.rand(1..3).times { change(reel, random) }
      JSON.generate(reel)
    end
  end

  def copy(value) = Marshal.load(Marshal.dump(value))

  # One change somewhere in +reel+ (a Hash).
  def change(reel, random)
    places = []
    stack = [reel]
    until stack.empty?
      value = stack.pop
      next unless value.is_a?(Array) || value.is_a?(Hash)

      places << value
      stack.concat(value.is_a?(Array) ? value : value.values)
    end
    place = places[random.rand(places.size)]
    odd = -> { random.rand(4).zero? ? copy(places[random.rand(places.size)]) : copy(ODD[random.rand(ODD.size)]) }
    place.is_a?(Array) ? change_list(place, random, odd) : change_object(place, random, odd, places)
  end

  def change_list(list, random, odd)
    i = list.empty? ? 0 : random.rand(list.size)
    case random.rand(6)
    when 0 then list[i] = odd.call
    when 1 then list.delete_at(i)
    when 2 then list.insert(random.rand(list.size + 1), odd.call)
    when 3 then list.insert(i, copy(list[i])) unless list.empty?
    when 4 then random.rand(2..40).times { list.insert(i, copy(list[i])) } unless list.empty?
    else list[i] = nudge(list[i], random) unless list.empty?
    end
  end

  def change_object(object, random, odd, places)
    key = object.keys[random.rand(object.size)] unless object.empty?
    case random.rand(5)
    when 0 then object[key || KEYS[random.rand(KEYS.size)]] = odd.call
    when 1 then object.delete(key)
    when 2 then object[KEYS[random.rand(KEYS.size)]] = odd.call
    when 3 # a field moved into another object
      others = places.select { _1.is_a?(Hash) && !_1.equal?(object) }
      others[random.rand(others.size)][key] = object.delete(key) if key && !others.empty?
    else object[key] = nudge(object[key], random) if key
    end
  end

  # A number a little or a lot off, or a word for it.
  def nudge(value, random)
    return copy(ODD[random.rand(ODD.size)]) unless value.is_a?(Numeric)

    out = [value + 1, value - 1, -value, value * 1000, value + 0.5, value.to_s, Raw.new("1e999")][random.rand(7)]
    out.is_a?(Float) && !out.finite? ? Raw.new("1e999") : out
  end
end

if $PROGRAM_NAME == __FILE__
  ENV["ASOBI_LIVE"] = "0"
  require "asobi"
  require "fileutils"

  out = File.expand_path(ARGV[0] || abort("usage: ruby -Ilib test/web/canvas-fuzz.rb OUT_DIR [COUNT] [SEED]"))
  bases = CanvasFuzz.bases
  moving = CanvasFuzz.moving_bases
  FileUtils.mkdir_p(File.join(out, "bases"))
  bases.merge(moving).each { |name, reel| File.write(File.join(out, "bases", "#{name}.json"), Asobi::Reel.json(reel)) }
  count = Integer(ARGV[1] || CanvasFuzz::COUNT)
  seed = Integer(ARGV[2] || CanvasFuzz::SEED)
  { "cases.jsonl" => CanvasFuzz.cases(bases, count:, seed:),
    "moving.jsonl" => CanvasFuzz.cases(moving, count:, seed: seed + 1) }.each do |file, cases|
    File.write(File.join(out, file), cases.join("\n") << "\n")
    puts "#{cases.size} cases in #{File.join(out, file)}"
  end
end
