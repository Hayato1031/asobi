# frozen_string_literal: true

require_relative "test_helper"
require_relative "photo_files"
require "json"
require "objspace"
require "timeout"

# Values where the picture words take numbers (0.5.0, DESIGN.md section 18,
# "値を数の所に"): circle(10 + low * 40), star.move(right: x * 50). Where the
# value is at v, the picture is the one written with the number of that
# place; and the reel plays it as a reaction to the value. The sums are
# test/value_sums_test.rb's.
class ValueWordsTest < Minitest::Test
  include PhotoFiles

  Clock = Asobi::Clock
  ValuePart = Asobi::ValuePart
  CHECK = File.expand_path("../lib/asobi/web/check.js", __dir__)
  # Each line of the file is a reel: the ones the browser's check refuses.
  CHECKER = <<~JS
    const check = require(process.argv[1]), refused = {};
    for (const line of require("fs").readFileSync(process.argv[2], "utf8").trim().split("\\n")) {
      const [name, reel] = JSON.parse(line);
      try { check.reel(reel); } catch (e) { refused[name] = e.message; }
    }
    console.log(JSON.stringify(refused));
  JS

  # Draws each picture of a value where that is at some places, and the one
  # written with the number of the place, with the browser's painter on fake
  # canvases: { name: [the farthest two numbers are apart, or both calls when
  # they are not the same, for each place] }.
  PAINTER = <<~'JS'
    const { Canvas, load, leaning, record } = require(process.argv[1]), page = load(process.argv[2], process.argv[3], undefined, undefined, leaning);
    const parse = require("vm").runInContext("JSON.parse", page), out = {};
    // What drawing it asks a canvas for, and the numbers in that (those of a colour as hundredths).
    function asked(reel, v) {
      const p = page.AsobiPaint.prepare(page.AsobiCheck.reel(parse(JSON.stringify(reel)))), c = Canvas().getContext("2d");
      const draw = () => p.draw(c, 400, 300, { t: 0.3, drive: p.reacts.map(() => v) }), ids = new Map(), numbers = [];
      draw();
      return [JSON.stringify(record(draw))
        .replace(/"canvas":(\d+)/g, (_, id) => (ids.has(id) || ids.set(id, "c".repeat(ids.size)), ids.get(id)))
        .replace(/rgba\((.*?),(.*?),(.*?),/g, (_, ...rgb) => `rgba(${rgb.slice(0, 3).map((n) => n / 100)},`)
        .replace(/-?\d+(\.\d+)?(e-?\d+)?/g, (n) => (numbers.push(+n), "#")), numbers];
    }
    for (const { name, reel, wants } of JSON.parse(require("fs").readFileSync(0, "utf8"))) {
      out[name] = wants.map(([v, want]) => {
        const [a, m] = asked(reel, v), [b, n] = asked(want, v);
        return a === b ? Math.max(...m.map((x, i) => Math.abs(x - n[i]))) : [a, b];
      });
    }
    console.log(JSON.stringify(out));
  JS

  # What turns each react in Clock.at, by what it follows: "music",
  # "mouse_x", a slider's name ..., or for a click its turn.
  Drives = Class.new(Hash) do
    def fetch(react, _other = nil) = super(react.fields[:from] || react.fields[:slider] || react.turn)
  end

  def low = by(:music, :low)
  def high = by(:music, :high)
  def dots = (1..6).map { circle(_1) }.to_art
  def flower = petal(20, 9).repeat(6).in_fan

  # Every number the picture words take, as a word with that number (one from
  # 0 to 1, so that opacity takes it too).
  WORDS = {
    "circle" => ->(n) { circle(n) },
    "circle(radius:)" => ->(n) { circle(radius: n) },
    "ellipse, the width" => ->(n) { ellipse(n, 20) },
    "ellipse, the height" => ->(n) { ellipse(30, n) },
    "ellipse(width:, height:)" => ->(n) { ellipse(width: n * 3, height: n) },
    "rect, the width" => ->(n) { rect(n, 20) },
    "rect(height:)" => ->(n) { rect(height: n) },
    "rect, both" => ->(n) { rect(n, n * 2) },
    "square" => ->(n) { square(n) },
    "square(size:)" => ->(n) { square(size: n) },
    "triangle" => ->(n) { triangle(n) },
    "polygon, the radius" => ->(n) { polygon(6, n) },
    "polygon(radius:)" => ->(n) { polygon(radius: n) },
    "star, the radius" => ->(n) { star(5, n) },
    "star(radius:)" => ->(n) { star(radius: n) },
    "star(inner:)" => ->(n) { star(5, 20, inner: n) },
    "line" => ->(n) { line(n) },
    "text(size:)" => ->(n) { text("ruby", size: n) },
    "text(weight:)" => ->(n) { text("ruby", weight: 1 + n * 900) },
    "text(spacing:)" => ->(n) { text("ruby", spacing: n * 9 - 3) },
    "text(size:, weight:, spacing:)" => ->(n) { text("ruby", size: 9 + n, weight: 300 + n, spacing: n) },
    "path, a point" => ->(n) { path([0, 0], [40, n], [80, 0]) },
    "path(closed:, smooth:), points" => ->(n) { path([0, n], [40, 1 - n], [80, 0], closed: true, smooth: true) },
    "path, one Array of points" => ->(n) { path([[0, 0], [n, 9], [80, 0]]) },
    "arc, the radius" => ->(n) { arc(n) },
    "arc(from:, to:)" => ->(n) { arc(20, from: n * 90, to: 100 + n * 90) },
    "wave, the length" => ->(n) { wave(n) },
    "wave, the height" => ->(n) { wave(100, n) },
    "ring, the radius" => ->(n) { ring(5 + n, 4) },
    "ring, the thickness" => ->(n) { ring(20, n) },
    "heart" => ->(n) { heart(n) },
    "petal, the length" => ->(n) { petal(n) },
    "petal(width:)" => ->(n) { petal(width: n) },
    "space, both" => ->(n) { space(n) + circle(4) },
    "space, the height" => ->(n) { space(20, n) + circle(4) },
    "hsl, the hue" => ->(n) { circle.colored(hsl(n)) },
    "hsl, the saturation" => ->(n) { circle.colored(hsl(200, n)) },
    "hsl, the lightness" => ->(n) { circle.colored(hsl(200, 70, n * 100)) },
    "move(right:)" => ->(n) { star.move(right: n) },
    "move(left:)" => ->(n) { star.move(left: n) },
    "move(up:)" => ->(n) { star.move(up: n, right: 3) },
    "move(down:)" => ->(n) { star.move(down: n) },
    "rotate" => ->(n) { rect.rotate(n * 90) },
    "rotate(around: a name)" => ->(n) { rect.rotate(n * 90, around: :bottom) },
    "rotate(around: a point)" => ->(n) { rect.rotate(30, around: [n, 4]) },
    "scale" => ->(n) { rect.scale(n) },
    "scale(width:)" => ->(n) { rect.scale(width: n) },
    "scale(height:, from: a name)" => ->(n) { rect.scale(height: n, from: :bottom) },
    "scale(from: a point)" => ->(n) { rect.scale(2, from: [3, n]) },
    "colored, a colour" => ->(n) { star.colored(hsl(n * 360, 90, 60)) },
    "colored, several colours" => ->(n) { (star + circle).colored(hsl(n * 360, 90, 60), :navy) },
    "colored(from:)" => ->(n) { star.colored(from: hsl(n * 360, 90, 60), to: :navy) },
    "colored(to:)" => ->(n) { star.colored(from: :gold, to: hsl(n * 360, 90, 60)) },
    "colored(angle:)" => ->(n) { star.colored(from: :gold, to: :navy, angle: n * 90) },
    "colored(all: true)" => ->(n) { (star.colored(:gold) + circle).colored(hsl(n * 360, 90, 60), all: true) },
    "outlined, the colour" => ->(n) { circle.outlined(hsl(n * 360, 90, 60)) },
    "outlined(width:)" => ->(n) { circle.outlined(:gold, width: n) },
    "stroke, the colour" => ->(n) { circle.stroke(hsl(n * 360, 90, 60), width: 3) },
    "stroke(width:)" => ->(n) { circle.colored(:red).stroke(:gold, width: n) },
    "opacity" => ->(n) { circle.opacity(n) },
    "glowing" => ->(n) { circle.glowing(n) },
    "glowing(size:)" => ->(n) { circle.glowing(size: n) },
    "glowing(color:)" => ->(n) { circle.glowing(4, color: hsl(n * 360, 90, 60)) },
    "blurred" => ->(n) { circle.blurred(n) },
    "blurred(amount:)" => ->(n) { circle.blurred(amount: n) },
    "shadowed" => ->(n) { circle.shadowed(n) },
    "shadowed(right:)" => ->(n) { circle.shadowed(right: n) },
    "shadowed(blur:)" => ->(n) { circle.shadowed(blur: n) },
    "shadowed(opacity:)" => ->(n) { circle.shadowed(opacity: n) },
    "shadowed(color:)" => ->(n) { circle.shadowed(color: hsl(n * 360, 90, 60)) },
    "beside(gap:)" => ->(n) { star.beside(circle, gap: n) },
    "above(gap:)" => ->(n) { star.above(circle, gap: n) },
    "in_row" => ->(n) { dots.in_row(n) },
    "in_row(gap:, align:)" => ->(n) { dots.in_row(gap: n, align: :bottom) },
    "in_column" => ->(n) { dots.in_column(n) },
    "in_column(gap:)" => ->(n) { dots.in_column(gap: n) },
    "in_grid(gap:)" => ->(n) { dots.in_grid(3, gap: n) },
    "in_ring" => ->(n) { dots.in_ring(n) },
    "in_ring(radius:, facing_out:)" => ->(n) { dots.in_ring(radius: n, facing_out: true) },
    "in_fan" => ->(n) { petal.move(up: 5).repeat(5).in_fan(n * 360) },
    "in_spiral" => ->(n) { dots.in_spiral(n) },
    "in_spiral(spacing:)" => ->(n) { dots.in_spiral(spacing: n) },
    "scattered" => ->(n) { dots.scattered(n, seed: 3) },
    "scattered(over: two)" => ->(n) { dots.scattered(over: [300, n], seed: 3) },
    "to_art(gap:)" => ->(n) { [[star, circle], [heart, square]].to_art(gap: n) }
  }.freeze

  # The sums each word is given, and the places of the value they are looked
  # at (all among the 61 the reel has).
  GIVEN = { "low" => ->(v) { v }, "0.2 + low * 0.7" => ->(v) { 0.2 + v * 0.7 } }.freeze
  PLACES = [0.0, 1 / 60.0, 0.5, 1.0].freeze

  def test_every_word_shows_the_picture_written_with_the_number_of_the_place
    WORDS.each do |word, make|
      GIVEN.each do |sum, of|
        picture = instance_exec(of.call(low), &make)
        scene = Clock.of(picture)
        PLACES.each do |v|
          same_picture instance_exec(of.call(v), &make), at(picture, v), "#{word} with #{sum} at #{v}"
          same_picture instance_exec(of.call(v), &make), Clock.at(scene, 0.0, v), "#{word} with #{sum} at #{v}, in the reel"
        end
      end
    end
  end

  # A photo's sizes too, with its own proportions where only one is given.
  def test_the_sizes_of_image
    with_photo do |cat|
      {
        "size" => ->(n) { image(cat, 40 + n * 40) },
        "size:" => ->(n) { image(cat, size: 40 + n * 40) },
        "width:" => ->(n) { image(cat, width: 80 + n * 20) },
        "height:" => ->(n) { image(cat, height: 80 + n * 20) },
        "both, stretched" => ->(n) { image(cat, width: 80 + n * 20, height: 9) }
      }.each do |word, make|
        picture = instance_exec(low, &make)
        [0.0, 0.5, 1.0].each { |v| assert_equal instance_exec(v, &make), at(picture, v), "#{word} at #{v}" }
        big = instance_exec(1.0, &make)
        assert_equal [big.width, big.height], [picture.width, picture.height], "#{word}: its room"
      end
      assert_equal image(cat, 40).svg, image(cat, 40 + low * 40).svg, "at rest"
      e = assert_raises(ArgumentError) { image(cat, low * 40 - 10) }
      assert_includes e.message, "the size of this image is -10"
      assert e.message.end_with?("like image(\"cat.jpg\", (by(:music, :low) * 40 - 10).clamp(0, 30))"), e.message
      e = assert_raises(ArgumentError) { image(cat, 40 + low, width: 3) }
      assert_includes e.message, "width: 3", "the size twice, as with numbers"
      assert_raises(ArgumentError) { image("dog.png", 40 + low * 40) }.then { assert_includes _1.message, "dog.png" }
    end
  end

  # --- one value a word -------------------------------------------------------

  def test_one_word_follows_one_value
    e = assert_raises(ArgumentError) { rect(low * 40, high * 40) }
    assert_equal "One word can follow one value, and this rect has two: by(:music, :low) and by(:music, :high). Give each a " \
                 "word of its own, like rect(40, 40).scale(width: by(:music, :low)).scale(height: by(:music, :high))", e.message
    assert_kind_of ValuePart, eval(e.message[/like (.*)/, 1]) # (rubocop has nothing to say here: the example runs)
    [-> { star.scale(width: low, height: high) }, -> { hsl(low * 360, high * 100, 50) }, -> { path([low, high], [3, 4]) },
     -> { star.colored(hsl(low * 360), hsl(high * 360)) }, -> { star.rotate(low, around: [high, 0]) }].each do |write|
      assert_includes assert_raises(ArgumentError) { write.call }.message, "One word can follow one value"
    end
    in_language(:ja) do
      e = assert_raises(ArgumentError) { rect(low * 40, high * 40) }
      assert_includes e.message, "1つの言葉が追える値は1つです（いまの rect には by(:music, :low) と by(:music, :high) の2つがあります）。"
    end
  end

  # move goes two ways, so it takes two: each its own part, and the plain
  # numbers along with the first.
  def test_move_follows_a_value_each_way
    x = by(:mouse_x)
    y = by(:mouse_y)
    picture = star.move(right: x * 50, down: y * 40, up: 3)
    scene = Clock.of(picture)
    assert_equal %w[mouse_x mouse_y], reacts(scene).map { _1.fields[:from] }.sort
    same_picture star.move(right: 25, down: 37), Clock.at(scene, 0.0, Drives["mouse_x" => 0.5, "mouse_y" => 1.0])

    one = star.move(right: x * 50, left: x * 10, down: 7)
    assert_kind_of ValuePart, one
    same_picture star.move(right: 20, down: 7), at(one, 0.5)
    both = star.scale(1 + y).move(right: x * 50, down: y * 40)
    assert_equal 2, reacts(Clock.of(both)).size, "down: joins the value the star follows already"
  end

  # --- what it says ----------------------------------------------------------------

  # A number a word can't take is said where the line is written, with the
  # first place it goes wrong and the user's own sum kept within limits.
  def test_a_number_out_of_range_teaches_clamp
    {
      -> { circle(low * 40 - 10) } =>
        ["When by(:music, :low) is 0, the radius of this circle is -10, and circle can't take that.",
         "circle((by(:music, :low) * 40 - 10).clamp(0, 30))"],
      -> { circle(radius: 5 - low * 10) } =>
        ["When by(:music, :low) is 0.52, the radius of this circle is -0.17", "circle((5 - by(:music, :low) * 10).clamp(0, 5))"],
      -> { rect(10, low - 1) } => ["the height of this rect is -1", "rect(height: (by(:music, :low) - 1).clamp(0, 10))"],
      -> { star.opacity(low * 2) } =>
        ["When by(:music, :low) is 0.52, the value of this opacity is 1.03", "circle.opacity((by(:music, :low) * 2).clamp(0, 1))"],
      -> { star.shadowed(opacity: low * 2) } => ["opacity of this shadowed", "circle.shadowed(opacity: (by(:music, :low) * 2).clamp(0, 1))"],
      -> { text("a", size: -low) } => ["the size of this text", "text(\"ruby\", size: (-by(:music, :low)).clamp(0, 10))"],
      -> { text("a", weight: low * 900) } =>
        ["When by(:music, :low) is 0, the weight of this text is 0, and text can't take that.", "text(\"ruby\", weight: (by(:music, :low) * 900).clamp(1, 1000))"],
      -> { text("a", weight: 400 + low * 900) } => ["the weight of this text is 1015", "text(\"ruby\", weight: (400 + by(:music, :low) * 900).clamp(1, 1000))"],
      -> { dots.in_ring(low * 40 - 10) } => ["radius of this in_ring is -10", "circle.in_ring((by(:music, :low) * 40 - 10).clamp(0, 30))"],
      -> { dots.scattered(over: [9, low - 1]) } => ["over of this scattered is -1", "circle.scattered((by(:music, :low) - 1).clamp(0, 10))"],
      -> { star.outlined(:red, width: -low) } => ["width of this outlined", "circle.outlined(width: (-by(:music, :low)).clamp(0, 10))"]
    }.each do |write, (said, example)|
      e = assert_raises(ArgumentError, said) { write.call }
      assert_includes e.message, said
      assert e.message.end_with?("like #{example}"), "#{e.message} should end with #{example}"
      assert_kind_of ValuePart, eval(example), example
    end
    assert_kind_of ValuePart, circle((low * 40 - 10).clamp(0, 30))
    in_language(:ja) do
      e = assert_raises(ArgumentError) { circle(low * 40 - 10) }
      assert_equal "by(:music, :low) が 0 のとき、この circle の radius は -10 になり、使える範囲から外れます。clamp で範囲を決めてください。" \
                   "例：circle((by(:music, :low) * 40 - 10).clamp(0, 30))", e.message
    end
  end

  # The line that is wrong is the sketch's own, not one that runs later.
  def test_the_error_comes_from_the_line_it_is_written_on
    [-> { circle(low - 1) }, -> { star.opacity(low * 2) }, -> { dots.in_spiral(low - 1) }].each do |write|
      e = assert_raises(ArgumentError) { write.call }
      assert_includes e.backtrace.find { !_1.include?("/lib/asobi") }, File.basename(__FILE__)
    end
  end

  def test_a_number_is_no_colour_and_no_picture
    {
      -> { star.colored(low) } => ["colored needs a colour, and by(:music, :low) is a number.", :star],
      -> { star.colored(from: low * 9, to: :red) } => ["colored needs a colour, and by(:music, :low) * 9 is a number.", :star],
      -> { star.outlined(low) } => ["outlined needs a colour, and by(:music, :low) is a number.", :star],
      -> { circle + low } => ["by(:music, :low) is a number that changes, not a picture.", :circle],
      -> { [circle, low * 3].to_art } => ["by(:music, :low) * 3 is a number that changes, not a picture.", :circle],
      -> { circle + hsl(low * 360) } => ["hsl(by(:music, :low) * 360, 70, 50) is a number that changes, not a picture.", :star]
    }.each do |write, (said, word)|
      e = assert_raises(TypeError, said) { write.call }
      assert_includes e.message, said
      example = e.message[/like (#{word}.*)/, 1]
      assert_kind_of Asobi::Node, eval(example), example
    end
    e = assert_raises(ArgumentError) { text(low) }
    assert_equal "text writes words that stay the same, and by(:music, :low) is a number that changes in the browser. Let the " \
                 "words follow it another way, like text(\"ruby\", size: 16 + by(:music, :low) * 40)", e.message
    e = assert_raises(ArgumentError) { text("a", weight: hsl(low * 360)) }
    assert_equal "text needs weight: to be :normal, :bold or a number from 1 to 1000, like text(\"ruby\", weight: :bold). You gave hsl(by(:music, :low) * 360, 70, 50).", e.message
    e = assert_raises(TypeError) { text("a", spacing: hsl(low * 360)) }
    assert_equal "text needs a number for spacing, like text(\"ruby\", spacing: 4). You gave hsl(by(:music, :low) * 360, 70, 50).", e.message
    e = assert_raises(TypeError) { star.move(right: hsl(low * 360)) }
    assert_equal "move needs a number for right, like move(right: 10, up: 5). You gave hsl(by(:music, :low) * 360, 70, 50).", e.message
  end

  # Any other mistake in a word with a value is the one it always was.
  def test_other_mistakes_are_as_they_were
    {
      -> { star.move(right: low, down: "a") } => "move needs a number for down",
      -> { star.rotate(low, around: :middle) } => "rotate needs around: to be a point of the picture",
      -> { dots.in_row(low, align: :nope) } => "in_row can line pictures up by",
      -> { path([low, 0]) } => "path needs at least 2 points",
      -> { path([low, 0], [3, "a"]) } => "path needs points as [x, y] pairs",
      -> { star.colored(hsl(low), all: 3) } => "all: on colored can be true or false"
    }.each { |write, said| assert_includes assert_raises(ArgumentError, TypeError, said) { write.call }.message, said }
  end

  # --- the same writing is the same part -----------------------------------------

  # An Array with itself in it is no point and no number, as ever, and the
  # search for values in it comes to an end.
  def test_an_array_with_itself_in_it
    round = [1]
    round << round
    [-> { path(round, round) }, -> { star.rotate(9, around: round) }, -> { dots.scattered(over: round) }, -> { star.shadowed(round) },
     -> { hsl(round) }, -> { star.to_svg(paper: round) }].each do |write|
      assert_includes assert_raises(ArgumentError, TypeError) { write.call }.message, "You gave [1, [...]]."
    end
    # (a part has a copy of what it was given)
    [-> { path([0, 0], [low, round]) }, -> { star.scale(low, from: round) }, -> { star.move(right: low, up: round) }].each do |write|
      assert_match(/ You gave .*\[1, .*\[\.\.\.\]\]/, assert_raises(ArgumentError, TypeError) { write.call }.message)
    end
  end

  def test_the_same_writing_is_the_same_part
    assert_same circle(10 + low * 40), circle(10 + low * 40)
    refute_same circle(10 + low * 40), circle(10 + low * 41)
    refute_same circle(10 + low * 40), circle(10 + high * 40)
    assert_same star.move(right: low * 5).colored(:red), star.move(right: low * 5).colored(:red)
    assert_same star.scale(1 + low).glowing(low * 3), star.scale(1 + low).glowing(low * 3)
    refute_same star.scale(1 + low), heart.scale(1 + low)
    before = circle(10 + low * 40)
    Asobi::Values.reset!
    assert_equal before.motion.picture(0.5), circle(10 + low * 40).motion.picture(0.5)
    refute_same before, circle(10 + low * 40), "a run starts afresh"
  end

  # An animate block makes thousands of parts: only so many are remembered.
  def test_a_run_remembers_only_so_many_parts
    parts = -> { Asobi::Values.instance_variable_get(:@parts) }
    5_000.times { |i| star.move(right: low * i) }
    assert_operator parts.call.size, :<=, Asobi::Values::KEPT
    assert_operator Asobi::Values.instance_variable_get(:@tried).size, :<=, Asobi::Values::KEPT
    big = circle.repeat(3_000).in_ring(40)
    part = big.scale(1 + low)
    assert_same part, big.scale(1 + low), "a big picture is known by itself"
    refute_same part, circle.repeat(3_000).in_ring(40).scale(1 + low)
  end

  # What was given is kept as it was: the sketch may change its own Array.
  def test_an_array_changed_later_changes_no_part
    point = [low * 10, 0]
    part = star.rotate(90, around: point)
    point[1] = 50
    same_picture star.rotate(90, around: [5, 0]), at(part, 0.5)

    area = [12, 10] # (a word without a value on a group that follows one)
    spread = circle.repeat(2).in_ring(10 + low).scattered(over: area, seed: 2)
    area.clear
    same_picture circle.repeat(2).scattered(over: [12, 10], seed: 2), at(spread, 0.5)
  end

  # --- words after words ------------------------------------------------------------

  # Pictures that follow a value, and then take every other kind of word.
  CHAINS = {
    "a shape coloured" => ->(n) { circle(5 + n * 9).colored(:red) },
    "a shape outlined, then glowing" => ->(n) { circle(5 + n * 9).outlined(:red, width: 2).glowing },
    "a line in another colour" => ->(n) { line(5 + n * 9).colored(:red) },
    "a gradient" => ->(n) { star.scale(1 + n).colored(from: :red, to: :blue) },
    "two words of one value" => ->(n) { star.scale(1 + n).move(right: n * 30).opacity(n) },
    "a plain word between" => ->(n) { star.scale(1 + n).colored(:red).move(right: 3).glowing(n * 5) },
    "repeated in a ring" => ->(n) { circle(3 + n * 5).repeat(5).in_ring(40) },
    "a ring that grows, coloured by turns" => ->(n) { dots.in_ring(40 + n * 40).colored(:red, :blue) },
    "a line that grows, all coloured by turns" => ->(n) { dots.in_ring(40).stroke(:white, width: 1 + n * 4).colored(:red, :blue, all: true) },
    "a ring that grows, all in one colour" => ->(n) { dots.colored(:gold).in_ring(40 + n * 40).colored(:red, all: true) },
    "a ring that grows, glowing" => ->(n) { dots.in_ring(40 + n * 40).glowing },
    "a ring that grows, in a row again" => ->(n) { dots.in_ring(40 + n * 40).in_row(gap: 2) },
    "one of the ring" => ->(n) { dots.in_ring(40 + n * 40)[2] },
    "some of the ring" => ->(n) { dots.in_ring(40 + n * 40).take(3).colored(:red) },
    "one of a ring whose colour changes" => ->(n) { dots.in_ring(40).colored(hsl(n * 360))[2] },
    "two of a ring whose colour changes" => ->(n) { dots.in_ring(40).colored(hsl(n * 360)).last(2) },
    "each of the ring changed" => ->(n) { dots.in_ring(40 + n * 40).change_each { |one, t| one.opacity(1 - t * 0.5) } },
    "clipped" => ->(n) { star(5, 40).clipped_by(circle(5 + n * 30)) },
    "a window on it" => ->(n) { star(5, 10 + n * 30).clipped_by(circle(20)) },
    "grown from its own foot" => ->(n) { bar(n).scale(height: 2, from: :bottom) },
    "turned around its own foot" => ->(n) { bar(n).move(right: 9).colored(:red).rotate(30, around: :bottom).glowing(3) },
    "around one point of its own, then another" => ->(n) { bar(n).rotate(30, around: :bottom).scale(2, from: :right) },
    "grown from its own foot, then spread" => ->(n) { bar(n).scale(height: 2, from: :bottom).colored(from: :red, to: :blue) },
    "grown from its own foot, then in a row" => ->(n) { bar(n).scale(height: 2, from: :bottom).repeat(3).in_row(gap: 2) },
    "grown from its own foot, then in a ring" => ->(n) { bar(n).rotate(30, around: :bottom).repeat(3).in_ring(60) },
    "a ring that grows, from its own foot" => ->(n) { dots.in_ring(40 + n * 40).scale(height: 2, from: :bottom) },
    "with other pictures" => ->(n) { circle(5 + n).beside(star, gap: 3) + heart(3 + n) }
  }.freeze

  def test_words_after_a_word_with_a_value
    CHAINS.each do |name, make|
      next if name == "with other pictures" # (placed by its room: test_a_row_leaves_room_for_the_biggest)

      picture = instance_exec(low, &make)
      scene = Clock.of(picture)
      [0.0, 0.5, 1.0].each do |v|
        same_picture instance_exec(v, &make), at(picture, v), "#{name} at #{v}"
        same_picture instance_exec(v, &make), Clock.at(scene, 0.0, v), "#{name} at #{v}, in the reel"
      end
    end
  end

  # Each slice of a kaleidoscope has a window, which has a picture in it too.
  # (The first try went round and round in there, and never ended.)
  def test_words_after_a_kaleidoscope
    slices = star.move(right: 12).kaleidoscope(3)
    { "a size" => ->(n) { slices.scale(1 + n) }, "a colour" => ->(n) { slices.colored(hsl(n * 360, 90, 60)) },
      "a glow" => ->(n) { slices.glowing(1 + n * 9) }, "a motion after a word" => ->(n) { slices.rotate(n * 60).spin },
      "one inside another" => ->(n) { slices.move(right: 20).kaleidoscope(2).opacity(n) } }.each do |name, make|
      scene = Timeout.timeout(30) { Clock.of(make.call(low)) }
      [0.0, 0.5, 1.0].each do |v|
        picture = make.call(v)
        same_picture picture.is_a?(Asobi::Motion) ? picture.at(0.5) : picture, Clock.at(scene, 0.5, v), "#{name} at #{v}"
      end
    end
  end

  # What stands next to a part leaves room for its biggest picture, so
  # nothing moves aside while the music plays (as a pulse: D11).
  def test_a_row_leaves_room_for_the_biggest
    row = [circle(5 + low * 10), square(8)].to_art.in_row(gap: 2) # 30, 2 and 8 wide
    assert_equal 40, row.width
    [0.0, 1.0].each { |v| assert_box at(row, v).items.last.box(Asobi::IDENTITY), 12, -4, 20, 4 }
    # lined up by a side, each picture keeps to it: a bar grows from its foot
    bars = [rect(8, 4 + low * 120), rect(8, 60)].to_art.in_row(gap: 4, align: :bottom)
    [0.0, 0.5, 1.0].each do |v|
      a, b = at(bars, v).items.map { _1.box(Asobi::IDENTITY) }
      assert_close b.y1, a.y1
      assert_close 4 + v * 120, a.height
    end
  end

  def test_objects_with_a_to_art_take_values
    flower = Class.new do
      include Asobi::Art
      def to_art = petal(10 + Asobi.by(:music, :low) * 5).repeat(5).in_fan
    end
    [0.0, 1.0].each do |v|
      same_picture petal(10 + v * 5).repeat(5).in_fan.move(up: v * 9), at(flower.new.move(up: low * 9), v)
    end
  end

  # A bar around the origin: where its foot is follows the value, too.
  def bar(n) = rect(4, 10 + n * 40)

  # Bars side by side, each around the middle of the line, or +stood+ on it.
  def bars(n, stood: false)
    one = stood ? bar(n).move(up: 5 + n * 20) : bar(n)
    Asobi::Many.new(Array.new(3) { |i| one.move(right: i * 9) })
  end

  # --- moving pictures ----------------------------------------------------------------

  # A motion and values together, by the clock (t) and by the value (v).
  MOVING = {
    "a motion after a shape" => ->(n) { circle(5 + n * 9).pulse(to: 2) },
    "a motion after a word" => ->(n) { star.move(right: 5 + n * 50).spin },
    "a word after a motion" => ->(n) { star.spin.move(right: n * 50) },
    "size and place after a motion" => ->(n) { star.spin.scale(1 + n).move(right: n * 50) },
    "a colour after a motion" => ->(n) { star.spin.colored(hsl(n * 360)) },
    "an effect after a motion" => ->(n) { star.spin.glowing(1 + n * 9) },
    "opacity after a motion" => ->(n) { star.spin.opacity(n) },
    "a turn around a point after a motion" => ->(n) { star.pulse.rotate(n * 90, around: :top) },
    "a fade after opacity" => ->(n) { star.opacity(n).fade },
    "a flash after opacity" => ->(n) { star.opacity(n).flash },
    "a shift of colours" => ->(n) { star.scale(1 + n).shift_color(:red, :blue) },
    "a ring that grows and turns" => ->(n) { dots.in_ring(20 + n * 40).spin },
    "a ring of moving pictures that grows" => ->(n) { star.spin.repeat(5).in_ring(30 + n * 30) },
    "one by one, each around its own middle" => ->(n) { circle(4).repeat(6).in_ring(20 + n * 40).pulse.one_by_one },
    "one by one, still pictures that grow" => ->(n) { circle(1 + n * 4).repeat(6).in_ring(40).pulse.one_by_one },
    "one by one on a moving ring" => ->(n) { circle(4).repeat(6).in_ring(20 + n * 40).spin.pulse.one_by_one },
    "your own frames, one by one" => ->(n) { circle(4).repeat(4).in_ring(20 + n * 40).animate(1) { |s, t| s.scale(1 + t) }.one_by_one },
    "a value in your own frames" => ->(n) { star.animate(1) { |s, t| s.move(right: t * 10).scale(1 + n) } },
    "the clock and a value in one number" => ->(n) { star.animate(1) { |s, t| s.move(right: t * 10 + n * 40) } },
    "the clock and two values in a move" => ->(n) { star.animate(1) { |s, t| s.move(right: 9 - n * 40 + t * 10, up: t * 5 + other(n) * 20, left: 3) } },
    "the clock and a value in a turn" => ->(n) { flower.animate(1) { |f, t| f.rotate(n * 90 - t * 60) } },
    "... around a point, on a turn" => ->(n) { star.spin.animate(1) { |s, t| s.rotate(t * 60 + n * 90, around: [10, 0]) } },
    "... around a side, after a move" => ->(n) { star.move(up: 9).animate(1) { |s, t| s.rotate(t * 60 + n * 90, around: "bottom") } },
    "... and the size after it" => ->(n) { flower.animate(1) { |f, t| f.rotate(t * 60 + n * 90).scale(1 + n) } },
    "... around a side, and the size after it" => ->(n) { star.animate(1) { |s, t| s.rotate(t * 60 + n * 90, around: :top).scale(1 + n) } },
    "... and a place after it" => ->(n) { star.animate(1) { |s, t| s.rotate(t * 60 + n * 90).move(up: t * 9 - n * 30) } },
    "... after a size, on your own frames" => ->(n) { star.animate(1) { |s, t| s.rotate(t * 40) }.animate(1) { |s, t| s.scale(width: 1 + n).rotate(t * 60 + n * 90) } },
    "... and a colour" => ->(n) { flower.animate(1) { |f, t| f.rotate(t * 60 + n * 90).colored(hsl(n * 360, 90, 60)) } },
    "... of a shape that grows" => ->(n) { star.animate(1) { |s, t| (s + circle(2 + n * 9).move(right: 30)).rotate(t * 60 + n * 90) } },
    "a value in frames of a moving picture" => ->(n) { star.spin.animate(1) { |s, t| s.move(right: t * 10).scale(1 + n) } },
    "a new picture in every frame" => ->(n) { star.animate(1) { |_, t| circle(1 + t * 9 + n * 5) } },
    "a colour in your own frames" => ->(n) { flower.animate(1) { |f, t| f.rotate(t * 60).colored(hsl(n * 360, 90, 60)) } },
    "a colour on your own frames" => ->(n) { flower.animate(1) { |f, t| f.rotate(t * 60) }.colored(hsl(n * 360, 90, 60)) },
    "the clock and a value in one colour" => ->(n) { star.animate(1) { |s, t| s.colored(hsl(t * 90 + n * 180, 90, 60)) } },
    "the colour of a line on your own frames" => ->(n) { flower.animate(1) { |f, t| f.rotate(t * 60) }.stroke(hsl(n * 360, 90, 60), width: 2) },
    "a colour, then another for the line" => ->(n) { flower.animate(1) { |f, t| f.rotate(t * 60).colored(hsl(n * 360, 90, 60)).stroke(:white, width: 2) } },
    "a line in your own frames" => ->(n) { flower.animate(1) { |f, t| f.rotate(t * 60).stroke(:white, width: 1 + n * 4) } },
    "a line on your own frames" => ->(n) { flower.animate(1) { |f, t| f.rotate(t * 60).scale(1 + t) }.stroke(:white, width: 1 + n * 4) },
    "a line on a turn of your own frames" => ->(n) { flower.animate(1) { |f, t| f.scale(1 + t) }.spin.move(up: 9).outlined(:gold, width: 1 + n * 4) },
    "a colour and a line on your own frames" => ->(n) { flower.animate(1) { |f, t| f.rotate(t * 60) }.colored(hsl(n * 90, 90, 60)).stroke(:white, width: 1 + n * 4) },
    "a colour that another covers" => ->(n) { flower.animate(1) { |f, t| f.rotate(t * 60) }.colored(hsl(n * 360, 90, 60)).colored(:red) },
    "a colour under a shift of colours" => ->(n) { flower.animate(1) { |f, t| f.rotate(t * 60) }.stroke(hsl(n * 360), width: 2).shift_color(:red, :blue) },
    "the same effect again" => ->(n) { flower.animate(1) { |f, t| f.glowing(1 + t) }.colored(hsl(n * 360, 90, 60)).glowing(3) },
    "the same effect again, after a line in the block" => ->(n) { flower.animate(1) { |f, t| f.glowing(1 + t).stroke(:white, width: 1 + n * 4) }.glowing(3) },
    "a fade after an opacity in the block" => ->(n) { flower.animate(1) { |f, t| f.opacity(1 - t / 2).move(up: n * 9) }.fade(from: 0.2, to: 1) },
    "a glow in place of the block's" => ->(n) { flower.animate(1) { |f, t| f.rotate(t * 60).glowing(1 + t) }.glowing(1 + n * 8) },
    "an opacity in place of the block's" => ->(n) { flower.animate(1) { |f, t| f.rotate(t * 60).opacity(1 - t / 2) }.opacity(1 - n * 0.5) },
    "a line in place of a line" => ->(n) { flower.animate(1) { |f, t| f.rotate(t * 60) }.outlined(:white, width: 1 + n * 4).stroke(:gold, width: 2 + n) },
    "frames that no rule keeps after a while, in a ring" => lambda do |n|
      dots.in_row.spin.animate(1) { |s, t| t > 0.5 ? s.change_each { |dot| dot.scale(2) } : s.move(up: t * 9) }.repeat(2).in_ring(40 + n * 20)
    end,
    "a trail" => ->(n) { star.orbit(30).scale(1 + n).trail(count: 3, gap: 0.1) },
    "a bar grows from its own foot" => ->(n) { bar(n).animate(1) { |b, t| b.scale(height: 1 + t, from: :bottom) } },
    "bars grow from their own feet, one by one" => ->(n) { bars(n).animate(1) { |b, t| b.scale(height: 1 + t, from: :bottom) }.one_by_one },
    "... and stand on a line" => ->(n) { bars(n, stood: true).animate(1) { |b, t| b.scale(height: 1 + t, from: :bottom) }.one_by_one },
    "... and turn around their feet" => ->(n) { bars(n).animate(1) { |b, t| b.scale(height: 1 + t, from: :bottom).rotate(t * 90, around: :bottom) }.one_by_one },
    "... and turn around their tops" => ->(n) { bars(n).animate(1) { |b, t| b.scale(height: 1 + t, from: :bottom).rotate(t * 90, around: :top) }.one_by_one },
    "... and move and change colour" => lambda do |n|
      bars(n).animate(1) { |b, t| b.move(right: t * 9).scale(height: 1 + t, from: :bottom).colored(hsl(t * 300, 90, 60)).glowing(2) }.one_by_one
    end,
    "... and turn around the origin" => ->(n) { bars(n).animate(1) { |b, t| b.scale(height: 1 + t, from: :bottom).rotate(t * 40) }.one_by_one },
    "... with another picture" => ->(n) { bars(n).animate(1) { |b, t| b.scale(height: 1 + t, from: :bottom) + circle(2).move(up: t * 9) }.one_by_one },
    "a pulse from its own foot" => ->(n) { bar(n).move(right: 7).pulse(height: 2, from: :bottom) },
    "a pulse from their own feet, one by one" => ->(n) { bars(n).pulse(height: 2, from: :bottom).one_by_one },
    "a pulse from the foot of a ring that grows" => ->(n) { circle(4).repeat(4).in_ring(20 + n * 30).pulse(height: 2, from: :bottom) },
    "... from the foot of each, one by one" => ->(n) { circle(4).repeat(4).in_ring(20 + n * 30).pulse(height: 2, from: :bottom).one_by_one }
  }.freeze

  # Another value that is where +n+ is (a number stands for both).
  def other(n) = n.is_a?(Numeric) ? n : by(:mouse_x)

  def test_values_and_motions_together
    MOVING.each do |name, make|
      picture = instance_exec(low, &make)
      scene = Clock.of(picture)
      [0.0, 0.3, 0.75].each do |t|
        [0.0, 0.5, 1.0].each do |v|
          same_picture instance_exec(v, &make).at(t), Clock.at(scene, t, v), "#{name} at #{t} s and #{v}"
        end
      end
      same_picture instance_exec(0.0, &make).at(0.3), rest(picture.at(0.3)), "#{name}: a moment, the value at rest"
    end
  end

  # The same, said by the feet: a bar that is low stands still on its own.
  # (They were held by the foot of the highest one, and slid.)
  def test_a_bar_grows_from_its_own_foot
    grow = { "your block" => bars(low).animate(1) { |b, t| b.scale(height: 1 + t, from: :bottom) }.one_by_one,
             "a pulse" => bars(low).pulse(height: 2, from: :bottom).one_by_one }
    grow.each do |name, picture|
      scene = Clock.of(picture)
      { 0.0 => 5, 0.5 => 15, 1.0 => 25 }.each do |v, foot|
        [0.0, 0.2, 0.5, 0.9].each do |t|
          assert_in_delta foot, Clock.at(scene, t, v).box(Asobi::IDENTITY).y1, 1e-6, "#{name}, at #{t} s and #{v}"
        end
      end
    end
  end

  # Each bar plays the same frames of your block, and its foot follows the
  # value once, around them.
  def test_bars_that_grow_from_their_feet_stay_light
    nine = Asobi::Many.new(Array.new(9) { |i| bar(low).move(right: i * 9) })
    stood = nine.change_each { |b| b.move(up: 5 + low * 20) } # (their feet stay where they are)
    grow = ->(b, t) { b.scale(height: 1 + t, from: :bottom) }
    { "your block" => [nine.animate(1, &grow), 3_000], "your block, on a line" => [stood.animate(1, &grow), 2_000],
      "a pulse, on a line" => [stood.pulse(height: 2, from: :bottom), 3_000] }.each do |name, (picture, most)|
      assert_operator JSON.generate(canvas(picture.one_by_one)).bytesize, :<, most, name
    end
    moved = canvas(circle(4).move(up: low * 30).animate(1) { |c, t| c.scale(height: 1 + t, from: :top) })
    assert_operator JSON.generate(moved).bytesize, :<, 1_200, "a circle that the value moves"
    fading = canvas(bar(low).animate(1) { |b, t| b.scale(height: 1 + t, from: :bottom).opacity(1 - t * 0.5) })
    assert_operator JSON.generate(fading).bytesize, :<, 2_000
    # a size by another value, or with the clock: around the foot of its room, not a table of feet for each place of it
    x = by(:mouse_x)
    twice = canvas(bar(low).animate(1) { |b, t| b.scale(1 + x * t, from: :bottom) })
    assert_operator JSON.generate(twice).bytesize, :<, 20_000
  end

  # The page is as big as the highest bar needs, no bigger.
  def test_the_room_of_a_bar_that_grows_from_its_own_foot
    { "a pulse" => ->(b) { b.pulse(height: 2, from: :bottom) },
      "your block" => ->(b) { b.animate(1) { |one, t| one.scale(height: 1 + t, from: :bottom) } } }.each do |name, make|
      assert_equal canvas(make.call(bar(1.0)))["view"], canvas(make.call(bar(low)))["view"], name
      row = ->(n) { Asobi::Many.new([bar(n), bar(n).move(right: 9)]) }
      assert_equal canvas(make.call(row.call(1.0)).one_by_one)["view"], canvas(make.call(row.call(low)).one_by_one)["view"], "#{name}, one by one"
    end
  end

  # What goes straight from one size or place to another is measured by its two
  # ends: as big as all its pictures (and turned, not smaller).
  def test_the_room_of_what_is_turned_around_a_point_of_its_own
    [bar(low), bar(low).move(right: 9), circle(4).move(up: low * 30), dots.in_ring(20 + low * 30), rect(8, 30).rotate(low * 90), text("Ruby", size: 10 + low * 20),
     triangle(9).scale(1 + low * low), rect(8, 10)].each_with_index do |picture, i|
      { "turned" => ->(p) { p.rotate(40, around: :bottom) }, "grown" => ->(p) { p.scale(2, from: :left) } }.each do |name, word|
        want = Asobi::Box.union((0..60).map { word.call(at(picture, _1 / 60.0)).box(Asobi::IDENTITY) })
        got = word.call(picture).box(Asobi::IDENTITY)
        too_big = [want.x0 - got.x0, want.y0 - got.y0, got.x1 - want.x1, got.y1 - want.y1]
        assert_operator too_big.min, :>, -1e-6, "#{name}, #{i}"
        assert_operator too_big.max, :<, 1e-6, "#{name}, #{i}" if name == "grown"
      end
    end
    # (in frames too, where two values move it: no wider than what it covers)
    two = canvas(circle(4).move(up: low * 30, right: by(:mouse_x) * 9).animate(0.5) { |c, t| c.scale(1 + t, from: :center) })
    assert_operator JSON.parse(JSON.generate(two))["view"][2], :<, 35
  end

  def test_a_word_that_follows_another_value_is_around_the_part
    x = by(:mouse_x)
    { star => :still, star.spin => :moving }.each do |thing, kind|
      scene = Clock.of(thing.scale(1 + low).move(right: x * 30))
      assert_equal 2, reacts(scene).size
      turned = kind == :moving ? star.spin.at(0.5) : star
      same_picture turned.scale(2).move(right: 15), Clock.at(scene, 0.5, Drives["music" => 1.0, "mouse_x" => 0.5]), kind.to_s
    end
  end

  # What a picture is given with values of its own: a, b, c ...
  TOGETHER = {
    "size, turn, place, colour, opacity" => lambda do |art, a, b, c, d, e|
      art.scale(1 + a).rotate(b * 90).move(up: c * 9).colored(hsl(d * 360, 90, 60)).opacity(1 - (e * 0.5))
    end,
    "colour, line, size, glow" => ->(art, a, b, c, d, _) { art.colored(hsl(a * 360, 90, 60)).stroke(:white, width: 1 + (b * 3)).scale(1 + c).glowing(d * 9) },
    "opacity, colour, blur, shadow" => ->(art, a, b, c, d, _) { art.opacity(1 - (a * 0.5)).colored(hsl(b * 360, 90, 60)).blurred(c).shadowed(d * 4) },
    "a line's colour, a turn, its width" => ->(art, a, b, c, _, _) { art.stroke(hsl(a * 360, 60, 80), width: 2).rotate(b * 90).outlined(:white, width: 1 + (c * 3)) }
  }.freeze

  def others = [by(:music, :low), by(:mouse_x), by(:mouse_y), by(:mic), by(:slider, :size)]

  def bases_of_several
    ring = circle(4).repeat(12).in_ring(60)
    { "a star" => star, "a ring" => ring, "a ring that turns" => ring.spin,
      "your own frames" => flower.animate(1) { |f, t| f.rotate(t * 60).scale(1 + t) } }
  end

  # Several values on one picture: as with the numbers, and never one value's
  # places times another's (61 x 61 x 61 ... pictures).
  def test_words_of_several_values
    bases_of_several.each do |kind, art|
      TOGETHER.each do |name, make|
        picture = make.call(art, *others)
        scene = Timeout.timeout(20) { Clock.of(picture) }
        [[0.0, 0.0, 0.0, 0.0, 0.0], [0.4, 0.7, 0.2, 0.9, 0.5], [1.0, 1.0, 1.0, 1.0, 1.0]].each do |at|
          at = at.map { (_1 * 60).round / 60.0 }
          shown = make.call(art, *at)
          shown = shown.at(0.3) if shown.is_a?(Asobi::Motion)
          drives = Drives[%w[music mouse_x mouse_y mic size].zip(at)]
          same_picture shown, Clock.at(scene, 0.3, drives), "#{name} on #{kind} at #{at}"
        end
        frames = frame_counts(canvas(picture)).sum
        assert_operator frames, :<=, 61 * others.size, "#{name} on #{kind}"
      end
    end
  end

  # Words that go to each picture of a group find them behind two values too.
  def test_words_of_a_group_after_two_values
    x = by(:mouse_x)
    {
      "arranged again" => ->(a, b) { dots.scale(1 + a).rotate(b * 90).in_ring(40) },
      "a colour each" => ->(a, b) { dots.scale(1 + a).stroke(:white, width: b * 3).colored(:red, :blue) },
      "some of them" => ->(a, b) { dots.scale(1 + a).colored(hsl(b * 360, 90, 60)).first(2) },
      "how many" => ->(a, b) { circle(dots.scale(1 + a).rotate(b * 90).size) }
    }.each do |name, make|
      [[0.0, 0.0], [0.5, 0.75], [1.0, 1.0]].each do |a, b|
        same_picture make.call(a, b), Clock.at(Clock.of(make.call(low, x)), 0.0, Drives["music" => a, "mouse_x" => b]), "#{name} at #{a} and #{b}"
      end
    end
  end

  # The room of a part is where any of its pictures is, worked out without
  # drawing them all when a word leaves it as it is.
  def test_the_room_of_several_values
    x = by(:mouse_x)
    y = by(:mouse_y)
    places = [0.0, 0.25, 0.5, 0.75, 1.0]
    {
      "a colour" => ->(a, b, _) { star.scale(1 + a).colored(hsl(b * 360, 90, 60)) },
      "a line" => ->(a, b, _) { star.colored(hsl(a * 360, 90, 60)).stroke(:white, width: 1 + (b * 8)) },
      "a line, thinner and wider" => ->(a, b, _) { flower.opacity(a).outlined(:white, width: 9 - (b * 8)) },
      "a line, then a size" => ->(a, b, c) { star.outlined(:white, width: 1 + (a * 4)).scale(1 + b).move(right: c * 9) },
      "a glow on a glow" => ->(a, b, _) { star.glowing(1 + (a * 9)).blurred(b * 3).glowing(2) },
      "a plain glow" => ->(a, b, _) { flower.scale(1 + a).colored(hsl(b * 360, 90, 60)).glowing(4) }
    }.each do |name, make|
      room = make.call(low, x, y).box(Asobi::IDENTITY)
      seen = Asobi::Box.union(places.product(places, places).map { make.call(*_1).box(Asobi::IDENTITY) })
      assert_box room, seen.x0, seen.y0, seen.x1, seen.y1, 1e-6
    rescue Minitest::Assertion => e
      raise e.class, "#{name}: #{e.message}"
    end
  end

  # A colour that follows a value on what moves is one more word around that
  # (a shift_color that the value turns), not each frame again for 61
  # colours: an animate block keeps its 60 frames a second.
  def test_a_colour_leaves_an_animate_block_its_frames
    color = hsl(low * 360, 90, 60)
    turning = flower.animate(4) { |f, t| f.rotate(t * 90) }
    { "around" => turning.colored(color), "inside" => flower.animate(4) { |f, t| f.rotate(t * 90).colored(color) },
      "a line" => turning.stroke(color, width: 2) }.each do |name, picture|
      reel = canvas(picture)
      assert_equal [240], frame_counts(reel), name
      assert_operator JSON.generate(reel).bytesize, :<, 9_000, name
    end
    assert_empty frames(canvas(star.spin.colored(color).stroke(:white, width: 1)))
    assert_empty reacts(Clock.of(turning.colored(color).colored(:red))), "nothing is left that follows the value"
  end

  # A line that gets wider with a value goes into every frame of a block of
  # your own, and there a group that turns as a whole is the same part.
  def test_a_line_leaves_an_animate_block_its_frames
    color = hsl(by(:mouse_x) * 360, 90, 60)
    turning = flower.animate(4) { |f, t| f.rotate(t * 90) }
    {
      "around" => turning.stroke(:white, width: 1 + low * 4), "inside" => flower.animate(4) { |f, t| f.rotate(t * 90).stroke(:white, width: 1 + low * 4) },
      "after a colour" => turning.colored(color).stroke(:white, width: 1 + low * 4), "before one" => turning.outlined(:white, width: 1 + low * 4).colored(color),
      "both inside" => flower.animate(4) { |f, t| f.rotate(t * 90).colored(color).stroke(:white, width: 1 + low * 4) },
      "on a word" => turning.pulse.move(up: 9).stroke(:white, width: 1 + low * 4), "after a value's turn" => turning.scale(1 + low).stroke(:white, width: 1 + low * 4),
      "in place of another" => turning.stroke(:white, width: 1 + by(:mouse_x)).stroke(:gold, width: 1 + low * 4)
    }.each do |name, picture|
      reel = canvas(picture)
      assert_equal 1, frame_counts(reel).count(240), name
      assert_operator frame_counts(reel).sum, :<, 250, name
      assert_operator JSON.generate(reel).bytesize, :<, 4_000, name
    end
  end

  # A turn or a move by the clock and a value in one number has the value's
  # frames once, as when the two are written apart, and not again for every
  # frame of the block.
  def test_a_sum_with_the_clock_leaves_an_animate_block_its_frames
    {
      "a turn" => [[61, 240], flower.animate(4) { |f, t| f.rotate(t * 90 + low * 60) }],
      "a move" => [[2, 240], star.animate(4) { |s, t| s.move(right: low * 20 - t * 50, up: t) }],
      "a turn, then a line" => [[61, 240], flower.animate(4) { |f, t| f.rotate(t * 90 + low * 60) }.stroke(:white, width: 1 + low * 4)],
      "a turn, then a size" => [[61, 240], star.animate(4) { |s, t| s.rotate(t * 90 + low * 60).scale(1 + low) }],
      "around a side" => [[61, 240], star.animate(4) { |s, t| s.rotate(t * 90 + low * 60, around: :bottom) }],
      "around a point, on a turn" => [[61, 240], star.spin.animate(4) { |s, t| s.rotate(low * 60 - t * 90, around: [10, 0]) }]
    }.each do |name, (counts, picture)|
      reel = canvas(picture)
      assert_equal counts, frame_counts(reel).sort, name
    end
    apart = star.animate(4) { |s, t| s.rotate(low * 60).rotate(t * 90) }
    assert_equal canvas(apart), canvas(star.animate(4) { |s, t| s.rotate(t * 90 + low * 60) })
  end

  # So does an effect, or an opacity, that takes the place of the block's.
  def test_an_effect_in_place_of_another_leaves_an_animate_block_its_frames
    glowing = flower.glowing(3).animate(4) { |f, t| f.rotate(t * 90) }
    fading = flower.animate(4) { |f, t| f.rotate(t * 90).opacity(1 - t / 8) }
    assert_equal [2, 240], frame_counts(canvas(glowing.glowing(low * 9))).sort
    assert_equal [61, 240], frame_counts(canvas(fading.opacity(1 - low / 2))).sort
  end

  # Your block runs once for each of its frames, whatever follows a value
  # around it (or in it).
  def test_your_block_runs_once_a_frame
    {
      "nothing" => ->(f) { f }, "a size" => ->(f) { f.scale(1 + low) }, "a turn" => ->(f) { f.rotate(low * 60) },
      "an opacity" => ->(f) { f.opacity(1 - low / 2) }, "a glow" => ->(f) { f.glowing(1 + low * 9) },
      "a size, then a glow" => ->(f) { f.scale(1 + low).glowing(3) }, "a colour" => ->(f) { f.colored(hsl(low * 360, 90, 60)) },
      "a line" => ->(f) { f.stroke(:white, width: 1 + low * 4) }, "a word around a size" => ->(f) { f.scale(1 + low).spin }
    }.each do |name, word|
      { "around" => [->(f) { f }, word], "inside" => [word, ->(f) { f }] }.each do |where, (inside, around)|
        next if where == "inside" && name.include?("around")

        runs = 0
        canvas(around.call(flower.animate(1) { |f, t| (runs += 1) && inside.call(f.rotate(t * 60)) }))
        assert_equal 60, runs, "#{name}, #{where}"
      end
    end
  end

  # A block on a picture that follows a value may go around a point that moves
  # with it (the foot of a bar). Looking for that ran the block for every frame
  # once more: 120 times.
  def test_your_block_runs_once_a_frame_on_what_follows_a_value
    blocks = {
      "a move" => [circle(5 + low * 10), ->(c, t) { c.move(right: t * 40) }], "a colour" => [star.scale(1 + low), ->(c, t) { c.colored(hsl(t * 300)) }],
      "a turn around the origin" => [circle(5 + low * 10).move(up: 9), ->(c, t) { c.rotate(t * 90) }],
      "its foot" => [bar(low), ->(b, t) { b.scale(height: 1 + t, from: :bottom) }],
      "its foot, after a while" => [bar(low), ->(b, t) { t > 0.5 ? b.rotate(t * 40, around: :bottom) : b }],
      "its foot, moved and painted" => [bar(low).move(right: 9), ->(b, t) { b.rotate(t * 40, around: :bottom).colored(:red) }],
      "a circle on it" => [bar(low), ->(b, t) { b.scale(height: 1 + t, from: :bottom) + circle(2).move(up: t * 9) }],
      "where the value moves it" => [circle(4).move(up: low * 30), ->(c, t) { c.rotate(t * 90) }],
      "its top there" => [circle(4).move(up: low * 30), ->(c, t) { c.scale(height: 1 + t, from: :top) }]
    }
    { "alone" => ->(m) { m }, "with a spin" => ->(m) { m.spin(every: 1) }, "clicked" => ->(m) { m.when_clicked } }.each do |where, around|
      blocks.each { |name, (picture, block)| assert_equal 60, runs_of(picture, block, around), "#{name}, #{where}" }
    end
    assert_equal 61, runs_of(*blocks["a move"], ->(m) { m.by(:mouse_x) }), "by a value (both ends)"
  end

  # How often +block+ runs on +picture+ while its whole reel is made.
  def runs_of(picture, block, around)
    runs = 0
    canvas(around.call(picture.animate(1) { |part, t| (runs += 1) && block.call(part, t) }))
    runs
  end

  # A row lines its pictures up by a side, which matters to words only: the
  # frames of an animate block in it are there once, not for each size.
  def test_a_row_leaves_an_animate_block_its_frames
    moving = flower.animate(1) { |f, t| f.rotate(t * 60) }
    assert_equal [2, 60], frame_counts(canvas([moving.scale(1 + low), star].to_art.in_row)).sort
    assert_equal [2, 60], frame_counts(canvas([moving.scale(1 + low), star].to_art.in_row(align: :bottom))).sort
    words = text("asobi").animate(1) { |a, t| a.move(up: t) }
    { "words" => words, "frames" => moving }.each do |name, thing|
      column = ->(n) { [thing.opacity(1 - n / 2.0), star].to_art.in_column(align: :left) }
      scene = Clock.of(column.call(low))
      [0.0, 1.0].each { |v| same_picture column.call(v).at(0.3), Clock.at(scene, 0.3, v), "#{name} at #{v}" }
    end
  end

  # Each frame of a block on a moving picture may have a part whose pictures
  # are whole (a gradient's). It is made without waiting for the other frames.
  def test_a_gradient_in_the_frames_of_a_moving_picture
    picture = ->(n) { star.spin.animate(1) { |s, t| s.move(up: t * 9).colored(from: hsl(n * 360, 90, 60), to: :navy) } }
    scene = Clock.of(picture.call(low))
    [0.0, 0.5].each { |v| same_picture Clock.at(Clock.of(picture.call(v)), 0.3), Clock.at(scene, 0.3, v), "at #{v}" }
  end

  # A clicked group one by one whose block does, after a while, what no rule
  # keeps: the build starts again, and makes the value's part anew too.
  def test_a_part_is_made_anew_when_a_build_starts_again
    late = dots.in_row.animate(1) { |s, t| t > 0.5 ? s.rotate(30, around: :top) : s.move(right: t * 10) }.one_by_one
    picture = (late.when_clicked + star).scale(1 + low)
    scene = Clock.of(picture)
    [0.3, 0.7].product([0.0, 1.0]) do |t, v|
      same_picture (late.at(t) + star).scale(1 + v), Clock.at(scene, 9.0, Drives["music" => v, "click" => t]), "at #{t} s and #{v}"
    end
    assert_equal [2] + [60] * 6, frame_counts(canvas(picture)).sort
  end

  # In every frame of an animate block a value's part is another part, but
  # one with the same words plays from the same frames.
  def test_the_frames_of_an_animate_block_share_theirs
    reel = canvas(star.animate(1) { |s, t| s.rotate(t * 72).move(right: low * 40).scale(1 + low) })
    assert_equal [61, 60], frame_counts(reel).sort.reverse, "one part follows the value, one turns"
    one = canvas(star.animate(1) { |s, t| s.rotate(t * 72) + circle(1 + low * 5) })
    assert_equal 2, frames(one).size, "the same circle in every frame is one part"
  end

  # The words around a moving part are drawn around it: it is written once,
  # and plays on its own clock.
  def test_a_moving_part_is_written_once
    reel = canvas(star.spin.move(right: low * 50))
    assert_equal 1, frames(reel).size
    assert_equal "react", reel["scene"].first
    kind, _, _, _, _, child = reel["scene"].last
    assert_equal "frames", kind
    assert_equal "word", child.first
    assert(whole_frames(reel).first.all? { |frame| JSON.generate(frame).include?('["hole"]') })
  end

  # A motion that reacts goes on reacting, inside a part that follows a value.
  def test_a_reaction_in_a_part
    clicked = star.pulse.when_clicked
    [star.pulse.move(right: low * 50).when_clicked, clicked.move(right: low * 50)].each do |picture|
      scene = Clock.of(picture)
      assert_equal %w[value click], reacts(scene).map(&:turn), "the click is in the part, where its words go around it"
      same_picture star.pulse.at(0.4).move(right: 25), Clock.at(scene, 0.0, Drives["music" => 0.5, "click" => 0.4])
    end
    # words that do more than go around it
    ring = circle(4).repeat(5).pulse.in_ring(20 + low * 20).when_clicked
    [0.0, 0.5].each do |t|
      same_picture circle(4).repeat(5).pulse.in_ring(30).at(t), Clock.at(Clock.of(ring), 9.0, Drives["music" => 0.5, "click" => t])
    end
    both = star.pulse.move(right: by(:mouse_x) * 50).by(low)
    assert_equal %w[mouse_x music], reacts(Clock.of(both)).map { _1.fields[:from] }.sort
  end

  # The words that nobody can tell from one for each picture: how each is
  # written, and what turns it.
  AT_ONCE = {
    "osc" => ->(motion) { motion.on_osc("/beat") },
    "midi" => ->(motion) { motion.on_midi(note: 36) },
    "beat" => ->(motion) { motion.on_beat },
    "key" => ->(motion) { motion.when_pressed("a") },
    "mouse_y" => ->(motion) { motion.by(:mouse_y) }
  }.freeze

  # A size from one value and a place from another: a motion from a named
  # point goes from the foot of the biggest one, where the second value has
  # it. (Looking for the foot of each once went on without end.)
  def test_a_motion_from_a_point_of_what_follows_two_values
    pictures = {
      "a size, then a place" => ->(n, x) { rect(8, 10 + n * 40).move(up: x * 30, right: 5) },
      "three" => ->(n, x) { triangle(4 + n * 30).move(up: x * 30).move(right: x * 9) },
      "a look" => ->(n, x) { ellipse(20, 4 + n * 30).shadowed(1 + x * 4) }
    }
    pictures.to_a.product(%i[bottom top_left center]) do |(name, make), from|
      scene = Clock.of(make.call(low, by(:mouse_x)).pulse(every: 1, height: 2, from:))
      [0.0, 0.5, 1.0].product([0.0, 0.3]) do |x, t|
        drives = Drives["music" => 1.0, "mouse_x" => x]
        same_picture make.call(1.0, x).pulse(every: 1, height: 2, from:).at(t), Clock.at(scene, t, drives), "#{name}, #{from} at #{x}, #{t}"
      end
    end
    # (the foot of all the places, when the size comes after)
    [rect(8, 10).move(up: by(:mouse_x) * 30).scale(height: 1 + low), square(4 + low * 30).move(up: by(:mouse_x) * 30).rotate(40, around: :left)].each do |picture|
      assert_equal %w[mouse_x music], reacts(Clock.of(picture.pulse(height: 2, from: :bottom))).map { _1.fields[:from] }.uniq.sort
    end
  end

  # A ring that follows one value grows from its own foot, and another value
  # comes on top. A word that takes the ring apart had the whole ring in each
  # of its pictures for every place of both: two circles took more than
  # 1.5 GB. Now each circle has a room of its own, as with a still size.
  def test_a_pulse_from_the_foot_of_a_ring_that_is_taken_apart
    x = by(:mouse_x)
    y = by(:mouse_y)
    ring = circle(4).repeat(2).in_ring(10 + x * 20)
    pulse = ring.pulse(every: 1, height: 2, from: :bottom)
    { "a row" => pulse.glowing(y * 2).in_row, "a column" => pulse.move(right: y * 20).in_column(gap: 3), "one of them" => pulse.move(right: y * 20).first,
      "some of them" => pulse.move(right: y * 20).select.with_index { |_, i| i == 1 }, "a fan" => pulse.move(right: y * 20).in_fan,
      "a turn" => pulse.spin(every: 2).in_row, "twice" => pulse.pulse(every: 1, height: 2, from: :bottom).one_by_one,
      "a trail" => pulse.trail(count: 2).move(right: y * 20).in_row,
      "your block" => pulse.animate(1) { |g, t| g.move(right: t * 9) }.move(up: y * 20).in_row,
      "a ring of two values" => ring.rotate(y * 60).pulse(every: 1, height: 2, from: :bottom).first }.each do |name, picture|
      scene = Timeout.timeout(20) { Clock.of(picture) }
      [0.0, 0.5, 1.0].product([0.0, 0.3]) do |v, t|
        same_picture at(picture.at(t), v), Clock.at(scene, t, Drives["mouse_x" => v, "mouse_y" => v]), "#{name} at #{v}, #{t} s"
      end
    end
    assert_operator JSON.generate(canvas(pulse.move(right: y * 20).in_row)).bytesize, :<, 1_500
  end

  # A column puts each picture by its room, wherever the ring was.
  def test_a_column_of_a_ring_that_grew_from_its_foot
    ring = circle(5).repeat(2).in_ring(10 + low * 100).pulse(to: 2, from: :bottom).one_by_one
    { 0.0 => [-5, 10], 1.0 => [-105, 110] }.each do |v, middles|
      assert_equal middles, at(ring.in_column.at(0), v).items.map { _1.box(Asobi::IDENTITY).cy.round }
    end
    assert_equal [-125, -5], [ring.first.bounds.y0, ring.first.bounds.y1].map(&:round)
  end

  # The same, with a motion over it: a group that moves, with a word by a value
  # and another motion around that. The reel took it for one picture (or had
  # all of it again for every frame: 169 KB for three bars).
  def test_a_moving_group_that_follows_a_value_is_taken_apart_under_a_motion
    x = by(:mouse_x)
    y = by(:mouse_y)
    ring = circle(3).repeat(3).in_ring(10 + x * 14)
    bars = rect(4, 16).repeat(3).in_row(gap: 3)
    foot = ring.pulse(1, height: 2, from: :bottom)
    { "a pulse from the foot" => [foot.drift(2).first, 1_000], "that and a fan" => [foot.pulse(1, to: 2).in_fan, 3_000],
      "that and a row" => [foot.orbit(9).change_each { |c, i| c.move(up: i * 3) }.in_column, 4_000],
      "that and a trail" => [foot.drift(2).trail(count: 2).in_fan, 8_000],
      "that and your block" => [foot.animate(0.5) { |c, t| c.scale(1 + t) }.in_fan, 60_000],
      "still bars" => [bars.drift(2).scale(1 + x).sway(1).in_fan, 2_000], "a row of them" => [bars.drift(2).scale(1 + x).sway(1).in_row, 2_000],
      "a value in it" => [ring.spin(2).scale(1 + x).drift(2).first, 1_000], "another value in it" => [ring.spin(2).scale(1 + y).drift(2).in_row, 4_000],
      "three words by values" => [ring.sway(1).scale(1 + y).drift(2).move(up: x * 20).spin(2).in_row, 4_000],
      "your block" => [ring.fade(2).scale(1 + x).animate(0.5) { |c, t| c.scale(1 + t) }.in_column, 60_000] }.each do |name, (picture, most)|
      scene = Clock.of(picture)
      [0.0, 0.5, 1.0].product([0.0, 0.3]) do |v, t|
        same_picture at(picture.at(t), v), Clock.at(scene, t, Drives["mouse_x" => v, "mouse_y" => v]), "#{name} at #{v}, #{t} s"
      end
      assert_operator JSON.generate(canvas(picture)).bytesize, :<, most, name
    end
  end

  # A size by a value from the foot of what follows another value goes from the
  # foot of its room, as the first word does also when it is the second.
  def test_a_second_word_by_the_same_value_goes_around_the_room_too
    x = by(:mouse_x)
    y = by(:mouse_y)
    dot = circle(4 + x * 8)
    { "after a size" => dot.scale(1 + y * 2).scale(height: 1 + y, from: :bottom), "after a turn" => dot.rotate(y * 60).scale(height: 1 + y, from: :bottom),
      "two turns" => circle(3).move(up: y * 20).rotate(x * 90, around: :bottom).rotate(x * 90, around: :bottom),
      "a ring" => circle(3).repeat(3).in_ring(10 + x * 14).rotate(y * 60).scale(height: 1 + y, from: :bottom) }.each do |name, still|
      scene = Clock.of(still.sway(1))
      [0.0, 0.5, 1.0].product([0.0, 0.3]) do |v, t|
        same_picture at(still.sway(1).at(t), v), Clock.at(scene, t, Drives["mouse_x" => v, "mouse_y" => v]), "#{name} at #{v}, #{t} s"
      end
    end
  end

  # At 0, scale(1 + low) leaves the frames of a block as they are, which take
  # no word by themselves: a line on them was an error of Ruby.
  def test_a_line_on_frames_that_a_value_leaves_as_they_are
    turning = star(5, 12).animate(0.5) { |c, t| c.rotate(t * 30) }
    dots = circle(4).repeat(3).in_ring(14).animate(0.5) { |c, t| c.scale(1 + t) }
    { "a size" => turning.scale(1 + low).fade(2).outlined(:navy, width: 1 + low * 4), "a move" => turning.move(right: low * 9).fade(2).stroke(:navy, width: 1 + low * 4),
      "your block" => dots.scale(1 + low).scale(1 + low).animate(0.5) { |c, t| c.scale(1 + t) }.outlined(:navy, width: 1 + low * 4) }.each do |name, picture|
      assert canvas(picture), name
      scene = Clock.of(picture)
      [0.0, 0.5, 1.0].product([0.0, 0.3]) do |v, t|
        same_picture at(picture.at(t), v), Clock.at(scene, t, Drives["music" => v]), "#{name} at #{v}, #{t} s"
      end
    end
  end

  # A line by a value on a group that moves: a row of its pictures is by the
  # line as it is at each place, in a picture of one moment (a saved one) too.
  def test_a_row_of_a_moving_group_with_a_line_by_a_value
    bars = rect(4, 16).repeat(3).in_row(gap: 3)
    { "a row" => ->(b) { b.in_row(gap: 2) }, "a column" => ->(b) { b.in_column.scale(2) }, "one of them" => ->(b) { b.move(up: 7).first } }.each do |name, word|
      picture = word.call(bars.orbit(9).outlined(:navy, width: 1 + low * 4))
      scene = Clock.of(picture)
      [0.0, 0.5, 1.0].product([0.0, 0.3]) do |v, t|
        want = word.call(bars.orbit(9).outlined(:navy, width: 1 + v * 4)).at(t)
        same_picture want, at(picture.at(t), v), "#{name} at #{v}, #{t} s"
        same_picture want, Clock.at(scene, t, Drives["music" => v]), "#{name} at #{v}, #{t} s, in the reel"
      end
    end
    # (A trail shows the group as it is then: the line is in it, once for all of the frames.)
    trail = circle(4).repeat(4).in_ring(14).spin(2).outlined(:navy, width: 1 + low * 4).trail(count: 2).in_fan
    assert_operator JSON.generate(canvas(trail)).bytesize, :<, 10_000
  end

  # A block's size from the foot goes around the foot the picture has at each
  # place of the value; with a colour by another value on it, Ruby took the
  # foot of its room.
  def test_a_colour_by_another_value_leaves_the_point_of_a_block
    x = by(:mouse_x)
    y = by(:mouse_y)
    { "a size" => ->(c, t) { c.scale(height: 1 + t, from: :bottom) }, "a turn" => ->(c, t) { c.rotate(t * 90, around: :bottom) } }.each do |name, block|
      picture = circle(4 + x * 8).animate(1, &block).colored(hsl(y * 300))
      scene = Clock.of(picture)
      [0.0, 0.5, 1.0].product([0.0, 0.3]) do |v, t|
        want = circle(4 + v * 8).animate(1, &block).colored(hsl(v * 300)).at(t)
        same_picture want, at(picture.at(t), v), "#{name} at #{v}, #{t} s"
        same_picture want, Clock.at(scene, t, Drives["mouse_x" => v, "mouse_y" => v]), "#{name} at #{v}, #{t} s, in the reel"
      end
    end
  end

  # The line of a group is wider around a picture that was made bigger, or that
  # a pulse makes bigger: the foot of the group is under that, in the reel too.
  def test_the_foot_of_a_group_with_a_line_by_a_value_is_under_its_thicker_lines
    { "made bigger" => circle(4).repeat(3).in_ring(14).scale(2), "a pulse in it" => circle(4).pulse(1).beside(square(4)),
      "your block in it" => circle(4).animate(1) { |c, t| c.scale(1 + t) }.beside(square(4)) }.each do |name, group|
      made = ->(v) { group.outlined(:navy, width: 1 + v * 4).scale(height: 1 + v, from: :bottom).spin(2) }
      picture = made.call(low)
      scene = Clock.of(picture)
      [0.0, 0.5, 1.0].product([0.0, 0.3]) do |v, t|
        same_picture made.call(v).at(t), at(picture.at(t), v), "#{name} at #{v}, #{t} s"
        same_picture made.call(v).at(t), Clock.at(scene, t, Drives["music" => v]), "#{name} at #{v}, #{t} s, in the reel"
      end
    end
  end

  # A motion on a group under a value is still a group for a second value: it
  # was arranged as one picture.
  def test_a_moving_group_with_two_values_is_taken_apart
    moving = circle(4).repeat(2).pulse(every: 1).scale(1 + by(:mouse_x)).move(right: by(:mouse_y) * 20)
    { "a row" => moving.in_row, "a fan" => moving.in_fan, "one of them" => moving.first }.each do |name, picture|
      scene = Clock.of(picture)
      [0.0, 0.5, 1.0].product([0.0, 0.3]) do |v, t|
        same_picture at(picture.at(t), v), Clock.at(scene, t, Drives["mouse_x" => v, "mouse_y" => v]), "#{name} at #{v}, #{t} s"
      end
    end
  end

  # One by one, a beat turns each picture that follows a value by itself,
  # where the reel had every frame of the group again for each place of the
  # value (bars on a beat: 320 KB and seconds for each save).
  def test_a_reaction_on_a_group_one_by_one
    groups = {
      "bars" => ->(n) { bars(n).pulse(height: 2, from: :bottom).one_by_one },
      "a ring" => ->(n) { circle(4).repeat(6).in_ring(20 + n * 40).pulse(to: 2).one_by_one },
      "bars, some of which stay" => ->(n) { [rect(8, 30), *bars(n).items, square(5).move(right: 90)].to_art.pulse(height: 2, from: :bottom).one_by_one },
      "your block" => ->(n) { bars(n).animate(1) { |b, t| b.scale(height: 1 + t, from: :bottom) }.one_by_one },
      "moved and painted" => ->(n) { bars(n).pulse(height: 2, from: :bottom).one_by_one.move(right: 5).colored(:gold) },
      "moved by the value" => ->(n) { bars(n).pulse(height: 2, from: :bottom).one_by_one.move(right: n * 30) }
    }
    groups.to_a.product(AT_ONCE.to_a) do |(name, make), (turn, word)|
      scene = Clock.of(word.call(make.call(low)))
      each = reacts(scene).reject { _1.fields[:from] == "music" }
      waits = name == "your block" && turn == "mouse_y" # (a value has no way to turn frames later: all is frames then)
      assert_operator each.size, waits ? :== : :>, 1, "#{name}, #{turn}"
      [0.0, 0.5, 1.0].product([0.0, 0.35, 0.8]) do |v, t|
        drives = Drives["music" => v, "mic" => t, "osc" => t, "midi" => t, "key" => t, "mouse_y" => t]
        same_picture make.call(v).at(t), Clock.at(scene, 9.0, drives), "#{name}, #{turn} at #{v}, #{t}"
      end
      assert_operator JSON.generate(canvas(word.call(make.call(low)))).bytesize, :<, 9_000, "#{name}, #{turn}" unless waits
    end
  end

  # The words after it take the reacting picture as the one part it is.
  def test_words_around_a_reaction_on_a_group
    { "two colours" => ->(p) { p.colored(:red, :blue) }, "a copy" => ->(p) { p.repeat(2).in_row(gap: 5) },
      "a glow" => ->(p) { p.glowing(3).glowing(5) }, "a move by the value" => ->(p) { p.move(up: low * 20) } }.each do |name, words|
      osc, clicked = %i[on_osc when_clicked].map { |w| words.call(bars(low).pulse(height: 2, from: :bottom).one_by_one.then { |m| w == :on_osc ? m.on_osc("/beat") : m.when_clicked }) }
      [[0.0, 0.3], [0.5, 0.8]].each do |v, t|
        drives = Drives["music" => v, "osc" => t, "click" => t]
        same_picture Clock.at(Clock.of(clicked), 0.0, drives), Clock.at(Clock.of(osc), 0.0, drives), "#{name} at #{v}, #{t}"
      end
    end
  end

  # What would be another thing with a reaction for each picture has one: a
  # click finds the group, a sound is played and a message sent once, and
  # motions with loops of their own end together.
  def test_a_reaction_that_stays_one
    group = bars(low).pulse(height: 2, from: :bottom).one_by_one
    { "click" => group.when_clicked, "hover" => group.when_hovered, "sound" => group.on_beat.sounding(:pop), "send" => group.on_beat.sending("/hit"),
      "loops" => (group + bars(low).move(up: 90).pulse(height: 2, from: :bottom, every: 2).one_by_one).on_osc("/beat") }.each do |name, picture|
      assert_equal 1, reacts(Clock.of(picture)).count { _1.fields[:from] != "music" }, name
    end
  end

  # Those that follow a value went on by themselves, and only the others waited.
  # Pictures put together react each with its own loop, once (D12). Where the
  # group is frames, for a value in it, the short one went on again and again
  # until the longest was over.
  def test_a_short_part_rests_until_the_long_one_is_over
    part, long = circle(5).bounce(every: 1).move(right: low * 20), square(3).spin(every: 2)
    { "key" => ->(m) { m.when_pressed("a") }, "click" => ->(m) { m.when_clicked }, "osc" => ->(m) { m.on_osc("/beat") }, "hover" => ->(m) { m.when_hovered } }.each do |turn, react|
      scene = Clock.of(react.call(part + long))
      heights = [0, 0.25, 0.5, 0.75, 1, 1.25, 1.5, 1.75].map { |t| Clock.at(scene, 9.3, Drives["music" => 0.5, turn => t]).items.first.box(Asobi::IDENTITY).y1.round(3) }
      assert_equal [5, -10, -15, -10, 5, 5, 5, 5], heights, turn
    end
  end

  def test_a_reaction_on_a_group_some_of_which_follow_a_value
    make = ->(n) { Asobi::Many.new([circle(3).move(right: 90), *(0..3).map { |i| circle(3).move(right: 20 + n * 30).rotate(i * 90) }]).pulse(to: 2).one_by_one }
    [->(p) { p.when_clicked }, ->(p) { p.on_osc("/beat") }].each do |word|
      scene = Clock.of(word.call(make.call(low)))
      [[0.0, 0.0, 9.3], [0.5, 0.35, 9.0], [0.5, 0.35, 9.6]].each do |v, t, page|
        same_picture make.call(v).at(t), Clock.at(scene, page, Drives["music" => v, "click" => t, "osc" => t])
      end
    end
  end

  # What a reacting picture has on already stays under what goes around it.
  def test_a_glow_around_a_reacting_picture_with_a_glow
    [circle(5), rect(8, 10 + low * 40), bars(low)].each do |picture|
      scene = Clock.of(picture.pulse(height: 2, from: :bottom).glowing(3).when_pressed("a").glowing(high * 4))
      drawn = Clock.at(scene, 0.0, Class.new(Hash) { def fetch(*) = 0.5 }.new)
      assert_equal [2.0, 3.0], glows(drawn).uniq.sort, picture.class
    end
  end

  # A click on many bars was an error, or took seconds for each save: there
  # each grows from the foot of its room, as it did up to 0.5.3.
  def test_a_click_on_a_big_group
    row = ->(count, every) { Array.new(count) { rect(8, 10 + low * 40).move(right: _1 * 12) }.to_art.pulse(height: 2, from: :bottom, every:).one_by_one }
    [[80, 1], [40, 2], [12, 6]].each do |count, every|
      assert_operator JSON.generate(canvas(row.call(count, every).when_clicked)).bytesize, :<, 20_000, "#{count} bars, #{every} s"
    end
    few = Clock.of(row.call(4, 1).when_clicked)
    same_picture Array.new(4) { rect(8, 30).move(right: _1 * 12) }.to_art.pulse(height: 2, from: :bottom).one_by_one.at(0.35),
                 Clock.at(few, 0.0, Drives["music" => 0.5, "click" => 0.35])
  end

  def test_a_turn_has_as_many_pictures_as_it_takes
    { 90 => 61, 360 => 61, 361 => 121, 720 => 121, 3_600 => 961, -720 => 121, 100_000 => 1_921 }.each do |degrees, count|
      assert_equal [count], frame_counts(canvas(star.rotate(low * degrees))), "#{degrees} degrees"
    end
    assert_equal [2], frame_counts(canvas(star.move(right: low * 9_000)))
  end

  # --- between two frames ----------------------------------------------------------------

  # A part whose numbers all go straight from the one end to the other has two
  # frames, and the browser shows what is between them (DESIGN.md section 18,
  # its example).
  def test_what_goes_straight_has_two_frames
    reel = canvas(circle(10 + low * 40))
    assert_equal ["react", { "turn" => "value", "from" => "music", "what" => "low" }, ["frames", 0, 1, 0, [-50, -50, 100, 100]]], reel["scene"]
    assert_equal [{ "n" => 2, "items" => [[0, 1, ["draw", 0, 0]]], "between" => true }], reel["frames"]
    assert_equal [["circle", [0]]], reel["shapes"]
    assert_equal [[10, 50]], reel["tracks"].map { WholeReel.numbers(_1) }

    [star.move(right: low * 50), star.rotate(30).scale(1 + low), star.opacity(0.2 + low * 0.5), star.spin.move(right: low * 50),
     rect(20, 10).colored(from: :red, to: :blue).glowing(1 + low * 8), text("ruby", size: 9 + low * 20), path([0, 0], [9, low * 40], [20, 0]),
     circle(4).repeat(5).in_row(gap: low * 9), dots.in_ring(20).scale(1 + low)].each do |picture|
      frames(canvas(picture)).each { |part| assert_equal [2, [[0, 1]], true], [part["n"], part["items"].map { _1.first(2) }.uniq, part["between"]] }
    end
  end

  # (The line of a group is the group's: all in it is as it was.)
  def test_a_group_whose_line_goes_straight_has_two_frames
    assert_equal [2], frame_counts(canvas(flower.stroke(:white, width: 1 + low * 4)))
    assert_equal [61], frame_counts(canvas(flower.stroke(:white, width: 1 + low * low * 4)))
  end

  # Every other part has its 61: what turns or bends, what is not there all
  # the way, and numbers no track holds.
  def test_what_bends_or_vanishes_has_all_its_frames
    {
      "a turn" => [star.rotate(low * 360), [[0, 60]]],
      "a sum that bends" => [circle(10 + low * low * 40), [[0, 60]]],
      "there and back" => [star.move(right: (low - 0.5).abs * 40), [[0, 60]]],
      "a colour that goes round" => [star.colored(hsl(low * 360, 90, 60)), [[0, 60]]],
      "nothing where it is 0" => [circle(low * 40), [[1, 60]]],
      "past what a track holds" => [star.move(right: low * 3_000_000), Array.new(61) { [_1, _1] }]
    }.each do |name, (picture, lives)|
      part, = frames(canvas(picture))
      assert_equal [61, lives, true], [part["n"], part["items"].map { _1.first(2) }, part["between"]], name
    end
  end

  # The frames of a block of your own that follows a value (as since 0.3) are
  # shown one after another: what is between them is for the block to say.
  def test_a_block_that_follows_a_value_shows_its_own_frames
    part, = frames(canvas(star.animate(1) { |s, t| s.move(right: t < 0.5 ? 0 : 50) }.by(low)))
    assert_equal [61, false], [part["n"], part.key?("between")]
  end

  # The clock and a value in one number: the block's 240 frames, and two for
  # each circle in them.
  def test_a_value_in_an_animate_block_takes_few_frames
    reel = canvas(star.animate(4) { |_, t| circle(2 + low * 10 + t * 5) })
    assert_equal({ 240 => 1, 2 => 240 }, frame_counts(reel).tally)
  end

  # With too many frames in all, every part gets fewer, but one that follows a
  # value never less than two: with one alone it would stand still.
  def test_every_part_keeps_two_frames
    turning = Array.new(200) { |i| star.rotate(low * (90 + i)) }.to_art
    assert_equal({ 36 => 200 }, frame_counts(canvas(turning)).tally)
    growing = Array.new(50) { |i| circle(1 + low * i) }.to_art
    long = [59, 60].map { |every| square(3).animate(every) { |s, t| s.move(right: t * 9) } }.to_art
    counts = frame_counts(canvas(growing + long))
    assert_equal 50, counts.count(2)
    assert_operator counts.sum, :<=, 7_200
    assert_operator counts.sum, :>, 7_000
  end

  def test_what_straight_means
    straight = lambda do |rows|
      line = Asobi::Canvas::Straight.new(rows.size)
      line.look(:bones, rows[line.next]) while line.next
      line.straight?
    end
    up = Array.new(61) { |i| [(i / 60.0 * 7).round(3), 5, [220, 20, 60, 1], [0, i, 2 * i, 0], true] }
    assert straight[up]
    [[0, 0.0009, true], [0, 0.0016, false], [2, [220, 21, 60, 1], false], [3, [0, 37, 74.01, 0], false], [4, 0.5, false]].each do |place, other, still|
      rows = up.map(&:dup)
      rows[37][place] = place.zero? ? (37 / 60.0 * 7) + other : other
      assert_equal still, straight[rows], "place #{place}: #{rows[37][place]}"
    end
    assert straight[Array.new(61) { |i| [i.zero? ? true : 1 + (i / 60.0)] }], "a turn that only moves at first is a size of 1"
  end

  # Written as items or whole, the frames are the same ones (of a straight
  # part the two it has).
  def test_the_items_are_the_whole_frames
    WORDS.merge(CHAINS, MOVING).each do |name, make|
      items, whole = [false, true].map do |all|
        Asobi::Canvas::Build.whole = all
        canvas(instance_exec(low, &make))
      ensure
        Asobi::Canvas::Build.whole = nil
      end
      book = {}
      assert(WholeReel.pictures(whole, book, ends: WholeReel.straight(items)) == WholeReel.pictures(items, book), name)
      assert_equal frames(whole).size, frames(items).count { !_1.is_a?(Array) }, name
    end
  end

  # Drawn on other layers, in the larger room of a part that changes, or in 61
  # colours (or whole pictures) and none between them, than the picture with
  # the number is, or by two values: looked at in Ruby only (the tests above).
  LAYERED = ["a shape outlined, then glowing", "clipped", "with other pictures", "opacity after a motion", "a fade after opacity",
             "a flash after opacity", "a trail", "a colour under a shift of colours", "the same effect again, after a line in the block",
             "a fade after an opacity in the block", "an opacity in place of the block's", "the clock and two values in a move",
             "frames that no rule keeps after a while, in a ring", "turned around its own foot", "... and move and change colour"].freeze

  # Also where the value is between two of the places its pictures were made
  # for, the browser draws what the number of that place would. Words that grow
  # (or change another way) have their middle where the font has it, and words that stay where the lines
  # of the font are in whole pixels: up to half a pixel (here 1) apart. A weight
  # is a whole number at the places, and in the browser anything between. The
  # reel rounds a turn, which a bar of 100 pixels shows a little more of.
  def test_the_browser_draws_the_places_between
    node = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { File.join(_1, "node") }.find { File.executable?(_1) }
    skip("node is not installed") unless node

    places = [0.0217, 0.3333, 0.5, 0.7071]
    cases = WORDS.merge(CHAINS, MOVING).except(*LAYERED).flat_map do |name, make|
      GIVEN.map do |sum, of|
        { name: "#{name} with #{sum}", reel: seen_whole(instance_exec(of.call(low), &make)),
          wants: places.map { |v| [v, seen_whole(instance_exec(of.call(v), &make))] } }
      end
    end
    files = ["web/paint-check.js", "../lib/asobi/web/paint.js", "../lib/asobi/web/check.js"].map { File.expand_path(_1, __dir__) }
    out, err, status = capture3_utf8(node, "-e", PAINTER, *files, stdin_data: JSON.generate(cases))
    assert status.success?, err
    JSON.parse(out).each do |name, apart|
      apart.zip(places) do |far, v|
        assert_kind_of Numeric, far, "#{name} at #{v} draws something else"
        most = { "text(size:" => 0.5, "text(spacing:)" => 0.5, "text(weight:)" => 1, "... and turn around their tops" => 0.03 }.find { |start, _| name.start_with?(start) }&.last || 0.02
        assert_operator far, :<, most, "#{name} at #{v}"
      end
    end
  end

  # An effect on a moving picture, which is drawn in a hole of the frames.
  def test_an_effect_on_a_moving_picture
    { star.spin.glowing(2 + low * 8) => ["glow", [1, 5]], star.spin.blurred(1 + low) => ["blur", [1, 2]] }.each do |picture, (name, sizes)|
      reel = canvas(picture)
      (_, _, (kind, look, inside)), = frames(reel).first["items"]
      assert_equal ["look", ["hole"]], [kind, inside]
      assert_equal name, look["effects"][0][0]
      assert_equal sizes, WholeReel.numbers(reel["tracks"][look["effects"][0][1][0]])
    end
  end

  # One your block puts there (on Canvas it was lost until 0.5.0).
  def test_an_effect_of_your_own_block_on_a_moving_picture
    alone, both = [star.spin.animate(1) { |s, t| s.glowing(3 + t) }, star.spin.animate(1) { |s, t| (s + circle(2)).shadowed(3 + t) }].map do |picture|
      whole_frames(canvas(picture)).first.first.first
    end
    assert_equal ["look", "glow", ["hole"]], [alone[0], alone[1]["effects"][0][0], alone[2]]
    assert_equal ["look", "shadow", "group"], [both[0], both[1]["effects"][0][0], both[2][0]]
    assert_operator both[1]["region"][2], :>, 20, "room for the star, not only for the circle"
  end

  # --- the reel -------------------------------------------------------------------------

  # What the browser gets passes its check (lib/asobi/web/check.js).
  def test_the_reels_pass_the_check
    node = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { File.join(_1, "node") }.find { File.executable?(_1) }
    skip("node is not installed") unless node

    pictures = WORDS.merge(CHAINS, MOVING).transform_values { |make| instance_exec(low, &make) }
    pictures["a click"] = star.pulse.move(right: low * 50).when_clicked
    pictures["a line on frames of a click"] = star.pulse.when_clicked.animate(1) { |s, t| s.scale(1 + t) }.stroke(:white, width: 1 + low * 4)
    pictures["two values"] = star.spin.move(right: by(:mouse_x) * 50, down: by(:slider, :size) * 40).scale(1 + by(:music, bands: 4)[1])
    bases_of_several.each { |kind, art| TOGETHER.each { |name, make| pictures["#{name} on #{kind}"] = make.call(art, *others) } }
    Dir.mktmpdir("asobi-values") do |dir|
      file = File.join(dir, "reels.jsonl")
      File.write(file, pictures.map { |name, picture| JSON.generate([name, canvas(picture)]) }.join("\n"))
      out, err, status = capture3_utf8(node, "-e", CHECKER, CHECK, file)
      assert status.success?, err
      assert_equal({}, JSON.parse(out))
    end
  end

  # The SVG reel has no place for it, and says so; an .svg shows it at rest.
  def test_the_svg_renderer
    [circle(5 + low * 9), star.spin.move(right: low * 9), star.animate(1) { |s, t| s.scale(1 + low * t) }].each do |picture|
      e = assert_raises(ArgumentError) { Asobi::Reel.of(picture, renderer: :svg) }
      assert_includes e.message, "play only on the Canvas renderer"
    end
    assert_includes circle(5 + low * 9).to_svg, '<circle r="5"/>'
    assert_equal star.move(right: low * 50).svg, star.svg
  end

  # A look says nothing of the value it goes with: the part of the one was
  # taken for that of the other, and was in itself (stack level too deep).
  def test_an_effect_between_two_values
    other = by(:mouse_x)
    { "a wave" => wave(80, 10 + low * 20, 3), "a line" => line(10 + low * 40), "a ring" => circle(4).repeat(6).in_ring(20 + low * 30),
      "an outline" => circle(9).outlined(:red, width: 1 + low) }.each do |name, picture|
      [picture.glowing(3), picture.blurred(2), picture.shadowed(3), picture.blended(:screen), picture.clipped_by(circle(20))].each do |soft|
        [soft.colored(hsl(other * 300)), soft.outlined(:navy, width: 1 + other * 4), soft.stroke(hsl(other * 300))].each do |both|
          assert_equal %w[mouse_x music], JSON.generate(canvas(both)).scan(/"(mouse_x|music)"/).flatten.uniq.sort, name
        end
      end
    end
  end

  def test_a_click_on_more_than_can_be_says_what_to_write
    dots = ->(line_first) do
      dot = line_first ? circle(5).outlined(:green, width: 1 + low * 5) : circle(5)
      moving = dot.repeat(2).in_row(gap: low * 12).pulse(to: 2, every: 4).one_by_one
      (line_first ? moving : moving.outlined(:green, width: 1 + low * 5)).when_clicked
    end
    e = assert_raises(ArgumentError) { canvas(dots[false]) }
    assert_includes e.message, "The pictures that follow a value come to"
    assert_includes e.message, "before the motion"
    refute_includes e.message, "animate"
    bar = rect(8, 10 + low * 40)
    example = e.message[/like (bar\..*?one_by_one),/, 1]
    assert canvas(eval(example, binding).when_clicked), example
    assert canvas(dots[true])
  end

  def test_too_many_parts_teach
    many = star.animate(20) { |_, t| (0...4).map { circle(1 + low * (_1 + t)) }.to_art }
    e = assert_raises(ArgumentError) { canvas(many) }
    assert_includes e.message, "More than 3,600 parts of this picture follow a value"
    example = e.message[/like (star.*)/, 1]
    assert_operator frames(canvas(eval(example))).size, :<=, 2, example
  end

  # A whole canvas of corners for each of 61 places stays within reason.
  def test_a_big_shape_is_not_kept_61_times
    GC.start
    before = ObjectSpace.memsize_of_all(Array)
    part = star(points: 4_000, radius: 50 + low * 50)
    part.colored(:red).width
    GC.start
    assert_operator ObjectSpace.memsize_of_all(Array) - before, :<, 6_000_000
  end

  # Where a moving picture with a line by a value stands goes by the line where
  # the value is, in both pictures: at(t) went by the widest one.
  def test_a_line_by_a_value_on_one_moving_picture_is_measured_where_the_value_is
    low = by(:music, :low)
    dot = circle(5).move(up: 3)
    lined = ->(picture) { picture.outlined(:navy, width: 1 + low * 4) }
    {
      "scale" => lined[dot.spin].scale(2, from: :bottom), "rotate" => lined[dot.spin].rotate(40, around: :bottom),
      "the same value" => lined[dot.drift].scale(height: 1 + low, from: :bottom), "beside" => lined[star.spin].rotate(30).beside(square(4)),
      "in a row" => lined[star.pulse(to: 2)].rotate(30).repeat(3).in_row, "a block" => lined[star.animate(1) { |s, t| s.scale(1 + t) }.drift].scale(2, from: :bottom)
    }.each do |name, picture|
      scene = Clock.of(picture)
      [0.0, 0.5, 1.0].product([0.0, 0.3]).each do |v, t|
        same_picture at(picture.at(t), v), Clock.at(scene, t, Drives["music" => v]), "#{name} at #{t} s and #{v}"
      end
    end
  end

  private

  def canvas(picture) = Asobi::Reel.of(picture, renderer: :canvas)
  def seen_whole(picture) = Asobi::Reel.of(picture, renderer: :canvas, paper: [400, 300])
  def frames(reel) = reel["frames"] || []

  # +picture+ with every part in it at +v+.
  def at(picture, v)
    case (art = Asobi.art(picture))
    when ValuePart then at(art.motion.picture(v), v)
    when Asobi::Many then Asobi::Many.new(art.items.map { at(_1, v) }, windowed(art.style, v))
    when Asobi::Transformed then Asobi.transform(at(art.art, v), art.matrix)
    when Asobi::Styled then Asobi::Styled.new(at(art.art, v), windowed(art.style, v))
    else art
    end
  end

  def windowed(style, v)
    window = style[:effects]&.[](:clip)
    window ? style.merge(effects: style[:effects].merge(clip: at(window, v))) : style
  end

  # +picture+ as an .svg shows it: every part at rest.
  def rest(picture) = at(picture, 0.0)

  # Every React in the clock parts +node+ holds.
  def reacts(node, found = {}.compare_by_identity)
    case node
    when Clock::React
      found[node] = true
      reacts(node.child, found)
    when Clock::Word, Clock::Later then reacts(node.child, found)
    when Clock::Frames
      reacts(node.child, found) if node.child
      reacts(node.frame.call(0, node.count), found)
    when Asobi::Many then node.items.each { reacts(_1, found) }
    when Asobi::Transformed, Asobi::Styled, Asobi::Shared then reacts(node.art, found)
    end
    found.keys
  end

  # How strong each glow in +node+ is.
  def glows(node)
    case node
    when Asobi::Many then node.style.dig(:effects, :glow, :size).then { [*_1] } + node.items.flat_map { glows(_1) }
    when Asobi::Styled then node.style.dig(:effects, :glow, :size).then { [*_1] } + glows(node.art)
    when Asobi::Transformed, Asobi::Shared then glows(node.art)
    else []
    end
  end

  def with_photo
    Dir.mktmpdir("asobi-photo") do |dir|
      File.binwrite(cat = File.join(dir, "cat.png"), png([[RED, GREEN]], each: 4))
      yield cat
    end
  end

  # Do two pictures show the same: every shape in the same place, look and
  # order, however they are grouped?
  def same_picture(expected, actual, message = nil)
    want = shapes(Asobi.art(expected))
    got = shapes(Asobi.art(actual))
    assert_equal want, got, message
  end

  def shapes(node, m = Asobi::IDENTITY, looks = [])
    case node
    when Asobi::Many then node.items.flat_map { shapes(_1, m, looks + [[node.style, node, m]]) }
    when Asobi::Transformed then shapes(node.art, m * node.matrix, looks)
    when Asobi::Styled then shapes(node.art, m, looks + [[node.style, node.art, m]])
    when Asobi::Shared, Asobi::Tiling then shapes(node.art, m, looks)
    else [[rounded(node), rounded(m), look(looks)]]
    end
  end

  # The looks around a shape, the inner over the outer: opacities multiplied,
  # a gradient with the box it spreads over, effects in the order they are
  # drawn (the first one first, and what is inside before what is around it).
  def look(looks)
    known = { opacity: 1.0 }
    effects = []
    looks.each do |style, art, m|
      style.each do |key, value|
        case key
        when :effects then effects.unshift(*value.map { |k, v| [k, v.is_a?(Asobi::Node) ? shapes(v, m) : rounded(v)] })
        when :opacity then known[:opacity] = (known[:opacity] * value).round(5)
        when :spread then next
        else known[key] = value.is_a?(Asobi::Gradient) ? [value, rounded(style[:spread] || art.box(Asobi::IDENTITY)), rounded(m)] : rounded(value)
        end
      end
    end
    [known, effects]
  end

  def rounded(thing)
    case thing
    when Float, Integer then thing.round(5) + 0.0
    when Array then thing.map { rounded(_1) }
    when Hash then thing.transform_values { rounded(_1) }
    when Asobi::Affine, Asobi::Box then thing.to_h.transform_values { rounded(_1) }
    when Asobi::Node then [thing.class, thing.to_h.transform_values { rounded(_1) }]
    when String
      *rgb, alpha = Asobi::Color.rgba(thing)
      alpha ? [*rgb.map { _1.round(1).round }, alpha.round(3)] : thing
    else thing
    end
  end
end
