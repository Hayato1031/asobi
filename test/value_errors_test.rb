# frozen_string_literal: true

require_relative "test_helper"

# A value where none can go (0.5.0, DESIGN.md section 18, "教えるエラー"):
# each error says what is wrong and shows a line that runs as it is written.
# What a sum teaches is test/value_sums_test.rb's, what the words teach about
# the numbers a value gives them test/value_words_test.rb's.
class ValueErrorsTest < Minitest::Test
  def low = by(:music, :low)

  def teardown = Asobi::Sketch.forget

  # What the live view and the playground say about a sketch that ends in
  # +line+ (nil: nothing is wrong), where low is a value and flower and dots
  # are pictures.
  def told(line) = Asobi::Sketch.run(<<~RUBY, name: "a.rb")["error"]
    flower, dots = petal(50, 20).repeat(6).in_fan, circle(3).repeat(5).in_row
    low = by(:music, :low)
    #{line}
  RUBY

  # Every place that says how many, with N for the number: the word and the
  # name of what it takes.
  COUNTS = {
    "show star.repeat(N)" => %w[repeat times], "show star.repeat(times: N)" => %w[repeat times], "show star * N" => %w[repeat times],
    "show polygon(N)" => %w[polygon sides], "show polygon(sides: N, radius: N)" => %w[polygon sides],
    "show star(N)" => %w[star points], "show star(points: N)" => %w[star points],
    "show wave(waves: N)" => %w[wave waves], "show wave(N, N, N)" => %w[wave waves],
    "show star.kaleidoscope(N)" => %w[kaleidoscope slices], "show star.spin.kaleidoscope(slices: N)" => %w[kaleidoscope slices],
    "show star.trail(N)" => %w[trail count], "show star.spin.trail(count: N)" => %w[trail count],
    "show dots.in_grid(N)" => %w[in_grid columns], "show dots.in_grid(columns: N, gap: N)" => %w[in_grid columns],
    "show dots.first(N)" => %w[first count], "show dots.last(N)" => %w[last count], "show dots.take(N)" => %w[take count],
    "show dots.drop(N)" => %w[drop count], "by(:music, bands: N)" => %w[by bands]
  }.freeze

  # Every place that says how long.
  TIMES = {
    "show star.spin(N)" => %w[spin every], "show star.spin(every: N)" => %w[spin every], "show star.spin(beats: N)" => %w[spin beats],
    "show star.pulse(every: N)" => %w[pulse every], "show star.sway(beats: N)" => %w[sway beats],
    "show star.orbit(every: N)" => %w[orbit every], "show star.fade(every: N)" => %w[fade every],
    "show star.flash(every: N)" => %w[flash every], "show star.bounce(every: N)" => %w[bounce every],
    "show star.drift(up: 9, every: N)" => %w[drift every], "show star.shift_color(:red, every: N)" => %w[shift_color every],
    "show star.animate(N) { |s, _t| s }" => %w[animate every], "show star.animate(beats: N) { |s, _t| s }" => %w[animate beats],
    "show Asobi.motion(N) { circle }" => %w[motion every], "show star.spin(every: beats(N))" => %w[beats count],
    "show dots.pulse.one_by_one(N)" => %w[one_by_one gap], "show dots.pulse.one_by_one(gap: N)" => %w[one_by_one gap],
    "show star.trail(gap: N)" => %w[trail gap], "show star.spin.trail(3, gap: N)" => %w[trail gap],
    "show star.spin.at(N)" => %w[at seconds], "star.spin.frames(fps: N)" => %w[frames fps]
  }.freeze

  # The numbers that stay the same: of the motion words, of the words that
  # answer a number, and of the settings.
  FIXED = {
    "show star.pulse(to: N)" => %w[pulse to], "show star.pulse(width: N)" => %w[pulse width], "show star.sway(by: N)" => %w[sway by],
    "show star.orbit(N)" => %w[orbit radius], "show star.fade(to: N)" => %w[fade to], "show star.fade(from: N, to: 1)" => %w[fade from],
    "show star.flash(from: N)" => %w[flash from], "show star.bounce(height: N)" => %w[bounce height],
    "show star.drift(right: N)" => %w[drift right], "show circle(noise(N) * 9)" => %w[noise x], "show circle(noise(1, N) * 9)" => %w[noise y],
    "show star, grain: N" => %w[grain grain], "show star, paper: [N, 100]" => %w[paper width], "show star, paper: [100, N]" => %w[paper height],
    "star.to_svg(paper: [N, N])" => %w[paper width], "star.to_svg(margin: N)" => %w[to_svg margin], 'play "beat.wav", volume: N' => %w[play volume]
  }.freeze

  def test_how_many_is_settled_when_ruby_makes_the_picture
    each_place(COUNTS) do |place, word, name, given|
      assert_equal "a.rb:3  How many there are is settled when Ruby makes the picture, so a value can't change it. You gave #{word} " \
                   "#{given} for #{name}. To bring pictures in and out, fade them, " \
                   "like dots.fade(from: 0, to: 1).by(:music, :low)", told(place), place
      in_language(:ja) do
        assert_equal "a.rb:3  数を増やしたり減らしたりは、絵を作るとき（Ruby の側）に決まるので、値では変えられません" \
                     "（いまは #{word} の #{name} が #{given}）。出したり消したりするなら、濃さを値に合わせます。" \
                     "例：dots.fade(from: 0, to: 1).by(:music, :low)", told(place), place
      end
    end
  end

  def test_how_long_is_settled_when_ruby_makes_the_picture
    each_place(TIMES) do |place, word, name, given|
      assert_equal "a.rb:3  How long a motion takes is settled when Ruby makes the picture, so a value can't change it. You gave #{word} " \
                   "#{given} for #{name}. Let the value move the motion itself, like star.spin.by(:music, :low)", told(place), place
      in_language(:ja) do
        assert_equal "a.rb:3  動きの1回の長さは、絵を作るとき（Ruby の側）に決まるので、値では変えられません" \
                     "（いまは #{word} の #{name} が #{given}）。動きそのものを、値で進めてください。" \
                     "例：star.spin.by(:music, :low)", told(place), place
      end
    end
    Dir.mktmpdir do |dir|
      path = File.join(dir, "a.html")
      assert_includes told("star.spin.save(#{path.inspect}, fps: low)"), "You gave save by(:music, :low) for fps."
      refute File.exist?(path)
    end
  end

  # A motion follows a plain value with one by, not by(by(...)), and that is
  # the same part. (For a sum, a band or a beat there is no shorter way.)
  def test_the_examples_say_by_once
    moving = star.spin
    {
      "by(:music, :low)" => nil, "by(:mouse_x)" => nil, "by(:slider, :size)" => nil, 'by(:osc, "/note", in: 0..127)' => nil,
      "by(:music, bands: 8)[3]" => "by(by(:music, bands: 8)[3])", "on_beat(:music)" => "by(on_beat(:music))",
      'when_pressed("1", toggle: true)' => 'by(when_pressed("1", toggle: true))', 'on_osc("/kick")' => 'by(on_osc("/kick"))',
      "by(:music, :low) * 2" => "by(by(:music, :low) * 2)"
    }.each do |written, longer|
      value = instance_eval(written)
      assert_equal longer || written, value.follow
      assert_equal moving.by(value), binding.eval("moving.#{value.follow}"), written
      error = assert_raises(TypeError) { star.repeat(value) }
      assert_includes error.message, "dots.fade(from: 0, to: 1).#{value.bare.follow}", written
    end
  end

  def test_a_number_that_stays_the_same
    each_place(FIXED) do |place, word, name, given|
      assert_equal "a.rb:3  #{word} needs a number for #{name} that stays the same. You gave #{given}, which changes while the picture " \
                   "plays. Let a value move a motion with by, like flower.pulse(to: 3).by(:music, :low), or write it where a " \
                   "picture word takes a number, like flower.scale(1 + by(:music, :low))", told(place), place
      in_language(:ja) do
        assert_equal "a.rb:3  #{word} の #{name} には、変わらない数を渡してください（いまの #{given} は、動いている間に変わる値です）。" \
                     "動きを値で進めるなら、後ろに by で付けます。例：flower.pulse(to: 3).by(:music, :low)。" \
                     "大きさや場所などには、値をそのまま書けます。例：flower.scale(1 + by(:music, :low))", told(place), place
      end
    end
  end

  # Each place with a value and with a sum: [the line, the word, the name of
  # what it takes, the value as it is shown].
  def each_place(places)
    { "low" => "by(:music, :low)", "(low * 4 + 1)" => "by(:music, :low) * 4 + 1" }.each do |written, given|
      places.each { |line, (word, name)| yield line.gsub("N", written), word, name, given }
    end
  end

  # A colour is no number there, now or while the picture plays.
  def test_a_colour_for_a_number
    { "show star.repeat(hsl(low))" => "repeat needs a whole number of times", "show star.spin(every: hsl(low))" => "spin needs a number for every",
      "show star.pulse(to: hsl(low))" => "pulse needs a number for to", "show circle(hsl(low))" => "circle needs a number for radius",
      "show wave(waves: hsl(low))" => "wave needs a number for waves", "show star.colored(hsl(hsl(low)))" => "hsl needs a number for hue" }.each do |line, said|
      assert_match(/\Aa\.rb:3  #{said}.* You gave hsl\(by\(:music, :low\), 70, 50\)\.\z/, told(line))
    end
  end

  def test_the_background_keeps_one_colour
    color = "hsl(by(:music, :low) * 360, 90, 60)"
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        ["show flower, on: G", 'flower.save("a.svg", on: G)', 'flower.save("a.html", on: G)', 'flower.spin.save("a.html", on: G)',
         "flower.to_svg(on: G)", "Asobi::Reel.of(flower, on: G)", "Asobi::Reel.preview(flower.spin, on: G)",
         "Asobi::Reel.preview(flower.spin, on: G, renderer: :svg)"].each do |line|
          { "hsl(low * 360, 90, 60)" => color, "low * 9" => "by(:music, :low) * 9", "low" => "by(:music, :low)" }.each do |written, given|
            place = line.sub("G", written)
            assert_equal "a.rb:3  The background keeps one colour while the picture plays, so a value can't change it (on: #{given}). " \
                         "Put a big rectangle behind the picture and colour that, like show rect(400, 300).colored(#{color}) + flower",
                         told(place), place
            in_language(:ja) do
              assert_equal "a.rb:3  背景は、絵が動いている間ずっと同じ色なので、値では変えられません（いまは on: #{given}）。" \
                           "絵の後ろに大きな四角を置いて、その色を変えてください。例：show rect(400, 300).colored(#{color}) + flower",
                           told(place), place
            end
          end
        end
        assert_empty Dir.children(dir)
      end
    end
    assert_includes told("show flower, on: :nocolour"), ":nocolour is not a colour asobi knows"
  end

  # What the example of the background draws: the colour behind the flower.
  def test_the_example_of_the_background
    reel = Asobi::Sketch.run(<<~RUBY, name: "a.rb")
      flower = circle(5)
      show rect(400, 300).colored(hsl(by(:music, :low) * 360, 90, 60)) + flower
    RUBY
    group = reel["scene"].last
    assert_equal ["react", { "turn" => "value", "from" => "music", "what" => "low" }], group.first.first(2)
    assert_equal ["circle", 5], reel["shapes"][group.last[1]]
  end

  def test_the_colours_of_shift_color
    ["show star.shift_color(hsl(low * 360, 90, 60), :red)", "show star.shift_color(:red, :blue, hsl(low * 360, 90, 60))",
     "show star.shift_color(to: hsl(low * 360, 90, 60))"].each do |line|
      assert_equal "a.rb:3  The colours of shift_color stay the same while the picture plays. You gave hsl(by(:music, :low) * 360, 90, 60). " \
                   "Let the value move the picture from one colour to the next, like star.shift_color(:navy, :gold).by(:music, :low)",
                   told(line)
      in_language(:ja) do
        assert_equal "a.rb:3  shift_color には、動いている間に変わらない色を渡してください（いまは hsl(by(:music, :low) * 360, 90, 60)）。" \
                     "色の移り変わりを、値で進められます。例：star.shift_color(:navy, :gold).by(:music, :low)", told(line)
      end
    end
  end

  def test_by_takes_no_block
    { "by(:mouse_x) { |x| x * 50 }" => "circle(by(:mouse_x) * 50)", "by(:slider, :size, start: 0.5) { |x| circle(x) }" => "circle(by(:slider, :size) * 50)",
      "by(:osc, \"/n\", in: 0..127) { }" => "circle(by(:osc, \"/n\", in: 0..127) * 50)",
      "by(:mic, bands: 8) { |band| star.pulse.by(band) }" => "by(:mic, bands: 8).map { |band| star.pulse.by(band) }" }.each do |line, example|
      assert_equal "a.rb:3  by takes no block. Use what it answers instead, like #{example}", told(line)
      in_language(:ja) do
        assert_equal "a.rb:3  by にブロックは付けられません。by(…) が返すものを、そのまま使ってください。例：#{example}", told(line)
      end
      assert_nil told("show #{example}#{".to_art.in_row" if example.include?("map")}")
    end
    assert_raises(ArgumentError) { Asobi.by(:mouse_x) { _1 } }
  end

  # --- what the messages show ----------------------------------------------------------

  # A value is shown as the sketch has it, never as Ruby's inspect does
  # (#<asobi value: music low * 9>).
  def test_no_message_shows_the_inside_of_a_value
    lines = [*COUNTS, *TIMES, *FIXED].map(&:first) + [
      "show star, on: [N]", "show star, paper: N", "show star, paper: [N, 5, 1]", 'show star, paper: ["a", N]', "show star, controls: N",
      "show star, renderer: N", "show star, crt: [N]", "show star, crt: hsl(N)", "show star, glitch: [hsl(N)]", "star.save(N)", "play N",
      "show star.spin(every: N, beats: N)", "show star.spin(ease: N)", "show star.colored(N)", "show star.colored(:red, all: N)",
      "show star.shift_color(:red, :blue, all: N)", "show star.blended(N)", "show star.clipped_by(N)", "show star.kaleidoscope(mirror: N)",
      "show star.rotate(9, around: N)", "show star.rotate(9, around: [N, 5, 1])", "show star.scale(9, from: N)", "show star.beside(star, align: N)",
      "show dots.in_row(align: N)", "show dots.scattered(over: [N, 5, 1])", "show dots.scattered(seed: N)", "show path([0, 0], [N, 5, 1])",
      'show path([0, 0], [N, "a"])', "show path(N, N)", "show [1, 2].to_art(gap: 3, align: N)", "show star.spin.when_pressed(N)",
      'show star.spin.when_pressed("1", toggle: N)', "show star.spin.when_clicked.sounding(N)", "show star.spin.by(N, :low)",
      "show star.spin.by([N, 5])", "by(:music, N)", "by(:mouse_x, N)", "by(:slider, N)", "by(:slider, :size, start: N)", "by(:osc, N)",
      'by(:osc, "/a", in: N)', "by(:mouse_x, in: N)", "by(N, bands: 8)", "on_beat(N)", "on_osc(N)", 'send_osc N, 5', 'send_osc "/a", hsl(N)',
      'send_osc "/a", *[N] * 9',
      'show star.spin.when_clicked.sending("/a", [N])', "show text(N)", 'show text("a", font: N)', "show image(N)", "show image(N, 40)",
      "show N", "show star + N", "show [1, N].to_art",
      'N + "a"', "N + star", 'N ** nil', "N > 0.5", "[N, 5].max", "N.clamp(5)"
    ]
    lines.each do |line|
      %i[en ja].each do |language|
        said = in_language(language) { told(line.gsub("N", "(low * 9)")) }
        assert_includes said.to_s, "by(:music, :low)", line unless line.match?(/\Ashow star.colored\(:red, all|\Ashow star.spin.by\(\[/)
        refute_match(/#<(?!Asobi::Star|Asobi::Path|Asobi::Styled)/, said.to_s, line)
      end
    end
  end

  # What each error shows as the way to write it runs as it is: a line with
  # the mistake => [the error, what the example shows, and how it is used
  # (with E for it; nil: as it is)].
  EXAMPLES = {
    "show circle(low * 9 + by(:music, :high))" => [:two_values, "circle(by(:music, :low) * 40).move(up: by(:music, :high) * 40)"],
    "show rect(low * 40, by(:mouse_x) * 40)" => [:two_values_in_word, "rect(40, 40).scale(width: by(:music, :low)).scale(height: by(:mouse_x))"],
    'show circle(low * "2")' => [:value_math, "circle(10 + by(:music, :low) * 40)"],
    "show circle(low > 0.5 ? 5 : 9)" => [:value_compared, "by(:music, :low).clamp(0.5, 1)", "circle(9 * E)", "star.fade(from: 0, to: 1).by(:music, :low)"],
    "show circle(low * 40 - 10)" => [:value_out_of_range, "circle((by(:music, :low) * 40 - 10).clamp(0, 30))"],
    "show circle(10 / low)" => [:value_by_zero, "10 / (1 + by(:music, :low))", "circle(E)"],
    "show circle((low - 0.5) ** 0.5)" => [:value_no_number, "(by(:music, :low) - 0.5).clamp(0, 1) ** 0.5", "circle(9 * E)"],
    "show circle((low * 40).clamp(30, 0))" => [:value_clamp, "(by(:music, :low) * 40).clamp(0, 30)", "circle(E)"],
    "x = low; 12.times { x = x * x }" => [:value_too_long, "circle(10 + by(:music, :low) * 40)"],
    "show low" => [:value_not_picture, "circle(10 + by(:music, :low) * 40)"],
    "show star.colored(low)" => [:value_not_color, "star.colored(hsl(by(:music, :low) * 360, 90, 60))"],
    "show text(low)" => [:value_not_words, 'text("ruby", size: 16 + by(:music, :low) * 40)'],
    "show circle(Math.sin(low))" => [:value_in_math, "circle(10 + by(:music, :low) * 40)"],
    "show circle(Math.sin(star))" => [:picture_in_math, "star.animate(2) { |s, t| s.move(up: Math.sin(t * 6.28) * 20) }"],
    "show dots.first(low)" => [:value_count, "dots.fade(from: 0, to: 1).by(:music, :low)"],
    "show star.spin(low)" => [:value_time, "star.spin.by(:music, :low)"],
    "show star.pulse(to: low)" => [:value_as_number, "flower.pulse(to: 3).by(:music, :low)", nil, "flower.scale(1 + by(:music, :low))"],
    "show star, on: hsl(low * 9, 5, 5)" => [:value_in_background, "show rect(400, 300).colored(hsl(by(:music, :low) * 9, 5, 5)) + flower", "E"],
    "show star.shift_color(hsl(low), :red)" => [:value_in_shift, "star.shift_color(:navy, :gold).by(:music, :low)"],
    "by(:mouse_x) { 5 }" => [:by_no_block, "circle(by(:mouse_x) * 50)"],
    "by(:slider, :a, start: 5)" => [:bad_start, "by(:slider, :size, start: 0.5)", "circle(9 * E)"],
    "by(:slider, :a, start: 1); by(:slider, :a, start: 0.2)" => [:start_differs, "knob = by(:slider, :a, start: 0.2)", "E; show star.pulse.by(knob)"]
  }.freeze

  def test_every_example_runs
    EXAMPLES.each do |line, (key, *shown)|
      shown.each_slice(2) do |example, use|
        %i[en ja].each { |language| assert_includes in_language(language) { told(line) }, example, "#{key} (#{language})" }
        use = use ? use.sub("E") { example } : example
        assert_nil told(use.match?(/show/) ? use : "show #{use}"), key.to_s
      end
    end
    # (:value_many_parts and :canvas_too_many_value_parts need a big picture: test/value_words_test.rb)
    assert_nil told("show star.animate(2) { |s, t| s.rotate(t * 72).scale(1 + low) }")
    all = Asobi::Messages::TEXTS.keys.grep(/value|by_no_block|bad_start|start_differs|in_math/)
    before = %i[value_in_class value_needs_key svg_values bad_value_source value_in_loop send_osc_needs_value] # 0.4 and sending OSC
    assert_equal %i[canvas_too_many_value_parts value_many_parts], (all - before - EXAMPLES.values.map(&:first)).sort, "every error of the values is here"
  end

  # --- Ruby's own words -----------------------------------------------------------------

  # Ruby's own functions turn what they get into a number themselves, so there
  # the error is Ruby's: "can't convert Asobi::Value into Float".
  def test_a_value_in_rubys_own_functions
    text = "by(...) is a number that keeps changing while the picture plays, so Ruby's own words, such as Math.sin, " \
           "can't take it. Work with + - * / **, abs and clamp, like circle(10 + by(:music, :low) * 40). " \
           "To go back and forth, use a word that moves with the clock (sway, animate)."
    ["show circle(20 + Math.sin(low) * 10)", "show circle(Math.atan2(1, low * 2))", "show star.rotate(rand(low))",
     "show [1, 2][low]", "Array.new(low * 9)", "show star.colored(:red) if Math.sqrt(hsl(low * 9))"].each do |line|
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
