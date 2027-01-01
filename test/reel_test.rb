# frozen_string_literal: true

require_relative "test_helper"
require "json"
require "tmpdir"
require "digest"

class ReelTest < Minitest::Test
  # Anything with at and every counts as a motion (duck typing).
  class Slide
    def initialize(every) = @every = every
    def every = @every
    def at(seconds) = Asobi.circle(radius: 5).move(right: seconds * 10)
  end

  KEYS = %w[frames fps view background code error].sort

  def test_still_picture_is_one_frame
    reel = Asobi::Reel.of(Asobi.circle(radius: 10), renderer: :svg)
    assert_equal 1, reel["frames"].size
    assert_equal 1, reel["fps"]
    assert_equal ['<circle r="10"/>'], reel["frames"]
    assert_equal "white", reel["background"]
    assert_nil reel["code"]
    assert_nil reel["error"]
  end

  def test_a_list_with_a_picture_in_motion_is_a_motion
    list = [Asobi.circle(2), Asobi.circle(5).pulse]
    %i[canvas svg].each { |renderer| assert_equal Asobi::Reel.of(list.to_art, renderer:), Asobi::Reel.of(list, renderer:) }
    assert_equal Asobi::Reel.preview(list.to_art), Asobi::Reel.preview(list)
    assert_equal Asobi::Reel.html(list.to_art), Asobi::Reel.html(list)
    assert_nil Asobi::Reel.preview([Asobi.circle(2)]), "nothing to wait for"
  end

  def test_view_has_the_automatic_margin
    reel = Asobi::Reel.of(Asobi.circle(radius: 10))
    assert_equal Asobi::SVG.view(Asobi.circle(radius: 10)).map { _1.to_f.round(3) }, reel["view"]
  end

  def test_motion_makes_one_loop_of_frames
    reel = Asobi::Reel.of(Slide.new(2.0), fps: 10)
    assert_equal 20, reel["frames"].size
    assert_equal 10, reel["fps"]
    assert_includes reel["frames"][5], "translate" # frame 5 is at 0.5 s: moved
  end

  def test_view_covers_every_frame
    reel = Asobi::Reel.of(Slide.new(2.0), fps: 10)
    x, _y, w, _h = reel["view"]
    # the circle travels from x=0 to x=19 (frame 19 = 1.9 s), radius 5
    assert_operator x, :<=, -5
    assert_operator x + w, :>=, 19 + 5
  end

  def test_frame_count_is_at_least_one
    assert_equal 1, Asobi::Reel.of(Slide.new(0.001), fps: 30)["frames"].size
  end

  def test_more_than_900_frames_lowers_the_fps
    reel = Asobi::Reel.of(Slide.new(60.0), fps: 30)
    assert_operator reel["frames"].size, :<=, 900
    assert_equal 15, reel["fps"]
    assert_equal 900, reel["frames"].size
  end

  def test_very_long_loops_are_cut_at_900
    reel = Asobi::Reel.of(Slide.new(5000.0), fps: 30)
    assert_equal 900, reel["frames"].size
    assert_in_delta 0.18, reel["fps"], 1e-12 # 900 frames over 5000 s
  end

  def test_frames_spread_evenly_over_one_loop
    # 1.05 s at 30 fps: 32 frames (31.5 rounded), each 1.05 / 32 s apart
    motion = Asobi.circle(3).spin(every: 1.05)
    reel = Asobi::Reel.of(motion, fps: 30, renderer: :svg)
    assert_equal 32, reel["frames"].size
    assert_instance_of Float, reel["fps"]
    assert_in_delta 32 / 1.05, reel["fps"], 1e-9
    assert_equal motion.frames(fps: 30).map(&:svg).to_a, reel["frames"]
    assert_equal motion.at(1.05 * 7 / 32).svg, reel["frames"][7]
  end

  def test_whole_fps_stays_an_integer_in_json
    reel = Asobi::Reel.of(Asobi.circle.spin(every: 2), fps: 24, renderer: :svg)
    assert_equal 24, reel["fps"]
    assert_instance_of Integer, reel["fps"]
    assert_includes Asobi::Reel.script_json(reel), '"fps":24,'
  end

  def test_background_and_paper
    reel = Asobi::Reel.of(Asobi.circle, on: :black, paper: [800, 600], renderer: :svg)
    assert_equal "black", reel["background"]
    assert_equal [-400.0, -300.0, 800, 600], reel["view"]
  end

  def test_bad_background_is_a_teaching_error
    error = assert_raises(ArgumentError) { Asobi::Reel.of(Asobi.circle, on: :nocolour) }
    assert_match(/colou?r/, error.message)
  end

  def test_not_a_picture_is_the_core_error
    assert_raises(TypeError) { Asobi::Reel.of(Object.new) }
  end

  def test_json_round_trip_matches_the_contract
    reel = Asobi::Reel.of(Asobi.circle, code: "show circle\n", renderer: :svg)
    back = JSON.parse(JSON.generate(reel))
    assert_equal KEYS, back.keys.sort
    assert_equal "show circle\n", back["code"]
    assert_equal 4, back["view"].size
  end

  def test_error_reel
    reel = Asobi::Reel.error("oops", code: "x")
    assert_equal({ "error" => "oops", "code" => "x" }, reel)
    assert_equal({ "error" => "oops", "code" => nil }, Asobi::Reel.error("oops"))
  end

  def test_html_has_player_and_reel_and_no_raw_script_end
    html = Asobi::Reel.html(Asobi.circle(radius: 3), title: "a <b> title", renderer: :svg)
    assert_includes html, "AsobiPlayer.mount"
    assert_includes html, "&lt;b&gt; title"
    assert_includes html, '\\u003ccircle r=\\"3\\"/>'
    assert_equal 2, html.scan("</script>").size # the player's and the reel's, nothing else
    assert_equal 2, html.scan("<script>").size
  end

  def test_script_end_inside_a_frame_is_escaped
    reel = { "frames" => ["<text>&lt;/script&gt;</text>", "</script><script>alert(1)</script>"], "fps" => 1,
             "view" => [0, 0, 1, 1], "background" => "white", "code" => "</script>", "error" => nil }
    html = Asobi::Reel.html(reel)
    assert_equal 2, html.scan("</script>").size
    assert_includes html, '\\u003c/script>'
  end

  def test_save_html_for_pictures_and_motions
    Dir.mktmpdir do |dir|
      path = File.join(dir, "x.html")
      assert_equal path, Asobi.circle.save(path)
      assert_includes File.read(path, encoding: "UTF-8"), "AsobiPlayer"

      other = File.join(dir, "m.html")
      Asobi::Reel.save(Slide.new(1.0), other, fps: 5)
      assert_includes File.read(other, encoding: "UTF-8"), '"fps":5'
    end
  end

  def test_saving_other_kinds_still_teaches
    assert_raises(ArgumentError) { Asobi.circle.save("x.png") }
    assert_includes Asobi::Art::SAVERS.keys, ".html"
  end

  def test_motion_save_checks_the_extension_before_writing
    motion = Asobi.circle.spin
    Dir.mktmpdir do |dir|
      %w[frame.svg movie.mp4].each do |name|
        path = File.join(dir, name)
        File.write(path, "existing work")
        error = assert_raises(ArgumentError) { motion.save(path) }
        assert_includes error.message, 'motion.save("flower.html")'
        assert_includes error.message, 'motion.at(0).save("still.svg")'
        assert_equal "existing work", File.read(path)
      end

      html = File.join(dir, "flower.HTML")
      assert_equal html, motion.save(html)
      assert_includes File.read(html), "<!doctype html>"
    end
  end

  # ---- the song: play "song.mp3" ----------------------------------------------

  # A small file that stands for a song (asobi never looks inside it).
  def with_song(name = "song.mp3", bytes = "ID3 not really music \x00\xff".b, volume: 1)
    Dir.mktmpdir do |dir|
      File.binwrite(File.join(dir, name), bytes)
      yield Asobi::Song.open(name, volume:, from: dir), dir
    end
  end

  def test_without_a_song_the_reel_is_what_it_always_was
    with_renderer(:svg) { without_a_song_the_reel_is_what_it_always_was }
  end

  def without_a_song_the_reel_is_what_it_always_was
    assert_equal '{"frames":["<circle r=\"3\"/>"],"fps":1,"view":[-5.0,-5.0,10.0,10.0],"background":"white","code":null,"error":null}',
                 JSON.generate(Asobi::Reel.of(Asobi.circle(radius: 3)))
    parts = Asobi.circle(radius: 3).pulse(every: 0.1).when_clicked
    assert_equal '{"frames":["<!--asobi:p1-->"],"fps":1,"view":[-5.6,-5.6,11.2,11.2],"background":"white","code":null,' \
                 '"error":null,"controls":false,"parts":{"p1":{"frames":["<circle r=\"3\"/>","<g transform=\"matrix(1.15 0 0 1.15 0 0)\">' \
                 '<circle r=\"3\"/></g>","<g transform=\"matrix(1.15 0 0 1.15 0 0)\"><circle r=\"3\"/></g>"],"fps":30,"turn":"click"}}}',
                 JSON.generate(Asobi::Reel.of(parts, controls: false))
    [Asobi.circle, Slide.new(0.2)].each do |thing|
      assert_equal JSON.generate(Asobi::Reel.of(thing)), JSON.generate(Asobi::Reel.of(thing, song: nil))
      refute_includes JSON.generate(Asobi::Reel.of(thing)), "song"
    end
    refute_includes Asobi::Reel.html(Asobi.circle), '"song"'
    refute Asobi::Reel.preview(Slide.new(1.0)).key?("song")
  end

  def test_a_song_is_its_id_its_url_and_its_volume
    bytes = "ID3 not really music".b
    with_song("song.mp3", bytes) do |song, dir|
      assert_equal File.join(dir, "song.mp3"), song.path
      assert_equal Digest::SHA256.hexdigest(bytes)[0, 12], song.id
      assert_match(/\A[0-9a-f]{12}\z/, song.id)
      assert_equal 1.0, song.volume
      assert_equal "audio/mpeg", song.type
      assert_equal "/song/#{song.id}", song.url
      assert_equal({ "id" => song.id, "src" => "/song/#{song.id}" }, song.entry)
      assert_equal song.path, Asobi::Song.find(song.id), "the live view may serve it"
    end
    with_song("loop.WAV", volume: 0.5) do |song|
      assert_equal "audio/wav", song.type
      assert_equal({ "id" => song.id, "src" => song.url, "volume" => 0.5 }, song.entry)
    end
    assert_nil Asobi::Song.find("000000000000")
  end

  # As long, and as old by its time stamp: another song all the same.
  def test_another_song_in_the_place_of_the_first_has_its_own_id
    Dir.mktmpdir do |dir|
      path = File.join(dir, "loop.wav")
      ids = ["one song", "two song"].map do |bytes|
        File.binwrite("#{path}.new", bytes)
        File.utime(Time.at(1000), Time.at(1000), "#{path}.new")
        File.rename("#{path}.new", path)
        assert_equal Digest::SHA256.hexdigest(bytes)[0, 12], Asobi::Song.open(path).id
        Asobi::Song.open(path).id
      end
      assert_equal 2, ids.uniq.size
    end
  end

  def test_every_kind_of_song_file_has_its_type
    { ".mp3" => "audio/mpeg", ".wav" => "audio/wav", ".m4a" => "audio/mp4", ".aac" => "audio/aac",
      ".ogg" => "audio/ogg", ".oga" => "audio/ogg", ".opus" => "audio/ogg", ".flac" => "audio/flac",
      ".webm" => "audio/webm" }.each do |kind, type|
      with_song("song#{kind}") { |song| assert_equal type, song.type }
    end
  end

  def test_the_reel_carries_the_song_after_controls_and_before_parts
    with_song(volume: 0.25) do |song|
      reel = Asobi::Reel.of(Asobi.circle, song:, renderer: :svg)
      assert_equal %w[frames fps view background code error song], reel.keys
      assert_equal({ "id" => song.id, "src" => "/song/#{song.id}", "volume" => 0.25 }, reel["song"])
      keys = Asobi::Reel.of(Asobi.circle.pulse.when_clicked.sounding(:pop), song:, controls: false, renderer: :svg).keys
      assert_equal %w[frames fps view background code error controls song parts], keys
      steps = Asobi::Reel.steps(Slide.new(0.2), song:)
      whole = steps.step(0) until steps.done?
      assert_equal JSON.generate(Asobi::Reel.of(Slide.new(0.2), song:)), JSON.generate(whole)
      assert_raises(ArgumentError) { Asobi::Reel.of(Asobi.circle, song: "song.mp3") }
    end
  end

  def test_a_preview_carries_the_song_and_still_no_parts
    with_song do |song|
      preview = Asobi::Reel.preview(Asobi.circle.pulse.when_clicked.spin(every: 1), song:, renderer: :svg)
      assert preview["pending"]
      assert_equal song.entry, preview["song"]
      refute preview.key?("parts")
      assert_equal %w[frames fps view background code error pending song], preview.keys
    end
  end

  def test_a_saved_page_holds_the_whole_song
    bytes = (0..255).map(&:chr).join.b * 3
    with_song("beat.wav", bytes, volume: 0.5) do |song, dir|
      path = File.join(dir, "beat.html")
      Asobi::Reel.save(Slide.new(0.2), path, song:)
      reel = JSON.parse(File.read(path, encoding: "UTF-8")[/\.update\((.*)\);\n/, 1])
      assert_equal song.id, reel["song"]["id"]
      assert_equal 0.5, reel["song"]["volume"]
      head, data = reel["song"]["src"].split(",", 2)
      assert_equal "data:audio/wav;base64", head
      assert_equal bytes, data.unpack1("m0")
      assert_equal %w[frames fps view background code error song], reel.keys
    end
  end

  # A reel names the live view's address of its song: its page needs the sound.
  def test_the_page_of_a_reel_holds_its_song_too
    with_song("beat.wav", "RIFF not really music".b, volume: 0.5) do |song, dir|
      reel = Asobi::Reel.of(Asobi.circle, song:)
      assert_equal Asobi::Reel.html(Asobi.circle, song:), Asobi::Reel.html(reel)
      assert_equal "/song/#{song.id}", reel["song"]["src"], "the reel itself stays as it is"
      other = Asobi::Song.open("beat.wav", from: dir)
      assert_equal Asobi::Reel.html(Asobi.circle, song: other), Asobi::Reel.html(reel, song: other), "a song: you give goes first"
      beside = reel.merge("song" => { "id" => song.id, "src" => "assets/beat.wav" })
      assert_includes Asobi::Reel.html(beside), '"src":"assets/beat.wav"'

      File.binwrite(song.path, "another song") # the one of the reel is nowhere now
      message = assert_raises(ArgumentError) { Asobi::Reel.html(reel) }.message
      assert_equal "The song of this reel is not here (#{song.id}), and a saved page needs the sound itself. Save the picture " \
                   'instead of its reel, after its play line, like flower.save("flower.html")', message
      File.delete(song.path)
      in_language(:ja) { assert_includes assert_raises(ArgumentError) { Asobi::Reel.html(reel) }.message, "音のファイルそのものが要ります" }
    end
    unknown = Asobi::Reel.of(Asobi.circle).merge("song" => { "id" => "0" * 12, "src" => "/song/#{"0" * 12}" })
    assert_raises(ArgumentError) { Asobi::Reel.html(unknown) }
  end

  # What a Hash says of itself, not one of its names, makes it a reel.
  def test_a_hash_with_frames_in_it_is_a_picture_like_any_other
    [{ "frames" => 4 }, { "frames" => [1, 2] }, { "frames" => 24, "view" => 3 }].each do |data|
      refute Asobi::Reel.reel?(data)
      assert_equal Asobi::Reel.html(data.to_art), Asobi::Reel.html(data)
    end
    %i[svg canvas].each { |renderer| assert Asobi::Reel.reel?(Asobi::Reel.of(Asobi.circle, renderer:)) }
    assert Asobi::Reel.reel?(Asobi::Reel.preview(Slide.new(1.0), renderer: :svg))
  end

  # A block may save a picture of its own while the reel of its motion is made.
  def test_a_picture_saved_in_a_block_stands_alone
    dot = Asobi.circle(5).pulse.when_clicked
    alone = [dot.to_svg, Asobi::Reel.html(dot)]
    %i[svg canvas].each do |renderer|
      inside = nil
      moving = Asobi.motion(0.1) { dot.tap { inside ||= [dot.to_svg, Asobi::Reel.html(dot)] } }
      reel = Asobi::Reel.of(moving, renderer:)
      assert_equal alone, inside, renderer.to_s
      assert_equal JSON.generate(Asobi::Reel.of(Asobi.motion(0.1) { dot }, renderer:)), JSON.generate(reel), "and the reel is the same"
    end
  end

  def test_a_song_too_big_for_a_page_teaches_and_writes_nothing
    Dir.mktmpdir do |dir|
      big = File.join(dir, "mix.mp3")
      File.open(big, "wb") { _1.truncate(Asobi::Song::EMBED_LIMIT + 1) } # sparse: takes no room on the disk
      song = Asobi::Song.open("mix.mp3", from: dir)
      path = File.join(dir, "mix.html")
      e = assert_raises(ArgumentError) { Asobi::Reel.save(Asobi.circle, path, song:) }
      assert_includes e.message, "mix.mp3 is 20.0 MB"
      assert_includes e.message, "20 MB at most"
      assert_includes e.message, "shorter or more compressed"
      refute_path_exists path
      in_language(:ja) do
        e = assert_raises(ArgumentError) { Asobi::Reel.html(Asobi.circle, song:) }
        assert_includes e.message, "20 MB まで"
        assert_includes e.message, "例："
      end
      # Exactly the limit still fits, and the live view has no limit at all.
      assert_equal({ "id" => song.id, "src" => song.url }, Asobi::Reel.of(Asobi.circle, song:)["song"])
      File.open(big, "wb") { _1.truncate(Asobi::Song::EMBED_LIMIT) }
      assert_match(/\Adata:audio\/mpeg;base64,/, Asobi::Song.open(big).data_uri)
    end
  end

  def test_a_saved_svg_has_no_song
    with_song do |song, dir|
      path = File.join(dir, "x.svg")
      Asobi.circle.save(path)
      refute_includes File.read(path), "song"
      assert_raises(ArgumentError) { Asobi::Song.open("x.svg", from: dir) }
    end
  end

  # ---- the preview: a quick first look at a motion ----------------------------

  def test_preview_is_the_first_frame_marked_pending
    motion = Asobi.circle(3).move(right: 20).spin(every: 2)
    preview = Asobi::Reel.preview(motion, on: :black, code: "show x\n", renderer: :svg)
    whole = Asobi::Reel.of(motion, on: :black, code: "show x\n", renderer: :svg)
    assert_equal (KEYS + ["pending"]).sort, preview.keys.sort
    assert_equal true, preview["pending"]
    assert_equal [whole["frames"].first], preview["frames"]
    assert_equal whole["fps"], preview["fps"]
    assert_equal "black", preview["background"]
    assert_equal "show x\n", preview["code"]
    assert_nil preview["error"]
    refute whole.key?("pending"), "the whole reel is not pending"
  end

  def test_preview_view_guesses_the_whole_loop
    # A circle that orbits: at 0 s it is only on the right, but the guess
    # already covers the whole circle it travels on. (The first frame of
    # an SVG reel guesses; a Canvas reel's first look knows.)
    motion = Asobi.circle(3).move(right: 20).spin(every: 2)
    view = Asobi::Reel.preview(motion, renderer: :svg)["view"]
    whole = Asobi::Reel.of(motion, renderer: :svg)["view"]
    assert_operator view[0], :<, -20
    view.zip(whole).each { |guess, real| assert_in_delta real, guess, 0.05 * whole[2] }
  end

  def test_preview_view_is_never_bigger_than_the_whole_view
    view = Asobi::Reel.preview(Slide.new(2.0), fps: 10)["view"]
    whole = Asobi::Reel.of(Slide.new(2.0), fps: 10)["view"]
    assert_operator view[0], :>=, whole[0] - 1e-9
    assert_operator view[1], :>=, whole[1] - 1e-9
    assert_operator view[0] + view[2], :<=, whole[0] + whole[2] + 1e-9
    assert_operator view[1] + view[3], :<=, whole[1] + whole[3] + 1e-9
  end

  def test_preview_uses_the_paper_when_there_is_one
    [nil, :svg].each do |renderer|
      preview = Asobi::Reel.preview(Asobi.circle.spin, paper: [300, 200], renderer:)
      assert_equal [-150.0, -100.0, 300, 200], preview["view"], renderer.inspect
    end
  end

  def test_preview_looks_at_only_a_few_moments
    asked = []
    slide = Slide.new(4.0)
    slide.define_singleton_method(:at) { |t| asked << t; Asobi.circle(radius: 5).move(right: t) }
    Asobi::Reel.preview(slide, fps: 30)
    assert_operator asked.size, :<=, Asobi::Reel::PREVIEW_MOMENTS
    assert_equal 0, asked.first
  end

  def test_preview_has_the_same_grain_as_the_whole_reel
    motion = Asobi.circle(3).spin
    preview = Asobi::Reel.preview(motion, grain: true, renderer: :svg)
    assert_equal Asobi::Reel.of(motion, grain: true, renderer: :svg)["frames"].first, preview["frames"].first
  end

  def test_a_still_picture_needs_no_preview
    assert_nil Asobi::Reel.preview(Asobi.circle)
  end

  def test_preview_teaches_like_the_whole_reel
    assert_raises(ArgumentError) { Asobi::Reel.preview(Asobi.circle.spin, on: :nocolour) }
    assert_raises(ArgumentError) { Asobi::Reel.preview(Asobi.circle.spin, fps: 0) }
  end

  # Every moving example: the guessed view is close to the real one, so the
  # picture does not jump in size when the whole reel arrives. (The first
  # frame of an SVG reel guesses its view, the site's and the playground's
  # until stage 6; a Canvas reel's first look guesses the rooms of its
  # frames parts from the same frames: test/canvas_test.rb.) A piece with
  # knobs, bands or a screen effect plays only on the Canvas renderer: its
  # whole SVG reel is that lesson, so it has no view to compare.
  def test_preview_view_is_close_for_every_example
    root = File.expand_path("..", __dir__)
    files = Dir[File.join(root, "examples", "**", "*.rb")].sort
    checked = 0
    with_renderer(:svg) do
      files.each do |file|
        next if File.basename(file) == "hanabi.rb" # slow; it has a paper, checked below

        preview = Asobi::Sketch.evaluate(file, preview: true)
        next unless preview["pending"]

        whole = Asobi::Sketch.finish
        next if %i[svg_values svg_screen].any? { whole["error"] == Asobi::Messages.text(_1) }

        side = [whole["view"][2], whole["view"][3]].max
        preview["view"].zip(whole["view"]).each do |guess, real|
          assert_in_delta real, guess, 0.05 * side, File.basename(file)
        end
        checked += 1
      end
      assert_operator checked, :>=, 10
      hanabi = Asobi::Sketch.evaluate(File.join(root, "examples", "showcase", "hanabi.rb"), preview: true)
      assert_equal [-180.0, -100.0, 360, 200], hanabi["view"]
    end
  ensure
    Asobi::Sketch.forget
  end

  # ---- Reel.steps: the same reel, a little at a time ------------------------

  # A motion that writes down, for every moment it draws, the Memo notes
  # it was drawn with (nil when there were none).
  class NoteTaker
    attr_reader :seen

    def initialize = @seen = []
    def every = 1.0
    def at(seconds)
      @seen << Thread.current[Asobi::Memo::NOTES]
      Asobi.circle(radius: 5).move(right: seconds * 10)
    end
  end

  def all_steps(steps, seconds)
    calls = 0
    reel = nil
    (reel = steps.step(seconds); calls += 1) until steps.done?
    [reel, calls]
  end

  def test_steps_make_exactly_the_reel_of_makes
    flower = Asobi.circle(radius: 4).move(right: 10).repeat(6).colored(:gold)
    cases = [
      [flower.spin(every: 2), { renderer: :svg }],
      [flower.spin(every: 1).trail, { fps: 12, on: :black, renderer: :svg }],
      [flower.pulse(every: 1), { paper: [200, 100], grain: true, code: "show flower\n", renderer: :svg }],
      [Slide.new(0), {}],
      [flower, { grain: true, renderer: :svg }]
    ]
    cases.each do |thing, options|
      reel, calls = all_steps(Asobi::Reel.steps(thing, **options), 0)
      assert_equal JSON.generate(Asobi::Reel.of(thing, **options)), JSON.generate(reel)
      assert_operator calls, :>, 1, "a budget of 0 seconds still does one piece per call"
    end
  end

  def test_steps_with_a_budget_take_few_calls_and_without_one_take_one
    motion = Slide.new(2.0)
    assert_equal 1, all_steps(Asobi::Reel.steps(motion), nil)[1]
    assert_equal 1, all_steps(Asobi::Reel.steps(motion), 60)[1]
    assert_operator all_steps(Asobi::Reel.steps(motion), 0)[1], :>, 60
  end

  def test_steps_answer_nil_until_done_then_the_reel_again
    steps = Asobi::Reel.steps(Slide.new(1.0), fps: 4)
    assert_nil steps.step(0)
    refute steps.done?
    reel, = all_steps(steps, 0)
    assert steps.done?
    assert_same reel, steps.step(0)
  end

  def test_steps_keep_one_set_of_notes_for_the_whole_build_and_only_while_working
    motion = NoteTaker.new
    steps = Asobi::Reel.steps(motion, fps: 10)
    steps.step(0) until steps.done?
    assert_equal 10, motion.seen.size
    refute_nil motion.seen.first
    assert(motion.seen.all? { _1.equal?(motion.seen.first) }, "the same notes for every piece")
    assert_nil Thread.current[Asobi::Memo::NOTES], "nothing is left in the thread between pieces"
  end

  def test_steps_inside_memo_during_share_the_outer_notes
    motion = NoteTaker.new
    Asobi::Memo.during do
      outer = Thread.current[Asobi::Memo::NOTES]
      Asobi::Reel.steps(motion, fps: 4).step
      assert(motion.seen.all? { _1.equal?(outer) })
    end
  end

  def test_a_failing_step_leaves_no_notes_behind
    broken = Asobi.motion(1) { |t| t > 0.5 ? raise("boom") : Asobi.circle }
    steps = Asobi::Reel.steps(broken, fps: 10)
    assert_raises(RuntimeError) { steps.step(0) until steps.done? }
    assert_nil Thread.current[Asobi::Memo::NOTES]
  end

  def test_steps_check_their_options_at_once_like_of
    assert_raises(ArgumentError) { Asobi::Reel.steps(Slide.new(1.0), on: :nocolour) }
  end

  # ---- the default renderer (DESIGN.md section 16): Canvas for still pictures -----

  WEB = File.expand_path("../lib/asobi/web", __dir__)

  def test_by_default_a_still_picture_is_a_canvas_reel
    assert_equal :canvas, Asobi::Reel.default_renderer
    reel = Asobi::Reel.of(Asobi.circle(radius: 10), on: :black)
    assert_equal ["canvas", 1, [["circle", 10]], [0, 0, 0, 1]], reel.values_at("asobi", "v", "shapes", "background")
    assert_equal reel, Asobi::Reel.of(Asobi.circle(radius: 10), on: :black, renderer: :canvas)
    assert_nil Asobi::Reel.preview(Asobi.circle(radius: 10)), "a still picture has no first look"
    shown = Asobi::Sketch.run("show circle(radius: 10), on: :black\n", name: "still.rb")
    assert_equal reel.merge("code" => "show circle(radius: 10), on: :black\n"), shown
  ensure
    Asobi::Sketch.forget
  end

  # By default moving and reacting pictures are Canvas reels too (DESIGN.md
  # section 16); renderer: :svg still makes the reels of 0.3.
  def test_by_default_motions_and_reacting_pictures_are_canvas_reels
    motion = Asobi.circle(3).move(right: 20).spin(every: 2)
    whole = Asobi::Reel.of(motion)
    assert_equal "canvas", whole["asobi"]
    assert_equal whole, Asobi::Reel.of(motion, renderer: :canvas)
    assert_equal whole, Asobi::Reel.preview(motion), "words only: the first look is the whole reel"
    assert_equal 60, Asobi::Reel.of(motion, renderer: :svg)["frames"].size
    reacting = [Asobi.circle, Asobi.square.pulse.when_clicked].to_art
    assert_equal Asobi::Reel.of(reacting, renderer: :canvas), Asobi::Reel.of(reacting)
    assert_includes Asobi::Reel.json(Asobi::Reel.of(reacting)), '["react",{"turn":"click"}'
    assert Asobi::Reel.of(reacting, renderer: :svg)["parts"]
    shown = Asobi::Sketch.run("show circle(3).move(right: 20).spin(every: 2)\n", name: "m.rb")
    assert_equal whole.merge("code" => "show circle(3).move(right: 20).spin(every: 2)\n"), shown
  ensure
    Asobi::Sketch.forget
  end

  # renderer: :svg is the reel of 0.3.0, whatever the default.
  def test_renderer_svg_is_the_reel_as_before
    assert_equal({ "frames" => ['<circle r="10"/>'], "fps" => 1, "view" => [-12.0, -12.0, 24.0, 24.0], "background" => "white",
                   "code" => nil, "error" => nil }, Asobi::Reel.of(Asobi.circle(radius: 10), renderer: :svg))
    reel = Asobi::Reel.of(Asobi.circle(radius: 10), on: :black, grain: true, controls: false, renderer: :svg)
    assert_equal %w[frames fps view background code error controls], reel.keys
    assert_equal 1, reel["frames"].size
    assert_includes reel["frames"][0], "<feTurbulence"
    shown = Asobi::Sketch.run("show circle(radius: 10), renderer: :svg\n", name: "svg.rb")
    assert_equal ['<circle r="10"/>'], shown["frames"]
  ensure
    Asobi::Sketch.forget
  end

  # Sliders, switches and the values of a key or of the beat play only on
  # the Canvas renderer (DESIGN.md section 16, "③ の細部"): renderer: :svg
  # teaches :svg_values when such a picture is shown or saved, in English
  # and in Japanese, wherever the part is and before the D13 errors (taking
  # renderer: :svg away is the way for both). 0.3's reactions are SVG reels
  # as before.
  def test_renderer_svg_teaches_about_sliders_switches_and_values_of_keys_and_beats
    size = Asobi.by(:slider, :size)
    star = Asobi.star(radius: 10)
    stage3 = [star.pulse(to: 3).by(size), star.spin(every: 4).when_pressed("1", toggle: true), star.spin.when_clicked(toggle: true),
              star.fade(from: 0, to: 1).by(Asobi.when_pressed("2", toggle: true)), star.pulse.by(Asobi.when_pressed("a")),
              star.pulse.by(Asobi.on_beat(:music)), star.spin.pulse.when_pressed("1", toggle: true),
              [Asobi.circle, star.pulse.by(size)].to_art.spin(every: 2),
              (star.spin(every: 2) + Asobi.circle.pulse(every: 3)).when_pressed("1", toggle: true)]
    text = "Sliders, switches (toggle: true), the bands of a sound (bands:), values from when_pressed and on_beat, " \
           "numbers and sums that follow a value (circle(10 + by(:mouse_x) * 40)), " \
           "beats from outside (bpm on_osc(\"/beat\")), OSC (by(:osc, ...), on_osc) and MIDI (by(:midi, ...), on_midi) " \
           "play only on the Canvas renderer. Leave out renderer: :svg"
    stage3.each do |picture|
      assert_includes assert_raises(ArgumentError) { Asobi::Reel.of(picture, renderer: :svg) }.message, text, picture.inspect
      assert_equal "canvas", Asobi::Reel.of(picture)["asobi"], picture.inspect
    end
    assert_raises(ArgumentError) { Asobi::Reel.preview(stage3[6], renderer: :svg) }
    assert_raises(ArgumentError) { Asobi::Reel.steps(stage3[6], renderer: :svg) }
    in_language(:ja) do
      assert_includes assert_raises(ArgumentError) { Asobi::Reel.of(stage3[0], renderer: :svg) }.message,
                      "つまみ・入切（toggle: true）・音の帯（bands:）・when_pressed と on_beat の値・" \
                      "値に合わせて変わる数と計算（circle(10 + by(:mouse_x) * 40)）・外から来る拍（bpm on_osc(\"/beat\")）・OSC（by(:osc, ...)・on_osc）・" \
                      "MIDI（by(:midi, ...)・on_midi）は " \
                      "Canvas でだけ動きます。renderer: :svg を外してください"
      assert_includes Asobi::Sketch.run("show circle.spin.when_clicked(toggle: true), renderer: :svg\n", name: "s.rb")["error"],
                      "Canvas でだけ動きます"
    end
    assert_includes Asobi::Sketch.run("show circle.pulse.by(by(:slider, :size)), renderer: :svg\n", name: "s.rb")["error"], text
    Dir.mktmpdir do |dir|
      path = File.join(dir, "x.html")
      assert_includes assert_raises(ArgumentError) { stage3[3].save(path, renderer: :svg) }.message, text
      refute File.exist?(path)
      assert_includes Asobi::Sketch.run("circle.pulse.by(on_beat).save(#{path.inspect}, renderer: :svg)\n", name: "s.rb")["error"], text
      stage3[3].save(path)
      assert_includes File.read(path, encoding: "UTF-8"), '"toggles":["2"]', "the Canvas reel plays it"
    end
    [star.spin.when_pressed("a"), star.pulse.on_beat, star.pulse.by(:mouse_x), star.pulse.when_clicked, star.spin.while_hovered,
     star.pulse.by(:mic, :low)].each do |picture|
      assert Asobi::Reel.of(picture, renderer: :svg)["parts"], picture.inspect
    end
  ensure
    Asobi::Sketch.forget
  end

  # OSC plays only on the Canvas renderer too (DESIGN.md section 17): a
  # value (by(:osc), with in:, on_osc as a value) and on_osc after a motion,
  # alone or leaving words on the page clock, teach :svg_values with
  # renderer: :svg, in English and in Japanese. Saved as .svg, each part is
  # at rest, as the same picture with one of 0.3's reactions saves it.
  def test_renderer_svg_teaches_about_osc_and_a_saved_svg_draws_it_at_rest
    star = Asobi.star(radius: 10)
    osc = [star.pulse(to: 3).by(Asobi.by(:osc, "/bass")), star.pulse.by(Asobi.by(:osc, "/note", in: 0..127)),
           star.pulse.by(Asobi.on_osc("/kick")), star.flash.on_osc("/kick"), star.flash.on_osc("/kick").sounding(:kick),
           star.spin.pulse.on_osc("/hat"), star.spin.pulse.by(:osc, "/bass"), [Asobi.circle, star.flash.on_osc("/k")].to_art.spin(every: 2)]
    message = Asobi::Messages.text(:svg_values)
    osc.each do |picture|
      assert_equal message, assert_raises(ArgumentError) { Asobi::Reel.of(picture, renderer: :svg) }.message, picture.inspect
      assert_equal "canvas", Asobi::Reel.of(picture)["asobi"], picture.inspect
    end
    assert_raises(ArgumentError) { Asobi::Reel.preview(osc[5], renderer: :svg) }
    in_language(:ja) do
      assert_includes assert_raises(ArgumentError) { Asobi::Reel.of(osc[3], renderer: :svg) }.message,
                      "OSC（by(:osc, ...)・on_osc）・MIDI（by(:midi, ...)・on_midi）は Canvas でだけ動きます。"
    end
    assert_includes Asobi::Sketch.run(%(show circle.flash.on_osc("/kick"), renderer: :svg\n), name: "s.rb")["error"], message
    {
      star.pulse(to: 3).by(Asobi.by(:osc, "/bass")) => star.pulse(to: 3).by(:mouse_x),
      star.pulse(to: 3).by(Asobi.on_osc("/kick")) => star.pulse(to: 3).by(:mouse_x),
      star.flash.on_osc("/kick").sounding(:kick) => star.flash.on_beat
    }.each do |picture, before|
      assert_equal before.to_svg, picture.to_svg, picture.inspect
    end
  ensure
    Asobi::Sketch.forget
  end

  # Saved as .svg, a picture with sliders, switches and values of a key or
  # of the beat is a pure vector, as before: each part at rest, exactly as
  # the same picture with one of 0.3's reactions saves it.
  def test_a_saved_svg_draws_sliders_switches_and_values_at_rest
    star = Asobi.star(radius: 10).colored(:gold)
    rest = Asobi.circle(4).colored(:teal)
    pairs = [[star.pulse(to: 3).by(Asobi.by(:slider, :size)), star.pulse(to: 3).by(:mouse_x)],
             [star.spin(every: 4).when_pressed("1", toggle: true), star.spin(every: 4).when_pressed("1")],
             [star.spin.when_clicked(toggle: true), star.spin.when_clicked],
             [star.fade(from: 0, to: 1).by(Asobi.when_pressed("2", toggle: true)), star.fade(from: 0, to: 1).by(:mouse_y)],
             [star.pulse.by(Asobi.when_pressed("a")), star.pulse.by(:mouse_x)],
             [star.pulse.by(Asobi.on_beat), star.pulse.by(:mic)]]
    Dir.mktmpdir do |dir|
      new_path = File.join(dir, "new.svg")
      old_path = File.join(dir, "old.svg")
      pairs.each do |stage3, before|
        [stage3, rest + stage3].zip([before, rest + before]).each do |a, b|
          a.save(new_path)
          b.save(old_path)
          svg = File.read(new_path, encoding: "UTF-8")
          assert_equal File.read(old_path, encoding: "UTF-8"), svg, a.inspect
          assert svg.start_with?("<svg"), a.inspect
          refute_match(/<script|asobi-part/, svg)
        end
      end
    end
  ensure
    Asobi::Sketch.forget
  end

  # Stage 5's words (DESIGN.md section 16, "⑤ の細部" and D13): saved as
  # .svg, a picture is at rest, exactly as without them (every ease starts
  # at 0, three colours at the first, a pulse across and down at its own
  # size); the SVG renderer's frames are at(t)'s.
  def test_stage_5_s_words_save_their_picture_at_rest_and_play_as_at_does
    star = Asobi.star(radius: 10).colored(:gold)
    bar = Asobi.rect(6, 40).colored(:hotpink)
    pairs = [[star.spin(beats: 8, ease: :snap).when_clicked, star.spin(beats: 8).when_clicked],
             [star.pulse(to: 1.6, ease: :bounce).by(:mouse_x), star.pulse(to: 1.6).by(:mouse_x)],
             [star.sway(by: 10, ease: :bounce).when_clicked, star.sway(by: 10).when_clicked]]
    pairs << [star.shift_color(:magenta, :cyan, :gold).when_clicked, star.shift_color(:magenta, :cyan).when_clicked]
    Dir.mktmpdir do |dir|
      new_path = File.join(dir, "new.svg")
      old_path = File.join(dir, "old.svg")
      pairs.each do |stage5, before|
        stage5.save(new_path)
        before.save(old_path)
        assert_equal File.read(old_path, encoding: "UTF-8"), File.read(new_path, encoding: "UTF-8"), stage5.inspect
      end
      bar.pulse(height: 4, from: :bottom).when_clicked.save(new_path)
      svg = File.read(new_path, encoding: "UTF-8")
      assert svg.start_with?("<svg"), "a pure vector"
      assert svg.end_with?(%(<g fill="hotpink"><rect x="-3" y="-20" width="6" height="40"/></g></svg>\n)), "the bar at rest"
      refute_match(/<script|transform/, svg)
    end
    motions = [star.spin(every: 2, ease: :snap), star.sway(by: 20, ease: :bounce)]
    motions << star.shift_color(:magenta, :cyan, :gold, every: 3)
    motions << bar.pulse(height: 4, from: :bottom, ease: :bounce)
    motions.each do |motion|
      reel = Asobi::Reel.of(motion, renderer: :svg)
      assert_equal motion.frames(fps: reel["fps"]).map(&:svg).to_a, reel["frames"]
    end
  ensure
    Asobi::Sketch.forget
  end

  # A saved page of a Canvas reel brings the check and the painter; the page
  # of an SVG reel is 0.3.0's, byte for byte (only the player in it is newer).
  def test_a_saved_still_picture_has_the_check_the_painter_and_the_canvas_reel
    Dir.mktmpdir do |dir|
      path = File.join(dir, "x.html")
      Asobi.circle(radius: 10).colored(:gold).save(path)
      page = File.read(path, encoding: "UTF-8")
      reel = Asobi::Reel.of(Asobi.circle(radius: 10).colored(:gold))
      scripts = %w[player.js check.js paint.js].map { File.read(File.join(WEB, _1), encoding: "UTF-8") }
      scripts.each { assert_includes page, "<script>#{_1}</script>\n" }
      assert_operator page.index(scripts[2]), :<, page.rindex("AsobiPlayer.mount("), "the painter is there before the reel"
      assert_includes page, "AsobiPlayer.mount(document.getElementById(\"stage\")).update(#{Asobi::Reel.script_json(reel)});"
      assert_equal 4, page.scan("<script>").size
      assert_equal 4, page.scan(%r{</script}i).size, "no other end of a script"
      scripts.drop(1).each { refute_match(/<!--|<script/i, _1, "nothing that changes how a page reads a script") }
    end
  end

  # So does the saved page of a moving picture (words only, or with frames)
  # and of a picture with a reacting part: by default they are Canvas reels
  # too.
  def test_a_saved_moving_or_reacting_picture_has_the_painter_and_its_canvas_reel
    painter = File.read(File.join(WEB, "paint.js"), encoding: "UTF-8")
    Dir.mktmpdir do |dir|
      path = File.join(dir, "x.html")
      [Asobi.circle(radius: 3).move(right: 10).spin(every: 2), Asobi.circle.animate(1) { |c, t| c.scale(1 + t) },
       [Asobi.circle, Asobi.square.pulse.when_clicked].to_art].each do |thing|
        thing.save(path)
        page = File.read(path, encoding: "UTF-8")
        reel = Asobi::Reel.of(thing)
        assert_equal "canvas", reel["asobi"]
        assert_includes page, "<script>#{painter}</script>\n"
        assert_includes page, "AsobiPlayer.mount(document.getElementById(\"stage\")).update(#{Asobi::Reel.script_json(reel)});"
      end
    end
  end

  def test_the_page_of_an_svg_reel_is_as_it_always_was
    reel = Asobi::Reel.of(Asobi.circle(radius: 3), renderer: :svg)
    page = <<~HTML
      <!doctype html>
      <html>
      <head>
      <meta charset="utf-8">
      <meta name="viewport" content="width=device-width, initial-scale=1">
      <title>a &lt;b&gt; title</title>
      <style>
        html, body { margin: 0; height: 100%; overflow: hidden; }
        #stage { position: fixed; inset: 0; }
      </style>
      </head>
      <body>
      <div id="stage"></div>
      <script>#{Asobi::Reel.player_js}</script>
      <script>
        AsobiPlayer.mount(document.getElementById("stage")).update(#{JSON.generate(reel).gsub("<", "\\u003c")});
      </script>
      </body>
      </html>
    HTML
    assert_equal page, Asobi::Reel.html(Asobi.circle(radius: 3), title: "a <b> title", renderer: :svg)
    assert_equal page, Asobi::Reel.html(reel, title: "a <b> title")
    Dir.mktmpdir do |dir|
      path = File.join(dir, "m.html")
      Asobi.circle.spin.save(path, renderer: :svg)
      refute_includes File.read(path, encoding: "UTF-8"), File.read(File.join(WEB, "paint.js"), encoding: "UTF-8"),
                      "the page of a motion's SVG reel has no painter"
    end
  end

  # The bands of a sound (by(:music, bands: n)) play only on the Canvas
  # renderer too: :svg_values, whichever way the band is written.
  def test_renderer_svg_teaches_about_the_bands_of_a_sound
    star = Asobi.star(radius: 10)
    band = Asobi.by(:music, bands: 8)[2]
    bars = [star.pulse(to: 3).by(band), star.spin.pulse.by(band), Asobi.by(:mic, bands: 4).map { star.fade(from: 0, to: 1).by(_1) }.to_art,
            (star.spin(every: 2) + Asobi.circle.pulse(every: 2)).by(band)]
    bars.each do |picture|
      e = assert_raises(ArgumentError) { Asobi::Reel.of(picture, renderer: :svg) }
      assert_equal Asobi::Messages.text(:svg_values), e.message, picture.inspect
      assert_includes e.message, "the bands of a sound (bands:)"
      assert_equal "canvas", Asobi::Reel.of(picture)["asobi"]
    end
    in_language(:ja) do
      assert_includes assert_raises(ArgumentError) { Asobi::Reel.of(bars[0], renderer: :svg) }.message, "音の帯（bands:）"
    end
    assert_includes Asobi::Sketch.run("show circle.pulse.by(by(:music, bands: 4).first), renderer: :svg\n", name: "s.rb")["error"],
                    "the bands of a sound (bands:)"
    Dir.mktmpdir do |dir|
      path = File.join(dir, "x.html")
      assert_raises(ArgumentError) { bars[0].save(path, renderer: :svg) }
      refute File.exist?(path)
      bars[0].save(path)
      assert_includes File.read(path, encoding: "UTF-8"), '"bands":8'
    end
    refute_nil Asobi::Reel.of(star.pulse.by(:music, :low), renderer: :svg), "a sound's part is 0.3's, on SVG as before"
  ensure
    Asobi::Sketch.forget
  end
end
