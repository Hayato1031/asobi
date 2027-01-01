# frozen_string_literal: true

require_relative "test_helper"
require_relative "photo_files"
require "asobi/live"
require "digest"
require "json"
require "stringio"
require "timeout"

# A photo the browser cannot read leaves a hole in the picture, and a song it
# cannot play is silence. The player says which it is in its small note, once
# for each, and the rest goes on; where there are no buttons, and on a stage,
# it says nothing. On pretend pages (test/web/pending-check.js for photos,
# test/web/player-check.js for songs), and in headless Chrome with files that
# Ruby takes and Chrome does not.
class NoticeTest < Minitest::Test
  include PhotoFiles

  PLAYER = File.expand_path("../lib/asobi/web/player.js", __dir__)
  PHOTO = "A photo cannot be read."
  SONG = "The song cannot be played."
  JAPANESE = { PHOTO => "読めない写真があります。", SONG => "曲を再生できません。" }.freeze

  def setup
    super
    @renderer = Asobi::Reel.default_renderer
    Asobi::Reel.default_renderer = :canvas
  end

  def teardown
    @server&.stop
    Asobi::Reel.default_renderer = @renderer
  end

  def node
    found = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { File.join(_1, "node") }.find { File.executable?(_1) }
    found || skip("node is not installed")
  end

  def check(script, answer)
    out, err, status = capture3_utf8(node, File.expand_path("web/#{script}", __dir__), PLAYER)
    assert status.success?, err
    JSON.parse(out).fetch(answer)
  end

  def test_a_photo_that_cannot_be_read_is_said_once
    lost = check("pending-check.js", "lost")
    ids = ->(*numbers) { numbers.map { format("%012d", _1) } }
    nothing = { "said" => [], "lit" => false, "lost" => [] }

    once = lost["once"]
    assert_equal nothing, once["waiting"], "it may still come"
    first = { "said" => [PHOTO], "lit" => true, "lost" => ids.(11) }
    assert_equal [first, first], once.values_at("first", "again"), "the sketch saved again: no second time"
    assert_equal({ "said" => [PHOTO] * 2, "lit" => true, "lost" => ids.(11, 12) }, once["other"], "another file: again")
    assert_equal [once["other"], 2], once.values_at("back", "read"), "the first one, read and lost once more: it was said"
    refute once["error"], "this is not the error box"

    assert_equal nothing, lost["good"]
    assert_equal({ "said" => [PHOTO], "lit" => true, "lost" => ids.(15) }, lost["oneOfTwo"])
    assert_equal [nothing] * 3, lost["gone"], "a photo of a picture that has gone by"
    assert_equal [[PHOTO]] * 2, lost.values_at("stays", "error"), "one that a newer picture has as well; and under an error"

    lost["quiet"].each { |where, got| assert_equal [[], false, 1], [*got.values_at("said", "lit"), got["lost"].size], "#{where}: nothing to see, but the page can ask" }
    assert_equal %w[noControls stage knobs reel follower], lost["quiet"].keys
    assert_equal [JAPANESE[PHOTO]], lost["ja"]
    assert_equal ids.(11, 12, 11, 15).map { "asobi cannot read photo #{_1}" }, lost["warned"].first(4), "the console hears of each"
  end

  def test_a_song_that_cannot_be_played_is_said_once
    lost = check("player-check.js", "lostSong")
    warned = ->(*ids) { ids.map { "asobi cannot play song #{_1}" } }
    once = lost["once"]
    assert_equal({ "said" => [[]], "lost" => [[]], "warned" => [] }, once["waiting"], "it may still come")
    assert_equal({ "said" => [[SONG]], "lost" => [["aaaa"]], "warned" => warned.("aaaa") }, once["first"], "saved again, clicked again: no second time")
    assert_equal 1, once["asked"], "and it is not asked for again"
    assert_equal [[SONG]], once["back"]["said"], "taken out and put back: it was said"
    assert_equal({ "said" => [[SONG] * 2], "lost" => [%w[aaaa bbbb]], "warned" => warned.("aaaa", "aaaa", "bbbb") }, once["other"], "another file: again")

    assert_equal({ "said" => [[SONG], [], [JAPANESE[SONG]], []], "lost" => [["aaaa"]] * 4, "warned" => warned.("aaaa") }, lost["each"],
                 "each player of the song in its language; without buttons and on a stage nothing")
    assert_equal [[]], lost["gone"], "a song that no longer plays"
  end

  # Until 0.5.3 only the players there as it failed were told.
  def test_a_song_that_cannot_be_played_is_said_by_a_player_that_comes_later
    late = check("player-check.js", "lostSong")["late"]
    told = { "said" => [[SONG], [SONG], [], [JAPANESE[SONG]], [], []], "lost" => [["aaaa"]] * 5 << [], "warned" => ["asobi cannot play song aaaa"] }
    assert_equal told, late["first"], "as they come: without buttons and on a stage only the page can ask; not of another song"
    assert_equal told, late["again"], "clicked, saved again: no second time"
    assert_equal 1, late["asked"], "and it is not asked for again"
    assert_equal [SONG], late["destroyed"], "a player that is gone"
  end

  # Until 0.5.2 a song saved into a picture stopped with P stayed silent when it
  # went on, and P or R held down was pressed again and again (R saved a video each time).
  def test_a_song_changed_while_paused_plays_when_it_goes_on
    changed = check("player-check.js", "lostSong")["changed"]
    assert_equal [[1, 1], [1, 1], [2, 1]], changed.values_at("stopped", "saved", "on"), "[songs asked for, times the last was played]"
    assert_equal [true, true, true], changed["held"], "P held down: paused once"
  end

  # Until 0.5.2 a song stopped with P before it had come was taken for one that
  # cannot be played, and stayed silent.
  def test_a_song_stopped_as_it_comes_plays_when_it_goes_on
    stopped = check("player-check.js", "lostSong")["stopped"]
    assert_equal [1, 1, 2], stopped["plays"], "clicked, P, P: asked to play, stopped, and asked again"
    assert_equal({ "said" => [[]], "lost" => [[]], "warned" => [] }, stopped["still"], "nothing is wrong with it")
    assert_equal [2, [[SONG]]], stopped["after"], "one that cannot be played: said, and not asked again"
  end

  # A PNG as Ruby reads it (its size and its parts are right), with 5 bits a
  # colour, which no PNG has: Chrome does not take it. +n+ makes it another file.
  def no_png(n)
    "\x89PNG\r\n\x1A\n".b << png_chunk("IHDR", [40, 40, 5, 6, 0, 0, 0].pack("NNC5")) << png_chunk("IDAT", Zlib.deflate(n.chr * 7000)) << png_chunk("IEND")
  end

  NOTE = 'document.querySelector(".asobi-note")'

  # The live view, its stage window and a saved page, in headless Chrome
  # (test/web/send-check.mjs). Skipped without node or Chrome.
  def test_in_the_live_view_its_stage_and_a_saved_page
    files = { "one.png" => no_png(1), "two.png" => no_png(2), "good.png" => png(QUARTERS, each: 20), "song.mp3" => "no song at all" * 200 }
    ids = files.transform_values { Digest::SHA256.hexdigest(_1)[0, 12] }
    in_folder(files) do |dir|
      @server = Asobi::Live::Server.new(port: 0, osc_port: 0, out: StringIO.new)
      show = lambda do |code|
        File.write(File.join(dir, "a.rb"), "#{code}\n")
        reel = Asobi::Sketch.evaluate(File.join(dir, "a.rb"))
        assert_nil reel["error"]
        @server.push(reel)
      end
      show.("show circle(5)")
      open_page do |page|
        wait = ->(what) { Timeout.timeout(60) { sleep 0.05 until page.("eval", what) } }
        # What the note says, and whether it was to be seen until it went.
        page.("eval", <<~JS)
          window.__said = []; window.__seen = [];
          new MutationObserver((all) => all.forEach(({ type }) => {
            if (type === "childList") __said.push(#{NOTE}.textContent);
            else if (#{NOTE}.hidden) __seen.push(#{NOTE}.parentNode.classList.contains("asobi-on"));
          })).observe(#{NOTE}, { childList: true, attributes: true });
        JS
        photo, song = page.("eval", "document.documentElement.lang") == "ja" ? JAPANESE.values : [PHOTO, SONG] # (Chrome's language)

        show.('show image("one.png", 40) + image("good.png", 20)')
        wait.("__said.length > 0")
        wait.("__seen.length > 0")
        3.times { show.("show image(\"one.png\", 40) + circle(#{_1 + 1})") }
        show.('show image("two.png", 40)')
        wait.("__said.length > 1")
        assert_equal [photo, photo], page.("eval", "__said"), "each once, though saved four times"
        assert_equal [true], page.("eval", "__seen.slice(0, 1)"), "it is to be seen until it goes by itself"

        show.("play \"song.mp3\"\nshow circle(5)")
        wait.('!!document.querySelector(".asobi-listen.asobi-on")') # "click for sound"
        page.("click", 0.5, 0.5)
        wait.("__said.length > 2")
        assert_equal [photo, photo, song], page.("eval", "__said")
        warned = [["asobi cannot read photo", "one.png"], ["asobi cannot read photo", "two.png"], ["asobi cannot play song", "song.mp3"]]
        said = warned.map { |words, name| JSON.generate(["#{words} #{ids[name]}"]) }
        assert_equal said, page.("errors")
        refute page.("eval", '!!document.querySelector(".asobi-error.asobi-on")')

        # The stage window: the same hole, and no word of it but in the console.
        # (Open before the picture is shown: the live view would tell of it too.)
        show.("show circle(6)")
        page.("go", "#{@server.url}stage")
        wait.("!!#{NOTE}")
        show.('show image("one.png", 40)')
        Timeout.timeout(60) { sleep 0.05 until page.("errors").size > 3 }
        assert_equal [said[0], "", "none"], [page.("errors").last, *page.("eval", "[#{NOTE}.textContent, getComputedStyle(#{NOTE}.parentNode).display]")]

        # A saved page.
        saved = File.join(dir, "saved.html")
        Asobi.image(File.join(dir, "one.png"), 40).save(saved)
        page.("go", "file://#{saved}")
        wait.("!!#{NOTE} && #{NOTE}.textContent !== \"\"")
        assert_includes [PHOTO, JAPANESE[PHOTO]], page.("eval", "#{NOTE}.textContent")
      end
    end
  end

  # Runs send-check.mjs, which opens the live view; yields what asks it to do
  # something and gives its answer.
  def open_page
    tool = IO.popen([node, File.expand_path("web/send-check.mjs", __dir__), @server.url], "r+", encoding: "UTF-8")
    answer = -> { Timeout.timeout(120) { tool.gets } }
    unless answer.call
      tool.close
      skip "Chrome or this node cannot run the page" if $?.exitstatus == 2
      flunk "the page did not open"
    end
    yield ->(*what) { tool.puts(JSON.generate(what)) || JSON.parse(answer.call) }
  ensure
    tool&.close unless tool&.closed?
  end
end
