# frozen_string_literal: true

require "test_helper"
require "json"
require_relative "photo_files"

# Photos and logos in the reel of a Canvas (lib/asobi/canvas.rb): DESIGN.md
# section 18, "写真とロゴ:リールと再生画面".
class ImageCanvasTest < Minitest::Test
  include PhotoFiles

  # 16 pixels a side, red and green over blue and white, and lying.
  LYING = [[RED, RED, GREEN, GREEN], [BLUE, BLUE, WHITE, WHITE]].freeze

  def setup
    super
    @dir = File.realpath(Dir.mktmpdir)
  end

  def teardown
    FileUtils.remove_entry(@dir)
  end

  def picture(name, bytes, *size, **options)
    File.binwrite(File.join(@dir, name), bytes)
    Asobi.image(File.join(@dir, name), *size, **options)
  end

  # A photo taken with the camera held up (its pixels lie), and a logo with
  # nothing behind it.
  def photo(*size, **options) = picture("cat.jpg", jpg(LYING, turn: 6), *size, **options)
  def logo(*size, **options) = picture("logo.svg", svg_file('<circle cx="5" cy="5" r="5"/>'), *size, **options)
  def clear(*size, **options) = picture("clear.png", png([[RED, CLEAR]]), *size, **options)

  def id(art) = art.art.file.id
  def reel(art, **options) = Asobi::Reel.of(art, renderer: :canvas, **options)
  def together(*pictures) = Asobi::Many.new(pictures)

  # ---- the tables ----

  def test_a_photo_is_a_shape_with_the_number_of_its_file
    cat = photo(20)
    made = reel(cat)
    assert_equal [{ "id" => id(cat), "src" => "/image/#{id(cat)}", "turn" => 6 }], made["images"]
    assert_equal [["image", 0, 10, 20]], made["shapes"], "as big as it looks, once turned"
    assert_equal [{ "own" => true }], made["looks"]
    assert_equal [[], ["draw", 0, 0]], made.values_at("colors", "scene")
    refute_includes Asobi::Reel.json(made), @dir
    refute_includes Asobi::Reel.json(made), "cat"
  end

  def test_each_file_is_there_once_in_the_order_they_are_drawn
    first, second = logo(20), photo(20)
    made = reel(together(first, second, first.move(right: 30), logo(40)))
    assert_equal [{ "id" => id(first), "src" => "/image/#{id(first)}" }, { "id" => id(second), "src" => "/image/#{id(second)}", "turn" => 6 }],
                 made["images"]
    assert_equal [["image", 0, 20, 10], ["image", 1, 10, 20], ["image", 0, 40, 20]], made["shapes"]
    assert_equal %w[asobi v view background fps images], made.keys.first(6)
  end

  def test_what_paints_it
    { { fill: 0 } => logo.colored(:gold), { fill_gradient: 0 } => logo.colored(from: :gold, to: :crimson),
      { fill_shift: true } => clear.shift_color(:navy, :gold), { own: true, stroke: 0, width: 2 } => logo.stroke(:navy, width: 2),
      { fill: 0, stroke: 1, width: 2 } => clear.stroke(:navy, width: 2).colored(:gold) }.each do |look, art|
      made = reel(art)
      assert_equal [look.transform_keys(&:to_s)], made["looks"]
      assert_equal ["image", 0], made["shapes"][0].first(2)
      assert_equal 1, made["images"].size
    end
  end

  # What shows of a painted JPG is all of its rectangle, and of an outlined
  # photo none of it: the browser need not read the file.
  def test_a_rectangle_says_it_where_nothing_of_the_file_shows
    rect = Asobi.rect(10, 20)
    { photo(20).colored(:gold) => rect.colored(:gold), photo(20).colored(from: :gold, to: :navy) => rect.colored(from: :gold, to: :navy),
      photo(20).outlined(:navy, width: 2) => rect.outlined(:navy, width: 2), photo(20).shift_color(:navy, :gold) => rect.shift_color(:navy, :gold),
      clear(20).outlined(:navy) => Asobi.rect(20, 10).outlined(:navy) }.each do |art, same|
      assert_equal reel(same), reel(art)
    end
  end

  def test_a_see_through_photo_keeps_its_colours
    [logo, logo.colored(:gold)].each do |art|
      made = reel(art.opacity(0.4))
      assert_equal ["look", { "alpha" => 0.4 }, ["draw", 0, 0]], made["scene"]
      assert_equal "image", made["shapes"][0][0]
    end
  end

  def test_a_photo_of_no_size_and_one_too_small_to_write_draw_nothing
    [logo(0), logo(width: 0, height: 5), logo(0.0001), logo(0).colored(:red)].each do |nothing|
      made = reel(nothing + Asobi.circle(3))
      refute made.key?("images")
      assert_equal [["circle", 3]], made["shapes"]
    end
  end

  # ---- moving ----

  # Every kind of thing a frame can do with a photo.
  def moving_pictures
    cat, mark, seal = photo(20), logo(20), clear(20)
    {
      moved: cat.animate(1) { |c, t| c.move(right: 20 * t).rotate(90 * t) },
      sized: cat.animate(1) { |_, t| photo(10 + (9 * t)) + mark.scale(1 + t) },
      framed: cat.animate(1) { |c, t| c.stroke(:navy, width: 1 + t) },
      painted: mark.animate(1) { |m, t| m.colored(Asobi.hsl(300 * t, 80, 60)) + seal.colored(from: :gold, to: Asobi.hsl(300 * t, 80, 60)) },
      faded: cat.animate(1) { |c, t| c.opacity(0.2 + (t / 2)) + mark.colored(:gold).opacity(0.9 - (t / 2)) },
      a_window: cat.animate(1) { |c, t| c.clipped_by(mark.scale(1 + t)) + c.clipped_by(Asobi.heart(9 + t)) },
      kaleidoscope: cat.animate(1) { |c, t| c.move(right: 9 * t).kaleidoscope(6) },
      one_after_another: cat.animate(1) { |_, t| [cat, mark, seal][(3 * t).to_i % 3].move(right: 5 * t) },
      words_in_frames: cat.animate(1) { |c, t| c.spin(every: 2).move(right: 9 * t) + mark.shift_color(:navy, :gold).when_clicked }
    }
  end

  # The reel of +art+, with items or whole frames.
  def built(art, whole:, by_nodes: false)
    Asobi::Canvas::Build.by_nodes = by_nodes
    build = Asobi::Canvas::Build.new(art, clock: true, whole:)
    build.step until build.done?
    build.reel
  ensure
    Asobi::Canvas::Build.by_nodes = nil
  end

  # A frames part draws the same photos whichever way it is written, and
  # names the same files in the same order.
  def test_items_whole_frames_and_nodes_draw_the_same
    moving_pictures.each do |name, art|
      items, whole = [false, true].map { |way| built(art, whole: way) }
      assert_equal items, built(art, whole: false, by_nodes: true), name.to_s
      assert_equal whole["images"], items["images"], name.to_s
      book = {}
      frames, others = [whole, items].map { WholeReel.pictures(_1, book) }
      assert_equal frames, others, name.to_s
      assert_includes Asobi::Reel.json(items), '["image",', name.to_s
    end
  end

  def test_a_photo_of_a_size_of_its_own_in_each_frame_is_one_shape
    made = built(moving_pictures[:sized], whole: false)
    assert_equal ["image", "image"], made["shapes"].map(&:first)
    assert_equal [0, [Array, Array]], made["shapes"][0].drop(1).then { |file, *size| [file, size.map(&:class)] }
    assert_equal [1, 20, 10], made["shapes"][1].drop(1)
    assert_equal 2, made["images"].size
  end

  # The quick first look has its photos, too.
  def test_the_first_look_shows_its_photos
    cat = photo(20)
    look = Asobi::Reel.preview(cat.animate(1) { |c, t| t < 0.5 ? c.move(right: t) : logo }, renderer: :canvas)
    assert look["pending"]
    assert_equal [id(cat)], look["images"].map { _1["id"] }
    assert_equal ["image", 0, 10, 20], look["shapes"][0]
  end

  # ---- limits ----

  # The 17th photo is said to be one too many when it is met, a frame a
  # step, and not after all the frames.
  def test_one_photo_too_many_is_an_error_at_once
    all = Array.new(20) { |i| picture("#{i}.png", png([[[i, 0, 0]]]), 5) }
    assert_equal 16, reel(together(*all.first(16)))["images"].size
    assert_includes assert_raises(ArgumentError) { reel(together(*all.first(17))) }.message, "16 different photos"
    build = Asobi::Canvas::Build.new(Asobi.circle(1).animate(5) { |_, t| all[(300 * t).round % 20] }, clock: true)
    steps = 0
    assert_includes assert_raises(ArgumentError) { (steps += 1) && build.step until build.done? }.message, "16 different photos"
    assert_includes 17..30, steps, "of 300 frames"
  end

  # They stay for the browser to ask for, though the sketch opened many more.
  def test_the_photos_of_a_reel_can_be_asked_for
    cat = photo(20)
    made = reel(cat)
    file = Asobi::ImageFile.find(made["images"][0]["id"])
    assert_equal cat.art.file, file
    assert_equal "image/jpeg", file.type
  end

  # A reel without photos is what it was.
  def test_a_reel_without_photos_does_not_mention_them
    made = reel(Asobi.circle(3).spin + Asobi.rect(4, 5))
    refute made.key?("images")
    refute_includes Asobi::Reel.json(made), "own"
  end

  # ---- in the browser's check ----

  CHECK = File.expand_path("../lib/asobi/web/check.js", __dir__)

  def node_here = system("which node > /dev/null 2>&1") || skip("node is not here")

  def test_reels_with_photos_pass_the_check_as_they_are
    node_here
    reels = moving_pictures.to_h { |name, art| [name, reel(art)] }
    all = [photo, logo, clear]
    reels[:saved] = reel(together(*all)).merge("images" => all.map { _1.art.file.then { |file| file.with(src: file.data_uri).entry } })
    script = <<~JS
      const page = require("vm").createContext({});
      require("vm").runInContext(require("fs").readFileSync(process.argv[1], "utf8"), page);
      const reels = JSON.parse(require("fs").readFileSync(0, "utf8"));
      for (const [name, reel] of Object.entries(reels)) {
        if (JSON.stringify(page.AsobiCheck.reel(reel)) !== JSON.stringify(reel)) throw new Error(name);
      }
    JS
    _, err, status = capture3_utf8("node", "-e", script, CHECK, stdin_data: JSON.generate(reels, max_nesting: false))
    assert status.success?, err
  end
end
