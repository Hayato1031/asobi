# frozen_string_literal: true

require_relative "test_helper"
require "tmpdir"
require "fileutils"
require "json"
require_relative "../site/build"

# The site's parts (its scripts and styles) while some of them are not there:
# for some seconds after a deploy, and in a window that was open before it
# (DESIGN.md section 11). In Chrome, with test/web/parts-check.mjs.
class PartsTest < Minitest::Test
  FIXTURES = File.expand_path("site/fixtures", __dir__)
  CHECK = File.expand_path("web/parts-check.mjs", __dir__)

  def seen
    @@seen ||= begin
      skip "node is not installed (the fixtures' community piece is checked with it)" unless AsobiSite.node
      Dir.mktmpdir("asobi-parts-test") do |dir|
        out = File.join(dir, "site")
        AsobiSite::Builder.new(data: FIXTURES, out:, log: nil).build
        sketch, reel = File.join(dir, "play.rb"), File.join(dir, "reel.json")
        File.write(sketch, "show circle(3), crt: true\n")
        made = Asobi::Sketch.evaluate(sketch)
        assert made["screen"], made["error"]
        File.write(reel, Asobi::Reel.json(made))
        json, err, status = capture3_utf8(AsobiSite.node, CHECK, out, reel)
        skip "Chrome is not installed (set CHROME=/path/to/chrome)" if status.exitstatus == 2
        assert status.success?, err
        JSON.parse(json).merge("version" => File.basename(part("", out)))
      end
    end
  end

  CODE = "#code=#{["show circle(3), crt: true\n"].pack("m0").tr("+/", "-_").delete("=")}".freeze

  def test_a_page_opens_again_until_its_parts_are_there
    assert_equal({ "opened" => 1, "address" => "/", "ready" => true }, seen["fine"], "nothing missing, nothing done")
    assert_equal({ "opened" => 2, "address" => "/playground#{CODE}", "ready" => true }, seen["script"], "with the sketch of its link")
    assert_equal({ "opened" => 3, "address" => "/ja/", "ready" => true }, seen["style"])
  end

  def test_a_part_that_never_comes_does_not_keep_the_page_opening
    assert_equal({ "opened" => 5, "address" => "/guide", "ready" => true }, seen["never"], "four more times, then the page as it is")
    assert_equal 1, seen["after"]["opened"], "and no more for this version in this tab"
  end

  def test_what_a_page_asks_for_later_is_asked_for_again_without_opening_the_page
    { "worker" => 3, "noWorker" => 3, "screen" => 2, "noScreen" => 3 }.each do |name, asked|
      assert_equal [1, asked, true], seen[name].values_at("opened", "asked", "ready"), name
    end
    assert seen["noScreen"]["picture"], "drawn without its effects"
  end

  def test_a_stage_window_whose_modules_are_gone_opens_again_in_the_same_view
    %w[main.js flat.js reel-worker.js].each do |name|
      assert_equal({ "opened" => 2, "address" => "/stage#side", "ready" => true }, seen["stage"][name], name)
    end
    assert_equal({ "opened" => 2, "address" => "/stage#fog&bg=off", "ready" => true, "asked" => 2 }, seen["stage"]["stage3d.js"])
  end

  def test_a_reel_is_asked_for_with_the_version_of_the_build
    assert_equal "reels/r00000000.js?v=#{seen["version"]}", seen["reel"]
  end
end
