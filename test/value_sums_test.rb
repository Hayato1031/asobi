# frozen_string_literal: true

require_relative "test_helper"

# Sums with values (0.5.0, DESIGN.md section 18, "値を数の所に"): 10 + low * 40
# is a value too, worked out and checked on the line it is written. What the
# words make of one is test/value_words_test.rb's. See lib/asobi/values.rb.
class ValueSumsTest < Minitest::Test
  def low = by(:music, :low)
  def high = by(:music, :high)

  # Each sum as a block that works on a value and on a number alike.
  SUMS = {
    "10 + by(:music, :low) * 40" => [->(v) { 10 + v * 40 }, [:+, 10, [:*, :v, 40]]],
    "by(:music, :low) + 0.5" => [->(v) { v + 0.5 }, [:+, :v, 0.5]],
    "1 - by(:music, :low)" => [->(v) { 1 - v }, [:-, 1, :v]],
    "by(:music, :low) - -3" => [->(v) { v - -3 }, [:-, :v, -3]],
    "3 * by(:music, :low)" => [->(v) { 3 * v }, [:*, 3, :v]],
    "by(:music, :low) / 3" => [->(v) { v / 3 }, [:/, :v, 3]],
    "3 / (1 + by(:music, :low))" => [->(v) { 3 / (1 + v) }, [:/, 3, [:+, 1, :v]]],
    "by(:music, :low) ** 2" => [->(v) { v**2 }, [:**, :v, 2]],
    "2 ** by(:music, :low)" => [->(v) { 2**v }, [:**, 2, :v]],
    "(1 - by(:music, :low)) ** 0.5" => [->(v) { (1 - v)**0.5 }, [:**, [:-, 1, :v], 0.5]],
    "-by(:music, :low)" => [->(v) { -v }, [:-@, :v]],
    "(by(:music, :low) - 0.5).abs" => [->(v) { (v - 0.5).abs }, [:abs, [:-, :v, 0.5]]],
    "(by(:music, :low) * 40).clamp(5, 30)" => [->(v) { (v * 40).clamp(5, 30) }, [:clamp, [:*, :v, 40], 5, 30]],
    "by(:music, :low) * by(:music, :low)" => [->(v) { v * v }, [:*, :v, :v]],
    "by(:music, :low) - (3 - by(:music, :low))" => [->(v) { v - (3 - v) }, [:-, :v, [:-, 3, :v]]],
    "by(:music, :low) - 3 - by(:music, :low)" => [->(v) { v - 3 - v }, [:-, [:-, :v, 3], :v]],
    "by(:music, :low) / (by(:music, :low) + 1) / 2" => [->(v) { v / (v + 1) / 2 }, [:/, [:/, :v, [:+, :v, 1]], 2]],
    "6 / ((by(:music, :low) + 1) * 2)" => [->(v) { 6 / ((v + 1) * 2) }, [:/, 6, [:*, [:+, :v, 1], 2]]],
    "(-by(:music, :low)) ** 2" => [->(v) { (-v)**2 }, [:**, [:-@, :v], 2]],
    "-by(:music, :low) ** 2" => [->(v) { -v**2 }, [:-@, [:**, :v, 2]]],
    "-2 ** by(:music, :low)" => [->(v) { -2**v }, [:-@, [:**, 2, :v]]],
    "2 ** -by(:music, :low)" => [->(v) { 2**-v }, [:**, 2, [:-@, :v]]],
    "2 ** by(:music, :low) ** 3" => [->(v) { 2**v**3 }, [:**, 2, [:**, :v, 3]]],
    "(2 ** by(:music, :low)) ** 3" => [->(v) { (2**v)**3 }, [:**, [:**, 2, :v], 3]],
    "-(by(:music, :low) + 1).abs" => [->(v) { -(v + 1).abs }, [:-@, [:abs, [:+, :v, 1]]]],
    "-(-by(:music, :low))" => [->(v) { -(-v) }, [:-@, [:-@, :v]]]
  }.freeze

  def test_every_sum_is_the_number_ruby_makes_of_it
    places = Asobi::Sums::PLACES
    assert_equal 61, places.size
    assert_equal [0.0, 0.5, 1.0], places.values_at(0, 30, 60)
    SUMS.each do |code, (sum, _)|
      value = sum.call(low)
      expected = places.map { |v| sum.call(v).to_f }
      assert_equal expected, value.numbers, code
      assert_equal expected, places.map { value.at(_1) }, code
      assert_equal sum.call(0.123).to_f, value.at(0.123), "#{code} between two places"
      assert value.numbers.all?(Float), code
      refute value.numbers.any? { _1.zero? && (1 / _1).negative? }, "#{code}: never -0.0"
    end
  end

  def test_the_division_never_rounds
    assert_equal 3.5, (7 / (low + 1)).at(1)
    assert_equal 1 / 3.0, (low / 3).at(1)
    assert_equal low / 3, low.fdiv(3)
    assert_equal 0.5, ((low * 0 + 1).clamp(1, 2) / 2).at(0), "clamp's own 1 is a Float too"
  end

  # The numbers an animate block works out over and over take a shorter way:
  # they are the same to the last bit.
  def test_the_short_way_makes_the_same_numbers
    random = Random.new(18)
    100.times do
      k = [random.rand(-1000..1000), random.rand * 2000 - 1000, 0, -0.0, 1e-9].sample(random:)
      part = low * 3 - 1
      [low + k, low - k, low * k, k + low, k - low, k * low, part * k, k - part].each do |value|
        assert value.numbers.zip(Asobi::Sums.numbers(low, value.sum)).all? { |a, b| a.eql?(b) }, value.code
      end
    end
  end

  def test_a_sum_is_frozen_data
    SUMS.each do |code, (sum, data)|
      value = sum.call(low)
      assert_instance_of Asobi::Value, value
      assert_equal ["music", ["low"], data], [value.source, value.args, value.sum], code
      assert Ractor.shareable?(value.sum), "#{code}: frozen all the way in"
      assert value.frozen?
      assert_equal low.reaction, value.reaction, "what it follows is the same"
    end
    assert_nil low.sum
    assert_equal [:+, 0.25, :v], (1/4r + low).sum, "Ruby's other numbers as a Float"
  end

  def test_the_same_writing_is_the_same_value
    SUMS.each do |code, (sum, data)|
      value = sum.call(low)
      assert_equal value, sum.call(low), code
      assert_equal value.hash, sum.call(low).hash, code
      refute_equal value, sum.call(high), code
      written = Asobi::Value.new(source: "music", args: ["low"], sum: data)
      assert_equal [value, value.numbers, value.steps], [written, written.numbers, written.steps], code
    end
    refute_equal low * 2, low * 3
    refute_equal low * 2, 2 * low, "== is as it was written"
    refute_equal low, low * 1
    assert_equal low, +low
    refute low == 0.5
    refute 0.5 == low, "== is no question Ruby has to answer about the number"
    assert_equal 1, [low * 2, low * 2].uniq.size
    assert_equal Asobi::Value.new(source: "music", args: ["low"]), low
  end

  # What the errors show, and what the live view compares.
  def test_code_reads_as_the_same_value_again
    SUMS.each do |code, (sum, _)|
      value = sum.call(low)
      assert_equal code, value.code
      assert_equal value, eval(value.code), code
    end
    [on_beat * 2 - 1, on_beat(:music) / 2, by(:slider, "trail length") ** 2, by(:music, bands: 4)[2] * 3, when_pressed("1", toggle: true) + 1,
     by(:osc, "/note", in: 0..127) * 40, on_osc("/kick").abs, by(:mouse_x).clamp(0.25..), low.clamp(..0.5), low.clamp(0...1),
     low * 1e-7, 1e20 * low].each do |value|
      assert_equal value, eval(value.code), value.code
    end
    assert_equal "by(:mouse_x).clamp(0.25, nil)", by(:mouse_x).clamp(0.25..).code
  end

  def test_inspect_is_short
    {
      10 + low * 40 => "10 + music low * 40",
      (by(:slider, :size) + 1).abs => '(slider "size" + 1).abs',
      -on_beat => "-beat mic",
      on_beat.abs => "(beat mic).abs"
    }.each do |value, shown|
      assert_equal "#<asobi value: #{shown}>", value.inspect
      assert_equal value.inspect, "#{value}"
    end
  end

  # Between two of the 61 places a sum may be no number (it is not looked at
  # when it is written): it is that of the nearest place then.
  def test_a_sum_is_always_a_number_wherever_it_is_asked
    steep = 1 / (low - 0.508)
    assert_predicate steep.at(0.508), :finite?
    assert_equal steep.numbers[30], steep.at(0.508)
    root = ((low - 0.508)**2 - 1e-6)**0.5
    assert_equal root.numbers[30], root.at(0.508), "the root of a number below 0"
  end

  # --- the teaching errors -------------------------------------------------------

  def taught(klass, *parts, ja:, &)
    e = assert_raises(klass, &)
    parts.each { assert_includes e.message, _1 }
    e = in_language(:ja) { assert_raises(klass, &) }
    assert_includes e.message, ja
    parts.grep(/\(/).each { assert_includes e.message, _1, "the same code in both languages" }
  end

  def test_one_number_follows_one_value
    {
      -> { low * 10 + high * 10 } => "by(:music, :low) * 10 + by(:music, :high) * 10",
      -> { low - high } => "by(:music, :low) - by(:music, :high)",
      -> { low * (high + 1) } => "by(:music, :low) * (by(:music, :high) + 1)",
      -> { (low + 1) / (high + 1) } => "(by(:music, :low) + 1) / (by(:music, :high) + 1)",
      -> { low**high } => "by(:music, :low) ** by(:music, :high)"
    }.each do |write, got|
      taught(ArgumentError, got, "circle(by(:music, :low) * 40).move(up: by(:music, :high) * 40)",
             ja: "1つの数が追える値は1つです（いまは #{got} に2つあります）", &write)
    end
    taught(ArgumentError, "by(:slider, :a) + by(:slider, :b)", ja: "値ごとに言葉を分けてください") { by(:slider, :a) + by(:slider, :b) }
    assert_equal [:+, :v, [:*, :v, 2]], (by(:slider, :a) + by(:slider, "a") * 2).sum, "one name is one slider"
  end

  def test_sums_are_for_numbers
    circle = Asobi.circle(radius: 5)
    {
      -> { low * "2" } => 'by(:music, :low) * "2"',
      -> { low - nil } => "by(:music, :low) - nil",
      -> { low + circle } => "by(:music, :low) + #<Asobi::Circle>",
      -> { (low + 1) * :big } => "(by(:music, :low) + 1) * :big",
      -> { low + [1, 2] } => "by(:music, :low) + [1, 2]",
      -> { low * Float::NAN } => "by(:music, :low) * NaN",
      -> { low / Float::INFINITY } => "by(:music, :low) / Infinity",
      -> { Complex(1, 2) + low } => "(1+2i) + by(:music, :low)",
      -> { low + Array.new(1000, 1) } => "by(:music, :low) + [1, 1, 1"
    }.each do |write, got|
      taught(TypeError, got, "circle(10 + by(:music, :low) * 40)", ja: "値と計算できるのは数だけです（いまは #{got}", &write)
      assert_operator assert_raises(TypeError) { write.call }.message.size, :<, 300
    end
  end

  def test_ruby_cannot_know_the_number_now
    {
      -> { low > 0.5 } => "by(:music, :low) > 0.5",
      -> { low <= 0.5 } => "by(:music, :low) <= 0.5",
      -> { 0.5 < low * 2 } => "0.5 < by(:music, :low) * 2",
      -> { [low, 0.5].max } => "by(:music, :low)",
      -> { [0.5, low].min } => "by(:music, :low)",
      -> { [low, high].sort } => "<=>",
      -> { low.between?(0, 0.5) } => "by(:music, :low).between?(0, 0.5)",
      -> { low.round } => "by(:music, :low).round",
      -> { (low * 9).round(1) } => "(by(:music, :low) * 9).round(1)",
      -> { low.to_i } => "by(:music, :low).to_i",
      -> { low % 2 } => "by(:music, :low) % 2",
      -> { 7 % low } => "7 % by(:music, :low)",
      -> { 7.divmod(low) } => "7.divmod(by(:music, :low))",
      -> { 7.fdiv(low + 1) } => "7.fdiv(by(:music, :low) + 1)",
      -> { low.zero? } => "by(:music, :low).zero?",
      -> { Float(low) } => "by(:music, :low).to_f"
    }.each do |write, got|
      taught(TypeError, got, "by(:music, :low).clamp(0.5, 1)", "star.fade(from: 0, to: 1).by(by(:music, :low))",
             ja: "いまの数を取り出したりできません", &write)
    end
    (Asobi::Sums::COMPARING + Asobi::Sums::ASKING).each { |word| assert_raises(TypeError, word.to_s) { low.public_send(word, 1) } }
  end

  def test_nothing_divides_by_0
    {
      -> { 10 / low } => ["10 / by(:music, :low)", 0],
      -> { low / 0 } => ["by(:music, :low) / 0", 0],
      -> { 1 / (low * 2 - 1) } => ["1 / (by(:music, :low) * 2 - 1)", 0.5],
      -> { low / (1 - low) } => ["by(:music, :low) / (1 - by(:music, :low))", 1],
      -> { low**-1 } => ["by(:music, :low) ** -1", 0]
    }.each do |write, (got, v)|
      taught(ZeroDivisionError, got, "10 / (1 + by(:music, :low))", ja: "#{got} は、by(:music, :low) が #{v} のとき 0 で割ることになります", &write)
      assert_includes assert_raises(ZeroDivisionError) { write.call }.message, "divides by 0 when by(:music, :low) is #{v},"
    end
  end

  def test_a_sum_is_a_number_everywhere
    {
      -> { (low - 1)**0.5 } => ["(by(:music, :low) - 1) ** 0.5", 0],
      -> { (0.5 - low)**0.5 } => ["(0.5 - by(:music, :low)) ** 0.5", 0.52],
      -> { low * 1e308 * 100 } => ["by(:music, :low) * 1.0e+308 * 100", 0.033],
      -> { low * 10**400 } => ["by(:music, :low) * 1000", 0]
    }.each do |write, (got, v)|
      taught(ArgumentError, got, "(by(:music, :low) - 0.5).clamp(0, 1) ** 0.5", ja: "by(:music, :low) が #{v} のとき数になりません", &write)
      assert_operator assert_raises(ArgumentError) { write.call }.message.size, :<, 400
    end
  end

  def test_clamp_keeps_between_two_numbers
    assert_equal low.clamp(0, 0.5), low.clamp(0..0.5)
    assert_equal [0.25, 0.5, 0.75], [0, 0.5, 1].map { low.clamp(0.25, 0.75).at(_1) }
    assert_equal [0.25, 0.5, 1.0], [0, 0.5, 1].map { low.clamp(0.25..).at(_1) }
    {
      -> { low.clamp(30, 0) } => "by(:music, :low).clamp(30, 0)",
      -> { (low * 9).clamp(5) } => "(by(:music, :low) * 9).clamp(5)",
      -> { low.clamp } => "by(:music, :low).clamp()",
      -> { low.clamp(nil, nil) } => "by(:music, :low).clamp(nil, nil)",
      -> { low.clamp("a", "b") } => 'by(:music, :low).clamp("a", "b")',
      -> { low.clamp(0, high) } => "by(:music, :low).clamp(0, by(:music, :high))",
      -> { low.clamp(0, 1, 2) } => "by(:music, :low).clamp(0, 1, 2)"
    }.each do |write, got|
      taught(ArgumentError, got, "(by(:music, :low) * 40).clamp(0, 30)", ja: "clamp には、いちばん小さい数といちばん大きい数を、この順に", &write)
    end
  end

  # x = x * x doubles the sum every time round: it is told so long before it
  # fills the memory. (Forty times round would be a million million steps.)
  def test_a_sum_that_doubles_is_stopped
    e = assert_raises(ArgumentError) do
      x = low
      40.times { x = 3.7 * x * (1 - x) }
    end
    assert_includes e.message, "more than 1,000 steps"
    in_language(:ja) do
      e = assert_raises(ArgumentError) { 40.times.inject(low) { |x, _| x * x } }
      assert_includes e.message, "by(:music, :low) の計算が長すぎます（1,000 回まで"
    end
    long = 1000.times.inject(low) { |x, _| x + 1 }
    assert_equal [1000, 1000.0], [long.steps, long.at(0)]
    assert_equal long, eval(long.code)
  end

  def test_the_error_is_on_the_line_of_the_sum
    {
      "size = low * 10 + high * 10" => "One number can follow one value",
      "size = 10 / low" => "divides by 0",
      "size = (low - 1) ** 0.5" => "is no number",
      "size = low.round" => "can't compare it",
      "size = low * '2'" => "Only numbers go into a sum",
      "size = low.clamp(3, 1)" => "clamp keeps a value"
    }.each do |line, said|
      reel = Asobi::Sketch.run("low = by(:music, :low)\nhigh = by(:music, :high)\n#{line}\nshow circle(5)\n", name: "play.rb")
      assert_match(/\Aplay\.rb:3  .*#{Regexp.escape(said)}/, reel["error"], line)
    end
  end

  # --- a value that goes out over OSC (test/sending_test.rb) ----------------------

  # The browser sends the value itself, from 0 to 1; Ruby works the sum out.
  def test_a_sum_goes_out_over_osc
    Asobi.send_osc "/cutoff", by(:slider, :cutoff) * 70 + 60
    sent = Asobi::Sketch.sends.first
    assert_equal [60.0, 95.0, 130.0], [0, 0.5, 1].map { sent.filled([_1]).first }
    assert_equal 'send_osc "/cutoff", by(:slider, :cutoff) * 70 + 60', sent.code
    assert_equal '["/cutoff",{"turn":"value","slider":"cutoff"}]', sent.to_json, "the browser gets no sum"
    Asobi.send_osc "/xy", by(:mouse_x) * 2, 7, 1 - by(:mouse_y)
    assert_equal [0.5, 7, 0.25], Asobi::Sketch.sends.last.filled([0.25, 0.75])
    note = Asobi.circle(5).pulse.when_clicked.sending("/note", 40 + by(:mouse_x) * 40)
    assert_equal [60.0], note.sent.filled([0.5])
  end

  # A colour that changes is no number to send.
  def test_a_colour_does_not_go_out
    colour = Asobi.hsl(by(:mouse_x) * 360, 90, 60)
    [-> { Asobi.send_osc("/a", colour) }, -> { Asobi.circle(5).pulse.when_clicked.sending("/a", colour) }].each do |write|
      e = assert_raises(ArgumentError) { write.call }
      assert_includes e.message, "can send up to 8 things after the address, each a number"
      assert_includes e.message, "You gave hsl(by(:mouse_x) * 360, 90, 60)."
    end
  end

  # What a save compares, to send only what changed.
  def test_a_changed_sum_is_another_sending
    one, same, other = [2, 2, 3].map { |k| Asobi::Sending.of(:change, "/a", [low * k]) }
    assert_equal one, same
    refute_equal one, other
  end

  # The line the error shows works as it is written (it needs the sums).
  def test_the_example_of_send_osc_works
    e = assert_raises(ArgumentError) { Asobi.send_osc("/a", 5) }
    example = e.message[/like (send_osc .+? \+ 60)\./, 1]
    assert_equal 'send_osc "/cutoff", by(:slider, :cutoff) * 70 + 60', example
    reel = Asobi::Sketch.run("show circle(5)\n#{example}\n", name: "play.rb")
    assert_nil reel["error"]
    assert_equal [95.0], reel["sends"].first.filled([0.5])
    assert_includes in_language(:ja) { assert_raises(ArgumentError) { Asobi.send_osc("/a", 5) }.message }, example
  end
end
