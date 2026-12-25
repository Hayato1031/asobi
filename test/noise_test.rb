# frozen_string_literal: true

require_relative "test_helper"
require "open3"
require "rbconfig"

# noise: a number from 0 to 1 that changes smoothly, and loops (DESIGN.md sections 4 and 14).
class NoiseTest < Minitest::Test
  def teardown
    Asobi::Random.session_seed = 1234
  end

  def samples(count = 4000, seed: 3, &block)
    random = Random.new(seed)
    Array.new(count) { block.call(random) }
  end

  # --- what it answers ---------------------------------------------------------

  def test_a_float_from_0_to_1
    assert_instance_of Float, noise
    assert_instance_of Float, noise(1, 2, 3)
    assert_instance_of Float, noise(Rational(1, 3), loop: Rational(1, 4))
    values = samples { |r| noise(r.rand * 200 - 100, r.rand * 200 - 100, r.rand * 200 - 100, seed: r.rand(100)) }
    looped = samples { |r| noise(r.rand * 200 - 100, r.rand * 9, loop: r.rand, radius: 0.1 + r.rand * 4, seed: r.rand(100)) }
    [values, looped].each do |list|
      assert(list.all? { (0.0..1.0).cover?(_1) })
      sorted = list.sort
      # it uses most of the range instead of huddling around 0.5
      assert_operator sorted[list.size / 20], :<, 0.25
      assert_operator sorted[list.size * 19 / 20], :>, 0.75
      assert_in_delta 0.5, list.sum / list.size, 0.03
      assert_operator sorted.first, :<, 0.05
      assert_operator sorted.last, :>, 0.95
    end
  end

  def test_near_points_give_near_numbers
    samples(2000) do |r|
      x = r.rand * 50
      y = r.rand * 50
      t = r.rand
      assert_operator (noise(x + 0.001, y) - noise(x, y)).abs, :<, 0.005
      assert_operator (noise(x, y + 0.001, 4) - noise(x, y, 4)).abs, :<, 0.005
      assert_operator (noise(x, loop: t + 0.001) - noise(x, loop: t)).abs, :<, 0.05
      assert_operator (noise(x, y, loop: t, radius: 2) - noise(x + 1e-9, y, loop: t, radius: 2)).abs, :<, 1e-6
    end
  end

  def test_far_points_give_unrelated_numbers
    values = (0...200).map { |i| noise(i * 1.7) }
    assert_operator values.uniq.size, :>, 190
    assert_operator values.each_cons(2).sum { |a, b| (a - b).abs } / 199, :>, 0.1
  end

  # Raw simplex noise is 0 at the corners of its grid, and (0, 0, 0),
  # (3, 0, 0) ... are corners. asobi shifts each seed's pattern so that
  # these are not always 0.5.
  def test_no_fixed_points_at_whole_numbers
    [0, 3, 6, -3].each do |x|
      values = (1..8).map { |seed| noise(x, seed:) }
      assert_operator values.uniq.size, :>, 6, "noise(#{x}) is not the same for every seed"
    end
    refute_equal 0.5, noise(0, seed: 7)
  end

  # --- loop: -------------------------------------------------------------------

  def test_loop_comes_back_exactly
    [[0], [0.5], [1.2, -3], [7, 8, 9]].each do |xyz|
      [nil, 7].each do |seed|
        [1, 0.3, 4.5].each do |radius|
          start = noise(*xyz, loop: 0.0, radius:, seed:)
          assert_equal start, noise(*xyz, loop: 1.0, radius:, seed:)
          assert_equal start, noise(*xyz, loop: 2, radius:, seed:)
          assert_equal start, noise(*xyz, loop: -1, radius:, seed:)
          refute_equal start, noise(*xyz, loop: 0.25, radius:, seed:)
          assert_equal noise(*xyz, loop: 0.25, radius:, seed:), noise(*xyz, loop: 1.25, radius:, seed:)
          assert_equal noise(*xyz, loop: 0.25, radius:, seed:), noise(*xyz, loop: -0.75, radius:, seed:)
        end
      end
    end
  end

  def test_an_animate_block_loops_without_a_seam
    dots = Asobi.motion(2) { |s| circle(1).move(right: noise(0.4, loop: s / 2.0) * 40) }
    assert_equal dots.at(0), dots.at(2)
    assert_equal dots.at(0.5), dots.at(2.5)
    wobble = star.animate(4) { |pic, t| pic.move(up: noise(loop: t) * 20) }
    assert_equal wobble.at(0), wobble.at_end
    refute_equal wobble.at(0), wobble.at(1)
  end

  # A bigger radius walks a longer way round, so it changes more in one loop.
  def test_a_bigger_radius_changes_more
    travel = lambda do |radius|
      (0...40).sum do |i|
        (0...200).sum { |k| (noise(i * 0.7, loop: (k + 1) / 200.0, radius:, seed: 5) - noise(i * 0.7, loop: k / 200.0, radius:, seed: 5)).abs }
      end
    end
    small, one, big = [0.25, 1, 3].map { travel.call(_1) }
    assert_operator small, :<, one
    assert_operator one * 2, :<, big
  end

  # --- seeds -------------------------------------------------------------------

  # Fixed numbers, so a change to the noise is noticed. (Without loop: only
  # + - * and floor, so the same on every machine; loop: also uses cos,
  # sin and tanh.)
  def test_the_same_seed_gives_the_same_numbers_always
    assert_in_delta 0.3563273504265897, noise(0.5, seed: 7), 1e-12
    assert_in_delta 0.5629857928369977, noise(1.25, -3.5, 2, seed: 7), 1e-12
    assert_in_delta 0.6528624816410404, noise(0.5, loop: 0.25, seed: 7), 1e-9
    assert_equal noise(2.5, 1, seed: 7), noise(2.5, 1, seed: 7)
    Asobi::Random.session_seed = 99
    assert_in_delta 0.3563273504265897, noise(0.5, seed: 7), 1e-12, "a seed does not care about the session"
  end

  # Which corners of the grid a point is worked out from depends on the
  # order of its coordinates: 6 ways in 3-D, 24 in 4-D. Fixed numbers for
  # each of them (added up, so that no two can change places).
  def test_every_order_of_the_coordinates_stays_the_same
    three = [0.7, 0.4, 0.1].permutation.map { |xyz| noise(*xyz, seed: 7) }
    assert_in_delta 6.853447738426701, three.each_with_index.sum { |n, i| n * (i + 1) }, 1e-12
    perm = Asobi::Noise.pattern(7).perm
    four = [0.7, 0.5, 0.3, 0.1].permutation.map { |xyzw| Asobi::Noise.noise4(perm, *xyzw) }
    assert_in_delta 0.04379658781558906, four.each_with_index.sum { |n, i| n * (i + 1) }, 1e-12
  end

  # The gradients are the middles of a cube's edges, each of them once.
  def test_the_gradients
    three = (0...12).map { |h| [[1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.0, 0.0, 1.0]].map { Asobi::Noise.grad3(h, *_1) } }
    assert_equal [[0.0, 1.0, 1.0]], three.map { |g| g.map(&:abs).sort }.uniq
    assert_equal 12, three.uniq.size
    axes = Array.new(4) { |i| Array.new(4) { |k| i == k ? 1.0 : 0.0 } }
    four = (0...32).map { |h| axes.map { Asobi::Noise.grad4(h, *_1) } }
    assert_equal [[0.0, 1.0, 1.0, 1.0]], four.map { |g| g.map(&:abs).sort }.uniq
    assert_equal 32, four.uniq.size
  end

  def test_other_seeds_give_other_patterns
    seven = (0...20).map { |i| noise(i * 0.31, seed: 7) }
    eight = (0...20).map { |i| noise(i * 0.31, seed: 8) }
    assert_operator seven.zip(eight).count { |a, b| (a - b).abs > 0.01 }, :>, 15
    big = noise(0.5, seed: 2**70 + 7)
    assert_includes 0.0..1.0, big
    refute_equal big, noise(0.5, seed: 7)
  end

  def test_many_seeds_in_a_row_stay_the_same
    first = (0...150).map { |seed| noise(0.5, 0.5, seed:) }
    assert_equal first, (0...150).map { |seed| noise(0.5, 0.5, seed:) }
  end

  def test_without_a_seed_it_follows_the_session_seed
    Asobi::Random.session_seed = 11
    a = [noise(1.3), noise(1.3, 2.1, loop: 0.6)]
    assert_equal [noise(1.3, seed: 11), noise(1.3, 2.1, loop: 0.6, seed: 11)], a
    Asobi::Random.session_seed = 12
    refute_equal a.first, noise(1.3)
    Asobi::Random.session_seed = 11
    assert_equal a, [noise(1.3), noise(1.3, 2.1, loop: 0.6)]
  end

  # noise never takes a seed from the counter that scattered uses.
  def test_noise_leaves_scattered_alone
    Asobi::Random.session_seed = 5
    scatter = -> { circle.repeat(10).scattered(over: 100) }
    Asobi::Random.reset_calls!
    plain = scatter.call
    Asobi::Random.reset_calls!
    calls = Asobi::Random.calls
    50.times { |i| noise(i * 0.1, loop: i / 50.0) }
    assert_equal calls, Asobi::Random.calls
    assert_equal plain, scatter.call
  end

  # Inside a motion, seedless scattered draws from the motion's own seed;
  # seedless noise is still the run's one pattern, the same inside and out.
  def test_noise_inside_a_motion_is_the_same_pattern
    Asobi::Random.session_seed = 21
    outside = noise(0.7, 0.2)
    moving = Asobi.motion(1) { circle(1 + noise(0.7, 0.2) * 10) }
    assert_equal circle(1 + outside * 10), moving.at(0.4)
    assert_equal circle.scale(1 + outside), circle.animate(2) { |c, _t| c.scale(1 + noise(0.7, 0.2)) }.at(0.3)
  end

  def test_a_sketch_keeps_its_noise_from_one_run_to_the_next
    source = "show circle.repeat(5).in_row.change_each { |c, t, i| c.scale(0.5 + noise(i * 0.3)) }\n"
    first = Asobi::Sketch.run(source)
    assert_nil first["error"]
    assert_equal first, Asobi::Sketch.run(source)
  ensure
    Asobi::Sketch.forget
  end

  # --- mistakes teach ----------------------------------------------------------

  def test_coordinates_must_be_numbers
    error = assert_raises(TypeError) { noise("a") }
    assert_includes error.message, "noise(i * 0.1, loop: t)"
    assert_includes error.message, "x"
    assert_includes assert_raises(TypeError) { noise(1, :up) }.message, "for y"
    assert_includes assert_raises(TypeError) { noise(1, 2, nil) }.message, "for z"
    assert_raises(TypeError) { noise(Float::NAN) }
    assert_raises(TypeError) { noise(Float::INFINITY, 1) }
    assert_raises(TypeError) { noise(Complex(1, 1)) }
    assert_includes assert_raises(TypeError) { noise(1, loop: "now") }.message, "for loop"
    in_language(:ja) do
      assert_includes assert_raises(TypeError) { noise("a") }.message, "数を渡してください"
    end
  end

  def test_radius_must_be_above_0
    error = assert_raises(ArgumentError) { noise(1, loop: 0.5, radius: 0) }
    assert_includes error.message, "radius: 2"
    assert_includes error.message, "You gave 0"
    assert_raises(ArgumentError) { noise(1, radius: -2) }
    assert_raises(TypeError) { noise(1, loop: 0.5, radius: "big") }
    in_language(:ja) do
      assert_includes assert_raises(ArgumentError) { noise(1, loop: 0.5, radius: 0) }.message, "0 より大きい数"
    end
  end

  def test_seed_must_be_a_whole_number
    error = assert_raises(ArgumentError) { noise(1, seed: 1.5) }
    assert_includes error.message, "seed: 7"
    assert_raises(ArgumentError) { noise(1, seed: "7") }
    in_language(:ja) { assert_includes assert_raises(ArgumentError) { noise(1, seed: 1.5) }.message, "整数" }
  end

  # --- where the word works ----------------------------------------------------

  def test_private_everywhere_like_the_shape_words
    assert_raises(NoMethodError) { 5.noise }
    assert_raises(NoMethodError) { 5.noise(1) }
    assert_raises(NoMethodError) { "x".noise }
    assert_raises(NoMethodError) { circle.noise }
    assert_raises(NoMethodError) { circle.spin.noise(0.5) }
    assert_equal noise(0.25, seed: 3), Asobi.noise(0.25, seed: 3)
  end

  class Hill
    include Asobi::Art

    def to_art = circle(1 + noise(0.5, seed: 3) * 10)
  end

  def test_inside_a_class_that_includes_art
    assert_equal circle(1 + noise(0.5, seed: 3) * 10), Hill.new.to_art
    assert_raises(NoMethodError) { Hill.new.noise }
  end

  def test_pure_has_noise_and_leaves_ruby_alone
    lib = File.expand_path("../lib", __dir__)
    script = <<~RUBY
      require "asobi/pure"
      raise "Object changed" if Object.private_method_defined?(:noise)
      raise "Integer changed" if 1.respond_to?(:noise, true)
      v = Asobi.noise(0.5, seed: 7)
      raise "value \#{v}" unless (v - 0.3563273504265897).abs < 1e-12
      raise "loop" unless Asobi.noise(0.2, loop: 0) == Asobi.noise(0.2, loop: 1)
      m = Asobi.circle.animate(2) { |c, t| c.move(right: Asobi.noise(loop: t) * 10) }
      raise "motion" unless m.at(0) == m.at(2)
      print "ok"
    RUBY
    out, err, status = capture3_utf8(RbConfig.ruby, "-I", lib, "-e", script)
    assert status.success?, err
    assert_equal "ok", out
  end
end
