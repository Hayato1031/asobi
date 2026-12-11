# frozen_string_literal: true

# Canvas reels broken a little at random, for the check every reel passes
# in the browser (lib/asobi/web/check.js) and for the painter after it. A
# case is one of a few small reels asobi made (CanvasFuzz.bases) with one to
# three changes: a value of another type, an item or a field taken out, put
# in or repeated, a number far too big, below 0 or written as a word, a
# field moved into another object, a part of the reel copied into another
# place. The same seed gives the same cases.
#
#   ruby -Ilib test/web/canvas-fuzz.rb OUT_DIR [COUNT] [SEED]
#
# writes OUT_DIR/bases/NAME.json (the reels the cases come from) and
# OUT_DIR/cases.jsonl (a case's JSON on each line). test/canvas_check_test.rb
# runs the same cases through check.js (test/web/canvas-check.js); a test of
# the painter can draw the ones check.js lets through.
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
  FileUtils.mkdir_p(File.join(out, "bases"))
  bases.each { |name, reel| File.write(File.join(out, "bases", "#{name}.json"), Asobi::Reel.json(reel)) }
  cases = CanvasFuzz.cases(bases, count: Integer(ARGV[1] || CanvasFuzz::COUNT), seed: Integer(ARGV[2] || CanvasFuzz::SEED))
  File.write(File.join(out, "cases.jsonl"), cases.join("\n") << "\n")
  puts "#{cases.size} cases in #{File.join(out, "cases.jsonl")}"
end
