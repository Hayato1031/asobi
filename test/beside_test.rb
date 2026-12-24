# frozen_string_literal: true

require_relative "test_helper"
require "tmpdir"
require "fileutils"
require "json"
require_relative "../site/build"

# The playground's Undo and the picture kept beside (site/assets/playground.js):
# DESIGN.md section 11, 「元に戻す」と「この絵を残す」.
class BesideTest < Minitest::Test
  FIXTURES = File.expand_path("site/fixtures", __dir__)
  CHECK = File.expand_path("web/beside-check.mjs", __dir__)
  CODES = {
    red: "show square(60).colored(:red)\n", blue: "show square(60).colored(:blue)\n", white: "show square(60).colored(:white), on: :black\n",
    mistake: "show square(60).colord(:red)\n",
    dial: "show square(30).colored(:red).pulse(to: 2).by(:slider, :size)\n",
    turning: "show square(60).colored(:red).spin(every: 3)\n"
  }.freeze

  def self.built
    @built ||= begin
      out = Dir.mktmpdir("asobi-beside-test")
      Minitest.after_run { FileUtils.remove_entry(out) if File.exist?(out) }
      AsobiSite::Builder.new(data: FIXTURES, out:, log: nil).build
      out
    end
  end

  def setup
    super
    skip "node is not installed (the fixtures' community piece is checked with it)" unless AsobiSite.node
    @out = self.class.built
  end

  # What the page did in Chrome, with a pretend worker (test/web/beside-check.mjs).
  def seen
    @@seen ||= begin
      answers = CODES.to_h { |name, code| [code, name == :mistake ? JSON.generate(error: "play.rb:1  no colord", code:) : made(code)] }
      first = JSON.parse(File.read(File.join(@out, "playground.html"), encoding: "UTF-8")[%r{id="play-config">(.*?)</script>}m, 1])["defaultCode"]
      answers[first] = made(first) # (Start again goes back to it)
      file = File.join(@out, "..", "#{File.basename(@out)}-answers.json")
      File.write(file, JSON.generate(answers))
      out, err, status = capture3_utf8({ "CODES" => JSON.generate(CODES) }, AsobiSite.node, CHECK, @out, file)
      File.delete(file)
      skip "Chrome is not installed (set CHROME=/path/to/chrome)" if status.exitstatus == 2
      assert status.success?, err
      JSON.parse(out)
    end
  end

  # The reel Ruby makes for a sketch, as JSON.
  def made(code)
    Dir.mktmpdir do |dir|
      file = File.join(dir, "play.rb")
      File.write(file, code)
      reel = Asobi::Sketch.evaluate(file)
      assert_nil reel["error"]
      Asobi::Reel.json(reel)
    end
  end

  def test_the_buttons_say_what_they_do_and_wait_until_they_can
    { "playground.html" => ["Undo", "Keep beside", "Swap: edit this one", "Remove this one"],
      "ja/playground.html" => %w[元に戻す この絵を残す 大きい絵と入れ替えて、こっちを編集 この絵を消す] }.each do |file, (undo, keep, swap, drop)|
      html = File.read(File.join(@out, file), encoding: "UTF-8")
      assert_match(/<button type="button" id="undo" [^>]*aria-label="#{undo}" hidden>/, html, file)
      assert_match(%r{<button type="button" id="keep" [^>]*title="[^"]+" hidden>#{keep}</button>}, html, file)
      assert_match(/<div id="beside" class="beside" hidden>/, html, file)
      { "beside-swap" => swap, "beside-drop" => drop }.each { |id, label| assert_match(/<button type="button" id="#{id}" [^>]*aria-label="#{label}">/, html, file) }
    end
  end

  def test_undo_goes_back_step_by_step_through_what_was_typed
    assert_equal ["red", false, true, false], seen["untouched"].values_at("code", "undo", "keep", "beside"), "nothing to undo: no arrow"
    all = "# one two three\n# fo"
    assert_equal [all, "# one two three\n# four", "# one two three\n", "# one two three", "# one", "", ""], seen["typed"],
                 "a rest, a new line and deleting each begin a step"
    size = CODES[:red].size
    assert_equal({ "undo" => false, "caret" => [size, size] }, seen["typedBack"], "the caret is back too, and the arrow is gone")
    assert_equal ["# one", "# one two three", "# one two three!", "# one two three"], seen["redone"], "Shift goes forward, until something else is typed"
    assert_equal ["  show", "show s", 0], seen["tab"]
  end

  def test_undo_brings_back_the_code_that_start_again_took_away
    assert_equal({ "away" => true, "link" => true, "knob" => 0.5 }, seen["startAgain"], "with its link and its sliders")
  end

  def test_a_kept_picture_stays_while_the_code_changes_and_the_two_swap
    what = %w[code pictures keep beside hash]
    assert_equal ["red", "red red", false, true, "red"], seen["kept"].values_at(*what)
    assert_equal ["blue", "blue red", false, true, "blue"], seen["changed"].values_at(*what)
    assert_equal ["red", "red blue", false, true, "red"], seen["swapped"].values_at(*what), "the big one is the one in the editor"
    assert_equal [["blue", "blue red", false, true, "blue"], ["red", "red red", false, true, "red"], ["red", "red null", true, false, "red"]],
                 seen["undone"].map { _1.values_at(*what) }, "Undo takes back the swap, the edit and the keeping"
    assert_equal seen["changed"].values_at(*what), seen["redoneBeside"].values_at(*what)
    assert_equal true, seen["shared"], "a link is the sketch in the editor and nothing else"
    assert_equal [], seen["errors"]
  end

  def test_a_kept_picture_stays_with_its_tab
    seen.values_at("reloaded", "japanese").each { |page| assert_equal ["blue", "blue red", true], page.values_at("code", "pictures", "beside") }
    assert_equal ["white", "white null", false], seen["elsewhere"].values_at("code", "pictures", "beside"), "it belongs to the sketch it was beside"
    assert_equal ["blue null", true, false, nil, 0], seen["dropped"].values_at("pictures", "keep", "beside", "stored", "players")
  end

  def test_code_with_a_mistake_can_wait_in_the_corner
    message = "play.rb:1  no colord"
    assert_equal [["mistake", "red red", message], ["red", "red red", nil], ["mistake", "red red", message]],
                 seen["mistake"].map { _1.values_at("code", "pictures", "error") }
  end

  def test_each_of_the_two_keeps_its_sliders
    assert_equal [[0.25, 0.25], [0.25, 0.75], [0.75, 0.25]], seen["knobs"], "kept, swapped, undone: [big, small]"
    assert_equal "hidden", seen["quiet"], "the small one shows no sliders"
  end

  def test_p_stops_both_and_both_go_on
    assert_equal [[true, true], [false, false], [false, false], [true, true]], seen["p"], "playing, P, swapped, P again: [big, small]"
  end
end
