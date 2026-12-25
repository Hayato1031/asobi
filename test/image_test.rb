# frozen_string_literal: true

require "test_helper"
require "pathname"
require "pp"
require "rbconfig"
require_relative "photo_files"

# Photos and logos as pictures (DESIGN.md section 18, "写真とロゴ"): the word
# image, its node Asobi::Image and its colours. Reading the files is
# test/image_file_test.rb.
class ImageTest < Minitest::Test
  include PhotoFiles

  OWN = Asobi::Style::OWN
  WIDE = [[RED, GREEN, BLUE, WHITE]].freeze # 4 x 1 pixels

  # A photo of 4 x 1 pixels, 100 long, and a rect of the same size.
  def photo(*size, **options)
    in_folder("wide.png" => png(WIDE)) { |dir| Asobi.image(File.join(dir, "wide.png"), *size, **options) }
  end

  def sketch(dir, source, name: "sketch.rb")
    path = File.join(dir, name)
    File.write(path, source, encoding: "UTF-8")
    path
  end

  # What +source+ shows, run as a sketch that lies in +dir+.
  def shown(dir, source, **options)
    path = sketch(dir, source, **options)
    # The word is what is tried here, not a renderer.
    Asobi::Sketch.evaluate(path)
    Asobi::Sketch.shown&.thing
  end

  # ---- how big ----

  def test_the_long_side_is_100
    in_folder("wide.png" => png(WIDE), "tall.png" => png(WIDE.transpose), "square.png" => png(QUARTERS)) do |dir|
      size = ->(name, *args, **options) { Asobi.image(File.join(dir, name), *args, **options).then { [_1.width, _1.height] } }
      assert_equal [100.0, 25.0], size.("wide.png")
      assert_equal [25.0, 100.0], size.("tall.png")
      assert_equal [100.0, 100.0], size.("square.png")
      assert_equal [80.0, 20.0], size.("wide.png", 80)
      assert_equal [20.0, 80.0], size.("tall.png", 80)
      assert_equal [80.0, 20.0], size.("wide.png", size: 80)
    end
  end

  def test_width_or_height_keeps_its_shape_and_both_stretch_it
    assert_equal [80.0, 20.0], [photo(width: 80).width, photo(width: 80).height]
    assert_equal [80.0, 20.0], [photo(height: 20).width, photo(height: 20).height]
    assert_equal [30.0, 40.0], [photo(width: 30, height: 40).width, photo(width: 30, height: 40).height]
    assert_box photo(80).bounds, -40, -10, 40, 10
  end

  def test_a_turned_photo_is_as_wide_as_it_looks
    in_folder("held.jpg" => jpg(WIDE, turn: 6)) do |dir|
      held = Asobi.image(File.join(dir, "held.jpg"))
      assert_equal [25.0, 100.0], [held.width, held.height]
    end
  end

  def test_no_size_draws_nothing_like_any_shape
    assert_equal Asobi.square(0).bounds, photo(0).bounds
    assert_equal [0.0, 0.0], [photo(width: 0).width, photo(width: 0).height]
  end

  def test_a_size_said_twice_is_a_teaching_error
    assert_equal 'image takes its size in one way: one number for its long side, or width: and height:. You gave 80, width: 60. ' \
                 'Write one or the other, like image("cat.jpg", 80) or image("cat.jpg", width: 80)',
                 assert_raises(ArgumentError) { photo(80, width: 60) }.message
    in_language(:ja) do
      assert_equal "image の大きさは、長い辺の数か、width: と height: か、どちらか一方で書いてください（いまは 80, width: 60, height: 5）。" \
                   '例：image("cat.jpg", 80)、image("cat.jpg", width: 80)',
                   assert_raises(ArgumentError) { photo(size: 80, width: 60, height: 5) }.message
    end
  end

  def test_a_size_that_is_no_size
    assert_includes assert_raises(TypeError) { photo("big") }.message, 'image("cat.jpg", 80)'
    assert_includes assert_raises(TypeError) { photo(width: "big") }.message, 'image("cat.jpg", width: 80)'
    assert_includes assert_raises(ArgumentError) { photo(-1) }.message, 'image("cat.jpg", 80)'
    assert_includes assert_raises(ArgumentError) { photo(height: -1) }.message, 'image("cat.jpg", height: 80)'
    assert_raises(TypeError) { photo(Float::INFINITY) }
    assert_raises(TypeError) { photo(Float::NAN) }
  end

  def test_no_name_and_no_such_file
    assert_includes assert_raises(ArgumentError) { Asobi.image }.message, 'like image("cat.jpg")'
    in_folder do |dir|
      message = assert_raises(ArgumentError) { Asobi.image(File.join(dir, "cat.png")) }.message
      assert_includes message, "can't find"
    end
  end

  # ---- where it looks ----

  def test_the_file_is_next_to_the_sketch
    in_folder("cat.png" => png(WIDE)) do |dir|
      Dir.chdir("/") do
        assert_equal 100.0, shown(dir, "show image(\"cat.png\")\n").width
        assert_equal 100.0, shown(dir, "class Cat\n  def to_art = image(\"cat.png\")\nend\nshow Cat.new.to_art\n").width
        assert_equal 100.0, shown(dir, "class Cat\n  include Asobi::Art\n  def to_art = image(\"cat.png\")\nend\nshow Cat.new\n").width
        assert_equal 100.0, shown(dir, "show [\"cat.png\"].map(&method(:image)).first\n").width
        assert_equal 100.0, shown(dir, "show \"cat.png\".then(&method(:image))\n").width
        assert_equal 100.0, shown(dir, "require \"pathname\"\nshow image(Pathname(\"cat.png\"))\n").width
      end
    end
  end

  # A block runs later, when the reel is made: it still looks next to the
  # sketch.
  def test_the_file_of_a_block_is_next_to_the_sketch
    in_folder("cat.png" => png(WIDE)) do |dir|
      motion = Dir.chdir("/") { shown(dir, "show circle.animate(1) { |c, t| c + image(\"cat.png\", 10 + t * 10) }\n") }
      assert_equal 20.0, motion.at(0).width
      assert_equal 30.0, Dir.chdir("/") { motion.at(0.5).items.last.width + 15 }
    end
  end

  # As with play: a file the sketch requires looks in its own folder.
  def test_a_required_file_looks_next_to_itself
    in_folder("cat.png" => png(WIDE)) do |dir|
      Dir.mkdir(File.join(dir, "parts"))
      File.binwrite(File.join(dir, "parts", "dog.png"), png(WIDE.transpose))
      sketch(File.join(dir, "parts"), "def asobi_test_dog = image(\"dog.png\")\n", name: "dog.rb")
      dog = Dir.chdir("/") { shown(dir, "require_relative \"parts/dog\"\nshow asobi_test_dog\n") }
      assert_equal 25.0, dog.width
    end
  ensure
    Object.send(:remove_method, :asobi_test_dog) if Object.private_method_defined?(:asobi_test_dog)
  end

  def test_without_a_sketch_file_it_looks_in_the_current_folder
    in_folder("cat.png" => png(WIDE)) do |dir|
      Dir.chdir(dir) do
        Asobi::Sketch.run("show image(\"cat.png\")\n", name: "play.rb")
        assert_equal 100.0, Asobi::Sketch.shown.thing.width
      end
    end
  end

  def test_a_name_in_any_language_without_a_locale
    in_folder("ねこ.png" => png(WIDE)) do |dir|
      path = sketch(dir, "require \"asobi\"\nprint image(\"ねこ.png\").width\n", name: "絵.rb")
      env = { "LANG" => "C", "LC_ALL" => nil, "LC_CTYPE" => nil, "ASOBI_LIVE" => "0" }
      out, err, status = capture3_utf8(env, RbConfig.ruby, "-I", File.expand_path("../lib", __dir__), path)
      assert status.success?, err
      assert_equal "100.0", out
    end
  end

  # ---- a picture like the others ----

  def test_it_is_a_plain_value
    in_folder("cat.png" => png(WIDE), "copy.png" => png(WIDE), "dog.png" => png(QUARTERS)) do |dir|
      cat = Asobi.image(File.join(dir, "cat.png"))
      assert_equal cat, Asobi.image(File.join(dir, "cat.png"))
      assert_equal cat.hash, Asobi.image(File.join(dir, "copy.png")).hash, "the same bytes are the same picture"
      refute_equal cat, Asobi.image(File.join(dir, "cat.png"), 80)
      refute_equal cat, Asobi.image(File.join(dir, "dog.png"), width: 100, height: 25)
      assert cat.frozen?
      assert cat.art.frozen?
      refute_respond_to cat.art, :with
    end
  end

  def test_what_ruby_prints_names_no_folder
    cat = photo
    assert_equal "#<Asobi::Image wide.png 100x25>", cat.art.inspect
    [cat, cat.art, cat.art.file, cat.move(up: 3), cat.repeat(3).in_ring].each do |thing|
      printed = [thing.inspect, thing.to_s, PP.pp(thing, +"")]
      printed.each { refute_includes _1, "/", _1[0, 200] }
      assert(printed.all? { _1.size < 2000 }, "nor all the bytes")
    end
  end

  # Every word does to it what it does to a rect of the same size.
  def test_every_word_moves_it_like_a_rect
    {
      move: [{ right: 10, up: 5 }], rotate: [30], scale: [{ width: 2, height: 0.5 }], mirror: [], repeat: [3], in_ring: [], in_row: [],
      scattered: [{ seed: 7 }], kaleidoscope: [5], glowing: [4], blurred: [2], shadowed: [3], outlined: [:navy, { width: 4 }], stroke: [:navy, { width: 4 }],
      clipped_by: [Asobi.circle(8)], opacity: [0.5], blended: [:multiply]
    }.each do |word, args|
      positional, named = args.partition { !_1.is_a?(Hash) }
      act = ->(art) { art.public_send(word, *positional, **named.reduce({}, :merge)).bounds }
      assert_equal act.(Asobi.rect(100, 25)), act.(photo), word.to_s
    end
    assert_equal Asobi.rect(100, 25).above(Asobi.circle(5)).bounds, photo.above(Asobi.circle(5)).bounds
    assert_equal 3, photo.repeat(3).size
    assert_equal 1, photo.first(1).size
  end

  def test_a_moving_photo_keeps_the_room_of_a_rect
    %i[spin sway pulse bounce orbit].each do |word|
      next unless Asobi.rect.respond_to?(word)

      expected = Asobi::Motion.extent(Asobi.rect(100, 25).public_send(word))
      assert_equal expected, Asobi::Motion.extent(photo.public_send(word)), word.to_s
    end
    turned = Asobi.rect(100, 25).rotate(20)
    assert_in_delta Asobi::Room.reach(turned), Asobi::Room.reach(photo.rotate(20)), 1e-9
  end

  # ---- colours: it has its own, where another shape has the one it was given ----

  # The fill of each picture in +art+, outside in: :none for one that was
  # given no colour of its own.
  def fills(art)
    case art
    when Asobi::Many then [art.style.fetch(:fill, :none), art.items.map { fills(_1) }]
    when Asobi::Styled then art.style.fetch(:fill, :none)
    when Asobi::Transformed then fills(art.art)
    else :none
    end
  end

  def test_it_has_colours_of_its_own
    assert_equal({ fill: OWN }, photo.style)
    assert_kind_of Asobi::Bare, photo.art, "a shape and nothing more, inside"
  end

  def test_a_colour_given_to_it_paints_it
    assert_equal({ fill: "hotpink" }, photo.colored(:hotpink).style)
    assert_equal "hotpink", fills(photo.move(up: 3).rotate(20).colored(:hotpink))
    assert_equal "gold", fills(photo.colored(:hotpink).colored(:gold))
    assert_equal "navy", fills(photo.colored(:navy, all: true))
    assert_equal Asobi::Gradient.make(:gold, :crimson, 0, false), fills(photo.colored(from: :gold, to: :crimson))
  end

  def test_a_colour_given_to_a_group_leaves_it_alone
    both = [photo, Asobi.circle].to_art
    assert_equal ["navy", [OWN, :none]], fills(both.colored(:navy))
    assert_equal ["navy", [:none, :none]], fills(both.colored(:navy, all: true)), "both in the colour around"
    assert_equal ["navy", [[:none, [:none]], :none]], fills([photo.repeat(1), Asobi.circle].to_art.colored(:navy, all: true))
    # Colours that go round the pictures are given to each, as ever.
    assert_equal [:none, %w[gold navy]], fills(both.colored(:gold, :navy))
    assert_equal fills([Asobi.circle.colored(:red), Asobi.circle].to_art.colored(:navy)).first, fills(both.colored(:navy)).first
  end

  def test_no_colour_is_called_own
    assert_raises(ArgumentError) { Asobi.circle.colored(OWN) }
    assert_raises(ArgumentError) { photo.colored(OWN) }
  end

  def test_a_line_goes_round_it_and_outlined_is_only_the_line
    assert_equal({ fill: OWN, stroke: "navy", stroke_width: 2.0 }, photo.stroke(:navy, width: 2).style)
    assert_equal({ fill: "gold", stroke: "navy", stroke_width: 2.0 }, photo.stroke(:navy, width: 2).colored(:gold).style)
    assert_equal({ fill: "none", stroke: "navy", stroke_width: 1.0 }, photo.outlined(:navy).style)
    assert_equal({ fill: "none", stroke: "gold", stroke_width: 1.0 }, photo.outlined(:navy).colored(:gold).style)
  end

  def test_see_through_and_effects_keep_its_colours
    assert_equal({ fill: OWN, opacity: 0.5 }, photo.opacity(0.5).style)
    assert_equal({ fill: OWN, effects: { blur: 2.0 } }, photo.blurred(2).style)
    assert_equal "gold", fills(photo.blurred(2).colored(:gold))
  end

  def test_shift_color_follows_the_same_rules
    halfway = fills(Asobi.circle.shift_color(:navy, :gold).at(2))
    assert_equal halfway, fills(photo.shift_color(:navy, :gold).at(2))
    both = [photo, Asobi.circle].to_art
    assert_equal [halfway, [OWN, :none]], fills(both.shift_color(:navy, :gold).at(2))
    assert_equal [halfway, [:none, :none]], fills(both.shift_color(:navy, :gold, all: true).at(2))
  end

  def test_a_moving_photo_is_painted_like_a_still_one
    assert_equal OWN, fills(photo.spin.at(0))
    assert_equal "gold", fills(photo.spin.colored(:gold).at(0))
    both = ([photo, Asobi.circle].to_art.spin.colored(:gold)).at(0)
    assert_equal ["gold", [OWN, :none]], fills(both)
  end

  # ---- where the word is ----

  def test_the_word_is_everywhere_and_private
    assert_includes Asobi::Shapes::WORDS, :image
    assert Object.private_method_defined?(:image)
    refute_respond_to 5, :image
    assert_respond_to Asobi, :image
  end
end
