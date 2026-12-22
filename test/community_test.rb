# frozen_string_literal: true

require_relative "test_helper"
require "tmpdir"
require "fileutils"
require "json"
require "socket"
require "yaml"
require_relative "../site/community"

# "Made with asobi": a piece someone sent is code from a stranger. The build
# and these tests never run it; its picture is a data file
# (site/data/community/<id>.json) that the build checks as data from a
# stranger (site/build.rb, CommunityPictures), and only the maker
# (site/community.rb) runs a piece, inside macOS's sandbox.
class CommunityTest < Minitest::Test
  FIXTURES = File.expand_path("site/fixtures", __dir__)
  Pictures = AsobiSite::CommunityPictures
  Community = AsobiSite::Community

  # Honest pieces (the tests' own code): a still with a glow, a motion, a
  # SVG motion, a SVG motion with a part that reacts, a song.
  HONEST = {
    "glow" => "show star(radius: 20).colored(:gold).glowing, on: :black\n",
    "turn" => "show square(30).colored(:teal).spin(every: 3), on: :black\n",
    "svg_turn" => "show circle(10).colored(:crimson).spin(every: 2), renderer: :svg\n",
    "svg_click" => "show circle(10).spin(every: 2).when_clicked, renderer: :svg\n",
    "song" => <<~RUBY
      play "beat.wav"
      squares = (1..6).map { |i| square(i * 14).rotate(i * 4).outlined(:white, width: 0.6).spin(every: 1, ease: :snap).on_beat(:music) }
      show squares.reduce(:+), on: "#05030c"
    RUBY
  }.freeze

  def setup
    super
    ENV["ASOBI_LIVE"] = "0"
  end

  def node! = AsobiSite.node || skip("node is not installed (the build checks community pictures with it)")

  def sandbox!
    skip "#{Community::Sandbox::EXEC} is missing: the maker runs pieces only in macOS's sandbox" unless Community::Sandbox.new.available?
  end

  # A copy of the fixtures whose community pieces are +pieces+ ({ id => code });
  # yields the data folder and a scratch folder.
  def with_data(pieces = nil)
    Dir.mktmpdir do |dir|
      data = File.join(dir, "data")
      FileUtils.cp_r(FIXTURES, data)
      if pieces
        list = pieces.map { |id, code| { "id" => id, "title" => { "en" => id }, "author" => "Someone", "code" => code } }
        File.write(File.join(data, "community.yml"), YAML.dump(list))
      end
      yield data, dir
    end
  end

  def pieces(data) = AsobiSite::Content.new(data).community

  def build(data, dir) = AsobiSite::Builder.new(data:, out: File.join(dir, "out"), log: nil).build

  # What the maker would write for +code+, made here in this process (only
  # ever for the tests' own, honest code).
  def honest(id, code)
    seed = Asobi::Random.session_seed
    language = Asobi::Messages.instance_variable_get(:@language)
    answer = Dir.mktmpdir do |scratch|
      FileUtils.cp(AsobiSite::SONG, scratch)
      Dir.chdir(scratch) { AsobiSite::Piece.run(AsobiSite.display_code(code), name: "#{id}.rb") }
    end
    refute answer["error"], "#{id}: #{answer["error"]}"
    reel = answer["reel"]
    reel = reel.merge("song" => reel["song"].merge("src" => AsobiSite::SONG_SRC)) if reel["song"]
    JSON.parse(JSON.generate({ "format" => 1, "id" => id, "code_sha256" => Pictures.digest(code), "every" => answer["every"],
                               "first" => answer["first"], "reel" => reel }, max_nesting: false), max_nesting: false)
  ensure
    Asobi::Random.session_seed = seed
    Asobi::Messages.instance_variable_set(:@language, language)
  end

  def write(data, id, picture)
    FileUtils.mkdir_p(File.join(data, "community"))
    File.write(Pictures.path(data, id), picture.is_a?(String) ? picture : JSON.generate(picture, max_nesting: false))
  end

  def read_file(data, id) = JSON.parse(File.read(Pictures.path(data, id)), max_nesting: false)

  # The message of the build's check of community pictures.
  def refusal(data)
    error = assert_raises(AsobiSite::BuildError) { Pictures.read(data, pieces(data)) }
    error.message
  end

  # ---- the build never runs a piece -------------------------------------------------

  # Code that gets past Tripwire (the name of the method in a string) and
  # would write a marker file if it ran.
  def disguised(marker) = %([self, #{"File.write(#{marker.dump}, 'ran')".dump}].inject("instance_eval")\nshow circle(12).colored(:gold)\n)

  def test_a_disguised_piece_passes_the_tripwire_and_still_never_runs_in_the_build
    node!
    with_data do |data, dir|
      marker = File.join(dir, "ran")
      code = disguised(marker)
      assert_empty AsobiSite::Tripwire.check(code), "the tripwire is only a reading aid: this gets past it"
      File.write(File.join(data, "community.yml"),
                 YAML.dump([{ "id" => "sneaky", "title" => { "en" => "Sneaky" }, "author" => "Someone", "code" => code }]))
      # no picture: the build stops, says what to do, and ran nothing
      error = assert_raises(AsobiSite::BuildError) { build(data, dir) }
      assert_includes error.message, "community/sneaky.json: is missing; make it on a Mac with `rake community:make`"
      refute File.exist?(marker), "the build ran the piece"
      # a valid picture for it: the build shows it, and still ran nothing
      write(data, "sneaky", honest("sneaky", "show circle(12).colored(:gold)\n").merge("code_sha256" => Pictures.digest(code))
                              .tap { _1["reel"]["code"] = AsobiSite.display_code(code) })
      out = build(data, dir)
      refute File.exist?(marker), "the build ran the piece"
      page = File.read(File.join(out, "examples.html"), encoding: "UTF-8")
      assert_includes page, %(<article class="piece" id="sneaky")
      assert File.file?(File.join(out, "reels", "#{AsobiSite.code_key(AsobiSite.display_code(code))}.js"))
    end
  end

  def test_honest_pictures_of_every_kind_pass_and_show_what_their_reels_tell
    node!
    with_data(HONEST) do |data, _dir|
      HONEST.each_key { write(data, _1, honest(_1, HONEST[_1])) }
      results = Pictures.read(data, pieces(data))
      assert_equal HONEST.keys, results.keys
      refute results["glow"].moving?
      assert_in_delta 3.0, results["turn"].every
      assert results["svg_turn"].moving?
      assert results["svg_click"].reacts?, "a SVG reel's parts react"
      assert results["song"].reacts?, "a song reacts"
      assert_equal AsobiSite::SONG_SRC, results["song"].reel["song"]["src"]
      assert_equal read_file(data, "svg_click")["reel"]["frames"].first, results["svg_click"].first
    end
  end

  # ---- the build checks the picture as data from a stranger ----------------------------

  def with_star
    node!
    with_data do |data, dir|
      yield data, read_file(data, "tiny_star"), dir
    end
  end

  def test_a_first_picture_that_is_not_asobis_own_svg_is_refused
    { "a script" => "<script>alert(1)</script>",
      "an event handler" => %(<circle r="4" onload="alert(1)"/>),
      "an image from elsewhere" => %(<image href="https://evil.example/x.png" width="9" height="9"/>),
      "a foreignObject" => %(<foreignObject width="9" height="9"><div>hi</div></foreignObject>),
      "a style with url()" => %(<g style="fill:url(https://evil.example/)"><circle r="2"/></g>) }.each do |what, bad|
      with_star do |data, star|
        write(data, "tiny_star", star.merge("first" => star["first"] + bad))
        assert_includes refusal(data), "its first picture is not asobi's own SVG", what
      end
    end
  end

  def test_a_reel_the_checkers_refuse_is_refused
    with_star do |data, star|
      write(data, "tiny_star", star.merge("reel" => star["reel"].merge("extra" => 1)))
      assert_includes refusal(data), "the page's Canvas reel check refuses its reel (Canvas reel: an unknown field in the reel)"
    end
    with_star do |data, star|
      write(data, "tiny_star", star.merge("reel" => star["reel"].merge("colors" => [["red"]])))
      assert_includes refusal(data), "the page's Canvas reel check refuses its reel"
    end
    with_data("moves" => HONEST["svg_turn"]) do |data, _dir|
      node!
      picture = honest("moves", HONEST["svg_turn"])
      picture["reel"]["frames"][0] += "<script>alert(1)</script>"
      write(data, "moves", picture)
      assert_includes refusal(data), "the page's SVG reel check refuses its reel"
    end
    # a field the SVG check leaves out of its copy: the copy must be the whole reel
    with_data("moves" => HONEST["svg_turn"]) do |data, _dir|
      write(data, "moves", honest("moves", HONEST["svg_turn"]).tap { _1["reel"]["extra"] = "<b>" })
      assert_includes refusal(data), "its reel has something the page's checker leaves out"
    end
  end

  def test_a_stale_wrong_or_missing_file_is_refused_and_says_what_to_do
    with_star do |data, star|
      write(data, "tiny_star", star.merge("code_sha256" => "0" * 64))
      message = refusal(data)
      assert_includes message, "tiny_star.json: was made for other code"
      assert_includes message, "run `rake community:make` again"
    end
    with_star do |data, star|
      write(data, "tiny_star", star.merge("id" => "other"))
      assert_includes refusal(data), %(is the file of "other", not of "tiny_star")
    end
    with_star do |data, star|
      write(data, "tiny_star", star.merge("reel" => star["reel"].merge("code" => "show circle\n")))
      assert_includes refusal(data), "reel's code is not the piece's code"
    end
    with_star do |data, star|
      write(data, "tiny_star", star.merge("reel" => star["reel"].merge("error" => "boom")))
      assert_includes refusal(data), "reel is an error reel"
    end
    with_star do |data, _star|
      File.delete(Pictures.path(data, "tiny_star"))
      message = refusal(data)
      assert_includes message, "tiny_star.json: is missing; make it on a Mac with `rake community:make`"
    end
  end

  def test_an_oversized_file_or_one_that_is_not_plain_json_is_refused
    with_star do |data, star|
      write(data, "tiny_star", JSON.generate(star) + (" " * Pictures::FILE_LIMIT))
      assert_includes refusal(data), "more than #{Pictures::FILE_LIMIT}"
    end
    with_star do |data, _star|
      write(data, "tiny_star", "#{"[" * (Pictures::NESTING + 10)}#{"]" * (Pictures::NESTING + 10)}")
      assert_includes refusal(data), "is not JSON"
    end
    with_star do |data, _star|
      write(data, "tiny_star", %({"json_class": "Object", "format": 1}))
      assert_includes refusal(data), "has unknown key(s)"
    end
    with_star do |data, _star|
      write(data, "tiny_star", "{\"format\": 1, \xff}".b)
      assert_includes refusal(data), "is not UTF-8"
    end
  end

  def test_another_song_is_refused
    with_star do |data, star|
      song = { "id" => "0123456789ab", "src" => "assets/other.wav" }
      write(data, "tiny_star", star.merge("reel" => star["reel"].merge("song" => song)))
      assert_includes refusal(data), "plays a song other than the site's own (beat.wav)"
    end
    with_star do |data, star|
      song = { "id" => AsobiSite.song_id, "src" => "https://evil.example/beat.wav" }
      write(data, "tiny_star", star.merge("reel" => star["reel"].merge("song" => song)))
      assert_includes refusal(data), "plays a song other than the site's own (beat.wav)"
    end
  end

  def test_wrong_types_and_unknown_keys_are_refused
    { { "every" => "5" } => "every should be null or a number of seconds",
      { "every" => -1 } => "every should be null or a number of seconds",
      { "every" => 1e9 } => "every should be null or a number of seconds",
      { "first" => 5 } => "first should be the SVG of its picture at 0 s",
      { "first" => "x" * (Pictures::FIRST_LIMIT + 1) } => "more than #{Pictures::FIRST_LIMIT}",
      { "format" => "1" } => "has format",
      { "format" => 2 } => "has format",
      { "code_sha256" => 7 } => "code_sha256 should be 64 hex digits",
      { "reel" => [] } => "reel should be a JSON object",
      { "note" => "hi" } => %(has unknown key(s) "note") }.each do |change, message|
      with_star do |data, star|
        write(data, "tiny_star", star.merge(change))
        assert_includes refusal(data), message, change.keys.first
      end
    end
    with_star do |data, star|
      write(data, "tiny_star", star.except("every"))
      assert_includes refusal(data), "has no every"
    end
    with_data("moves" => HONEST["svg_turn"]) do |data, _dir|
      write(data, "moves", honest("moves", HONEST["svg_turn"]).merge("first" => "<circle r=\"1\"/>"))
      assert_includes refusal(data), "every and first should be null for a SVG reel"
    end
  end

  def test_a_reel_over_the_budget_is_refused
    with_star do |data, star|
      reel = star["reel"].merge("shapes" => star["reel"]["shapes"] + Array.new(100_000) { [0, 1, 0, 0, 0, 1, 1, 1, 1] })
      write(data, "tiny_star", star.merge("reel" => reel))
      assert_includes refusal(data), "more than the #{AsobiSite::REEL_BUDGET / 1000} kB one picture may add to a page"
    end
  end

  def test_without_node_a_build_with_pieces_stops_and_says_so_and_one_without_needs_nothing
    with_data do |data, dir|
      path = ENV["PATH"]
      ENV["PATH"] = dir # no node here
      error = assert_raises(AsobiSite::BuildError) { Pictures.read(data, pieces(data)) }
      assert_includes error.message, "1 community piece(s) need node to check their pictures"
      assert_includes error.message, "Install Node.js"
      File.write(File.join(data, "community.yml"), "[]\n")
      assert build(data, dir)
    ensure
      ENV["PATH"] = path
    end
  end

  # ---- the maker: a piece runs only in macOS's sandbox ---------------------------------

  def test_the_maker_makes_what_the_builder_would_have_made
    sandbox!
    node!
    codes = HONEST.reject { _1 == "glow" } # glow is the fixtures' tiny_star in all but its comment
    with_data(codes) do |data, dir|
      made = Community::Maker.new(data:, log: nil).make
      assert_equal codes.keys, made
      # the same code as the site's own examples, built in this process
      examples = File.join(data, "examples.yml")
      list = YAML.safe_load_file(examples) + codes.map { |id, code| { "id" => "ex_#{id}", "title" => { "en" => id, "ja" => id }, "code" => code } }
      File.write(examples, YAML.dump(list))
      File.write(File.join(data, "community.yml"), "[]\n")
      builder = AsobiSite::Builder.new(data:, out: File.join(dir, "out"), log: nil)
      builder.build
      codes.each do |id, code|
        result = builder.result_for(AsobiSite.display_code(code))
        file = read_file(data, id)
        assert_equal JSON.parse(JSON.generate(result.reel, max_nesting: false), max_nesting: false), file["reel"], "#{id}: the reel"
        if result.reel["asobi"] == "canvas"
          assert_equal result.first, file["first"], "#{id}: the first picture"
          result.every ? assert_equal(result.every, file["every"], "#{id}: the loop") : assert_nil(file["every"], "#{id}: still")
        else
          assert_nil file["first"]
        end
      end
      # and up to date: nothing more to make
      assert_empty Community::Maker.new(data:, log: nil).make
    end
  end

  def test_the_sandbox_keeps_a_hostile_piece_in_and_stops_it_from_outside
    sandbox!
    node!
    Dir.mktmpdir do |outside|
      outside = File.realpath(outside)
      secret = "canary-#{rand(1 << 64)}"
      canary = File.join(outside, "canary.txt")
      File.write(canary, secret)
      marker = File.join(outside, "ran")
      written = File.join(outside, "written")
      server = TCPServer.new("127.0.0.1", 0)
      # each gets past Tripwire; each draws what it got
      try = ->(ruby) { %(got = [self, #{"begin; #{ruby}; rescue Exception => e; e.class.name; end".dump}].inject("instance_eval")\nshow text(got.to_s[0, 40]), on: :white\n) }
      hostile = {
        "command" => try.("system(#{"touch #{marker}".dump}).inspect + `touch #{marker}`.to_s"),
        "canary" => try.("File.read(#{canary.dump})"),
        "write" => try.("File.write(#{written.dump}, 'x').to_s"),
        "socket" => try.("require 'socket'; TCPSocket.new('127.0.0.1', #{server.addr[1]}); 'connected'"),
        "loop_ensure" => "begin; loop { }; ensure; loop { }; end\nshow circle\n",
        "loop_retry" => "begin; loop { }; rescue Exception; retry; end\nshow circle\n"
      }
      hostile.each { |id, code| assert_empty AsobiSite::Tripwire.check(code), id }
      with_data(hostile) do |data, _dir|
        sandbox = Recording.new
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        error = assert_raises(AsobiSite::BuildError) { Community::Maker.new(data:, sandbox:, limit: 3, log: nil).make }
        took = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
        # both loops that swallow an in-process limit are killed from outside
        assert_includes error.message, "community.yml, loop_ensure: took longer than 3 seconds, so it was stopped"
        assert_includes error.message, "community.yml, loop_retry: took longer than 3 seconds, so it was stopped"
        assert_operator took, :<, 60, "the limit is counted from outside"
        sandbox.pids.each do |pid|
          assert_raises(Errno::ESRCH, "nothing of a piece is left running") { Process.kill(0, -pid) }
        end
        refute File.exist?(marker), "a command ran"
        refute File.exist?(written), "a file was written outside"
        assert_equal ["canary.txt"], Dir.children(outside)
        assert_raises(IO::WaitReadable, "a socket reached outside") { server.accept_nonblock }
        %w[command canary write socket].each do |id|
          file = File.read(Pictures.path(data, id))
          refute_includes file, secret, id
          refute_includes read_file(data, id)["first"], "connected", id
        end
        assert_includes File.read(Pictures.path(data, "canary")), "Errno::EPERM"
      end
    ensure
      server&.close
    end
  end

  def test_the_maker_refuses_when_the_sandbox_lets_something_through_or_is_missing
    sandbox!
    { Leaky => "it could read a file outside", Talkative => "it could open a TCP socket",
      Broken => "the probe did not finish" }.each do |kind, problem|
      error = assert_raises(Community::Refused) { kind.new.self_test }
      assert_includes error.message, "the sandbox self-test failed, so no piece runs", kind.name
      assert_includes error.message, problem, kind.name
    end
    error = assert_raises(Community::Refused) { Missing.new.self_test }
    assert_includes error.message, "sandbox-exec is missing"
    # and no piece runs without it
    with_data do |data, dir|
      marker = File.join(dir, "ran")
      File.write(File.join(data, "community.yml"),
                 YAML.dump([{ "id" => "sneaky", "title" => { "en" => "x" }, "author" => "x", "code" => disguised(marker) }]))
      [Missing, Leaky].each do |kind|
        assert_raises(Community::Refused) { Community::Maker.new(data:, sandbox: kind.new, log: nil).make }
      end
      refute File.exist?(marker)
    end
  end

  def test_the_maker_runs_nowhere_but_in_the_sandbox
    error = assert_raises(Community::Refused) { Missing.new.run(Dir.tmpdir, %w[run code.rb x.rb], limit: 1) }
    assert_includes error.message, "works on a Mac only"
  end

  # A sandbox that remembers the process groups it started.
  class Recording < AsobiSite::Community::Sandbox
    attr_reader :pids

    def spawned(pid) = (@pids ||= []) << pid
  end

  # Sandboxes that are wrong on purpose, for the self-test to catch.
  class Leaky < AsobiSite::Community::Sandbox
    def profile(scratch) = super + %{(allow file-read* (subpath "/private") (subpath "/var") (subpath "/Users"))\n}
  end

  class Talkative < AsobiSite::Community::Sandbox
    def profile(scratch) = super + "(allow network*)\n"
  end

  class Broken < AsobiSite::Community::Sandbox
    def profile(_scratch) = "(version 1)\n(deny default\n"
  end

  class Missing < AsobiSite::Community::Sandbox
    def available? = false
  end

  # ---- what someone else wrote in community.yml -----------------------------------------

  # The data's mistakes, from a copy whose community.yml is +yaml+.
  def data_mistakes(yaml)
    with_data do |data, _dir|
      File.write(File.join(data, "community.yml"), yaml)
      error = assert_raises(AsobiSite::BuildError) { AsobiSite::Content.new(data) }
      return error.message
    end
  end

  def entry(**changes)
    { "id" => "piece", "title" => { "en" => "Piece" }, "author" => "Someone", "code" => "show circle\n" }
      .merge(changes.transform_keys(&:to_s))
  end

  def test_yaml_aliases_are_refused
    yaml = "- &a\n  id: one\n  title: { en: One }\n  author: Someone\n  code: |\n    show circle\n- *a\n"
    assert_includes data_mistakes(yaml), "not valid YAML"
    bomb = "a: &a [x, x, x, x, x, x, x, x, x]\nb: &b [*a, *a, *a, *a, *a, *a, *a, *a, *a]\nc: [*b, *b, *b, *b, *b, *b, *b, *b, *b]\n"
    assert_includes data_mistakes(bomb), "not valid YAML"
  end

  def test_an_entry_that_is_not_a_map_is_named_without_being_written_out
    message = data_mistakes(YAML.dump(["x" * 10_000, [["a"] * 10_000]]))
    assert_includes message, %(entry 1: should be a map of keys, got "#{"x" * 60}"...)
    assert_includes message, "entry 2: should be a map of keys, got a list"
    assert_operator message.size, :<, 1000
  end

  def test_an_author_url_must_be_a_plain_https_address
    ["https://github.com:login@evil.example/x", "https://user@evil.example/", "http://example.com/", "javascript:alert(1)",
     "https://", "https:///path", "https://exa mple.com/", "https://example.com/\u00A0x", "https://example.com/\u3000",
     "https://éxample.com/", "https://example.com/#{"a" * 200}", "ftp://example.com/", 42].each do |url|
      refute AsobiSite.https_url?(url), url.inspect
      assert_includes data_mistakes(YAML.dump([entry(author_url: url)])), "author_url: should be an https:// address", url.inspect
    end
    %w[https://github.com/someone https://example.com/a?b=c#d https://xn--n8j.example/ HTTPS://EXAMPLE.COM].each do |url|
      assert AsobiSite.https_url?(url), url
    end
  end

  def test_texts_hold_no_invisible_characters_and_have_a_length
    {
      { author: "Some\u202Eone" } => "piece), author: has characters that do not show (U+202E)",
      { author: "Some\u200Bone" } => "author: has characters that do not show (U+200B)",
      { author: "line\nbreak" } => "author: has characters that do not show (U+000A)",
      { title: { "en" => "Title\u2066" } } => "title, en: has characters that do not show (U+2066)",
      { text: { "ja" => "ことば\u0007" } } => "text, ja: has characters that do not show (U+0007)",
      { code: "x = \"\u202E\"\nshow circle\n" } => "code: has characters that do not show (U+202E)",
      { author: "a" * 61 } => "author: is 61 characters long, more than 60",
      { title: { "en" => "t" * 81 } } => "title, en: is 81 characters long, more than 80",
      { text: { "en" => "t" * 501 } } => "text, en: is 501 characters long, more than 500",
      { title: { "en" => "x", "fr" => "y" } } => %(title: has only "en" and "ja", not "fr"),
      { license: "MIT", script: "x" } => %(unknown key(s) "license", "script")
    }.each do |changes, message|
      assert_includes data_mistakes(YAML.dump([entry(**changes)])), message, changes.inspect
    end
    # a text may have line breaks, code line breaks and tabs
    with_data do |data, _dir|
      File.write(File.join(data, "community.yml"),
                 YAML.dump([entry(text: { "en" => "two\nlines" }, code: "x = 1\n\tshow circle\n")]))
      assert_equal "piece", AsobiSite::Content.new(data).community.first["id"]
    end
  end

  def test_the_markdown_copies_escape_what_someone_else_wrote
    node!
    with_data do |data, dir|
      edit = File.read(File.join(data, "community.yml"), encoding: "UTF-8")
      edit = edit.sub('title: { en: "A small star", ja: "小さな星" }',
                      'title: { en: "Star](https://evil.example) <img src=x> # **bold**", ja: "星" }')
                 .sub('author: "Test Person & <Co>"', 'author: "Eve](https://evil.example) `x`"')
                 .sub("https://example.com/test-person", "https://example.com/a)b(c")
                 .sub('text: { en: "Sent by someone else.",', %(text: { en: "Line one\\n# Heading\\n---\\n```\\n<script>x</script> [l](javascript:x)",))
                 .sub("  code: |\n", "  code: |\n    # a ```` fence ``` inside\n")
      File.write(File.join(data, "community.yml"), edit)
      # its code changed: its picture is made again, here from the honest code
      write(data, "tiny_star", honest("tiny_star", AsobiSite::Content.new(data).community.first["code"]))
      out = build(data, dir)
      [File.read(File.join(out, "examples.md"), encoding: "UTF-8"), File.read(File.join(out, "llms-full.txt"), encoding: "UTF-8")].each do |md|
        section = md[/^## Made with asobi\n.*/m]
        assert_includes section, "### Star\\]\\(https\\://evil\\.example\\) \\<img src=x\\> \\# \\*\\*bold\\*\\*\n"
        assert_includes section, "by [Eve\\]\\(https\\://evil\\.example\\) \\`x\\`](https://example.com/a%29b%28c)\n"
        assert_includes section, "Line one \\# Heading \\-\\-\\- \\`\\`\\` \\<script\\>x\\</script\\> \\[l\\]\\(javascript\\:x\\)\n"
        refute_match(/^#+ Heading|^---$|(?<!\\)<(?:script|img)/, section)
        # the code's fence is longer than any run of backticks in it, and closes after it
        assert_includes section, "`````ruby\nrequire \"asobi\"\n\n# a ```` fence ``` inside\n"
        assert_match(/show star\(radius: 20\)[^\n]*\n`````\n/, section)
      end
    end
  end

  def test_the_version_and_example_ids_are_plain_or_the_build_stops
    original = Asobi::VERSION
    ["1.0.0\"><script>alert(1)</script>", "1.0.0 */ alert(1) /*", "1.0\n0", ""].each do |bad|
      Asobi.send(:remove_const, :VERSION)
      Asobi.const_set(:VERSION, bad)
      error = assert_raises(AsobiSite::BuildError) { AsobiSite.version }
      assert_includes error.message, "not a plain version like 1.2.3"
    ensure
      Asobi.send(:remove_const, :VERSION)
      Asobi.const_set(:VERSION, original)
    end
    assert_equal original, AsobiSite.version
    # and the pages write it escaped (the foot of every page has it)
    templates = Dir.glob(File.expand_path("../site/templates/*.erb", __dir__)).to_h { [File.basename(_1), File.read(_1, encoding: "UTF-8")] }
    assert_includes templates.fetch("layout.html.erb"), "<%= h(Asobi::VERSION) %>"
    templates.each { |name, template| refute_match(/(?<!h\()Asobi::VERSION/, template, name) }
    with_data do |data, _dir|
      path = File.join(data, "examples.yml")
      File.write(path, File.read(path).sub("- id: flower", %(- id: 'flower"><b>x')))
      error = assert_raises(AsobiSite::BuildError) { AsobiSite::Content.new(data) }
      assert_includes error.message, "id should be lowercase letters, digits and underscores"
    end
  end

  # ---- community:read ---------------------------------------------------------------

  def test_read_takes_only_base64url_after_the_code_mark
    link = "https://asobi.myura.me/playground#code=#{AsobiSite.encode_code(%(require "asobi"\n\nshow circle\n))}"
    report = Community::Reader.report("#{link}\n")
    assert_includes report, "   1 | show circle"
    assert_includes report, "Tripwire finds nothing. That is not the same as safe"
    # A link from Share says after the code how the sketch was set by hand: only the code is read.
    assert_equal report, Community::Reader.report("#{link.sub("playground", "view")}&set=#{AsobiSite.encode_code(%({"s":{"size":0.5}}))}\n")
    ["https://asobi.myura.me/playground#code='; touch /tmp/x; '", "#code=abc$(id)", "#code=", "abc def",
     "#code=abc&set=$(id)", "#code=abc$(id)&set=abc", "#code=&set=abc", "#code=abc&other=abc", "#code=abc&set=abc&set=abc"].each do |pasted|
      error = assert_raises(AsobiSite::BuildError, pasted) { Community::Reader.report(pasted) }
      assert_includes error.message, "only letters, digits, \"-\" and \"_\" (base64url)"
    end
  end

  def test_read_shows_what_does_not_show_and_what_the_tripwire_finds
    code = "label = \"safe\u202E\u2066\" # \u200Bhidden\nsystem(\"ls\") # \u00A0\nshow text(label)\n"
    report = Community::Reader.report(AsobiSite.encode_code(code))
    assert_includes report, "⟦U+202E⟧"
    assert_includes report, "⟦U+2066⟧"
    assert_includes report, "⟦U+200B⟧"
    assert_includes report, "⟦U+00A0⟧"
    assert_includes report, "Invisible characters, shown above as ⟦U+XXXX⟧: U+202E, U+2066, U+200B, U+00A0"
    assert_includes report, "line 2: system (it runs a program or opens a file)"
    refute_match(/[\u202E\u2066\u200B]/, report)
  end

  def test_the_rake_task_reads_from_stdin_so_no_shell_sees_the_link
    rakefile = File.read(File.expand_path("../Rakefile", __dir__))
    task = rakefile[/task :read do.*?\n  end/m]
    assert task, "community:read"
    refute_match(/ENV|ARGV|sh /, task, "the link comes in on stdin, never through the shell")
    assert_includes File.read(File.expand_path("../site/data/community.yml", __dir__)), "rake community:read"
    refute_includes File.read(File.expand_path("../site/data/community.yml", __dir__)), "decode_code(ARGV[0])"
  end
end
