# frozen_string_literal: true

require "test_helper"
require "pathname"
require "pp"
require "rbconfig"
require_relative "photo_files"

# Photos and logos as pictures (DESIGN.md section 18, "写真とロゴ"): the word
# image, its node Asobi::Image and its colours; and files made to do harm, or
# to carry words along. Reading the others is test/image_file_test.rb.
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

  # An editor takes the file away and puts the new one there: a block that
  # runs in between looks where the file was, never next to asobi.
  def test_the_folder_of_a_file_that_is_gone_for_a_moment
    in_folder("cat.png" => png(WIDE)) do |dir|
      Dir.mkdir(File.join(dir, "parts"))
      File.binwrite(File.join(dir, "parts", "cat.png"), png(WIDE.transpose))
      path = sketch(File.join(dir, "parts"), "def asobi_test_cat = image(\"cat.png\")\n", name: "cat.rb")
      Dir.chdir(dir) do
        load path
        assert_equal 25.0, asobi_test_cat.width
        File.rename(path, "#{path}~")
        assert_equal 25.0, asobi_test_cat.width
      end
    end
  ensure
    Object.send(:remove_method, :asobi_test_cat) if Object.private_method_defined?(:asobi_test_cat)
  end

  def test_code_that_names_no_real_place_looks_in_the_current_folder
    in_folder("cat.png" => png(WIDE)) do |dir|
      Dir.chdir(dir) do
        ["play.rb", "(irb)", "-e", "/no/such/folder/a.rb"].each do |name|
          assert_equal 100.0, eval("image(\"cat.png\")", binding, name).width, name # rubocop:disable Style/EvalWithLocation
        end
      end
    end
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

  # ---- an SVG that draws the same again and again ----

  # What stands in the copy of a drawing with +inside+ in it.
  def copy_of(inside) = Asobi::ImageFile.read(svg_file(inside).b, name: "logo.svg").data[/viewBox="0 0 20 10"[^>]*>(.*)<\/svg>/mn, 1]

  def refused(inside, what)
    message = assert_raises(ArgumentError, what) { copy_of(inside) }.message
    assert_includes message, "\"logo.svg\" draws the same parts again and again", what
    message
  end

  # Part a1 draws a0 eight times, a2 draws a1 eight times, and so on; and
  # then a tag that draws the last. The block writes a part: its name, and the
  # name of the one it draws.
  def parts_of_parts(steps, draw)
    "<g id=\"a0\"><path/></g>#{(1..steps).map { |i| yield("a#{i}", "a#{i - 1}") }.join}#{draw.sub("LAST", "a#{steps}")}"
  end

  def test_an_svg_of_1_kb_that_draws_a_million_shapes
    {
      "use" => ["<use href=\"#LAST\"/>", ->(id, last) { "<g id=\"#{id}\">#{"<use href=\"##{last}\"/>" * 8}</g>" }],
      "symbol" => ["<use xlink:href=\"#LAST\"/>", ->(id, last) { "<symbol id=\"#{id}\">#{"<use xlink:href=\"##{last}\"/>" * 8}</symbol>" }],
      "pattern" => ["<path fill=\"url(#LAST)\"/>", ->(id, last) { "<pattern id=\"#{id}\">#{"<path fill=\"url(##{last})\"/>" * 8}</pattern>" }],
      "mask" => ["<path mask=\"url(#LAST)\"/>", ->(id, last) { "<mask id=\"#{id}\">#{"<path style=\"mask: url('##{last}')\"/>" * 8}</mask>" }],
      "clip" => ["<path clip-path=\"url(#LAST)\"/>", ->(id, last) { "<clipPath id=\"#{id}\">#{"<path clip-path=\"url(##{last})\"/>" * 8}</clipPath>" }],
      "marker" => ["<path marker-end=\"url(#LAST)\"/>", ->(id, last) { "<marker id=\"#{id}\"><path d=\"M0 0#{"L1 1" * 7}\" marker-mid=\"url(##{last})\"/></marker>" }],
      "a group" => ["<path fill=\"url(#LAST)\"/>", ->(id, last) { "<pattern id=\"#{id}\"><g fill=\"url(##{last})\">#{"<path/>" * 8}</g></pattern>" }],
      "a class" => ["<path class=\"to-LAST\"/>", lambda { |id, last|
        "<style>.other, g .to-#{last} { stroke: url(##{last}) }</style><pattern id=\"#{id}\">#{"<path class=\"thin to-#{last}\"/>" * 8}</pattern>"
      }]
    }.each do |what, (draw, part)|
      refused("<style>.to-a7 { fill: url(#a7) }</style>#{parts_of_parts(7, draw, &part)}", what)
      small = parts_of_parts(2, draw, &part)
      assert_equal small.count("<"), copy_of(small).count("<"), "#{what}: a few are fine"
    end
  end

  def test_what_the_error_says
    million = parts_of_parts(7, "<use href=\"#LAST\"/>") { |id, last| "<g id=\"#{id}\">#{"<use href=\"##{last}\"/>" * 8}</g>" }
    assert_equal "\"logo.svg\" draws the same parts again and again, more often than a browser can take. " \
                 "Open it in the app it came from and export it as a PNG. Then use that, like image(\"logo.png\")", refused(million, "use")
    in_language(:ja) do
      assert_equal "\"logo.svg\" は、同じ部品をくり返し描く回数が多すぎて、ブラウザでは描ききれません。" \
                   "作ったアプリで開いて PNG で書き出し、そちらを使ってください。例：image(\"logo.png\")",
                   assert_raises(ArgumentError) { copy_of(million) }.message
    end
  end

  # The one inside draws 100,000 shapes, which is fine once, but not three
  # times.
  def test_an_svg_in_an_svg_counts_too
    inner = parts_of_parts(5, "<use href=\"#LAST\"/>") { |id, last| "<g id=\"#{id}\">#{"<use href=\"##{last}\"/>" * 8}</g>" }
    image = "<image href=\"data:image/svg+xml;base64,#{[svg_file(inner)].pack("m0")}\"/>"
    assert_includes copy_of(image), "data:image/svg+xml;base64,"
    refused(image * 3, "three of them")
  end

  def test_parts_in_a_circle_and_long_chains
    chain = ->(uses) { "<defs>#{(0..20_000).map { |i| "<g id=\"a#{i}\">#{"<use href=\"#a#{i + 1}\"/>" * uses}</g>" }.join}</defs><use href=\"#a0\"/>" }
    [
      "<g id=\"a\"><use href=\"#a\"/></g>", "<g id=\"a\"><use href=\"#b\"/></g><g id=\"b\"><use href=\"#a\"/><use href=\"#a\"/></g>",
      "<pattern id=\"a\" fill=\"url(#a)\"><path/></pattern><path fill=\"url(#a)\"/>", "<use href=\"#nobody\"/><use href=\"#\"/>",
      chain.(1)
    ].each { |inside| assert_equal inside, copy_of(inside) }
    refused(chain.(2), "twice as many with every step")
  end

  # A browser takes the first of two parts with one name.
  def test_two_parts_with_one_name
    many = "<g id=\"a\">#{"<path/>" * 1000}</g>"
    one = "<g id=\"a\"><path/></g>"
    uses = "<use href=\"#a\"/>" * 300
    refused(many + one + uses, "the first has many")
    assert_equal one + many + uses, copy_of(one + many + uses)
  end

  # What apps write: a plot with one dot for each number, icons, and colours
  # for all there is.
  def test_a_drawing_may_use_a_part_often
    dots = "<clipPath id=\"c\"><path/></clipPath><defs><path id=\"dot\"/></defs><g clip-path=\"url(#c)\">#{"<use href=\"#dot\" x=\"1\"/>" * 5000}</g>"
    colours = "<linearGradient id=\"g\">#{"<stop/>" * 100}</linearGradient><style>g > * { fill: url(#g) }</style><g>#{"<path/>" * 5000}</g>"
    line = "<marker id=\"m\"><path/></marker><path marker-mid=\"url(#m)\" d=\"M0 0#{"L1 1" * 5000}\"/>"
    [dots, colours, line].each { |inside| assert_equal inside.count("<"), copy_of(inside).count("<") }
  end

  # ---- words and addresses that would come along ----

  def test_a_font_in_an_svg_is_one_and_stands_in_a_style
    photo = "data:font/jpeg;base64,#{[jpg([[RED]], turn: 6)].pack("m0")}"
    font = "data:font/woff2;base64,#{["wOF2\0\1\0\0"].pack("m0")}"
    face = ->(address) { "<style>@font-face{font-family:Mei;src:url(#{address})}</style>" }
    assert_equal "<image/><use/>", copy_of("<image href=\"#{photo}\"/><use xlink:href=\"#{font}\"/>")
    assert_equal face.(font), copy_of(face.(font))
    assert_equal face.(""), copy_of(face.(photo))
    ["wOFF", "OTTO", "\0\1\0\0", "true", "ttcf"].each do |start|
      assert_equal face.("data:font/x;base64,#{["#{start}...."].pack("m0")}"), copy_of(face.("data:font/x;base64,#{["#{start}...."].pack("m0")}"))
    end
  end

  def test_an_address_in_quotes_stays_behind
    address = "https://example.com/mei"
    ["image-set(\"#{address}\" 1x, '#{address}' 2x)", "-webkit-image-set( \"#{address}\" 1x)", "IMAGE-SET(url(#{address}) 1x, \"#{address}\" 2x)"].each do |set|
      refute_includes copy_of("<style>.a{background:#{set};content:\"mei\"}</style><path style=\"fill:#{set.tr("\"", "'")}\"/>"), "example.com", set
    end
    ["@namespace \"#{address}\";", "@namespace mei '#{address}';", "@import \"#{address}\";"].each do |rule|
      refute_includes copy_of("<style>#{rule}.a{fill:red}</style>"), "example.com", rule
      assert_includes copy_of("<style>#{rule}.a{fill:red}</style>"), ".a{fill:red}", rule
    end
    # Quoted words that name no file stay.
    said = "<style>@namespace url(http://www.w3.org/2000/svg);.a{font-family:'Mei Sans',\"b\";content:'(c) mei'}</style>".tr("\"", "'")
    assert_equal said, copy_of(said)
  end

  # ---- words in the colours of a photo ----

  CURVE = "curv\0\0\0\0\0\0\0\1\2\x33".b
  STEPS = "para\0\0\0\0\0\3\0\0".b + "\0\1\0\0".b * 5

  def xyz(number) = ["XYZ ", 0, number, number + 1, number + 2].pack("a4N4")

  # A colour profile as an app writes it, with +changed+ parts.
  def profile(changed = {})
    parts = { "desc" => "text\0\0\0\0Mei's screen".b, "cprt" => "text\0\0\0\0taken by Mei\0".b, "wtpt" => xyz(1), "rXYZ" => xyz(4), "gXYZ" => xyz(7),
              "bXYZ" => xyz(10), "rTRC" => CURVE, "gTRC" => CURVE, "bTRC" => STEPS, **changed }
    at = 132 + 12 * parts.size
    bodies = parts.values.map { |said| said + "\0" * (-said.bytesize % 4) }
    list = parts.zip(bodies).map { |(name, said), body| [name, at, said.bytesize].pack("a4NN").tap { at += body.bytesize } }
    [at, "", 0x02100000, "mntrRGB XYZ ", 2026, 12, 24, 18, 30, 0, "acsp", "", 0xF6D6, 0x10000, 0xD32D, "", parts.size]
      .pack("Na4Na12n6a4a28N3a48N") + list.join + bodies.join
  end

  def iccp(profile) = png_chunk("iCCP", "ICC\0\0".b + Zlib.deflate(profile))

  # The copy of a photo with these +chunks+ in it.
  def png_with(*chunks) = Asobi::ImageFile.read(png(WIDE).insert(33, chunks.join), name: "wide.png").data

  # The colour profile in the copy of a photo that has +profile+; nil when it
  # was left out.
  def profile_of(profile)
    copy = png_with(iccp(profile))
    at = copy.index("iCCP")
    at && Zlib.inflate(copy.byteslice(at + 9, copy.unpack1("N", offset: at - 4) - 5))
  end

  def test_a_colour_profile_keeps_numbers_and_no_words
    clean = profile_of(profile)
    assert_includes clean, "Copyright of the makers of this profile\0"
    [xyz(1), xyz(4), xyz(7), xyz(10), CURVE, STEPS].each { |numbers| assert_includes clean, numbers }
    refute_includes clean, "Mei"
    longer = { "gXYZ" => xyz(7), "gTRC" => CURVE, "bTRC" => STEPS }.transform_values { |numbers| "#{numbers}taken by Mei" }
    assert_equal clean, profile_of(profile(longer)), "what stands behind the numbers stays behind"
    assert_nil profile_of(profile("gXYZ" => "text\0\0\0\0taken by Mei\0".b)), "words where numbers belong"
    assert_nil profile_of(profile("gXYZ" => xyz(7).byteslice(0, 12))), "too few numbers"
  end

  # The second isn't even unpacked: with a thousand of them that took half a
  # minute.
  def test_only_the_first_colour_profile_of_a_png_counts
    other = iccp(profile("gXYZ" => xyz(70)))
    assert_equal png_with(iccp(profile)), png_with(iccp(profile), other)
    assert_equal png(WIDE), png_with(iccp("no profile"), other)
  end

  # A PNG has each of these once, and most are as long as they always are.
  def test_a_png_keeps_the_first_of_each_and_only_in_its_length
    whole = png(WIDE)
    { "gAMA" => 4, "cHRM" => 32, "sRGB" => 1, "sBIT" => 4, "cICP" => 4, "mDCV" => 24, "cLLI" => 8 }.each do |kind, length|
      first = png_chunk(kind, "\1" * length)
      assert_equal whole.dup.insert(33, first), png_with(first, png_chunk(kind, "\2" * length)), kind
      assert_equal whole, png_with(png_chunk(kind, "\1" * (length + 1)), png_chunk(kind, "taken by Mei")), kind
    end
  end
end
