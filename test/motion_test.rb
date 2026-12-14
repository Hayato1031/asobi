# frozen_string_literal: true

require "test_helper"
require "open3"
require "rbconfig"

class MotionTest < Minitest::Test
  WORDS = {
    spin: ->(a) { a.spin }, pulse: ->(a) { a.pulse }, sway: ->(a) { a.sway }, orbit: ->(a) { a.orbit },
    fade: ->(a) { a.fade }, flash: ->(a) { a.flash }, bounce: ->(a) { a.bounce }, drift: ->(a) { a.drift },
    shift_color: ->(a) { a.shift_color }, animate: ->(a) { a.animate { |pic, t| pic.rotate(t * 360) } }
  }.freeze

  # Answer +value+ from Asobi::Motion.reel while the block runs.
  def with_reel(value)
    original = Asobi::Motion.method(:reel)
    Asobi::Motion.define_singleton_method(:reel) { value }
    yield
  ensure
    Asobi::Motion.define_singleton_method(:reel, original)
  end

  def flower = ellipse(width: 12, height: 32).move(up: 22).repeat(8).in_fan
  def box_of(node) = node.box(Asobi::IDENTITY)

  # --- the Motion itself ---------------------------------------------------

  def test_motion_new_and_asobi_motion
    m = Asobi::Motion.new(2) { |s| circle.rotate(s * 10) }
    assert_equal 2.0, m.every
    assert_instance_of Float, m.every
    assert_equal circle.rotate(5), m.at(0.5)
    assert_kind_of Asobi::Node, m.at(1)
    assert_equal 1.0, Asobi.motion { circle }.every
    assert_equal "#<Asobi::Motion every 2s>", m.inspect
    assert_equal "#<Asobi::Motion every 0.5s>", circle.pulse(0.5).inspect
  end

  def test_block_may_answer_anything_with_to_art_or_a_motion
    assert_equal circle(3), Asobi.motion(1) { 3 }.at(0.2)
    assert_kind_of Asobi::Many, Asobi.motion(1) { [1, 2] }.at(0.2)
    m = Asobi.motion(1) { circle.spin }
    assert_equal circle.rotate(90), m.at(1)
  end

  def test_at_is_pure
    m = flower.spin.pulse.sway.colored(:crimson).repeat(3).in_row
    a = m.at(0.7)
    m.at(3.1)
    m.at(0.1)
    assert_equal a, m.at(0.7)
    assert_equal m.at(0.1), m.at(0.1)
  end

  def test_frames_are_lazy_and_one_loop
    calls = 0
    m = Asobi.motion(2) { |s| calls += 1; circle.move(right: s) }
    frames = m.frames(fps: 10)
    assert_instance_of Enumerator::Lazy, frames
    assert_equal 0, calls
    assert_equal 20, frames.to_a.size
    assert_equal 20, calls
    assert_equal m.at(0), frames.first
    assert_equal 30, circle.spin(every: 1).frames.count
    assert_equal 1, circle.spin(every: 0.01).frames(fps: 30).count
  end

  # --- each word: default, effect, loop ------------------------------------

  def test_defaults
    assert_equal 4.0, circle.spin.every
    assert_equal 1.0, circle.pulse.every
    assert_equal 2.0, circle.sway.every
    assert_equal 4.0, circle.orbit.every
    assert_equal 2.0, circle.fade.every
    assert_equal 0.5, circle.flash.every
    assert_equal 1.0, circle.bounce.every
    assert_equal 4.0, circle.drift.every
    assert_equal 4.0, circle.shift_color.every
    assert_equal 4.0, circle.animate { |pic, _t| pic }.every
  end

  def test_every_word_loops_seamlessly
    WORDS.each do |name, word|
      [square, flower, square.spin(every: 3)].each do |picture|
        m = word.call(picture)
        assert_equal m.at(0), m.at(m.every), "#{name} at 0 and at every"
        assert_equal m.at(0.3).svg, m.at(0.3 + 2 * m.every).svg, "#{name} repeats"
      end
    end
  end

  def test_spin
    s = square.spin
    assert_equal square, s.at(0)
    assert_equal square.rotate(90), s.at(1)
    assert_equal square.rotate(180), s.at(2)
    assert_equal square.rotate(-90), square.spin(every: 4, clockwise: false).at(1)
    assert_equal square.rotate(45), square.spin(8).at(1)
  end

  def test_pulse
    p = square.pulse
    assert_equal square, p.at(0)
    assert_close 24.0, p.at(0.5).width
    assert_close 30.0, square.pulse(every: 2, to: 1.5).at(1).width
    assert_operator p.at(0.25).width, :>, 20
  end

  def test_sway
    s = square.sway
    assert_equal square, s.at(0)
    assert_equal square.rotate(10).bounds, s.at(0.5).bounds
    assert_equal square.rotate(-10).bounds, s.at(1.5).bounds
    assert_equal square.rotate(25).bounds, square.sway(by: 25).at(0.5).bounds
  end

  def test_orbit
    o = circle.orbit
    assert_equal circle.move(up: 20), o.at(0)
    assert_box box_of(o.at(1)), 10, -10, 30, 10
    assert_box box_of(circle.orbit(50).at(2)), -10, 40, 10, 60
  end

  def test_fade
    f = circle.fade
    assert_equal circle, f.at(0)
    assert_equal circle.opacity(0.2), f.at(1)
    assert_equal circle.opacity(0.5), circle.fade(to: 0.5).at(1)
    # it multiplies an opacity already there when from: is omitted
    assert_equal circle.opacity(0.1), circle.opacity(0.5).fade.at(1)
    # with from:, it replaces the opacity so opacity(0) can come back
    rising = circle.fade(from: 0, to: 1)
    assert_equal circle.opacity(0), rising.at(0)
    assert_equal circle.opacity(1), rising.at(1)
    assert_equal circle.opacity(0), rising.at(2)
    assert_equal circle.opacity(1), circle.opacity(0).fade(from: 0, to: 1).at(1)
    assert_equal circle.opacity(1), circle.fade(from: 0).at(1) # to: defaults to 1 when from: is given
    assert_equal circle.opacity(0.3), circle.fade(from: 0.3, to: 0.9).at(0)
    assert_equal circle.opacity(0.9), circle.fade(from: 0.3, to: 0.9).at(1)
  end

  def test_flash
    f = circle.flash
    assert_equal circle.opacity(0), f.at(0)
    assert_equal circle.opacity(0), f.at(0.5)
    assert_equal circle.opacity(0), f.at_end
    assert_equal circle.opacity(0.81), f.at(0.05) # p = 0.1 -> (1 - 0.1)^2 = 0.81
    assert_equal circle.opacity(0.25), f.at(0.25) # p = 0.5 -> (1 - 0.5)^2 = 0.25
    assert_operator f.at(0.05).style[:opacity], :>, f.at(0.25).style[:opacity]
    assert_operator f.at(0.25).style[:opacity], :>, f.at(0.45).style[:opacity]
    # shorthand period, custom from/to, and opacity(0) recovery
    assert_equal 0.25, circle.flash(0.25).every
    assert_equal circle.opacity(0.25), circle.opacity(0).flash.at(0.25)
    custom = circle.flash(every: 1, from: 0.2, to: 1)
    assert_equal circle.opacity(0.2), custom.at(0)
    assert_equal circle.opacity(0.4), custom.at(0.5) # 0.2 + 0.8 * 0.25
  end

  def test_bounce
    b = circle.bounce
    assert_equal circle, b.at(0)
    assert_equal circle.move(up: 20), b.at(0.5)
    assert_equal circle.move(up: 30), circle.bounce(30, every: 2).at(1)
    # fast near the ground, slow at the top
    near_ground = b.at(0.1).bounds.cy - b.at(0).bounds.cy
    near_top = b.at(0.5).bounds.cy - b.at(0.4).bounds.cy
    assert_operator near_ground.abs, :>, near_top.abs * 3
  end

  def test_drift
    d = square.drift
    assert_equal square, d.at(0)
    assert_equal square.move(right: 20), d.at(2)
    assert_equal square.move(left: 30, up: 10), square.drift(left: 30, up: 10).at(2)
    assert_equal square.move(right: 15), square.drift(15).at(2)
    assert_equal square, square.drift(right: 0).at(2)
  end

  def test_shift_color
    s = circle.shift_color
    assert_equal circle.colored("#000000"), s.at(0)
    assert_equal circle.colored("#dc143c"), s.at(2)
    assert_equal circle.colored("#ffd700"), circle.shift_color(:gold).at(2)
    assert_equal circle.colored("#000080"), circle.shift_color(:navy, :gold).at(0)
    assert_equal circle.colored("#ffd700"), circle.shift_color(from: :navy, to: :gold, every: 2).at(1)
    # on a Many the colour sits on the group: colours inside are kept
    kept = circle(5).colored(:red).repeat(5).in_row.shift_color(:navy, :gold, every: 2)
    assert_equal "#ffd700", kept.at(1).style[:fill]
    assert_equal 5, kept.at(1).svg.scan(%(fill="red")).size
  end

  def test_shift_color_all_true_wins_over_colours_and_lines_inside
    dots = circle(5).colored(:red).repeat(5).in_row.shift_color(:red, :gold, every: 2, all: true)
    assert_equal "#ff0000", dots.at(0).style[:fill]
    assert_equal "#ffd700", dots.at(1).style[:fill]
    refute_includes dots.at(1).svg, "red"
    assert_equal circle(5).colored(:red).repeat(5).in_row.colored("#ffd700", all: true), dots.at(1)
    lines = line.repeat(3).in_row.shift_color(:navy, :gold, every: 2, all: true)
    assert_equal 3, lines.at(1).svg.scan(%(stroke="#ffd700")).size
    # the colours inside are cleared once, not at every frame: the frames share their pictures
    assert(dots.at(0.5).items.zip(dots.at(1).items).all? { |a, b| a.equal?(b) })
    # on a picture in motion, every moment is painted the same way
    moving = circle(5).colored(:red).repeat(3).in_row.spin.shift_color(:navy, :gold, every: 2, all: true)
    refute_includes moving.at(1).svg, "red"
    # on a single picture it is the same as without all:
    assert_equal circle.colored(:red).shift_color(:gold).at(1), circle.colored(:red).shift_color(:gold, all: true).at(1)
    e = assert_raises(ArgumentError) { circle.shift_color(:gold, all: "yes") }
    assert_includes e.message, "shift_color(:navy, :gold, all: true)"
    in_language(:ja) do
      e = assert_raises(ArgumentError) { circle.shift_color(:gold, all: "yes") }
      assert_includes e.message, "shift_color の all: には true か false を渡してください"
    end
  end

  def test_animate
    a = star.animate(2) { |pic, t| pic.rotate(t * 360) }
    assert_equal 2.0, a.every
    assert_equal star.rotate(90), a.at(0.5)
    seen = []
    circle.animate(4) { |pic, t| seen << t; pic }.frames(fps: 1).to_a
    assert_equal [0.0, 0.25, 0.5, 0.75], seen
    assert_equal circle.spin.at(1), circle.animate { |pic, _t| pic.spin }.at(1)
  end

  # --- lifting the picture words -------------------------------------------

  def test_every_picture_word_on_a_motion
    m = circle.spin(every: 4)
    t = 1
    base = m.at(t)
    {
      ->(x) { x.move(right: 5, up: 2) } => nil, ->(x) { x.rotate(30) } => nil, ->(x) { x.scale(2) } => nil,
      ->(x) { x.scale(width: 2, height: 1) } => nil, ->(x) { x.scale(3) } => nil, ->(x) { x.scale(0.5) } => nil,
      ->(x) { x.mirror } => nil, ->(x) { x.flip } => nil, ->(x) { x.colored(:crimson) } => nil,
      ->(x) { x.outlined(:navy, width: 2) } => nil, ->(x) { x.stroke(:red) } => nil, ->(x) { x.opacity(0.3) } => nil,
      ->(x) { x.repeat(3) } => nil, ->(x) { x * 4 } => nil
    }.each_key do |word|
      lifted = word.call(m)
      assert_instance_of Asobi::Motion, lifted
      assert_equal word.call(base), lifted.at(t)
    end
  end

  def test_every_many_word_on_a_motion
    m = circle(3).repeat(6).spin
    base = m.at(1)
    words = [
      ->(x) { x.in_row(gap: 2) }, ->(x) { x.in_column(2) }, ->(x) { x.in_grid(columns: 3) },
      ->(x) { x.in_ring(40) }, ->(x) { x.in_fan(over: 90) }, ->(x) { x.in_spiral },
      ->(x) { x.scattered(seed: 7) }, ->(x) { x.change_each { |one, t| one.scale(1 + t) } },
      ->(x) { x.colored(:red, :blue) }
    ]
    words.each do |word|
      lifted = word.call(m)
      assert_instance_of Asobi::Motion, lifted
      assert_equal word.call(base), lifted.at(1)
    end
  end

  def test_many_words_on_a_single_picture_motion
    m = circle.spin
    assert_equal circle.rotate(90).in_ring, m.in_ring.at(1)
    assert_instance_of Asobi::Many, m.in_grid.at(1)
    assert_equal circle.rotate(90).change_each { |one| one.scale }, m.change_each { |one| one.scale }.at(1)
    assert_equal 1, m.scattered.at(2).size
  end

  def test_the_design_example
    m = flower.spin(every: 8).pulse(every: 1).colored(:crimson).repeat(6).in_ring
    assert_equal 8.0, m.every
    # The ring is as big as the flowers' room needs (D11): spinning and
    # pulsing, each takes a square of 1.2 times the flower's reach.
    room = flower.spin(every: 8).pulse(every: 1).bounds
    radius = 2.2 * Math.hypot(room.x1, room.y1)
    expected = flower.rotate(112.5).scale(1.2).colored(:crimson).repeat(6).in_ring(radius:)
    assert_equal expected.svg, m.at(2.5).svg # spin 2.5/8 of a turn, pulse halfway
  end

  # --- combining motions ---------------------------------------------------

  def test_motion_of_motion_and_lcm
    assert_equal 4.0, circle.spin(every: 4).pulse(every: 1).every
    assert_equal 6.0, circle.spin(every: 2).pulse(every: 3).every
    assert_equal 3.0, circle.spin(every: 1.5).pulse(every: 1).every
    assert_equal 1.0, circle.spin(every: 1.0 / 3).pulse(every: 0.5).every
    assert_close 0.3, circle.spin(every: 0.1).pulse(every: 0.3).every
    assert_equal 11.0, circle.spin(every: 7).pulse(every: 11).every
    assert_equal 59.0, circle.spin(every: 59).pulse(every: 1).every
    assert_equal 12.0, circle.spin(every: 3).on(square.pulse(every: 4)).every
  end

  def test_combined_loops_seamlessly
    m = square.spin(every: 0.1).pulse(every: 0.3).on(circle.sway(every: 0.2))
    assert_close 0.6, m.every
    assert_equal m.at(0), m.at(m.every)
  end

  def test_mixing_pictures_and_motions_both_ways
    dot = circle(4)
    moving = dot.pulse
    ring_ = ring
    t = 0.5
    pairs = {
      on: [ring_.on(moving), ring_.on(moving.at(t)), moving.on(ring_), moving.at(t).on(ring_)],
      under: [ring_.under(moving), ring_.under(moving.at(t)), moving.under(ring_), moving.at(t).under(ring_)],
      plus: [ring_ + moving, ring_ + moving.at(t), moving + ring_, moving.at(t) + ring_],
      beside: [ring_.beside(moving, gap: 3), ring_.beside(moving.at(t), gap: 3),
               moving.beside(ring_), moving.at(t).beside(ring_)],
      above: [ring_.above(moving), ring_.above(moving.at(t)), moving.above(ring_, gap: 2),
              moving.at(t).above(ring_, gap: 2)]
    }
    # on, under and + only stack: the picture at a moment is 0.3's.
    pairs.slice(:on, :under, :plus).each do |name, (a, a_still, b, b_still)|
      assert_instance_of Asobi::Motion, a, name
      assert_instance_of Asobi::Motion, b, name
      assert_equal a_still, a.at(t), name
      assert_equal b_still, b.at(t), name
    end
    # beside and above place the moving dot by its room (D11): a still
    # stand-in as big as the room (space(9.6), the dot at 1.2 times) is
    # placed just the same, and so is the ring, at every moment.
    stand_in = Asobi.space(9.6)
    { beside: [ring_.beside(stand_in, gap: 3), stand_in.beside(ring_)],
      above: [ring_.above(stand_in), stand_in.above(ring_, gap: 2)] }.each do |name, stills|
      a, _, b, = pairs.fetch(name)
      [[a, stills[0]], [b, stills[1]]].each do |motion, still|
        assert_instance_of Asobi::Motion, motion, name
        [0, 0.25, t].each do |time|
          frame = motion.at(time)
          ring_at = frame.find { _1.bounds.width > 30 }
          assert_equal still.find { _1.bounds.width > 30 }, ring_at, "#{name} at #{time}"
          dot_at = (frame.items - [ring_at]).first
          spot = (still.items - [still.find { _1.bounds.width > 30 }]).first.bounds
          assert_in_delta spot.cx, dot_at.bounds.cx, 1e-9, "#{name} at #{time}"
          assert_in_delta spot.cy, dot_at.bounds.cy, 1e-9, "#{name} at #{time}"
        end
      end
    end
    both = circle.spin.beside(square.pulse)
    still = circle.rotate(90).beside(Asobi.space(24)) # the square's room: 1.2 times
    assert_equal still[0], both.at(1)[0]
    assert_equal square.move(right: still[1].bounds.cx), both.at(1)[1]
  end

  def test_arrays_ranges_and_hashes_with_motions
    m = circle.spin
    list = [square, m].to_art
    assert_instance_of Asobi::Motion, list
    assert_equal [square, circle.rotate(90)].to_art, list.at(1)

    # A table places a moving cell by its room (D11): the same as a still
    # stand-in as big as the room, at every moment.
    nested = [[1, m], [m.pulse, 2]].to_art
    assert_instance_of Asobi::Motion, nested
    pulse_room = m.pulse.bounds
    stand_in = Asobi.space(pulse_room.width, pulse_room.height)
    still = [[1, m.at(0.5)], [stand_in, 2]].to_art
    [0, 0.5].each { |time| assert_equal still_cells(still), still_cells(nested.at(time)) }

    table = { m => "spin", "dot" => circle.pulse }.to_art
    assert_instance_of Asobi::Motion, table
    room = circle.pulse.bounds
    still = { m.at(0.5) => "spin", "dot" => Asobi.space(room.width, room.height) }.to_art
    [0, 0.5].each { |time| assert_equal still_cells(still), still_cells(table.at(time)) }

    assert_equal 4.0, Asobi.art([1, [2, m]]).every
    assert_equal [1, 2].to_art, Asobi.art([1, 2]) # still pictures stay pictures
  end

  # Where the still cells of a table sit (the numbers and words): the
  # moving cells change, the still ones do not move at all (D11).
  def still_cells(table)
    leaves = ->(node) { node.is_a?(Asobi::Many) ? node.items.flat_map { leaves.(_1) } : [node] }
    leaves.(table).filter_map do |cell|
      inner = cell.is_a?(Asobi::Transformed) ? cell.art : cell
      still = inner.is_a?(Asobi::Text) || (inner.is_a?(Asobi::Circle) && inner.r < 5)
      still ? [cell.bounds.cx.round(9), cell.bounds.cy.round(9)] : nil
    end
  end

  def test_as_may_be_a_motion
    m = [1, 2].to_art(as: star.spin)
    assert_instance_of Asobi::Motion, m
    # placed by the spinning star's room (D11), drawn as it is at 1 second
    frame = m.at(1)
    assert_equal 2, frame.size
    assert_equal m.at(0).map { [_1.matrix.e, _1.matrix.f] }, frame.map { [_1.matrix.e, _1.matrix.f] }
    frame.each { assert_in_delta 0.0, _1.matrix.a, 1e-12 } # a quarter turn at 1 second
    # A number sizes the spinning star by its room (D11): the same size all
    # the way round, where 0.3 resized it at each moment.
    room = star.spin.bounds
    sized = 8.to_art(as: star.spin)
    assert_equal star.rotate(90).scale(8 / (room.width / 2.0)), sized.at(1)
    assert_equal star.scale(8 / (room.width / 2.0)), sized.at(0)
  end

  class Planet
    def to_art = Asobi.circle(5).orbit(radius: 30)
  end

  class Pet
    include Asobi::Art
    def to_art = Asobi.square(4).spin
  end

  def test_a_class_whose_to_art_is_a_motion
    planet = Planet.new
    sun = circle(10).on(planet)
    assert_instance_of Asobi::Motion, sun
    assert_equal circle(10).on(circle(5).move(right: 30)), sun.at(1)
    assert_instance_of Asobi::Motion, [planet, planet].to_art
    assert_instance_of Asobi::Motion, planet.to_art.colored(:gold)
    assert_instance_of Asobi::Motion, Asobi.art(planet)

    pet = Pet.new
    assert_equal square(4).rotate(90).move(up: 3), pet.move(up: 3).at(1)
    assert_equal square(4).rotate(45).scale(1.2).svg, pet.pulse.at(0.5).svg
  end

  # --- one_by_one ----------------------------------------------------------

  def test_one_by_one_makes_a_wave
    dots = circle(3).repeat(12).in_ring
    wave = dots.pulse(every: 1).one_by_one
    assert_equal 1.0, wave.every
    frame = wave.at(0.25)
    assert_operator frame.items.map { _1.width.round(9) }.uniq.size, :>=, 6
    # item i is the plain pulse, i twelfths of a second late
    # item i is pulsed around its own centre, i twelfths of a second late
    dots.items.each_with_index do |dot, i|
      c = dot.bounds
      expected = circle(3).pulse(every: 1).at(0.25 - i / 12.0).move(right: c.cx, down: c.cy)
      assert_equal expected.svg, frame.items[i].svg
    end
    assert_equal wave.at(0), wave.at(1)
  end

  def centres(node) = node.items.map { |item| [item.bounds.cx.round(9), item.bounds.cy.round(9)] }

  def test_one_by_one_turns_and_grows_each_in_place
    ring_ = circle(4).repeat(12).in_ring(radius: 30)
    squares = square(6).repeat(8).in_ring(radius: 30)
    rest = centres(ring_)
    square_rest = centres(squares)
    [0, 0.13, 0.25, 0.5, 0.71, 0.9].each do |t|
      assert_equal rest, centres(ring_.pulse(every: 1, to: 1.8).one_by_one.at(t)), "pulse at #{t}"
      assert_equal square_rest, centres(squares.spin(every: 1).one_by_one.at(t)), "spin at #{t}"
      assert_equal square_rest, centres(squares.sway(every: 1, by: 30).one_by_one.at(t)), "sway at #{t}"
    end
    # each dot really grows: at its peak a dot is 1.8 times as wide
    sizes = ring_.pulse(every: 1, to: 1.8).one_by_one.at(0.5).items.map { _1.width.round(6) }
    assert_includes sizes, (8 * 1.8).round(6)
    # spin in place: a square a quarter of the way round is turned 90 degrees where it stands
    first = squares.items.first
    turned = squares.spin(every: 1).one_by_one.at(0.25).items.first
    assert_equal first.bounds, turned.bounds
  end

  def test_without_one_by_one_the_group_moves_as_a_whole
    ring_ = circle(4).repeat(12).in_ring(radius: 30)
    assert_equal ring_.scale(1.8), ring_.pulse(every: 1, to: 1.8).at(0.5)
    assert_equal ring_.rotate(90), ring_.spin(every: 4).at(1)
    refute_equal centres(ring_), centres(ring_.pulse(every: 1, to: 1.8).at(0.5))
  end

  def test_one_by_one_leaves_moving_and_colouring_words_alone
    dots = circle(3).repeat(5).in_row(gap: 4)
    { bounce: ->(x) { x.bounce }, drift: ->(x) { x.drift(right: 10) }, orbit: ->(x) { x.orbit(20) },
      fade: ->(x) { x.fade }, flash: ->(x) { x.flash }, shift_color: ->(x) { x.shift_color(:gold) } }.each do |name, word|
      staggered = word.call(dots).one_by_one.at(0.3)
      dots.items.each_with_index do |dot, i|
        late = 0.3 - i * word.call(dots).every / 5
        assert_equal word.call(dot).at(late).svg, staggered.items[i].svg, "#{name} item #{i}"
      end
    end
  end

  def test_one_by_one_gap
    dots = square.repeat(3)
    s = dots.spin(every: 4).one_by_one(gap: 1)
    assert_equal [square.rotate(90), square, square.rotate(-90)], s.at(1).items
    assert_equal s.at(1).items, dots.spin.one_by_one(1).at(1).items
  end

  def test_one_by_one_on_a_single_picture_changes_nothing
    plain = square.pulse
    staggered = square.pulse.one_by_one
    [0, 0.2, 0.5, 0.9].each { |t| assert_equal plain.at(t), staggered.at(t) }
  end

  def test_one_by_one_after_chained_words
    dots = circle(3).repeat(6)
    chained = dots.pulse.colored(:red).in_ring.one_by_one
    expected = dots.pulse.one_by_one.colored(:red).in_ring
    assert_equal expected.at(0.3), chained.at(0.3)
    refute_equal dots.pulse.colored(:red).in_ring.at(0.3), chained.at(0.3)
    # the last motion word is the one staggered
    late = dots.spin.pulse.one_by_one.at(0.5).items
    assert_equal dots.spin.at(0.5).items.map(&:width).uniq.size, 1
    assert_operator late.map(&:width).uniq.size, :>, 1
    # mixed with a still picture, it still finds the word
    mixed = ring.on(dots.in_ring.pulse).one_by_one
    assert_instance_of Asobi::Motion, mixed
  end

  def test_one_by_one_without_a_motion_word
    error = assert_raises(ArgumentError) { circle.repeat(3).colored(:red).one_by_one }
    assert_includes error.message, "pulse(every: 1).one_by_one"
    assert_raises(ArgumentError) { Asobi.motion { circle }.one_by_one }
    assert_raises(ArgumentError) { circle.repeat(3).pulse.one_by_one.one_by_one }
    assert_raises(ArgumentError) { circle.spin.on(square.pulse).one_by_one } # two words: which one?
    in_language(:ja) do
      assert_includes assert_raises(ArgumentError) { circle.one_by_one }.message, "直後"
    end
  end

  # --- picking, while it moves (0.4.0, DESIGN.md section 16) ---------------

  def turning_ring = star(radius: 6).repeat(12).in_ring.spin(every: 8)
  MOMENTS = [0, 0.7, 2.5, 4, 7.9].freeze

  def test_picking_takes_pictures_from_inside_and_they_go_on_moving
    ring = turning_ring
    half = ring.take(6)
    assert_instance_of Asobi::Motion, half
    assert_equal 8.0, half.every
    MOMENTS.each do |t|
      whole = ring.at(t)
      assert_equal whole.items.take(6), half.at(t).items, "take(6) at #{t}"
      assert_equal whole.style, half.at(t).style
      assert_equal whole.items.drop(6), ring.drop(6).at(t).items, "drop(6) at #{t}"
      assert_equal whole.items.last(2), ring.last(2).at(t).items, "last(2) at #{t}"
    end
    [ring[0..5], ring[0, 6], ring.slice(0...6), ring.first(6)].each do |same|
      assert_instance_of Asobi::Motion, same
      assert_equal half.at(2.5), same.at(2.5)
    end
    # Some pictures are a Motion, even none at all.
    [ring.take(0), ring[20..25], ring.drop(12)].each do |none|
      assert_instance_of Asobi::Motion, none
      assert_empty none.at(1).items
    end
  end

  def test_one_picture_is_its_motion_or_nil_when_there_is_none
    ring = turning_ring
    { ring[0] => 0, ring[-1] => 11, ring.first => 0, ring.last => 11, ring.slice(3) => 3 }.each do |one, i|
      assert_instance_of Asobi::Motion, one
      MOMENTS.each { |t| assert_equal ring.at(t).items[i], one.at(t), "picture #{i} at #{t}" }
    end
    assert_nil ring[12]
    assert_nil ring[-13]
    assert_nil ring.take(0).first
    assert_nil ring.take(0).last
  end

  def test_a_single_picture_in_motion_is_a_group_of_one
    dot = circle(5)
    pulse = dot.pulse
    assert_equal Asobi::Many.new([pulse.at(0.5)]), pulse.take(3).at(0.5)
    assert_equal pulse.at(0.5), pulse.first.at(0.5)
    assert_equal pulse.at(0.25), pulse[0].at(0.25)
    assert_nil pulse[1]
    assert_empty pulse.drop(1).at(0.5).items
  end

  def test_the_block_sees_each_picture_at_0_seconds_once_and_what_it_picks_stays_picked
    ring = turning_ring
    seen = []
    right = ring.select { |star| seen << star; star.bounds.cx > 1e-9 }
    assert_equal ring.at(0).items, seen, "once, the pictures at 0 seconds, in order"
    assert_instance_of Asobi::Motion, right
    numbers = (1..5).to_a # the stars on the right at 0 seconds
    MOMENTS.each { |t| assert_equal ring.at(t).items.values_at(*numbers), right.at(t).items, "at #{t}" }
    assert_equal 12, seen.size, "playing asks the block nothing more"
    assert_operator right.at(4).items.map { _1.bounds.cx }.max, :<, 0, "half a turn on: the same stars, now on the left"

    odd = ring.select.with_index { |_, i| i.odd? }
    assert_instance_of Asobi::Motion, odd
    assert_equal ring.at(1).items.values_at(1, 3, 5, 7, 9, 11), odd.at(1).items
    assert_equal odd.at(1), ring.filter.with_index { |_, i| i.odd? }.at(1)
    assert_equal odd.at(1), ring.reject.with_index { |_, i| i.even? }.at(1)
    assert_equal right.at(3), ring.filter { _1.bounds.cx > 1e-9 }.at(3)
    assert_equal ring.at(3).items.values_at(0, *(6..11)), ring.reject { _1.bounds.cx > 1e-9 }.at(3).items
    %i[select filter reject].each do |word|
      found = ring.public_send(word)
      assert_instance_of Enumerator, found, "#{word} without a block (not Kernel#select)"
      assert_nil found.size, "the size is not counted"
    end
  end

  def test_one_by_one_keeps_its_delays_when_picked
    dots = star(radius: 6).repeat(12).in_ring
    wave = dots.pulse(every: 1, to: 2).one_by_one
    [0.1, 0.3, 0.55].each do |t|
      assert_equal wave.at(t).items.take(6), wave.take(6).at(t).items, "half the wave at #{t}"
      assert_equal wave.at(t).items.drop(6), wave.drop(6).at(t).items
      assert_equal wave.take(6).at(t), dots.pulse(every: 1, to: 2).take(6).one_by_one.at(t), "the same wave either way"
    end
  end

  def test_pictures_put_together_are_picked_part_by_part
    row = star.spin.repeat(3).in_row
    [0, 1, 2.5].each { |t| assert_equal row.at(t).items.take(2), row.take(2).at(t).items }
    both = [circle(4).spin(every: 2), square(5).pulse(every: 3)].to_art
    assert_equal 6.0, both.every
    [0.5, 1.5].each do |t|
      assert_equal both.at(t).items[0], both.first.at(t)
      assert_equal both.at(t).items.drop(1), both.drop(1).at(t).items
    end
  end

  # Frames (animate, Asobi.motion) are picked by number in every frame: a
  # frame without that picture draws none of it.
  def test_frames_are_picked_by_number_in_every_frame
    shrinking = Asobi.motion(2) { |s| circle(2).repeat(s < 1 ? 3 : 1).in_row(gap: 2) }
    last = shrinking[2]
    assert_instance_of Asobi::Motion, last, "there is a third circle at 0 seconds"
    assert_equal shrinking.at(0.5).items[2], last.at(0.5)
    assert_equal Asobi.nothing, last.at(1.5)
    assert_equal 1, shrinking.take(2).at(1.5).size
    kept = shrinking.select.with_index { |_, i| i.positive? }
    assert_equal 2, kept.at(0.5).size
    assert_empty kept.at(1.5).items
    turning = star.repeat(4).in_row.animate(2) { |pic, t| pic.rotate(t * 90) }
    assert_equal turning.at(0.5).items.take(2), turning.take(2).at(0.5).items
  end

  def test_trail_and_reactions_go_through_and_are_put_back
    ring = turning_ring
    trailed = ring.trail.take(3)
    assert_instance_of Asobi::Motion::Plan::Trail, trailed.plan
    MOMENTS.each { |t| assert_equal ring.take(3).trail.at(t), trailed.at(t), "trail at #{t}" }
    slow = ring.trail(count: 3, gap: 0.2).drop(9)
    assert_equal [3, 0.2, false], slow.plan.to_h.values_at(:count, :gap, :tidy)
    assert_equal ring.drop(9).trail(count: 3, gap: 0.2).at(1.1), slow.at(1.1)
    seen = 0
    ring.trail.select { seen += 1 }
    assert_equal 12, seen, "the block sees the stars, not the copies"

    pulsing = ring.pulse(every: 1).when_pressed("1", toggle: true).sounding(:pop)
    picked = pulsing.take(3)
    assert_instance_of Asobi::Motion::Plan::React, picked.plan
    fields = ->(m) { m.plan.to_h.except(:source, :targets) }
    assert_equal fields.(pulsing), fields.(picked), "the same fields"
    assert_equal({ turn: "key", key: "1", toggle: true, sound: "pop" }, fields.(picked).compact)
    again = ring.pulse(every: 1).take(3).when_pressed("1", toggle: true)
    MOMENTS.each { |t| assert_equal again.at(t), picked.at(t), "the reaction at #{t}" }
    assert_nil pulsing[12]
    assert_instance_of Asobi::Motion::Plan::React, pulsing.select.with_index { |_, i| i.even? }.plan
    valued = ring.pulse(every: 1, to: 2).by(:mic, :low).last(4)
    assert_equal ["value", "mic", "low"], [valued.plan.turn, valued.plan.from, valued.plan.what]
  end

  def test_picking_keeps_what_a_reaction_would_follow_and_takes_the_room_of_what_it_picks
    dots = circle(3).repeat(12).in_ring(radius: 30)
    half = dots.pulse(every: 2, to: 2).take(6)
    assert_equal 1.0, half.peak, "a reaction by value still goes to the farthest point"
    assert_kind_of Asobi::Reaction, half.by(:mic)
    expected = Asobi::Box.union(dots.items.first(6).map { Asobi::Box.union([_1.bounds, _1.scale(2).bounds]) })
    assert_box half.bounds, expected.x0, expected.y0, expected.x1, expected.y1
  end

  def test_picking_teaches_a_wrong_count_as_many_does
    ring = turning_ring
    { -> { ring.take(-1) } => "take(3)", -> { ring.take("3") } => "take(3)", -> { ring.first(1.5) } => "first(3)",
      -> { ring.drop(-2) } => "drop(3)", -> { ring.spin.trail.last(-1) } => "last(3)",
      -> { ring.pulse.when_clicked.take(-1) } => "take(3)" }.each do |pick, example|
      e = assert_raises(ArgumentError) { pick.call }
      assert_includes e.message, "a whole number of count (0 or more)"
      assert_includes e.message, "like dots.#{example}"
    end
    assert_raises(TypeError) { ring["a"] }
    in_language(:ja) do
      e = assert_raises(ArgumentError) { ring.take(-1) }
      assert_includes e.message, "take の count には 0 以上の整数を渡してください（いまは -1）"
      assert_includes e.message, "例：dots.take(3)"
    end
  end

  # --- randomness ----------------------------------------------------------

  def test_scatter_before_the_motion_happens_once
    Asobi::Random.reset_calls!
    stars = star.repeat(20).scattered
    m = stars.spin
    calls = Asobi::Random.calls
    m.frames(fps: 5).to_a
    assert_equal calls, Asobi::Random.calls, "sampling must not move the counter"
    assert_equal stars, m.at(0)
    assert_equal stars.rotate(90), m.at(1)
  end

  def test_scatter_after_the_motion_is_stable_every_frame
    m = circle(3).repeat(20).spin.scattered
    centres = ->(node) { node.items.map { |s| [s.bounds.cx.round(6), s.bounds.cy.round(6)] } }
    assert_equal centres.(m.at(0)), centres.(m.at(1.3))
    assert_equal centres.(m.at(0)), centres.(m.at(3.7))
    assert_equal m.at(2), m.at(2)
    assert_equal m.at(0), m.at(4)
  end

  def test_scatter_inside_a_block_is_stable
    m = Asobi.motion(2) { |s| circle(2).repeat(10).scattered.rotate(s * 10) }
    assert_equal m.at(0.5), m.at(0.5)
    assert_equal m.at(0), m.at(0.0)
  end

  def test_same_sketch_same_motion_after_reset
    Asobi::Random.reset_calls!
    a = star.repeat(10).spin.scattered.at(1)
    Asobi::Random.reset_calls!
    b = star.repeat(10).spin.scattered.at(1)
    assert_equal a, b
  end

  # --- errors --------------------------------------------------------------

  def test_asobi_art_of_a_motion_teaches_at
    error = assert_raises(TypeError) { Asobi.art(circle.spin) }
    assert_includes error.message, "at(0)"
    assert_includes error.message, "in motion"
    assert_raises(TypeError) { circle.spin.to_svg }
    in_language(:ja) do
      message = assert_raises(TypeError) { Asobi.art(circle.spin) }.message
      assert_includes message, "動いている絵"
      assert_includes message, "at(0)"
    end
  end

  def test_bad_numbers_teach
    assert_includes assert_raises(ArgumentError) { circle.spin(every: 0) }.message, "spin(every: 4)"
    assert_raises(ArgumentError) { circle.spin(every: -1) }
    assert_raises(TypeError) { circle.pulse(to: "big") }
    assert_raises(ArgumentError) { circle.fade(to: 2) }
    assert_raises(ArgumentError) { circle.fade(from: -0.1) }
    assert_raises(ArgumentError) { circle.fade(from: 2) }
    assert_raises(ArgumentError) { circle.flash(every: 0) }
    assert_raises(ArgumentError) { circle.flash(from: -1) }
    assert_raises(ArgumentError) { circle.flash(to: 2) }
    assert_raises(TypeError) { circle.drift(right: :far) }
    assert_raises(ArgumentError) { circle.shift_color(:not_a_colour) }
    assert_raises(ArgumentError) { Asobi::Motion.new(0) { circle } }
    assert_raises(TypeError) { circle.spin.at("now") }
    assert_raises(ArgumentError) { circle.spin.frames(fps: 0) }
    assert_raises(ArgumentError) { circle.spin.one_by_one(gap: -1) }
    in_language(:ja) do
      assert_includes assert_raises(ArgumentError) { circle.spin(every: 0) }.message, "0 より大きい"
    end
  end

  def test_blocks_are_asked_for
    assert_includes assert_raises(ArgumentError) { Asobi::Motion.new(2) }.message, "Asobi.motion(2)"
    assert_includes assert_raises(ArgumentError) { circle.animate(2) }.message, "animate(4)"
    in_language(:ja) { assert_includes assert_raises(ArgumentError) { Asobi.motion }.message, "ブロック" }
  end

  def test_save_goes_to_the_reel
    calls = []
    fake = Object.new
    fake.define_singleton_method(:save) { |thing, path, **options| calls << [thing, path, options]; path }
    m = circle.spin
    with_reel(fake) { m.save("spin.html", fps: 12) }
    assert_equal [[m, "spin.html", { fps: 12 }]], calls

    with_reel(nil) do
      error = assert_raises(NameError) { m.save("spin.html") }
      assert_includes error.message, "at(0).save"
      in_language(:ja) { assert_includes assert_raises(NameError) { m.save("x.html") }.message, "Reel" }
    end
  end

  # --- measuring -----------------------------------------------------------

  def test_bounds_cover_the_whole_loop
    assert_box circle.orbit(radius: 30).bounds, -40, -40, 40, 40, 0.5
    assert_close 24.0, square.pulse.width, 0.01
    assert_equal 10.0, circle(5).orbit.at(1).bounds.cx # radius twice the size (5): the larger side
    assert_close 20.0, circle(5).drift.width, 0.01
  end

  def test_still_pictures_are_unchanged
    assert_instance_of Asobi::Many, circle.on(square)
    assert_instance_of Asobi::Many, [1, 2, 3].to_art
    assert_instance_of Asobi::Transformed, circle.move(up: 2)
  end

  # --- pure mode -----------------------------------------------------------

  def test_pure_mode_has_motion_and_leaves_ruby_alone
    lib = File.expand_path("../lib", __dir__)
    script = <<~RUBY
      require "asobi/pure"
      raise "Integer changed" if 1.respond_to?(:to_art)
      raise "Array changed" if [].respond_to?(:to_art)
      raise "Object changed" if Object.private_method_defined?(:circle)
      m = Asobi.circle.spin.pulse
      raise "motion" unless m.is_a?(Asobi::Motion) && m.every == 4.0
      raise "array" unless Asobi.art([1, m]).is_a?(Asobi::Motion)
      raise "at" unless m.at(1) == Asobi.circle.rotate(90)
      print "ok"
    RUBY
    out, err, status = capture3_utf8(RbConfig.ruby, "-I", lib, "-e", script)
    assert status.success?, err
    assert_equal "ok", out
  end
end
