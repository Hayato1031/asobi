# frozen_string_literal: true

require_relative "test_helper"
require "open3"
require "rbconfig"

# Words that were part of the vocabulary and are gone: cloud, drop, moon,
# gray, turn (turns), grow and shrink. The CSS colour name gray stays.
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
    out, err, status = Open3.capture3(RbConfig.ruby, "-I", lib, "-e", script)
    assert status.success?, err
    assert_equal "ok", out
  end
end
