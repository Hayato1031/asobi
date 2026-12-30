# frozen_string_literal: true

require_relative "test_helper"
require "tmpdir"
require "json"
require "stringio"
require "digest"
require "open3"
require "rbconfig"

class SketchTest < Minitest::Test
  def setup
    super
    ENV["ASOBI_LIVE"] = "0"
    Asobi::Sketch.forget
    @dir = Dir.mktmpdir
  end

  def teardown
    Asobi::Sketch.forget
    FileUtils.remove_entry(@dir)
  end

  def sketch(source, name: "sketch.rb")
    path = File.join(@dir, name)
    File.write(path, source, encoding: "UTF-8")
    path
  end

  def quietly
    old = $stderr
    $stderr = StringIO.new
    yield
    $stderr.string
  ensure
    $stderr = old
  end

  def test_show_returns_the_picture_and_remembers_the_last
    first = Asobi.circle(radius: 3)
    second = Asobi.rect
    assert_same first, show(first)
    show second, on: :black, paper: [100, 100]
    shown = Asobi::Sketch.shown
    assert_same second, shown.thing
    assert_equal :black, shown.on
    assert_equal [100, 100], shown.paper
  end

  def test_asobi_show_works_too
    Asobi.show(Asobi.circle)
    assert_equal Asobi.circle, Asobi::Sketch.shown.thing
  end

  def test_show_complains_at_once_about_things_that_are_not_pictures
    assert_raises(TypeError) { show Object.new }
    assert_raises(ArgumentError) { show Asobi.circle, on: :nocolour }
    assert_raises(ArgumentError) { show Asobi.circle, paper: 5 }
  end

  # A list, a Hash or your own object with something in motion in it is the
  # motion that its to_art answers. (It was an error: only to_art took it.)
  # (The frames are made after the sketch has run, so no line of it is in
  # the way there: the block says where it is.)
  def test_a_block_moved_from_outside_is_told_at_its_line
    code = "n = 0\nball = circle(3).animate(2) do |c, t|\n  n += 1\n  c.move(right: n)\nend\n\nshow ball.beside(square(4))\n"
    [true, false].each do |preview|
      error = Asobi::Sketch.run(code, name: "ball.rb", preview:)["error"]
      assert error.start_with?("ball.rb:2  The block of animate moves its picture with n,"), error
    end
  end

  # It is an error every time it is asked for, not only the first.
  def test_a_block_moved_from_outside_is_told_again
    n = 0
    ball = circle(3).animate(2) { |c, _| n += 1; c.move(right: n) }
    3.times { assert_raises(ArgumentError) { ball.at(0) } }
    assert_raises(ArgumentError) { Asobi::Reel.of(ball, renderer: :canvas) }
  end

  def test_show_takes_a_list_with_pictures_in_motion
    lists = ["[circle(2), circle(5).pulse]", "[[circle(2)], [circle(5).pulse]]", "{ a: circle(2).pulse }", "[circle(2).pulse, circle(5).spin]",
             "[circle(2), circle(5)]", "[1, 2]"]
    lists.product(["", ", renderer: :svg"]) do |list, more|
      reel = Asobi::Sketch.run("show(#{list}#{more})")
      assert_nil reel["error"], list + more
      assert_equal more.empty?, reel["asobi"] == "canvas"
      assert_equal Asobi::Sketch.run("show(#{list}.to_art#{more})").except("code"), reel.except("code"), list + more
    end
    own = Asobi::Sketch.run("class Planet\n  def to_art = circle(5).pulse\nend\nshow Planet.new")
    assert_equal Asobi::Reel.of(Asobi.circle(5).pulse).except("code"), own.except("code")
  end

  def test_show_answers_the_list_it_was_given
    list = [Asobi.circle(2), Asobi.circle(5).pulse]
    assert_same list, show(list)
    assert_kind_of Asobi::Motion, Asobi::Sketch.shown.thing
    still = [Asobi.circle(2)]
    show still
    assert_same still, Asobi::Sketch.shown.thing, "what is put in it later still shows"
  end

  # The first look and the whole reel are of one motion: its block is not run twice.
  def test_a_list_with_a_block_in_it_is_previewed_then_finished
    source = "show [circle(2), circle(3).animate(1) { |c, t| $asobi_calls += 1; c.move(up: t * 9) }]"
    $asobi_calls = 0
    first = Asobi::Sketch.run(source, preview: true)
    assert_equal true, first["pending"]
    whole = Asobi::Sketch.finish
    refute whole.key?("pending")
    assert_equal 60, $asobi_calls
    assert_equal Asobi::Sketch.run(source).except("code"), whole.except("code")
  end

  def test_evaluate_a_good_sketch
    path = sketch(<<~RUBY)
      require "asobi"
      show circle(radius: 4), on: :black
    RUBY
    reel = with_renderer(:svg) { Asobi::Sketch.evaluate(path) }
    assert_nil reel["error"]
    assert_equal ['<circle r="4"/>'], reel["frames"]
    assert_equal "black", reel["background"]
    assert_includes reel["code"], "show circle"
  end

  def test_evaluate_with_a_typo_names_file_and_line
    path = sketch("require \"asobi\"\n\nflower = circle\nshow flowr\n")
    reel = Asobi::Sketch.evaluate(path)
    assert_match(/\Asketch\.rb:4 /, reel["error"])
    assert_includes reel["error"], "flowr"
    assert_includes reel["code"], "flower"
  end

  def test_error_from_inside_a_word_still_points_at_the_sketch_line
    path = sketch("show circle\nshow circle.colored(:nocolour)\n")
    reel = Asobi::Sketch.evaluate(path)
    assert_match(/\Asketch\.rb:2 /, reel["error"])
    assert_includes reel["error"], "nocolour"
  end

  def test_error_message_follows_the_language
    path = sketch("show circle.colored(:nocolour)\n")
    in_language(:ja) do
      assert_includes Asobi::Sketch.evaluate(path)["error"], "知らない色"
    end
  end

  def test_syntax_error_becomes_an_error_reel
    path = sketch("show circle\nx = [1, 2\n")
    reel = Asobi::Sketch.evaluate(path)
    assert_kind_of String, reel["error"]
    assert_includes reel["error"], "sketch.rb"
    assert_match(/\d/, reel["error"])
    refute_includes reel["error"], @dir
  end

  def test_sketch_that_never_shows_teaches_show
    path = sketch("x = circle\n")
    reel = Asobi::Sketch.evaluate(path)
    assert_includes reel["error"], "show circle"
    in_language(:ja) { assert_includes Asobi::Sketch.evaluate(path)["error"], "show circle" }
  end

  def test_missing_file_is_an_error_reel
    reel = Asobi::Sketch.evaluate(File.join(@dir, "nope.rb"))
    assert_includes reel["error"], "nope.rb"
  end

  def test_class_with_to_art_in_a_sketch
    path = sketch(<<~RUBY)
      class Eye
        def to_art = circle(radius: 6).on(circle(radius: 9))
      end
      show Eye.new
    RUBY
    reel = with_renderer(:svg) { Asobi::Sketch.evaluate(path) }
    assert_nil reel["error"], reel["error"].to_s
    assert_equal 1, reel["frames"].size
    refute Object.const_defined?(:Eye), "the sketch's class must not leak"
  end

  def test_methods_and_constants_do_not_leak_or_warn
    path = sketch(<<~RUBY)
      SIZE = 5
      def dot = circle(radius: SIZE)
      show dot
    RUBY
    warnings = quietly do
      3.times { assert_nil Asobi::Sketch.evaluate(path)["error"] }
    end
    assert_equal "", warnings
    refute Object.const_defined?(:SIZE)
    refute Object.new.respond_to?(:dot, true)
  end

  def test_japanese_in_strings_and_comments
    path = sketch(<<~RUBY)
      # 日本語のコメント
      name = "あそび"
      show text(name)
    RUBY
    reel = Asobi::Sketch.evaluate(path)
    assert_nil reel["error"], reel["error"].to_s
    assert_includes reel["code"], "日本語のコメント"
    assert_equal Encoding::UTF_8, reel["code"].encoding
    assert_includes JSON.generate(reel), "あそび"
  end

  def test_japanese_works_even_when_the_locale_is_not_utf8
    path = sketch("# あ\nshow circle\n")
    external = Encoding.default_external
    begin
      verbose, $VERBOSE = $VERBOSE, nil
      Encoding.default_external = Encoding::US_ASCII
      assert_includes Asobi::Sketch.evaluate(path)["code"], "あ"
    ensure
      Encoding.default_external = external
      $VERBOSE = verbose
    end
  end

  def test_evaluating_twice_gives_the_same_scatter
    path = sketch("show (circle(radius: 2) * 12).scattered(over: 200)\n")
    a = Asobi::Sketch.evaluate(path)
    b = Asobi::Sketch.evaluate(path)
    assert_nil a["error"], a["error"].to_s
    assert_equal a, b
  end

  def test_sketch_that_calls_exit_still_shows
    path = sketch("show circle\nexit\n")
    assert_nil Asobi::Sketch.evaluate(path)["error"]
  end

  # Each of these ended the live view, and saving again changed nothing.
  def test_whatever_a_sketch_raises_comes_back_as_an_error
    tell = ->(source) { Asobi::Sketch.evaluate(sketch(source))["error"] }
    assert_equal "sketch.rb:2  tree calls itself and never stops. To draw something inside itself, like a tree, " \
                 "count down and stop at 0, like return line(20) if n == 0", tell["def tree(n)\n  [line(10), tree(n - 1)].to_art\nend\nshow tree(5)\n"]
    assert_match(/\Asketch.rb:2  grow calls itself/, tell["show circle.animate { |c, t|\n  def grow(n) = grow(n)\n  grow(t) }\n"])
    assert_match(/\Asketch.rb:1  This line calls itself/, tell["f = -> { f.() }\nf.()\n"])
    assert_equal "sketch.rb:1  not here", tell["raise SecurityError, 'not here'\n"]
    assert_equal "sketch.rb:1  not here", tell["raise Exception, 'not here'\n"]
    assert_equal "sketch.rb:2  exit stops everything, so the picture could not be finished. To leave a block early, " \
                 "use next with a picture, like next circle if t > 0.5",
                 tell["show circle.animate { |c, t|\n  exit }\n"]
    in_language(:ja) do
      assert_match(/\Asketch.rb:1  a が自分自身を呼び続けて/, tell["def a = a()\na\n"])
      assert_match(/\Asketch.rb:1  この行 が自分自身を/, tell["f = -> { f.() }\nf.()\n"])
      assert_match(/next に絵を/, tell["show circle.animate { |c, t| exit }\n"])
    end
    assert_raises(Interrupt) { tell["raise Interrupt\n"] }
  end

  # (a name read from a file of another program)
  def test_an_error_in_another_encoding_can_be_read
    tell = ->(source) { Asobi::Sketch.evaluate(sketch(source))["error"] }
    File.binwrite(File.join(@dir, "name.txt"), "\x89\xD4".b)
    assert_equal "sketch.rb:1  no \uFFFD\uFFFD", tell["raise \"no \#{File.read(\"\#{__dir__}/name.txt\", encoding: 'UTF-8')}\""]
    assert_equal "sketch.rb:1  花", tell["raise '花'.encode('Shift_JIS')"]
    assert_equal "sketch.rb:1  花", tell["raise '花'.b"]
  end

  # It was "sketch.rb:3  asobi has no circl": there is no circl on that line.
  def test_a_mistake_in_a_file_of_the_sketch_names_that_file
    require "asobi/live"
    { "def speck(n)\n  circl(n)\nend\n" => "parts.rb:2  asobi has no circl (did you mean circle?). Write it like circle(20)",
      "def speck(n) = circle(\"10\")\n" => "parts.rb:1  circle needs a number for radius, like circle(radius: 10). You gave \"10\".",
      "def speck(n)\n  circle(n）\nend\n" => /\Aparts\.rb:\d  circle\(n） has full-width/,
      "def speck(n)\n  circle(n\nend\n" => /\Aparts\.rb:\d+: / }.each do |parts, want|
      File.write(File.join(@dir, "parts.rb"), parts)
      said = Asobi::Sketch.evaluate(sketch("require_relative \"parts\"\n\nshow speck(3)\n"))["error"]
      assert_operator want, :===, said, said
      refute_includes said, @dir
      Asobi::Live.unload(Asobi::Live.local_requires(File.join(@dir, "sketch.rb")))
    end
  end

  # The other way round: the mistake is in the sketch, in a block that a
  # method of the other file calls. (It was "parts.rb:2", its yield.)
  def test_a_mistake_in_a_block_for_another_file_names_the_sketch
    require "asobi/live"
    File.write(File.join(@dir, "parts.rb"), "def build\n  yield\nend\n")
    path = sketch("require_relative \"parts\"\n\nbuild { show circl }\n")
    assert_match(/\Asketch\.rb:3  asobi has no circl /, Asobi::Sketch.evaluate(path)["error"])
  ensure
    Asobi::Live.unload(Asobi::Live.local_requires(path))
  end

  # The block knows where it is, also when that is another file.
  def test_a_block_of_another_file_moved_from_outside_is_told_at_its_line
    require "asobi/live"
    File.write(File.join(@dir, "parts.rb"), "def bloom\n  x = 0\n  circle.animate { |c| c.move(right: x += 1) }\nend\n")
    path = sketch("require_relative \"parts\"\nshow bloom\n")
    [true, false].each do |preview|
      error = Asobi::Sketch.evaluate(path, preview:)["error"]
      assert error.start_with?("parts.rb:3  The block of animate moves its picture with x,"), error
    end
  ensure
    Asobi::Live.unload(Asobi::Live.local_requires(path))
  end

  # The error was that the file could not be read, and nobody caught that one.
  def test_a_mistake_in_a_file_that_cannot_be_read_any_more
    require "asobi/live"
    parts = File.join(@dir, "parts.rb")
    File.write(parts, "def speck\n  File.chmod(0, __FILE__)\n  circle(\"big\")\nend\n")
    path = sketch("require_relative \"parts\"\nshow speck\n")
    assert_equal "parts.rb:3  circle needs a number for radius, like circle(radius: 10). You gave \"big\".", Asobi::Sketch.evaluate(path)["error"]
  ensure
    Asobi::Live.unload(Asobi::Live.local_requires(path))
  end

  # From a Thread, or in a block: Ctrl-C then started a second asobi.
  def test_a_show_that_comes_late_starts_nothing_while_the_live_view_runs
    ENV["ASOBI_LIVE"] = "1"
    Asobi::Sketch.live = true
    show circle
    refute Asobi::Sketch.instance_variable_get(:@exit_hook)
  ensure
    Asobi::Sketch.live = false
    ENV["ASOBI_LIVE"] = "0"
  end

  def test_evaluating_does_not_start_anything_even_without_the_switch
    ENV["ASOBI_LIVE"] = "1"
    path = sketch("show circle\n")
    assert_nil Asobi::Sketch.evaluate(path)["error"]
    refute Asobi::Sketch.instance_variable_get(:@exit_hook)
  ensure
    ENV["ASOBI_LIVE"] = "0"
  end

  # Sketch.run: the same, from a String (the web playground, the site builder)

  def test_run_a_string
    reel = with_renderer(:svg) { Asobi::Sketch.run("show circle(radius: 4), on: :black\n") }
    assert_nil reel["error"]
    assert_equal ['<circle r="4"/>'], reel["frames"]
    assert_equal "black", reel["background"]
    assert_includes reel["code"], "show circle"
  end

  def test_run_names_the_given_name_and_line
    reel = Asobi::Sketch.run("flower = circle\n\nshow flowr\n", name: "play.rb")
    assert_match(/\Aplay\.rb:3 /, reel["error"])
    assert_includes reel["error"], "flower" # did you mean
    assert_includes reel["error"], "for main"
    refute_match(/#<|Module/, reel["error"])
    reel = Asobi::Sketch.run("show circle.colored(:nocolour)\n")
    assert_match(/\Asketch\.rb:1 /, reel["error"])
  end

  def test_run_syntax_error_and_no_show
    reel = Asobi::Sketch.run("show circle\nx = [1, 2\n", name: "play.rb")
    assert_includes reel["error"], "play.rb"
    assert_includes Asobi::Sketch.run("x = 1\n")["error"], "show circle"
  end

  def test_run_keeps_its_classes_and_constants_to_itself
    source = "LEAK_SIZE = 3\nclass LeakEye\n  def to_art = circle(radius: LEAK_SIZE)\nend\ndef leak_dot = LeakEye.new\nshow leak_dot\n"
    warnings = quietly { 2.times { assert_nil Asobi::Sketch.run(source)["error"] } }
    assert_equal "", warnings
    refute Object.const_defined?(:LEAK_SIZE)
    refute Object.const_defined?(:LeakEye)
    refute Object.new.respond_to?(:leak_dot, true)
  end

  # A sketch sees the constants plain `ruby sketch.rb` sees, not the ones
  # inside module Asobi (Random used to be Asobi::Random here).
  def test_random_in_a_sketch_is_rubys_own
    source = "class Dot\n  def to_art = circle(Random.new(24).rand * 20)\nend\nshow [circle(Random.new(24).rand * 20), Dot.new]\n"
    size = Random.new(24).rand * 20
    wanted = with_renderer(:svg) { Asobi::Sketch.run("show [circle(#{size}), circle(#{size})]\n") }
    [Asobi::Sketch.run(source), Asobi::Sketch.evaluate(sketch(source))].each { assert_nil _1["error"], _1["error"].to_s }
    assert_equal wanted["frames"], with_renderer(:svg) { Asobi::Sketch.run(source) }["frames"]
  end

  def test_no_constant_inside_asobi_hides_one_from_a_sketch
    names = (Asobi.constants + Asobi::Sketch.constants).uniq
    source = "$seen = #{names.inspect}.to_h { |name| [name, (eval(name.to_s) rescue :none)] }\nshow circle\n"
    assert_nil Asobi::Sketch.run(source)["error"]
    wanted = names.to_h { |name| [name, Object.const_defined?(name) ? Object.const_get(name) : :none] }
    assert_equal wanted, $seen
    assert_same ::Random, $seen[:Random]
  ensure
    $seen = nil
  end

  # Room is a class inside asobi too.
  def test_a_helper_files_class_wins_over_asobis_own_of_the_same_name
    sketch("class Room\n  def to_art = square(20)\nend\n", name: "house.rb")
    path = sketch("require_relative \"house\"\nshow Room.new\n")
    reel = Asobi::Sketch.evaluate(path)
    assert_nil reel["error"], reel["error"].to_s
  ensure
    Object.send(:remove_const, :Room) if Object.const_defined?(:Room, false)
  end

  def test_run_japanese_and_a_binary_string
    source = "# 日本語\nshow text(\"あそび\")\n".b
    reel = Asobi::Sketch.run(source)
    assert_nil reel["error"], reel["error"].to_s
    assert_equal Encoding::UTF_8, reel["code"].encoding
    assert_includes JSON.generate(reel), "あそび"
  end

  def test_run_twice_gives_the_same_scatter_and_motion_frames
    source = "show (circle(radius: 2) * 12).scattered(over: 200)\n"
    assert_equal Asobi::Sketch.run(source), Asobi::Sketch.run(source)
    moving = Asobi::Sketch.run("show circle.pulse(every: 1)\n")
    assert_includes Asobi::Reel.json(moving), '["word",{"is":"pulse","every":1'
    framed = "show (circle(radius: 2) * 12).scattered(over: 200).animate(1) { |c, t| c.rotate(90 * t) }\n"
    assert_equal Asobi::Sketch.run(framed), Asobi::Sketch.run(framed)
    assert_equal [60], frame_counts(Asobi::Sketch.run(framed))
  end

  def test_evaluate_and_run_agree
    source = "show star.colored(:gold)\n"
    assert_equal Asobi::Sketch.run(source, name: "x.rb"), Asobi::Sketch.evaluate(sketch(source))
  end

  # play "song.mp3": a song while the sketch shows

  def song_file(name = "beat.wav", bytes = "RIFF not really a song".b)
    File.binwrite(File.join(@dir, name), bytes)
    Digest::SHA256.hexdigest(bytes)[0, 12]
  end

  def test_play_finds_the_song_next_to_the_sketch_file
    id = song_file
    path = sketch("play \"beat.wav\"\nshow circle\n")
    reel = with_renderer(:svg) { Dir.chdir(Dir.tmpdir) { Asobi::Sketch.evaluate(path) } } # wherever asobi was started
    assert_nil reel["error"]
    assert_equal({ "id" => id, "src" => "/song/#{id}" }, reel["song"])
    assert_equal %w[frames fps view background code error song], reel.keys
    assert_equal File.join(@dir, "beat.wav"), Asobi::Song.find(id)
  end

  def test_play_finds_a_song_in_a_folder_and_by_a_full_path
    Dir.mkdir(File.join(@dir, "music"))
    id = song_file("music/loop.mp3")
    assert_equal id, Asobi::Sketch.evaluate(sketch("play \"music/loop.mp3\"\nshow circle\n"))["song"]["id"]
    full = File.join(@dir, "music", "loop.mp3")
    assert_equal id, Asobi::Sketch.run("play #{full.dump}\nshow circle\n")["song"]["id"]
  end

  def test_without_a_sketch_file_play_looks_in_the_current_folder
    id = song_file
    reel = Dir.chdir(@dir) { Asobi::Sketch.run("play \"beat.wav\"\nshow circle\n", name: "play.rb") }
    assert_equal id, reel["song"]["id"]
  end

  def test_play_with_a_volume
    song_file
    reel = Asobi::Sketch.evaluate(sketch("play \"beat.wav\", volume: 0.5\nshow circle\n"))
    assert_equal 0.5, reel["song"]["volume"]
    reel = Asobi::Sketch.evaluate(sketch("play \"beat.wav\", volume: 1\nshow circle\n"))
    refute reel["song"].key?("volume"), "1 is left out"
    assert_equal 0.0, Asobi::Sketch.evaluate(sketch("play \"beat.wav\", volume: 0\nshow circle\n"))["song"]["volume"]
  end

  def test_a_later_play_replaces_the_song
    song_file("one.mp3", "one".b)
    two = song_file("two.mp3", "two".b)
    reel = Asobi::Sketch.evaluate(sketch("play \"one.mp3\"\nplay \"two.mp3\"\nshow circle\n"))
    assert_equal two, reel["song"]["id"]
  end

  def test_play_after_show_still_plays
    id = song_file
    assert_equal id, Asobi::Sketch.evaluate(sketch("show circle\nplay \"beat.wav\"\n"))["song"]["id"]
  end

  def test_every_run_starts_without_a_song
    song_file
    path = sketch("play \"beat.wav\"\nshow circle\n")
    assert Asobi::Sketch.evaluate(path)["song"]
    assert Asobi::Sketch.song
    reel = Asobi::Sketch.evaluate(sketch("show circle\n", name: "quiet.rb"))
    refute reel.key?("song"), "taking out the play line stops the song"
    assert_nil Asobi::Sketch.song
    assert Asobi::Sketch.evaluate(path)["song"]
    refute Asobi::Sketch.run("show circle\n").key?("song")
    assert Asobi::Sketch.evaluate(path)["song"]
    Asobi::Sketch.forget
    assert_nil Asobi::Sketch.song
  end

  def test_a_sketch_without_play_gives_the_reel_of_old
    source = "show circle(radius: 3).spin(every: 0.2)\n"
    assert_equal JSON.generate(Asobi::Reel.of(Asobi.circle(radius: 3).spin(every: 0.2), code: source)),
                 JSON.generate(Asobi::Sketch.run(source))
  end

  def test_the_preview_and_the_whole_reel_both_carry_the_song
    id = song_file
    path = sketch("play \"beat.wav\"\nshow circle.move(right: 5).animate(1) { |c, t| c.rotate(360 * t) }\n")
    first = Asobi::Sketch.evaluate(path, preview: true)
    assert first["pending"]
    assert_equal id, first["song"]["id"]
    assert_equal id, Asobi::Sketch.finish["song"]["id"]
    Asobi::Sketch.evaluate(path, preview: true)
    whole = Asobi::Sketch.finish_some(0.01) while Asobi::Sketch.waiting?
    assert_equal id, whole["song"]["id"]
    assert_equal Asobi::Sketch.evaluate(path), whole
  end

  def test_a_broken_sketch_has_no_song_so_the_player_keeps_its_own
    song_file
    reel = Asobi::Sketch.evaluate(sketch("play \"beat.wav\"\nshow circel\n"))
    assert reel["error"]
    refute reel.key?("song")
  end

  def test_play_mistakes_teach_on_the_line_of_play
    song_file
    {
      "play \"nope.mp3\"" => ["can't find \"nope.mp3\" in #{@dir}", "next to the sketch"],
      "play \"beat.mid\"" => [".mp3 .wav .m4a .aac .ogg .oga .opus .flac .webm", "\"beat.mid\""],
      "play \"beat\"" => [".mp3 .wav", "play \"song.mp3\""],
      "play 3" => ["the name of a sound file", "You gave 3"],
      "play nil" => ["the name of a sound file", "You gave nil"],
      "play \"beat.wav\", volume: 2" => ["volume to be from 0 to 1", "volume: 0.5", "You gave 2"],
      "play \"beat.wav\", volume: -0.5" => ["from 0 to 1"],
      "play \"beat.wav\", volume: \"loud\"" => ["needs a number for volume"]
    }.each do |line, texts|
      reel = Asobi::Sketch.evaluate(sketch("show circle\n\n#{line}\n"))
      assert_match(/\Asketch\.rb:3 /, reel["error"], line)
      texts.each { assert_includes reel["error"], _1, line }
    end
    in_language(:ja) do
      error = Asobi::Sketch.evaluate(sketch("play \"nope.mp3\"\nshow circle\n"))["error"]
      assert_match(/\Asketch\.rb:1 /, error)
      assert_includes error, "見つかりません"
      assert_includes error, "例：play \"song.mp3\""
      error = Asobi::Sketch.evaluate(sketch("play \"beat.mid\"\nshow circle\n"))["error"]
      assert_includes error, "例：play \"song.mp3\""
      error = Asobi::Sketch.evaluate(sketch("play 3\nshow circle\n"))["error"]
      assert_includes error, "音のファイルの名前"
      error = Asobi::Sketch.evaluate(sketch("play \"beat.wav\", volume: 2\nshow circle\n"))["error"]
      assert_includes error, "0 から 1 まで"
    end
  end

  def test_play_goes_with_every_html_saved_after_it_but_never_with_svg
    bytes = "RIFF a song".b
    song_file("beat.wav", bytes)
    path = sketch(<<~RUBY)
      circle.save("before.html")
      play "beat.wav"
      circle.save("after.html")
      circle.spin.save("moving.html")
      circle.save("after.svg")
      show circle
    RUBY
    Dir.chdir(@dir) { assert_nil Asobi::Sketch.evaluate(path)["error"] }
    page = ->(name) { File.read(File.join(@dir, name), encoding: "UTF-8") }
    refute_includes page["before.html"], '"song":'
    %w[after.html moving.html].each do |name|
      assert_includes page[name], "\"song\":{\"id\":\"#{Digest::SHA256.hexdigest(bytes)[0, 12]}\","
      assert_includes page[name], "\"src\":\"data:audio/wav;base64,#{[bytes].pack("m0")}\""
    end
    refute_includes page["after.svg"], "song"
    refute_includes page["after.svg"], "base64"
  end

  def test_a_script_play_goes_with_its_saves_too
    song_file
    Asobi.play(File.join(@dir, "beat.wav"), volume: 0.5)
    out = File.join(@dir, "x.html")
    Asobi.circle.save(out)
    assert_includes File.read(out, encoding: "UTF-8"), '"volume":0.5'
    assert_nil play(File.join(@dir, "beat.wav")), "play answers nothing, like puts"
    assert_equal 1.0, Asobi::Sketch.song.volume
    assert_equal Asobi::Sketch.song.entry, Asobi::Sketch.tap { show Asobi.circle }.reel["song"]
  end

  # The playground has no files, only the songs the site ships: play takes
  # those names (no file needed) and teaches about any other.
  def test_play_in_the_playground_takes_only_the_songs_the_site_ships
    offered = Asobi::Song.new(path: "beat.wav", id: "0123456789ab", src: "assets/beat.wav")
    Asobi::Sketch.playground = { "beat.wav" => offered }
    renderer = Asobi::Reel.default_renderer
    Asobi::Reel.default_renderer = :svg # as site/playground/runner.rb has it until stage 6
    reel = Dir.chdir(@dir) { Asobi::Sketch.run("show circle\nplay \"beat.wav\", volume: 0.5\n", name: "play.rb") }
    assert_nil reel["error"], "no file is needed: the page has the song"
    assert_equal({ "id" => "0123456789ab", "src" => "assets/beat.wav", "volume" => 0.5 }, reel["song"])
    assert_equal({ "id" => "0123456789ab", "src" => "assets/beat.wav" },
                 Asobi::Sketch.run("play \"beat.wav\"\nshow circle\n", name: "play.rb")["song"])

    song_file("song.mp3") # even a real file: the playground has no files of its own
    reel = Dir.chdir(@dir) { Asobi::Sketch.run("show circle\nplay \"song.mp3\"\n", name: "play.rb") }
    assert_match(/\Aplay\.rb:2 /, reel["error"])
    assert_includes reel["error"], "only one song"
    assert_includes reel["error"], 'play "beat.wav"'
    assert_includes reel["error"], "on your computer"
    assert_nil reel["song"]
    in_language(:ja) do
      error = Asobi::Sketch.run("play \"song.mp3\"\nshow circle\n", name: "play.rb")["error"]
      assert_includes error, "遊び場で流せる曲は \"beat.wav\" だけです"
      assert_includes error, "自分のパソコン"
      assert_includes error, "例："
    end
    assert_match(/play\.rb:1 .*volume/, Asobi::Sketch.run("play \"beat.wav\", volume: 2\nshow circle\n", name: "play.rb")["error"])
    good = Asobi::Sketch.run("show circle.pulse.when_clicked.sounding(:pop)\n", name: "play.rb")
    assert_nil good["error"]
    assert_equal "pop", good["parts"]["p1"]["sound"]
  ensure
    Asobi::Sketch.playground = false
    Asobi::Reel.default_renderer = renderer if renderer
  end

  # The playground's own entry point offers beat.wav, with the id of the
  # real file (so the song the pages play and the playground's are one).
  # Any other song: its own message, naming the songs it has and the button
  # that adds one (songs chosen on the page: test/site_test.rb).
  def test_the_playground_runner_offers_beat_wav
    script = <<~'RUBY'
      require "asobi"
      require "json"
      load ARGV[0]
      bad = JSON.parse(Asobi::Web.run(%(play "song.mp3"\nshow circle\n), "en"))
      beat = JSON.parse(Asobi::Web.run(%(play "beat.wav"\nshow circle.pulse.by(:music, :low)\n), "en"))
      good = JSON.parse(Asobi::Web.run(%(show circle.pulse.when_pressed("a").sounding(:c4)\n), "en"))
      puts JSON.generate([bad["error"], beat["error"], beat["song"], good["error"], JSON.generate(good["scene"])[/"note":(\d+)/, 1].to_i])
    RUBY
    runner = File.expand_path("../site/playground/runner.rb", __dir__)
    out, err, status = capture3_utf8({ "ASOBI_LIVE" => "0" }, RbConfig.ruby, "-I", File.expand_path("../lib", __dir__),
                                      "-e", script, runner, chdir: @dir)
    assert status.success?, err
    bad, beat_error, song, good, note = JSON.parse(out)
    assert_match(/\Aplay\.rb:1 .*no song "song\.mp3"\. It can play "beat\.wav" now, .*“Choose file”/, bad)
    assert_nil beat_error
    wav = File.expand_path("../examples/reactions/beat.wav", __dir__)
    assert_equal({ "id" => Digest::SHA256.file(wav).hexdigest[0, 12], "src" => "assets/beat.wav" }, song)
    assert_nil good
    assert_equal 60, note
  end

  # Two steps: a quick preview of a motion, then finish makes the whole Reel

  # (A Canvas reel's first look has the first frame of each frames part; the
  # reel of 0.3, renderer: :svg, the first frame.)
  def test_preview_of_a_motion_then_finish
    {
      "show circle(radius: 3).move(right: 10).animate(2) { |c, t| c.rotate(360 * t) }, on: :black\n" => [1],
      "show circle(radius: 3).move(right: 10).spin(every: 2), on: :black, renderer: :svg\n" => 1
    }.each do |source, first_frames|
      first = Asobi::Sketch.run(source, name: "play.rb", preview: true)
      assert_equal true, first["pending"]
      assert_equal first_frames, first["asobi"] ? frame_counts(first) : first["frames"].size
      assert_equal source, first["code"]
      assert Asobi::Sketch.waiting?
      whole = Asobi::Sketch.finish
      refute Asobi::Sketch.waiting?
      assert_equal Asobi::Sketch.run(source, name: "play.rb"), whole
      assert_nil Asobi::Sketch.finish, "nothing left to finish"
    end
  end

  def test_preview_runs_the_sketch_only_once
    $asobi_preview_runs = 0
    Asobi::Sketch.run("$asobi_preview_runs += 1\nshow circle.animate(1) { |c, t| c.scale(1 + t) }\n", preview: true)
    assert Asobi::Sketch.finish, "the rest of the reel is made"
    assert_equal 1, $asobi_preview_runs
  end

  def test_preview_of_a_still_picture_is_already_whole
    first = Asobi::Sketch.run("show circle(radius: 4)\n", preview: true)
    assert_equal Asobi::Sketch.run("show circle(radius: 4)\n"), first
    refute first.key?("pending")
    refute Asobi::Sketch.waiting?
    assert_nil Asobi::Sketch.finish
  end

  def test_preview_of_a_broken_sketch_is_the_error
    first = Asobi::Sketch.run("show circl.spin\n", name: "play.rb", preview: true)
    assert_match(/\Aplay\.rb:1 /, first["error"])
    assert_nil Asobi::Sketch.finish
  end

  # A first look makes few frames: the first, and the 8 that guess the
  # room of a frames part (the reel of 0.3, renderer: :svg, its view). So a
  # mistake later in the loop comes from finish. Where the first look
  # needs the real rooms (a row), it measures every frame, and has the
  # mistake (the room a moving part takes, DESIGN.md D11).
  def test_a_mistake_later_in_the_loop_comes_from_finish
    ["", ", renderer: :svg"].each do |renderer|
      source = "show circle.animate(2) { |c, t| t > 0.9 ? c.colored(:nocolour) : c }#{renderer}\n"
      first = Asobi::Sketch.run(source, name: "play.rb", preview: true)
      assert_nil first["error"], renderer
      whole = Asobi::Sketch.finish
      assert_match(/\Aplay\.rb:1 /, whole["error"])
      assert_equal source, whole["code"]
    end

    source = "show [circle.animate(2) { |c, t| t > 0.9 ? c.colored(:nocolour) : c }, square].to_art.in_row\n"
    first = Asobi::Sketch.run(source, name: "play.rb", preview: true)
    assert_match(/\Aplay\.rb:1 /, first["error"])
    assert_equal source, first["code"]
    refute Asobi::Sketch.waiting?
    assert_nil Asobi::Sketch.finish
  end

  def test_a_new_run_forgets_the_old_preview
    Asobi::Sketch.run("show circle.animate(1) { |c, t| c.scale(1 + t) }\n", preview: true)
    assert Asobi::Sketch.waiting?
    Asobi::Sketch.run("show circle\n")
    assert_nil Asobi::Sketch.finish
  end

  # finish_some: finish in slices, so the playground can stop halfway

  def finish_in_slices
    slices = 0
    whole = nil
    while Asobi::Sketch.waiting?
      whole = Asobi::Sketch.finish_some(0)
      slices += 1
    end
    [whole, slices]
  end

  def test_finish_some_makes_the_same_whole_reel_as_finish
    ["show circle(radius: 3).move(right: 10).animate(2) { |c, t| c.rotate(360 * t) }.trail, on: :black\n",
     "show circle(radius: 3).move(right: 10).spin(every: 2).trail, on: :black, renderer: :svg\n"].each do |source|
      Asobi::Sketch.run(source, name: "play.rb", preview: true)
      whole, slices = finish_in_slices
      assert_operator slices, :>, 1
      Asobi::Sketch.run(source, name: "play.rb", preview: true)
      assert_equal JSON.generate(Asobi::Sketch.finish), JSON.generate(whole)
    end
  end

  def test_finish_some_answers_nil_while_not_ready
    Asobi::Sketch.run("show circle.animate(1) { |c, t| c.scale(1 + t) }\n", preview: true)
    assert_nil Asobi::Sketch.finish_some(0)
    assert Asobi::Sketch.waiting?
    whole, = finish_in_slices
    assert_equal [60], frame_counts(whole)
    assert_nil Asobi::Sketch.finish_some(0), "nothing left"
  end

  def test_finish_some_with_nothing_waiting_is_nil
    Asobi::Sketch.run("show circle\n", preview: true)
    refute Asobi::Sketch.waiting?
    assert_nil Asobi::Sketch.finish_some(0.08)
  end

  # A motion for the Canvas renderer: words only are whole at once; frames
  # parts get a preview with their first frames, then finish makes the rest.

  def test_a_canvas_motion_of_words_only_is_whole_at_once
    source = "show circle(radius: 3).move(right: 10).spin(every: 2), renderer: :canvas\n"
    first = Asobi::Sketch.run(source, name: "play.rb", preview: true)
    assert_equal "canvas", first["asobi"]
    refute first.key?("pending")
    refute Asobi::Sketch.waiting?
    assert_nil Asobi::Sketch.finish
    assert_equal Asobi::Sketch.run(source, name: "play.rb"), first
  end

  def test_a_canvas_motion_with_frames_is_previewed_then_finished
    source = "show circle(radius: 3).animate(1) { |c, t| c.scale(1 + t) }, renderer: :canvas\n"
    first = Asobi::Sketch.run(source, name: "play.rb", preview: true)
    assert_equal [true, [1]], [first["pending"], frame_counts(first)]
    assert Asobi::Sketch.waiting?
    whole = Asobi::Sketch.finish
    assert_equal [60], frame_counts(whole)
    assert_equal Asobi::Sketch.run(source, name: "play.rb"), whole
    Asobi::Sketch.run(source, name: "play.rb", preview: true)
    sliced, slices = finish_in_slices
    assert_operator slices, :>, 60, "a frame a slice"
    assert_equal JSON.generate(whole), JSON.generate(sliced)
  end

  # (As with finish.)
  def test_a_mistake_later_in_the_loop_comes_from_finish_some
    ["", ", renderer: :svg"].each do |renderer|
      source = "show circle.animate(2) { |c, t| t > 0.9 ? c.colored(:nocolour) : c }#{renderer}\n"
      assert_nil Asobi::Sketch.run(source, name: "play.rb", preview: true)["error"], renderer
      whole, = finish_in_slices
      assert_match(/\Aplay\.rb:1 /, whole["error"])
      refute Asobi::Sketch.waiting?
    end
  end

  def test_forget_drops_a_half_made_whole_reel
    Asobi::Sketch.run("show circle.animate(1) { |c, t| c.scale(1 + t) }\n", preview: true)
    assert_nil Asobi::Sketch.finish_some(0)
    assert Asobi::Sketch.waiting?, "half made"
    Asobi::Sketch.forget
    refute Asobi::Sketch.waiting?
    assert_nil Asobi::Sketch.finish_some(0)
  end

  def test_a_new_run_drops_a_half_made_whole_reel
    Asobi::Sketch.run("show circle.animate(1) { |c, t| c.scale(1 + t) }\n", preview: true)
    Asobi::Sketch.finish_some(0)
    assert Asobi::Sketch.waiting?, "half made"
    Asobi::Sketch.run("show star.animate(1) { |s, t| s.rotate(72 * t) }\n", preview: true)
    whole, = finish_in_slices
    assert_equal Asobi::Sketch.run("show star.animate(1) { |s, t| s.rotate(72 * t) }\n"), whole
  end

  # The room of what goes one by one is needed first, so one slice makes
  # every frame, however short it is. finish_some asks before each.

  CALLS = [] # the moments a sketch's block was asked for
  IN_ONE_GO = "show circle(3).repeat(2).in_row.animate(2) { |c, t| SketchTest::CALLS << t; c.scale(1 + t) }.one_by_one, renderer: :canvas\n"

  def test_finish_some_can_be_stopped_in_the_middle_of_a_slice
    [1, 7].each do |last|
      Asobi::Sketch.run(IN_ONE_GO, name: "play.rb", preview: true)
      CALLS.clear
      asked = 0
      assert_nil Asobi::Sketch.finish_some(0) { (asked += 1) == last }
      assert_equal last, asked, "the block is not called again, nor who to ask"
      assert_equal last, CALLS.size # (frame 0 is made before the first question: is there anything to draw?)
      refute Asobi::Sketch.waiting?, "the half-made reel is forgotten"
      assert_nil Asobi::Sketch.finish_some(0)
    end
    assert_nil Thread.current[Asobi::Clock::STOP]
  end

  def test_asking_whether_to_stop_changes_nothing
    Asobi::Sketch.run(IN_ONE_GO, name: "play.rb", preview: true)
    CALLS.clear
    asked = 0
    whole = Asobi::Sketch.finish_some(0) { (asked += 1) && false } while Asobi::Sketch.waiting?
    assert_equal [119, 120], [asked, CALLS.size]
    assert_equal JSON.generate(Asobi::Sketch.run(IN_ONE_GO, name: "play.rb")), JSON.generate(whole)
  end

  def test_evaluate_with_preview
    first = Asobi::Sketch.evaluate(sketch("show star.animate(1) { |s, t| s.rotate(72 * t) }\n"), preview: true)
    assert first["pending"]
    assert_equal [60], frame_counts(Asobi::Sketch.finish)
  end

  # `if __FILE__ == $0`, as in any Ruby file: with ruby the picture went away at
  # the first save, with asobi there was none.
  def test_the_sketch_is_the_program_while_it_runs
    was = $0
    ["if __FILE__ == $0", "if $PROGRAM_NAME == __FILE__"].each do |asks|
      path = sketch("show circle(7) #{asks}\n", name: "絵.rb")
      2.times { assert_nil Asobi::Sketch.evaluate(path)["error"], asks }
      assert_nil Asobi::Sketch.run("show circle(7) #{asks}\n", name: "play.rb")["error"], asks
    end
    assert_match(/oops/, Asobi::Sketch.run("$0\nraise 'oops'\n")["error"])
    assert_equal was, $0
  end
end
