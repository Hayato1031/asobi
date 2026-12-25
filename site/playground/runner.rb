# ---- the playground's entry point (site/playground/runner.rb) ------------

# ruby.wasm's Ruby 4.0 starts without what Ruby loads by itself before a
# program (3.4 had it). It would take 40 ms of every start, so it waits here
# until a sketch needs it: the gems that come with Ruby have their place, for
# require "matrix", and "Did you mean" loads at the first word with a typo.
$LOAD_PATH.concat(Dir["/usr/local/lib/ruby/gems/*/gems/*/lib"]) unless defined?(Gem::Version)
module DidYouMean
  autoload :SpellChecker, "did_you_mean"
end

module Asobi
  # What the web playground calls, once per edit: run the code the way the
  # live view does (Sketch.run resets the random call counter, so an edit
  # never re-scatters) and answer the Reel as a JSON string.
  #
  # In one step:   run(source, language)       the whole Reel
  # In two steps:  start(source, language)     the first Reel: for a motion a
  #                                            quick preview ("pending": true)
  #                finish                      the whole Reel of that motion
  #             or finish_some(seconds)        the same, a slice of about that
  #                                            many seconds at a time: nil until
  #                                            the whole Reel is ready
  #                drop                        give up the half-made whole Reel
  # Between the steps the page can stop when a newer edit is waiting.
  #
  # The playground has no files. It starts with one song: the loop the site
  # ships as assets/beat.wav (a copy of examples/reactions/beat.wav), so
  # play "beat.wav" plays that. The page adds the song files the person
  # chooses (offer_song); any other name is a teaching error.
  # The id is the file's own (Song id: SHA-256, first 12 characters), so the
  # song goes on while the code changes; site/build.rb checks it.
  # The src is from the site's root; the page puts its own root in front.
  # The same goes for pictures, image "marbles.jpg" (offer_photo): the lines
  # site/build.rb puts after this file offer the two the site ships.
  Sketch.playground = {
    "beat.wav" => Song.new(path: "beat.wav", id: "3ff79180f05b", src: "assets/beat.wav")
  }.freeze

  module Web
    class << self
      # The pictures image finds here: name => Photo.
      attr_accessor :photos
      # The file a sketch asked for that is not here, { kind: "photo", name:
      # "cat.jpg" } or { kind: "song", ... }, or nil. An error reel says it too
      # ("missing"), so the page knows what the next file it is given is for.
      attr_accessor :missing
    end
    self.photos = {}.freeze

    # A picture file the page has: Ruby knows its name, its id and its size,
    # and never the file.
    class Photo < ImageFile
      Bytes = Data.define(:bytesize) # in the place of data: only for how big the pictures are together
      def data_uri = url
    end

    # In the playground, image looks among the pictures the page has, not in a
    # folder. A name that is not there gets a message that says to drop the
    # file; every other mistake gets its usual one.
    module Photos
      def open(name, from: nil)
        name = name.to_path if name.respond_to?(:to_path)
        return Web.photos[name] if Web.photos.key?(name)

        super(name, from: "/")
        raise missing(name) # a file the sketch itself has made, which no page can show
      end

      private

      def missing(name, *)
        Web.missing = { kind: "photo", name: }
        Messages.error(ArgumentError, :image_in_playground, file: name.inspect)
      end
    end
    ImageFile.singleton_class.prepend(Photos)

    # In the playground, a song it does not have gets a message that says
    # which songs it has now and how to add one (the gem's own message says
    # your songs work only on your computer, which is not so here).
    module Songs
      def offered(name, songs, volume: 1)
        name = name.to_path if name.respond_to?(:to_path)
        unless name.is_a?(String) && songs.key?(name)
          Web.missing = { kind: "song", name: } if name.is_a?(String)
          raise Messages.error(ArgumentError, :play_choose_song,
                               got: name.inspect, songs: songs.keys.map(&:inspect).join(", "),
                               example: "play #{(songs.keys.last || "beat.wav").inspect}")
        end
        super
      end
    end
    Song.singleton_class.prepend(Songs)

    # In the playground, save writes no file: there is nowhere to put one,
    # and a page needs the player's own files, which are not here. It still
    # looks over what it was given, so a mistake gets its usual message, and
    # the sketch goes on to its picture. The person's file comes from the
    # page's button, "Save SVG" or "Save HTML".
    module Saves
      def save(thing, path, paper: nil, **options)
        SVG.paper_size(paper) if paper
        options = { song: Reel.sketch_song }.merge(options).except(:title)
        Reel.steps(thing, **options) unless Reel.reel?(thing) # checks the options; the reel is not made
        path
      end
    end
    Reel.singleton_class.prepend(Saves)
    Art::SAVERS[".svg"] = ->(art, _path, **options) { SVG.document(Asobi.art(art), **Screen.for_svg(options)) }

    # Loads "Did you mean" (see the top of this file) for a sketch's mistake.
    module Suggests
      private def suggestion(error) = DidYouMean::SpellChecker && super
    end
    Sketch.singleton_class.prepend(Suggests)

    FILE_ID = /\A[0-9a-f]{12}\z/

    module_function

    def run(source, language)
      begin_in(language)
      safely(source) { Sketch.run(source.to_s, name: "play.rb") }
    end

    def begin_in(language)
      Asobi.language = language.to_s == "ja" ? :ja : :en
      self.missing = nil
    end

    # The same code run again with the SVG drawer, answered as the SVG
    # reel's JSON (an error becomes an error reel). Only "Save SVG" asks:
    # a still picture is always drawable as SVG.
    def svg(source, language)
      was = Reel.default_renderer
      Reel.default_renderer = :svg
      run(source, language)
    ensure
      Reel.default_renderer = was
    end

    def start(source, language)
      begin_in(language)
      safely(source) { Sketch.run(source.to_s, name: "play.rb", preview: true) }
    end

    # Did start leave a motion for finish?
    def waiting? = Sketch.waiting?

    # nil when start already answered the whole Reel.
    def finish
      whole = Sketch.finish
      whole && answer(whole)
    rescue Exception => e # rubocop:disable Lint/RescueException -- the VM must survive anything a sketch does
      Reel.json(Reel.error("#{e.class}: #{e.message}"))
    end

    # One slice of finish: the whole Reel as JSON once it is ready, nil
    # while it is not (waiting? stays true), nil when nothing is waiting.
    def finish_some(seconds)
      whole = Sketch.finish_some(seconds.to_f)
      whole && answer(whole)
    rescue Exception => e # rubocop:disable Lint/RescueException -- the VM must survive anything a sketch does
      Sketch.forget # nothing half-made is left behind
      Reel.json(Reel.error("#{e.class}: #{e.message}"))
    end

    # A newer edit came: forget the motion waiting for finish.
    def drop = Sketch.forget

    # A song file the person chose on the page ("Choose file", or a file
    # dropped on the playground): from now on play "name" plays it, and
    # the songs offered before stay, so the code can switch between them.
    # Ruby never sees the file. The Reel names it "user/ID", and only the
    # page that was given the file turns that into the file (a link's code
    # can write "user/ID" too, but then nothing plays). id: 12 hex digits
    # the page made from the file, so the same file keeps the same id and
    # the song goes on while the code changes. A name that is not one of a
    # kind play takes, or an id that is not 12 hex digits, is refused (false).
    def offer_song(name, id)
      name = name.to_s
      id = id.to_s
      return false unless file_name?(name, Song::KINDS.keys) && FILE_ID.match?(id)

      songs = Sketch.playground.is_a?(Hash) ? Sketch.playground : {}
      Sketch.playground = songs.merge(name => Song.new(path: name, id:, src: "user/#{id}")).freeze
      true
    end

    # A picture file the person chose, for image "name": the same rules.
    # +photo+ is what read_photo said of it. (src: for the ones the site ships.)
    def offer_photo(name, photo, src: nil)
      name = name.to_s
      id, kind, width, height, turn, size = photo.values_at("id", "kind", "width", "height", "turn", "size")
      return false unless file_name?(name, ["", *ImageFile::KINDS.keys]) && FILE_ID.match?(id.to_s) && ImageFile::KINDS.key?(".#{kind}") &&
                          [width, height, size].all? { _1.is_a?(Numeric) && _1.positive? && _1.finite? } && (1..8).include?(turn)

      file = Photo.new(path: name, id:, kind: kind.to_sym, width:, height:, turn:, data: Photo::Bytes.new(size), src: src || "user/#{id}")
      self.photos = photos.merge(name => file).freeze
      true
    end

    # Can +name+ be a file with one of these endings? Not with a line break or
    # another control character (files.js takes them out). It is only a name
    # here, nothing looks for it on a disk, so it may have a folder in it: on
    # the page a link opens, a file is offered under the name in the code.
    def file_name?(name, endings)
      name.valid_encoding? && name.match?(/\S/) && name.size <= 255 && !name.match?(/[\x00-\x1f\x7f]/) &&
        endings.include?(File.extname(name).downcase)
    end

    # ---- reading a picture file ----
    # What the page shows and saves is never the file itself but the copy asobi
    # makes of it, without what the camera wrote down (ImageFile). These two
    # words make it, in a Ruby of their own that never runs a sketch
    # (AsobiSketch.photos in sketch-engine.js): a sketch can change how Ruby
    # works, and the one here may be a stranger's, from a link.

    # Where in memory there is room for the +size+ bytes of a file; the page
    # writes them in. (As Ruby source, like a sketch, 10 MB would take half a
    # second and 500 MB.) Filled with bytes that are not text, or Ruby could
    # remember that all of it is.
    def room(size)
      @room = "\xFF".b * [size, 4096].max
      place(@room)
    end

    # What offer_photo wants to know of the file that is there now, as JSON,
    # and the place of its copy ("at"), good until the next one is read. Or
    # { "error" => why image cannot take it }.
    def read_photo(name, size, language)
      begin_in(language)
      file = ImageFile.read(@room.byteslice(0, size), name:)
      @room = nil
      @copy = file.data
      JSON.generate({ id: file.id, kind: file.kind, width: file.width, height: file.height, turn: file.turn,
                      size: @copy.bytesize, at: place(@copy) })
    rescue ArgumentError => e # its message is for the person
      JSON.generate({ error: e.message })
    end

    # The address of a String's bytes.
    def place(string) = [string].pack("P").unpack1("J")

    def safely(source)
      answer(yield)
    rescue Exception => e # rubocop:disable Lint/RescueException -- the VM must survive anything a sketch does
      Reel.json(Reel.error("#{e.class}: #{e.message}", code: source.to_s))
    end

    # A reel as the page gets it.
    def answer(reel)
      if reel["asobi"] != "canvas" && reel["frames"]&.any? { _1.include?("<image ") }
        reel = Reel.error(Messages.text(:play_svg_image), code: reel["code"]) # (safe-reel.js would only say "blocked")
      end
      reel = reel.merge("missing" => missing) if reel["error"] && missing
      Reel.json(reel)
    end
  end

  # The button's name ("Choose file" / "ファイルを選ぶ") is the one on the page:
  # site/build.rb checks it is in this message (and in :image_in_playground).
  Messages.add(:play_choose_song,
               en: "The playground has no song %{got}. It can play %{songs} now, like %{example}. " \
                   "To play a song of your own, choose its file with the “Choose file” button or drop it here. " \
                   "After the page reloads, choose it again.",
               ja: "遊び場に %{got} という曲はありません。いま流せる曲は %{songs} です。例：%{example}　" \
                   "自分の曲を流すには、「ファイルを選ぶ」ボタンでファイルを選ぶか、ファイルをここにドロップしてください。" \
                   "ページを読み込み直したときは、もう一度選んでください。")
  Messages.add(:play_svg_image,
               en: "The playground draws image only without renderer: :svg. Leave it out, like show image(\"marbles.jpg\")",
               ja: "遊び場では、renderer: :svg の絵に写真を出せません。renderer: :svg を消すと動きます。例：show image(\"marbles.jpg\")")
end
