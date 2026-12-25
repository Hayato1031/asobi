# frozen_string_literal: true

require_relative "test_helper"
require "open3"
require "tmpdir"
require "json"
require_relative "photo_files"

# Runs test/web/pixels.mjs (the pixel comparison tool) on a tiny pair of
# pictures. Skipped without node or Chrome.
class PixelsTest < Minitest::Test
  include PhotoFiles

  TOOL = File.expand_path("web/pixels.mjs", __dir__)

  CHROMES = ["/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"].freeze
  NAMES = %w[google-chrome google-chrome-stable chromium chromium-browser].freeze

  def which(name)
    ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { File.join(_1, name) }.find { File.executable?(_1) }
  end

  def chrome?
    return File.executable?(ENV["CHROME"]) if ENV["CHROME"]
    CHROMES.any? { File.executable?(_1) } || NAMES.any? { which(_1) }
  end

  def run_tool(*args)
    node = which("node")
    skip "node is not installed" unless node
    skip "Chrome is not installed (set CHROME=/path/to/chrome)" unless chrome?
    out, err, status = Open3.capture3(node, TOOL, *args)
    skip "node cannot run the tool: #{err.lines.first}" if status.exitstatus == 2 && err =~ /WebSocket|fetch/
    [out, err, status]
  end

  def svg(fill, cx)
    %(<svg xmlns="http://www.w3.org/2000/svg" viewBox="-50 -50 100 100"><rect x="-50" y="-50" width="100" height="100" fill="white"/><circle cx="#{cx}" r="30" fill="#{fill}"/></svg>)
  end

  def test_same_picture_matches_and_a_changed_one_does_not
    Dir.mktmpdir("asobi-pixels") do |dir|
      a = File.join(dir, "a.svg")
      b = File.join(dir, "b.svg")
      File.write(a, svg("crimson", 0))
      File.write(b, svg("crimson", 4))
      report = File.join(dir, "r.html")

      out, err, status = run_tool(a, a, "--size", "128x128", "--report", report)
      assert_equal 0, status.exitstatus, err
      same = JSON.parse(out)
      assert_equal 0, same["maxDiff"]
      assert_equal 0, same["overThreshold"]
      assert File.read(report).include?("PASS")

      out, err, status = run_tool(a, b, "--size", "128x128", "--report", report)
      assert_equal 1, status.exitstatus, err
      moved = JSON.parse(out)
      assert_operator moved["overThreshold"], :>, 0
      assert_operator moved["maxDiff"], :>, 100
      assert_equal false, moved["passed"]
      assert File.read(report).include?("FAIL")
    end
  end

  # The Canvas painter keeps its layers from picture to picture, as big as the
  # biggest it needed. A picture paints the same after a bigger one: a layer is
  # cut at the size it is used at, as a canvas that size cuts (where a canvas
  # cuts a curve moves the curve's pixels).
  def test_a_canvas_reel_paints_the_same_after_a_bigger_picture
    rings = (1..12).map { |i| ring(i * 6, 1.5) }.reduce(:+).colored(from: :cyan, to: :deeppink, angle: 30)
    Dir.mktmpdir("asobi-pixels") do |dir|
      file = File.join(dir, "rings.canvas.json")
      File.write(file, Asobi::Reel.json(Asobi::Reel.of(rings, renderer: :canvas, paper: [100, 60], on: "#05040c")))
      out, err, status = run_tool("canvas:#{file}", "canvas:#{file}", "--size", "128x128", "--between", "2", "--report", File.join(dir, "r.html"))
      assert_includes [0, 1], status.exitstatus, err
      assert_equal 0, JSON.parse(out)["maxDiff"], "the rings, after they were painted twice as big"
    end
  end

  # +art+, as an SVG file and as a Canvas reel (with its photos in it, as a
  # saved page has them), and +expected+, the same picture made another way.
  def assert_same_picture(expected, art, *options, **page)
    Dir.mktmpdir("asobi-pixels") do |dir|
      expected.save(File.join(dir, "expected.svg"), **page)
      art.save(File.join(dir, "found.svg"), **page)
      reel = Asobi::Reel.of(art, renderer: :canvas, **page)
      photos = reel["images"].map { |photo| photo.merge("src" => Asobi::ImageFile.find(photo["id"]).data_uri) }
      File.write(File.join(dir, "found.canvas.json"), Asobi::Reel.json(reel.merge("images" => photos)))
      %w[found.svg found.canvas.json].each do |found|
        out, err, status = run_tool(*["expected.svg", found].map { File.join(dir, _1) }, "--size", "512x512", "--report", File.join(dir, "r.html"), *options)
        assert_equal 0, status.exitstatus, "#{found}: #{err.empty? ? out : err}"
      end
    end
  end

  # Photos of four squares, however the camera was held and whatever is done
  # with them, look like the same picture made of squares.
  def test_photos_look_like_the_squares_in_them
    lying = [[RED, RED, GREEN, GREEN], [BLUE, BLUE, WHITE, WHITE]]
    colors = { "R" => "#ff0000", "G" => "#00ff00", "B" => "#0000ff", "W" => "#ffffff" }
    places = [[-1, -1], [1, -1], [-1, 1], [1, 1]]
    quarters = lambda do |names, w, h|
      places.zip(names.chars).map { |(x, y), name| Asobi.rect(w / 2.0, h / 2.0).colored(colors.fetch(name)).move(right: x * w / 4.0, down: y * h / 4.0) }.reduce(:+)
    end
    square = ->(x, y) { Asobi.square(20).move(right: x * 10, down: y * 10) }
    half = 128 / 255.0
    shape = square.(-1, -1) + square.(-1, 1).opacity(half) + square.(1, 1) # as much as you see of the see-through photo
    plain = square.(-1, -1).colored(:red) + square.(-1, 1).colored(:blue).opacity(half) + square.(1, 1).colored(:white)

    seen = { 1 => "RGBW", 2 => "GRWB", 3 => "WBGR", 4 => "BWRG", 5 => "RBGW", 6 => "BRWG", 7 => "WGBR", 8 => "GWRB" }
    files = seen.keys.to_h { ["held#{_1}.jpg", jpg(lying, each: 20, turn: _1)] }
    clear = png([[RED, CLEAR], [[0, 0, 255, 128], WHITE]], each: 200)
    photos, squares = in_folder(files.merge("clear.png" => clear)) do |dir|
      photo = Asobi.image(File.join(dir, "clear.png"), 40)
      held = seen.map do |turn, names|
        [Asobi.image(File.join(dir, "held#{turn}.jpg"), 40), quarters.(names, *(turn > 4 ? [20, 40] : [40, 20]))]
      end
      [*held,
       [Asobi.image(File.join(dir, "held6.jpg"), width: 40, height: 12), quarters.("BRWG", 40, 12)],
       [photo, plain], [photo.rotate(20), plain.rotate(20)], [photo.colored(:hotpink), shape.colored(:hotpink)],
       [photo.colored(from: :gold, to: :navy), Asobi.square(40).colored(from: :gold, to: :navy).clipped_by(shape)],
       [photo.stroke(:navy, width: 3), plain + Asobi.square(40).outlined(:navy, width: 3)],
       [photo.colored(:gold).stroke(:navy, width: 3), shape.colored(:gold) + Asobi.square(40).outlined(:navy, width: 3)],
       [photo.glowing(6), plain.glowing(6)], [photo.shadowed(5), plain.shadowed(5)], [photo.blurred(2), plain.blurred(2)],
       [photo.opacity(0.5), plain.opacity(0.5)], [photo.clipped_by(Asobi.circle(16)), plain.clipped_by(Asobi.circle(16))],
       [Asobi.circle(24).colored(:teal).clipped_by(photo), Asobi.circle(24).colored(:teal).clipped_by(shape)],
       [photo.rotate(8).move(right: 9, up: 4).scale(0.6).kaleidoscope(5), plain.rotate(8).move(right: 9, up: 4).scale(0.6).kaleidoscope(5)],
       [photo.scale(0.4).repeat(5).in_ring, plain.scale(0.4).repeat(5).in_ring]].transpose
    end
    # The squares lie on whole pixels: beside each other, two squares that
    # share a pixel let a little of the paper through, and a photo does not.
    sheets = [squares, photos].map do |arts|
      arts.each_with_index.map { |art, i| art.move(right: (i % 5 - 2) * 50, down: (i / 5 - 2) * 50) }.reduce(:+)
    end
    # (One photo turned another way would be 0.6 % of the pixels at least.)
    assert_same_picture(*sheets, "--threshold", "16", "--required", "99.7", paper: [256, 256], on: "#c8d2dc")
  end

  # Where the slices of a kaleidoscope meet, nothing of what is under them
  # shows: a white photo over a black disc on white is all white. (A line of
  # black would be 127 off. The edges themselves are up to some 20 off.)
  def test_no_line_shows_where_the_slices_of_a_photo_meet
    white = in_folder("white.png" => png([[WHITE]], each: 300)) { |dir| Asobi.image(File.join(dir, "white.png"), 60) }
    turned = [8, 12, 16].product([0, 7.3, 45]).each_with_index.map do |(slices, degrees), i|
      (Asobi.circle(26).colored(:black) + white.kaleidoscope(slices).rotate(degrees)).move(right: (i % 3 - 1) * 90, down: (i / 3 - 1) * 90)
    end
    assert_same_picture(Asobi.square(280).colored(:white), turned.reduce(:+), "--threshold", "60", "--required", "99.995", paper: [280, 280])
  end

  def test_reel_frame_matches_itself
    Dir.mktmpdir("asobi-pixels") do |dir|
      reel = File.join(dir, "reel.json")
      File.write(reel, JSON.generate("frames" => [%(<circle r="20" fill="teal"/>), %(<circle r="30" fill="teal"/>)],
                                     "fps" => 30, "view" => [-50, -50, 100, 100], "background" => "#101018"))
      out, err, status = run_tool("#{reel}@1", "#{reel}@1", "--size", "96x96", "--report", File.join(dir, "r.html"))
      assert_equal 0, status.exitstatus, err
      assert_equal 0, JSON.parse(out)["maxDiff"]
      _, _, status = run_tool("#{reel}@0", "#{reel}@1", "--size", "96x96", "--report", File.join(dir, "r2.html"))
      assert_equal 1, status.exitstatus
    end
  end
end
