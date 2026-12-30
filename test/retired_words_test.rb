# frozen_string_literal: true

require_relative "test_helper"
require "open3"
require "rbconfig"

# Words that were part of the vocabulary and are gone: cloud, drop, moon,
# gray, turn (turns), grow and shrink. The CSS colour name gray stays.
# They do not come back as methods, but an old sketch that still says one
# gets an error that names what to write now (Asobi::Retired).
class RetiredWordsTest < Minitest::Test
  include Asobi

  GONE = %i[cloud drop moon gray].freeze

  def test_shape_and_colour_words_are_gone_at_top_level
    GONE.each do |word|
      assert_raises(NameError, "#{word} should be gone") { send(word) }
    end
  end

  def test_gone_from_the_asobi_module_and_color
    GONE.each { |word| refute Asobi.respond_to?(word), "Asobi.#{word}" }
    refute Asobi::Color.respond_to?(:gray)
    refute Asobi::Shapes.const_defined?(:CLOUD_BUMPS)
    refute Asobi::Shapes.respond_to?(:cloud_outline)
  end

  def test_numbers_cannot_turn
    assert_raises(NoMethodError) { 0.25.turn }
    assert_raises(NoMethodError) { 1.turns }
    refute 1.respond_to?(:turn)
  end

  def test_pictures_cannot_grow_or_shrink
    assert_raises(NoMethodError) { circle.grow }
    assert_raises(NoMethodError) { circle.shrink }
    assert_raises(NoMethodError) { circle.grow(to: 2) }
    assert_raises(NoMethodError) { Asobi.circle.grow }
    assert_raises(NoMethodError) { Asobi.circle.shrink }
  end

  def test_the_css_colour_gray_stays
    assert_equal [128, 128, 128], Asobi::Color::NAMES["gray"]
    assert_includes circle.colored(:gray).svg, "gray"
    assert_includes Asobi.circle.colored("gray").svg, "gray"
    assert_includes Asobi.circle.colored(:gray).svg, "gray"
  end

  # --- an old sketch is taught the new way ---------------------------------

  # The hint Ruby prints under its own message (plain ruby, irb).
  def hint_for
    yield
    flunk "no error"
  rescue NameError => e
    # Without error_highlight's quote of the failing line: that line is in
    # this file and holds the very text the test expects, so with the quote
    # every expectation would pass whatever the hint said.
    e.detailed_message(highlight: false, error_highlight: false)
  end

  def sketch_error(code) = Asobi::Sketch.run(code, name: "old.rb")["error"]

  def test_each_retired_word_names_what_to_write_now
    {
      -> { circle.grow } => "grow was retired in asobi 0.3.0. Use scale instead (more than 1 is bigger, less than 1 is smaller), like scale(2)",
      -> { circle.grow(to: 3) } => "like scale(3)",
      -> { circle.grow(1.5) } => "like scale(1.5)",
      -> { circle.shrink } => "shrink was retired in asobi 0.3.0. Use scale instead",
      -> { circle.shrink } => "like scale(0.5)",
      -> { star.spin.shrink(to: 0.25) } => "like scale(0.25)",
      -> { Asobi.circle.grow } => "like scale(2)",
      -> { 0.25.turn } => "turn was retired in asobi 0.3.0. Angles are plain degrees now: 0.25.turn is 90 degrees, like rotate(90)",
      -> { 2.turns } => "2.turns is 720 degrees, like rotate(720)",
      -> { 0.1.turn } => "0.1.turn is 36 degrees, like rotate(36)",
      -> { 0.0625.turn } => "0.0625.turn is 22.5 degrees, like rotate(22.5)",
      -> { gray } => "gray was retired in asobi 0.3.0. Use the colour :gray, or hsl for any shade of gray, like colored(:gray) or colored(hsl(0, 0, 50))",
      -> { gray(30) } => "colored(hsl(0, 0, 30))",
      -> { moon } => "moon was retired in asobi 0.3.0. Make one from circles: a full moon is circle(20).colored(:ivory).glowing(8)",
      -> { moon(size: 40) } => "circle(20).colored(:gold) + circle(17).move(right: 8, up: 4).colored(:white)",
      -> { drop } => "drop was retired in asobi 0.3.0. Make it from simpler shapes, like petal(30, 20)",
      -> { cloud(size: 30) } => "cloud was retired in asobi 0.3.0. Make it from simpler shapes, like circle(12).repeat(3).in_row(gap: -8)",
      -> { Asobi.cloud } => "cloud was retired in asobi 0.3.0"
    }.each do |call, hint|
      assert_includes hint_for(&call), hint
    end
  end

  def test_the_hints_in_japanese
    in_language(:ja) do
      assert_includes hint_for { circle.grow }, "grow は asobi 0.3.0 でなくなりました。かわりに scale を使ってください（1 より大きいと大きく、小さいと小さくなります）。例：scale(2)"
      assert_includes hint_for { circle.shrink }, "例：scale(0.5)"
      assert_includes hint_for { 0.25.turn }, "turn は asobi 0.3.0 でなくなりました。角度はそのまま度で書きます（0.25.turn は 90 度）。例：rotate(90)"
      assert_includes hint_for { gray(30) }, "gray は asobi 0.3.0 でなくなりました。色の :gray か、好きな明るさの灰色なら hsl を使ってください。例：colored(:gray)、colored(hsl(0, 0, 30))"
      assert_includes hint_for { moon }, "moon は asobi 0.3.0 でなくなりました。丸で作れます。満月は circle(20).colored(:ivory).glowing(8)、三日月は丸に紙の色の丸を重ねます。"
      assert_includes hint_for { drop }, "drop は asobi 0.3.0 でなくなりました。かんたんな形を組み合わせて作れます。例：petal(30, 20)"
      assert_match(/cloud は asobi 0\.3\.0 でなくなりました。.*例：circle\(12\)/, hint_for { cloud })
    end
  end

  # The recipes in the hints draw what they promise.
  def test_the_recipes_work
    assert_instance_of Asobi::Many, circle(20).colored(:gold) + circle(17).move(right: 8, up: 4).colored(:white)
    assert_equal 3, circle(12).repeat(3).in_row(gap: -8).size
    refute_empty petal(30, 20).svg
    assert_includes circle.colored(hsl(0, 0, 30)).svg, "hsl(0, 0%, 30%)"
  end

  # Only these words, in the way asobi had them: other errors stay Ruby's own.
  def test_other_errors_are_left_alone
    [-> { nil.drop(1) }, -> { Object.new.grow }, -> { "x".turn }, -> { Object.new.drop(1) }, -> { Object.new.moon },
     -> { circle.flowr }].each do |call|
      refute_includes hint_for(&call), "asobi 0.3.0"
    end
    assert_equal [2], [1, 2].drop(1)
    assert_equal 2, Asobi::Many.new([circle, star, heart]).drop(1).size # Many#drop is a word of 0.3.0
  end

  def test_the_live_view_and_the_playground_say_it_with_the_line
    assert_equal "old.rb:2  grow was retired in asobi 0.3.0. Use scale instead (more than 1 is bigger, less than 1 is smaller), like scale(3)",
                 sketch_error("dot = circle(10)\nshow dot.grow(to: 3)\n")
    assert_equal "old.rb:1  turn was retired in asobi 0.3.0. Angles are plain degrees now: 0.5.turn is 180 degrees, like rotate(180)",
                 sketch_error("show star.rotate(0.5.turn)\n")
    assert_match(/\Aold\.rb:1  gray was retired/, sketch_error("show circle.colored(gray(20))\n"))
    assert_match(/\Aold\.rb:3  moon was retired/, sketch_error("x = 1\n\nshow moon(size: 40)\n"))
    assert_match(/\Aold\.rb:1  cloud was retired/, sketch_error("show cloud\n"))
    in_language(:ja) do
      assert_equal "old.rb:1  shrink は asobi 0.3.0 でなくなりました。かわりに scale を使ってください（1 より大きいと大きく、小さいと小さくなります）。例：scale(0.5)",
                   sketch_error("show circle.shrink\n")
    end
    # Anything else is no retired word: a slip of the keyboard is told so.
    error = sketch_error("show circle.colord(:red)\n")
    assert_match(/\Aold\.rb:1  asobi has no colord /, error)
    assert_includes error, "colored"
  ensure
    Asobi::Sketch.forget
  end

  # What plain `ruby sketch.rb` prints: Ruby's line, then the hint.
  def test_plain_ruby_prints_the_hint_in_both_languages
    lib = File.expand_path("../lib", __dir__)
    env = { "ASOBI_LIVE" => "0", "LC_ALL" => nil, "LC_MESSAGES" => nil }
    _, err, status = capture3_utf8(env.merge("LANG" => "en_US.UTF-8"), RbConfig.ruby, "-I", lib, "-e", 'require "asobi"; show circle.grow')
    refute status.success?
    assert_includes err, "undefined method"
    assert_includes err, "grow was retired in asobi 0.3.0. Use scale instead"
    _, err, = capture3_utf8(env.merge("LANG" => "ja_JP.UTF-8"), RbConfig.ruby, "-I", lib, "-e", 'require "asobi"; show star.rotate(0.25.turn)')
    assert_includes err.force_encoding(Encoding::UTF_8),"turn は asobi 0.3.0 でなくなりました。角度はそのまま度で書きます（0.25.turn は 90 度）。例：rotate(90)"
  end

  def test_the_pure_entry_point_has_none_of_them
    lib = File.expand_path("../lib", __dir__)
    script = <<~RUBY
      require "asobi/pure"
      %i[cloud drop moon gray].each { |w| raise "Asobi.\#{w}" if Asobi.respond_to?(w) }
      raise "Color.gray" if Asobi::Color.respond_to?(:gray)
      raise "turn" if 1.respond_to?(:turn) || 1.respond_to?(:turns)
      %i[grow shrink].each { |w| raise w.to_s if Asobi.circle.respond_to?(w) }
      raise "gray colour" unless Asobi.circle.colored(:gray).svg.include?("gray")
      print "ok"
    RUBY
    out, err, status = capture3_utf8(RbConfig.ruby, "-I", lib, "-e", script)
    assert status.success?, err
    assert_equal "ok", out
  end
end
