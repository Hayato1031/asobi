# frozen_string_literal: true

require "test_helper"

class Planet
  def to_art = circle(8).colored(:orange)
end

class Garden
  include Asobi::Art

  def initialize(count) = @count = count
  def to_art = ellipse(width: 6, height: 16).move(up: 10).repeat(@count).in_fan
end

class ToArtTest < Minitest::Test
  def test_numbers
    assert_equal circle(8), 8.to_art
    assert_equal circle(2.5), 2.5.to_art
    assert_equal circle(0.5), Rational(1, 2).to_art
    assert_equal circle(8).outlined, -8.to_art
    assert_equal nothing, 0.to_art
  end

  def test_number_as_shape
    s = 8.to_art(as: star)
    assert_close 8.0, [s.width, s.height].max / 2
    assert_close 16.0, 8.to_art(as: square).width
  end

  def test_array_side_by_side_with_gap
    row = [10, 10].to_art
    assert_close 44.0, row.width
    assert_equal 2, row.size
    assert_equal [10, 10].to_art, Asobi.art([10, 10])
  end

  def test_range
    assert_equal [1, 2, 3].to_art, (1..3).to_art
    e = assert_raises(ArgumentError) { (1..).to_art }
    assert_includes e.message, "(1..10).to_art"
  end

  def test_as_propagates_through_nested_arrays
    table = [[1, 2], [3]].to_art(as: square)
    assert_equal 2, table.size
    cells = table.flat_map(&:to_a)
    assert(cells.all? { _1.is_a?(Asobi::Transformed) && _1.art.is_a?(Asobi::Rect) })
  end

  def test_array_of_arrays_stacks_rows
    table = [[5, 5], [5, 5, 5]].to_art
    assert_operator table[0].bounds.cy, :<, table[1].bounds.cy
    assert_close 24.0, table[0].width
    assert_close 38.0, table[1].width
  end

  # --- tables (DESIGN.md section 7) --------------------------------------------

  def centres(row) = row.map { [_1.bounds.cx.round(9), _1.bounds.cy.round(9)] }

  def test_a_list_of_lists_is_a_real_table
    table = [[1, 20, 3], [15, 2, 8]].to_art
    assert_instance_of Asobi::Many, table
    assert_equal [3, 3], table.map(&:size) # a Many of rows, each a Many of cells
    # Columns as wide as their widest cell (30, 40, 16) and rows as tall as
    # their tallest (40, 30), 4 apart, each cell in the middle of its place.
    assert_equal [[-32, -17], [7, -17], [39, -17]], centres(table[0])
    assert_equal [[-32, 22], [7, 22], [39, 22]], centres(table[1])
    assert_box table.bounds, -47, -37, 47, 37
  end

  def test_a_table_is_coloured_row_by_row
    table = [[1, 2, 3], [4, 5, 6], [7, 8, 9]].to_art(as: square).colored(:teal, :navy)
    assert_equal %w[teal navy teal], table.map { _1.style[:fill] }
  end

  def test_ragged_rows_keep_their_columns
    table = [[3, 9], [12, 2, 6, 4], [5]].to_art
    assert_equal [2, 4, 1], table.map(&:size)
    xs = table.map { |row| row.map { _1.bounds.cx.round(9) } }
    assert_equal xs[1][0, 2], xs[0]  # the short rows start in the first column
    assert_equal xs[1][0, 1], xs[2]
    assert_close 0.0, table.bounds.cx # widths 24, 18, 12, 8: the table is centred
  end

  def test_a_thing_that_is_not_a_list_is_a_row_of_its_own_across_the_table
    table = [text("scores"), [4, 9, 2], [7, 3, 8]].to_art
    assert_equal 3, table.size
    assert_instance_of Asobi::Transformed, table[0] # the text itself, moved
    assert_close 0.0, table[0].bounds.cx
    assert_equal table[1].map { _1.bounds.cx.round(9) }, table[2].map { _1.bounds.cx.round(9) }
    assert_operator table[0].bounds.y1, :<=, table[1].bounds.y0 - 4 + 1e-9
  end

  def test_a_cell_that_is_a_list_is_a_row_or_a_small_table
    table = [[[2, 4], [6]], [[8], [3, 3, 3]]].to_art
    assert_equal [2, 2], table.map(&:size)
    assert_equal 2, table[0][0].size # [2, 4] is a row of two in one cell
    assert_equal 3, table[1][1].size
    assert_equal table[0].map { _1.bounds.cx.round(9) }, table[1].map { _1.bounds.cx.round(9) }
    inner = [[[[1, 2], [3]]]].to_art # a small table inside a cell
    assert_equal 2, inner[0][0].size
  end

  def test_empty_rows_and_cells_take_no_room
    table = [[1, 2], [], [3, nil, 4]].to_art
    assert_equal [2, 0, 3], table.map(&:size)
    assert_close table[0].bounds.y1 + 4, table[2].bounds.y0 # the empty row adds no gap
    assert_equal nothing, table[2][1]
    assert_equal [[], []].to_art, Asobi::Many.new([Asobi::Many.new([]), Asobi::Many.new([])])
    assert_nil [[], [nil]].to_art.box(Asobi::IDENTITY)
  end

  def test_as_reaches_every_cell_of_a_table
    table = [[1, [2, 3]], 4, [[[5]]]].to_art(as: square)
    leaves = []
    walk = lambda do |node|
      case node
      when Asobi::Many then node.each { walk.(_1) }
      when Asobi::Transformed then node.art.is_a?(Asobi::Rect) ? leaves << node : walk.(node.art)
      end
    end
    walk.(table)
    assert_equal 5, leaves.size # 1, 2, 3, 4 and 5, every one a square
  end

  def test_a_table_with_a_motion_in_it_is_a_motion
    table = [[circle(2).pulse(to: 3), 3], [4, 5]].to_art
    assert_instance_of Asobi::Motion, table
    frame = table.at(0.5)
    assert_equal [8.0, 10.0], [frame[1][0].width, frame[1][1].width]
    assert_equal frame[0].map { _1.bounds.cx.round(9) }, frame[1].map { _1.bounds.cx.round(9) }
  end

  def test_lists_and_ranges_of_one_level_are_rows_as_before
    assert_equal Asobi::Many.new([circle(3), circle(1), circle(4)]).in_row(gap: 4), [3, 1, 4].to_art
    assert_equal Asobi::Many.new([circle(1), circle(2)]).in_row(gap: 4), (1..2).to_art
  end

  # --- to_art(gap:, align:) (0.4.0, DESIGN.md section 16) ----------------------

  def lists = [[circle(3), square(10), circle(8)], [[1, 20, 3], [15, 2, 8]], [text("scores"), [4, 9], [7, 3]],
               { ruby: 6, art: 11 }, 1..3, [], [[], [nil]]]

  def test_without_gap_and_align_to_art_is_as_it_was
    lists.each do |list|
      plain = list.to_art
      [list.to_art(gap: 4), list.to_art(align: :center), list.to_art(gap: 4.0, align: "Center")].each do |same|
        assert_equal plain, same, list.inspect
        assert_equal plain.svg, same.svg, list.inspect
      end
    end
  end

  def test_a_list_or_a_range_is_a_row_as_in_row_lays_it_out
    shapes = [circle(3), square(10), circle(8)]
    row = shapes.to_art(gap: 2, align: :bottom)
    assert_equal Asobi::Many.new(shapes).in_row(gap: 2, align: :bottom), row
    assert_equal [8.0], row.map { _1.bounds.y1.round(9) }.uniq, "their bottoms on one line"
    assert_close 36.0, row.width # 6 + 10 + 16, and two gaps of 2
    assert_close 35.0, [10, 10].to_art(gap: -5).width
    assert_equal Asobi::Many.new(shapes).in_row(gap: 4, align: :top), shapes.to_art(align: :top)
    assert_equal Asobi::Many.new([circle(1), circle(2), circle(3)]).in_row(gap: 10), (1..3).to_art(gap: 10)
    words = [text("a", size: 10), text("b", size: 30)].to_art(align: :bottom)
    assert_equal Asobi::Many.new([text("a", size: 10), text("b", size: 30)]).in_row(gap: 4, align: :bottom), words
    stars = [1, 2].to_art(as: star, gap: 10)
    assert_equal Asobi::Many.new([1.to_art(as: star), 2.to_art(as: star)]).in_row(gap: 10), stars
  end

  def test_a_table_takes_the_gap_between_its_columns_and_its_rows_and_lines_cells_up_across_a_row
    table = [[1, 20, 3], [15, 2, 8]].to_art(gap: 10)
    # Columns 30, 40 and 16 wide, rows 40 and 30 tall, now 10 apart.
    assert_equal [[-38, -20], [7, -20], [45, -20]], centres(table[0])
    assert_equal [[-38, 25], [7, 25], [45, 25]], centres(table[1])
    assert_box table.bounds, -53, -40, 53, 40
    top = [[1, 20, 3], [15, 2, 8]].to_art(align: :top)
    assert_equal [[-37.0] * 3, [7.0] * 3], top.map { |row| row.map { _1.bounds.y0.round(9) } }
    bottom = [[1, 20, 3], [15, 2, 8]].to_art(align: :bottom)
    assert_equal [[3.0] * 3, [37.0] * 3], bottom.map { |row| row.map { _1.bounds.y1.round(9) } }
    assert_equal centres(top[0]).map(&:first), centres(bottom[0]).map(&:first), "across a row only"
    # Words in a cell keep to that side, as in_row(align:) has them.
    cells = [[text("a", size: 10), text("b", size: 30)]].to_art(align: :bottom)[0]
    assert_equal %i[bottom bottom], cells.map { _1.art.align }
    # ... with the weight and the spacing they have, which is in their room.
    cells = [[text("ab", weight: :bold, spacing: 10), text("b", size: 30)]].to_art(gap: 2, align: :bottom)[0]
    assert_equal [:bottom, 700, 10.0], [cells[0].art.align, cells[0].art.weight, cells[0].art.spacing]
    assert_close text("ab").bounds.width + 10, cells[0].bounds.width
  end

  def test_a_hash_takes_the_gap_and_the_align_and_keeps_its_columns
    named = { a: text("bc", spacing: 5) }.to_art[0][1].art
    assert_equal [:left, 5.0], [named.align, named.spacing]
    t = { ruby: 6, art: 11 }.to_art(gap: 8, align: :bottom)
    keys = t.map { _1[0].bounds }
    values = t.map { _1[1].bounds }
    assert_close 8.0, values[0].x0 - keys[0].x1
    assert_equal [keys[0].x1.round(9)], keys.map { _1.x1.round(9) }.uniq, "the keys flush right"
    assert_equal [values[0].x0.round(9)], values.map { _1.x0.round(9) }.uniq, "the values flush left"
    t.each { |row| assert_close row[0].bounds.y1, row[1].bounds.y1 }
    assert_close t[0].bounds.y1 + 8, t[1].bounds.y0
  end

  def test_only_this_list_is_laid_out_a_list_inside_by_the_plain_rules
    table = [[5, [2, 3]], [5, 7]].to_art(gap: 10) # columns 10 and 14 wide: [2, 3] is 4 + 4 + 6
    pair = table[0][1]
    assert_in_delta 4.0, pair[1].bounds.x0 - pair[0].bounds.x1, 1e-6, "the row in a cell: gap 4, as [2, 3].to_art"
    assert_in_delta 10.0, table[1][1].bounds.x0 - table[1][0].bounds.x1, 1e-6, "the table's columns: gap 10"
  end

  def test_a_list_with_a_motion_in_it_is_laid_out_by_its_room_at_every_moment
    row = [circle(4).pulse(to: 2), square(6)].to_art(align: :bottom, gap: 2)
    assert_instance_of Asobi::Motion, row
    # The pulse's room is 16 by 16 (D11): the square stands 2 to the right
    # of it, its bottom on the room's, and never moves.
    [0, 0.25, 0.5].each { |t| assert_box row.at(t)[1].bounds, 6, 2, 12, 8 }
    assert_box row.at(0.5)[0].bounds, -12, -8, 4, 8
  end

  def test_gap_and_align_teach_as_in_row_does_with_to_art_s_name
    example = "[circle, square].to_art(gap: 10, align: :bottom)"
    { -> { [1, 2].to_art(gap: "x") } => [TypeError, "to_art needs a number for gap, like #{example}. You gave \"x\"."],
      -> { [].to_art(gap: :wide) } => [TypeError, "to_art needs a number for gap"],
      -> { (1..3).to_art(align: :left) } => [ArgumentError, "to_art puts pictures side by side, so align: can be :top, :center, :bottom, like #{example}. You gave :left"],
      -> { [[1, 2]].to_art(align: :botom) } => [ArgumentError, "to_art can line pictures up by :top, :center, :bottom, like #{example}. You gave :botom (did you mean :bottom?)."],
      -> { { a: 1 }.to_art(align: 3) } => [ArgumentError, "You gave 3."] }.each do |call, (klass, text)|
      e = assert_raises(klass) { call.call }
      assert_includes e.message, text
    end
    in_language(:ja) do
      e = assert_raises(TypeError) { [1, 2].to_art(gap: "x") }
      assert_includes e.message, "to_art の gap には数を渡してください（いまは \"x\"）。例：#{example}"
      e = assert_raises(ArgumentError) { [1, 2].to_art(align: :right) }
      assert_includes e.message, "to_art は横に並べる言葉なので"
      e = assert_raises(ArgumentError) { [1, 2].to_art(align: :centre) }
      assert_includes e.message, "（:center のことですか？）"
    end
  end

  def test_one_thing_takes_no_gap_or_align
    [8, 2.5, Rational(1, 2), "hi", :hi, nil].each do |thing|
      e = assert_raises(ArgumentError) { thing.to_art(gap: 2) }
      assert_includes e.message, "unknown keyword: :gap"
      assert_raises(ArgumentError) { thing.to_art(align: :top) }
    end
  end

  def test_strings_and_symbols
    assert_equal text("hi"), "hi".to_art
    assert_equal text("hi"), :hi.to_art
  end

  def test_hash_rows_of_key_beside_value
    t = { a: 1, b: 2 }.to_art
    assert_equal 2, t.size
    assert_equal 2, t[0].size
    assert_operator t[0].bounds.cy, :<, t[1].bounds.cy
    assert_operator t[0][0].bounds.cx, :<, t[0][1].bounds.cx
  end

  def test_hash_keys_and_values_stand_in_columns
    t = { ruby: 6, art: 11, strawberry: 2 }.to_art
    keys = t.map { _1[0].bounds }
    values = t.map { _1[1].bounds }
    # The keys flush right against the values, the values flush left: each
    # key is the gap (4) from its value, and both columns are straight.
    assert_equal [keys[0].x1.round(9)], keys.map { _1.x1.round(9) }.uniq
    assert_equal [values[0].x0.round(9)], values.map { _1.x0.round(9) }.uniq
    assert_close 4.0, values[0].x0 - keys[0].x1
    # Each row as tall as its tallest cell, both cells in its middle.
    t.each { |row| assert_close row[0].bounds.cy, row[1].bounds.cy }
    assert_close t[0].bounds.y1 + 4, t[1].bounds.y0
    assert_close 0.0, t.bounds.cx
    assert_close 0.0, t.bounds.cy
    assert_equal 2, { a: [1, 2] }.to_art[0][1].size # a list as a value is a row in its cell
  end

  def test_nil
    assert_equal nothing, nil.to_art
  end

  def test_plain_class_with_only_to_art
    planet = Planet.new
    refute_kind_of Asobi::Art, planet
    assert_equal 2, circle.on(planet).size
    assert_includes circle.on(planet).svg, "orange"
    assert_close 36.0, circle.beside(planet).width
    assert_equal 2, [planet, planet].to_art.size
    assert_equal Asobi.art(planet), planet.to_art
  end

  def test_class_including_art_gets_every_word
    g = Garden.new(6)
    assert_instance_of Asobi::Many, g.rotate(15)
    assert_includes g.colored(:crimson).svg, "crimson"
    assert_equal 6, g.colored(:red, :blue).size
    assert_operator g.width, :>, 0
    assert_equal 2, g.repeat(2).size
    assert g.to_svg.start_with?("<svg")
  end

  # Picking from a single picture (circle.select ...) belongs to asobi's own
  # pictures, not to Asobi::Art: a Struct or an Enumerable of yours that
  # includes Art keeps its own select, first and the rest.
  Moon = Struct.new(:size) do
    include Asobi::Art
    def to_art = Asobi.circle(size)
  end

  class Shelf
    include Enumerable
    include Asobi::Art
    def each(&) = [1, 2, 3].each(&)
    def to_art = [1, 2, 3].to_art
  end

  def test_your_own_collections_keep_their_picking
    assert_equal [5], Moon.new(5).select { true }
    assert_equal 5, Moon.new(5).first
    assert_equal [1, 3], Shelf.new.select(&:odd?)
    assert_equal [2, 3], Shelf.new.drop(1)
    assert_equal 1, Shelf.new.first
    assert_instance_of Asobi::Many, Asobi.circle.select.with_index { |_, i| i.even? }
    assert_instance_of Asobi::Circle, Asobi.circle.first
  end

  def test_unknown_objects_teach_to_art
    e = assert_raises(TypeError) { Asobi.art(Object.new) }
    assert_includes e.message, "to_art"
    assert_includes e.message, "def to_art = circle(radius: 10)"
    assert_raises(TypeError) { circle.on(Object.new) }
  end

  def test_hooks
    assert_equal [circle, square], Asobi.pair(10, square) { |a, b| [a, b] }
    assert_equal [circle(1), circle(2)], Asobi.gather([1, 2]) { _1 }
    assert_close 2.0, Asobi.gather([1], as: square) { _1 }.first.width
  end
end
