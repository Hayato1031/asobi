# frozen_string_literal: true

require_relative "test_helper"
require_relative "photo_files"
require "rbconfig"
require "tmpdir"
require "yaml"

# A line that is written wrongly (not a wrong value: test/value_errors_test.rb)
# is told in the words of asobi how to write it, with a line that works
# (Asobi::Writing). What Ruby says is still there where nobody else reads it:
# in the error's own message.
class WritingErrorsTest < Minitest::Test
  include PhotoFiles

  W = Asobi::Writing

  def teardown = Asobi::Sketch.forget

  # What the live view and the playground say about +code+ (nil: nothing).
  def told(code) = Asobi::Sketch.run("#{code}\n", name: "a.rb")["error"]&.delete_prefix("a.rb:1  ")

  def assert_told(ja, en, code)
    assert_equal en, told(code), code
    in_language(:ja) { assert_equal ja, told(code), code }
  end

  # --- too many, too few ----------------------------------------------------

  def test_too_many_numbers
    assert_told "circle に渡せるのは半径 1 つです（いまは 3 つ）。場所は後ろに move で書きます。例：circle(20).move(right: 100, down: 100)",
                "circle takes one number, its radius, and you gave 3. Where it goes comes after it, with move, " \
                "like circle(20).move(right: 100, down: 100)", "show circle(100, 100, 20)"
    assert_told "line に渡せるのは長さ 1 つです（いまは 4 つ）。点と点を結ぶなら path を使います。例：path([0, 0], [100, 100])",
                "line takes one number, its length, and you gave 4. To join points, use path, like path([0, 0], [100, 100])",
                "show line(0, 0, 100, 100)"
    assert_told "move の数には、向きの名前を付けてください（いまは名前なしで 2 つ）。例：circle.move(right: 10, down: 20)",
                "move needs the direction of each number by name (you gave 2 without one), like circle.move(right: 10, down: 20)",
                "show circle.move(10, 20)"
    assert_told "scale に渡せるのは倍率 1 つです（いまは 2 つ）。横と縦を別々に変えるなら、width: と height: を書きます。" \
                "例：circle.scale(width: 2, height: 3)",
                "scale takes one number, how many times bigger, and you gave 2. To stretch it, name the width and the height, " \
                "like circle.scale(width: 2, height: 3)", "show circle.scale(2, 3)"
    assert_told "in_ring に渡せるのは半径 1 つです（いまは 2 つ）。いくつ並べるかは、前に repeat で書きます。例：circle.repeat(6).in_ring(40)",
                "in_ring takes one number, the radius, and you gave 2. How many there are is said before it, with repeat, " \
                "like circle.repeat(6).in_ring(40)", "show circle.in_ring(40, 6)"
    assert_told "show に渡せるのは絵 1 つです（いまは 2 つ）。重ねるなら +、横に並べるなら beside でつなぎます。" \
                "例：show circle + square、show circle.beside(square)",
                "show takes one picture, and you gave 2. Put one on the other with +, or side by side with beside, " \
                "like show circle + square or show circle.beside(square)", "show circle, square"
    assert_told "mirror には何も渡しません（いまは 1 つ）。例：heart.mirror",
                "mirror needs nothing in its ( ), and you gave 1. Write it like heart.mirror", "show star.mirror(:x)"
  end

  # The same word on a motion, on a picture that follows a value, in a block,
  # in a method, in a class, and called on Asobi.
  def test_wherever_the_word_is_called
    in_language(:ja) do
      ["show circle.spin.in_ring(40, 6)", "show circle.repeat(3).in_ring(40, 6)", "show circle(by(:mouse_x) * 9).in_ring(40, 6)",
       "show [1].map { circle.in_ring(40, 6) }", "def ring_of(one) = one.in_ring(40, 6); show ring_of(circle)",
       "class Eye; include Asobi::Art; def to_art = circle.in_ring(40, 6); end; show Eye.new",
       "class Eye; include Asobi::Art; def to_art = circle; end; show Eye.new.in_ring(40, 6)",
       "show circle.animate { |c, t| c.in_ring(40, 6) }"].each do |code|
        assert told(code).start_with?("in_ring に渡せるのは半径 1 つです（いまは 2 つ）。"), "#{code}: #{told(code)}"
      end
      assert told("show Asobi.circle(1, 2)").start_with?("circle に渡せるのは半径 1 つです（いまは 2 つ）。")
    end
  end

  def test_nothing_where_something_has_to_be
    assert_told "show の後ろに、見せる絵を書いてください。例：show circle", "show needs a picture to show, like show circle", "show"
    assert_told "save の後ろに、ファイルの名前を書いてください。例：circle.save(\"circle.svg\")",
                "save needs the name of a file, like circle.save(\"circle.svg\")", "circle.save"
    assert_told "play の後ろに、曲のファイルの名前を書いてください。例：play \"song.mp3\"",
                "play needs the name of a song file, like play \"song.mp3\"", "play"
    assert_told "beside の後ろに、相手の絵を書いてください。例：circle.beside(square)",
                "beside needs the other picture, like circle.beside(square)", "show circle.beside"
    assert_told "by の後ろに、何に合わせるかを書いてください。例：circle.pulse.by(:mouse_x)",
                "by needs what to follow, like circle.pulse.by(:mouse_x)", "show circle.pulse.by"
  end

  # --- a name the word has not ------------------------------------------------

  def test_names_from_elsewhere
    assert_told "spin に speed: はありません。かわりに every: に 1 回の秒数を書きます（小さいほど速い。拍で数えるなら beats:）。例：star.spin(every: 2)",
                "spin has no speed:. Use every: for how many seconds one round takes, less is faster (beats: counts them in beats), " \
                "like star.spin(every: 2)", "show circle.spin(speed: 2)"
    assert_told "pulse に duration: はありません。かわりに every: に 1 回の秒数を書きます（拍で数えるなら beats:）。例：circle.pulse(every: 2)",
                "pulse has no duration:. Use every: for how many seconds one round takes (beats: counts them in beats), " \
                "like circle.pulse(every: 2)", "show circle.pulse(duration: 2)"
    assert_told "circle に size: はありません。かわりに radius: を使います。例：circle(radius: 20)",
                "circle has no size:. Use radius:, like circle(radius: 20)", "show circle(size: 10)"
    assert_told "circle に color: はありません。色は後ろに colored で付けます。例：circle(20).colored(:red)",
                "circle has no color:. Its colour comes after it, with colored, like circle(20).colored(:red)", "show circle(10, color: :red)"
    assert_told "show に background: はありません。かわりに on: を使います。例：show circle, on: :black",
                "show has no background:. Use on:, like show circle, on: :black", "show circle, background: :black"
    { "circle.move(x: 10)" => "right:", "circle.move(y: 10)" => "down:", "circle.scale(x: 2)" => "width:", "rect(length: 20)" => "width:", "circle.scale(y: 2)" => "height:",
      "circle.repeat(6).in_row(space: 5)" => "gap:", "star.sway(angle: 20)" => "by:", "rect(size: 20)" => "width: と height:",
      "circle.fade(out: 1)" => "from: と to:", "circle.repeat(6).in_grid(cols: 3)" => "columns:", "ring(20, width: 4)" => "thickness:",
      "circle.pulse(scale: 2)" => "to:", "circle.repeat(6).in_spiral(gap: 5)" => "spacing:", "square(width: 5)" => "size:" }.each do |code, name|
      in_language(:ja) { assert_includes told("show #{code}"), "はありません。かわりに #{name} を使います。例：", code }
    end
    %w[font_weight fontWeight bold thickness].each { |name| assert_includes told("show text(\"a\", #{name}: 700)"), "text has no #{name}:. Use weight:, like text(\"hello\", weight: :bold)" }
    %w[letter_spacing letterSpacing tracking kerning].each { |name| assert_includes told("show text(\"a\", #{name}: 3)"), "text has no #{name}:. Use spacing:, like text(\"hello\", spacing: 4)" }
    in_language(:ja) do
      assert_includes told("show circle(10, x: 50)"), "場所は後ろに move で書きます。例：circle(20).move(right: 10)"
      assert_includes told("show star.rotate(45, every: 2)"), "動かし続けるなら、動きの言葉を使います。例：star.spin(every: 2)"
      assert_includes told("show circle.repeat(6).in_ring(40, start: 90)"), "向きは後ろに rotate で付けます。"
      assert_includes told("show circle.scale(by: 2)"), "何倍かは、名前を付けずにそのまま書きます。例：circle.scale(2)"
    end
  end

  # The nearest of its names, when one is near; else all it takes.
  def test_a_slip_in_a_name_and_a_name_from_nowhere
    assert_told "spin に clockwis: はありません（clockwise: のことですか？）。例：star.spin(clockwise: false)",
                "spin has no clockwis: (did you mean clockwise:?). Write it like star.spin(clockwise: false)", "show star.spin(clockwis: true)"
    assert_told "spin に foo: はありません。使えるのは every:, beats:, clockwise:, ease: です。例：star.spin(every: 2)",
                "spin has no foo:. It takes every:, beats:, clockwise:, ease:, like star.spin(every: 2)", "show star.spin(foo: 3, bar: 4)"
    in_language(:ja) { assert_includes told("show circle, crtt: true"), "（crt: のことですか？）。例：show circle, crt: true" }
    # A word of its own is no slip: a gain is not a grain, a weight not a height.
    refute_match(/did you mean/, told("show circle, gain: 2"))
    refute_match(/did you mean/, told("show wave(weight: 2)"))
  end

  # --- a word of pictures on something that is none ---------------------------

  def test_a_list_and_a_number_become_a_picture_first
    assert_told "in_row は絵の言葉です。[ ] や map でできた並びは、先に .to_art で絵にしてください。例：[circle, square].to_art.in_row",
                "in_row is a word for pictures. Turn a list (from [ ] or map) into a picture first, with .to_art, " \
                "like [circle, square].to_art.in_row", "show [circle, square].in_row"
    assert_told "in_row は絵の言葉で、数には付けられません。3 個並べるなら、repeat か、map と .to_art を使います。" \
                "例：circle.repeat(3).in_row、3.times.map { circle }.to_art.in_row",
                "in_row is a word for pictures, not for a number. To make 3 of them use repeat, or map and .to_art, " \
                "like circle.repeat(3).in_row or 3.times.map { circle }.to_art.in_row", "show 3.times { circle }.in_row"
    { "3.times.map { circle }.in_ring(40)" => "[circle, square].to_art.in_ring(40)",
      "[circle, square].colored(:red)" => "[circle, square].to_art.colored(:red)",
      "[circle].in_row(gap: 3)" => "[circle, square].to_art.in_row(gap: 3)", "[circle].in_row(3, 4, 5)" => "[circle, square].to_art.in_row(5)",
      "(1..5).in_row" => "(1..5).to_art.in_row", "5.spin" => "5.to_art.spin", "2.5.spin(2)" => "2.5.to_art.spin(2)",
      '"hello".spin' => '"hello".to_art.spin', ":hello.colored(:red)" => ":hello.to_art.colored(:red)",
      "({ a: 1 }.spin)" => "{ a: 3, b: 5 }.to_art.spin", "[circle].when_clicked" => "[circle, square].to_art.pulse.when_clicked" }.each do |code, now|
      in_language(:ja) { assert told("show #{code}").end_with?("例：#{now}"), "#{code}: #{told("show #{code}")}" }
      assert_nil told("show(#{now})"), now
    end
  end

  # --- a name nobody knows ------------------------------------------------------

  def test_colours_without_their_sign
    assert_told "red は色の名前です。前に : を付けて書いてください。例：circle.colored(:red)、show circle, on: :red",
                "red is the name of a colour. Write it with : in front, like circle.colored(:red) or show circle, on: :red",
                "show circle.colored(red)"
    in_language(:ja) do
      assert told("show circle.spin, on: black").start_with?("black は色の名前です。")
      assert told("class Eye; def to_art = circle.colored(navy); end; show Eye.new").start_with?("navy は色の名前です。")
      assert_match(/\Agray は asobi 0\.3\.0 でなくなりました。/, told("show circle.colored(gray)")) # as ever
    end
  end

  def test_words_of_p5_and_sonic_pi
    assert_told "asobi に background はありません。背景の色は show の行に on: で書きます。例：show circle, on: :black",
                "asobi has no background. The colour behind the picture goes on the show line, with on:, like show circle, on: :black",
                "background :black; show circle"
    assert_told "asobi に live_loop はありません。動きの言葉は、書くだけでずっとくり返します。例：circle.pulse(beats: 1)",
                "asobi has no live_loop. Motion words go round and round by themselves, like circle.pulse(beats: 1)", "live_loop(:a) { show circle }"
    { "fill(:red)" => "circle.colored(:red)", "no_stroke" => "show circle", "noStroke()" => "show circle", "createCanvas(400, 400)" => "paper: [800, 800]",
      "use_bpm 120" => "bpm 120", "sample :bd_haus" => 'circle.pulse.on_osc("/kick")', "mouseX" => "star.spin.by(:mouse_x)",
      "draw" => "show star.spin", "random(5)" => "circle(rand(5..20))", "stroke(:red)" => "circle.stroke(:red)", "rotate(30)" => "star.rotate(30)" }
      .each { |code, now| in_language(:ja) { assert told("#{code}; show circle").end_with?(now), "#{code}: #{told("#{code}; show circle")}" } }
  end

  def test_on_a_picture
    assert_told "asobi に fill はありません。色は後ろに colored で付けます。例：circle.colored(:red)",
                "asobi has no fill. Its colour comes after it, with colored, like circle.colored(:red)", "show circle.fill(:red)"
    { "circle.color(:red)" => "circle.colored(:red)", "circle.on_click" => "circle.pulse.when_clicked", "circle.shadow" => "circle.shadowed(4)",
      "circle.glow" => "circle.glowing(8)", "circle.x" => "circle.move(right: 10, down: 20)", "circle.spin.speed(2)" => "star.spin(every: 2)",
      "heart.beat" => "circle.pulse(beats: 1)", "circle.star" => "circle + star", "circle.show" => "show circle" }.each do |code, now|
      in_language(:ja) { assert told("show #{code}").end_with?("例：#{now}"), "#{code}: #{told("show #{code}")}" }
    end
    in_language(:ja) { assert told("one = circle; one.x = 10").start_with?("asobi に x はありません。") }
  end

  def test_a_slip_of_the_keyboard
    assert_told "colord という言葉はありません（colored のことですか？）。例：circle.colored(:red)",
                "asobi has no colord (did you mean colored?). Write it like circle.colored(:red)", "show circle.colord(:red)"
    in_language(:ja) do
      assert told("show cirle(20)").start_with?("cirle という言葉はありません（circle のことですか？）。")
      assert told("show rotat(20)").start_with?("rotat という言葉はありません（rotate のことですか？）。")
    end
  end

  def test_a_name_that_is_not_there_yet
    assert_told "dot という名前はまだありません。文字なら \" \" で囲み、絵や数の名前なら先に = で決めてください。例：text(\"dot\")、dot = circle(10)",
                "Nothing is called dot yet. Put a text in quotes, and give a picture or a number its name first, like text(\"dot\") or dot = circle(10)",
                "show dot"
    # A number is what it wants there, and its name is what p5.js has.
    assert_match(/\ANothing is called size yet.* or size = 20\z/, told("show circle(size)"))
    assert_match(/\Aundefined local variable or method .width. for .*Eye/, told("class Eye; def to_art = rect(width, 5); end; show Eye.new"))
    assert_match(/\Aasobi has no size\. The picture fits the screen/, told("size(400, 400)"))
  end

  # Ruby's own suggestion: what is near only in its letters is left out (not
  # for dot, fail for fill), a name of the sketch's own stays.
  def test_what_did_you_mean_suggests
    assert_equal "undefined local variable or method 'flower' for main Did you mean: flowr?", told("flowr = star; show flower").tr("`", "'")
    in_language(:ja) { assert_includes told("def petals(n) = star; show petalz(3)"), "もしかして：petal, petals" }
    error = assert_raises(NameError) { TOPLEVEL_BINDING.eval("nott") }
    assert_empty W.suggestions(error)
    assert W.misleading?(error)
    error = assert_raises(NameError) { TOPLEVEL_BINDING.eval("putss 1") }
    assert_includes W.suggestions(error), :puts
    { "treu" => "true", "nill" => "nil", "nxt" => "next", "brake" => "break" }.each { |slip, word| assert_includes told("show #{slip}"), "Did you mean: #{word}?" }
    %w[tree oil].each { |name| assert_match(/\ANothing is called #{name} yet/, told("show #{name}")) }
  end

  # colors was meant, and so was the Fish's own (private) color: how Ruby says
  # it is what helps, and what asobi has by such a name does not.
  def test_a_name_of_the_sketchs_own_is_no_word_of_asobi
    { "colors = %i[red]; show circle.colored(color.first)" => "Did you mean: colors?", "sizes = [5]; show circle(size)" => "Did you mean: sizes?",
      "ring = 5; show circle.in_ring(rings)" => "Did you mean: ring?",
      "def spins(n) = star.spin(n); show spin(3)" => "Did you mean: spins?", "reds = [:red]; show circle.colored(red)" => "Did you mean: reds?",
      "class Fish; def go = color; def colour = :red; end; show Fish.new.go" => "Did you mean: colour?" }.each do |code, said|
      assert told(code).end_with?(said), "#{code}: #{told(code)}"
    end
    assert_match(/\Ared is the name of a colour/, told("rod = line; show circle.colored(red) + rod"))
    fish = "class Fish; def initialize = @color = :red; attr_reader :size; "
    { "#{fish}private def color = @color; end; show circle.colored(Fish.new.color)" => /\Aprivate method .color. called for .*Fish/,
      "#{fish}private attr_reader :color; end; show circle.colored(Fish.new.color)" => /\Aprivate method .color. called for .*Fish/,
      "#{fish}protected def spin = star; end; show Fish.new.spin" => /\Aprotected method .spin. called for .*Fish/,
      "#{fish}end; Fish.new.size = 5" => /\Aundefined method .size=. for .*Fish/ }.each { |code, said| assert_match said, told(code), code }
    # (star is private in everything, and no name of the sketch's)
    assert_match(/\Astar is not written after a picture/, told("show circle.star"))
  end

  # Names from Ruby's Math, and ways to say it in English.
  def test_more_names_from_elsewhere
    { "circle(20 + sin(1))" => "Use Math.sin, like circle(20 + Math.sin(1) * 5)", "circle(tan(1))" => "Use Math.tan, like circle(20 + Math.tan(1) * 5)",
      "circle.in_circle(40)" => "Use in_ring, like circle.repeat(6).in_ring(40)", "circle.in_line" => "Use in_row, like circle.repeat(5).in_row(5)",
      "circle.with(star)" => "like circle + square" }.each { |code, said| assert told("show #{code}").end_with?(said), told("show #{code}") }
  end

  # For Ruby that is circle((5).spin).
  def test_a_space_before_the_brackets
    assert_told "circle と ( の間に空白があります。空けずに書いてください。例：circle(20).spin",
                "There is a space between circle and ( . Write them together, like circle(20).spin", "show circle (5).spin"
    assert_match(/\Aspin is a word for pictures/, told("show circle((5).spin)"))
  end

  # --- full-width characters ------------------------------------------------------

  def test_a_full_width_space
    assert_told "circle の後ろに全角の空白があります。半角の空白にするか、消してください。例：show circle(10).spin",
                "There is a full-width (Japanese) space after circle. Type a normal one, or none, like show circle(10).spin", "show circle　.spin"
    in_language(:ja) do
      assert told("　show circle").start_with?("show の前に全角の空白があります。")
      assert told("show　circle").start_with?("show と circle の間に全角の空白があります。")
      assert told("show circle\n　").start_with?("a.rb:2  この行に全角の空白があります。")
      assert_equal "dot を決めた行で、dot の後ろに全角の空白があります。半角の空白にしてください。例：dot = circle(10)",
                   told("dot　= circle(5); show dot")
    end
  end

  def test_full_width_signs_letters_and_digits
    assert_told "「spin）」に全角の文字があります。半角で「spin)」と書いてください。例：show circle(10).spin",
                "spin） has full-width (Japanese) characters in it. Type spin) instead, like show circle(10).spin", "show circle.spin）"
    { "show circle（10）" => ["circle（10）", "circle(10)"], "show circle(１０)" => %w[１０ 10], "show text(“hello”)" => %w[“hello” "hello"],
      "show circle.colored(：red)" => %w[：red :red], "show ｃircle" => %w[ｃircle circle], "show circle(5) × 3" => ["×", "*"],
      "＃ まる\nshow circle" => ["＃", "#"],
      # (these are SyntaxErrors)
      "show rect(10，20)" => ["rect(10，20)", "rect(10,20)"], "show rect(10、20)" => ["rect(10、20)", "rect(10,20)"],
      "show circle.move(right: 10）" => ["10）", "10)"], "show circle.move(right: 1, down： 2)" => ["down：", "down:"],
      "show text(\"a b”)" => ["text(\"a b”)", "text(\"a b\")"], "show circle.colored(’#ff0000’)" => ["circle.colored(’#ff0000’)", "circle.colored('#ff0000')"] }.each do |code, (wrote, now)|
      in_language(:ja) { assert_includes told(code), "」に全角の文字があります。半角で「", code }
      assert_match(/#{Regexp.escape(wrote)}.* has full-width/, told(code), code)
      assert_includes told(code), "Type #{now} instead", code
    end
  end

  # Only what is wrong is made narrow: a text keeps its ！ and its “ ”, a name
  # its ２, and a long line is shown from where the mistake is.
  def test_only_what_is_wrong_is_told
    { "show text(\"すごい！\"）" => ["text(\"すごい！\"）", "text(\"すごい！\")"], "show text(\"“はい”と、言う\"）" => ["text(\"“はい”と、言う\"）", "text(\"“はい”と、言う\")"],
      "show text('（１）', size： 20)" => ["size：", "size:"], "花２ = 5; show circle(花２）" => ["circle(花２）", "circle(花２)"],
      "show circle(10） # 丸、１つ" => ["circle(10）", "circle(10)"], "show text(“「春」です”)" => ["“「春」です”", "\"「春」です\""],
      "show circle(2０)" => ["circle(2０)", "circle(20)"], "sizｅ = 20; show circle(size)" => ["sizｅ", "size"] }.each do |code, (wrote, now)|
      assert_includes told(code), "#{wrote} has full-width", code
      assert_includes told(code), "Type #{now} instead", code
    end
    long = "show text(\"#{"ながい文！" * 20}\"）"
    assert_includes told(long), "文！\"） has full-width"
    assert_includes told(long), "文！\") instead"
    assert_operator told(long).size, :<, 160
  end

  # What is Japanese on purpose stays: texts, comments, names.
  def test_japanese_where_it_belongs
    assert_nil told("花 = circle # 丸、（1 つ）\nshow text(\"こんにちは、世界（）　！\") + 花")
    { "show text(\"丸、（1）\"" => /syntax error/, "show circle(10 # 丸（1）" => /syntax error/, "show text(\"丸、（1）)" => /./,
      "花２ = circle; show 花３" => /./ }.each { |code, said| told(code).then { assert_match said, _1; refute_match(/full-width/, _1, code) } }
  end

  # A SyntaxError nobody gives the sketch for (a file that is loaded, irb).
  def test_a_syntax_error_alone
    error = assert_raises(SyntaxError) { eval("x = 1\nrect(10，20)\n", nil, "b.rb") }
    assert_includes W.hint(error), "rect(10，20) has full-width"
    error = assert_raises(SyntaxError) { eval("rect(10", nil, "b.rb") }
    assert_nil W.hint(error)
  end

  # --- the time of animate ------------------------------------------------------

  def test_a_block_that_takes_the_picture_for_the_time
    example = "circle.animate(2) { |picture, t| picture.move(right: t * 100) }"
    assert_told "animate のブロックに入ってくるのは、1 つ目が絵、2 つ目が t（0 から 1）です。例：#{example}",
                "The block of animate gets the picture first and t (from 0 to 1) second, like #{example}",
                "show circle.animate { |t| circle.move(right: t * 100) }"
    ["circle.scale(t * 0.5)", "circle(10 * t)", "circle(0.5 * t)", "circle.scale(t - 1)", "circle(t)", "t < 0.5 ? circle : star", "0.5 < t ? circle : star"]
      .each { |block| assert told("show circle.animate { |t| #{block} }").start_with?("The block of animate gets"), block }
    assert told("show circle.repeat(3).change_each { |t| circle(t * 2.5) }").start_with?("The block of change_each gets")
    # One parameter is right when it is used as the picture it is, and a
    # mistake of another kind keeps its own text.
    assert_nil told("show circle.animate { |c| c.scale(2) }")
    assert_equal 'rotate needs a number for degrees, like rotate(45). You gave "9".', told('show circle.animate { |c, t| c.rotate("9") }')
  end

  def test_a_picture_in_a_message_is_called_a_picture
    assert_told "circle の radius には数を渡してください（いまは 絵）。例：circle(radius: 10)",
                "circle needs a number for radius, like circle(radius: 10). You gave a picture.", "show circle(circle * 100)"
    assert_equal "[a picture, 1, by(:mouse_x)]", Asobi::Check.shown([star, 1, by(:mouse_x)])
    assert_equal "[1, \"a\"]", Asobi::Check.shown([1, "a"])
    assert_operator Asobi::Check.shown([circle] * 1000).size, :<, 120
  end

  # A list may hold itself, and a list in a list as deep as it likes.
  def test_a_list_in_itself_in_a_message
    round = [circle, 1]
    round.unshift(round)
    assert_equal "[[...], a picture, 1]", Asobi::Check.shown(round)
    twice = [circle]
    assert_equal "[[a picture], [a picture], 2]", Asobi::Check.shown([twice, twice, 2])
    deep = 10_000.times.reduce(circle) { |list, _| [list] }
    assert_operator Asobi::Check.shown(deep).size, :<, 40
    assert_equal "[1, [2, [3]]]", Asobi::Check.shown([1, [2, [3]]])
    assert_match(/You gave \[\[\.\.\.\], a picture\]\.\z/, told("a = [circle]; a.unshift(a); show circle(a)"))
  end

  # The block has it right, or has the two the other way round, or takes only one.
  def test_a_block_that_takes_both
    turned = "The block of animate gets the picture first and t"
    ["|t, c| c.move(right: t * 100)", "|c| c.scale(t)", "|c, t| t.move(right: 5)"].each do |block|
      assert told("show circle.animate { #{block} }").start_with?(turned), block
    end
    assert_nil told("show circle.animate { |t| t.move(right: 5) }")
    assert_match(/\Arepeat needs a whole number/, told("show circle.animate { |c, t| c * t }"))
    assert_match(/\Acircle needs a number for radius/, told("ball = circle(3); show circle.animate { |c, t| circle(ball) }"))
    assert_equal "a.rb:2  Nothing is called tt yet. Put a text in quotes, and give a picture or a number its name first, like text(\"tt\") or tt = circle(10)",
                 told("show circle\nshow circle.animate { |c, t| c.scale(tt) }")
  end

  # --- a name the sketch has elsewhere ------------------------------------------------

  def test_a_forgotten_at_sign
    %w[color size width scale gold].each do |name|
      said = told("class Eye; def initialize = @#{name} = 3; def to_art = circle(#{name}); end; show Eye.new")
      assert_match(/\Aundefined local variable or method .#{name}. for .*Eye.*@#{name}/, said)
    end
  end

  def test_a_name_from_outside_a_def
    assert_told "a.rb:2  size は def の外で付けた名前なので、def の中からは見えません。def の ( ) で受け取ってください。例：def dot(size) = circle(size)",
                "a.rb:2  size has its name outside the def, and a def does not see that. Let it take it in its ( ), like def dot(size) = circle(size)",
                "size = 20\ndef dot = circle(size)\nshow dot"
    assert_match(/\Aa.rb:4  coral has its name outside the def/, told("coral = '#ff7f50'\ndef fish\n  c = circle\n  c.colored(coral)\nend\nshow fish"))
    # not there yet, or only in another block: Ruby's own text
    ["show circle(red)\nred = 5", "3.times { |red| circle(red) }\nshow circle(red)", "[[1, 2]].each { |red, n| n }\nshow circle(red)"].each do |code|
      assert_match(/undefined local variable or method .red. for main/, told(code), code)
    end
    assert_match(/red is the name of a colour/, told("x = 5\nshow circle(x).colored(red)"))
  end

  def test_a_name_of_one_or_two_letters_is_near_nothing
    %w[a b o xy].each { |name| assert_match(/\ANothing is called #{name} yet/, told("show circle(#{name})")) }
  end

  def test_a_hash_and_a_list_of_your_own
    assert_match(/\Aundefined method .width. for /, told("size = { width: 40 }; show rect(size.width, 5)"))
    assert_match(/\Awidth is a word for pictures/, told("size = { a: 40 }; show rect(size.width, 5)"))
    assert_match(/\Aundefined local variable or method .width. for .*Grid/, told("class Grid < Array; def draw = width * 2; end; Grid.new.draw"))
  end

  # --- numbers and names in the wrong place -------------------------------------------

  def test_a_number_that_has_no_name
    assert_told "rotate に angle: はありません。数は、名前を付けずにそのまま書きます。例：star.rotate(45)",
                "rotate has no angle:. Write the number without a name, like star.rotate(45)", "show star.rotate(angle: 45)"
    assert_equal "bpm has no tempo:. Write the number without a name, like bpm 120", told("bpm(tempo: 120)")
  end

  def test_a_comma_forgotten_after_the_picture
    assert_told "circle に on: はありません。これは show の行に、カンマ（,）のあとに書きます。例：show circle, on: :black",
                "circle has no on:. It goes on the show line, after a comma, like show circle, on: :black", "show circle on: :black"
    { "show circle.spin paper: [800, 800]" => "paper: [800, 800]", "show circle(10, crt: true)" => "crt: true", "show circle glitch: true" => "glitch: true" }.each do |code, way|
      assert told(code).end_with?("like show circle, #{way}"), told(code)
      assert_nil told("show circle, #{way}")
    end
    assert_equal "line has no width:. How thick it is comes after it, with stroke, like line(40).stroke(width: 3)", told("show line(40, width: 3)")
  end

  # A text of several lines may be Japanese: something else is wrong.
  def test_full_width_characters_that_are_right
    assert_match(/\Aa.rb:2  Nothing is called nam yet/, told("show text(<<~END)\n  これは、\#{nam}の絵です。\nEND"))
    refute_match(/full-width/, told("show text(<<~END).colored(:red\n  こんにちは、世界。\nEND"))
    refute_match(/full-width/, told("show text('一、\n二、\n三').colored(:red"))
    assert_match(/\Aa.rb:2  circle\(10） has full-width/, told("show text('赤、まる')\nshow circle(10）"))
    assert_match(/\A＃ has full-width/, told("＃ 赤い まる を描く"))
  end

  # --- what stays as it is -----------------------------------------------------------

  def test_your_own_methods_and_other_libraries_are_left_alone
    { "def circle(a, b, c) = 1; show circle(1, 2)" => "wrong number of arguments (given 2, expected 3)",
      "def spin(every:) = 1; spin(speed: 1)" => "missing keyword: :every",
      "class Top; def spin(a) = a; end; Top.new.spin" => "wrong number of arguments (given 0, expected 1)",
      "class Top; def spin(every: 1) = 1; end; Top.new.spin(speed: 2)" => "unknown keyword: :speed",
      "class Eye; include Asobi::Art; def spin(a) = a; end; Eye.new.spin" => "wrong number of arguments (given 0, expected 1)",
      "->(a) { a }.call" => "wrong number of arguments (given 0, expected 1)", "[1].first(1, 2)" => "wrong number of arguments (given 2, expected 0..1)",
      "raise ArgumentError, 'unknown keyword: :speed'" => "unknown keyword: :speed",
      "require 'json'; JSON.parse('1', '2', '3', '4')" => /\Awrong number of arguments/,
      "Object.new.fill(:red)" => /\Aundefined method .fill. for /, "class Top; end; Top.new.spin" => /\Aundefined method .spin. for /,
      "class Top; def go = red; end; Top.new.go" => /\Aundefined local variable or method .red. for /,
      "nil.spin" => /\Aundefined method .spin. for nil/, "[1].frist" => /\Aundefined method .frist. for .*first/, "Red" => /\Auninitialized constant/,
      "raise NameError, 'red'" => "red", "Integer('a')" => 'invalid value for Integer(): "a"' }.each do |code, said|
      said.is_a?(Regexp) ? assert_match(said, told(code), code) : assert_equal(said, told(code), code)
    end
  end

  # Wrong inside asobi itself: a mistake of the library, not of the sketch.
  def test_a_call_from_inside_asobi_is_not_taught
    error = assert_raises(ArgumentError) { circle(1, 2) }
    refute_nil W.hint(error)
    places = error.backtrace_locations
    inside = Struct.new(:absolute_path, :path, :base_label).new(places.first.absolute_path, places.first.path, "page")
    error.define_singleton_method(:backtrace_locations) { [places.first, inside, *places.drop(1)] }
    assert_nil W.hint(error)
    error.define_singleton_method(:backtrace_locations) { nil }
    assert_nil W.hint(error)
  end

  # Nothing of the sketch's is asked, and what goes wrong here is never what
  # is said.
  def test_the_hint_calls_nothing_and_hides_nothing
    code = <<~RUBY
      class Odd < BasicObject
        def method_missing(name, *) = ::Kernel.raise("asked for \#{name}")
        def respond_to_missing?(*) = ::Kernel.raise("asked")
      end
      class Loud
        %i[inspect to_s class respond_to? is_a? hash ==].each { |name| define_method(name) { |*| raise "asked for \#{name}" } }
      end
      show [circle].in_ring(Loud.new)
    RUBY
    assert told(code).end_with?("like [circle, square].to_art.in_ring(40)"), told(code)
    assert_nil W.hint(NameError.new("red", :red)), "no receiver"
    assert_nil W.hint(NameError.new(nil))
    assert_nil W.hint(NoMethodError.new("x", :spin, [], receiver: BasicObject.new))
    assert_nil W.hint(ArgumentError.new("\xff wrong number of arguments (given 3, expected 1)"))
    assert_nil W.hint(RuntimeError.new("unknown keyword: :speed"))
    kind = Class.new(ArgumentError) { def message = raise("asked") }
    assert_nil W.hint(kind.new)
  end

  # Nor may one text or one table have its own say (a sketch may raise what is
  # not a StandardError, and the live view would end with it).
  def test_a_text_with_methods_of_its_own_is_not_asked
    %w[SecurityError NotImplementedError SystemStackError NoMemoryError Interrupt].each do |kind|
      odd = "%i[inspect to_s size encode merge transform_values each empty?].each { |m| odd.define_singleton_method(m) { |*| raise #{kind} } }"
      { "odd = +'x'; #{odd}; show [circle].in_ring(odd)" => /\Ain_ring is a word for pictures/,
        "odd = { gap: 5 }; #{odd}; show [circle].in_row(odd)" => /\Ain_row is a word for pictures/,
        "odd = +'x'; #{odd}; show odd.spin" => /\Aspin is a word for pictures/ }.each { |code, said| assert_match said, told(code), code }
    end
    [SecurityError, NotImplementedError, SystemStackError, NoMemoryError].each do |kind|
      error = Class.new(ArgumentError) { define_method(:message) { raise kind } }.new
      assert_nil W.hint(error), kind
    end
  end

  def test_nothing_new_on_rubys_own_objects
    [[], {}, 1, 1.0, "", :a, (1..2)].each { |thing| %i[in_row spin colored].each { |word| refute_respond_to thing, word } }
    refute_respond_to Object.new, :red
    assert_raises(NoMethodError) { [circle].in_row }
  end

  # --- the examples --------------------------------------------------------------------

  # Every text there is: what each word is told about too many and too few,
  # about each of its own names and each name from elsewhere, and what each
  # habit is told.
  def every_text
    names = [*W::KNOWN, *%i[opacity stroke rotation width rows start count delay foo]].uniq
    texts = W::LINES.keys.flat_map do |word|
      own = W.send(:names, word)
      [*own.map { |name| "例：#{W.send(:with, word, name)}" }, *names.filter_map { |name| W.send(:named, word, name) },
       *([W.send(:counted, word, 9, 0, W::TAKES[word].first.empty? ? 0 : 1)] if W::TAKES.key?(word)),
       *([W.send(:counted, word, 0, 1, 1)] if W::NEEDS.key?(word)), "例：#{W::LINES[word]}"]
    end
    texts += [*W::HABITS, *W::HABITS_AFTER].map { |name, said| W.send(:habit, name, said) }
    texts += W::ALONE.keys.map { |name| "例：#{W.send(:beside, name, [])}" }
    texts += (W::AFTER.keys - [:to_art]).map { |name| "例：[circle, square].to_art#{W.send(:tail, name, [])}" }
    texts += W::SHAPES.map { |shape| Asobi::Messages.text(:write_together, word: shape, example: "#{W::LINES[shape.to_sym]}.spin") }
    texts.compact.uniq
  end

  def test_every_example_runs
    lines = in_language(:ja) { every_text }.flat_map { |text| text[/例：(.*)\z/m, 1].split("、") }.uniq
    english = every_text.reject { _1.start_with?("例：") }.flat_map { |text| text[/.*\blike (.*)\z/m, 1].split(" or ") }.uniq
    assert_empty english - lines, "the same examples in English"
    assert_operator lines.size, :>, 250
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        File.binwrite("cat.jpg", jpg([[RED]]))
        FileUtils.cp(File.expand_path("../examples/reactions/beat.wav", __dir__), "song.mp3")
        lines.each do |line|
          code = line.match?(/\A(?:show|play|bpm|send_osc)\b/) ? "#{line}\nshow circle" : "it = (#{line})\nshow(it.is_a?(Asobi::Art) ? it : circle)"
          code = line if line.start_with?("show")
          assert_nil Asobi::Sketch.run(code)["error"], line
        end
      end
    end
  end

  # The example has the sketch's own numbers only where they are right.
  def test_an_example_never_repeats_what_is_wrong
    { "in_ring(60)" => "in_ring(60)", "in_ring(-1, 2, 3)" => "in_ring(40)", "spin(-1)" => "spin(2)", "spin(0)" => "spin(2)", "spin(every: 3)" => "spin(every: 3)",
      "opacity(50)" => "opacity(0.5)", "in_row(gap: 5)" => "in_row(gap: 5)", "in_row(gap: 'a')" => "in_row(5)", "repeat(2.5)" => "repeat(5)",
      "colored(:rde)" => "colored(:red)", "one_by_one(gap: -1)" => "one_by_one(0.2)", "in_grid(0)" => "in_grid(3)" }.each do |wrote, now|
      said = told("show [circle].#{wrote}")
      assert said.end_with?(".#{now}"), "#{wrote}: #{said}"
      assert_nil told("show #{said[/\blike (.*)/, 1]}")
    end
  end

  # One or two lines at the bottom of the picture, in everyday words.
  def test_the_texts_are_short_and_plain
    in_language(:ja) do
      every_text.each do |text|
        assert_operator text.sub(/例：.*\z/m, "").size, :<=, 90, text
        refute_match(/引数|キーワード|レシーバ|メソッド|配列/, text)
      end
    end
    every_text.each { |text| refute_match(/argument|keyword|receiver|method|array/i, text) }
  end

  # A word that is new in the reference has its line here too.
  def test_every_word_of_the_reference_is_known
    words = YAML.safe_load_file(File.expand_path("../site/data/words.yml", __dir__)).map { _1["word"] }.grep(/\A[a-z_]+\z/)
    assert_empty words.map(&:to_sym) - W::LINES.keys
    keys = Asobi::Messages::TEXTS.keys.grep(/\A(?:write|wide)_/)
    assert_operator keys.size, :>=, 15
  end

  # --- what Ruby prints ------------------------------------------------------------------

  # Under Ruby's own text, also with no locale, and without a "Did you mean"
  # that leads away.
  def test_plain_ruby_prints_the_hint
    lib = File.expand_path("../lib", __dir__)
    { "show circle(1, 2, 3)" => ["wrong number of arguments (given 3, expected 0..1)", "circle takes one number, its radius, and you gave 3."],
      "show star.spin(speed: 2)" => ["unknown keyword: :speed", "spin has no speed:."],
      "show circle.colored(red)" => ["undefined local variable or method", "red is the name of a colour."],
      "show [circle].spin" => ["undefined method", "like [circle, square].to_art.spin"],
      "show circle　.spin" => ["undefined local variable or method", "There is a full-width (Japanese) space after circle."],
      "eval 'circle(10）'" => ["syntax error", "circle(10） has full-width"] }.each do |code, texts|
      ["en_US.UTF-8", "C"].each do |lang|
        Dir.mktmpdir do |dir|
          file = File.join(dir, "a.rb")
          File.write(file, "require \"asobi\"\n#{code}\n", encoding: "UTF-8")
          _, err, status = capture3_utf8({ "ASOBI_LIVE" => "0", "LC_ALL" => nil, "LC_MESSAGES" => nil, "LANG" => lang }, RbConfig.ruby, "-I", lib, file)
          refute status.success?
          texts.each { |text| assert_includes err, text, "#{code} (LANG=#{lang})" }
          refute_includes err, "Did you mean"
        end
      end
    end
  end

  # Ruby 3.2 gives its own words in ASCII-8BIT; with a letter that is not
  # ASCII in them the hint did not go with them, and nothing at all was printed.
  def test_the_hint_goes_with_what_ruby_3_2_gives
    lib = File.expand_path("../lib", __dir__)
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "old.rb"), "class SyntaxError\n  def detailed_message(**options) = super.b\nend\n")
      File.write(File.join(dir, "a.rb"), "require \"asobi\"\neval 'circle(10）'\n", encoding: "UTF-8")
      _, err, = capture3_utf8({ "ASOBI_LIVE" => "0", "LC_ALL" => nil, "LC_MESSAGES" => nil, "LANG" => "C" }, RbConfig.ruby, "-I", lib, "-r", File.join(dir, "old.rb"), File.join(dir, "a.rb"))
      assert_includes err, "syntax error"
      assert_includes err, "circle(10） has full-width"
    end
  end

  # irb shows all of it in the encoding of the message, and Ruby's own words
  # are in plain ASCII: the hint in Japanese was \xE3\x81....
  def test_the_message_is_in_utf_8_for_irb
    error = assert_raises(NoMethodError) { circle.fill(:red) }
    text = error.message
    in_language(:ja) do
      assert_equal [text, Encoding::UTF_8, text.bytes], [error.message, error.message.encoding, error.message.bytes]
      assert_includes error.detailed_message.dup.force_encoding(error.message.encoding), "色は後ろに colored で付けます"
      assert_equal Encoding::BINARY, NameError.new("\xff".b).message.encoding
    end
  end

  # What cannot stand beside the hint (a file in Shift_JIS) stands alone.
  def test_an_error_in_another_encoding_keeps_its_text
    error = NameError.new("undefined local variable or method '（10）'".encode(Encoding::Shift_JIS), :"circle（10）", receiver: TOPLEVEL_BINDING.receiver)
    in_language(:ja) { assert_includes error.detailed_message(highlight: false).b, error.message.b }
  end

  def test_did_you_mean_stays_where_it_helps
    error = assert_raises(NoMethodError) { [1].frist }
    assert_includes error.detailed_message(highlight: false), "Did you mean?  first"
    error = assert_raises(NoMethodError) { circle.grow }
    assert_includes error.detailed_message(highlight: false), "asobi 0.3.0"
    error = assert_raises(ArgumentError) { [1].first(1, 2) }
    assert_equal 1, error.detailed_message(highlight: false, error_highlight: false).lines.size
  end
end
