# frozen_string_literal: true

require "test_helper"

class ManyTest < Minitest::Test
  def boxes(many) = many.map(&:bounds)

  def refute_overlaps(many)
    bs = boxes(many)
    bs.each_with_index do |a, i|
      bs.each_with_index do |b, j|
        next if j <= i

        refute a.overlap?(b), "pictures #{i} and #{j} overlap"
      end
    end
  end

  def test_many_is_enumerable_and_a_picture
    many = circle.repeat(3)
    assert_kind_of Enumerable, many
    assert_kind_of Asobi::Art, many
    assert_equal 3, many.count
    assert_equal circle, many.first
  end

  def test_transforms_keep_a_many
    turned = circle.repeat(3).move(up: 4).rotate(30)
    assert_instance_of Asobi::Many, turned
    assert_equal 3, turned.in_row.size
  end

  def test_in_row_and_column
    row = square(10).repeat(3).in_row
    assert_box row.bounds, -15, -5, 15, 5
    refute_overlaps row
    assert_close 38.0, square(10).repeat(3).in_row(gap: 4).width
    assert_equal square(10).repeat(3).in_row(gap: 4), square(10).repeat(3).in_row(4)
    col = square(10).repeat(3).in_column(gap: 2)
    assert_close 34.0, col.height
    assert_equal col, square(10).repeat(3).in_column(2)
  end

  # With a gap so far below 0 that the next picture starts before this one,
  # the line still stands around the origin.
  def test_a_row_of_pictures_that_overlap_stays_centred
    assert_box circle(10).repeat(3).in_row(gap: -40).bounds, -30, -10, 30, 10
    assert_equal [20.0, 0.0, -20.0], circle(10).repeat(3).in_column(gap: -40).map { _1.bounds.cy.round(9) }
    assert_box Asobi::Many.new([square(40), square(5)]).in_row(gap: -10).bounds, -20, -20, 20, 20
    assert_box [[square(40)], [square(5)]].to_art(gap: -10).bounds, -20, -20, 20, 20
  end

  def test_in_grid_auto_columns
    grid = square(10).repeat(5).in_grid
    xs = grid.map { _1.bounds.cx.round(6) }.uniq
    ys = grid.map { _1.bounds.cy.round(6) }.uniq
    assert_equal 3, xs.size # ceil(sqrt(5))
    assert_equal 2, ys.size
    refute_overlaps grid
    assert_equal 4, square.repeat(8).in_grid(4).map { _1.bounds.cx.round(6) }.uniq.size
  end

  def test_in_grid_bad_columns
    e = assert_raises(ArgumentError) { square.repeat(4).in_grid(columns: 0) }
    assert_includes e.message, "in_grid needs a whole number of columns"
    assert_includes e.message, "in_grid(columns: 3)"
  end

  def test_in_ring_auto_radius_keeps_neighbours_apart
    [3, 8, 12, 30].each do |n|
      refute_overlaps square(10).repeat(n).in_ring
    end
    ring = circle.repeat(4).in_ring(60)
    assert_close(-60.0, ring[0].bounds.cy) # starts at the top
    assert_close 60.0, ring[1].bounds.cx   # then clockwise, to the right
    assert_equal ring, circle.repeat(4).in_ring(radius: 60)
  end

  def test_in_ring_facing_out
    ring = triangle.repeat(4).in_ring(radius: 40, facing_out: true)
    right = ring[1]
    # The second triangle sits on the right and its tip points right.
    assert_close 40.0, right.bounds.cx, 3
    assert_operator right.bounds.width, :<, right.bounds.height + 1e-9
  end

  def test_in_fan
    petal = ellipse(10, 30).move(up: 20)
    flower = petal.repeat(4).in_fan
    assert_close 20.0, flower[1].bounds.cx # 90 degrees clockwise
    fan = petal.repeat(3).in_fan(over: 90)
    assert_close 0.0, fan[1].bounds.cx      # the middle one points up
    assert_operator fan[0].bounds.cx, :<, 0
    assert_equal fan, petal.repeat(3).in_fan(90)
  end

  def test_in_spiral_auto_spacing
    spiral = circle(5).repeat(20).in_spiral
    assert_close 0.0, spiral[0].bounds.cx
    dots = circle(3).repeat(100).in_spiral.map { _1.bounds }
    dots.combination(2).each do |a, b|
      assert_operator Math.hypot(a.cx - b.cx, a.cy - b.cy), :>=, 6 - 1e-9 # discs never overlap
    end
    assert_equal circle.repeat(5).in_spiral(8), circle.repeat(5).in_spiral(spacing: 8)
    assert_operator circle(10).repeat(30).in_spiral.width, :>, circle(2).repeat(30).in_spiral.width
  end

  def test_scattered_area
    dots = circle(1).repeat(50).scattered(over: [100, 20], seed: 1)
    b = dots.bounds
    assert_operator b.width, :<=, 102
    assert_operator b.height, :<=, 22
    auto = circle(1).repeat(16).scattered(seed: 3)
    assert_operator auto.width, :<=, 2 * 2 * 4 + 2 # side 2*size*sqrt(n) plus one dot
    assert_raises(ArgumentError) { circle.repeat(3).scattered(over: "big") }
  end

  def test_change_each
    grown = circle.repeat(4).in_row.change_each { |one, t, i| one.scale(1 + t + i * 0) }
    assert_close 20.0, grown[0].width
    assert_close 35.0, grown[3].width
    seen = []
    circle.repeat(2).change_each { |one, t, i| seen << [t, i]; one }
    assert_equal [[0.0, 0], [0.5, 1]], seen
    e = assert_raises(ArgumentError) { circle.repeat(2).change_each }
    assert_includes e.message, "change_each {"
  end

  def test_arranging_keeps_group_style
    many = circle.repeat(3).colored(:red).in_row
    assert_equal "red", many.style[:fill]
  end

  def test_empty_many
    assert_equal nothing, nothing.in_ring.in_row.in_grid.in_fan.in_spiral.scattered(seed: 1)
    assert_nil nothing.box(Asobi::IDENTITY)
  end

  class Badge
    include Asobi::Art
    def to_art = Asobi.star(6)
  end

  def test_a_single_picture_is_a_group_of_one
    words = {
      in_row: ->(x) { x.in_row }, in_column: ->(x) { x.in_column(gap: 2) }, in_grid: ->(x) { x.in_grid },
      in_ring: ->(x) { x.in_ring }, in_fan: ->(x) { x.in_fan(90) }, in_spiral: ->(x) { x.in_spiral },
      scattered: ->(x) { x.scattered(seed: 3) }, change_each: ->(x) { x.change_each { |one, t, i| one.scale(1 + t + i) } }
    }
    [circle, star, heart, circle.move(up: 5).colored(:red), Badge.new].each do |picture|
      words.each do |name, word|
        got = word.call(picture)
        assert_instance_of Asobi::Many, got, "#{picture.class}##{name}"
        assert_equal 1, got.size
        assert_equal word.call(Asobi::Many.new([Asobi.art(picture)])), got, "#{picture.class}##{name}"
      end
    end
    assert_equal circle.repeat(1).in_ring, circle.in_ring
    assert_equal circle.scale, circle.change_each { |one| one.scale }.first
  end

  def test_a_group_of_one_is_still_a_group
    assert_equal circle.in_ring(20).repeat(3).size, 3
    assert_equal [circle], circle.in_grid.to_a
  end

  # [3, 1, 4].to_art is already a row. Asking it to stand in a ring must give
  # a ring, not a ring pulled apart by where the row had put each picture.
  def test_arranging_an_arranged_group_starts_from_scratch
    centres = ->(many) { boxes(many).map { |b| [b.cx.round(6), b.cy.round(6)] } }
    loose = Asobi::Many.new([circle(3), circle(5), circle(9), star(4)])
    row = loose.in_row(gap: 4)

    assert_equal centres.(loose.in_ring(40)), centres.(row.in_ring(40))
    assert_equal centres.(loose.in_spiral(12)), centres.(row.in_spiral(12))
    assert_equal centres.(loose.scattered(over: 80, seed: 3)), centres.(row.scattered(over: 80, seed: 3))
    assert_equal centres.(loose.in_ring), centres.(row.in_ring), "the automatic radius ignores the old places too"

    centres.([3, 1, 4, 1, 5, 9].to_art.in_ring(30)).each do |x, y|
      assert_in_delta 30, Math.hypot(x, y), 1e-6
    end
  end

  def test_a_shape_that_is_not_centred_sits_on_the_ring_by_its_middle
    ring = petal(20, 10).repeat(4).in_ring(50)
    boxes(ring).each { |b| assert_in_delta 50, Math.hypot(b.cx, b.cy), 1e-6 }
  end

  # --- picking (DESIGN.md section 6) ------------------------------------------

  def dots = circle(3).repeat(8).in_row(gap: 2).colored(:red)

  def test_picking_some_answers_a_many_with_the_same_style_where_they_stood
    all = dots
    picks = {
      "take(3)" => [all.take(3), all.items.take(3)], "drop(5)" => [all.drop(5), all.items.drop(5)],
      "first(2)" => [all.first(2), all.items.first(2)], "last(3)" => [all.last(3), all.items.last(3)],
      "[1..3]" => [all[1..3], all.items[1..3]], "[1, 3]" => [all[1, 3], all.items[1, 3]],
      "[-2..]" => [all[-2..], all.items[-2..]], "slice(2..4)" => [all.slice(2..4), all.items[2..4]],
      "slice(0, 2)" => [all.slice(0, 2), all.items[0, 2]],
      "select" => [all.select { _1.bounds.cx > 0 }, all.items[4..]],
      "filter" => [all.filter { _1.bounds.cx > 0 }, all.items[4..]],
      "reject" => [all.reject { _1.bounds.cx > 0 }, all.items[0, 4]]
    }
    picks.each do |name, (picked, expected)|
      assert_instance_of Asobi::Many, picked, name
      assert_equal({ fill: "red" }, picked.style, name)
      assert_equal expected, picked.items, name # the same pictures, not moved
    end
    assert_includes all.take(2).svg, %(fill="red")
  end

  def test_one_picture_is_that_picture
    all = dots
    assert_same all.items[0], all[0]
    assert_same all.items[-1], all[-1]
    assert_same all.items.first, all.first
    assert_same all.items.last, all.last
    assert_nil all[20]
    assert_nil nothing.first
    assert_nil nothing.last
  end

  def test_picking_nothing_is_an_empty_many_not_nil
    all = dots
    [all[20..25], all[8..], all[20, 2], all.first(0), all.take(0), all.drop(99), all.select { false }].each do |picked|
      assert_instance_of Asobi::Many, picked
      assert_empty picked
      assert_equal({ fill: "red" }, picked.style)
      assert_equal "", picked.svg
    end
  end

  def test_select_and_reject_without_a_block_still_answer_a_many
    ring = circle(4).repeat(12).in_ring
    enum = ring.select
    assert_kind_of Enumerator, enum
    assert_equal 12, enum.size
    evens = ring.select.with_index { |_, i| i.even? }
    assert_instance_of Asobi::Many, evens
    assert_equal ring.items.each_slice(2).map(&:first), evens.items
    assert_instance_of Asobi::Motion, evens.spin
    odds = ring.reject.with_index { |_, i| i.even? }
    assert_equal ring.items.each_slice(2).map(&:last), odds.items
    assert_equal 3, ring.filter.each_with_index { |_, i| i < 3 }.size
    assert_kind_of Enumerator, ring.reject
  end

  def test_picked_groups_go_on_as_pictures
    all = dots
    gold = all.take(5).colored(:gold)
    assert_instance_of Asobi::Many, gold
    assert_equal 5, gold.size
    assert_equal "gold", gold.style[:fill]
    pulsing = all[0..3].pulse
    assert_instance_of Asobi::Motion, pulsing
    assert_equal 4, pulsing.at(0.25).size
    assert_equal all.take(3).in_ring(20), Asobi::Many.new(all.items.take(3), all.style).in_ring(20)
  end

  def test_the_rest_of_enumerable_is_as_ruby_has_it
    all = dots
    assert_instance_of Array, all.map { _1 }
    assert_instance_of Array, all.sort_by { -_1.bounds.cx }
    assert_instance_of Array, all.find_all { true } # as with a Hash, whose select is a Hash
    assert_instance_of Array, all.take_while { true }
    assert_instance_of Array, all.each_slice(2).first
    assert_equal [4, 4], all.partition { _1.bounds.cx < 0 }.map(&:size)
    assert_same all.items[0], all.min_by { _1.bounds.cx }
    assert_equal all.items, all.to_a
  end

  # --- align (DESIGN.md section 6) --------------------------------------------

  def test_in_row_align_lines_up_tops_or_bottoms_and_stays_centred
    bars = [rect(8, 10), rect(8, 30), rect(8, 20)].to_art
    chart = bars.in_row(gap: 4, align: :bottom)
    chart.each { assert_close 15.0, _1.bounds.y1 }
    assert_box chart.bounds, -16, -15, 16, 15
    hanging = bars.in_row(gap: 4, align: :top)
    hanging.each { assert_close(-15.0, _1.bounds.y0) }
    assert_box hanging.bounds, -16, -15, 16, 15
    assert_equal bars.in_row(gap: 4), bars.in_row(gap: 4, align: :center)
    assert_equal bars.in_row(4, align: :bottom), chart
    assert_equal chart, bars.in_row(gap: 4, align: "bottom")
  end

  def test_in_column_align_lines_up_left_or_right_edges
    lines = [rect(10, 4), rect(30, 4), rect(20, 4)].to_art
    left = lines.in_column(gap: 2, align: :left)
    left.each { assert_close(-15.0, _1.bounds.x0) }
    assert_box left.bounds, -15, -8, 15, 8
    right = lines.in_column(gap: 2, align: :right)
    right.each { assert_close 15.0, _1.bounds.x1 }
    assert_equal lines.in_column(gap: 2), lines.in_column(gap: 2, align: :center)
  end

  # A moving picture is lined up by its room (D11): the dot pulses where
  # it was put, and sits on the bottom line when it is largest.
  def test_align_works_at_every_moment_of_a_motion
    row = [circle(3).pulse(to: 2), rect(8, 20)].to_art.in_row(gap: 2, align: :bottom)
    assert_instance_of Asobi::Motion, row
    start = row.at(0)
    [0, 0.25, 0.5].each do |t|
      frame = row.at(t)
      assert_in_delta start[0].bounds.cx, frame[0].bounds.cx, 1e-9
      assert_in_delta start[0].bounds.cy, frame[0].bounds.cy, 1e-9
      assert_equal start[1], frame[1]
    end
    largest = row.at(0.5)
    assert_in_delta largest[0].bounds.y1, largest[1].bounds.y1, 1e-9
    assert_instance_of Asobi::Motion, circle(3).pulse.repeat(3).in_column(align: :right)
  end

  def test_align_that_belongs_to_the_other_direction_teaches
    e = assert_raises(ArgumentError) { square.repeat(3).in_row(align: :left) }
    assert_includes e.message, "in_row puts pictures side by side, so align: can be :top, :center, :bottom, like in_row(gap: 4, align: :bottom)"
    assert_includes e.message, "You gave :left, which is for pictures stacked top to bottom (in_column, above)."
    e = assert_raises(ArgumentError) { square.repeat(3).in_column(align: :top) }
    assert_includes e.message, "in_column stacks pictures top to bottom, so align: can be :left, :center, :right"
    assert_includes e.message, "which is for pictures side by side (in_row, beside)"
    e = assert_raises(ArgumentError) { square.repeat(3).in_row(align: :centre) }
    assert_includes e.message, "in_row can line pictures up by :top, :center, :bottom, like in_row(gap: 4, align: :bottom)"
    assert_includes e.message, "You gave :centre (did you mean :center?)."
    [:middle, nil, 1, [0, 1]].each do |bad|
      e = assert_raises(ArgumentError) { square.repeat(3).in_column(align: bad) }
      assert_includes e.message, "You gave #{bad.inspect}"
    end
    assert_raises(ArgumentError) { circle.pulse.repeat(3).in_row(align: :left) } # a motion says so at once
    in_language(:ja) do
      e = assert_raises(ArgumentError) { square.repeat(3).in_row(align: :left) }
      assert_equal "in_row は横に並べる言葉なので、align: には :top, :center, :bottom のどれかを渡してください" \
                   "（いまは :left。:left は縦に積むとき（in_column、above）に使います）。例：in_row(gap: 4, align: :bottom)", e.message
      e = assert_raises(ArgumentError) { square.repeat(3).in_column(align: :bottom) }
      assert_includes e.message, ":bottom は横に並べるとき（in_row、beside）に使います"
    end
  end

  # A count that is not a whole number 0 or more teaches, not "negative size".
  def test_taking_a_wrong_count_teaches
    %i[take drop first last].each do |word|
      e = assert_raises(ArgumentError) { dots.public_send(word, -1) }
      assert_includes e.message, "#{word} needs a whole number"
      assert_includes e.message, "dots.#{word}(3)"
      assert_raises(ArgumentError, TypeError) { dots.public_send(word, 1.5) }
    end
    Asobi.language = :ja
    assert_includes assert_raises(ArgumentError) { dots.take(-1) }.message, "dots.take(3)"
  ensure
    Asobi.language = :en
  end

  # The picking words work on any picture, as a group of one (like in_ring).
  def test_picking_words_work_on_one_picture
    one = circle(3)
    assert_instance_of Asobi::Many, one.select.with_index { |_, i| i.even? }
    assert_equal 1, one.select.with_index { |_, i| i.even? }.size
    assert_equal 0, one.reject { true }.size
    assert_equal 1, one.take(2).size
    assert_equal 0, one.drop(1).size
    assert_equal 1, one.filter { true }.size
    assert_equal one, one.first
    assert_equal one, one.last
    assert_equal 0, one.first(0).size
    assert_raises(ArgumentError) { one.take(-1) }
  end

  # A picture that was made bigger has its line made bigger with it: 5 around a
  # circle made 4 times as big is 20. The group's box had 5, and what was saved
  # was cut at its edges.
  def test_the_line_around_a_bigger_group_has_room
    dots = circle(3) + circle(2)
    wide = (3 * 4 + 10) * 2
    assert_size dots.scale(4).outlined(:navy, width: 5).bounds, wide
    assert_size circle(3).scale(4).outlined(:navy, width: 5).bounds, wide
    assert_size ((dots.scale(2) + circle(1)).scale(2) + circle(1)).outlined(:navy, width: 5).bounds, wide
    assert_size dots.scale(4).outlined(:navy, width: 5).opacity(0.5).bounds, wide
    assert_size Asobi::Motion.extent(dots.scale(4).pulse(to: 1).one_by_one.outlined(:navy, width: 5)), wide
    assert_size dots.scale(width: 4).outlined(:navy, width: 5).bounds, wide, 11
    size = by(:slider, :size)
    assert_size (circle(3 * size) + circle(1)).scale(4).outlined(:navy, width: 5).bounds, wide
    assert_size (circle(3).scale(4).spin.when_clicked + circle(1)).outlined(:navy, width: 5).bounds, wide
    [circle(3).scale(4).spin, circle(3).spin.scale(4), circle(3).scale(4).spin + circle(2), dots.scale(4).animate(2) { |d, t| d.rotate(t * 180) }].each do |moving|
      assert_size Asobi::Motion.extent(moving.outlined(:navy, width: 5)), wide
    end
    # Not made bigger: as before.
    assert_size dots.outlined(:navy, width: 5).bounds, 11
    assert_size dots.scale(0.5).outlined(:navy, width: 5).bounds, 8
    [:svg, :canvas].each do |renderer|
      moving = dots.scale(4).fade(every: 2).one_by_one.outlined(:navy, width: 5)
      assert_operator Asobi::Reel.of(moving, renderer:)["view"][2], :>=, wide, renderer
    end
  end

  # The same where the motion, the value or the click makes it bigger: the
  # whole loop counts, whichever frame was looked at first.
  def test_the_line_around_what_grows_has_room
    grow = ->(c, t) { c.scale(1 + (3 * t)) }
    a, b = [0, 0.9].map do |first|
      picture = circle(4).animate(1, &grow).outlined(:navy, width: 6)
      picture.at(first)
      picture.beside(square(10)).at(0.95).svg
    end
    assert_equal a, b
    last = 1 + (3 * 59 / 60.0)
    { circle(4).animate(1, &grow) => last, circle(4).pulse(to: 4) => 4, circle(4).pulse(to: 4).when_clicked => 4, circle(4).scale(1 + (3 * by(:mouse_x))) => 4,
      (circle(4) + circle(1)).pulse(to: 2).animate(1) { |c, t| c.scale(1 + t) } => 2 * (1 + (59 / 60.0)) }.each do |picture, times|
      [picture.outlined(:navy, width: 6), picture.repeat(2).outlined(:navy, width: 6)].each_with_index do |lined, i|
        view = Asobi::Reel.of(lined, renderer: :canvas)["view"]
        assert_operator view[2], :>=, 14 * times, "#{picture.inspect} #{i}"
        assert_operator view[2], :<, 14 * times * 1.2, "#{picture.inspect} #{i}: no more than it needs"
      end
    end
  end

  def test_an_animate_block_runs_once_a_frame_with_a_line_around_it
    runs = 0
    dots = circle(3) + circle(2)
    Asobi::Reel.of(dots.animate(1) { |c, t| (runs += 1) && c.scale(1 + t) }.outlined(:navy, width: 5).beside(circle(4)), renderer: :canvas)
    assert_equal 60, runs
  end

  def assert_size(box, width, height = width)
    assert_in_delta width, box.width, 1e-6
    assert_in_delta height, box.height, 1e-6
  end
end
