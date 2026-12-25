# frozen_string_literal: true

require "test_helper"
require "json"
require_relative "photo_files"

# Photos and logos as drawing instructions (lib/asobi/drawing.rb) and as SVG
# (lib/asobi/svg.rb): DESIGN.md section 18, "写真とロゴ".
class ImageSvgTest < Minitest::Test
  include PhotoFiles

  # Which quarter shows where once a photo is the right way up, by its turn
  # (EXIF's 1..8), for one whose pixels lie as red green / blue white.
  SEEN = { 1 => "RG/BW", 2 => "GR/WB", 3 => "WB/GR", 4 => "BW/RG", 5 => "RB/GW", 6 => "BR/WG", 7 => "WG/BR", 8 => "GW/RB" }.freeze
  # One that lies (its pixels are 2 wide and 1 tall).
  LYING = [[RED, RED, GREEN, GREEN], [BLUE, BLUE, WHITE, WHITE]].freeze

  def setup
    super
    @dir = File.realpath(Dir.mktmpdir)
  end

  def teardown
    FileUtils.remove_entry(@dir)
  end

  def photo(bytes, *size, name: "cat.png", **options)
    File.binwrite(File.join(@dir, name), bytes)
    Asobi.image(File.join(@dir, name), *size, **options)
  end

  def logo(*size, **options) = photo(png([[RED, CLEAR]]), *size, **options)

  # Files that are in no folder: +count+ of them, each as big as +bytes+.
  def files(count, bytes: 10)
    data = ("\0" * bytes).freeze
    Array.new(count) do |i|
      Asobi::ImageFile.new(path: "/home/me/#{i}.png", id: format("%012x", i), kind: :png, width: 4, height: 2, turn: 1, data:)
    end
  end

  def pictures(files) = files.map { Asobi::Styled.new(Asobi::Image.new(_1, 10.0, 5.0), { fill: Asobi::Style::OWN }.freeze) }

  def numbers(text) = text.split.map(&:to_f)

  # Where the point x, y of the definition of a photo comes to lie.
  def placed(svg, x, y)
    a, b, c, d, e, f = numbers(svg[/<use href="#asobi-image-\h+" transform="matrix\(([^)]*)\)"/, 1])
    [a * x + c * y + e, b * x + d * y + f]
  end

  # [x, y, width, height] of the definition.
  def definition(svg) = %w[x y width height].map { |name| svg[/<image [^>]*? #{name}="([^"]*)"/, 1].to_f }

  # ---- the drawing instructions ----

  def test_the_data_form_says_which_file_and_not_where_it_is
    cat = photo(jpg(LYING, turn: 6), 80, name: "cat.jpg")
    file = cat.art.file
    data = Asobi::Drawing.data(cat)
    assert_equal({ "fill" => "own" }, data["style"])
    assert_equal({ "shape" => "image", "id" => file.id, "kind" => "jpg", "width" => 40.0, "height" => 80.0, "turn" => 6 }, data["draw"])
    assert_equal data, JSON.parse(JSON.generate(data))
    refute_includes JSON.generate(Asobi::Drawing.of(cat)), "/"
  end

  def test_a_painted_photo_has_the_colour_around_it
    data = Asobi::Drawing.data(logo.colored(:hotpink))
    assert_equal({ "fill" => "hotpink" }, data["style"])
    assert_equal "image", data["draw"]["shape"]
  end

  def test_a_photo_of_no_size_draws_nothing
    [logo(0), logo(width: 0), logo(width: 10, height: 0), logo(0).colored(:red), logo(0).stroke(:red)].each do |nothing|
      assert_equal "nothing", Asobi::Drawing.data(nothing)["draw"]["shape"]
      refute_match(/<image|<use|asobi-image/, nothing.to_svg)
    end
  end

  # ---- as SVG ----

  def test_the_whole_file_is_in_the_svg_and_nothing_about_where_it_was
    cat = logo
    svg = cat.to_svg
    assert_includes svg, %(href="#{cat.art.file.data_uri}")
    assert_operator svg.index("<image "), :<, svg.index("<use "), "defined before it is shown"
    refute_includes svg, @dir
    refute_includes svg, "cat.png"
    path = File.join(@dir, "cat.svg")
    cat.save(path)
    assert_equal svg, File.read(path, encoding: "UTF-8")
    assert_includes cat.svg, %(href="#{cat.art.file.data_uri}"), "a frame is whole too"
  end

  def test_a_photo_is_in_the_svg_once_however_often_it_shows
    cat = logo(20)
    dog = photo(png(QUARTERS), 20, name: "dog.png")
    copy = photo(png([[RED, CLEAR]]), 30, name: "copy.png")
    svg = (cat.repeat(7).in_ring + dog + dog.move(up: 30).colored(:navy) + copy + cat.glowing(3).kaleidoscope(5)).to_svg
    assert_equal 2, svg.scan("<image ").size, "two files, whatever they are called"
    assert_equal 2, svg.scan("href=\"data:").size
    ids = svg.scan(/ id="([^"]+)"/).flatten
    assert_equal ids.uniq, ids
    assert_empty svg.scan(/(?:"|url\()#(asobi-[-\w]+)/).flatten.uniq - ids, "all that is used is there"
    assert_operator svg.scan("\"#asobi-image-").size, :>, 9
  end

  # A big photo is put in at the end, so it is not copied through every
  # group it is in, nor written once more for each of its copies.
  def test_a_big_photo_in_many_groups_takes_no_more_than_itself
    big = pictures(files(1, bytes: 6_000_000)).first
    art = 40.times.reduce(big) { |inside, _| (inside + Asobi.circle(1)).rotate(1).opacity(0.99) }
    svg = art.repeat(30).in_ring.kaleidoscope(5).to_svg
    assert_equal 1, svg.scan("<image ").size
    assert_operator svg.bytesize, :<, 8_000_000 + 1_000_000
  end

  def test_all_eight_ways_a_camera_may_have_been_held
    SEEN.each do |turn, seen|
      cat = photo(jpg(LYING, turn:), 100, name: "held#{turn}.jpg")
      svg = cat.to_svg
      x, y, width, height = definition(svg)
      assert_equal [-16.0, -8.0, 32.0, 16.0], [x, y, width, height], "as its pixels lie"

      quarters = { "R" => [-1, -1], "G" => [1, -1], "B" => [-1, 1], "W" => [1, 1] }.to_h do |name, (across, along)|
        px, py = placed(svg, across * width / 4, along * height / 4)
        [[px.positive?, py.positive?], name]
      end
      found = [[false, true].map { quarters[[_1, false]] }.join, [false, true].map { quarters[[_1, true]] }.join].join("/")
      assert_equal seen, found, "turn #{turn}"

      box = cat.bounds
      assert_equal(turn > 4 ? [50.0, 100.0] : [100.0, 50.0], [box.width, box.height])
      corners = [placed(svg, x, y), placed(svg, x + width, y + height)]
      assert_equal [box.x0, box.x1], corners.map(&:first).sort.map { _1.round(3) }
      assert_equal [box.y0, box.y1], corners.map(&:last).sort.map { _1.round(3) }
    end
  end

  # Three decimals would make a photo of 4,032 pixels 100.8 wide, not 100.
  def test_a_big_photo_is_as_big_as_asked
    file = files(1).first.with(width: 4032, height: 3024)
    svg = Asobi::Styled.new(Asobi::Image.new(file, 100.0, 75.0), { fill: Asobi::Style::OWN }.freeze).to_svg
    assert_equal [-2016.0, -1512.0, 4032.0, 3024.0], definition(svg)
    x, y = placed(svg, 2016, 1512)
    assert_in_delta 50, x, 1e-3
    assert_in_delta 37.5, y, 1e-3
  end

  def test_a_stretched_photo
    svg = photo(jpg(LYING, turn: 6), width: 90, height: 30, name: "cat.jpg").to_svg
    assert_equal [45.0, 15.0], placed(svg, 16, 8).map(&:abs)
  end

  # An SVG file may say it is a billion wide, or a thousandth: here its long
  # side is 1,000. Where its drawing stands in it is for the file to say.
  def test_a_drawing_is_defined_at_one_size
    drawing = svg_file(%(<circle cx="5" cy="5" r="5"/>), width: 20, height: 10)
    { "" => nil, %( preserveAspectRatio="xMinYMid slice") => "xMinYMid slice", %( preserveAspectRatio="none") => "none" }.each do |said, fit|
      svg = photo(drawing.sub("<svg", "<svg#{said}"), 40, name: "logo.svg").to_svg
      assert_equal [-500.0, -250.0, 1000.0, 500.0], definition(svg)
      assert_equal [20.0, 10.0], placed(svg, 500, 250)
      if fit then assert_equal fit, svg[/<image [^>]*preserveAspectRatio="([^"]*)"/, 1]
      else refute_match(/<image [^>]*preserveAspectRatio/, svg)
      end
    end
    assert_match(/<image [^>]*preserveAspectRatio="none"/, logo.to_svg, "pixels fill the size they have")
  end

  def test_a_photo_in_its_own_colours_writes_no_fill
    refute_includes logo.to_svg, "own"
    assert_match(%r{\A<use href="#asobi-image-\h{12}" transform="matrix\(50 0 0 50 0 0\)"/><rect [^>]*fill="none"/>\z}, logo.svg.sub(%r{\A<defs>.*?</defs>}, ""))
  end

  def test_a_painted_photo_is_a_sheet_of_its_colour_behind_a_mask
    svg = logo.colored(:hotpink).to_svg
    assert_match(%r{<g fill="hotpink">.*<rect [^>]*stroke="none" mask="url\(#(asobi-\w+)\)"/>}, svg)
    mask = svg[%r{<mask .*?</mask>}]
    assert_match(%r{<g filter="url\(#asobi-\w+\)"><use href="#asobi-image-\h+"}, mask)
    refute_includes mask, "mask-type", "older programs know only masks of light and dark"
    assert_equal 1, (logo.colored(:hotpink) + logo(20).colored(:gold).move(up: 60)).to_svg.scan("<feColorMatrix").size
  end

  def test_a_gradient_paints_it_too
    svg = logo.colored(from: :gold, to: :navy).to_svg
    assert_match(%r{<g fill="url\(#asobi-\w+\)">.*<rect [^>]*mask="url}, svg)
    assert_equal 1, svg.scan("<linearGradient").size
    assert_includes svg, %(y1="-25" x2="0" y2="25"), "over the photo"
  end

  # Nobody sees through a JPG: painted, it is a rectangle, and the file need
  # not come along.
  def test_a_painted_jpg_is_a_rectangle
    cat = photo(jpg(LYING), 100, name: "cat.jpg")
    assert_equal Asobi.rect(100, 50).colored(:hotpink).to_svg, cat.colored(:hotpink).to_svg
    assert_equal Asobi.rect(100, 50).stroke(:navy, width: 3).colored(from: :gold, to: :navy).to_svg,
                 cat.stroke(:navy, width: 3).colored(from: :gold, to: :navy).to_svg
  end

  def test_a_line_goes_round_the_rectangle_of_the_photo
    frame = '<rect x="-50" y="-25" width="100" height="50" fill="none"/>'
    assert_includes logo.stroke(:navy, width: 3).to_svg, %(#{frame}</g>)
    assert_match(/<g stroke="navy" stroke-width="3">/, logo.stroke(:navy, width: 3).to_svg)
    assert_match(/<g fill="hotpink" stroke="navy" stroke-width="3">.*#{Regexp.escape(frame)}/, logo.colored(:hotpink).stroke(:navy, width: 3).to_svg)
    assert_includes [logo, Asobi.circle(5)].to_art.stroke(:navy).to_svg, frame, "one around a group goes round each"
    assert_equal %(<g fill="none" stroke="navy" stroke-width="1">#{frame}</g>), logo.outlined(:navy).svg, "without the file"
  end

  # Whatever a word does with a rect, it does with a photo: the same SVG,
  # with the photo where the rect is.
  def test_every_effect_treats_it_like_a_rect
    rect = Asobi.rect(100, 50)
    cat = logo
    same = lambda do |svg, shape|
      svg.sub(%r{\A(<svg [^>]*><rect [^>]*>)<defs><image .*?</defs>}, '\1').gsub(shape, "SHAPE").gsub(/asobi-[0-9a-z]+/, "ID")
    end
    seen = Regexp.union(cat.svg[/<use .*/])
    plain = Regexp.union(rect.svg)
    {
      glowing: ->(art) { art.glowing(4) }, tinted_glow: ->(art) { art.glowing(4, color: :gold) }, shadow: ->(art) { art.shadowed(3) },
      blur: ->(art) { art.blurred(2) }, see_through: ->(art) { art.opacity(0.5) }, blend: ->(art) { art.blended(:multiply) },
      window: ->(art) { art.clipped_by(Asobi.circle(20)) }, as_window: ->(art) { Asobi.circle(20).clipped_by(art) },
      moved: ->(art) { art.rotate(20).move(up: 3) }, ring: ->(art) { art.repeat(5).in_ring }, sheet: ->(art) { [art, art].to_art.in_row.colored(from: :gold, to: :navy) },
      all: ->(art) { art.glowing(2).repeat(3).in_fan.shadowed(1).opacity(0.7).clipped_by(Asobi.circle(30)) }
    }.each do |name, word|
      assert_equal same.(word.(rect).to_svg, plain), same.(word.(cat).to_svg, seen), name.to_s
    end
  end

  # Chrome cuts a slice with the box around its window too. Turned, a box
  # that ends on a seam leaves a line there (see SVG::Writer.tile): the
  # window of a photo has a point beyond its tip, and no other has.
  def test_the_windows_of_a_kaleidoscoped_photo_reach_past_their_seams
    windows = ->(art) { art.kaleidoscope(8).to_svg.scan(%r{<clipPath [^>]*><path d="([^"]*)"/>}).flatten }
    of_photo = windows.(logo)
    of_rect = windows.(Asobi.rect(100, 50))
    assert_equal 16, of_photo.size
    assert_equal of_rect, of_photo.map { _1.sub(/ M \S+ \S+ Z\z/, "") }
    of_photo.each do |path|
      points = path.scan(/[ML] (\S+) (\S+)/).map { |x, y| [x.to_f, y.to_f] }
      xs, ys = points.transpose
      assert xs.min.negative? && xs.max.positive? && ys.min.negative? && ys.max.positive?, path
    end
    # The very same windows, at a moment with the photo and one without it.
    turning = Asobi.rect(100, 50).animate(1) { |rect, t| t < 0.5 ? rect : logo }.kaleidoscope(8)
    drawn = (turning.at(0) + turning.at(0.5)).to_svg.scan(%r{<clipPath [^>]*><path d="([^"]*)"/>}).flatten
    assert_equal((of_rect + of_photo).sort, drawn.sort)
  end

  # ---- how many, and how big ----

  def test_sixteen_different_photos_at_most
    assert_equal 16, pictures(files(16)).to_art.to_svg.scan("<image ").size
    too_many = pictures(files(17)).to_art
    messages = [-> { too_many.to_svg }, -> { too_many.svg }, -> { too_many.save(File.join(@dir, "x.svg")) },
                -> { Asobi::Reel.of(too_many, renderer: :svg) }, -> { Asobi::Reel.html(too_many, renderer: :svg) }].map do |draw|
      assert_raises(ArgumentError, &draw).message
    end
    assert_equal 'One picture can show 16 different photos at most. The same one may be in it as often as you like, ' \
                 'like image("cat.jpg").repeat(20).in_ring', messages.uniq.fetch(0)
    assert_equal 1, messages.uniq.size
    refute_path_exists File.join(@dir, "x.svg")
    in_language(:ja) { assert_includes assert_raises(ArgumentError) { too_many.to_svg }.message, "16 種類まで" }
  end

  def test_forty_megabytes_together_at_most
    fits = pictures(files(4, bytes: 10 * 1024 * 1024)).to_art
    assert_equal 4, fits.svg.scan("<image ").size
    big = files(4, bytes: 10 * 1024 * 1024)
    last = Asobi::ImageFile.new(path: "/home/me/last.png", id: "f" * 12, kind: :png, width: 4, height: 2, turn: 1, data: "\0" * 300_000)
    too_big = pictures(big + [last]).to_art
    message = assert_raises(ArgumentError) { too_big.to_svg }.message
    assert_equal 'The photos in this picture are too big together (40.3 MB): one picture takes 40 MB at most. Export them smaller ' \
                 'from a photo app, the biggest one first ("0.png"), like 2000 pixels on its long side. ' \
                 '(The number in image("cat.jpg", 300) only changes how big it looks.)', message
    in_language(:ja) { assert_includes assert_raises(ArgumentError) { too_big.to_svg }.message, "合わせて 40 MB まで" }
    assert_raises(ArgumentError) { Asobi::Reel.of(too_big, renderer: :svg) }
  end

  # ---- SVG reels ----

  def test_a_still_picture_is_an_svg_reel_with_its_photos
    cat = logo
    reel = Asobi::Reel.of(cat, renderer: :svg)
    assert_equal [cat.svg], reel["frames"]
    page = Asobi::Reel.html(cat, renderer: :svg)
    assert_equal 1, page.scan(cat.art.file.data_uri).size
  end

  def test_a_moving_picture_has_no_photos_in_an_svg_reel
    ready = Asobi::Reel.of([logo, Asobi.circle(5).pulse.when_clicked].to_art, renderer: :svg)
    assert_equal 1, ready["frames"].size, "beside a part that reacts it may stand"
    message = 'renderer: :svg cannot draw a photo in a picture that moves or reacts: every frame would carry the whole file. ' \
              'Leave out renderer: :svg, like show image("cat.jpg").spin'
    moving = [logo.spin, logo.colored(:gold).spin, Asobi.circle(5).spin + logo, Asobi.circle(5).clipped_by(logo).pulse]
    reacting = [logo.pulse.when_clicked, [Asobi.circle(5), logo.pulse].to_art.when_clicked]
    [*moving, *reacting].each do |art|
      assert_equal message, assert_raises(ArgumentError) { Asobi::Reel.of(art, renderer: :svg) }.message
      assert_equal message, assert_raises(ArgumentError) { Asobi::Reel.html(art, renderer: :svg) }.message
    end
    moving.each { |art| assert_equal message, assert_raises(ArgumentError) { Asobi::Reel.preview(art, renderer: :svg) }.message }
    in_language(:ja) do
      assert_includes assert_raises(ArgumentError) { Asobi::Reel.of(logo.spin, renderer: :svg) }.message, "renderer: :svg を消せば"
    end
    assert_kind_of String, logo.spin.at(1).to_svg, "one moment of it is a still picture"
  end

  # Until the Canvas painter knows photos.
  def test_the_canvas_reel_says_it_cannot_yet
    assert_raises(NotImplementedError) { Asobi::Reel.of(logo) }
  end
end
