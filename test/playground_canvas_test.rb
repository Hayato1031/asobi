# frozen_string_literal: true

require_relative "test_helper"
require "tmpdir"
require "fileutils"
require "json"
require "rbconfig"
require_relative "../site/build"

# The playground (site/assets/playground.js) with Canvas reels (DESIGN.md
# section 16, stage 6). test/web/playground-check.js runs the page in plain
# Node, with the site's own check.js, paint.js and ruby-worker.js, and a
# pretend worker that answers each code below with the reel Ruby made for it
# (Asobi::Web in the site's bundle, as the playground's worker would).
class PlaygroundCanvasTest < Minitest::Test
  FIXTURES = File.expand_path("site/fixtures", __dir__)
  CHECK = File.expand_path("web/playground-check.js", __dir__)
  CODES = {
    "still" => "show circle(radius: 3)\n",
    "framed" => "show circle(radius: 3).animate(2) { |c, t| c.move(right: t * 9) }\n",
    "moving" => "show circle(radius: 3).spin\n",
    "knob" => "knob = by(:slider, :size)\nshow circle(radius: 3).pulse(to: 3).by(knob)\n",
    "song" => %(play "beat.wav"\nshow circle(radius: 3)\n),
    "screen" => "show circle(radius: 3), crt: true\n",
    "screen2" => "show circle(radius: 2), chromatic: true\n",
    "user" => %(play "mine.mp3"\nshow circle(radius: 3)\n)
  }.freeze
  # Made in a plain Ruby from the bundle: what run answers, for "framed" what
  # start and finish answer, for "still" also what svg answers ("Save SVG").
  # "user" plays a song chosen on the page; its id is the harness's to fill in.
  MAKE = <<~RUBY
    eval(File.read(ARGV[0], encoding: "UTF-8"), TOPLEVEL_BINDING, "asobi.rb", 1)
    out = {}
    JSON.parse($stdin.read).each do |name, code|
      Asobi::Web.offer_song("mine.mp3", "0123456789ab") if name == "user"
      out[name] = { "code" => code }
      if name == "framed"
        out[name]["preview"] = Asobi::Web.start(code, "en")
        out[name]["whole"] = Asobi::Web.finish
      else
        out[name]["whole"] = Asobi::Web.run(code, "en")
      end
      out[name]["svg"] = Asobi::Web.svg(code, "en") if name == "still"
    end
    puts JSON.generate(out)
  RUBY

  # One build of the fixtures and one run of the page per language, shared.
  def self.built
    @built ||= begin
      out = Dir.mktmpdir("asobi-playground-canvas")
      Minitest.after_run { FileUtils.remove_entry(out) if File.exist?(out) }
      AsobiSite::Builder.new(data: FIXTURES, out:, log: nil).build
      out
    end
  end

  def self.answers = @answers ||= {}

  def node
    found = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { File.join(_1, "node") }.find { File.executable?(_1) }
    found || skip("node is not installed")
  end

  def reels
    out = self.class.built
    file = File.join(out, "reels.json")
    return file if File.exist?(file)

    json, err, status = capture3_utf8({ "ASOBI_LIVE" => nil }, RbConfig.ruby, "-e", MAKE, part("asobi.rb", out),
                                      stdin_data: JSON.generate(CODES))
    assert status.success?, err
    made = JSON.parse(json)
    made.each { |name, r| assert_nil JSON.parse(r["whole"])["error"], name }
    File.write(file, json)
    file
  end

  def page(lang)
    self.class.answers[lang] ||= begin
      out = self.class.built
      html = File.join(out, lang == "ja" ? "ja/playground.html" : "playground.html")
      json, err, status = capture3_utf8(node, "--experimental-vm-modules", "--no-warnings", CHECK,
                                        part("playground.js", out), html, "canvas", reels)
      assert status.success?, err
      JSON.parse(json)
    end
  end

  def both = %w[en ja].each { |lang| yield page(lang), lang }

  # ---- the reel on screen --------------------------------------------------------

  def test_each_kind_of_canvas_reel_reaches_the_player_as_check_js_copy
    both do |r, lang|
      ui = r["ui"]
      kinds = r["kinds"]
      %w[still framed moving knob song screen].each do |name|
        assert_equal ["canvas"], kinds[name]["given"], "#{lang} #{name}: the whole reel, once (a preview waits while a picture is on screen)"
        assert kinds[name]["copy"], "#{lang} #{name}: check.js's copy, not the engine's object"
      end
      # Save SVG only for a still picture; anything that moves, reacts, plays or has effects saves HTML.
      assert_equal "svg", kinds["still"]["label"], lang
      %w[framed moving knob song screen].each { assert_equal "html", kinds[_1]["label"], "#{lang} #{_1}" }
      # The readout: the clock for what moves (or has effects), else still / reacts.
      assert_equal ui["still"], kinds["still"]["readout"], lang
      assert_equal ui["reacts"], kinds["knob"]["readout"], lang
      assert_equal ui["reacts"], kinds["song"]["readout"], lang
      %w[framed moving screen].each { assert_match(/\A\d+\.\ds\z/, kinds[_1]["readout"], "#{lang} #{_1}") }
      # A motion's preview from a picture on screen: held back, and saving waits.
      assert_equal({ "given" => 0, "label" => "html", "readout" => "…" }, kinds["framedHeld"], lang)
    end
  end

  def test_a_canvas_reel_the_check_refuses_is_never_drawn
    both do |r, lang|
      blocked = r["ui"]["blocked"]
      assert_includes blocked, lang == "ja" ? "表示しませんでした" : "was not shown"
      refused = r["refused"]["reels"]
      assert_equal 12, refused.size, lang
      refused.each do |name, got|
        assert_equal [blocked], got["given"], "#{lang} #{name}: only the error Reel that says so"
        assert_equal "svg", got["label"], "#{lang} #{name}: the picture before stays (and is what saving saves)"
      end
      refute r["refused"]["polluted"], "__proto__ in a reel reaches no object's prototype"
    end
  end

  # ---- saving -----------------------------------------------------------------

  def test_save_svg_of_a_canvas_still_asks_the_engine_and_saves_only_checked_svg
    both do |r, lang|
      ui = r["ui"]
      saved = r["saveSvg"]["saved"]
      assert_equal "svg", saved["label"]
      assert_equal [{ "code" => CODES["still"], "lang" => lang, "id" => "number" }], saved["asked"], "asked once, however often clicked"
      assert_equal ui["saving_svg"], saved["statusNow"]
      assert_includes ui["saving_svg"], lang == "ja" ? "SVG を描いています" : "Drawing the SVG"
      assert_equal 1, saved["downloads"]
      download = saved["download"]
      assert_equal "asobi.svg", download["filename"]
      assert_equal "image/svg+xml;charset=utf-8", download["mime"]
      assert_includes download["content"], '<circle r="3"/>'
      refute_match(/<script|foreignObject|\son\w+=/i, download["content"])
      assert_equal ui["saved_svg"], saved["status"]
      # An answer AsobiSafeReel does not pass, or an error: nothing saved.
      r["saveSvg"]["bad"].each do |kind, got|
        assert_equal({ "downloads" => 0, "status" => ui["save_failed"] }, got, "#{lang} #{kind}")
      end
    end
  end

  def test_save_html_of_a_canvas_reel_carries_the_sites_scripts_like_reel_page
    both do |r, lang|
      assets, parts = r.values_at("assets", "parts")
      html = r["saveHtml"]
      three = ["/*PLAYER*/ v", "/*CHECK*/ va", "/*PAINT*/ va"]
      { "moving" => three, "song" => three, "user" => three, "screen" => three + ["/*SCREEN*/ v"] }.each do |name, scripts|
        got = html[name]
        assert_equal "asobi.html", got["filename"], "#{lang} #{name}"
        assert_equal "<!doctype html>\n", got["start"]
        assert_equal scripts, got["scripts"], "#{lang} #{name}: player.js, check.js, paint.js (screen.js for effects), in order"
        assert_equal got["openings"], got["closings"], "#{lang} #{name}: no script ends early"
        refute got["rawClose"], "#{lang} #{name}: no </script inside a script"
        assert got["reel"]["passes"], "#{lang} #{name}: the saved reel passes check.js again"
        refute_includes got["reel"]["keys"].split, "pending"
        refute got["blob"], "#{lang} #{name}"
        refute got["user"], "#{lang} #{name}"
      end
      assert_equal %w[check.js paint.js player.js].map { parts + _1 }, html["moving"]["fetched"]
      assert_equal %w[check.js paint.js player.js screen.js].map { parts + _1 }, html["screen"]["fetched"]
      assert_nil html["moving"]["reel"]["song"]
      assert_equal({ "id" => "3ff79180f05b", "src" => "data:audio/wav;base64," }, html["song"]["reel"]["song"])
      assert_includes html["song"]["fetched"], "#{assets}beat.wav"
      # A song chosen on the page: it plays from its file here, and the saved page has the file inside.
      user = html["user"]
      assert_equal CODES["user"], user["code"]
      assert_equal "blob", user["playing"]
      assert_equal "user/ID", user["given"], "the reel keeps the src it was checked with"
      assert_equal ["mine.mp3"], user["dataReads"]
      assert user["data"]
      assert_equal "data:audio/mpeg;base64", user["reel"]["song"]["src"]
    end
  end

  # ---- songs ------------------------------------------------------------------

  def test_the_player_asks_where_a_song_plays_and_gets_only_the_sites_or_a_chosen_file
    both do |r, lang|
      songs = r["songs"]
      assets = r["assets"]
      assert_equal({ "id" => "3ff79180f05b", "src" => "assets/beat.wav" }, songs["kept"], "the reel's src is never rewritten")
      assert_equal %w[controls image keys language song], songs["mountKeys"]
      id = songs["id"]
      expected = Hash.new(nil).merge("assets/beat.wav" => "#{assets}beat.wav", "assets/my-song_2.ogg" => "#{assets}my-song_2.ogg",
                                     "user/#{id}" => "blob")
      songs["answers"].each do |src, url|
        if expected[src]
          assert_equal expected[src], url, "#{lang} #{src.inspect}"
        else
          assert_nil url, "#{lang} #{src.inspect}"
        end
      end
      assert songs["blobIsTheFile"]
    end
  end

  # ---- the stage window -----------------------------------------------------------

  def test_the_stage_gets_canvas_reels_and_the_players_lead
    both do |r, lang|
      stage = r["stage"]
      assert_equal 1, stage["afterHello"]["leads"], lang
      assert_equal "clock", stage["afterHello"]["types"].last, "#{lang}: lead goes on the page's channel, after the reel"
      assert_equal 2, stage["afterHere"], "#{lang}: and again on every here"
      reel = stage["reel"]
      assert_equal({ "canvas" => true, "frames" => 1, "fps" => 60, "parts" => false, "seq" => "string", "song" => false,
                     "passes" => true, "text" => false }, reel, lang)
      assert_equal({ "canvas" => true, "frames" => stage["framed"]["table"], "table" => stage["framed"]["table"] }, stage["framed"])
      assert_equal stage["reelsBeforeByes"] + 1, stage["afterLeadBye"], "#{lang}: a bye with an id is another page's player"
      assert_equal stage["afterLeadBye"], stage["afterStageBye"], "#{lang}: the stage's own bye"
    end
  end

  # ---- screen effects -------------------------------------------------------------

  def test_the_first_reel_with_effects_brings_screen_js_once
    both do |r, lang|
      screen = r["screen"]
      address = "http://x/#{r["parts"].delete_prefix("../")}screen.js"
      assert_equal [address], screen["early"]["imports"], "#{lang}: one of the page's parts, a whole address"
      assert_equal 1, screen["early"]["given"]
      assert_equal 2, screen["given"], "#{lang}: the same reel again once screen.js is here"
      assert screen["again"]
      assert_equal 1, screen["next"]
      assert_equal [address], screen["imports"], "#{lang}: once"
      assert screen["window"]
    end
  end

  # ---- the first picture ----------------------------------------------------------

  def test_the_first_picture_is_checked_and_the_selftest_marker_says_canvas
    both do |r, lang|
      first = r["firstPicture"]
      assert_equal({ "error" => nil, "canvas" => true, "frames" => 0, "first" => nil }, first["marker"])
      early = first["early"]
      assert_equal ["canvas"], early["given"], lang
      assert early["copy"]
      assert_equal "svg", early["label"]
      assert_equal r["ui"]["loading_ruby"], early["status"], "#{lang}: Save SVG before Ruby is here"
      assert_equal 0, first["brokenGiven"], "#{lang}: a built reel that does not pass waits for Ruby"
    end
  end

  # ---- the worker -----------------------------------------------------------------

  # ruby-worker.js with a pretend engine: { type: "svg" } is not an edit.
  def test_the_worker_answers_svg_without_stopping_a_whole_reel
    worker = page("en")["worker"]
    assert_equal({ "out" => [[1, "svg:still"]], "log" => ["svg still ja"] }, worker["idle"])
    assert_equal [[1, "pending"], [1, "whole:motion a"], [2, "svg:still"]], worker["building"]["out"], "it waits for the whole Reel"
    assert_equal ["start motion a", "svg still en"], worker["building"]["log"]
    assert_equal [[1, "pending"], [1, "skipped"], [2, "svg:still"], [3, "pending"], [3, "whole:motion b"]], worker["newer"]["out"]
    assert_equal ["start motion a", "drop", "svg still en", "start motion b"], worker["newer"]["log"]
  end
end
