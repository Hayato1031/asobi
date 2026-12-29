# frozen_string_literal: true

require_relative "test_helper"
require_relative "honest_piece"
require "yaml"
require_relative "../site/community"

# How a picture's sliders and switches are set goes with its code (DESIGN.md
# section 11, 「手で動かした状態もリンクで届く」): from a page of the site into
# the playground, over a shared link and Remix into the form for "Made with
# asobi", from there into community.yml, and from the piece shown on the site
# back into the playground. And the links that AI agents get from the site.
class SettingsTest < Minitest::Test
  include HonestPiece

  FIXTURES = File.expand_path("site/fixtures", __dir__)
  CHECK = File.expand_path("web/settings-check.mjs", __dir__)
  Reader = AsobiSite::Community::Reader
  EXAMPLES = YAML.safe_load_file(File.expand_path("../site/data/examples.yml", __dir__))
  FLOWER = EXAMPLES.find { _1["id"] == "knob_flower" }
  FEWER = FLOWER["code"].sub("repeat(36)", "repeat(9)").freeze
  SWITCHES = <<~RUBY
    size = by(:slider, :size)
    key = square(20).colored(:red).spin(every: 2).when_pressed("1", toggle: true)
    pads = [0, 60].map { |x| circle(10).move(right: x, down: 40).pulse(to: 2).when_clicked(toggle: true) }
    show key + pads.reduce(:+) + circle(10).pulse(to: 2).by(size), on: :black
  RUBY
  # A pad of a MIDI controller that switches (DESIGN.md section 19).
  PAD = "show square(20).colored(:red).spin(every: 2).on_midi(note: 36, toggle: true), on: :black\n"
  # What the form says of each, as community.yml gets it.
  SET = { "fewer" => { "s" => { "twist" => 0.51 } }, "switches" => { "s" => { "size" => 0.25 }, "k" => ["1"], "p" => [1] } }.freeze

  # A copy of the fixtures with the knob flower, and two pieces people sent.
  def self.data(dir, test)
    data = File.join(dir, "data")
    FileUtils.cp_r(FIXTURES, data)
    File.write(File.join(data, "examples.yml"), "\n" + YAML.dump([FLOWER.except("near", "try")]).delete_prefix("---\n"), mode: "a")
    sent = { "fewer" => FEWER, "switches" => SWITCHES }.map do |id, code|
      { "id" => id, "title" => { "en" => id }, "author" => "Someone", "set" => SET[id], "code" => code }
    end
    File.write(File.join(data, "community.yml"), YAML.dump(sent))
    FileUtils.mkdir_p(File.join(data, "community"))
    sent.each { |piece| File.write(AsobiSite::CommunityPictures.path(data, piece["id"]), JSON.generate(test.honest(piece["id"], piece["code"]), max_nesting: false)) }
    data
  end

  def built
    @@built ||= begin
      dir = Dir.mktmpdir("asobi-settings-test")
      Minitest.after_run { FileUtils.remove_entry(dir) if File.exist?(dir) }
      AsobiSite::Builder.new(data: self.class.data(dir, self), out: File.join(dir, "out"), log: nil).build
      dir
    end
  end

  def setup
    super
    skip "node is not installed (community pieces are checked with it)" unless AsobiSite.node
    ENV["ASOBI_LIVE"] = "0"
  end

  def page(name) = File.read(File.join(built, "out", name), encoding: "UTF-8")

  # What the pages did in Chrome (test/web/settings-check.mjs).
  def seen
    @@seen ||= begin
      codes = [FLOWER["code"], FEWER, SWITCHES].map { AsobiSite.display_code(_1) }
      first = JSON.parse(page("playground.html")[%r{id="play-config">(.*?)</script>}m, 1])["defaultCode"]
      plain = "show circle(20)\n"
      started = "show circle(20 + by(:slider, :size, start: 0.5) * 40)\n"
      answers = (codes + [first, plain, started, PAD]).to_h { |code| [code, Asobi::Reel.json(honest("piece", code)["reel"])] }
      file = File.join(built, "answers.json")
      File.write(file, JSON.generate(answers))
      ask = { flower: codes[0], fewer: codes[1], plain:, started:, pad: PAD, sent: "fewer", switches: "switches", word: "spin" }
      out, err, status = capture3_utf8({ "ASK" => JSON.generate(ask) }, AsobiSite.node, CHECK, File.join(built, "out"), file)
      skip "Chrome is not installed (set CHROME=/path/to/chrome)" if status.exitstatus == 2
      assert status.success?, err
      JSON.parse(out)
    end
  end

  def test_a_pictures_sliders_go_into_the_playground_with_its_code
    refute seen["untouched"], "nothing touched: the link it always had"
    assert_equal 0.5, seen["back"], "out of view and back: as it was set"
    assert_equal ["/ja/playground", 0.5], seen["edit"]
    assert_empty seen["errors"]
  end

  def test_they_stay_over_the_shared_link_remix_and_the_form
    assert_equal ["/ja/view", 0.5], seen["view"]
    assert_equal ["/ja/remix", 0.51], seen["remix"]
    sent = seen["sent"]
    assert_equal AsobiSite.display_code(FEWER), sent["code"]
    assert_equal SET["fewer"], YAML.safe_load("set: #{sent["settings"]}")["set"], "the form's field goes into community.yml as it is"
    assert_equal SET["fewer"], Reader.settings_of(sent["link"]), "and so do those of a pasted link"
  end

  def test_a_piece_someone_sent_plays_as_it_was_set_and_opens_so
    SET.each do |id, set|
      assert_equal set, seen[id]["shown"], "#{id}: on the examples page"
      assert_equal set, JSON.parse(seen[id]["sent"]["settings"]), "#{id}: opened in the playground"
      # without a script the link is right too
      link = page("examples.html")[/id="#{id}".*?class="to-play" href="([^"]+)"/m, 1]
      assert_equal set, Reader.settings_of(CGI.unescapeHTML(link)), id
    end
  end

  def test_a_link_without_settings_opens_as_before
    assert_equal [0, nil], seen["plain"]
  end

  # What is as the sketch starts it is not in the link; 0 is, when that is not the start.
  def test_a_slider_with_a_start
    (start, untouched), (moved, sent) = seen["started"]
    assert_equal [0.5, nil], [start, untouched]
    assert_equal [0, { "s" => { "size" => 0 } }], [moved, JSON.parse(sent)]
  end

  # The playground plays from a controller, and a pad that is on is on over the link, too.
  def test_a_midi_pad_that_is_on_stays_on_over_the_shared_link
    off, on, shared, there = seen["pad"]
    assert_equal ["クリックで MIDI につなぎます", nil], off, "in the words of the page"
    assert_equal ["", { "k" => ["note:36"] }], [on[0], JSON.parse(on[1])]
    assert_equal({ "k" => ["note:36"] }, Reader.settings_of(shared))
    assert_equal ["/ja/view", true, { "k" => ["note:36"] }], there, "it turns there before anyone connects MIDI, and is on after Remix"
  end

  def test_ai_agents_get_links_that_open_from_every_kind_of_page
    assert_equal 10, seen["tools"].size
    seen["tools"].each do |from, got|
      lang = from.start_with?("/ja") ? "/ja" : ""
      assert_equal ["#{lang}/reference#spin", "#{lang}/reference.md", "#{lang}/playground", true, 200, true, true], got, from
    end
  end

  def test_only_pages_with_such_a_picture_load_what_sets_it
    { "examples/knob-flower.html" => true, "examples.html" => true, "examples/flower.html" => false, "learn/first-flower.html" => false }.each do |file, wanted|
      assert_equal wanted, page(file).include?("/sketch-engine.js"), file
    end
  end

  # ---- what the maintainer does with them ----------------------------------------

  def test_read_prints_the_line_for_community_yml
    link = "https://asobi.myura.me/view#code=#{AsobiSite.encode_code(FEWER)}"
    report = Reader.report("#{link}&set=#{AsobiSite.encode_set(SET["switches"])}\n")
    line = report.lines.find { _1.start_with?("  set: ") }
    assert_equal({ "set" => SET["switches"] }, YAML.safe_load(line.strip))
    refute_includes Reader.report(link), "set:"
    [%({"s":{"size":2}}), %({"s":{}, "x":1}), "[]", "{}", "no", %({"p":[-1]}), "[" * 9].each do |text|
      report = Reader.report("#{link}&set=#{AsobiSite.encode_code(text)}")
      assert_includes report, "Leave that out", text
      refute_includes report, "  set:", text
    end
  end

  def test_the_build_refuses_settings_the_piece_does_not_have
    { { "s" => { "twist" => 1.5 } } => "should be the line", { "s" => "twist" } => "should be the line", "twist" => "should be the line",
      { "s" => { "size" => 0.5 } } => "no slider \"size\"", { "k" => ["2"] } => "no switch key \"2\"", { "p" => [0] } => "no pad 0" }.each do |set, message|
      Dir.mktmpdir do |dir|
        data = File.join(dir, "data")
        FileUtils.cp_r(File.join(built, "data"), data)
        pieces = YAML.safe_load_file(File.join(data, "community.yml")).first(1).each { _1["set"] = set }
        File.write(File.join(data, "community.yml"), YAML.dump(pieces))
        builder = AsobiSite::Builder.new(data:, out: File.join(dir, "out"), log: nil)
        error = assert_raises(AsobiSite::BuildError, set.inspect) { builder.build }
        assert_includes error.message, message
      end
    end
  end
end
