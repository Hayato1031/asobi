# frozen_string_literal: true

require_relative "test_helper"
require_relative "photo_files"
require "tmpdir"
require "fileutils"
require "json"
require "rbconfig"
require "digest"
require_relative "../site/build"

# Your own photos in the playground and on the page a shared link opens
# (DESIGN.md section 18, 写真とロゴ:遊び場): site/playground/runner.rb in a plain
# Ruby, site/assets/files.js and playground.js on a pretend page in Node
# (test/web/playground-check.js), and all of it in Chrome (test/web/photos-check.mjs).
# Songs, which go the same way, are in test/site_test.rb.
class PlaygroundTest < Minitest::Test
  include PhotoFiles

  FIXTURES = File.expand_path("site/fixtures", __dir__)
  WEB = File.expand_path("web", __dir__)
  MARK = "SECRET-PLACE 35.0000N 135.0000E" # what a camera and an app wrote into the photos

  def self.built
    @built ||= begin
      out = Dir.mktmpdir("asobi-playground")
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

  def part(name) = Dir.glob(File.join(@out, "assets", "*", name)).first || flunk("no assets/*/#{name}")
  def read(rel) = File.read(File.join(@out, rel), encoding: "UTF-8")
  def ui(rel = "playground.html") = JSON.parse(read(rel)[%r{id="play-config">(.*?)</script>}m, 1])["ui"]
  def fill(text, *values) = text.gsub("%s") { values.shift }

  # A photo held sideways, with the place in every corner a camera and an app
  # write in; and a PNG with the same in it.
  def cat
    text = "#{MARK}\0"
    exif = "Exif\0\0MM\0*\0\0\0\x08\0\x02".b + [0x010E, 2, text.bytesize, 38].pack("nnNN") + [0x0112, 3, 1, 6, 0, 0].pack("nnNnnN") + text
    jpg(QUARTERS, each: 4).insert(2, jpg_segment(0xE1, exif) + jpg_segment(0xE1, "http://ns.adobe.com/xap/1.0/\0<x>#{MARK}</x>") + jpg_segment(0xFE, MARK))
  end

  def dog
    bytes = png(QUARTERS, each: 30)
    bytes.insert(bytes.index("IDAT".b) - 4, png_chunk("tEXt", "Comment\0#{MARK}"))
  end

  # ---- Ruby's side (Asobi::Web, from the site's bundle) ------------------------------

  # What a plain Ruby with the bundle in it says. +code+ is Ruby with web, run
  # (a sketch as the page runs it) and read (a file as the page hands it over:
  # its bytes written into the room) at hand; GIVEN holds +given+, bytes as base64.
  def ruby(code, given = {}, dir: @out)
    script = <<~'RUBY' + code
      require "json"
      GIVEN = JSON.parse($stdin.read)
      BEFORE = $LOADED_FEATURES.dup
      eval(File.read(ARGV[0], encoding: "UTF-8"), TOPLEVEL_BINDING, "asobi.rb", 1)
      def web = Asobi::Web
      def run(code, lang = "en") = JSON.parse(web.run(code, lang))
      def read(name, lang = "en", bytes: GIVEN[name].unpack1("m"))
        web.room(bytes.bytesize)
        web.instance_variable_get(:@room)[0, bytes.bytesize] = bytes
        facts = JSON.parse(web.read_photo(name, bytes.bytesize, lang))
        facts["error"] ? facts : facts.merge("copy" => [web.instance_variable_get(:@copy)].pack("m0"))
      end
    RUBY
    out, err, status = capture3_utf8({ "ASOBI_LIVE" => nil }, RbConfig.ruby, "-e", script, part("asobi.rb"),
                                     stdin_data: JSON.generate(given.transform_values { [_1].pack("m0") }), chdir: dir)
    assert status.success?, err
    JSON.parse(out)
  end

  def test_a_file_that_is_not_here_is_named_with_a_way_to_give_it
    got = ruby(<<~'RUBY')
      photo, song = %(show image("photos/cat.jpg")\n), %(play "tune.mp3"\nshow circle\n)
      puts JSON.generate([run(photo), run(photo, "ja"), run(song), run("show circle\n"), run("show circle.colord(:red)\n"),
                          JSON.parse(web.start(photo, "en")), run(%(n = 2\nshow image("cat\#{n}.jpg")\n))])
    RUBY
    en, ja, song, fine, mistake, started, worked_out = got
    assert_includes en["error"], 'play.rb:1  "photos/cat.jpg" is not here'
    assert_includes en["error"], "Drop it here, or choose it with “#{AsobiSite::UI[:en][:choose_file]}”"
    assert_includes en["error"], 'image("marbles.jpg")'
    assert_includes ja["error"], 'play.rb:1  "photos/cat.jpg" はここにありません'
    assert_includes ja["error"], "ここにドロップするか、「#{AsobiSite::UI[:ja][:choose_file]}」で選んでください"
    refute_includes en["error"].lines.first.sub("play.rb:1  ", ""), "\n", "one line"
    [en, ja, started].each { assert_equal({ "kind" => "photo", "name" => "photos/cat.jpg" }, _1["missing"]) }
    assert_equal({ "kind" => "song", "name" => "tune.mp3" }, song["missing"])
    assert_equal "cat2.jpg", worked_out["missing"]["name"]
    [fine, mistake].each { refute_includes _1.keys, "missing", "only of the run that asked for it" }
    refute_includes mistake["error"], "is not here"
  end

  # Nothing is looked for on a disk, and a wrong word for a file is told as everywhere.
  def test_only_the_pages_own_files_are_found_and_mistakes_get_their_usual_words
    in_folder("real.jpg" => cat) do |dir|
      got = ruby(<<~'RUBY', { "cat.jpg" => cat }, dir:)
        web.offer_photo("cat.jpg", read("cat.jpg"))
        puts JSON.generate([%(image("real.jpg")), %(image("cat.gif")), "image(12)", %(image("marbles.jpg"), renderer: :svg), %(image("cat.jpg"), renderer: :svg)]
          .map { run("show #{_1}\n") } << run(%(show image("cat.jpg"), renderer: :svg\n), "ja"))
      RUBY
      assert_equal({ "kind" => "photo", "name" => "real.jpg" }, got[0]["missing"])
      assert_includes got[1]["error"], Asobi::Messages.text(:image_kind, file: '"cat.gif"', kind: "GIF")
      assert_includes got[2]["error"], Asobi::Messages.text(:image_needs_file, got: "12")
      got[3..4].each { assert_includes _1["error"], "renderer: :svg. Leave it out" }
      assert_includes got[5]["error"], "renderer: :svg を消すと動きます"
      got[1..].each { refute_includes _1.keys, "missing" }
    end
  end

  # The page shows and saves the copy, so this is where the place has to go.
  def test_the_copy_of_a_photo_has_nothing_of_what_the_camera_wrote_down
    files = { "cat.jpg" => cat, "dog.png" => dog, "logo.svg" => svg_file("<!-- #{MARK} --><rect width='4' height='4'/>"), "bad.jpg" => "\xFF\xD8\xFF".b }
    got = ruby(%(puts JSON.generate(GIVEN.keys.to_h { [_1, read(_1, "ja")] })), files)
    { "cat.jpg" => ["jpg", 64, 64, 6], "dog.png" => ["png", 60, 60, 1], "logo.svg" => ["svg", 20, 10, 1] }.each do |name, facts|
      photo, copy = got[name], got[name]["copy"].unpack1("m")
      assert_equal facts, photo.values_at("kind", "width", "height", "turn"), name
      assert_equal Digest::SHA256.hexdigest(files[name])[0, 12], photo["id"], "#{name}: of the file itself, so the same file is the same picture"
      assert_equal Asobi::ImageFile.read(files[name], name:).data, copy, "#{name}: the one copy asobi makes everywhere"
      assert_equal copy.bytesize, photo["size"], name
      assert_includes files[name], MARK
      refute_includes copy, MARK, name
    end
    assert_includes got["bad.jpg"]["error"], "bad.jpg"
    assert_match(/\p{Hiragana}/, got["bad.jpg"]["error"])
  end

  # The page writes a file's bytes where room says, and reads the copy where read_photo says.
  def test_the_page_finds_the_bytes_where_ruby_says_they_are
    got = ruby(<<~'RUBY', { "cat.jpg" => cat })
      begin
        require "fiddle"
        bytes = GIVEN["cat.jpg"].unpack1("m")
        Fiddle::Pointer.new(web.room(bytes.bytesize))[0, bytes.bytesize] = bytes
        facts = JSON.parse(web.read_photo("cat.jpg", bytes.bytesize, "en"))
        puts JSON.generate([Fiddle::Pointer.new(facts["at"])[0, facts["size"]]].pack("m0"))
      rescue LoadError
        puts "null"
      end
    RUBY
    skip "no fiddle in this Ruby" unless got
    assert_equal Asobi::ImageFile.read(cat, name: "cat.jpg").data, got.unpack1("m")
  end

  def test_image_finds_the_photos_the_page_offers
    got = ruby(<<~'RUBY', { "cat.jpg" => cat })
      photo = read("cat.jpg")
      names = ["cat.jpg", "photos/cat.jpg", 'my "best" #{cat}.JPEG', "CAT", "cat.gif", "a\nb.jpg", " ", "", "#{"a" * 252}.jpg"]
      odd = [{ "id" => "0123456789AB" }, { "id" => "../../x" }, { "id" => nil }, { "kind" => "gif" }, { "width" => 0 }, { "height" => "9" }, { "size" => -1 }, { "turn" => 9 }, { "turn" => nil }]
      taken = names.map { web.offer_photo(_1, photo) }
      refused = odd.map { web.offer_photo("odd.jpg", photo.merge(_1)) }
      file = Asobi::ImageFile.open("cat.jpg")
      puts JSON.generate(taken:, refused:, entry: file.entry, size: [file.width, file.height], name: file.name, uri: file.data_uri,
                         together: Asobi::ImageFile.entries([file, Asobi::ImageFile.open("marbles.jpg")]), known: web.photos.keys, frozen: web.photos.frozen?)
    RUBY
    assert_equal [true, true, true, true, false, false, false, false, false], got["taken"]
    assert_equal [false], got["refused"].uniq
    id = Digest::SHA256.hexdigest(cat)[0, 12]
    assert_equal({ "id" => id, "src" => "user/#{id}", "turn" => 6 }, got["entry"], "what a Reel says of it: DESIGN.md section 18")
    assert_equal [[64, 64], "cat.jpg", "user/#{id}"], got.values_at("size", "name", "uri"), "Ruby has its size, and nothing of the file"
    assert_equal ["user/#{id}", "assets/marbles.jpg"], got["together"].map { _1["src"] }
    assert_equal ["marbles.jpg", "logo.svg", "cat.jpg", "photos/cat.jpg", 'my "best" #{cat}.JPEG', "CAT"], got["known"] # rubocop:disable Lint/InterpolationCheck
    assert got["frozen"]
  end

  # A photo's readers wait for a photo: no one else's sketch starts slower.
  def test_a_sketch_without_a_photo_loads_nothing_for_photos
    got = ruby(<<~'RUBY', { "logo.svg" => svg_file("<rect width='4' height='4'/>") })
      new = -> { ($LOADED_FEATURES - BEFORE).grep(%r{(?:^|/)(?:digest|zlib|strscan)\.}).map { File.basename(_1, ".*") }.uniq.sort }
      run("show circle.colored(:red).spin + square\n")
      without = new.()
      read("logo.svg")
      puts JSON.generate([without, new.()])
    RUBY
    assert_empty got[0]
    refute_empty got[1]
  end

  # ---- the two the site ships ----------------------------------------------------------

  def test_the_site_ships_a_photo_and_a_logo_for_image
    id = ->(bytes) { Digest::SHA256.hexdigest(bytes)[0, 12] }
    photo, logo = AsobiSite.image_files.values_at("marbles.jpg", "logo.svg")
    assert_equal File.binread(File.expand_path("../examples/reactions/marbles.jpg", __dir__)), photo
    assert_empty Dir.glob(File.expand_path("../site/**/marbles.jpg", __dir__)), "one in git is enough"
    AsobiSite.images.each { |name, file| assert_equal file.data, File.binread(File.join(@out, "assets", name)), "#{name}: the copy, as everywhere" }
    # the flower of the site's icon, without its black square
    refute_includes logo, "<rect"
    assert_includes File.read(File.join(@out, "assets/favicon.svg")), "<rect"
    assert_equal File.read(File.join(@out, "assets/favicon.svg")).scan(/<path[^>]*>/), logo.scan(/<path[^>]*>/)

    got = ruby(%(puts JSON.generate(%w[marbles.jpg logo.svg].map { |name| Asobi::ImageFile.open(name).then { [_1.entry, _1.width, _1.height] } })))
    assert_equal [{ "id" => id.(photo), "src" => "assets/marbles.jpg" }, 1000, 1000], got[0]
    assert_equal({ "id" => id.(logo), "src" => "assets/logo.svg" }, got[1][0])
    %w[playground.html ja/playground.html].each { assert_equal %w[marbles.jpg logo.svg], JSON.parse(read(_1)[%r{id="play-config">(.*?)</script>}m, 1])["photos"], _1 }
  end

  # ---- the page (on a pretend one, in Node) -----------------------------------------------

  def page
    @@page ||= Dir.mktmpdir do |dir|
      file = File.join(dir, "reels.json")
      File.write(file, JSON.generate(still: Asobi::Reel.json(Asobi::Sketch.run("show circle(radius: 3)\n"))))
      out, err, status = capture3_utf8(AsobiSite.node, File.join(WEB, "playground-check.js"), part("playground.js"), File.join(@out, "playground.html"), "photos", file)
      assert status.success?, err
      JSON.parse(out)
    end
  end

  # Each: the code as it is after the photos, and the photos the picture shows.
  PLACES = {
    "nothing" => [%(show image("cat.jpg")\n), %w[cat.jpg]],
    "noImage" => [%(show circle\nshow image("cat.jpg")\n), %w[cat.jpg]],
    "sample" => [%(show image("cat.jpg", 80).spin\n), %w[cat.jpg]],
    "sampleTwice" => [%(a = image("cat.jpg", 80)\nb = image "cat.jpg"\nshow a + b.move(up: 90)\n), %w[cat.jpg]],
    "samples" => [%(show image("cat.jpg") + image("dog.png")\n), %w[cat.jpg dog.png]],
    "oneSampleLeft" => [%(show image("cat.jpg") + image("dog.png")\n), %w[cat.jpg dog.png]],
    "another" => [%(show circle\nshow image("dog.png")\n), %w[dog.png]],
    "gone" => [%(show image("cat.jpg", 80).spin\n), %w[cat.jpg]],
    "goneByItsName" => [%(show image("mine.jpg", 80).spin\n), %w[mine.jpg]],
    "goneFirst" => [%(show image("marbles.jpg") + image("cat.jpg")\n), %w[assets/marbles.jpg cat.jpg]],
    "goneTwo" => [%(show image("cat.jpg") + image("dog.png")\n), %w[cat.jpg dog.png]],
    "goneInAVariable" => [%(name = "cat.jpg" # "mine.jpg"\nshow image(name)\n), %w[cat.jpg]],
    "goneWorkedOut" => ["n = 2\nshow image(\"cat\#{n}.jpg\")\n", %w[cat2.jpg]],
    "inAComment" => [%(# image("marbles.jpg") is nice\nshow circle\nshow image("cat.jpg")\n), %w[cat.jpg]],
    "inAText" => [%(show text("image")\nshow image("cat.jpg")\n), %w[cat.jpg]],
    "oddName" => [%(show circle\nshow image("my \\"best\\" \\\#{cat}.jpg")\n), ['my "best" #{cat}.jpg']], # rubocop:disable Lint/InterpolationCheck
    "folder" => [%(show circle\nshow image("cat.jpg")\n), %w[cat.jpg]]
  }.freeze

  def test_a_photo_goes_where_the_code_has_a_place_for_one
    PLACES.each do |name, (code, photos)|
      got = page["places"][name]
      assert_equal code, got["code"], name
      assert_equal photos, got["shows"], name
      assert_equal "", got["status"], "#{name}: the picture says it"
    end
    # Two photos of one's own, and a third: the page does not guess, it says how to write it.
    { "noPlace" => [%(show image("cat.jpg") + image("dog.png")\n), %w[cat.jpg dog.png]],
      "anotherOfTwo" => [%(show circle\nshow image("dog.png")\n), %w[dog.png]] }.each do |name, (code, photos)|
      got = page["places"][name]
      assert_equal [code, photos, fill(ui["photo_ready"], "sun.svg", "sun.svg")], got.values_at("code", "shows", "status"), name
      assert_includes got["offered"], "sun.svg", "#{name}: it can be used"
    end
    assert_equal %w[me.jpg cat2.jpg], page["places"]["goneWorkedOut"]["offered"], "a name the code works out: the photo is offered under it"
    assert_equal PLACES.keys.sort + %w[anotherOfTwo noPlace], (page["places"].keys - %w[anotherOfTwo noPlace]).sort + %w[anotherOfTwo noPlace]
  end

  # Someone else's sketch can change how its Ruby works, so that Ruby never
  # sees a photo: another one, that runs no sketch, makes the copies.
  def test_a_ruby_that_runs_no_sketch_makes_the_copies
    got = page["reading"]
    assert_equal({ "status" => fill(ui["photo_reading"], "cat.jpg"), "workers" => 1 }, got["now"])
    assert_equal 2, got["workers"]
    assert_equal({ "ran" => 0, "stopped" => true, "read" => [{ "name" => "cat.jpg", "size" => 3000, "lang" => "en", "moved" => true },
                                                              { "name" => "dog.png", "size" => 4000, "lang" => "en", "moved" => true }] }, got["reader"])
    refute got["stopped"], "the one that runs sketches goes on"
    assert_equal [%w[cat.jpg jpg 6], %w[dog.png png 1]], got["told"].map { |m| [m["name"], *m["photo"].values_at("kind", "turn").map(&:to_s)] }
    got["told"].each { assert_equal %w[height id kind size turn width], _1["photo"].keys.sort, "never the file" }
    assert_equal %w[photo photo run], got["order"].last(3), "told before the run that shows them"

    assert_equal [{ "type" => "image/jpeg", "copyOf" => "cat.jpg" }, { "type" => "image/png", "copyOf" => "dog.png" }], got["blobs"], "only copies have an address"
    assert_match(/\Ablob:/, got["address"].first)
    assert_equal [nil, nil, "assets/logo.svg"], got.values_at("stranger", "notASong", "shipped"), "an id nobody gave, and a photo asked for as a song"
    assert_equal({ "blobs" => 0, "shows" => ["cat.jpg"] }, got["again"], "the same file: the same picture")
    assert_equal({ "code" => %(show circle\nshow image("cat.jpg")\n), "shown" => true, "other" => true }, got["sameName"], "another file with its name takes its place")
    assert_equal({ "workers" => 0, "told" => ["beat.mp3"] }, got["song"], "a song needs no such Ruby")
    assert_equal({ "now" => 1, "workers" => 2, "code" => %(show circle\nshow image("cat.jpg")\n), "shows" => ["cat.jpg"] }, page["early"],
                 "chosen while Ruby comes down: it comes once, then reads")
  end

  def test_a_song_and_photos_can_be_dropped_together
    got = page["together"]
    assert_equal %(play "tune.mp3"\nshow image("cat.jpg")\n), got["code"]
    assert_equal ["cat.jpg"], got["shows"]
    assert_match(/\Ablob:/, got["song"]["src"])
    assert_equal fill(ui["file_kind"], "notes.txt"), got["status"], "and the one that is no use is named"
    assert_equal 0, got["errors"]
  end

  def test_a_file_that_cannot_be_used_says_why_and_the_picture_goes_on
    got = page["refused"]
    assert_equal Asobi::ImageFile::LIMIT, got["limit"]
    messages = { "kind" => fill(ui["file_kind"], "notes.txt"), "gone" => fill(ui["file_unread"], "away.jpg"), "broken" => 'asobi cannot read "broken.jpg"',
                 "big" => Asobi::Messages.text(:image_too_big, file: '"huge.jpg"', size: "10.0 MB") }
    messages.each do |name, message|
      assert_equal [message, message, "show circle\n", 0, []], got[name].values_at("error", "status", "code", "offered", "after"), name
    end
    { "kind" => 0, "big" => 0, "broken" => 1, "gone" => 1 }.each { |name, reads| assert_equal reads, got[name]["reads"], "#{name}: read only when it can be one" }
    assert_equal [1, 1], got.values_at("kind", "big").map { _1["workers"] }

    { "playground.html" => ["en", "a picture", "a song"], "ja/playground.html" => %w[ja 写真 曲] }.each do |file, (lang, *words)|
      kinds = ui(file)["file_kind"]
      refute_includes kinds, "\n", "#{file}: one line"
      (words + Asobi::ImageFile::KINDS.keys + Asobi::Song::KINDS.keys).each { assert_includes kinds, _1, file }
      Asobi.language = lang.to_sym
      assert_equal Asobi::Messages.text(:image_too_big, file: '"a.jpg"', size: "12.3 MB"), fill(ui(file)["photo_too_big"], "a.jpg", "12.3"), file
    end
  ensure
    Asobi.language = :en
  end

  def test_a_new_ruby_hears_of_every_file_before_anything_runs
    crash = page["crash"]
    assert_equal ["photo me.jpg", "photo cat2.jpg", "song tune.mp3"], crash["told"], "the name the code worked out, too (and the code that crashed is not run)"
    # On file:// there is only the Ruby on the page: it reads, and shows.
    assert_equal ["read:cat.jpg:en", "photo:cat.jpg:ID", %(start:show image("cat.jpg")\n)], crash["onThePage"]["calls"].last(3)
    assert_equal ["user/ID"], crash["onThePage"]["shows"]
  end

  # The code can be anyone's and long (a link brings it), and the page stands
  # still while it looks for the place: 100,000 letters are a few milliseconds,
  # not seconds (what grows with the square took 4 to 11 s here).
  def test_long_code_does_not_hold_up_the_page
    page["long"].each do |name, got|
      assert got["right"], name
      assert_operator got["ms"], :<, 2000, name
    end
    assert_equal %w[blanks quotes play places], page["long"].keys
  end

  def test_what_leaves_the_tab_is_the_copy
    stage, html = page["leaving"].values_at("stage", "html")
    assert_equal({ "images" => ["user/ID", "assets/logo.svg"], "photos" => [true], "copy" => true, "type" => "image/jpeg", "song" => false, "text" => false }, stage,
                 "the stage window: the Reel, and next to it the copies it shows, by their ids")
    assert html["label"], "a picture with a photo saves as a page"
    assert_equal ["asobi.html", [["data:image/jpeg;base64", 6], ["data:image/svg+xml;base64", 1]], "data:audio/mpeg;base64"], html.values_at("filename", "images", "song")
    assert_equal [true, false, false], html.values_at("copy", "original", "places")
    assert_equal ["#{JSON.parse(read("playground.html")[%r{id="play-config">(.*?)</script>}m, 1])["assets"]}logo.svg"], html["fetched"]
  end

  def test_the_bytes_go_through_rubys_memory_as_they_are
    out, err, status = capture3_utf8(AsobiSite.node, File.join(WEB, "ruby-string-check.js"), part("ruby-engine.js"))
    assert status.success?, err
    got = JSON.parse(out)["photo"]
    name = ->(text) { %(["#{text.unpack1("H*")}"].pack("H*").force_encoding("UTF-8")) }
    assert_equal ["Asobi::Web.room(100000)", %(Asobi::Web.read_photo(#{name.('my "cat".png')}, 100000, "ja"))], got["asked"]
    assert_equal [true, true], got.values_at("copy", "own"), "also when Ruby's memory grew, and it is not a view of that memory"
    assert_equal %w[height id kind size turn width], got["facts"].keys.sort, "without the place in memory"
    assert_equal "Asobi::Web.offer_photo(#{name.("cat.png")}, JSON.parse(#{name.(JSON.generate(got["facts"]))}))", got["offered"].first
    assert_equal [true, { "error" => "nothing in it" }], got.values_at("taken", "error")
  end

  def test_the_worker_offers_photos_and_reads_them
    out, err, status = capture3_utf8(AsobiSite.node, File.join(WEB, "worker-check.js"), part("ruby-worker.js"))
    assert status.success?, err
    got = JSON.parse(out)["photo"]
    assert_equal ["photo cat.jpg 0123456789ab", "start still"], got["order"], "offered before the run sent after it"
    assert_equal [{ "type" => "ready" }, { "id" => 1, "json" => "whole:still" }], got["out"], "and no answer to it"
    copy, bad, broke = got["read"]
    assert_equal({ "id" => 1, "photo" => { "id" => "0123456789ab", "bytes" => [2, 3, 4] }, "moved" => 1 }, copy)
    assert_equal({ "id" => 2, "photo" => { "error" => "no picture ja" }, "moved" => 0 }, bad)
    assert_equal 3, broke["id"]
    assert_includes broke["fatal"], "unreachable"
    assert_empty got["ran"], "it runs no sketch"
  end

  # ---- how Ruby itself comes in -------------------------------------------------------------

  # Ruby 4.0 asks for 256 MB as it starts, which it does not need; two bytes of
  # ruby.wasm are changed while it comes down (RUBY_WASM["patch"]).
  def test_the_patch_is_made_wherever_the_download_is_cut_and_only_in_the_file_it_is_for
    patch = AsobiSite::RUBY_WASM["patch"]
    out, err, status = capture3_utf8(AsobiSite.node, File.join(WEB, "ruby-wasm-check.js"), part("ruby-engine.js"), JSON.generate(patch))
    assert status.success?, err
    got = JSON.parse(out)
    assert_equal [463, []], got["pieces"].values_at("tried", "wrong"), "one byte at a time, in and around the place, and anywhere"
    assert_equal [114, []], got["unknown"].values_at("tried", "wrong"), "another file is left as it is, with one word in the console"
    assert_includes got["unknown"]["says"], "RUBY_WASM in site/build.rb"
    assert_equal({ "no compileStreaming" => ["changed", "one piece", 0], "compileStreaming fails" => ["changed", "one piece", 0],
                   "no TransformStream" => ["changed", "one piece", 0], "nobody counts" => ["changed", "stream", 0],
                   "the file ends with the place" => ["changed", "stream", 0] }, got["ways"])
    assert_equal ["same", "stream", 0, [300, 700, 1000], ["same", "stream", 0]], got["plain"], "a Ruby that needs none"
  end

  def test_every_ruby_the_pages_start_gets_the_patch
    config = JSON.parse(read("playground.html")[%r{id="play-config">(.*?)</script>}m, 1])["rubyWasm"]
    assert_equal AsobiSite::RUBY_WASM, config
    assert_equal config.slice("api", "wasm", "patch").merge("progress" => false), page["starts"]["worker"]
    assert_equal config.values_at("wasm", "patch"), page["starts"]["onThePage"], "on file://"
    out, err, status = capture3_utf8(AsobiSite.node, File.join(WEB, "worker-check.js"), part("ruby-worker.js"))
    assert status.success?, err
    given = ["ruby.wasm", { "at" => 1, "was" => "00", "now" => "01" }]
    assert_equal [given + [false], given + ["a function"]], JSON.parse(out)["booted"], "and whom to tell how much has come, when the page asks"
  end

  # ---- what somebody else's sketch can do ---------------------------------------------------

  # A link can carry anybody's Ruby, and Ruby's js library hands it all the
  # JavaScript its worker has. It must not get at the site's other tabs (the
  # playground tells a stage window its code and photos), the network or
  # anything the site keeps; nor speak to its page as the worker does.
  def test_a_sketch_reaches_nothing_but_its_own_page
    out, err, status = capture3_utf8(AsobiSite.node, File.join(WEB, "reach-check.mjs"), @out)
    skip "Chrome is not installed (set CHROME=/path/to/chrome)" if status.exitstatus == 2
    assert status.success?, err
    got = JSON.parse(out)
    assert_nil got["error"]
    assert_equal ["this site, while Ruby comes", "another site, while Ruby comes", "the stage's channel", "fetch", "XMLHttpRequest", "WebSocket",
                  "EventSource", "a worker", "a script", "words in the worker's name", "the worker's ear", "the engine", "databases", "caches", "navigator"].to_h { [_1, "stopped"] }, got["tries"]
    assert_equal [[], []], [got["heard"], got["asked"].grep_v(/\AGET /)]
    assert_equal 2, got["policies"], "Ruby's worker has a policy of its own (_headers)"
  end

  # Not by the names of what is dangerous: also what browsers do not have yet.
  def test_the_worker_keeps_only_what_ruby_and_it_need
    out, err, status = capture3_utf8(AsobiSite.node, File.join(WEB, "worker-check.js"), part("ruby-worker.js"))
    assert status.success?, err
    reach = JSON.parse(out)["reach"]
    assert_empty %w[fetch BroadcastChannel networkOfTomorrow importScripts location MessageChannel postMessage] - reach["gone"]
    assert_equal %w[crypto self], reach["left"].sort
  end

  # ---- in Chrome ----------------------------------------------------------------------------

  OSC = %(show square(60).colored(:red).pulse.when_clicked.sending("/note", 60)\n)

  def seen
    @@seen ||= Dir.mktmpdir do |dir|
      files = { "cat.jpg" => cat, "dog.png" => dog, "tune.mp3" => "ID3 a song".b, "notes.txt" => "hello".b }
      quarters = { "cat.jpg" => CAT["drawn"], "dog.png" => DOG["drawn"] }
      photos = ruby(%(puts JSON.generate(GIVEN.to_h { |name, _| [name, read(name)] })), files.slice("cat.jpg", "dog.png"))
      input = files.to_h do |name, bytes|
        File.binwrite(File.join(dir, name), bytes)
        photo = photos[name]
        [name, { path: File.join(dir, name), bytes: [bytes].pack("m0"), photo: photo&.except("copy", "at"), copy: photo&.fetch("copy"), quarters: quarters[name] }]
      end
      made = [OSC, "show circle(radius: 3)\n"].to_h { [_1, Asobi::Reel.json(Asobi::Sketch.run(_1))] }
      file = File.join(dir, "input.json")
      File.write(file, JSON.generate(files: input, mark: MARK, reels: made.slice(OSC), still: JSON.parse(made.values.last)))
      out, err, status = capture3_utf8(AsobiSite.node, File.join(WEB, "photos-check.mjs"), @out, file)
      skip "Chrome is not installed (set CHROME=/path/to/chrome)" if status.exitstatus == 2
      assert status.success?, err
      JSON.parse(out)
    end
  end

  # What a page's player shows of them: where the Reel says they are, what is
  # at the address the page gives for that, and the quarters on the canvas (red,
  # green, blue, white), the way round they are seen.
  CAT = { "src" => "user/ID", "turn" => 6, "url" => "blob", "type" => "image/jpeg", "copy" => "cat.jpg", "drawn" => "BRWG" }.freeze
  DOG = { "src" => "user/ID", "turn" => 1, "url" => "blob", "type" => "image/png", "copy" => "dog.png", "drawn" => "RGBW" }.freeze

  def test_choosing_dropping_undo_and_writing_in_the_playground
    assert_equal [{ "src" => "assets/marbles.jpg", "turn" => 1, "url" => "assets/marbles.jpg", "drawn" => "xxxx" }], seen["start"]["pictures"]
    { "chosen" => [%(show image("cat.jpg", 80)\n), [CAT]], "edited" => [%(show image("cat.jpg", 60)\n), [CAT]],
      "dropped" => [%(show image("dog.png", 60)\n), [DOG]], "undone" => [%(show image("cat.jpg", 60)\n), [CAT]],
      "written" => [%(show image("dog.png") + image("cat.jpg").move(up: 40)\n), [DOG, CAT]] }.each do |name, (code, pictures)|
      assert_equal [code, pictures, nil], seen[name].values_at("code", "pictures", "error"), name
    end
    assert_equal seen["chosen"]["code"], seen["address"], "the link in the address bar goes along"
    assert_equal({ "over" => true, "after" => false }, seen["drop"], "a frame while it hangs over the page")
    assert_equal [DOG, CAT], seen["beside"], "the picture kept beside has them, too"
    assert_equal seen["written"]["code"], seen["shared"], "a link has the code, and no file"
    assert_equal [fill(ui["file_kind"], "notes.txt"), seen["written"]["code"]], seen["refused"].values_at("error", "code")
    assert_equal [[CAT], nil], seen["after"].values_at("pictures", "error")
    assert_equal 0, seen["edited"]["read"], "a photo that stays is not read again"
    assert_equal [[], [], [], []], seen.values_at("errors", "forbidden", "elsewhere", "nowhere")
  end

  def test_the_place_a_photo_was_taken_stays_out_of_the_page_and_of_what_it_saves
    assert_equal [["image/jpeg", "cat.jpg"], ["image/png", "dog.png"]], seen["blobs"].map { _1.values_at("type", "copy") }
    (seen["blobs"] + seen["linkBlobs"]).each { refute _1["mark"], _1["copy"] }
    saved = seen["saved"]
    refute saved["mark"]
    assert_equal [DOG, CAT].map { _1.merge("src" => "data", "url" => "data") }, saved["pictures"]
    assert_equal [nil, false, ["saved.html"]], saved.values_at("error", "addresses", "asked"), "it opens on its own, from the disk"
  end

  def test_the_stage_window_shows_them_and_makes_the_addresses_itself
    assert_equal [DOG, CAT], seen["stage"]
    assert_equal 2, seen["stageRead"], "each once"
    assert_empty seen["stageForbidden"]
    assert_equal ["user/a"], seen["stageTakes"], "a picture's Blob, for a picture of the Reel; no address from elsewhere"
  end

  def test_nothing_stays_when_the_tab_is_closed
    assert_equal [%(show image("cat.jpg")\n), '"cat.jpg" is not here', nil], seen["gone"].values_at("code", "error", "pictures")
    stored = seen["stored"]
    assert_equal [{}, [], [], ""], stored.values_at("here", "databases", "caches", "cookies")
    assert_equal ["asobi-beside"], stored["tab"].keys, "the code of the picture kept beside, as ever"
    refute_match(/blob:|user\/|base64/, stored["tab"].values.join)
  end

  def test_a_shared_link_asks_for_the_file_it_cannot_carry_and_runs_with_any_other
    code = %(name = "mine.jpg"\nshow image(name, 80)\n)
    assert_equal [code, '"mine.jpg" is not here', true, 1], seen["link"].values_at("code", "error", "button", "scripts")
    assert_equal({ "over" => true, "after" => false }, seen["linkDrop"])
    assert_equal [code, nil, false, [CAT]], seen["linkDropped"].values_at("code", "error", "button", "pictures")
    assert_equal [code, code], seen["linkDropped"].values_at("href", "remix"), "the link stays as it was made"
    assert_equal [[DOG], nil], seen["linkAgain"].values_at("pictures", "error"), "another one takes its place"
    assert_equal fill(ui["file_kind"], "notes.txt"), seen["linkRefused"]

    # On a phone, which takes one file at a time: the photo comes before it is asked for.
    first, soon, done = seen["phone"]
    assert_equal ['"my song.mp3" is not here', true], first.values_at("error", "button")
    assert_equal first, soon
    assert_equal [nil, false, [CAT]], done.values_at("error", "button", "pictures")
    assert_equal [0, 0, 0], seen["phone"].map { _1["over"] }, "nothing sticks out at the side"
    assert_equal({ "src" => "user/ID", "url" => "blob" }, seen["phoneSong"])
    assert_equal [[CAT], true, nil], seen["both"].values_at("pictures", "song", "error"), "both dropped at once"
  end

  def test_the_buttons_stay_in_their_rows
    { "en375" => 3, "ja375" => 3, "en1280" => 1, "ja1280" => 1 }.each do |name, rows|
      bar = seen["bars"][name]
      assert_operator bar["rows"], :<=, rows, name
      assert_equal({ "buttons" => 6, "out" => 0, "cut" => 0, "over" => 0 }, bar.except("rows"), "#{name}: as many as before, all to be seen")
    end
  end

  # osc.send and sending do nothing here; L says where they do.
  def test_what_sends_osc_runs_and_L_says_where_it_goes_out
    assert_equal({ "L" => ["OSC goes out from the live view: asobi FILE.rb", "/note"], "error" => nil }, seen["osc"])
  end
end
