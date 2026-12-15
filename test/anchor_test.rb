# frozen_string_literal: true

require "test_helper"

# Points of a picture by name: rotate(around:), scale(from:), and align:
# on beside and above (DESIGN.md sections 5 and 14; in_row and in_column
# are in many_test.rb).
class AnchorTest < Minitest::Test
  POINTS = %i[origin center top bottom left right top_left top_right bottom_left bottom_right].freeze

  def test_around_the_origin_is_exactly_as_before
    pic = star.move(right: 7, up: 3).colored(:gold)
    assert_equal pic.rotate(30), pic.rotate(30, around: :origin)
    assert_equal pic.rotate(30), pic.rotate(30, around: [0, 0])
    assert_equal pic.rotate, pic.rotate(45, around: :origin)
    assert_equal pic.scale(2), pic.scale(2, from: :origin)
    assert_equal pic.scale(width: 2, height: 1), pic.scale(width: 2, height: 1, from: [0, 0])
    assert_equal pic.rotate(30).to_svg, pic.rotate(30, around: :origin).to_svg
    # A point that happens to be the origin gives the very same picture.
    assert_equal circle.rotate(30), circle.rotate(30, around: :center)
  end

  def test_a_needle_turns_around_its_foot
    needle = rect(2, 40).move(up: 10) # foot at y = 10, tip at y = -30
    # Pointing up, a quarter turn clockwise makes it point right, from its foot.
    assert_box needle.rotate(90, around: :bottom).bounds, 0, 9, 40, 11
    assert_box needle.rotate(180, around: :bottom).bounds, -1, 10, 1, 50
  end

  def test_rotate_around_the_centre_turns_in_place
    assert_box rect(30, 10).move(right: 20).rotate(90, around: :center).bounds, 15, -15, 25, 15
    assert_box square(10).rotate(180, around: [20, 0]).bounds, 35, -5, 45, 5
  end

  def test_a_bar_grows_up_from_its_foot
    bar = rect(8, 20)
    assert_box bar.scale(height: 3, from: :bottom).bounds, -4, -50, 4, 10
    assert_box bar.scale(2, from: :top_left).bounds, -4, -10, 12, 30
    assert_box square(10).scale(3, from: [5, 5]).bounds, -25, -25, 5, 5
  end

  def test_every_named_point_of_the_box
    pic = rect(20, 10).move(right: 30, down: 40) # x 20..40, y 35..45
    expected = {
      origin: [0, 0], center: [30, 40], top: [30, 35], bottom: [30, 45], left: [20, 40], right: [40, 40],
      top_left: [20, 35], top_right: [40, 35], bottom_left: [20, 45], bottom_right: [40, 45]
    }
    assert_equal POINTS.sort, expected.keys.sort
    expected.each do |name, (x, y)|
      # Scaled to nothing, the picture shrinks onto its point.
      assert_box pic.scale(0, from: name).bounds, x, y, x, y
      # Turned, the point stays where it is.
      turned = pic.rotate(90, around: name)
      assert_box turned.scale(0, from: [x, y]).bounds, x, y, x, y
    end
  end

  def test_names_can_be_strings_and_points_can_be_given
    pic = heart.move(right: 12, up: 4)
    assert_equal pic.rotate(30, around: :bottom), pic.rotate(30, around: "bottom")
    assert_equal pic.scale(2, from: :top_right), pic.scale(2, from: "top_right")
    centre = pic.bounds
    assert_equal pic.scale(2, from: :center), pic.scale(2, from: [centre.cx, centre.cy])
  end

  def test_the_box_includes_effects_like_bounds
    glow = rect(8, 20).glowing(4) # the glow reaches 6 below the bar
    assert_close 16.0, glow.bounds.y1
    assert_close 16.0, glow.scale(2, from: :bottom).bounds.y1 # the glow's foot stays
    assert_close 10.0, rect(8, 20).scale(2, from: :bottom).bounds.y1 # the bar's own foot
  end

  def test_an_empty_picture_has_its_points_at_the_origin
    assert_equal nothing.rotate(30), nothing.rotate(30, around: :bottom)
    assert_equal nothing.scale(2), nothing.scale(2, from: :top_left)
    assert_equal space(0, 0).rotate(30), space(0, 0).rotate(30, around: :center)
  end

  # A named point of a moving picture is on its room (D11, DESIGN.md
  # section 16), the place it takes over its whole loop, not on its box at
  # that moment: the point stays put while it plays.
  def test_a_motion_uses_its_room
    bar = rect(8, 20).drift(up: 10, every: 2)
    tall = bar.scale(height: 2, from: :bottom)
    assert_instance_of Asobi::Motion, tall
    foot = [bar.bounds.cx, bar.bounds.y1] # the bottom of the bar's room
    assert_equal [0.0, 10.0], foot
    [0, 0.5, 1, 1.5].each do |t|
      assert_equal bar.at(t).scale(height: 2, from: foot), tall.at(t)
    end
    turning = rect(2, 20).pulse.rotate(90, around: :bottom)
    assert_instance_of Asobi::Motion, turning
    room = rect(2, 20).pulse.bounds # pulsing to 1.2: 2.4 by 24
    assert_equal rect(2, 20).pulse.at(0.3).rotate(90, around: [room.cx, room.y1]), turning.at(0.3)
  end

  def test_a_reacting_part_uses_the_room_of_all_its_frames
    part = circle(5).pulse(to: 2).when_clicked
    room = part.bounds
    assert_close room.y1, part.scale(2, from: :bottom).bounds.y1
    assert_instance_of Asobi::Transformed, part.rotate(30, around: :top)
  end

  def test_unknown_points_teach_in_both_languages
    e = assert_raises(ArgumentError) { circle.rotate(30, around: :middle) }
    assert_includes e.message, "rotate needs around: to be a point of the picture"
    assert_includes e.message, ":origin, :center, :top, :bottom, :left, :right, :top_left, :top_right, :bottom_left, :bottom_right"
    assert_includes e.message, "or [x, y], like rotate(30, around: :bottom). You gave :middle."
    e = assert_raises(ArgumentError) { circle.scale(2, from: :centre) }
    assert_includes e.message, "scale needs from: to be a point of the picture"
    assert_includes e.message, "scale(height: 2, from: :bottom)"
    assert_includes e.message, "You gave :centre (did you mean :center?)."
    [[1, 2, 3], [1, "2"], [Float::NAN, 0], 5, nil, {}].each do |bad|
      e = assert_raises(ArgumentError) { circle.rotate(10, around: bad) }
      assert_includes e.message, "You gave #{bad.inspect}"
    end
    assert_raises(ArgumentError) { circle.pulse.rotate(10, around: :nowhere) } # a motion says so at once
    in_language(:ja) do
      e = assert_raises(ArgumentError) { circle.rotate(30, around: :middle) }
      assert_includes e.message, "rotate の around: には絵の点（:origin, :center"
      assert_includes e.message, "か [x, y] を渡してください（いまは :middle）"
      assert_includes e.message, "例：rotate(30, around: :bottom)"
      e = assert_raises(ArgumentError) { circle.scale(2, from: :centre) }
      assert_includes e.message, "（:center のことですか？）"
    end
  end

  # --- beside and above ------------------------------------------------------

  def test_beside_and_above_pass_align_on
    tops = square(10).beside(square(20), align: :top)
    assert_close(-10.0, tops[0].bounds.y0)
    assert_close(-10.0, tops[1].bounds.y0)
    assert_equal Asobi::Many.new([square(10), square(20)]).in_row(gap: 3, align: :bottom),
                 square(10).beside(square(20), gap: 3, align: :bottom)
    rights = square(10).above(square(20), gap: 2, align: :right)
    rights.each { assert_close 10.0, _1.bounds.x1 }
    assert_equal square(10).beside(square(20)), square(10).beside(square(20), align: :center)
    moving = circle(3).pulse.beside(square(20), align: :bottom)
    assert_instance_of Asobi::Motion, moving
    assert_close moving.at(0.5)[0].bounds.y1, moving.at(0.5)[1].bounds.y1
  end

  def test_beside_and_above_name_themselves_in_errors
    e = assert_raises(ArgumentError) { circle.beside(square, align: :left) }
    assert_includes e.message, "beside puts pictures side by side, so align: can be :top, :center, :bottom, like a.beside(b, align: :bottom)"
    assert_includes e.message, "which is for pictures stacked top to bottom (in_column, above)"
    e = assert_raises(ArgumentError) { circle.above(square, align: :top) }
    assert_includes e.message, "above stacks pictures top to bottom, so align: can be :left, :center, :right, like a.above(b, align: :left)"
    e = assert_raises(ArgumentError) { circle.above(square, align: :middle) }
    assert_includes e.message, "above can line pictures up by :left, :center, :right, like a.above(b, align: :left). You gave :middle."
    in_language(:ja) do
      e = assert_raises(ArgumentError) { circle.above(square, align: :top) }
      assert_includes e.message, "above は縦に積む言葉なので、align: には :left, :center, :right のどれかを渡してください（いまは :top。"
      e = assert_raises(ArgumentError) { circle.above(square, align: :middle) }
      assert_equal "above の align: には :left, :center, :right のどれかを渡してください（いまは :middle）。例：a.above(b, align: :left)", e.message
    end
  end
end
