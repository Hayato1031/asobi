# frozen_string_literal: true

require_relative "test_helper"
require "yaml"
require "json"
require "tmpdir"
require "fileutils"
require "digest"

# The documentation must not rot: every code example in the data files, in
# the examples/ folder and in the two READMEs is run for real.
module DocsHelper
  ROOT = File.expand_path("..", __dir__)
  DATA = File.join(ROOT, "site", "data")
  GROUPS = %w[shapes combine change color effect arrange to_art motion react show].freeze
  # The one song the website ships (as assets/beat.wav): play "beat.wav" works
  # in every documented example, as it does on the site and in the playground.
  SONG = File.join(ROOT, "examples", "reactions", "beat.wav")
  # The sample photo and logo of the website (assets/): image "marbles.jpg" and
  # image "logo.svg" work in every documented example. The site writes its logo
  # itself; here a small flower stands in for it.
  PHOTO = File.join(ROOT, "examples", "reactions", "marbles.jpg")
  LOGO = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10"><circle cx="5" cy="5" r="4"/></svg>'

  module_function

  def data(name) = YAML.safe_load_file(File.join(DATA, "#{name}.yml"), permitted_classes: [], aliases: false)

  def read(path) = File.read(path, encoding: "UTF-8")

  # Runs a sketch the way the live view does and answers its Reel (a Hash).
  # The sketch runs in a scratch folder, so a save inside it leaves no mess.
  # beat.wav lies next to it, so play "beat.wav" works as on the site.
  # With the default renderer, as the site, the live view and the
  # playground run it: a Canvas reel (DESIGN.md section 16).
  def run(code)
    Dir.mktmpdir("asobi-docs") do |dir|
      FileUtils.cp([SONG, PHOTO], dir)
      File.write(File.join(dir, "logo.svg"), LOGO)
      path = File.join(dir, "sketch.rb")
      File.write(path, %(require "asobi"\n#{code}), encoding: "UTF-8")
      Dir.chdir(dir) { Asobi::Sketch.evaluate(path) }
    end
  end

  # Does the sketch that just ran show a motion (something that moves on
  # the clock, as the site's pages count it)?
  def moving?
    thing = Asobi::Sketch.shown&.thing
    Asobi::Reel.motion?(thing) && thing.every.positive?
  end

  def ruby_blocks(markdown) = markdown.scan(/^```ruby\n(.*?)^```/m).flatten
end

module DocsAssertions
  def assert_texts(value, where)
    assert_kind_of Hash, value, "#{where} must be a map with en and ja"
    assert_equal %w[en ja], value.keys.sort, "#{where} must have exactly en and ja"
    %w[en ja].each do |lang|
      assert_kind_of String, value[lang], "#{where}.#{lang} must be a string"
      refute_empty value[lang].strip, "#{where}.#{lang} must not be empty"
    end
  end

  def assert_code(code, where)
    assert_kind_of String, code, "#{where} must be code"
    refute_empty code.strip, "#{where} must not be empty"
    refute_match(/^\s*require ["']asobi["']/, code, "#{where}: leave out the require line")
    assert_match(/\bshow\b/, code.lines.reject { _1.strip.start_with?("#") }.join, "#{where} must call show")
  end

  # The site stops its build at a Canvas reel bigger than this, so a
  # documented example must fit.
  MAX_REEL_BYTES = 1_500_000

  # Runs +code+ as the site does and answers its Canvas reel.
  def assert_runs(code, where)
    reel = DocsHelper.run(code)
    assert_nil reel["error"], "#{where} failed:\n#{reel["error"]}\n--- code ---\n#{code}"
    assert_equal "canvas", reel["asobi"], "#{where} must make a Canvas reel"
    # A Canvas scene can be nested deeper than JSON.generate's default 100.
    bytes = Asobi::Reel.json(reel).bytesize
    assert_operator bytes, :<=, MAX_REEL_BYTES,
                    "#{where} makes a #{bytes} byte reel; shorten `every` or use fewer shapes\n#{code}"
    reel
  end
end

class DocsTest < Minitest::Test
  include DocsAssertions

  WORDS = DocsHelper.data("words")
  GUIDE = DocsHelper.data("guide")
  EXAMPLES = DocsHelper.data("examples")
  COMMUNITY = DocsHelper.data("community")
  HOME = DocsHelper.data("home")

  # ---------------------------------------------------------------- schema

  def test_words_schema
    assert_kind_of Array, WORDS
    refute_empty WORDS
    names = WORDS.map { _1["word"] }
    assert_equal names.uniq, names, "words must be unique: #{names.tally.select { |_, n| n > 1 }.keys}"

    WORDS.each do |entry|
      where = "words.yml #{entry["word"].inspect}"
      assert_kind_of String, entry["word"], "#{where}: word must be a string (quote on, y, n ...)"
      assert_includes DocsHelper::GROUPS, entry["group"], "#{where}: bad group"
      assert_kind_of String, entry["signature"], "#{where}: signature"
      refute_empty entry["signature"].strip, "#{where}: signature"
      assert_texts entry["summary"], "#{where} summary"
      assert_texts entry["details"], "#{where} details" if entry.key?("details")
      refute_empty Array(entry["examples"]), "#{where} needs at least one example"
      entry["examples"].each_with_index do |ex, i|
        assert_code ex["code"], "#{where} example #{i + 1}"
        assert_texts ex["caption"], "#{where} example #{i + 1} caption" if ex.key?("caption")
      end
      Array(entry["see"]).each do |other|
        assert_includes names, other, "#{where}: see #{other.inspect} is not a word in words.yml"
        refute_equal entry["word"], other, "#{where}: see points to itself"
      end
      assert_equal %w[word group signature summary details examples see].select { entry.key?(_1) }.sort,
                   entry.keys.sort, "#{where}: unknown keys"
    end
  end

  def test_every_group_has_words
    assert_equal DocsHelper::GROUPS.sort, WORDS.map { _1["group"] }.uniq.sort
  end

  def test_the_words_of_the_library_are_all_documented
    documented = WORDS.map { _1["word"] }
    # Words a sketch author uses, as named in DESIGN.md sections 4 to 9.
    expected = %w[circle ellipse rect square triangle polygon star line text path arc wave ring heart petal
                  space nothing image hsl noise
                  on under + repeat * beside above
                  move rotate scale mirror flip
                  colored outlined stroke opacity kaleidoscope
                  in_row in_column in_grid in_ring in_fan in_spiral scattered change_each
                  to_art
                  spin pulse sway orbit fade flash bounce drift shift_color one_by_one animate at bpm beats
                  when_clicked while_hovered when_hovered when_pressed on_beat by sounding play sending send_osc
                  show save]
    # The screen effects of show (section 16, D3: crt: chromatic: glitch:
    # pixelated: feedback:), each with an entry of its own, named as written
    # (crt: true), so that the live view's tint list stays the library's.
    expected += Asobi::Screen::EFFECTS.map { "#{_1}:" }
    assert_empty expected - documented, "words with no entry in words.yml"
  end

  # The reference shows the words of 0.4.0 at work: a knob and the bands in
  # by, a switch in when_pressed and when_clicked, and each screen effect in
  # its own entry. Each example's Canvas reel carries what it shows.
  def test_the_new_words_are_shown_at_work
    reels = lambda do |word|
      WORDS.find { _1["word"] == word }["examples"].map { DocsHelper.run(_1["code"]) }
    ensure
      Asobi::Sketch.forget
    end
    by = reels.("by")
    assert(by.any? { _1.dig("values", "sliders")&.include?("size") }, "by shows a knob")
    assert(by.any? { _1.dig("values", "bands") }, "by shows the bands")
    %w[when_pressed when_clicked].each do |word|
      codes = WORDS.find { _1["word"] == word }["examples"].map { _1["code"] }
      assert(codes.any? { _1.include?("toggle: true") }, "#{word} shows a switch")
    end
    assert(reels.("when_pressed").any? { _1.dig("values", "toggles")&.include?("2") }, "when_pressed shows a switch as a value")
    Asobi::Screen::EFFECTS.each do |effect|
      reels.("#{effect}:").each do |reel|
        assert_includes reel["screen"]&.keys.to_a, effect.to_s, "the examples of #{effect}: use #{effect}:"
      end
    end
  end

  # A gap follows a beat from outside only where its motion does.
  def test_a_gap_in_beats_is_shown_with_a_motion_in_beats
    %w[one_by_one trail].each do |word|
      WORDS.find { _1["word"] == word }["details"].each do |lang, text|
        line = text[/`(dots?\.[^`]*gap: beats[^`]*)`/, 1]
        refute_nil line, "#{word} (#{lang})"
        reel = JSON.generate(DocsHelper.run("bpm when_pressed(\"t\")\ndot = circle(5)\ndots = dot.repeat(3).in_row\nshow #{line}"))
        assert_equal ['"every":{"beats"'], reel.scan(/"every":(?:\{"beats"|[\d.]+)/).uniq, "#{word} (#{lang})"
      end
    end
  ensure
    Asobi::Sketch.forget
  end

  # Until Esc is pressed, the keys C and F are letters in the sketch.
  def test_the_tutorial_stops_writing_before_it_presses_other_keys
    %w[en ja].each do |lang|
      text = File.read(File.expand_path("../site/data/learn/live-coding/#{lang}.md", __dir__), encoding: "UTF-8")
      assert_match(/`Ctrl\+Enter`.*`Esc`.*`C`.*`F`/, text.lines.find { _1.include?("`⌘+Enter`") }, lang)
    end
  end

  def test_guide_schema
    assert_kind_of Array, GUIDE
    assert_operator GUIDE.size, :>=, 8
    assert_operator GUIDE.size, :<=, 16
    ids = GUIDE.map { _1["id"] }
    assert_equal ids.uniq, ids, "guide ids must be unique"
    names = WORDS.map { _1["word"] }

    GUIDE.each do |chapter|
      where = "guide.yml #{chapter["id"].inspect}"
      assert_match(/\A[a-z][a-z_]*\z/, chapter["id"], "#{where}: id")
      assert_texts chapter["title"], "#{where} title"
      refute_empty Array(chapter["steps"]), "#{where} needs steps"
      chapter["steps"].each_with_index do |step, i|
        assert_texts step["text"], "#{where} step #{i + 1} text"
        assert_code step["code"], "#{where} step #{i + 1} code" if step.key?("code")
        Array(step["words"]).each do |word|
          assert_includes names, word, "#{where} step #{i + 1}: words has #{word.inspect}, which is not in words.yml"
        end
      end
    end
  end

  # The two chapters of 0.4.0 (DESIGN.md section 16, D8): the screen
  # effects right after "Make it glow", the knobs, switches and keys right
  # after "Show it live, and record it".
  def test_the_new_chapters_follow_the_ones_they_build_on
    ids = GUIDE.map { _1["id"] }
    assert_equal ids.index("glow") + 1, ids.index("screen"), "the chapter on screen effects comes after glow"
    assert_equal ids.index("live") + 1, ids.index("controls"), "the chapter on knobs and switches comes after live"
    assert_equal "own_class", ids.last
  end

  # Two lines the guide and the reference both say, in both languages
  # (section 16, "③ の細部"): a value inside a class (and with asobi/pure)
  # is Asobi.by, and knobs show even with controls: false.
  def test_the_guide_and_the_reference_say_the_two_lines_of_stage_3
    chapter = ->(id) { GUIDE.find { _1["id"] == id }["steps"].map { _1["text"] } }
    entry = ->(word) { [WORDS.find { _1["word"] == word }["details"]] }
    knob = { "en" => "knob", "ja" => "つまみ" }
    %w[en ja].each do |lang|
      [chapter.("own_class"), entry.("by")].each do |texts|
        assert(texts.any? { _1[lang].include?("Asobi.by(") }, "#{lang}: say that a value in a class is Asobi.by(...)")
      end
      [chapter.("controls"), entry.("show")].each do |texts|
        paragraphs = texts.flat_map { _1[lang].split(/\n\s*\n/) }
        assert(paragraphs.any? { _1.include?("controls: false") && _1.include?(knob[lang]) },
               "#{lang}: say that knobs show even with controls: false")
      end
    end
  end

  def test_examples_schema
    assert_kind_of Array, EXAMPLES
    assert_operator EXAMPLES.size, :>=, 8
    assert_operator EXAMPLES.size, :<=, 27
    ids = EXAMPLES.map { _1["id"] }
    assert_equal ids.uniq, ids, "example ids must be unique"

    EXAMPLES.each do |ex|
      where = "examples.yml #{ex["id"].inspect}"
      assert_match(/\A[a-z][a-z_]*\z/, ex["id"], "#{where}: id")
      assert_texts ex["title"], "#{where} title"
      assert_texts ex["text"], "#{where} text" if ex.key?("text")
      assert_code ex["code"], where
    end
  end

  # "Made with asobi": pieces people sent. The site's build checks them in
  # full (site/build.rb: Content and its Tripwire); this is the schema.
  def test_community_schema
    assert_kind_of Array, COMMUNITY
    ids = COMMUNITY.map { _1["id"] }
    assert_equal ids.uniq, ids, "community ids must be unique"
    assert_empty ids & EXAMPLES.map { _1["id"] }, "a community id must not be an id of examples.yml (they share one page)"

    COMMUNITY.each do |piece|
      where = "community.yml #{piece["id"].inspect}"
      assert_match(/\A[a-z0-9_]+\z/, piece["id"], "#{where}: id")
      assert_kind_of Hash, piece["title"], "#{where} title"
      assert(%w[en ja].any? { piece["title"][_1].is_a?(String) && !piece["title"][_1].strip.empty? }, "#{where} title needs en or ja")
      assert_kind_of String, piece["author"], "#{where} author"
      refute_empty piece["author"].strip, "#{where} author"
      if piece.key?("author_url")
        require_relative "../site/build"
        assert AsobiSite.https_url?(piece["author_url"]), "#{where} author_url"
      end
      assert_kind_of Integer, piece["issue"], "#{where} issue" if piece.key?("issue")
      assert_code piece["code"], where
    end
  end

  # Someone else's code never runs here (nor in the site's build): each
  # piece's picture is its data file, checked as the build checks it.
  def test_community_pieces_have_their_checked_pictures_and_none_runs
    return if COMMUNITY.empty? # nothing sent yet

    require_relative "../site/build"
    skip "node is not installed (community pictures are checked with it)" unless AsobiSite.node
    content = AsobiSite::Content.new(DocsHelper::DATA)
    pictures = AsobiSite::CommunityPictures.read(DocsHelper::DATA, content.community)
    assert_equal content.community.map { _1["id"] }, pictures.keys
  end

  def test_home_schema
    assert_texts HOME["tagline"], "home.yml tagline"
    assert_operator HOME["philosophy"].size, :>=, 2
    assert_operator HOME["philosophy"].size, :<=, 4
    HOME["philosophy"].each_with_index { |line, i| assert_texts line, "home.yml philosophy #{i + 1}" }
    assert_code HOME["hero_code"], "home.yml hero_code"
    assert_operator HOME["hero_code"].lines.count { !_1.strip.empty? }, :<=, 6, "hero_code is at most 6 lines"
    assert_texts HOME["install"], "home.yml install"
  end

  # ------------------------------------------------------------- the code

  WORDS.each do |entry|
    entry["examples"].each_with_index do |ex, i|
      define_method("test_runs_word_#{entry["word"]}_#{i + 1}") do
        assert_runs ex["code"], "words.yml #{entry["word"].inspect} example #{i + 1}"
      end
    end
  end

  GUIDE.each do |chapter|
    chapter["steps"].each_with_index do |step, i|
      next unless step["code"]

      define_method("test_runs_guide_#{chapter["id"]}_#{i + 1}") do
        assert_runs step["code"], "guide.yml #{chapter["id"].inspect} step #{i + 1}"
      end
    end
  end

  EXAMPLES.each do |ex|
    define_method("test_runs_gallery_#{ex["id"]}") { assert_runs ex["code"], "examples.yml #{ex["id"].inspect}" }
  end

  def test_gallery_stays_short
    EXAMPLES.each do |ex|
      lines = ex["code"].lines.count { !_1.strip.empty? }
      assert_operator lines, :<=, 14, "examples.yml #{ex["id"].inspect} is #{lines} lines"
    end
  end

  # The Sonic Pi page's two programs for the other way round (asobi sends):
  # the sketch is written with its require line, as it is pasted into a file.
  def test_the_sonic_pi_pages_own_programs_match
    programs = DocsHelper.data("sonic_pi").dig("back", "programs")
    reel = assert_runs(programs["art"].delete_prefix(%(require "asobi"\n)), "sonic_pi.yml back art")
    assert_equal [["/step"]], JSON.parse(Asobi::Reel.json(reel))["sends"]
    assert_equal ["/kick"], reel.dig("values", "osc")
    assert_includes programs["sound"], %(sync "/osc*/step")
    assert_includes programs["sound"], %(osc "/kick")
    assert_includes programs["sound"], %(use_osc "127.0.0.1", 4568)
  end

  # The picture that follows Sonic Pi's tempo. use_bpm is inside the loop: written above it, a new
  # number does not change the loop that is playing already.
  def test_the_sonic_pi_pages_tempo_programs_match
    programs = DocsHelper.data("sonic_pi").dig("tempo", "programs")
    reel = assert_runs(programs["art"].delete_prefix(%(require "asobi"\n)), "sonic_pi.yml tempo art")
    assert_equal({ "bpm" => 120.0, "osc" => "/beat" }, reel["tempo"].slice("bpm", "osc"))
    loop_code = programs["sound"][/^live_loop :beat do\n.*?^end$/m]
    assert_includes loop_code, %(  use_bpm 120\n  osc "/beat", tick\n)
    assert_equal 1.0, loop_code.scan(/sleep ([\d.]+)/).flatten.sum(&:to_f), "one time round is one beat"
    assert_includes programs["sound"], %(use_osc "127.0.0.1", 4568)
    change = DocsHelper.data("sonic_pi").dig("tempo", "steps").find { _1["id"] == "change" }
    change["text"].each_value { assert_equal ["use_bpm 120", "use_bpm 140"], _1.scan(/use_bpm \d+/) }
  end

  # The word to change on the full screen is in every picture of the page, whichever is running.
  def test_the_sonic_pi_pages_word_to_change_is_in_every_picture
    words = DocsHelper.data("sonic_pi")
    drums = File.read(File.join(DocsHelper::ROOT, "examples/reactions/drums.rb"), encoding: "UTF-8")
    from, to = words.dig("perform", "steps").find { _1["id"] == "change" }["text"]["en"].scan(/`:(\w+)`/).flatten
    [drums, words.dig("tempo", "programs", "art"), words.dig("back", "programs", "art")].each do |code|
      assert_equal 1, code.scan(":#{from}").size, code
      assert_runs code.sub(":#{from}", ":#{to}").sub(%(require "asobi"\n), ""), "sonic_pi.yml with :#{to}"
    end
  end

  # What the MIDI page says to write: the ribbon with other numbers, the rows of its table, its example.
  def test_the_midi_pages_code_runs
    ribbon = File.read(File.join(DocsHelper::ROOT, "examples/reactions/ribbon.rb"), encoding: "UTF-8").sub(%(require "asobi"\n), "")
    assert_equal 4, ribbon.sub(/\A.*?^bend/m, "bend").lines.take_while { !_1.start_with?("bpm") }.size, "the first four lines have the numbers"
    one_knob = ribbon.gsub(/cc: 2[123]\)/, "cc: 74)").gsub("note: 36)", "note: 40)")
    assert_equal %w[cc:74 note:40], assert_runs(one_knob, "ribbon.rb with one knob").dig("values", "midi").sort
    own = DocsHelper.data("midi")["own"]
    assert_equal %w[cc:21 note:36], assert_runs(own["example"], "midi.yml example").dig("values", "midi").sort
    own["rows"].map { _1["art"] }.each do |code|
      sketch = code.start_with?("bpm") ? "#{code}\nshow star.spin(beats: 8)" : "show star.scale(1 + #{code} * 2)"
      assert_runs sketch, "midi.yml #{code}"
    end
  end

  def test_runs_home_hero_code
    assert_runs HOME["hero_code"], "home.yml hero_code"
  end

  # ------------------------------------------------------------ examples/

  def test_example_files_match_the_gallery
    files = Dir[File.join(DocsHelper::ROOT, "examples", "*.rb")].map { File.basename(_1, ".rb") }.sort
    assert_equal EXAMPLES.map { _1["id"] }.sort, files, "examples/*.rb and examples.yml must list the same pieces"
  end

  Dir[File.join(DocsHelper::ROOT, "examples", "*.rb")].sort.each do |path|
    id = File.basename(path, ".rb")
    define_method("test_runs_example_file_#{id}") do
      source = DocsHelper.read(path)
      assert_match(/^require "asobi"$/, source, "#{id}.rb must start with require \"asobi\"")
      assert_match(/^#/, source, "#{id}.rb needs a comment line")
      gallery = EXAMPLES.find { _1["id"] == id }
      refute_nil gallery, "examples/#{id}.rb is not in examples.yml"
      assert_includes source, gallery["code"], "examples/#{id}.rb differs from its code in examples.yml"
      assert_runs source.sub(/^require "asobi"\n/, ""), "examples/#{id}.rb"
    end
  end

  # ------------------------------------------------------- examples/reactions
  # Pieces that react (and make sound). They run where they are, so that a
  # play "beat.wav" finds the file next to them. Like the showcase, the
  # reel size limit does not apply; they only have to run.

  REACTIONS = Dir[File.join(DocsHelper::ROOT, "examples", "reactions", "*.rb")].sort

  # What reacts in a Canvas reel (what you get when you run one of these):
  # the fields of each react node (turn, key, from, what, sound, note),
  # wherever it is drawn.
  def reacts(reel)
    found = []
    look = lambda do |node|
      next unless node.is_a?(Array)

      found << node[1] if node[0] == "react" && node[1].is_a?(Hash)
      node.each { look.call(_1) }
    end
    reel.values_at("scene", "shared", "frames").each { look.call(_1) }
    found
  end

  REACTIONS.each do |path|
    id = File.basename(path, ".rb")
    define_method("test_runs_reactions_file_#{id}") do
      source = DocsHelper.read(path)
      assert_match(/\Arequire "asobi"$/, source, "reactions/#{id}.rb must start with require \"asobi\"")
      assert_match(/^#/, source, "reactions/#{id}.rb needs a comment line")
      reel = Dir.chdir(Dir.tmpdir) { Asobi::Sketch.evaluate(path) }
      assert_nil reel["error"], "reactions/#{id}.rb failed:\n#{reel["error"]}"
      assert_equal "canvas", reel["asobi"]
      refute_empty reacts(reel), "reactions/#{id}.rb must react"
    ensure
      Asobi::Sketch.forget
    end
  end

  def test_the_instrument_makes_notes_and_named_sounds
    reel = Asobi::Sketch.evaluate(File.join(DocsHelper::ROOT, "examples", "reactions", "instrument.rb"))
    parts = reacts(reel)
    assert_equal %w[bell clap hat kick pop snare], parts.filter_map { _1["sound"] }.uniq.sort
    assert_equal [60, 62, 64, 65, 67, 69, 71, 72], parts.filter_map { _1["note"] }
    assert parts.any? { _1["turn"] == "key" && _1["sound"] }, "keys make sounds too"
  ensure
    Asobi::Sketch.forget
  end

  def test_the_music_vj_plays_its_beat
    reel = Asobi::Sketch.evaluate(File.join(DocsHelper::ROOT, "examples", "reactions", "music_vj.rb"))
    beat = File.join(DocsHelper::ROOT, "examples", "reactions", "beat.wav")
    assert_equal({ "id" => Digest::SHA256.file(beat).hexdigest[0, 12], "src" => "/song/#{reel["song"]["id"]}" }, reel["song"])
    assert_equal false, reel["controls"]
    assert_equal [0, 0, 0, 1], reel["background"], "black"
    turns = reacts(reel).map { _1.slice("turn", "from", "what") }
    assert_includes turns, { "turn" => "value", "from" => "music", "what" => "low" }
    assert_includes turns, { "turn" => "beat", "from" => "music" }
  ensure
    Asobi::Sketch.forget
  end

  # The loop music_vj.rb plays: small, and exactly 8 beats at 120 BPM so it
  # loops without a bump.
  def test_beat_wav_is_a_small_clean_loop
    data = File.binread(File.join(DocsHelper::ROOT, "examples", "reactions", "beat.wav"))
    assert_operator data.bytesize, :<=, 400_000
    riff, _, wave, fmt, _, format, channels, rate, _, _, bits, chunk, length = data.unpack("a4Va4a4VvvVVvva4V")
    assert_equal %w[RIFF WAVE fmt\  data], [riff, wave, fmt, chunk]
    assert_equal [1, 1, 22_050, 16], [format, channels, rate, bits], "PCM, mono, 22050 Hz, 16 bit"
    samples = data.byteslice(44, length).unpack("s<*")
    assert_equal 8 * 0.5 * 22_050, samples.size, "8 beats of half a second"
    assert_operator samples.first.abs + samples.last.abs, :<, 300, "quiet at both ends, so the loop does not click"
  end

  # -------------------------------------------------------------- READMEs

  README = File.join(DocsHelper::ROOT, "README.md")
  README_JA = File.join(DocsHelper::ROOT, "README.ja.md")

  def test_readmes_link_to_each_other
    assert_includes DocsHelper.read(README).lines.first(6).join, "README.ja.md"
    assert_includes DocsHelper.read(README_JA).lines.first(6).join, "README.md"
  end

  def test_readmes_have_the_same_number_of_ruby_blocks
    en = DocsHelper.ruby_blocks(DocsHelper.read(README))
    ja = DocsHelper.ruby_blocks(DocsHelper.read(README_JA))
    assert_operator en.size, :>=, 6
    assert_equal en.size, ja.size, "README.md and README.ja.md must have the same number of ruby blocks"
    assert_equal en.map { _1.include?("show") }, ja.map { _1.include?("show") },
                 "the same blocks must call show in both READMEs"
  end

  [["README.md", README], ["README.ja.md", README_JA]].each do |name, path|
    define_method("test_runs_ruby_blocks_in_#{name.tr(".", "_")}") do
      blocks = DocsHelper.ruby_blocks(DocsHelper.read(path))
      refute_empty blocks
      blocks.each_with_index do |code, i|
        next unless code.include?("show")

        assert_runs code, "#{name} ruby block #{i + 1}"
      end
    end
  end

  # ------------------------------------------------------- examples/showcase
  # The bigger pieces. Only those offered in the playground need to fit
  # the site's reel size limit.

  SHOWCASE = Dir[File.join(DocsHelper::ROOT, "examples", "showcase", "*.rb")].sort

  SHOWCASE.each do |path|
    id = File.basename(path, ".rb")
    define_method("test_runs_showcase_file_#{id}") do
      source = DocsHelper.read(path)
      assert_match(/^require "asobi"$/, source, "showcase/#{id}.rb must start with require \"asobi\"")
      assert_match(/^#/, source, "showcase/#{id}.rb needs a comment line")
      reel = DocsHelper.run(source.sub(/^require "asobi"\n/, ""))
      assert_nil reel["error"], "showcase/#{id}.rb failed:\n#{reel["error"]}"
      assert_equal "canvas", reel["asobi"]
      assert DocsHelper.moving?, "showcase/#{id}.rb must move"
    end
  end

  [["README.md", README], ["README.ja.md", README_JA]].each do |name, path|
    define_method("test_#{name.tr(".", "_")}_shows_every_showcase_piece") do
      text = DocsHelper.read(path)
      SHOWCASE.each do |file|
        id = File.basename(file, ".rb")
        if id == "hanabi"
          # The former opening sketch now lives in the examples index.
          assert_includes text, "(examples/README.md)"
          assert_includes DocsHelper.read(File.join(DocsHelper::ROOT, "examples", "README.md")), "(showcase/hanabi.rb)"
        else
          assert_includes text, "examples/showcase/#{id}.rb", "#{name} must link to showcase/#{id}.rb"
        end
        assert_path_exists File.join(DocsHelper::ROOT, "docs", "readme", "media", "#{id}.gif")
      end
      text.scan(/(?:src="|\]\()(docs\/[^")]+)/).flatten.each do |image|
        assert_path_exists File.join(DocsHelper::ROOT, image), "#{name} shows #{image}, which is missing"
      end
    end

    define_method("test_#{name.tr(".", "_")}_silk_matches_the_showcase_file_and_playground") do
      text = DocsHelper.read(path)
      source = DocsHelper.read(File.join(DocsHelper::ROOT, "examples", "showcase", "silk.rb"))
      code = source.lines.reject { _1.start_with?("#") }.join
      assert_equal code, DocsHelper.ruby_blocks(text).first
      assert_includes text, %(<a href="examples/showcase/silk.rb"><img src="docs/readme/media/silk.gif")
      assert_includes text, "][silk]"
      directory = path == README_JA ? "ja/" : ""
      encoded = [code].pack("m0").tr("+/", "-_").delete("=")
      url = "https://asobi.myura.me/#{directory}playground#code=#{encoded}"
      assert_includes text, "[silk]: #{url}\n"
      sponsors = DocsHelper.read(File.join(DocsHelper::ROOT, "docs", "sponsors.md"))
      reference = path == README_JA ? "silk-ja" : "silk"
      assert_includes sponsors, "[#{reference}]: #{url}\n"
    end
  end
end
