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
# OUT_DIR/cases.jsonl (a case's JSON on each line), OUT_DIR/moving.jsonl
# (the same from the moving reels, with SEED + 1) and OUT_DIR/values.jsonl
# (stage 3's sliders and toggles, 0.4.1's OSC and 0.5.0's curves at random, with
# SEED + 3: [whether the check passes it, the reel]). test/canvas_check_test.rb runs the same kind
# of cases through check.js (test/web/canvas-check.js); a test of the
# painter can draw the ones check.js lets through.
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
                                gold.pulse(every: 1, to: 1.2).while_hovered, gold.sway(every: 1).when_hovered.sounding(:c4),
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

  # --- stage 3's fields (DESIGN.md section 16, "Canvas リール v1"): reacts of
  # every turn with a few fields, good and now and then bad, and values
  # declaring what they use (now and then one left out, one more or one
  # twice), each with the answer of the rules written again here.

  # A react's fields by its turn, as check.js copies them.
  TURNS = { "click" => %w[toggle sound note], "hover" => %w[once sound note], "key" => %w[key toggle sound note],
            "beat" => %w[from sound note], "osc" => %w[osc sound note],
            "value" => %w[key from slider beat what band osc lo hi hit curve toggle] }.freeze
  ORDER = %w[turn once key from slider beat what band osc lo hi hit curve toggle sound note].freeze
  SOURCES = %w[key from slider beat osc].freeze
  # [good, bad] for each field.
  FIELDS = {
    "key" => [["1", "a", "ArrowUp", "Enter", " ", "😀", "F12"], ["", "ab-c", "a ", "1a", 1]],
    "from" => [%w[mic music mouse_x mouse_y], ["MIC", "keyboard", nil]],
    "slider" => [["size", "大きさ", "trail length", "a_b-c", "x1", "constructor", "toString", "a" * 32, "𠀋" * 16, "é"],
                 ["", "1size", "_size", "-size", "size ", " size", "a<b", "a.b", "__proto__", "a" * 33, "𠀋" * 17, 1, ["size"]]],
    "beat" => [%w[mic music], ["mouse_x", "MIC", true]],
    "toggle" => [[true], [false, "true", 1, nil]],
    "once" => [[true], [false, "true", 1, nil]],
    "what" => [%w[low mid high pitch], %w[bass]],
    "band" => [[0, 1, 3], [4, -1, 1.5, "0"]],
    "sound" => [%w[pop kick bell], %w[boom]],
    "note" => [[0, 60, 127], [128, -1]],
    "osc" => [["/bass", "/kick", "/1/fader2", "/dirt/play.1_x-Y", "/__proto__", "/constructor", "/" + ("a" * 63)],
              ["bass", "/", "/" + ("a" * 64), "/ba ss", "/a*", "/bass\n", "/bassé", "__proto__", "constructor", "", 1, nil, ["/bass"]]],
    "lo" => [[0, -1.5, 0.25, 127], ["0", nil, true, {}]], # (Infinity: canvas-check.js's attacks; these are parsed again in Ruby)
    "hi" => [[1, 0.5, -2, 64], ["1", nil, [1], false]],
    "hit" => [[true], [false, "true", 1, nil]],
    "curve" => [[[0, 0.5], [1, 0], [0.25, 0.25], [0, 1, 0.5], Array.new(61) { (_1 / 60.0)**2 }],
                [[], [1], Array.new(62, 0.5), [0, 1.5], [-0.1, 1], [0, "1"], [nil, 1], [[0, 1]], { "0" => 0, "1" => 1 }, 1, 0, "", "01", true, nil]]
  }.freeze
  KEY = /\A(?:.|[A-Za-z][A-Za-z0-9]+)\z/m
  SLIDER = /\A\p{L}[\p{L}\p{M}\p{Nd} _-]*\z/
  ADDRESS = %r{\A/[A-Za-z0-9_./-]{1,63}\z}

  # +count+ cases: [whether check.js passes it, the reel], as JSON. Now and
  # then 14 to 18 sliders, toggles or OSC addresses (around the 16 a picture
  # may have), or one slider of any name.
  def values_cases(count: COUNT, seed: SEED + 3)
    random = Random.new(seed)
    Array.new(count) do
      reacts = case random.rand(16)
               when 0 then crowd(random)
               when 1 then [{ "turn" => "value", "slider" => copy(FIELDS["slider"].flatten(1).sample(random:)) }]
               when 2, 3 then Array.new(random.rand(1..4)) { values_react(random, osc: true) }
               else Array.new(random.rand(1..(random.rand(10).zero? ? 18 : 4))) { values_react(random) }
               end
      values = values_of(reacts, random)
      JSON.generate([values_pass?(reacts, values), values_reel(reacts, values, random)])
    end
  end

  def crowd(random)
    kind = random.rand(3)
    Array.new(random.rand(14..18)) do |i|
      case kind
      when 0 then { "turn" => "value", "slider" => "knob #{i}" }
      when 1 then { "turn" => %w[key value].sample(random:), "key" => "F#{i + 1}", "toggle" => true }
      else { "turn" => %w[osc value].sample(random:), "osc" => "/knob/#{i}" }
      end
    end
  end

  # A react of any turn; osc: a value of an address or a turn "osc".
  def values_react(random, osc: false)
    turn = osc ? %w[value osc].sample(random:) : random.rand(30).zero? ? %w[slider toggle press].sample(random:) : TURNS.keys.sample(random:)
    allowed = TURNS.fetch(turn, [])
    react = { "turn" => turn }
    sources = turn == "value" ? SOURCES.sample(random.rand(12).zero? ? [0, 2].sample(random:) : 1, random:) : []
    sources = ["osc"] if osc && turn == "value" && random.rand(12).positive?
    sources.each { react[_1] = field(_1, random) }
    heard = %w[mic music].include?(react["from"])
    chance = { "key" => 14, "from" => 18, "osc" => 19, "toggle" => react.key?("key") || turn == "click" ? 10 : 1, "once" => 10, "sound" => 4, "note" => 4,
               "what" => heard ? 6 : 1, "band" => heard ? 5 : 1, "curve" => 5 } # in 20
    ((turn == "key" ? ["key"] : []) + (turn == "beat" ? ["from"] : []) + (turn == "osc" ? ["osc"] : []) + (allowed - SOURCES - %w[lo hi hit])).each do |name|
      react[name] = field(name, random) if random.rand(20) < chance.fetch(name)
    end
    # an address's in: (lo and hi) or hit, now and then one alone, both, or on another source
    if allowed.include?("hit") && random.rand(20) < (react.key?("osc") ? 14 : 1)
      pick = (random.rand(10).zero? ? [%w[lo], %w[hi], %w[hit lo], %w[hit hi lo]] : [%w[lo hi], %w[hit]]).sample(random:)
      pick.each { react[_1] = field(_1, random) }
      react["hi"] = react["lo"] if pick.size == 2 && random.rand(16).zero?
    end
    react[(ORDER - allowed - ["turn"]).sample(random:)] = field(ORDER[1..].sample(random:), random) if random.rand(16).zero?
    react.sort_by { ORDER.index(_1.first) || ORDER.size }.to_h
  end

  def field(name, random)
    good, bad = FIELDS.fetch(name)
    copy((random.rand(16).zero? ? bad : good).sample(random:))
  end

  # The values the reacts use, now and then changed, or nil.
  def values_of(reacts, random)
    values = {}
    sliders = reacts.filter_map { _1["slider"] if _1.key?("slider") }.uniq
    toggles = reacts.filter_map { _1["key"] if _1["toggle"] && _1.key?("key") }.uniq
    addresses = reacts.filter_map { _1["osc"] if _1.key?("osc") }.uniq
    { "sliders" => [sliders, FIELDS["slider"]], "toggles" => [toggles, FIELDS["key"]], "osc" => [addresses, FIELDS["osc"]] }.each do |name, (used, (good, bad))|
      next if used.empty? && random.rand(10).positive?

      list = used.shuffle(random:)
      case random.rand(20)
      when 0 then list.delete_at(random.rand(list.size)) unless list.empty?
      when 1 then list.insert(random.rand(list.size + 1), copy(good.sample(random:)))
      when 2 then list << list.sample(random:) unless list.empty?
      when 3 then list.insert(random.rand(list.size + 1), copy(bad.sample(random:)))
      when 4 then next # used, not declared
      end
      values[name] = list
    end
    values["bands"] = [4, 8, 4, 8, 4, 8, 0, 65].sample(random:) if reacts.any? { _1.key?("band") } ? random.rand(12).positive? : random.rand(12).zero?
    values = values.sort_by { %w[sliders toggles bands osc].index(_1.first) }.to_h # as Ruby writes them
    values.empty? && random.rand(20).positive? ? nil : values
  end

  # A small reel of the reacts, now and then one in a shared part, used or not.
  def values_reel(reacts, values, random)
    shared = []
    nodes = reacts.map do |react|
      child = random.rand(3).zero? ? ["draw", 0, 0] : ["word", { "is" => "spin", "every" => [0.5, 1, 2, 3].sample(random:) }, ["draw", 0, 0], [-1, -1, 2, 2]]
      node = ["react", react, child]
      next node unless random.rand(5).zero?

      shared << node
      random.rand(2).zero? ? ["use", shared.size - 1] : ["draw", 0, 0]
    end
    reel = { "asobi" => "canvas", "v" => 1, "view" => [0, 0, 10, 10], "background" => [255, 255, 255, 1], "fps" => 60,
             "colors" => [[0, 0, 0, 1]], "gradients" => [], "looks" => [{ "fill" => 0 }], "shapes" => [["circle", 1]], "fonts" => [],
             "shared" => shared, "scene" => nodes.size == 1 ? nodes[0] : ["group", nodes] }
    reel["values"] = values if values
    reel.merge("code" => nil, "error" => nil)
  end

  # The rules, once more: each react's fields by its turn, and the values
  # exactly as they are used.
  def values_pass?(reacts, values)
    bands = values.is_a?(Hash) && values["bands"].is_a?(Integer) && values["bands"].between?(1, 64) ? values["bands"] : 0
    reacts.all? { react_pass?(_1, bands) } && values_declared?(reacts, values)
  end

  def slider?(name) = name.is_a?(String) && name.match?(SLIDER) && !name.end_with?(" ") && name.encode("UTF-16LE").bytesize <= 64
  def key?(key) = key.is_a?(String) && key.match?(KEY)
  def address?(name) = name.is_a?(String) && name.match?(ADDRESS)
  def number?(v) = v.is_a?(Numeric) && v.finite?

  def react_pass?(react, bands)
    turn = react["turn"]
    good = { "key" => method(:key?), "slider" => method(:slider?), "toggle" => true.method(:equal?), "once" => true.method(:equal?),
             "from" => (turn == "beat" ? %w[mic music] : %w[mouse_x mouse_y mic music]).method(:include?),
             "beat" => %w[mic music].method(:include?), "what" => %w[low mid high pitch].method(:include?),
             "band" => ->(v) { v.is_a?(Integer) && v >= 0 && v < bands }, "sound" => %w[pop kick snare hat clap bell].method(:include?),
             "note" => ->(v) { v.is_a?(Integer) && v.between?(0, 127) }, "osc" => method(:address?),
             "lo" => method(:number?), "hi" => method(:number?), "hit" => true.method(:equal?),
             "curve" => ->(v) { v.is_a?(Array) && v.size.between?(2, 61) && v.all? { |n| number?(n) && n.between?(0, 1) } } }
    return false unless TURNS.key?(turn) && (react.keys - ["turn"] - TURNS[turn]).empty?
    return false unless react.all? { |name, v| name == "turn" || good.fetch(name).call(v) }

    !(react.key?("sound") && react.key?("note")) && !(react.key?("what") && react.key?("band")) &&
      (!(react.key?("what") || react.key?("band")) || %w[mic music].include?(react["from"])) &&
      (turn != "beat" || react.key?("from")) && (turn != "value" || SOURCES.count { react.key?(_1) } == 1) &&
      (!react.key?("toggle") || react.key?("key") || turn == "click") && (turn != "osc" || react.key?("osc")) &&
      (!(react.key?("lo") || react.key?("hi")) || (react.key?("osc") && !react.key?("hit") && number?(react["lo"]) &&
                                                   number?(react["hi"]) && react["lo"] != react["hi"])) &&
      (!react.key?("hit") || react.key?("osc"))
  end

  def values_declared?(reacts, values)
    used = { "sliders" => reacts.filter_map { _1["slider"] }.uniq, "toggles" => reacts.filter_map { _1["key"] if _1["toggle"] }.uniq,
             "osc" => reacts.filter_map { _1["osc"] }.uniq }
    banded = reacts.any? { _1.key?("band") }
    return used.values.all?(&:empty?) && !banded if values.nil?
    return false if values.empty? || banded != values.key?("bands")

    used.all? do |name, names|
      list = values[name]
      next !values.key?(name) if names.empty?

      list.is_a?(Array) && list.size.between?(1, 16) && list.all? { { "sliders" => method(:slider?), "toggles" => method(:key?) }.fetch(name, method(:address?)).call(_1) } &&
        list.uniq.size == list.size && list.sort == names.sort
    end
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
    "moving.jsonl" => CanvasFuzz.cases(moving, count:, seed: seed + 1),
    "values.jsonl" => CanvasFuzz.values_cases(count:, seed: seed + 3) }.each do |file, cases|
    File.write(File.join(out, file), cases.join("\n") << "\n")
    puts "#{cases.size} cases in #{File.join(out, file)}"
  end
end
