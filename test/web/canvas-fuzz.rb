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
# (the same from the moving reels, with SEED + 1), OUT_DIR/values.jsonl
# (stage 3's sliders and toggles, 0.4.1's OSC, 0.5.0's curves and 0.6.0's MIDI at random,
# with SEED + 3: [whether the check passes it, the reel]),
# OUT_DIR/items.jsonl (the same of 0.5.0's items and tracks, with SEED + 5) and
# OUT_DIR/beats.jsonl (the same of 0.6.0's tempo and beats, with SEED + 7).
# test/canvas_check_test.rb runs the same kind of cases through check.js
# (test/web/canvas-check.js); a test of the painter can draw the ones
# check.js lets through.
require "json"
require_relative "../../tools/canvas/whole"
require_relative "../photo_files"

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
         "screen", "serif", "javascript:alert(1)", "/song/../x", "/image/../x", nil, true, false, [], {}, [0], [0, 0, 0, 1],
         ["use", 0], ["draw", 0, 0], ["group", []], ["image", 0, 1, 1], { "fill" => 0 }, { "own" => true }].freeze
  KEYS = %w[__proto__ constructor prototype toString fill own width alpha region effects src turn volume x].freeze

  module_function

  # The block's answer, given image of three small files, each by its size:
  # a photo that lies on its side, one half clear, and a logo.
  def with_photos
    files = Object.new.extend(PhotoFiles)
    all = { "lying.jpg" => files.jpg([[PhotoFiles::RED, PhotoFiles::GREEN]], turn: 6), "clear.png" => files.png([[PhotoFiles::RED, PhotoFiles::CLEAR]]),
            "logo.svg" => files.svg_file('<circle cx="5" cy="5" r="5"/>') }
    files.in_folder(all) { |dir| yield(*all.keys.map { |name| ->(size) { Asobi.image(File.join(dir, name), size) } }) }
  end

  # Small reels with every kind of node, shape, look and effect, photos, a
  # song, grain and code: { name => reel }. Needs asobi loaded.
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
      "kaleidoscope" => reel.(star(5, 8).colored(:gold).move(right: 10).kaleidoscope(3).move(right: 12).kaleidoscope(2)),
      "photos" => with_photos do |lying, clear, logo|
        made = reel.([lying.(20), lying.(9).stroke(:navy, width: 2).opacity(0.5), logo.(20).colored(:gold), clear.(20).colored(from: :gold, to: :navy),
                      clear.(9).glowing(3), logo.(9).shadowed(2), circle(9).clipped_by(logo.(12)), lying.(9).clipped_by(circle(3)),
                      clear.(9).move(right: 9).kaleidoscope(3)].to_art.in_grid(3, gap: 4))
        # as the live view, a site and a saved page give them
        made.merge("images" => made["images"].zip([nil, "assets/logo.svg", "data:image/png;base64,iVBORw0KGgo="]).map { |i, src| src ? i.merge("src" => src) : i })
      end
    }
  end

  # Small moving reels asobi made, with every kind of clock part: every
  # motion word, every turn of a react, a trail (laters of a shared part),
  # frames parts with holes and without, a template (one_by_one), frames
  # in a shared part, under a value, photos, and a preview: { name => reel }.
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
      "moving-photos" => with_photos do |lying, clear, logo|
        reel.([lying.(20).animate(0.25) { |c, t| c.move(right: 9 * t).rotate(90 * t) }, red.animate(0.25) { |_, t| clear.(5 + (9 * t)) },
               logo.(9).animate(0.25) { |c, t| c.colored(Asobi.hsl(360 * t, 80, 50)).opacity(0.2 + (t / 2)) },
               logo.(9).shift_color(:navy, :gold, every: 2), lying.(9).spin(every: 2).when_clicked].to_art.in_row(gap: 4))
      end,
      # (0.6.0) loops in beats beside loops in seconds, the tempo from outside
      "moving-beats" => Asobi::Tempo.during(Asobi::Tempo::Setting.new(128.0, ["osc", "/beat"])) do
        reel.([red.move(right: 20).spin(beats: 8).pulse(every: 1, to: 1.2), circle(3).repeat(4).in_row.bounce(beats: 1).one_by_one,
               gold.pulse(beats: 2, to: 2).by(:mouse_x), red.orbit(radius: 10, beats: 4).trail(3), gold.sway(beats: 2).when_pressed("1", toggle: true),
               circle(2).repeat(3).in_row.animate(Asobi.beats(0.5)) { |d, t| d.move(up: 6 * t) }.one_by_one].to_art.in_grid(3, gap: 8))
      end,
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
            "midi" => %w[midi toggle sound note],
            "value" => %w[key from slider beat what band osc midi lo hi hit curve toggle] }.freeze
  ORDER = %w[turn once key from slider beat what band osc midi lo hi hit curve toggle sound note].freeze
  SOURCES = %w[key from slider beat osc midi].freeze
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
    "midi" => [%w[cc:21 cc:0 cc:127 cc:21@2 note:36 note:36@16 note:* note:*@10 pitch pitch@1],
               ["cc:128", "cc:-1", "cc:01", "cc:1.5", "cc:*", "cc:", "cc", "CC:21", "note:36@0", "note:36@17", "note:36@", "note:36@02", "pitch:1", "pitch@", "clock",
                "note:36\n", " cc:21", "cc:21@2@2", "", 21, nil, ["cc:21"]]],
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
  # then 14 to 18 sliders, toggles or OSC addresses, or 30 to 34 MIDI names
  # (around the 16 and the 32 a picture may have), or one slider of any name.
  def values_cases(count: COUNT, seed: SEED + 3)
    random = Random.new(seed)
    Array.new(count) do
      reacts = case random.rand(16)
               when 0 then crowd(random)
               when 1 then [{ "turn" => "value", "slider" => copy(FIELDS["slider"].flatten(1).sample(random:)) }]
               when 2, 3 then Array.new(random.rand(1..4)) { values_react(random, only: "osc") }
               when 4, 5 then Array.new(random.rand(1..2)) { values_react(random, only: "midi") }
               else Array.new(random.rand(1..(random.rand(10).zero? ? 18 : 4))) { values_react(random) }
               end
      values = values_of(reacts, random)
      JSON.generate([values_pass?(reacts, values), values_reel(reacts, values, random)])
    end
  end

  def crowd(random)
    kind = random.rand(4)
    Array.new(random.rand(kind == 3 ? 30..34 : 14..18)) do |i|
      case kind
      when 0 then { "turn" => "value", "slider" => "knob #{i}" }
      when 1 then { "turn" => %w[key value].sample(random:), "key" => "F#{i + 1}", "toggle" => true }
      when 2 then { "turn" => %w[osc value].sample(random:), "osc" => "/knob/#{i}" }
      else { "turn" => %w[midi value].sample(random:), "midi" => "cc:#{i}" }
      end
    end
  end

  # A react of any turn; only: "osc" or "midi", a value of one or that turn.
  def values_react(random, only: nil)
    turn = only ? ["value", only].sample(random:) : random.rand(30).zero? ? %w[slider toggle press].sample(random:) : TURNS.keys.sample(random:)
    allowed = TURNS.fetch(turn, [])
    react = { "turn" => turn }
    sources = turn == "value" ? SOURCES.sample(random.rand(12).zero? ? [0, 2].sample(random:) : 1, random:) : []
    sources = [only] if only && turn == "value" && random.rand(12).positive?
    sources.each { react[_1] = field(_1, random) }
    heard = %w[mic music].include?(react["from"])
    chance = { "key" => 14, "from" => 18, "osc" => 19, "midi" => 19, "toggle" => react.key?("key") || %w[click midi].include?(turn) ? 10 : react.key?("midi") ? 6 : 1, "once" => 10, "sound" => 4, "note" => 4,
               "what" => heard ? 6 : 1, "band" => heard ? 5 : 1, "curve" => 5 } # in 20
    ((turn == "key" ? ["key"] : []) + (turn == "beat" ? ["from"] : []) + (%w[osc midi] & [turn]) + (allowed - SOURCES - %w[lo hi hit])).each do |name|
      react[name] = field(name, random) if random.rand(20) < chance.fetch(name)
    end
    # an address's in: (lo and hi) or hit, now and then one alone, both, or on another source
    if allowed.include?("hit") && random.rand(20) < (react.key?("osc") ? 14 : 1)
      pick = (random.rand(10).zero? ? [%w[lo], %w[hi], %w[hit lo], %w[hit hi lo]] : [%w[lo hi], %w[hit]]).sample(random:)
      pick.each { react[_1] = field(_1, random) }
      react["hi"] = react["lo"] if pick.size == 2 && random.rand(16).zero?
    end
    midi_fit(react, random) if react["midi"].is_a?(String) && random.rand(10).positive?
    react[(ORDER - allowed - ["turn"]).sample(random:)] = field(ORDER[1..].sample(random:), random) if random.rand(16).zero?
    react.sort_by { ORDER.index(_1.first) || ORDER.size }.to_h
  end

  # A MIDI name that goes with the rest of its react: any key and a switch are
  # hits, a pitch is none.
  def midi_fit(react, random)
    value = react["turn"] == "value"
    react["hit"] = true if value && (react["toggle"] || react["midi"].include?("*") || random.rand(3).zero?)
    react["midi"] = react["midi"].sub("pitch", "note:60") if !value || react.key?("hit")
  end

  def field(name, random)
    good, bad = FIELDS.fetch(name)
    copy((random.rand(16).zero? ? bad : good).sample(random:))
  end

  # The values the reacts use, now and then changed, or nil.
  def values_of(reacts, random)
    values = {}
    sliders = reacts.filter_map { _1["slider"] if _1.key?("slider") }.uniq
    toggles = reacts.filter_map { _1["key"] || _1["midi"] if _1["toggle"] }.uniq
    addresses = reacts.filter_map { _1["osc"] if _1.key?("osc") }.uniq
    names = reacts.filter_map { _1["midi"] if _1.key?("midi") }.uniq
    { "sliders" => [sliders, FIELDS["slider"]], "toggles" => [toggles, FIELDS["key"]], "osc" => [addresses, FIELDS["osc"]],
      "midi" => [names, FIELDS["midi"]] }.each do |name, (used, (good, bad))|
      next if used.empty? && random.rand(13).positive? # (five lists: about one case in three has one too many)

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
    sliders = values["sliders"].is_a?(Array) ? values["sliders"].size : 0
    case random.rand(sliders.zero? ? 30 : 6)
    when 0, 1 then values["starts"] = Array.new(sliders) { [0, 0.5, 1, 0.33333].sample(random:) }
    when 2 then values["starts"] = copy(ODD_STARTS.sample(random:))
    end
    values = values.sort_by { %w[sliders starts toggles bands osc midi].index(_1.first) }.to_h # as Ruby writes them
    values.empty? && random.rand(20).positive? ? nil : values
  end

  # (some are right for one slider, or two)
  ODD_STARTS = [[], [0.5], [1, 0], [0, 0, 0], [1.5], [-0.1, 0.2], ["1"], [nil], [[0.5]], 0.5, nil, true, "0", { "0" => 0.5 }].freeze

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

  # cc: and note: with 0 to 127, note:* and pitch, each with @1 to @16 or without.
  def midi?(name)
    return false unless name.is_a?(String)

    what, channel, more = name.split("@", -1)
    kind, number, rest = what.to_s.split(":", -1)
    in_range = ->(text, range) { range.include?(text.to_i) && text == text.to_i.to_s }
    return false if more || rest || !(channel.nil? || in_range.(channel, 1..16))

    kind == "pitch" ? number.nil? : (kind == "note" && number == "*") || (%w[cc note].include?(kind) && in_range.(number.to_s, 0..127))
  end

  # A pitch is a value, any key a hit; only a hit is a switch.
  def midi_pass?(react)
    return react["turn"] != "midi" unless react.key?("midi")

    hit = react["turn"] == "midi" || react.key?("hit")
    hit ? !react["midi"].start_with?("pitch") : !react["midi"].include?("*") && !react.key?("toggle")
  end

  def react_pass?(react, bands)
    turn = react["turn"]
    good = { "key" => method(:key?), "slider" => method(:slider?), "toggle" => true.method(:equal?), "once" => true.method(:equal?),
             "from" => (turn == "beat" ? %w[mic music] : %w[mouse_x mouse_y mic music]).method(:include?),
             "beat" => %w[mic music].method(:include?), "what" => %w[low mid high pitch].method(:include?),
             "band" => ->(v) { v.is_a?(Integer) && v >= 0 && v < bands }, "sound" => %w[pop kick snare hat clap bell].method(:include?),
             "note" => ->(v) { v.is_a?(Integer) && v.between?(0, 127) }, "osc" => method(:address?), "midi" => method(:midi?),
             "lo" => method(:number?), "hi" => method(:number?), "hit" => true.method(:equal?),
             "curve" => ->(v) { v.is_a?(Array) && v.size.between?(2, 61) && v.all? { |n| number?(n) && n.between?(0, 1) } } }
    return false unless TURNS.key?(turn) && (react.keys - ["turn"] - TURNS[turn]).empty?
    return false unless react.all? { |name, v| name == "turn" || good.fetch(name).call(v) }

    !(react.key?("sound") && react.key?("note")) && !(react.key?("what") && react.key?("band")) &&
      (!(react.key?("what") || react.key?("band")) || %w[mic music].include?(react["from"])) &&
      (turn != "beat" || react.key?("from")) && (turn != "value" || SOURCES.count { react.key?(_1) } == 1) &&
      (!react.key?("toggle") || react.key?("key") || react.key?("midi") || turn == "click") && midi_pass?(react) && (turn != "osc" || react.key?("osc")) &&
      (!(react.key?("lo") || react.key?("hi")) || (react.key?("osc") && !react.key?("hit") && number?(react["lo"]) &&
                                                   number?(react["hi"]) && react["lo"] != react["hi"])) &&
      (!react.key?("hit") || react.key?("osc") || react.key?("midi"))
  end

  # Where the sliders start: a number from 0 to 1 for each of them.
  def starts_pass?(starts, sliders)
    starts.is_a?(Array) && sliders.is_a?(Array) && starts.size == sliders.size && starts.all? { number?(_1) && _1.between?(0, 1) }
  end

  def values_declared?(reacts, values)
    used = { "sliders" => reacts.filter_map { _1["slider"] }.uniq, "toggles" => reacts.filter_map { _1["key"] || _1["midi"] if _1["toggle"] }.uniq,
             "osc" => reacts.filter_map { _1["osc"] }.uniq, "midi" => reacts.filter_map { _1["midi"] }.uniq }
    good = { "sliders" => method(:slider?), "toggles" => ->(v) { key?(v) || midi?(v) }, "osc" => method(:address?), "midi" => method(:midi?) }
    banded = reacts.any? { _1.key?("band") }
    return used.values.all?(&:empty?) && !banded if values.nil?
    return false if values.empty? || banded != values.key?("bands")
    return false unless !values.key?("starts") || starts_pass?(values["starts"], values["sliders"])

    used.all? do |name, names|
      list = values[name]
      next !values.key?(name) if names.empty?

      list.is_a?(Array) && list.size.between?(1, name == "midi" ? 32 : 16) && list.all? { good[name].call(_1) } &&
        list.uniq.size == list.size && list.sort == names.sort
    end
  end

  # --- 0.6.0's beats (DESIGN.md section 19, "拍:持ち方"): a small reel of words
  # and frames in seconds and in beats, its tempo and what it follows, good
  # and now and then bad, with the answer of the rules written again here.
  def beats_cases(count: COUNT, seed: SEED + 7)
    random = Random.new(seed)
    Array.new(count) do
      reel = beats_reel(random)
      JSON.generate([beats_pass?(reel), reel])
    end
  end

  BPM = [[120, 128.5, 60, 1e-3, 999], [0, -120, "120", nil, [120], { "bpm" => 120 }, true, 1e-320]].freeze
  SIGNALS = { "osc" => [["/beat", "/a/b", "/#{"x" * 63}"], ["beat", "/", "/b t", "/#{"x" * 64}", 1, nil]], "midi" => [["clock"], ["Clock", "start", "", 1, nil, true]],
              "key" => [["t", " ", "Enter", "😀"], ["", "ab-c", 1, nil]] }.freeze
  LOOPS = [[1, 0.5, 2.0, 1e-9, { "beats" => 1 }, { "beats" => 0.25 }, { "beats" => 7 }, { "beats" => 1 }, { "beats" => 2 }],
           [0, -1, "1", nil, [1], {}, { "beats" => 0 }, { "beats" => -1 }, { "beats" => "1" }, { "beats" => nil }, { "beats" => 1, "every" => 1 }, { "beat" => 1 },
            { "beats" => 1e308 }, { "beats" => { "beats" => 1 } }, true]].freeze

  def beats_reel(random)
    pick = ->(pair, one_in = 24) { copy(pair[random.rand(one_in).zero? ? 1 : 0].sample(random:)) }
    nodes = Array.new(random.rand(1..4)) do
      every = pick.(LOOPS)
      next ["frames", 0, every, [0, 0.5, 3, *(-1 if random.rand(8).zero?)].sample(random:), [0, 0, 1, 1]] if random.rand(3).zero?

      word = { "is" => "spin", "every" => every }
      word["delay"] = [0.5, 3, *(0 if random.rand(8).zero?)].sample(random:) if random.rand(4).zero?
      word["peak"] = [0.25, 0.5, 1, 2].sample(random:) if random.rand(4).zero?
      ["word", word, ["draw", 0, 0], [-1, -1, 2, 2]]
    end
    reel = values_reel([], nil, random).merge("frames" => [[[["draw", 0, 0]], []]], "scene" => ["group", nodes])
    if random.rand(8).positive?
      tempo = { "bpm" => pick.(BPM) }
      tempo.delete("bpm") if random.rand(40).zero?
      SIGNALS.keys.sample(random.rand(16).zero? ? 2 : random.rand(2), random:).each { tempo[_1] = pick.(SIGNALS[_1]) }
      tempo["swing"] = 1 if random.rand(40).zero?
      tempo = [nil, 120, [120], "120", {}].sample(random:) if random.rand(40).zero?
      reel["tempo"] = tempo
    end
    address = tempo["osc"] if tempo.is_a?(Hash)
    reel["values"] = { "osc" => [address] } if address && random.rand(12).positive?
    reel["values"] = { "osc" => ["/other"] } if random.rand(40).zero?
    reel
  end

  def beats_pass?(reel)
    return false if reel.key?("tempo") && !tempo_pass?(tempo = reel["tempo"])
    return false unless (tempo && tempo["osc"] ? { "osc" => [tempo["osc"]] } : nil) == reel["values"]

    reel["scene"][1].all? do |kind, *node|
      every, delay, peak = kind == "word" ? node[0].values_at("every", "delay", "peak") : node[1..2]
      loop = loop_seconds(every, tempo && tempo["bpm"]) and (delay.nil? || delay.positive? || (kind == "frames" && delay.zero?)) &&
        (peak.nil? || peak <= (every.is_a?(Hash) ? every["beats"] : loop))
    end
  end

  def positive?(v) = number?(v) && v.positive?

  def tempo_pass?(tempo)
    good = { "bpm" => method(:positive?), "osc" => method(:address?), "midi" => "clock".method(:==), "key" => method(:key?) }
    tempo.is_a?(Hash) && tempo.key?("bpm") && tempo.size <= 2 && tempo.all? { |name, v| good.key?(name) && good[name].call(v) }
  end

  # Seconds of a loop, or nil when it is none.
  def loop_seconds(every, bpm)
    return (every if positive?(every)) unless every.is_a?(Hash)
    return unless bpm && every.keys == ["beats"] && positive?(every["beats"])

    seconds = every["beats"] * 60.0 / bpm
    seconds if seconds.finite? && seconds.positive?
  end

  # --- 0.5.0's items and tracks (DESIGN.md section 18, "コマの新しい書き方:リール"):
  # small reels of one part of items (and one of whole frames), drawing shapes,
  # colours, looks, moves and shared parts of tracks; now and then a number
  # out of range, a text cut short, a track of another length or where none
  # may be, an item the wrong way round. Few frames, items and numbers.
  def items_cases(count: COUNT, seed: SEED + 5)
    random = Random.new(seed)
    Array.new(count) do
      reel = Items.new(random).reel
      JSON.generate([ItemRules.new(reel).pass?, reel])
    end
  end

  # Makes such a reel. A length of nil: where no track may be.
  class Items
    NUMBERS = { "n" => -> { _1.rand(-50.0..50.0).round(3) }, "p" => -> { _1.rand(0.001..50.0).round(3) }, "z" => -> { [0, _1.rand(0.0..9.0).round(3)].sample(random: _1) },
                "a" => -> { [0, 1, _1.rand(0.0..1.0).round(3)].sample(random: _1) }, "A" => -> { _1.rand(0.001..0.999).round(3) },
                "b" => -> { _1.rand(0..255) } }.freeze

    def initialize(random)
      @random = random
      @tracks = []
      @tables = { "colors" => [[0, 0, 0, 1]], "gradients" => [["linear", 0, 0, 9, 9, [0, 0]]], "looks" => [{ "fill" => 0 }], "shapes" => [["circle", 1]], "shared" => [["draw", 0, 0]] }
      @images = Array.new(2) { |i| { "id" => i.to_s * 12, "src" => "/image/#{i.to_s * 12}" } }
    end

    def slip?(one_in = 60) = @random.rand(one_in).zero?

    def reel
      n = @random.rand(1..6)
      items = Array.new(@random.rand(0..5)) do
        first, last = Array.new(2) { @random.rand(n) }.minmax
        node = node(last - first + 1, 0)
        first, last = [[last, first], [first - 1, last], [first, n], [first + 0.5, last]].sample(random: @random) if slip?
        [first, last, node]
      end
      part = { "n" => slip? ? [0, -1, 3601, 2.5].sample(random: @random) : n, "items" => items }
      part["between"] = slip?(20) ? false : true if @random.rand(4).zero?
      frames = [part, Array.new(2) { [node(nil, 1)] }]
      scene = ["group", [["frames", 0, 1, 0, [0, 0, 9, 9]], ["frames", 1, 2, 0, [0, 0, 9, 9]], node(nil, 1)]]
      reel = { "asobi" => "canvas", "v" => 1, "view" => [0, 0, 10, 10], "background" => [255, 255, 255, 1], "fps" => 60 }
      reel["tracks"] = @tracks if @tracks.any? || slip?
      reel["images"] = @images
      reel.merge(@tables.slice("colors", "gradients", "looks", "shapes"), "fonts" => [], "shared" => @tables["shared"], "frames" => frames,
                 "scene" => scene, "code" => nil, "error" => nil)
    end

    # A number of +kind+ (check.js's letters), or a track of them +length+ long.
    def number(kind, length)
      kind = NUMBERS.keys.sample(random: @random) if slip?(200)
      length = @random.rand(1..6) if slip?(length ? 200 : 400)
      return NUMBERS[kind].call(@random) if !length || @random.rand(3).zero?

      used = @tracks.each_index.select { |i| @made && @made[i] == [kind, length] }
      return [used.sample(random: @random)] if used.any? && @random.rand(3).zero?

      (@made ||= [])[@tracks.size] = [kind, length]
      unit = (kind == "b") ^ slip?(200) ? 1 : 1000
      numbers = Array.new(length) { NUMBERS[kind].call(@random) }
      numbers = Array.new(length, numbers[0]) if @random.rand(4).zero?
      @tracks << broken(WholeReel.text(numbers.map { (_1 * unit).round }, way: @random.rand(3), unit:))
      [@tracks.size - 1]
    end

    def broken(text)
      return text unless slip?(100)

      at = @random.rand(text.size)
      odd = @random.rand(31..127).chr
      [text[0, at], text + odd, text[0, at] + odd + text[at + 1..], text[0, at] + text[at + 1..]].sample(random: @random)
    end

    def numbers(kinds, length) = kinds.chars.map { number(_1, length) }

    # The place in table +name+ of a plain entry, or of a new one made by the block.
    def entry(name, length)
      return @random.rand(@tables[name].size) if slip?(150)
      return 0 if @random.rand(3).zero?

      made = yield
      @tables[name].push(made).size - 1
    end

    def colour(length) = entry("colors", length) { numbers("bbba", length) }

    def gradient(length)
      entry("gradients", length) { @random.rand(2).zero? ? ["linear", *numbers("nnnn", length), [colour(length), 0]] : ["radial", *numbers("nnz", length), [0, colour(length), 0]] }
    end

    # own: a photo's own colours, now and then on another shape.
    def look(length, own: false)
      entry("looks", length) do
        fill = @random.rand(3).zero? ? { "fill_gradient" => gradient(length) } : { "fill" => colour(length) }
        fill = { "own" => true } if own ^ slip?
        @random.rand(2).zero? ? fill : fill.merge("stroke" => colour(length), "width" => number("p", length))
      end
    end

    # A shape in a look.
    def draw(length)
      shape = shape(length)
      own = @tables["shapes"][shape][0] == "image" && @random.rand(2).zero?
      ["draw", shape, look(length, own:)]
    end

    def shape(length)
      entry("shapes", length) do
        case @random.rand(5)
        when 4 then ["image", slip? ? 2 : @random.rand(2), *numbers("pp", length)]
        when 0 then ["circle", number("p", length)]
        when 1 then ["ellipse", *numbers("pp", length)]
        when 2 then ["rect", *numbers("nnpp", length)]
        else ["path", [0, *numbers("nn", length), 2, *numbers("nnnnnn", length), 4], "nonzero"]
        end
      end
    end

    def node(length, depth)
      case depth > 3 ? 0 : @random.rand(9)
      when 0, 1 then draw(length)
      when 2, 3 then ["move", *numbers("nn", length), node(length, depth + 1)]
      when 4 then ["place", numbers("nnnnnn", length), node(length, depth + 1)]
      when 5 then ["group", Array.new(2) { node(length, depth + 1) }]
      when 6 then ["look", { "alpha" => number("A", length), "effects" => [["glow", number("z", length), colour(length)]], "region" => numbers("nnpp", length) }, node(length, depth + 1)]
      when 7 then ["react", { "turn" => "click" }, node(length, depth + 1)]
      else ["use", entry("shared", length) { node(length, depth + 1) }]
      end
    end
  end

  # The rules, once more: does check.js pass one of Items' reels? A look at a
  # thing answers how long the tracks in it are (none: []), each one's
  # numbers as their place asks, and all in one thing alike.
  class ItemRules
    KINDS = { "n" => ->(_) { true }, "p" => ->(v) { v.positive? }, "z" => ->(v) { v >= 0 }, "a" => ->(v) { v.between?(0, 1) },
              "A" => ->(v) { v.positive? && v < 1 }, "b" => ->(v) { v == v.to_i && v.between?(0, 255) } }.freeze

    def initialize(reel) = @reel = reel

    def pass?
      catch(:refused) do
        @tracks = @reel.fetch("tracks", []).map { |text| read(text) }
        @lives = {}
        %w[colors gradients looks shapes shared].each { |name| @reel[name].each_index { |i| life(name, i) } }
        part, whole = @reel["frames"]
        refused unless part["n"].is_a?(Integer) && part["n"].between?(1, 3600) && part.fetch("between", true) == true
        part["items"].each do |first, last, node|
          refused unless first.is_a?(Integer) && last.is_a?(Integer) && first >= 0 && first <= last && last < part["n"]
          refused unless (node(node) - [last - first + 1]).empty?
        end
        refused unless (whole.flatten(1) + [@reel["scene"]]).all? { node(_1).empty? }
        true
      end
    end

    def refused = throw(:refused, false)

    def read(text)
      refused unless text.match?(/\A[0-5][ !\#-;=?-\[\]-~]+\z/)
      WholeReel.read(text)
    rescue ArgumentError
      refused
    end

    def one(lengths) = lengths.uniq.then { _1.size > 1 ? refused : _1 }

    def number(value, kind)
      return KINDS[kind].call(value) ? [] : refused unless value.is_a?(Array)

      all, unit = @tracks[value[0]]
      all.each { refused unless KINDS[kind].call(unit == 1 ? _1 : _1 / 1000.0) }
      [all.size]
    end

    def numbers(values, kinds) = one(values.zip(kinds.chars).flat_map { |v, kind| number(v, kind) })

    def life(name, index)
      @lives[[name, index]] ||=
        begin
          entry = @reel[name][index]
          case name
          when "colors" then numbers(entry, "bbba")
          when "gradients" then one(numbers(entry[1..-2], entry[0] == "linear" ? "nnnn" : "nnz") + entry[-1].flat_map { life("colors", _1) })
          when "looks" then one(look(entry))
          when "shapes" then shape(entry)
          else
            refused if uses(entry).any? { _1 >= index } # only the parts before it
            node(entry)
          end
        end
    end

    def look(look)
      look.flat_map do |field, value|
        case field
        when "own" then []
        when "fill_gradient" then life("gradients", value)
        when "width" then number(value, "p")
        else life("colors", value)
        end
      end
    end

    def shape(shape)
      kind, *rest = shape
      return numbers(rest[0][1, 2] + rest[0][4, 6], "nnnnnnnn") if kind == "path"
      return rest.shift < @reel["images"].size ? numbers(rest, "pp") : refused if kind == "image"

      numbers(rest, { "circle" => "p", "ellipse" => "pp", "rect" => "nnpp" }.fetch(kind))
    end

    def uses(node)
      case node[0]
      when "use" then [node[1]]
      when "group" then node[1].flat_map { uses(_1) }
      when "draw", "frames" then []
      else uses(node[-1])
      end
    end

    def node(node)
      kind, *rest = node
      one(case kind
          when "draw"
            refused if @reel["looks"][rest[1]].key?("own") && @reel["shapes"][rest[0]][0] != "image"
            life("shapes", rest[0]) + life("looks", rest[1])
          when "move" then numbers(rest[0, 2], "nn") + node(rest[2])
          when "place" then numbers(rest[0], "nnnnnn") + node(rest[1])
          when "group" then rest[0].flat_map { node(_1) }
          when "react" then node(rest[1])
          when "use" then life("shared", rest[0])
          when "frames" then []
          else
            glow = rest[0]["effects"][0]
            number(rest[0]["alpha"], "A") + number(glow[1], "z") + life("colors", glow[2]) + numbers(rest[0]["region"], "nnpp") + node(rest[1])
          end)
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
    "values.jsonl" => CanvasFuzz.values_cases(count:, seed: seed + 3),
    "items.jsonl" => CanvasFuzz.items_cases(count:, seed: seed + 5),
    "beats.jsonl" => CanvasFuzz.beats_cases(count:, seed: seed + 7) }.each do |file, cases|
    File.write(File.join(out, file), cases.join("\n") << "\n")
    puts "#{cases.size} cases in #{File.join(out, file)}"
  end
end
