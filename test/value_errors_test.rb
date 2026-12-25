# frozen_string_literal: true

require_relative "test_helper"

# A value where none can go (0.5.0, DESIGN.md section 18, "教えるエラー"):
# each error says what is wrong and shows a line that runs as it is written.
# What a sum teaches is test/value_sums_test.rb's, what the words teach about
# the numbers a value gives them test/value_words_test.rb's.
class ValueErrorsTest < Minitest::Test
  def low = by(:music, :low)

  def teardown = Asobi::Sketch.forget

  # What the live view and the playground say about a sketch that ends in +line+.
  def told(line) = Asobi::Sketch.run("low = by(:music, :low)\nstar = Asobi.star\n#{line}\n", name: "a.rb")["error"]

  # Ruby's own functions turn what they get into a number themselves, so there
  # the error is Ruby's: "can't convert Asobi::Value into Float".
  def test_a_value_in_rubys_own_functions
    text = "by(...) is a number that keeps changing while the picture plays, so Ruby's own words, such as Math.sin, " \
           "can't take it. Work with + - * / **, abs and clamp, like circle(10 + by(:music, :low) * 40). " \
           "To go back and forth, use a word that moves with the clock (sway, animate)."
    ["show circle(20 + Math.sin(low) * 10)", "show circle(Math.atan2(1, low * 2))", "show star.rotate(rand(low))",
     "show [1, 2][low]", "show star.colored(:red) if Math.sqrt(hsl(low * 9))"].each do |line|
      assert_equal "a.rb:3  #{text}", told(line)
    end
    in_language(:ja) do
      assert_equal "a.rb:3  by(…) の数は、絵が動いている間ずっと変わるので、Ruby の Math.sin などには渡せません。" \
                   "計算に使えるのは + - * / ** と abs と clamp です。例：circle(10 + by(:music, :low) * 40)。" \
                   "行ったり来たりさせるなら、時計で動く言葉（sway・animate）を使ってください。",
                   told("show circle(20 + Math.sin(low) * 10)")
    end
    assert_nil told("show circle(10 + by(:music, :low) * 40)")
  end

  # A motion or a reaction there is a picture, not the number it follows.
  def test_a_picture_in_rubys_own_functions
    text = "A picture is not a number, also when it moves or reacts, so Ruby's own words, such as Math.sin, " \
           "can't take it. The time an animate block gets is a number, " \
           "like star.animate(2) { |s, t| s.move(up: Math.sin(t * 6.28) * 20) }"
    ["show circle(Math.sin(star.spin))", "show circle(Math.sin(star.spin.by(low)))", "show circle(Math.sin(circle(low * 9)))",
     "show circle(Math.sin(star))"].each { |line| assert_equal "a.rb:3  #{text}", told(line) }
    in_language(:ja) do
      assert_equal "a.rb:3  絵は（動く絵や、反応する絵も）数ではないので、Ruby の Math.sin などには渡せません。" \
                   "animate のブロックが受け取る時間 t は数なので、計算に使えます。" \
                   "例：star.animate(2) { |s, t| s.move(up: Math.sin(t * 6.28) * 20) }", told("show circle(Math.sin(star.spin))")
    end
    assert_nil told("show star.animate(2) { |s, t| s.move(up: Math.sin(t * 6.28) * 20) }")
  end

  # Plain ruby and irb print it under Ruby's own line.
  def test_what_ruby_prints_has_the_hint_under_its_own_line
    error = assert_raises(TypeError) { Math.sin(low) }
    own, *hint = error.detailed_message(highlight: false, error_highlight: false).lines(chomp: true)
    assert_equal ["can't convert Asobi::Value into Float (TypeError)"], [own]
    assert_match(/\Aby\(\.\.\.\) is a number that keeps changing/, hint.last)
  end

  def test_every_other_type_error_stays_rubys_own
    { 'Math.sin("a")' => "can't convert String into Float", "Math.sin(nil)" => "can't convert nil into Float",
      "[1][Object.new]" => "no implicit conversion of Object into Integer",
      'raise TypeError, "Asobi::Nothing into Float"' => "Asobi::Nothing into Float" }.each do |line, said|
      assert_equal "a.rb:3  #{said}", told(line)
    end
    odd = TypeError.new("\xff Asobi::Value into Float")
    assert_nil Asobi::InMath.hint(odd), "a message that can't be read"
  end
end
