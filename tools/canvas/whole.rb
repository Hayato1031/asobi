# frozen_string_literal: true

require "json"

# A Canvas reel's frames parts written as items and tracks
# (docs/canvas-reel-v1.md, "Frames" and "Tracks"), read back into whole
# frames: what a reel said before 0.5.0. Written from the page alone, on
# purpose without a line of lib/asobi: the tests and tools/canvas/same.rb hold
# canvas.rb, check.js and paint.js to it.
#
#   WholeReel.of(reel)            the same reel with every frame written out, no tracks (a move
#                                 whose tracks are at 0, 0 is left out, as canvas.rb does)
#   WholeReel.pictures(reel)      what each frame draws, for == whatever the tables' order
#   WholeReel.unheld(reel)        without the reacts in its items that only keep a place: a circle nobody
#                                 sees in each (whole frames have none, and are not drawn with what
#                                 reacts to one thing in a frame and to another in the next)
#   WholeReel.numbers("1fy+[8")   a track's numbers
module WholeReel
  LETTERS = ((33..126).map(&:chr) - ["\"", "<", ">", "\\"]).freeze
  MOST = 8_000_000 # numbers in a reel's tracks: a repeat past it is refused before it takes memory

  module_function

  # The numbers of a track's text, each x of [x, how many make 1].
  def read(text)
    raise ArgumentError, "no track: #{text[0, 40].inspect}" unless text.match?(/\A[0-5]./m)

    way = text[0].to_i % 3
    digits = text[1..].chars
    out = []
    before = [0, 0]
    difference = nil
    until digits.empty?
      again = digits.first == " " && digits.shift
      whole = take(digits)
      raise ArgumentError, "a repeat with nothing before it" if again && !difference
      raise ArgumentError, "more than #{MOST} numbers" if out.size + (again ? whole : 1) > MOST

      difference = whole.even? ? whole / 2 : -(whole + 1) / 2 unless again
      (again ? whole : 1).times do
        x = [difference, before[0] + difference, (2 * before[0]) - before[1] + difference][way]
        raise ArgumentError, "a number past Int32 in #{text[0, 40].inspect}" unless x.between?(-2**31, (2**31) - 1)

        out << x
        before = [x, before[0]]
      end
    end
    [out, text[0].to_i < 3 ? 1000 : 1]
  end

  # One whole number off the front of +digits+: 45 at a time, the low ones first.
  def take(digits)
    whole = 0
    place = 1
    loop do
      digit = LETTERS.index(digits.shift) or raise ArgumentError, "a whole number cut short"
      return whole + (digit * place) if digit < 45

      whole += (digit - 45) * place
      place *= 45
    end
  end

  def numbers(text) = read(text).then { |all, unit| all.map { unit == 1 ? _1 : tidy(_1 / 1000.0) } }

  # 3.0 as 3, as canvas.rb writes it.
  def tidy(number) = number == number.to_i ? number.to_i : number

  # A track's text for the whole numbers +all+ (times 1000 with unit 1000):
  # the way is asked for, repeats as they come.
  def text(all, way: 1, unit: 1000)
    before = [0, 0]
    differences = all.map do |x|
      d = [x, x - before[0], x - (2 * before[0]) + before[1]][way]
      before = [x, before[0]]
      d
    end
    out = +(way + (unit == 1 ? 3 : 0)).to_s
    differences.chunk_while { _1 == _2 }.each do |run|
      word = put(run[0].negative? ? (-2 * run[0]) - 1 : 2 * run[0])
      again = run.size > 1 ? " #{put(run.size - 1)}" : ""
      out << (again.size < word.size * (run.size - 1) ? word + again : word * run.size)
    end
    out
  end

  def put(whole)
    out = +""
    while whole >= 45
      out << LETTERS[(whole % 45) + 45]
      whole /= 45
    end
    out << LETTERS[whole]
  end

  # +reel+ with whole frames and plain tables: what an item's tracks make of
  # a colour, a gradient, a look, a shape or a shared part is a table entry of
  # its own, made at its first use (and once, however many frames use it).
  def of(reel)
    return reel unless reel.key?("tracks") || reel.fetch("frames", []).any?(Hash)

    Reader.new(reel).reel
  end

  # What each frames part draws, frame by frame, each a list of nodes with
  # what their numbers point to in the tables in their place: equal exactly
  # when the frames are, whatever the order of the tables. +book+ makes a
  # node once: two reels compared share it. (["shared", ...] and
  # ["frames", ...] stand in their places as what they draw, a place that
  # only moves as a move, and a move by 0, 0 as what it moves: an item has
  # one where its way goes through 0, 0.)
  # +ends+: the parts of which only the first frame and the last count (what
  # a whole reel has of those that straight(reel) says of the other one).
  def pictures(reel, book = {}, ends: []) = Reader.new(reel, book).pictures(ends)

  # The numbers of the parts that follow a value straight: they have two
  # frames, and the browser shows what is between those.
  def straight(reel)
    reel.fetch("frames", []).each_index.select { |i| reel["frames"][i].then { _1.is_a?(Hash) && _1["between"] && _1["n"] == 2 } }
  end

  def unheld(reel)
    unseen = reel["shapes"].index(["circle", 0.001]) or return reel
    held = ->(node) { node[0] == "react" && node[2][0, 2] == ["draw", unseen] }
    left = lambda do |node|
      next node unless node.is_a?(Array)
      next node.map(&left) unless node[0] == "group"

      nodes = node[1].reject(&held).map(&left)
      nodes.size == 1 && node[1].size > 1 ? nodes[0] : ["group", nodes]
    end
    frames = reel["frames"].map do |part|
      part.is_a?(Hash) ? part.merge("items" => part["items"].reject { held[_1[2]] }.map { |a, z, node| [a, z, left[node]] }) : part
    end
    reel.merge("frames" => frames)
  end

  class Reader
    TABLES = %w[colors gradients looks shapes shared].freeze

    def initialize(reel, book = {})
      @reel = reel
      @book = book
      @tracks = reel.fetch("tracks", []).map { WholeReel.numbers(_1) }
      @tables = TABLES.to_h { |name| [name, reel.fetch(name).dup] }
      @places = TABLES.to_h { |name| [name, {}] } # what is in a table by now: { entry => its place }
      @tracked = TABLES.to_h { |name| [name, {}] } # { place in the reel's table => has it tracks? }
      @given = TABLES.to_h { |name| [name, {}] } # { place of an entry with tracks => it is given to a plain one }
      @made = {}
    end

    def reel
      frames = @reel.fetch("frames", []).map { |part| frames_of(part) }
      # no frame names an entry with tracks now: where no plain one took its place, one that nothing names
      %w[shared looks gradients shapes colors].each do |name|
        @reel[name].each_with_index do |entry, i|
          next if !tracked?(name, i) || @given[name][i]

          @tables[name][i] = name == "shared" ? ["draw", 0, 0] : plain(name, entry, 0)
        end
      end
      out = @reel.except("tracks").merge(@tables, "frames" => frames)
      out.delete("frames") unless @reel.key?("frames")
      out
    end

    # A part's frames, each a list of nodes.
    def frames_of(part)
      return part if part.is_a?(Array)

      out = Array.new(part.fetch("n")) { [] }
      part.fetch("items").each { |first, last, node| (first..last).each { |t| out[t] << at(node, t - first) } }
      out
    end

    # +node+ with the tracks' numbers at +t+ of its item.
    def at(node, t)
      kind, *rest = node
      case kind
      when "draw" then ["draw", entry("shapes", rest[0], t), entry("looks", rest[1], t)]
      when "group", "tiles" then [kind, rest[0].map { at(_1, t) }]
      when "move"
        x, y = rest.first(2).map { number(_1, t) }
        rest.first(2).any?(Array) && x == 0 && y == 0 ? at(rest[2], t) : ["move", x, y, at(rest[2], t)]
      when "place" then ["place", rest[0].map { number(_1, t) }, at(rest[1], t)]
      when "look" then ["look", layer(rest[0], t), at(rest[1], t)]
      when "use" then ["use", entry("shared", rest[0], t)]
      when "word", "react", "later" then [kind, rest[0], at(rest[1], t), *rest[2..]]
      when "frames" then rest.size > 4 ? ["frames", *rest[0, 4], at(rest[4], t)] : node
      when "hole" then node
      else raise ArgumentError, "a node #{kind.inspect}"
      end
    end

    def number(value, t) = value.is_a?(Array) ? @tracks.fetch(value.fetch(0)).fetch(t) : value

    # A look node's fields.
    def layer(look, t)
      look.to_h do |name, value|
        [name, case name
               when "alpha" then number(value, t)
               when "sheet" then [entry("gradients", value[0], t), *value[1..].map { number(_1, t) }]
               when "region" then value.map { number(_1, t) }
               when "effects" then value.map { effect(_1, t) }
               else value
               end]
      end
    end

    def effect(effect, t)
      kind, *rest = effect
      return [kind, at(rest[0], t)] if %w[clip tile].include?(kind)

      colour = kind == "shadow" || rest.size == 2 ? [entry("colors", rest.pop, t)] : []
      [kind, *rest.map { number(_1, t) }, *colour]
    end

    # The place in table +name+ of its entry +index+ at +t+: itself, or that of
    # a plain one made of its numbers then.
    def entry(name, index, t)
      return index unless tracked?(name, index)

      @made[[name, index, t]] ||= place(name, plain(name, @reel[name][index], t), index)
    end

    # The first plain one takes the place of the one with tracks, the others
    # come at the end (all of the shared parts: those they use come before them).
    def place(name, made, index)
      places = @places[name]
      @tables[name].each_with_index { |entry, i| places[entry] ||= i unless tracked?(name, i) } if places.empty?
      places[made] ||=
        if name == "shared" || @given[name][index] then @tables[name].push(made).size - 1
        else
          @given[name][index] = true
          @tables[name][index] = made
          index
        end
    end

    def plain(name, entry, t)
      case name
      when "colors" then entry.map { number(_1, t) }
      when "gradients" then [entry[0], *entry[1..-2].map { number(_1, t) }, entry[-1].map { entry("colors", _1, t) }]
      when "looks"
        entry.to_h do |field, value|
          [field, case field
                  when "fill", "stroke" then entry("colors", value, t)
                  when "fill_gradient", "stroke_gradient" then entry("gradients", value, t)
                  when "width" then number(value, t)
                  else value
                  end]
        end
      when "shapes" then entry[0] == "path" ? ["path", entry[1].map { number(_1, t) }, entry[2]] : entry.map { number(_1, t) }
      else at(entry, t)
      end
    end

    # Has entry +index+ of table +name+ tracks in it, or in what it points to?
    def tracked?(name, index)
      known = @tracked[name]
      return known[index] if known.key?(index)

      entry = @reel[name].fetch(index)
      known[index] =
        case name
        when "colors" then entry.any?(Array)
        when "gradients" then entry[1..-2].any?(Array) || entry[-1].any? { tracked?("colors", _1) }
        when "looks"
          entry["width"].is_a?(Array) || %w[fill stroke].any? { entry[_1] && tracked?("colors", entry[_1]) } ||
          %w[fill_gradient stroke_gradient].any? { entry[_1] && tracked?("gradients", entry[_1]) }
        when "shapes" then (entry[0] == "path" ? entry[1] : entry).any?(Array)
        else moving?(entry)
        end
    end

    # Has a node of a shared part a track in it?
    def moving?(node)
      kind, *rest = node
      case kind
      when "draw" then tracked?("shapes", rest[0]) || tracked?("looks", rest[1])
      when "group", "tiles" then rest[0].any? { moving?(_1) }
      when "move" then rest[0].is_a?(Array) || rest[1].is_a?(Array) || moving?(rest[2])
      when "place" then rest[0].any?(Array) || moving?(rest[1])
      when "use" then tracked?("shared", rest[0])
      when "frames" then rest.size > 4 && moving?(rest[4])
      when "look" then moving_layer?(rest[0]) || moving?(rest[1])
      when "word", "react", "later" then moving?(rest[1])
      end
    end

    def moving_layer?(look)
      look["alpha"].is_a?(Array) || look.fetch("region", []).any?(Array) ||
        (look.key?("sheet") && (tracked?("gradients", look["sheet"][0]) || look["sheet"][1..].any?(Array))) ||
        look.fetch("effects", []).any? do |kind, *rest|
          next moving?(rest[0]) if %w[clip tile].include?(kind)

          colour = rest.pop if kind == "shadow" || rest.size == 2
          rest.any?(Array) || (colour && tracked?("colors", colour))
        end
    end

    # --- pictures -----------------------------------------------------------

    def pictures(ends = [])
      @whole = reel
      ends.each { |i| @whole["frames"][i] = @whole["frames"][i].values_at(0, -1) }
      @parts = {}
      @shared = {}
      @seen = {}.compare_by_identity
      { "scene" => seen(@whole["scene"]), "frames" => Array.new(@whole.fetch("frames", []).size) { part(_1) } }
    end

    # The number of +key+ in the book: the same for the same key.
    def note(key) = @book[key] ||= @book.size

    def part(index) = @parts[index] ||= @whole["frames"][index].map { |list| note(["list", *list.map { seen(_1) }]) }

    def seen(node)
      @seen[node] ||=
        begin
          kind, *rest = node
          case kind
          when "draw" then note(["draw", @whole["shapes"][rest[0]].then { |s| s[0] == "text" ? [*s[0, 3], @whole["fonts"][s[3]], *s[4..]] : s }, look(@whole["looks"][rest[1]])])
          when "group", "tiles" then note([kind, *rest[0].map { seen(_1) }])
          when "move" then rest[0, 2] == [0, 0] ? seen(rest[2]) : note(["move", rest[0], rest[1], seen(rest[2])])
          when "place"
            *turn, x, y = rest[0]
            turn == [1, 0, 0, 1] ? seen(["move", x, y, rest[1]]) : note(["place", rest[0], seen(rest[1])])
          when "later" then note(["later", rest[0], seen(rest[1])])
          when "react" then note(["react", rest[0], seen(rest[1])])
          when "word" then note(["word", word(rest[0]), seen(rest[1]), rest[2]])
          when "use" then @shared[rest[0]] ||= seen(@whole["shared"][rest[0]])
          when "frames" then note(["frames", *part(rest[0]), "every", *rest[1, 3], rest[4] && seen(rest[4])])
          when "look" then note(["look", seen_layer(rest[0]), seen(rest[1])])
          else note(node)
          end
        end
    end

    def colour(index) = @whole["colors"][index]
    def gradient(index) = @whole["gradients"][index].then { |g| [*g[0..-2], g[-1].map { colour(_1) }] }

    def look(look)
      look.to_h do |name, value|
        [name, case name
               when "fill", "stroke" then colour(value)
               when "fill_gradient", "stroke_gradient" then gradient(value)
               else value
               end]
      end
    end

    def word(word)
      return word unless word["is"] == "shift_color"

      word.to_h { |name, value| [name, %w[from to].include?(name) ? colour(value) : name == "more" ? value.map { colour(_1) } : value] }
    end

    def seen_layer(look)
      look.to_h do |name, value|
        [name, case name
               when "sheet" then [gradient(value[0]), *value[1..]]
               when "effects"
                 value.map do |kind, *rest|
                   next [kind, seen(rest[0])] if %w[clip tile].include?(kind)

                   kind == "shadow" || rest.size == 2 ? [kind, *rest[0..-2], colour(rest[-1])] : [kind, *rest]
                 end
               else value
               end]
      end
    end
  end
end
