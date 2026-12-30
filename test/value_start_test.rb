# frozen_string_literal: true

require_relative "test_helper"

# Where a slider starts: by(:slider, :size, start: 0.5) (0.5.0, DESIGN.md
# section 18). It is kept with the slider's name for one run of a sketch
# (Asobi::Values), goes into the reel as values.starts, and every picture that
# does not play shows it. What the browser does with it is in
# test/web/player-check.js (test/site_test.rb).
class ValueStartTest < Minitest::Test
  def setup = Asobi::Sketch.forget
  def teardown = Asobi::Sketch.forget

  def size(...) = by(:slider, :size, ...)
  def canvas(picture, **) = Asobi::Reel.of(picture, renderer: :canvas, **)
  def svg(picture) = picture.to_svg(paper: [400, 300])

  def test_a_slider_is_the_same_value_with_and_without_a_start
    assert_equal size, size(start: 0.5)
    assert_equal 'by(:slider, :size)', size(start: 0.5).code
    assert_equal '#<asobi value: slider "size">', size(start: 0.5).inspect
    assert_equal 0.25, size(start: 0.5).at(0.25)
    assert_equal ["size"], Asobi::Values.sliders
  end

  def test_the_reel_says_where_the_sliders_start
    assert_equal({ "sliders" => ["size"], "starts" => [0.5] }, canvas(circle(10 + size(start: 0.5) * 40))["values"])
    assert_equal({ "sliders" => ["size"], "starts" => [0.5] }, canvas(circle(10 + size * 40))["values"], "said once is enough")
    # one for each slider, in the order they were made; the ends too
    b, a, c = by(:slider, :b), by(:slider, :a, start: 1), by(:slider, :c, start: 1 / 3r)
    picture = star.spin.by(a).move(right: c * 40) + star.pulse.by(b)
    assert_equal({ "sliders" => %w[b a c], "starts" => [0, 1, 0.33333] }, canvas(picture)["values"])
    assert_equal %w[sliders starts toggles bands osc],
                 canvas(picture + dot(when_pressed("1", toggle: true)) + dot(by(:music, bands: 4).first) + dot(by(:osc, "/a")))["values"].keys
  end

  def dot(value) = circle(2).pulse.by(value)

  def test_the_starts_are_left_out_when_all_are_0
    assert_equal({ "sliders" => %w[size b] }, canvas(circle(10 + size * 40) + dot(by(:slider, :b, start: 0)))["values"])
    refute canvas(circle).key?("values")
  end

  # Those of the screen effects, and of what send_osc sends.
  def test_sliders_no_picture_uses_have_their_starts_too
    glitch = by(:slider, :glitch, start: 0.25)
    assert_equal({ "sliders" => ["glitch"], "starts" => [0.25] }, canvas(star, glitch:)["values"])
    assert_equal({ "sliders" => ["glitch"], "starts" => [0.25] }, canvas(star.spin.by(glitch), glitch: glitch * 0.5)["values"])
    size(start: 0.5)
    assert_equal({ "sliders" => %w[glitch size], "starts" => [0.25, 0.5] }, canvas(dot(size), glitch:)["values"])
    reel = Asobi::Sketch.run("send_osc \"/cutoff\", by(:slider, :cutoff, start: 0.75)\nshow star\n", name: "a.rb")
    assert_equal({ "sliders" => ["cutoff"], "starts" => [0.75] }, reel["values"])
  end

  # A picture that does not play (.svg, to_svg, Reaction#rest, a motion's
  # at) shows its sliders where they start, not at 0.
  def test_a_still_picture_shows_the_start
    size(start: 0.5)
    { circle(10 + size * 40) => circle(30),
      star.move(right: size * 80).colored(hsl(size * 360, 90, 60)) => star.move(right: 40).colored(hsl(180, 90, 60)),
      star.pulse(to: 3).by(size) => star.pulse(to: 3, every: 1).at(0.25),
      star.pulse(to: 3).by(size * 0.5) => star.pulse(to: 3, every: 1).at(0.125),
      star.spin(every: 4).by(:slider, :size) => star.rotate(180),
      star.spin(every: 4).move(right: size * 80).at(1) => star.rotate(90).move(right: 40),
      star.spin(every: 4).pulse(to: 3).by(size).at(1) => star.pulse(to: 3, every: 1).at(0.25).rotate(90) }.each do |picture, still|
      assert_equal svg(still), svg(picture)
    end
    assert_equal svg(circle(10)), svg(circle(10 + by(:mouse_x) * 40)), "the pointer starts at 0"
  end

  # Pictures put together follow a value each on its own way out, or in its own
  # loop (D12), and so they wait: this pulse was drawn small at its biggest.
  def test_pictures_put_together_wait_each_at_its_own_place
    both = star.pulse(to: 3) + square(3).spin(every: 4).move(right: 9)
    size(start: 0.5)
    assert_equal svg(star.pulse(to: 3, every: 1).at(0.25) + square(3).rotate(180).move(right: 9)), svg(both.by(size))
    Asobi::Sketch.forget
    assert_includes svg(both.by(size(start: 1))), "matrix(3 0 0 3 0 0)"
  end

  def test_a_saved_svg_shows_the_start
    Dir.mktmpdir do |dir|
      picture = circle(10 + size(start: 1) * 40)
      picture.save(File.join(dir, "a.svg"))
      assert_includes File.read(File.join(dir, "a.svg"), encoding: "UTF-8"), '<circle r="50"/>'
    end
  end

  # The first look at a moving picture, while its frames are being made.
  def test_a_preview_shows_the_start
    size(start: 0.5)
    slow = star.animate(1) { |s, t| s.rotate(t * 72) }
    shapes = ->(picture) { Asobi::Reel.preview(picture + slow, renderer: :canvas).values_at("pending", "shapes").then { |p, s| [p, s.first] } }
    assert_equal [true, ["circle", 30]], shapes[circle(10 + size * 40)]
    assert_equal [true, ["circle", 40]], shapes[circle.animate(1) { |_, t| circle(10 + (t * 40)) }.by(1 - (size * 0.5))]
    assert_equal [true, ["circle", 50]], shapes[circle(10 + ((1 - by(:mouse_x)) * 40))], "what the sum makes of 0"
  end

  def test_what_a_start_can_be
    [0, 1, 0.0, 1.0, 0.5, 1 / 2r].each do |start|
      Asobi::Values.reset!
      size(start:)
      assert_equal start, Asobi::Values.start("size")
    end
    assert_equal 0.0, Asobi::Values.start("other")
    size(start: nil)
    assert_equal 0.5, Asobi::Values.start("size"), "nil: not said here"
    3.times { size(start: 0.5) }
    assert_equal size, by(:slider, "size", start: 0.5)
    assert_equal 0.5, Asobi::Values.start("size")
    assert_equal canvas(star.spin.by(size)), canvas(star.spin.by(:slider, :size, start: 0.5))
  end

  def test_a_start_that_is_none_teaches
    knob = size
    { -> { size(start: 5) } => "by(:slider, :size, start: 5)", -> { size(start: -0.1) } => "by(:slider, :size, start: -0.1)",
      -> { size(start: "0.5") } => 'by(:slider, :size, start: "0.5")', -> { size(start: true) } => "by(:slider, :size, start: true)",
      -> { size(start: 0..1) } => "by(:slider, :size, start: 0..1)", -> { size(start: Float::NAN) } => "by(:slider, :size, start: NaN)",
      -> { size(start: by(:music, :low) * 2) } => "by(:slider, :size, start: by(:music, :low) * 2)",
      -> { star.spin.by(:slider, :size, start: 2) } => "by(:slider, :size, start: 2)",
      -> { star.spin.by(knob, start: 0.5) } => "by(by(:slider, :size), start: 0.5)",
      -> { by(:mouse_x, start: 0.5) } => "by(:mouse_x, start: 0.5)", -> { by(:mic, :low, start: 0) } => "by(:mic, :low, start: 0)",
      -> { by(:music, bands: 8, start: 0.5) } => "by(:music, bands: 8, start: 0.5)",
      -> { by(:osc, "/a", in: 0..127, start: 0.5) } => 'by(:osc, "/a", in: 0..127, start: 0.5)' }.each do |code, got|
      assert_equal "start: is where a slider starts, a number from 0 to 1, like by(:slider, :size, start: 0.5). You gave #{got}.",
                   assert_raises(ArgumentError, &code).message
      in_language(:ja) do
        assert_equal "start: には、つまみの始まりの場所を 0 から 1 までの数で書いてください（いまは #{got}）。例：by(:slider, :size, start: 0.5)",
                     assert_raises(ArgumentError, &code).message
      end
    end
    assert_equal 0.0, Asobi::Values.start("size"), "and none was kept"
    assert_match(/A slider needs a name/, assert_raises(ArgumentError) { by(:slider, start: 0.5) }.message)
  end

  def test_one_slider_has_one_start
    size(start: 0.5)
    error = assert_raises(ArgumentError) { size(start: 0.2) }
    assert_equal "The slider :size starts at 0.5 in one place and at 0.2 in another, and a slider has one start. " \
                 "Make it once and use it again, like knob = by(:slider, :size, start: 0.2)", error.message
    in_language(:ja) do
      assert_equal "つまみ :size の始まりが、0.5 と 0.2 の2つあります。1つのつまみの始まりは1つです。" \
                   "1回だけ作って使い回してください。例：knob = by(:slider, :size, start: 0.2)",
                   assert_raises(ArgumentError) { star.pulse.by(:slider, "size", start: 0.2) }.message
    end
    by(:slider, "trail length", start: 0)
    assert_includes assert_raises(ArgumentError) { by(:slider, "trail length", start: 1) }.message,
                    'knob = by(:slider, :"trail length", start: 1)', "0 was said there"
  end

  # Every run of a sketch starts afresh, and says so on the line.
  def test_a_sketch_run_again_with_another_start
    run = ->(start, more = "") { Asobi::Sketch.run("knob = by(:slider, :size, start: #{start})\nshow circle(10 + knob * 40)#{more}\n", name: "a.rb") }
    assert_equal [0.5], run[0.5]["values"]["starts"]
    assert_equal [0.2], run[0.2]["values"]["starts"]
    assert_match(/\Aa\.rb:2  The slider :size starts at 0\.2 in one place and at 1 in another/, run[0.2, ".scale(by(:slider, :size, start: 1))"]["error"])
  end

  # A picture keeps the starts of the run that made it, whatever sketch runs
  # after it. (It was drawn with the start another sketch gave that name.)
  def test_another_sketch_does_not_change_a_picture
    plain = circle(10 + size * 40)
    assert_equal svg(circle(10)), svg(plain)
    Asobi::Sketch.run("show circle(by(:slider, :size, start: 0.5) * 10 + 1)")
    assert_equal svg(circle(10)), svg(plain)
    assert_equal({ "sliders" => ["size"] }, canvas(plain)["values"])
    Asobi::Sketch.forget
    half = circle(10 + size(start: 0.5) * 40)
    knob = size
    spun = star.spin(every: 4).by(knob)
    2.times do
      assert_equal svg(circle(30)), svg(half)
      assert_equal svg(star.rotate(180)), svg(spun)
      assert_equal({ "sliders" => ["size"], "starts" => [0.5] }, canvas(half)["values"])
      assert_equal({ "sliders" => ["size"], "starts" => [0.5] }, canvas(star, crt: knob)["values"])
      with_effect = canvas(half, crt: by(:slider, :light))
      assert_equal({ "sliders" => %w[light size], "starts" => [0, 0.5] }, with_effect["values"].transform_values(&:sort))
      assert_equal with_effect["values"], JSON.parse(Asobi::Reel.json(with_effect))["values"]
      Asobi::Sketch.run("show circle(by(:slider, :size, start: 1) * 10 + 1)")
    end
  end

  # One name is one slider in a run: a start said later counts for the
  # pictures made before it, also for what was made in an earlier run (in a
  # file that is required once) and is used again in this one.
  def test_in_one_run_a_name_has_one_start
    before = circle(10 + size * 40)
    size(start: 0.5)
    assert_equal svg(circle(30)), svg(before)
    Asobi::Values.reset!
    $asobi_knob = by(:slider, :size, start: 0.25)
    run = ->(more) { Asobi::Sketch.run("$asobi_knob ||= 0\n#{more}\nshow circle(10 + $asobi_knob * 40)")["values"] }
    assert_equal({ "sliders" => ["size"], "starts" => [0.25] }, run["1"], "as it was made")
    assert_equal({ "sliders" => ["size"], "starts" => [0.75] }, run["by(:slider, :size, start: 0.75)"], "as this run says")
    assert_equal({ "sliders" => ["size"], "starts" => [0.25] }, run["1"])
    first = Asobi::Sketch.run("by(:slider, :size, start: 1)\nshow star.animate(1) { |s, t| s.rotate(t * 72) } + circle(10 + $asobi_knob * 40)", preview: true)
    assert_equal [true, [1]], [first["pending"], first["values"]["starts"]]
    assert_equal [1], Asobi::Sketch.finish["values"]["starts"]
  ensure
    $asobi_knob = nil
  end

  # In irb a line is typed again, and nothing starts afresh.
  def test_in_irb_the_last_start_counts
    Object.const_set(:IRB, Module.new)
    size(start: 0.5)
    size(start: 0.2)
    assert_equal({ "sliders" => ["size"], "starts" => [0.2] }, canvas(circle(10 + size * 40))["values"])
  ensure
    Object.send(:remove_const, :IRB)
  end
end
