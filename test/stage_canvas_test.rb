# frozen_string_literal: true

require_relative "test_helper"
require "tmpdir"
require "fileutils"
require "json"
require_relative "../site/build"

# The site's stage window and Canvas reels (DESIGN.md section 16,
# 別ウィンドウと3D舞台): its worker checks a Canvas reel with check.js (an SVG
# Reel with AsobiSafeReel, as before), and every view draws it with a player
# of the window's own that follows the playground's player: flat and side
# with the flat player, Uyuni and fog with a hidden one whose canvas is the
# paper's texture (site/stage/canvas-art.js). test/web/stage-check.mjs does
# the work, on a build of the fixtures: in plain Node (--canvas-worker), and
# in headless Chrome with WebGL beside a stand-in for the playground
# (--stage-canvas; skipped without Chrome).
class StageCanvasTest < Minitest::Test
  FIXTURES = File.expand_path("site/fixtures", __dir__)
  CHECK = File.expand_path("web/stage-check.mjs", __dir__)
  FOLLOWED = %w[bye clock react sound values].freeze

  # One build of the fixtures, and the reels, shared by the tests here.
  def self.built
    @built ||= begin
      dir = Dir.mktmpdir("asobi-stage-canvas")
      Minitest.after_run { FileUtils.remove_entry(dir) if File.exist?(dir) }
      AsobiSite::Builder.new(data: FIXTURES, out: File.join(dir, "site"), log: nil).build
      write_reels(File.join(dir, "reels"))
      dir
    end
  end

  # Each reel as asobi writes it (Reel.json), named by its code.
  def self.write_reels(dir)
    FileUtils.mkdir_p(dir)
    still = [Asobi.circle(20).colored(:crimson).move(right: -40), Asobi.square(30).colored(:gold).move(right: 40, down: 10),
             Asobi.star(5, 14).colored(:teal).move(down: -25)].to_art
    song = { "id" => "0123456789ab", "src" => "assets/beat.wav", "volume" => 1 }
    File.binwrite(logo = File.join(dir, "logo.svg"), AsobiSite.images["logo.svg"].data)
    photos = canvas(Asobi.image(AsobiSite::PHOTO, 80).move(right: 120) + Asobi.image(logo, 80).move(left: 120), "photos", on: :black, paper: [200, 120])
    photos["images"].zip(["user/#{photos["images"][0]["id"]}", "assets/logo.svg"]) { |image, src| image["src"] = src } # one chosen in the playground, one of the site's
    late = canvas(Asobi.circle(20).colored(:gold) + Asobi.image(logo, 80).move(left: 120), "late", on: :black, paper: [200, 120])
    late["images"][0]["src"] = "assets/never.svg" # (the check's server never answers this one)
    {
      "still" => canvas(still, "still", on: "#1d3557"),
      "slider" => canvas(Asobi.circle(10).colored(:white).pulse(every: 1, to: 2).by(Asobi.by(:slider, :size)), "slider", on: :black),
      "screen" => canvas(Asobi.circle(30).colored(:orange), "screen", on: :black, crt: true, chromatic: 0.35),
      "spill" => canvas([Asobi.circle(30).colored(:white), Asobi.circle(40).colored(:red).orbit(radius: 90, every: 4)].to_art, "spill",
                        on: :black, paper: [200, 120]),
      "photos" => photos, "late" => late,
      "canvas" => canvas(still, "canvas", on: "#1d3557").merge("song" => song),
      "broken" => canvas(still, "broken").merge("scene" => ["nope", 1]),
      "svg" => Asobi::Reel.of(Asobi.circle(10).colored(:white).spin(every: 2), renderer: :svg)
    }.each { |name, reel| File.write(File.join(dir, "#{name}.json"), JSON.generate(reel)) }
  end

  def self.canvas(art, code, **options)
    JSON.parse(Asobi::Reel.json(Asobi::Reel.of(art, renderer: :canvas, **options))).merge("code" => code)
  end

  def setup
    super
    @dir = self.class.built
  end

  def test_the_stage_worker_checks_a_canvas_reel_with_check_js_and_an_svg_reel_as_before
    r = check("--canvas-worker")
    assert_equal [{ "type" => "ready", "listening" => true }], r["ready"]
    canvas = r["canvas"]
    assert canvas["told"]["canvas"], "the main thread is told a Canvas reel came"
    assert_equal %w[checked c1], [canvas["type"], canvas["seq"]]
    assert_nil canvas["about"], "a Canvas reel has no frames to describe"
    assert canvas["hadSong"]
    assert_equal false, canvas["songLeft"], "its song stays with the playground"
    assert canvas["same"], "the checked copy is the reel, its song aside"
    assert_equal [{ "type" => "reel", "canvas" => true }, { "type" => "checked", "about" => nil }], r["broken"], "check.js refuses it"
    told, checked = r["svg"]
    assert_equal({ "type" => "reel", "canvas" => false }, told.slice("type", "canvas"))
    svg = JSON.parse(File.read(File.join(@dir, "reels", "svg.json")))
    assert_equal [svg["view"], svg["frames"].size], checked["about"].values_at("view", "n"), "AsobiSafeReel, as before"
    assert_equal [{ "type" => "reel", "canvas" => true }, { "type" => "checked", "canvas" => true }], r["told"],
                 "canvas: true picks check.js, whatever the order of the fields"
    assert_equal [{ "type" => "reel", "canvas" => false }, { "type" => "checked", "canvas" => false, "about" => nil }], r["untold"]
    assert_equal 0, r["again"], "the same Reel twice is taken once"
    %w[frame probe player full].each_with_index do |ask, i|
      assert_equal [{ "id" => i + 1, "blob" => nil, "reel" => nil }], r["asks"][ask], "a Canvas reel has no frames: #{ask}"
    end
    assert_equal "image/svg+xml", r["asks"]["svgFrame"][0]["blob"]
  end

  def test_the_3d_arts_copy_changes_only_numbers_and_passes_check_js
    r = check("--canvas-worker")
    copy = r["copy"]
    assert copy["passes"]
    assert_equal %w[background view], copy["changed"]
    assert_equal [[-500, -400, 1000, 800], [0, 0, 0, 0]], copy.values_at("view", "background")
    assert_equal %w[view], copy["kept"], "with the background on, only the view"
    assert copy["original"], "the checked copy itself is left as it is"
    times = r["times"]
    assert_equal 12, times.size
    assert_equal [0, 8], [times.first, times.last]
    assert_equal times.sort.uniq, times
    assert_equal({ "canvas" => true, "stringified" => true, "svg" => false }, r["prefix"])
  end

  def test_the_stage_draws_a_canvas_reel_in_every_view_and_follows_the_playground
    r = check("--stage-canvas", chrome: true)
    assert_nil r["failed"]
    assert_empty r["errors"], "no error and nothing the CSP refused"
    still = JSON.parse(File.read(File.join(@dir, "reels", "still.json")))

    assert r["flat"]["shown"]
    assert_equal "flat", r["flat"]["mode"]
    assert_operator r["flat"]["artTimes"], :>=, 5, "noted every animation frame"

    uyuni = r["uyuni"]
    assert uyuni["shown"]
    assert_operator uyuni["diff"], :<, 6, "the paper's texture is the flat picture: #{uyuni["diff"]}"
    assert_equal 256, uyuni["flatAlpha"]["solid"]
    assert_equal 256, uyuni["artAlpha"]["solid"]
    assert_includes 384..1600, uyuni["canvas"]["size"].max
    assert_operator uyuni["canvas"]["uploads"], :>, 20
    assert uyuni["canvas"]["player"]
    assert_operator uyuni["artTimes"], :>=, 5

    b = r["background"]
    assert_equal [[0, 0, 0, 0], still["background"]], b.values_at("off", "on")
    assert_equal [%w[background], []], b.values_at("changed", "backChanged"), "B changes only the background's numbers"
    assert_operator b["offAlpha"]["clear"], :>, 0, "without the background, the paper shows through"
    assert_operator b["offAlpha"]["solid"], :>, 0, "and what the sketch drew stays"
    assert_equal 0, b["onAlpha"]["clear"]
    assert_equal ["#uyuni&bg=off", "#uyuni"], b["hashes"], "B writes the address"

    assert r["slider"]["shown"]
    assert_equal %w[seq-slider], r["slider"]["hellos"], "one hello once a new reel is on show"
    assert r["slider"]["followed"], "the playground's slider reaches the art"

    follow = r["follow"]
    assert follow["quarter"], "a value of a declared name is taken"
    assert_empty follow["types"] - FOLLOWED, "only the five types go to follow"
    assert_equal false, follow["evil"]
    refute_empty follow["long"]
    assert(follow["long"].none?, "an id longer than 32 is dropped")
    assert_equal false, follow["ninety"]

    again = r["flatAgain"]
    assert_equal "flat", again["mode"]
    assert_in_delta 0.6, again["first"][0], 1e-9, "the flat player starts in step"
    assert_equal false, again["art"], "the hidden player goes with the 3D view"

    address = r["address"]
    assert_equal "#flat", address["from"]
    assert_equal ["uyuni", "#uyuni&bg=off", false], address.values_at("mode", "hash", "withBackground"),
                 "the address changed from #flat to #uyuni&bg=off at once: Uyuni without the background, the address as written"
    assert address["shown"], "the 3D art draws the reel without its background"
    assert_equal [0, 0, 0, 0], address["background"]
    assert_operator address.dig("offAlpha", "clear").to_i, :>, 0, "the paper shows through"
    assert_equal ["flat", "#flat", true], address["back"].values_at("mode", "hash", "withBackground"),
                 "and #flat again: flat, with the background"

    screen = r["screen"]
    assert screen["shown"]
    assert_equal screen["sent"], screen["got"], "the screen effects reach the hidden player"
    assert screen["loaded"], "screen.js comes for them"

    spill = r["spill"]
    assert spill["shown"]
    paper, view = spill.values_at("paper", "view")
    assert(view[0] < paper[0] && view[1] < paper[1] && view[0] + view[2] > paper[0] + paper[2] && view[1] + view[3] > paper[1] + paper[3],
           "drawn over its extent: #{view} around #{paper}")
    assert spill["extent"]["spills"]

    photos = r["photos"]
    assert photos["shown"]
    left, _, width = photos["view"]
    assert_equal [-100, -60, 200, 120], photos["paper"]
    assert_operator left, :<, -150, "a photo that takes its time is measured once it has come: #{photos["view"]}"
    assert_operator left + width, :>, 160, "a photo past the paper is measured as it is drawn"
    assert_operator photos["held"]["right"], :>, 200, "and the art shows all of it: #{photos["held"]}"
    assert_operator photos["held"]["left"], :>, 50
    assert_equal({ "shown" => true, "view" => [-100, -60, 200, 120] }, r["late"], "a photo that never comes does not hold back the rest")

    bye = r["bye"]
    assert_equal [[true], 0], bye["player"].values_at("follows", "closed"), "bye { id }: the playground's player leaving"
    assert_equal [1, 0], bye["page"].values_at("closed", "follows"), "bye: the playground closed"
  end

  private

  def check(mode, chrome: false)
    out, err, status = capture3_utf8(chrome ? node_with_chrome : node, CHECK, mode, File.join(@dir, "site"), File.join(@dir, "reels"))
    skip err.strip if status.exitstatus == 2
    assert status.success?, err
    JSON.parse(out)
  end

  def node
    found = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { File.join(_1, "node") }.find { File.executable?(_1) }
    found || skip("node is not installed")
  end

  def node_with_chrome
    path = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR)
    chrome = ENV["CHROME"] ? File.executable?(ENV["CHROME"]) : File.executable?("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome") ||
      %w[google-chrome google-chrome-stable chromium chromium-browser].any? { |n| path.any? { File.executable?(File.join(_1, n)) } }
    skip "Chrome is not installed (set CHROME=/path/to/chrome)" unless chrome
    node
  end
end
