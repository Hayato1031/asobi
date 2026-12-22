# frozen_string_literal: true

require "test_helper"

# Things that hold themselves (Asobi::Cycle, DESIGN.md section 7): the mark
# stands where Ruby's own inspect writes [...].
class CycleTest < Minitest::Test
  MARK = Asobi::Cycle::MARK

  # Two of a kind that know each other, as a parent and its children do.
  Link = Struct.new(:size, :other) { def to_art = [size, other].to_art }

  # Its to_art answers a list, not yet a picture.
  Loose = Struct.new(:size, :other) { def to_art = [size, other] }

  class Tree
    include Asobi::Art
    attr_reader :kids

    def initialize = @kids = []
    def to_art = circle(4).above(@kids.to_art(gap: 2))
  end

  def teardown = assert_empty(Thread.current[Asobi::Cycle::TRAIL] || {}, "nothing stays on the trail")

  # A picture as nested lists: the sizes of its discs, its words, and :again
  # for the mark.
  def read(art)
    case art
    when MARK then :again
    when Asobi::Many then art.map { read(_1) }
    when Asobi::Transformed, Asobi::Styled then read(art.art)
    when Asobi::Circle then art.r.to_i
    when Asobi::Text then art.string.to_sym
    end
  end

  def itself(*things) = things.tap { _1 << _1 }

  # The same thing as Ruby writes it, read back: [1, [...]] is [1, :again].
  def as_ruby_writes(thing) = eval(thing.inspect.gsub("[...]", ":again")) # rubocop:disable Security/Eval

  def test_a_list_that_holds_itself_is_a_row_with_the_mark_at_its_end
    row = itself(6, 9, 12)
    picture = row.to_art
    assert_equal [6, 9, 12, :again], read(picture)
    assert_equal [circle(6), circle(9), circle(12), MARK].to_art, picture, "the mark is a picture like any other"
    assert_equal picture, Asobi.art(row)
    assert_equal 4, picture.size
    assert_equal [:again], read([].tap { _1 << _1 }.to_art)
  end

  def test_the_mark_stands_where_ruby_writes_it
    a = [3]
    b = [5, a]
    a << b # each holds the other
    in_a_cell = [[1, 2], [3, 4]].tap { _1[1][1] = _1 }
    as_a_row = [[1, 2], [3, 4]].tap { _1 << _1 }
    far_down = [5].tap { _1 << [6, [7, _1]] }
    twice = [].tap { _1 << _1 << _1 }
    [a, b, [a, b], in_a_cell, as_a_row, far_down, twice, [itself(5)], [[1, itself(5)], [itself(6), 2]]].each do |list|
      assert_equal as_ruby_writes(list), read(list.to_art), list.inspect
    end
  end

  def test_a_hash_that_holds_itself
    hash = { a: 3 }
    hash[:me] = hash
    assert_equal [[:a, 3], %i[me again]], read(hash.to_art)
    hash[:me] = [1, hash]
    assert_equal [[:a, 3], [:me, [1, :again]]], read(hash.to_art)
    list = [3]
    list << { list: }
    assert_equal [3, [%i[list again]]], read(list.to_art)
    key = [3]
    key << {}.compare_by_identity.tap { _1[key] = 1 }
    assert_equal [3, [[:again, 1]]], read(key.to_art)
  end

  # Used twice is not going round: drawn twice, as ever.
  def test_the_same_list_in_two_places_is_drawn_in_both
    pair = [3, 5]
    assert_equal [[3, 5], [3, 5], [[3, 5], [3, 5]]], read([pair, pair, [pair, pair]].to_art)
    assert_equal [[:a, [3, 5]], [:b, [3, 5]]], read({ a: pair, b: pair }.to_art)
    link = Link.new(4, nil)
    assert_equal 2, [link, link].to_art.count { read(_1).first == 4 }
    refute_includes read([[3, 5], [3, 5]].to_art).flatten, :again, "equal lists are not the same list"
  end

  def test_your_own_objects_that_know_each_other
    [Link, Loose].each do |klass|
      a = klass.new(3)
      b = klass.new(5, a)
      assert_equal [5, [3, []]], read(Asobi.art(b))
      a.other = b
      assert_equal [3, [5, :again]], read(Asobi.art(a))
      assert_equal [[3, [5, :again]], [5, [3, :again]]], read([a, b].to_art)
      assert_equal 2, circle.on(a).size
    end
    tree = Tree.new
    tree.kids << tree
    assert_includes tree.rotate(10).svg, MARK.svg[/d="([^"]+)"/, 1]
    assert_operator tree.height, :>, 8
  end

  def test_as_gap_and_align_meet_the_mark_too
    row = itself(3, 5)
    assert_equal [3.to_art(as: star), 5.to_art(as: star), MARK].to_art, row.to_art(as: star)
    assert_equal [circle(3), circle(5), MARK].to_art(gap: 9, align: :bottom), row.to_art(gap: 9, align: :bottom)
    table = [[1, 2], [3, 4]].tap { _1[0][1] = _1 }
    assert_equal [[circle(1), MARK], [circle(3), circle(4)]].to_art(gap: 7), table.to_art(gap: 7)
    moving = star.pulse(to: 2)
    [row.to_art(as: moving), row.to_art(as: moving, gap: 2)].each do |motion|
      assert_instance_of Asobi::Motion, motion
      assert_equal [3, MARK], [motion.at(0.5).size, motion.at(0.5)[2].art]
    end
  end

  def test_a_list_that_holds_itself_and_a_motion_moves
    row = [circle(4).pulse(to: 2)].tap { _1 << _1 }
    motion = row.to_art
    assert_instance_of Asobi::Motion, motion
    assert_equal MARK, motion.at(0.5)[1].art
    assert_equal "canvas", Asobi::Reel.of(motion)["asobi"]
  end

  def test_the_mark_takes_colours_and_is_about_as_tall_as_a_letter
    assert_equal %w[gold teal], itself(8).to_art.colored(:gold, :teal).map { _1.art.style[:fill] }
    assert_includes MARK.colored(:gold).svg, 'fill="gold"'
    assert_in_delta 16.0, MARK.height, 0.6
    assert_in_delta 0.0, MARK.bounds.cx, 1.0
    assert_in_delta 0.0, MARK.bounds.cy, 1.0
  end

  def test_a_thing_can_be_asked_again_after_an_error
    row = [3, Object.new]
    row << row
    2.times { assert_raises(TypeError) { row.to_art } }
    row[1] = 4
    assert_equal [3, 4, :again], read(row.to_art)
  end

  def test_a_to_art_that_answers_itself_is_still_the_teaching_error
    lazy = Class.new { def to_art = self }.new
    e = assert_raises(TypeError) { Asobi.art(lazy) }
    assert_includes e.message, "never answered a picture"
    assert_raises(TypeError) { [lazy].to_art }
  end
end
