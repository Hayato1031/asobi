# frozen_string_literal: true

require_relative "test_helper"
require "tmpdir"
require "fileutils"
require "json"
require_relative "../site/build"

# What a shared link opens (site/assets/view.js, view.html) and where its
# Remix goes (remix.html): DESIGN.md section 11.
class ViewTest < Minitest::Test
  FIXTURES = File.expand_path("site/fixtures", __dir__)
  CHECK = File.expand_path("web/view-check.mjs", __dir__)

  def self.built
    @built ||= begin
      out = Dir.mktmpdir("asobi-view-test")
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

  def read(rel) = File.read(File.join(@out, rel), encoding: "UTF-8")
  def config(rel, id) = JSON.parse(read(rel)[%r{id="#{id}">(.*?)</script>}m, 1])

  def test_the_page_shows_the_way_home_and_remix_and_nothing_else_to_press
    { "view.html" => ["en", "A sketch made with asobi", "./", ""],
      "ja/view.html" => ["ja", "asobi で作った作品", "./", "../"] }.each do |file, (lang, title, home, root)|
      html = read(file)
      assert_includes html, %(<html lang="#{lang}" data-root="#{root}" data-page="view">), file
      assert_includes html, "<title>#{title}</title>", file
      # (one button waits for a sketch whose photo or song is not here: test/playground_test.rb)
      assert_equal [%(<button type="button" id="choose" class="btn" hidden>#{AsobiSite::UI[lang.to_sym][:choose_file]}</button>)], html.scan(%r{<button.*?</button>}m), file
      assert_equal [home, "remix"], html.scan(/<a\b[^>]*\shref="([^"]*)"/).flatten, file
      assert_match(%r{<a id="remix"[^>]* title="[^"]+" hidden>Remix</a>}, html, file)
      assert_equal %w[check.js code-url.js paint.js player.js safe-reel.js site.js sketch-engine.js steps.js tint.js view.js],
                   html.scan(%r{<script src="#{Regexp.escape(root)}assets/\h{12}/([\w-]+\.js)"[^>]* defer>}).flatten.sort, file
      assert_equal "playground", config(file, "view-config")["playground"], file
    end
  end

  # An address without the part after "#" is a link without its sketch, so
  # nothing on the page names one: a site that shares by it would lose it.
  def test_the_page_is_not_for_search_and_names_no_address_of_its_own
    %w[view.html ja/view.html].each do |file|
      assert_includes read(file), '<meta name="robots" content="noindex">', file
      refute_match(/rel="canonical"|og:url/, read(file), file)
    end
    %w[sitemap.xml llms.txt _routes.json].each { refute_match(%r{asobi\.myura\.me/(?:ja/)?(?:view|remix)\b|"/(?:ja/)?(?:view|remix)"}, read(_1), _1) }
  end

  def test_remix_is_the_playground_at_an_address_of_its_own
    { "remix.html" => "playground.html", "ja/remix.html" => "ja/playground.html" }.each do |remix, playground|
      assert_equal read(playground), read(remix)
      assert_match(%r{<link rel="canonical" href="https://asobi\.myura\.me/(?:ja/)?playground">}, read(remix))
      assert_equal "view", config(playground, "play-config")["view"], "Share hands out the page that shows"
    end
  end

  def test_the_pages_link_to_each_other_from_the_disk_too
    Dir.mktmpdir do |dir|
      out = File.join(dir, "out")
      AsobiSite::Builder.new(data: FIXTURES, out:, log: nil, file_links: true).build
      html = File.read(File.join(out, "view.html"), encoding: "UTF-8")
      assert_includes html, 'href="remix.html"'
      assert_includes html, '"playground":"playground.html"'
      assert_includes File.read(File.join(out, "playground.html"), encoding: "UTF-8"), '"view":"view.html"'
    end
  end

  # How far Ruby has come down is told from the size of the pinned file, and two
  # of its bytes are changed on the way: a new version needs its new size (curl
  # it and count the unpacked bytes) and its new place, or no patch at all.
  def test_the_size_and_the_patch_of_ruby_belong_to_the_pinned_version
    assert_equal ["2.10.1", "@ruby/4.0-wasm-wasi", 32_555_374],
                 [AsobiSite::RUBY_WASM_VERSION, AsobiSite::RUBY_WASM_RUBY, AsobiSite::RUBY_WASM["bytes"]]
    at, was, now = AsobiSite::RUBY_WASM["patch"].values_at("at", "was", "now")
    assert_equal [6_126_286, "41 00 20 03 41 03 41 22 41 7f 42 00 10 f6 4e"], [at, was]
    assert_equal was.sub("20 03", "41 00"), now, "mmap(0, 0, ...), which always fails, for mmap(0, size, ...)"
  end

  # ---- in Chrome, with a pretend worker (test/web/view-check.mjs) --------------

  EXAMPLE = AsobiSite.display_code(YAML.safe_load_file(File.join(FIXTURES, "home.yml"))["hero_code"])
  CODES = {
    edited: "# mine: a <b>red</b> dot\nshow circle(3).colored(:red)\n",
    motion: "show circle(3).pulse\n", error: "show circle.colord(:red)\n", attack: "show circle # attack\n",
    crash: "show circle # crash\n", stuck: "loop { 1 }\n", example: EXAMPLE,
    dial: "show circle(9).colored(:red).pulse(to: 3).by(:slider, :size)\n",
    board: <<~RUBY
      pad = square(9).colored(:red).pulse(to: 1.5).when_clicked(toggle: true)
      dot = circle(5).pulse(to: 3).by(:slider, :size).sway(by: 90).by(:slider, :wide)
      lamp = circle(4).pulse(to: 2).by(when_pressed("2", toggle: true))
      show (pad * 3).in_row(gap: 5) + dot.move(up: 30) + star.move(right: 40).spin.when_pressed("1", toggle: true) + lamp.move(down: 30)
    RUBY
  }.freeze

  def seen
    @@seen ||= begin
      attack = { frames: ['<image href="x:" onerror="alert(1)"/>'], fps: 1, view: [0, 0, 1, 1], code: "x", error: nil }
      whole = JSON.parse(made(CODES[:motion]))
      answers = {
        CODES[:edited] => [{ json: made(CODES[:edited]) }],
        CODES[:motion] => [{ json: JSON.generate(whole.merge("pending" => true)), pending: true }, { json: JSON.generate(whole) }],
        CODES[:error] => [{ json: JSON.generate(error: "play.rb:1  no colord", code: CODES[:error]) }],
        CODES[:attack] => [{ json: JSON.generate(attack) }],
        CODES[:crash] => [{ fatal: "unreachable" }],
        CODES[:dial] => [{ json: made(CODES[:dial]) }],
        CODES[:board] => [{ json: JSON.generate(JSON.parse(made(CODES[:board])).merge("pending" => true)), pending: true }, { json: made(CODES[:board]) }]
      }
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

  def test_a_shared_sketch_shows_its_code_then_its_picture_and_remix_opens_it
    link = "#code=#{AsobiSite.encode_code(CODES[:edited])}&size=0.5"
    waiting = seen["waiting"]
    assert_equal [true, false, nil, nil], waiting.values_at("waiting", "picture", "remix", "error"), "the code while Ruby comes down"
    assert_equal CODES[:edited], waiting["code"], "as text, never as HTML"
    assert_in_delta 0.5, waiting["bar"][/scaleX\((.*)\)/, 1].to_f, 0.001, "half of Ruby has come"

    shown = seen["shown"]
    assert_equal [false, true, true, nil, nil], shown.values_at("waiting", "picture", "painted", "bar", "error")
    assert_equal 0, shown["buttons"], "nothing to press but Remix"
    assert_equal "#{seen["base"]}/remix#{link}", shown["remix"], "all of the link goes on"

    assert_equal({ "path" => "/remix", "code" => CODES[:edited] }, seen["remix"])
    mine = AsobiSite.encode_code("#{CODES[:edited]}# mine\n")
    assert_equal "#{seen["base"]}/view#code=#{mine}", seen["shared"], "Share there: the changed sketch, to look at"
    assert_equal "#{seen["base"]}/remix#code=#{mine}", seen["address"], "a reload goes on with the changed sketch"
    assert_equal ["/view", link, true], seen["back"].values_at("path", "hash", "picture"), "the link that was given stays as it was"
    assert_equal [], seen["errors"]
  end

  def test_a_motion_shows_and_an_example_of_the_site_needs_no_ruby
    assert_equal [true, true, 1], seen["motion"].values_at("picture", "painted", "workers")
    assert_equal [true, true, 0], seen["example"].values_at("picture", "painted", "workers"), "drawn when the site was built"
  end

  def test_a_sketch_that_does_not_draw_says_why_under_its_code
    { "error" => "play.rb:1  no colord", "attack" => AsobiSite::UI[:en][:blocked], "crash" => AsobiSite::UI[:en][:view_crashed],
      "stuck" => format(AsobiSite::UI[:ja][:too_slow], AsobiSite::PLAY_TIMEOUT) }.each do |name, message|
      page = seen[name]
      assert_equal [true, false, message, 1], page.values_at("waiting", "picture", "error", "workers"), name
      assert_equal CODES[name.to_sym], page["code"], name
      assert page["remix"], "#{name}: Remix, to put it right"
    end
  end

  # "&set=" after the code: the sliders (s), the keys switched on (k) and the
  # pads clicked on (p), so far as the sketch has them.
  def test_a_link_shows_the_sketch_as_it_was_set_by_hand
    assert_equal({ "byHand" => true, "moved" => true }, seen["dial"], "the same picture as with the slider moved by hand")
    set = seen["set"]
    assert_equal({ "size" => 0.25, "wide" => 0 }, set["knobs"])
    assert_equal({ "s" => { "size" => 0.25 }, "k" => ["1"], "p" => [2] }, set["remix"], "what the sketch does not have is left out")
    assert_equal true, set["address"], "the link that was given stays as it was"
  end

  def test_remix_a_reload_and_share_keep_what_is_set_by_hand
    assert_equal({ "knobs" => { "size" => 0.732, "wide" => 0 }, "address" => { "s" => { "size" => 0.732 }, "k" => ["2"], "p" => [2] } },
                 seen["remixed"], "set as it was when Remix was pressed")
    sliders = { "size" => 0.732, "wide" => 1 }
    assert_equal({ "s" => sliders, "k" => ["2"], "p" => [2] }, seen["slid"], "a slider let go writes the address")
    assert_equal({ "s" => sliders, "p" => [2] }, seen["pressed"], "so does a key")
    kept = { "knobs" => sliders, "address" => { "s" => sliders, "p" => [1, 2] } }
    assert_equal [kept, kept], seen.values_at("kept", "reloaded"), "and a click, and a reload has them all"
    link = "#code=#{AsobiSite.encode_code(CODES[:board])}&set=#{AsobiSite.encode_code(JSON.generate(kept["address"]))}"
    assert_equal "#{seen["base"]}/view#{link}", seen["boardShared"]
    assert_equal({ "knobs" => { "size" => 0.5 }, "shared" => { "s" => { "size" => 0.5 } } }, seen["edited"], "an edit keeps the sliders it still has")
  end

  def test_another_link_in_the_same_tab_sets_the_sketch_as_it_says
    assert_equal({ "knobs" => { "size" => 0, "wide" => 0.125 }, "shared" => { "s" => { "wide" => 0.125 }, "k" => ["2"] } }, seen["another"])
    assert_equal "#{seen["base"]}/view#code=#{AsobiSite.encode_code(CODES[:board])}", seen["plain"], "nothing set: the link it always was"
  end

  def test_settings_that_make_no_sense_do_nothing
    assert_equal 7, seen["odd"].size
    seen["odd"].each { |name, page| assert_equal({ "knobs" => { "size" => 0, "wide" => 0 }, "remix" => nil }, page, name) }
  end

  def test_a_link_without_a_sketch_goes_to_the_playground
    assert_equal ["/playground", "/ja/playground"], seen.values_at("nothing", "unreadable")
  end
end
