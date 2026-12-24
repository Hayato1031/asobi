# frozen_string_literal: true

require "test_helper"

# dots.reduce(:+) is a group in a group in a group, as deep as there are
# dots. A walk that calls itself for each of them takes that much of Ruby's
# stack, and ruby.wasm, the playground's Ruby, stops for good at about 30
# ("RuntimeError: unreachable"): no error a sketch could show. An ordinary
# Ruby has room for thousands, so these tests measure how deep the calls go:
# 60 pictures may take no more of the stack than 20.
class DeepGroupsTest < Minitest::Test
  Many = Asobi::Many
  Reel = Asobi::Reel

  def dots(count) = Array.new(count) { |i| circle(3).move(right: i * 4 - 80, up: i) }
  def squares(count) = Array.new(count) { |i| square(5).move(right: i).spin(every: 1 + i % 2) }

  STILL = {
    "+" => ->(dots) { dots.reduce(:+).colored(:crimson) },
    "on" => ->(dots) { dots.reduce(:on) },
    "beside" => ->(dots) { dots.reduce(:beside) },
    "moved" => ->(dots) { dots.reduce(:+).move(right: 5).rotate(10).scale(2, from: :bottom) },
    "moved each time" => ->(dots) { dots.reduce { |a, b| (a + b).rotate(3) } },
    "all: true" => ->(dots) { dots.map { _1.colored(:gold) }.reduce(:+).colored(:navy, all: true) },
    "gradient and glow" => ->(dots) { dots.reduce(:+).colored(from: :gold, to: :navy).glowing },
    "clipped" => ->(dots) { dots.reduce(:+).clipped_by(dots.reduce(:+)) },
    "kaleidoscope" => ->(dots) { dots.reduce(:+).kaleidoscope(5) },
    "reacting" => ->(dots) { dots.map { _1.pulse.when_clicked }.reduce(:+) }
  }.freeze

  MOVING = {
    "spin" => ->(dots, _) { dots.reduce(:+).spin(every: 0.2) },
    "animate" => ->(dots, _) { dots.reduce(:+).animate(0.1) { |all, t| all.rotate(t * 90) } },
    "trail" => ->(dots, _) { dots.reduce(:+).orbit(20, every: 0.2).trail(3) },
    "one mover" => ->(dots, _) { dots.reduce(:+) + circle(3).orbit(20, every: 0.2) },
    "movers" => ->(_, squares) { squares.reduce(:+) },
    "movers, on" => ->(_, squares) { squares.reduce(:on) },
    "movers, changed" => ->(_, squares) { squares.reduce(:+).colored(:navy).move(up: 3).glowing },
    "movers, spinning" => ->(_, squares) { squares.reduce(:+).spin(every: 2) },
    "frames" => ->(dots, _) { dots.map { |dot| dot.animate(0.1) { |one, t| one.rotate(t * 90) } }.reduce(:+) }
  }.freeze

  # The most calls inside one another while the block runs.
  def depth
    deepest = 0
    trace = TracePoint.new(:call, :b_call) do
      now = caller_locations(1).size
      deepest = now if now > deepest
    end
    trace.enable { yield }
    deepest
  end

  def assert_no_deeper(what)
    few, many = [20, 60].map { |count| depth { yield count } }
    assert_operator many, :<=, few + 3, "#{what}: 60 pictures go #{many} calls deep, 20 only #{few}"
  end

  STILL.each do |name, make|
    define_method("test_still_#{name}") do
      assert_no_deeper(name) do |count|
        picture = make.call(dots(count))
        Reel.json(Reel.of(picture))
        picture.to_svg
      end
    end
  end

  MOVING.each do |name, make|
    define_method("test_moving_#{name}") do
      assert_no_deeper(name) do |count|
        motion = make.call(dots(count), squares(count))
        Reel.json(Reel.preview(motion))
        Reel.json(Reel.of(motion))
        motion.at(0.05).to_svg
      end
    end
  end

  # The sketch that stopped the playground, whole.
  def test_forty_dots_put_together_with_plus
    reel = Asobi::Sketch.run(<<~RUBY)
      dots = 40.times.map { |i| circle(3).move(right: i * 4 - 80, up: i) }
      show dots.reduce(:+).colored(:crimson)
    RUBY
    assert_nil reel["error"]
    assert_equal 40, reel["scene"][1].size
  end

  # How deep a group is nested is counted when it is made, so nobody has to
  # walk through it: a = a + a, thirty times, is a group of a billion
  # pictures.
  def test_a_group_added_to_itself_again_and_again
    dot = circle(3)
    all = 30.times.reduce(dot) { |a, _| a + a }
    assert_equal 29, all.nesting
    assert_equal dot.bounds, all.bounds
    moved = all.move(right: 5).colored(:red)
    assert_equal 5, moved.bounds.cx
    assert_equal 29, moved.nesting
    assert_equal 30, (all + dot).nesting
    assert_equal [0, 0, 1, 2], [nothing, dot * 3, (dot + dot) * 3, (dot + dot) + dot + dot].map(&:nesting)
    assert_equal 0, ((dot + dot).colored(:red) + dot).nesting, "a group with a look of its own is one picture"
  end

  # --- what comes out is what it always was ------------------------------------

  def test_plus_still_makes_a_group_of_two
    all = dots(40).reduce(:+)
    assert_equal 2, all.size
    assert_equal 38, all.nesting
    assert_equal 2, all.move(up: 1).first.size
    assert_equal dots(40).last, all.last
  end

  def test_the_svg_stays_nested
    svg = dots(40).reduce(:+).svg
    assert svg.start_with?("<g>" * 39)
    assert_equal 40, svg.scan("<circle").size
    shown = svg.scan(/translate\((-?\d+)/).flatten.map(&:to_i)
    assert_equal Array.new(40) { _1 * 4 - 80 }, shown
  end

  # The canvas reel of a deep group is that of the same pictures in one group.
  def test_the_canvas_reel_is_that_of_one_flat_group
    pictures = dots(39) + [star.colored(:gold)]
    flat = Reel.json(Reel.of(Many.new(pictures).colored(:navy)))
    assert_equal flat, Reel.json(Reel.of(pictures.reduce(:+).colored(:navy)))
    assert_equal flat, Reel.json(Reel.of(pictures.reverse.reduce(:on).colored(:navy)))
  end

  # A kaleidoscope's slices are drawn added up ("tiles"), or thin gaps show
  # where they meet: also when it is one of the pictures put together.
  def test_a_kaleidoscope_among_other_pictures_keeps_its_slices_together
    tiles = ->(art) { Reel.json(Reel.of(art)).scan('["tiles",').size }
    turned = dots(3).reduce(:+).kaleidoscope(5)
    assert_equal 1, tiles.call(turned)
    assert_equal 1, tiles.call(circle(3).beside(turned))
    assert_equal 1, tiles.call(turned + circle(3))
    assert_equal 1, tiles.call((dots(20) + [turned] + dots(20)).reduce(:+))
    assert_equal 2, tiles.call(turned + turned.move(right: 200))
  end

  def test_a_deep_group_met_twice_is_drawn_twice
    all = dots(20).reduce(:+)
    twice = all + all
    assert_equal 40, twice.svg.scan("<circle").size
    assert_equal 40, Reel.of(twice)["scene"][1].size
    assert_equal all.bounds, twice.bounds
  end

  def test_moving_a_deep_group_moves_every_picture
    all = dots(40).reduce(:+)
    moved = all.move(right: 100)
    assert_equal all.nesting, moved.nesting
    assert_box moved.bounds, all.bounds.x0 + 100, all.bounds.y0, all.bounds.x1 + 100, all.bounds.y1
  end

  # Motions put together with + are one Combine, whose moment is nested as written.
  def test_movers_put_together_are_one_combine
    movers = squares(20)
    all = movers.reduce(:+)
    assert_equal movers, all.plan.parts
    assert_equal 2, all.at(0.1).size
    assert_equal 18, all.at(0.1).nesting
    assert_equal 2, all.every
  end

  def test_on_and_under_of_movers_keep_their_order
    a, b, c = circle(1).spin, circle(2), circle(3).spin
    radius = ->(art) { art.is_a?(Many) ? art.map(&radius) : art.bounds.width / 2 }
    assert_equal [[1.0, 2.0], 3.0], radius.call(((a + b) + c).at(0))
    assert_equal [3.0, [2.0, 1.0]], radius.call(a.on(b).on(c).at(0))
    assert_equal [1.0, [2.0, 3.0]], radius.call((a + (b + c)).at(0))
  end
end
