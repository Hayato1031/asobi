# frozen_string_literal: true

module Asobi
  # A picture file a sketch names (image "cat.jpg"): a PNG, a JPG or an SVG. A
  # plain value, like a picture (DESIGN.md section 18, 写真とロゴ).
  #
  #   path    the file, as a full path
  #   id      the first 12 hex characters of the SHA-256 of the file (the
  #           player uses it to know "the same picture as before")
  #   kind    :png, :jpg or :svg: what is inside, whatever the name says
  #   width, height   its size, the right way up (an SVG's may have decimals)
  #   turn    how it has to be turned to be the right way up (EXIF's 1..8;
  #           1: not at all)
  #   data    the copy asobi hands out (frozen, binary)
  #   src     where a page finds it, or nil for the live view's "/image/ID".
  #           The website sets it: "assets/logo.svg" for a file the site
  #           ships, "user/ID" for one you dropped on the playground.
  #
  # The pixels are never opened here; the browser draws them. asobi reads
  # what stands around them, for two reasons: to know the size, and to leave
  # out what cameras and apps write down about you. A photo says where and
  # when it was taken, and a saved page goes to other people. So data is not
  # the file. It is put together from a list of the parts a picture needs
  # (KEPT, and TAGS and ATTRIBUTES, in the readers below), and everything
  # else stays behind, whether asobi knows it or not.
  ImageFile = Data.define(:path, :id, :kind, :width, :height, :turn, :data, :src) do
    def initialize(path:, id:, kind:, width:, height:, turn:, data:, src: nil) = super
  end

  class ImageFile
    # The kinds of file image takes, and their MIME types.
    KINDS = { ".png" => "image/png", ".jpg" => "image/jpeg", ".jpeg" => "image/jpeg", ".svg" => "image/svg+xml" }.freeze
    # The biggest file image takes (10 MB), and the most pixels in one.
    LIMIT = 10 * 1024 * 1024
    PIXELS = 50_000_000
    # How many different files one picture may show, and how big they may be
    # together (40 MB).
    MOST = 16
    TOGETHER = 40 * 1024 * 1024
    # How many files asobi remembers: those one picture may show, twice
    # (the picture on show, and the one before it: see entries).
    REMEMBERED = MOST * 2

    # Kinds asobi can tell but not draw, by how the file starts, and by the
    # ending of its name. AVIF stands before HEIC, whose brands it names too.
    OTHERS = {
      "GIF" => /\AGIF8[79]a/n, "WebP" => /\ARIFF.{4}WEBP/mn, "AVIF" => /\A.{4}ftyp(?:.{4}){0,15}?avi[fs]/mn,
      "HEIC" => /\A.{4}ftyp(?:.{4}){0,15}?(?:hei[cxms]|hev[cxms]|mif1|msf1)/mn,
      "TIFF" => /\A(?:II[*+]\0|MM\0[*+])/n, "BMP" => /\ABM.{4}\0{4}/mn, "PDF" => /\A%PDF-/n
    }.freeze
    ENDINGS = { ".webp" => "WebP", ".heif" => "HEIC", ".tif" => "TIFF" }.freeze

    @mutex = Mutex.new
    @files = {} # [path, mtime, size] => ImageFile, the one opened last at the end

    class << self
      # The picture file +name+ names, as image takes it: relative to the
      # folder +from+. Checks everything at once and answers a teaching
      # error for a mistake. The file is remembered, so the live view may
      # serve it (find), and is read again only when it changes.
      def open(name, from: Dir.pwd)
        name = name.to_path if name.respond_to?(:to_path)
        name = utf8(name) if name.is_a?(String)
        raise Messages.error(ArgumentError, :image_needs_file, got: Check.shown(name)) unless name?(name)

        ending = File.extname(name).downcase
        raise other_kind(name, ENDINGS[ending] || ending[1..].upcase) unless ending.empty? || KINDS.key?(ending)

        from = utf8(from.to_s)
        path = path_of(name, from)
        raise missing(name, path, from) unless path && File.file?(path)

        stat = File.stat(path)
        key = [path, stat.mtime, stat.size]
        remembered(key) || begin
          raise too_big(name, megabytes(stat.size)) if stat.size > LIMIT

          remember(key, read(File.binread(path, LIMIT + 1), name:).with(path:))
        end
      rescue Errno::ENOENT # it went away just now
        raise missing(name, path, from)
      rescue SystemCallError # asobi may not open it
        raise broken(name)
      end

      # The picture whose file holds +bytes+, or a teaching error that calls
      # it +name+. No file is looked at and nothing is remembered: the
      # playground, which has no files, comes in here.
      def read(bytes, name:)
        bytes = bytes.to_s.b
        raise too_big(name, megabytes(bytes.bytesize)) if bytes.bytesize > LIMIT

        kind, reader = reader_of(bytes, name)
        width, height, turn, data = reader.read(bytes, name)
        raise too_big(name, megabytes(data.bytesize)) if data.bytesize > LIMIT # an SVG's copy may be longer than the file

        require "digest"
        new(path: name, id: Digest::SHA256.hexdigest(bytes)[0, 12], kind:, width:, height:, turn:, data: data.freeze)
      end

      # The folder a word that takes a file (image, play) looks in: that of
      # the file whose code wrote the word (the sketch, also from its to_art
      # and its blocks), or the current one when that code is not in a file
      # (irb, a String run by Sketch.run).
      def folder_of_caller
        here = utf8(Dir.pwd)
        asobi = "#{utf8(__dir__)}/"
        Thread.each_caller_location do |spot|
          file = utf8((spot.absolute_path || spot.path).to_s)
          next if file.start_with?(asobi, "<internal:") # asobi's own code, and Ruby's (then, times)

          return File.file?(file) ? File.dirname(File.expand_path(file, here)) : here
        end
        here
      end

      # The picture with this id, if a sketch opened it; nil for any other
      # id. Never a path taken from anywhere else.
      def find(id) = @mutex.synchronize { @files.each_value.find { _1.id == id } }

      # The different +files+ of one picture as its Canvas reel carries them
      # ("images"), or a teaching error (check_together). They are remembered
      # as opened just now: a page asks for them once it has the reel, and
      # the sketch may have opened any number of others.
      def entries(files)
        check_together(files)
        @mutex.synchronize do
          files.each do |file|
            key = @files.key(file) || file.id
            @files[key] = @files.delete(key) || file
          end
          @files.shift while @files.size > REMEMBERED
        end
        files.map(&:entry)
      end

      # A teaching error when +files+, the different ones of one picture, are
      # too many, or too big together: whoever looks at the picture gets them
      # all.
      def check_together(files)
        raise Messages.error(ArgumentError, :too_many_images) if files.size > MOST

        size = files.sum { _1.data.bytesize }
        return if size <= TOGETHER

        raise Messages.error(ArgumentError, :images_too_big, size: megabytes(size), file: files.max_by { _1.data.bytesize }.name.inspect)
      end

      # [kind, the reader for it], by how +bytes+ start. +within+ says where
      # they stand, when that is not the file itself ("SVG + ").
      def reader_of(bytes, name, within: "")
        return [:png, PNG] if bytes.start_with?(PNG::START)
        return [:jpg, JPG] if bytes.start_with?(JPG::START)
        return [:svg, SVG] if bytes.match?(SVG::START)

        other = OTHERS.find { |_, start| bytes.match?(start) }
        raise other ? other_kind(name, within + other.first) : broken(name)
      end

      # The teaching errors the readers raise, about the file +name+.
      def broken(name) = Messages.error(ArgumentError, :image_broken, file: name.inspect)
      def no_size(name) = Messages.error(ArgumentError, :image_no_size, file: name.inspect)
      def other_kind(name, kind) = Messages.error(ArgumentError, :image_kind, file: name.inspect, kind:)
      def too_big(name, size) = Messages.error(ArgumentError, :image_too_big, file: name.inspect, size:)

      # [width, height] of a picture made of pixels, or a teaching error. The
      # numbers are the file's word: nothing is made as big as they say.
      def pixels(width, height, name)
        raise broken(name) unless width.positive? && height.positive?
        raise too_big(name, "#{width} × #{height} px") if width * height > PIXELS

        [width, height]
      end

      private

      # Is +name+ text that can name a file?
      def name?(name) = name.is_a?(String) && name.valid_encoding? && name.match?(/\S/) && !name.include?("\0")

      # A file name as UTF-8, as they are nearly everywhere. With no locale
      # (LANG=C) Ruby tags the names it hands us as US-ASCII instead, and the
      # two don't mix.
      def utf8(name) = name.encoding == Encoding::UTF_8 ? name : name.dup.force_encoding(Encoding::UTF_8)

      def path_of(name, from)
        File.expand_path(name, from)
      rescue ArgumentError # "~nobody/cat.png"
        nil
      end

      def remembered(key)
        @mutex.synchronize { (file = @files.delete(key)) && (@files[key] = file) }
      end

      def remember(key, file)
        @mutex.synchronize do
          @files[key] = file
          @files.shift if @files.size > REMEMBERED
        end
        file
      end

      def megabytes(size) = format("%.1f MB", size / 1024.0 / 1024)

      # Says where asobi looked, and names a file there that looks like +name+.
      def missing(name, path, from)
        folder = path.nil? || File.join(from, name) == path || name.include?("://") ? from : File.dirname(path)
        Messages.error(ArgumentError, :image_missing, file: name.inspect, folder: folder.scrub, hint: hint(name, path))
      end

      # " (did you mean cat.png?)" when the folder has a picture with the same
      # name and another ending, or nearly the same name; else "".
      def hint(name, path)
        found = path && near(File.basename(name, ".*"), File.dirname(path))
        return "" unless found

        found = File.join(File.dirname(name), found) unless File.dirname(name) == "."
        Messages.text(:did_you_mean, name: found).sub(":", "") # a file's name, not a Symbol
      rescue SystemCallError # no such folder, or not one asobi may look in
        ""
      end

      # The picture in +folder+ whose name without its ending is +stem+, or
      # nearly; nil when there is none.
      def near(stem, folder)
        files = Dir.children(folder).map { utf8(_1).scrub }.sort.select do |file|
          KINDS.key?(File.extname(file).downcase) && File.file?(File.join(folder, file))
        end
        stems = files.first(1000).group_by { File.basename(_1, ".*") }
        found = stems.keys.find { _1.casecmp?(stem) }
        found ||= DidYouMean::SpellChecker.new(dictionary: stems.keys).correct(stem).first if defined?(DidYouMean::SpellChecker)
        found && stems[found].first
      end
    end

    # The file by its name, without the folder.
    def name = File.basename(path)

    # The MIME type.
    def type = KINDS.fetch(".#{kind}")

    # [width, height] of a picture whose long side is +long+, or +w+ wide, or
    # +h+ tall (the other side follows), or both (stretched).
    def fit(long, w, h)
      return [w || h * width / height, h || w * height / width] if w || h

      most = [width, height].max
      [long * width / most, long * height / most]
    end

    # Where a page finds it: src, or where the live view serves it.
    def url = src || "/image/#{id}"

    # The picture as a Canvas reel carries it. A turn of 1 is left out.
    def entry
      out = { "id" => id, "src" => url }
      out["turn"] = turn unless turn == 1
      out
    end

    # The copy as a data URI, to put inside a saved page or an SVG.
    def data_uri = "data:#{type};base64,#{[data].pack("m0")}"

    # The same bytes are the same picture. Pictures are compared and looked
    # up all the time, so never by going through the bytes.
    def ==(other) = other.is_a?(ImageFile) && id == other.id
    alias eql? ==
    def hash = id.hash

    def inspect = "#<Asobi::ImageFile #{name} #{id} #{width}x#{height}>"
    alias to_s inspect
    def pretty_print(q) = q.text(inspect) # irb and pp: not the folder, nor all the bytes

    # Reads a PNG: a start, then chunks (a length, four letters that say what
    # it is, that many bytes and a checksum), IHDR first and IEND last.
    module PNG
      START = "\x89PNG\r\n\x1A\n".b.freeze
      FINISH = "\0\0\0\0IEND\xAEB`\x82".b.freeze
      # The chunks that stay: the pixels, and how their colours are meant.
      # Not eXIf, tEXt, iTXt, zTXt, tIME, the frames of a moving PNG, or any
      # chunk an app made up.
      KEPT = %w[IHDR PLTE IDAT tRNS cHRM gAMA iCCP sBIT sRGB cICP mDCV cLLI].freeze

      module_function

      # [width, height, turn, copy]. What comes after IEND stays behind (some
      # apps leave the rest of the uncropped picture there).
      def read(bytes, name)
        require "zlib"
        copy = START.dup
        size = drawn = nil
        at = START.bytesize
        loop do
          length, kind = bytes.unpack("Na4", offset: at)
          past = at + 12 + length.to_i
          raise ImageFile.broken(name) if length.nil? || past > bytes.bytesize
          raise ImageFile.broken(name) unless size.nil? == (kind == "IHDR") # first, and only there
          break if kind == "IEND"

          if KEPT.include?(kind)
            if Zlib.crc32(bytes.byteslice(at + 4, length + 4)) == bytes.unpack1("N", offset: past - 4)
              size ||= ImageFile.pixels(*bytes.unpack("NN", offset: at + 8), name) if length == 13
              drawn ||= kind == "IDAT"
              copy << (kind == "iCCP" ? icc(bytes.byteslice(at + 8, length)) : bytes.byteslice(at, past - at))
            elsif kind.match?(/\A[A-Z]/) # a picture can't do without; the browser leaves the others out too
              raise ImageFile.broken(name)
            end
          end
          at = past
        end
        raise ImageFile.broken(name) unless drawn

        [*size, 1, copy << FINISH]
      end

      # The chunk with the colour profile, written anew from what the file's
      # holds: a name, how the profile is packed (0, the only way there is)
      # and the packed profile. "" when it is broken.
      def icc(data)
        profile = Profile.copy(unpacked(data.partition("\0\0").last)) or return ""

        data = "ICC\0\0".b << Zlib.deflate(profile)
        [data.bytesize, "iCCP", data, Zlib.crc32(data, Zlib.crc32("iCCP"))].pack("Na4a*N")
      end

      # +data+ unpacked; "" when it is broken, or gets longer than any file
      # asobi reads (a few bytes can stand for gigabytes).
      def unpacked(data)
        out = "".b
        Zlib::Inflate.new.inflate(data) do |piece|
          out << piece
          return "" if out.bytesize > LIMIT
        end
        out
      rescue Zlib::Error
        ""
      end
    end

    # Reads a JPG: a start, then segments (FF and a number that says what it
    # is, a length, that many bytes). The pixels follow an SOS segment and
    # have no length: they go on up to the next marker.
    module JPG
      START = "\xFF\xD8".b.freeze
      FINISH = "\xFF\xD9".b.freeze
      # FF and a number. FF 00 is an FF among the pixels, FF FF is padding.
      MARKER = /\xFF[^\x00\xFF]/n
      # The marker after the pixels: not RST (D0..D7), which stands in them.
      PAST_PIXELS = /\xFF[^\x00\xFF\xD0-\xD7]/n
      EOI = 0xD9
      SOS = 0xDA
      # The tables the pixels are packed with.
      DHT, DAC, DQT, DRI = 0xC4, 0xCC, 0xDB, 0xDD
      # SOF, which says the size, in all its kinds.
      SIZES = ([*0xC0..0xCF] - [DHT, 0xC8, DAC]).freeze
      # The segments that stay as they are. Of the APP segments a little stays
      # (app). COM (a comment), DNL, DHP and EXP stay behind.
      KEPT = [*SIZES, DHT, DAC, DQT, DRI, SOS].freeze
      OTHER_SEGMENTS = [*0xE0..0xEF, 0xFE, 0xDC, 0xDE, 0xDF].freeze
      # What an APP2 segment with a piece of a colour profile starts with (then
      # the number of the piece, and how many there are), and how much of the
      # profile fits in one.
      ICC = "ICC_PROFILE\0"
      ICC_PIECE = 65_519

      module_function

      # [width, height, turn, copy], with the width and height it has once it
      # is turned. What comes after the end stays behind (a moving photo keeps
      # its film there, and the film says where it was taken). A JPG without
      # an end is told so, not mended: nobody can say where its pixels stop,
      # and some phones write notes right there (Samsung's panoramas: the time
      # and the country).
      def read(bytes, name)
        copy = START.dup
        size = turn = drawn = profile_at = nil
        profile = {} # the number of a piece => the piece
        at = START.bytesize
        while (at = bytes.index(MARKER, at))
          marker = bytes.getbyte(at + 1)
          break if marker == EOI

          data = segment(bytes, at + 2, marker) or raise ImageFile.broken(name)
          past = at + 4 + data.bytesize
          # The next one stands right behind it, unless a damaged file lost
          # some bytes. Then what we have here is part of the next one.
          whole = marker == SOS || bytes.getbyte(past) == 0xFF
          raise ImageFile.broken(name) if KEPT.include?(marker) && !whole

          if SIZES.include?(marker)
            # Only one: with a second size, asobi and the browser could take
            # the picture for two different ones.
            raise ImageFile.broken(name) if size

            size = ImageFile.pixels(*data.unpack("xnn").reverse, name)
          elsif marker == SOS
            drawn = past = bytes.index(PAST_PIXELS, past)
            raise ImageFile.broken(name) unless size && drawn
          elsif marker == 0xE1
            turn ||= turn_of(data)
          elsif marker == 0xE2 && data.start_with?(ICC) && data.bytesize > 14 && whole
            profile_at ||= copy.bytesize
            profile[data.getbyte(12)] ||= data.byteslice(14..)
          end
          copy << (KEPT.include?(marker) ? bytes.byteslice(at, past - at) : app(marker, data))
          at = past
        end
        raise ImageFile.broken(name) unless at && drawn

        copy.insert(profile_at, icc(profile)) if profile_at
        size = size.reverse if turn && turn > 4
        [*size, turn || 1, copy << FINISH]
      end

      # +copy+ with a note of how the camera was held (an EXIF that says
      # nothing else), for a photo inside an SVG: that one the browser turns.
      def with_turn(copy, turn)
        copy.dup.insert(START.bytesize, "\xFF\xE1\0\x22Exif\0\0MM\0*\0\0\0\x08\0\1\1\x12\0\3\0\0\0\1\0".b << turn << "\0\0\0\0\0\0")
      end

      # What the segment whose length stands at +at+ holds; nil when it is cut
      # off, when no JPG has such a segment, or when it is not as long as what
      # it holds (one that says it is longer would bring along what follows).
      def segment(bytes, at, marker)
        length = bytes.unpack1("n", offset: at)
        return nil unless length && length >= 2 && at + length <= bytes.bytesize

        data = bytes.byteslice(at + 2, length - 2)
        fits = case marker
               when *SIZES then data.bytesize > 6 && data.bytesize == 6 + 3 * data.getbyte(5)
               when SOS then data.bytesize == 4 + 2 * data.getbyte(0).to_i
               when DRI then data.bytesize == 2
               when DAC then tables?(data) { 2 }
               when DQT then tables?(data) { |table| table.getbyte(0) < 16 ? 65 : 129 }
               when DHT then tables?(data) { |table| 17 + table.byteslice(1, 16).sum }
               else OTHER_SEGMENTS.include?(marker)
               end
        data if fits
      end

      # Is +data+ made of whole tables, each as long as the block says? A table
      # starts with its class (0 or 1) and its number (0 to 3).
      def tables?(data)
        at = 0
        while (first = data.getbyte(at))
          return false unless first & 0b1110_1100 == 0

          at += yield(data.byteslice(at, 17))
        end
        at == data.bytesize
      end

      # What stays of any other segment: how the colours are meant. That is
      # JFIF (without the small picture it may hold) and Adobe's note; and the
      # colour profile, see icc. Not EXIF, XMP, IPTC, a comment or anything else.
      def app(marker, data)
        if marker == 0xE0 && data.start_with?("JFIF\0") && data.bytesize >= 14
          "\xFF\xE0\0\x10".b << data.byteslice(0, 12) << "\0\0"
        elsif marker == 0xEE && data.start_with?("Adobe") && data.bytesize >= 12
          "\xFF\xEE\0\x0E".b << data.byteslice(0, 12)
        else
          ""
        end
      end

      # The colour profile put together from its +pieces+ and written anew, as
      # segments; "" when it is not whole.
      def icc(pieces)
        profile = Profile.copy(pieces.sort.map(&:last).join) or return ""

        parts = (0...profile.bytesize).step(ICC_PIECE).map { |at| profile.byteslice(at, ICC_PIECE) }
        parts.map.with_index(1) { |part, i| [0xFF, 0xE2, part.bytesize + 16, ICC, i, parts.size, part].pack("CCna*CCa*") }.join
      end

      # How the camera was held, 1..8, from EXIF (an APP1 segment); nil when it
      # does not say. EXIF is a small TIFF file: which end of a number comes
      # first (II or MM), where its first list is, then that list: how many
      # entries, and 12 bytes for each. Every one of these may be a lie.
      def turn_of(data)
        entry, place = { "II*\0" => %w[vvVv V], "MM\0*" => %w[nnNn N] }[data.byteslice(6, 4)] if data.start_with?("Exif\0")
        return nil unless entry && data.bytesize >= 14

        list = 6 + data.unpack1(place, offset: 10)
        return nil unless list + 2 <= data.bytesize

        count = data.unpack1(entry[0], offset: list)
        (list + 2).step(by: 12, to: data.bytesize - 12).first(count).each do |at|
          tag, type, many, turn = data.unpack(entry, offset: at)
          return turn if tag == 0x0112 && type == 3 && many == 1 && turn.between?(1, 8)
        end
        nil
      end
    end

    # The colour profile (ICC) a PNG or a JPG may hold: how its colours are
    # meant. It is a small file of its own: a head of 128 bytes, a list (how
    # many entries; the name, place and length of each), and the entries. The
    # profile of a screen says which screen it is, too, with its name and its
    # serial number, and screenshots carry it along. So this one is also put
    # together anew, from the entries colours are made with.
    module Profile
      # White, black and the colours; curves; tables. And cprt, whose profile
      # it is: its makers ask for that line to stay.
      KEPT = %w[
        cprt wtpt bkpt chad cicp rXYZ gXYZ bXYZ rTRC gTRC bTRC kTRC gamt
        A2B0 A2B1 A2B2 A2B3 B2A0 B2A1 B2A2 B2A3 D2B0 D2B1 D2B2 D2B3 B2D0 B2D1 B2D2 B2D3
      ].freeze
      # What these are, which each of them starts with: words; numbers;
      # curves; tables.
      TYPES = ["text", "mluc", "XYZ ", "sf32", "cicp", "curv", "para", "mft1", "mft2", "mAB ", "mBA ", "mpet"].freeze
      # What stays of the head: the version, what the profile is for, the mark
      # of every profile, and how to use it. Not who made it, when, and for
      # which machine; a day has to stand there, so it is always the same one.
      HEAD = [8...24, 36...40, 64...80].freeze
      DAY = [2000, 1, 1, 0, 0, 0].pack("n6").freeze
      # A profile has to have a name (desc), so the copy has one of its own.
      # Since version 4 names are written another way.
      NAME = "desc\0\0\0\0\0\0\0\x06asobi\0".b.ljust(96, "\0").freeze
      NAME_4 = "mluc\0\0\0\0\0\0\0\1\0\0\0\x0CenUS\0\0\0\x0A\0\0\0\x1C\0a\0s\0o\0b\0i".b.freeze

      module_function

      # The copy of the profile +bytes+; nil when it is broken.
      def copy(bytes)
        entries = entries(bytes) or return nil

        name = bytes.getbyte(8) < 4 ? NAME : NAME_4
        start = 132 + 12 * (entries.size + 1)
        list = [entries.size + 1, "desc", start, name.bytesize].pack("Na4NN")
        body = padded(name)
        places = {} # where a part stands in the file => and in the copy
        entries.each do |entry, *place|
          unless places.key?(place)
            places[place] = start + body.bytesize
            body << padded(bytes.byteslice(*place))
          end
          list << [entry, places[place], place.last].pack("a4NN")
        end
        head = "\0".b * 128
        HEAD.each { |part| head[part] = bytes.byteslice(part) }
        head[0, 4] = [start + body.bytesize].pack("N")
        head[24, 12] = DAY
        head << list << body
      end

      # The entries of +bytes+ that stay, as [name, place, length]; nil when
      # the list can't be true. Two may be the same place (red, green and blue
      # often have one curve), but one that reaches into another would bring
      # it along; and so would one that is not where the list says, in a file
      # that lost some bytes and got others.
      def entries(bytes)
        return nil unless bytes.bytesize > 132 && bytes.byteslice(36, 4) == "acsp"

        length, count = bytes.unpack("Nx124N")
        first = 132 + 12 * count
        return nil unless count <= 100 && length.between?(first, bytes.bytesize)

        list = Array.new(count) { |i| bytes.unpack("a4NN", offset: 132 + 12 * i) }
        places = list.map { |_, at, size| [at, at + size] }.uniq.sort
        return nil unless [[0, first], *places, [length, length]].each_cons(2).all? { |(_, past), (at, _)| past <= at }

        kept = list.select { |name, *| KEPT.include?(name) }.uniq(&:first)
        kept if kept.all? { |_, at, size| size >= 8 && TYPES.include?(bytes.byteslice(at, 4)) }
      end

      def padded(part) = part + "\0" * (-part.bytesize % 4)
    end

    # Reads an SVG: a drawing written down in tags (XML). The copy is written
    # anew, from the tags and attributes a drawing is made of (TAGS and
    # ATTRIBUTES). The rest stays behind: comments, titles and notes, the
    # names of other files, pieces of web pages (foreignObject), and what an
    # app keeps in there for itself, under names of its own
    # (inkscape:export-filename is a path on your disk). A photo inside it is
    # read like any other photo.
    class SVG
      # A tag, whatever comes before it.
      START = /\A(?:\xEF\xBB\xBF)?\s*?</n
      TAGS = %w[
        svg g defs symbol use switch a style path rect circle ellipse line polyline polygon text tspan textPath image
        linearGradient radialGradient stop pattern clipPath mask marker animate animateMotion animateTransform set mpath
        filter feBlend feColorMatrix feComponentTransfer feComposite feConvolveMatrix feDiffuseLighting feDisplacementMap
        feDistantLight feDropShadow feFlood feFuncA feFuncB feFuncG feFuncR feGaussianBlur feImage feMerge feMergeNode
        feMorphology feOffset fePointLight feSpecularLighting feSpotLight feTile feTurbulence
      ].to_set.freeze
      ATTRIBUTES = %w[
        id class style type media href xlink:href lang xml:lang xml:space requiredExtensions requiredFeatures systemLanguage
        viewBox preserveAspectRatio width height x y x1 y1 x2 y2 dx dy cx cy r rx ry fx fy fr d points pathLength rotate
        transform transform-origin color opacity display visibility overflow enable-background paint-order vector-effect
        fill fill-opacity fill-rule stroke stroke-width stroke-opacity stroke-linecap stroke-linejoin stroke-miterlimit
        stroke-dasharray stroke-dashoffset offset stop-color stop-opacity gradientUnits gradientTransform spreadMethod
        patternUnits patternContentUnits patternTransform clip clip-path clip-rule clipPathUnits
        mask mask-type maskUnits maskContentUnits marker-start marker-mid marker-end markerUnits markerWidth markerHeight
        refX refY orient image-rendering shape-rendering text-rendering color-rendering
        font-family font-size font-size-adjust font-stretch font-style font-variant font-weight letter-spacing word-spacing kerning
        text-anchor text-decoration text-overflow textLength lengthAdjust white-space writing-mode direction unicode-bidi
        dominant-baseline alignment-baseline baseline-shift startOffset method spacing side path
        filter filterUnits filterRes primitiveUnits color-interpolation color-interpolation-filters in in2 result mode
        values tableValues slope intercept amplitude exponent operator k1 k2 k3 k4 order kernelMatrix divisor bias
        targetX targetY edgeMode kernelUnitLength preserveAlpha flood-color flood-opacity stdDeviation radius scale
        xChannelSelector yChannelSelector baseFrequency numOctaves seed stitchTiles lighting-color surfaceScale
        diffuseConstant specularConstant specularExponent azimuth elevation z pointsAtX pointsAtY pointsAtZ limitingConeAngle
        attributeName attributeType begin dur end min max restart repeatCount repeatDur calcMode keyTimes keySplines keyPoints
        from to by additive accumulate origin
      ].to_set.freeze
      # The namespaces of these names, and the prefix each has in the copy. A
      # file may give them any other (svg:path).
      XMLNS = "http://www.w3.org/2000/svg"
      XLINK = "http://www.w3.org/1999/xlink"
      XML = "http://www.w3.org/XML/1998/namespace"
      PREFIXES = { XMLNS => "", XLINK => "xlink:", XML => "xml:" }.freeze
      # How many tags may be open at once (browsers read no deeper), and how
      # many SVGs may stand one inside the other.
      NESTED = 5000
      DEPTH = 4

      # The patterns below read files of any length, so a repeat without a
      # limit is always a lazy one (*?) with a clear end. For each step of any
      # other, Ruby keeps 46 bytes until it is through: 460 MB for 10 MB.
      NAME = /[A-Za-z_:\x80-\xFF][\w:.\x80-\xFF-]{0,200}/n
      OPEN = /<(#{NAME})/n
      CLOSE = %r{</(#{NAME})\s*?>}n
      ATTRIBUTE = /\s+?(#{NAME})\s*?=\s*?(?:"([^"<]*?)"|'([^'<]*?)')/n
      # &lt; &#233; &#xE9; and an & that is none of them; and how a file makes
      # one up.
      ENTITY = /&(?:#(\d{1,7});|#x(\h{1,6});|(#{NAME});)?/n
      NEW_ENTITY = /\s*?<!ENTITY\s+?(#{NAME})\s+?(?:"([^"<]*?)"|'([^'<]*?)')\s*?>/n
      NUMBER = /[+-]?(?:\d{1,20}(?:\.\d{1,50})?|\.\d{1,50})(?:e[+-]?\d{1,2})?/in
      LENGTH = /\A(#{NUMBER})(?:px)?\z/in
      VIEW_BOX = /\A#{NUMBER}[\s,]+?#{NUMBER}[\s,]+?(#{NUMBER})[\s,]+?(#{NUMBER})\z/n
      # What may stand in a style about its maker: a note, or where another
      # file is (@import "…"; and url(…)). Quoted words are here because no
      # note starts inside them; they end with their line.
      QUOTED = /"[^"\n\r]*?(?:"|(?=[\n\r])|\z)|'[^'\n\r]*?(?:'|(?=[\n\r])|\z)/n
      STYLE = %r{/\*.*?(?:\*/|\z)|@import|;|url\(\s*?(#{QUOTED}|[^\s"')][^)]*?(?=\)|\z))(?:\s*?\))?|#{QUOTED}}imn
      # A character written with a backslash in a style: \75 is u, and so is \u.
      ESCAPED = /\\(?:(\h{1,6})(?:\r\n|\s)?|(\r\n|.))/mn
      # The size in the style of the outermost tag, not stroke-width.
      SIZE = /(?<![\w-])(?:m(?:in|ax)-)?(?:width|height)\s*?:.*?(?:;|\z)/imn
      ESCAPES = { "&" => "&amp;", "<" => "&lt;", ">" => "&gt;", "\"" => "&quot;" }.freeze
      # The characters XML has, by number.
      CHARACTERS = [9, 10, 13, 32..0xD7FF, 0xE000..0xFFFD, 0x10000..0x10FFFF].freeze

      # An open tag: its name in the file, its name in the copy (nil: it stays
      # behind with all it holds), the prefixes it explains, and whether text
      # in it is drawn.
      Tag = Struct.new(:written, :name, :prefixes, :text)
      private_constant :Tag

      def self.read(bytes, name, depth = 1) = new(bytes, name, depth).read

      def initialize(bytes, name, depth)
        require "strscan"
        @bytes = bytes
        @file = name
        @depth = depth
        @scanner = StringScanner.new(bytes)
        # A prefix => the namespaces it stood for, the innermost last. Files
        # forget to explain these four, and a browser would draw nothing.
        @prefixes = { "" => [XMLNS], "svg" => [XMLNS], "xlink" => [XLINK], "xml" => [XML] }
        @entities = { "lt" => "<", "gt" => ">", "amp" => "&", "quot" => "\"", "apos" => "'" }
        @spelled = 0 # bytes that came out of entities
        @open = []
        @copy = "".b
      end

      # [width, height, turn, copy]. What comes after the outermost tag stays
      # behind.
      def read
        broken if @depth > DEPTH || @bytes.match?(/[\0-\x08\x0B\x0C\x0E-\x1F]/n) # XML has no such bytes
        broken unless @bytes.dup.force_encoding(Encoding::UTF_8).valid_encoding?

        @scanner.skip(/\xEF\xBB\xBF/n)
        piece until @size && @open.empty?
        [*@size, 1, @copy]
      end

      private

      def broken = raise(ImageFile.broken(@file))

      # Reads what comes next: text, a note, or a tag that opens or closes.
      def piece
        if (text = @scanner.scan(/[^<]+?(?=<)/n)) then text(decode(text))
        elsif @scanner.skip(/<!--/n) then @scanner.skip_until(/-->/n) || broken
        elsif @scanner.skip(/<\?/n) then @scanner.skip_until(/\?>/n) || broken
        elsif @scanner.skip(/<!\[CDATA\[/n) then text((@scanner.scan_until(/\]\]>/n) || broken).delete_suffix("]]>"))
        elsif @scanner.skip(CLOSE) then close(@scanner[1])
        elsif @scanner.skip(OPEN) then open(@scanner[1])
        elsif @open.empty? && @scanner.skip(/<!DOCTYPE/n) then doctype
        else broken
        end
      end

      def open(written)
        attributes = {}
        while @scanner.skip(ATTRIBUTE)
          broken if attributes.key?(@scanner[1])
          attributes[@scanner[1]] = decode(@scanner[2] || @scanner[3]).tr("\t\r\n", " ") # as a browser reads it
        end
        @scanner.skip(%r{\s*?(/)?>}n) || broken
        empty = @scanner[1]

        parent = @open.last
        prefixes = explain(attributes)
        name = plain(written) if parent.nil? || (parent.name && parent.name != "style")
        name = nil unless TAGS.include?(name) && movable?(attributes["attributeName"])
        broken unless (parent || name == "svg") && @open.size < NESTED
        write(name, parent ? kept(attributes) : sized(kept(attributes)), empty) if name
        @css = "".b if name == "style"
        @open << Tag.new(written, name, prefixes, name && (name == "text" || parent&.text))
        close(written, empty) if empty
      end

      def close(written, empty = false)
        tag = @open.pop
        broken unless tag && tag.written == written

        tag.prefixes.each { @prefixes[_1].pop }
        return if empty || tag.name.nil?

        @copy << encode(css(@css)) if tag.name == "style"
        @copy << "</" << tag.name << ">"
      end

      # Text is drawn inside <text> only; in a <style> it says how things look.
      def text(text)
        tag = @open.last
        if tag.nil? then broken unless text.strip.empty?
        elsif tag.name == "style" then @css << text
        elsif tag.text then @copy << encode(text)
        end
      end

      def write(name, attributes, empty)
        @copy << "<" << name
        attributes.each { |key, value| @copy << " " << key << "=\"" << encode(value) << "\"" }
        @copy << (empty ? "/>" : ">")
      end

      # Takes note of the prefixes +attributes+ explain (xmlns:a="…"), which
      # hold until the tag closes, and answers them.
      def explain(attributes)
        names = attributes.keys.select { _1 == "xmlns" || _1.start_with?("xmlns:") }
        names.map do |name|
          prefix = name.delete_prefix("xmlns").delete_prefix(":")
          (@prefixes[prefix] ||= []) << attributes[name]
          prefix
        end
      end

      # The name of a tag, or of an attribute with a prefix, as the copy
      # writes it: "path" for svg:path; nil when it is an app's own.
      def plain(written)
        prefix, _, name = written.rpartition(":")
        prefix = PREFIXES[@prefixes[prefix]&.last]
        prefix && prefix + name
      end

      # May a tag of the copy move the attribute +name+ (<animate>, <set>)?
      # Only one that stays, and no address: it would be another file's.
      def movable?(name) = name.nil? || (ATTRIBUTES.include?(name) && !name.end_with?("href"))

      # What stays of +attributes+.
      def kept(attributes)
        attributes.each_with_object({}) do |(name, value), kept|
          name = plain(name) if name.include?(":")
          next unless ATTRIBUTES.include?(name)

          value = case name
                  when "id", "class" then value
                  when "href", "xlink:href" then address(value)
                  else css(value)
                  end
          kept[name] = value if value
        end
      end

      # The outermost tag, which says how big the picture is, in +attributes+.
      # The copy always says it in numbers, or Firefox may not draw it, and
      # what part of the drawing that is, or it would be cut instead of scaled.
      # They are as big as paint.js keeps a photo (its SIDE): it draws the file
      # once, in the size the file says, and a small one would be blurred. An
      # SVG in another keeps its own: that may be how big it is drawn there.
      def sized(attributes)
        box = VIEW_BOX.match(attributes["viewBox"].to_s[0, 200].strip) { size(_1[1], _1[2]) }
        @size = size(*attributes.values_at("width", "height")) || box || raise(ImageFile.no_size(@file))
        attributes["viewBox"] = "0 0 #{@size.join(" ")}" unless box
        attributes["style"] &&= attributes["style"].gsub(SIZE, "")
        width, height = @depth > 1 ? @size : size(*@size.map { [(_1 * 2048.0 / @size.max).round(2), 1].max })
        { "xmlns" => XMLNS, "xmlns:xlink" => XLINK }.merge(attributes, "width" => width.to_s, "height" => height.to_s)
      end

      # +texts+ as numbers, whole where they are; nil when one of them has
      # another unit (10mm, 100%) or is a size nothing has.
      def size(*texts)
        numbers = texts.map { _1.to_s.strip[LENGTH, 1].to_f }
        return nil unless numbers.all? { _1.between?(0.001, 1e9) }

        numbers.map { _1.to_i == _1 ? _1.to_i : _1 }
      end

      # +text+, from a style or an attribute, without notes and without the
      # names of other files.
      def css(text)
        return text unless text.match?(%r{url\(|/\*|@import|\\}in)

        import = false
        unescaped(text).gsub(STYLE) do |found|
          if (named = $1)
            named = named[1..].chomp(named[0]) if named.start_with?("\"", "'")
            kept = address(named)
            kept == named ? found : "url(#{kept})"
          elsif found.start_with?("/") then " " # not "", or u/**/rl(…) would become url(…)
          elsif found.start_with?("\"", "'") then import ? "\"\"" : found
          else
            import = found != ";" # an @import goes on up to there
            found
          end
        end
      end

      # +text+ with its letters as they are, so that STYLE finds \75rl(…) too,
      # and with quotes and brackets as numbers, so that they end nothing.
      def unescaped(text)
        text.gsub(ESCAPED) do |found|
          case code = $1 ? $1.hex : $2.ord
          when 65..90, 97..122 then code.chr
          when 34, 39, 40, 41 then format("\\%x ", code)
          when 10, 13 then $1 ? found : "" # a line that goes on in the next one
          else found
          end
        end
      end

      # What stays of an address: #a, which is in this drawing, and what the
      # address itself holds (data:…), a font as it is and a picture as a copy
      # without records. nil for another file: a browser does not open one
      # from inside a picture, and its name may say whose it is.
      def address(text)
        text = text.strip
        return text if text.start_with?("#") || text.match?(%r{\Adata:(?:font/|application/[\w.-]{0,40}font)}in)
        return text if PREFIXES.key?(text) # @namespace url(…): not a file

        head, _, body = text.partition(",")
        return nil unless head.match?(%r{\Adata:image/}in) && head.bytesize < 200

        body = body.gsub(/%(\h\h)/n) { $1.hex.chr } if body.include?("%")
        body = body.unpack1("m") if head.match?(/;\s*?base64\s*?\z/in)
        kind, reader = ImageFile.reader_of(body, @file, within: "SVG + ")
        _, _, turn, copy = kind == :svg ? reader.read(body, @file, @depth + 1) : reader.read(body, @file)
        copy = JPG.with_turn(copy, turn) if turn > 1
        "data:#{KINDS.fetch(".#{kind}")};base64,#{[copy].pack("m0")}"
      end

      def encode(text) = text.gsub(/[&<>"]/n, ESCAPES)

      # +text+ with what its entities stand for: &lt; and &#233;, and the ones
      # the file made up (doctype).
      def decode(text)
        return text unless text.include?("&")

        text.gsub(ENTITY) do
          code = $1 ? $1.to_i : $2&.hex
          found = code ? ([code].pack("U").b if CHARACTERS.any? { _1 === code }) : @entities[$3]
          broken unless found && (@spelled += found.bytesize) <= LIMIT # a few words can spell out gigabytes
          found
        end
      end

      # The rest of <!DOCTYPE …>. Files from old Illustrators make up entities
      # there, for what they say often: <!ENTITY st0 "fill:#F00;">, and &st0;
      # from then on.
      def doctype
        @scanner.skip_until(/[\[>]/n) || broken
        return if @scanner[0] == ">"

        until @scanner.skip(/\s*?\]\s*?>/n)
          if @scanner.skip(NEW_ENTITY)
            @entities[@scanner[1]] ||= decode(@scanner[2] || @scanner[3])
          elsif @scanner.skip(/\s*?<!--/n) then @scanner.skip_until(/-->/n) || broken
          else @scanner.skip(/\s*?<[!?][^>]*?>/n) || broken
          end
        end
      end
    end
  end

  Messages.add(:image_needs_file,
               en: "image needs the name of a picture file, like image(\"cat.jpg\"). You gave %{got}.",
               ja: "image には絵のファイルの名前を渡してください（いまは %{got}）。例：image(\"cat.jpg\")")
  Messages.add(:image_size_twice,
               en: "image takes its size in one way: one number for its long side, or width: and height:. You gave %{got}. " \
                   "Write one or the other, like image(\"cat.jpg\", 80) or image(\"cat.jpg\", width: 80)",
               ja: "image の大きさは、長い辺の数か、width: と height: か、どちらか一方で書いてください（いまは %{got}）。" \
                   "例：image(\"cat.jpg\", 80)、image(\"cat.jpg\", width: 80)")
  Messages.add(:image_missing,
               en: "image can't find %{file} in %{folder}%{hint}. Put the file next to the sketch, or write where it is, " \
                   "like image(\"photos/cat.jpg\")",
               ja: "%{folder} に %{file} が見つかりません%{hint}。ファイルをスケッチと同じフォルダに置くか、場所も書いてください。" \
                   "例：image(\"photos/cat.jpg\")")
  Messages.add(:image_kind,
               en: "image can draw PNG, JPG and SVG files, but %{file} is another kind (%{kind}). " \
                   "Open it in a photo app and export it as JPG or PNG, like image(\"cat.jpg\")",
               ja: "image で絵にできるのは PNG・JPG・SVG のファイルです（いまは %{file}、種類は %{kind}）。" \
                   "写真アプリで開いて、JPG か PNG で書き出してください。例：image(\"cat.jpg\")")
  Messages.add(:image_too_big,
               en: "%{file} is too big (%{size}): image takes 10 MB and 50 million pixels at most. Export it smaller from a photo app, " \
                   "like 2000 pixels on its long side. (The number in image(\"cat.jpg\", 300) only changes how big it looks.)",
               ja: "%{file} は大きすぎます（いまは %{size}）。image で使えるのは 10 MB・5,000 万画素までです。写真アプリで小さく書き出してください。" \
                   "例：長い辺を 2000 画素にする（image(\"cat.jpg\", 300) の数が変えるのは、見た目の大きさだけです）")
  Messages.add(:images_too_big,
               en: "The photos in this picture are too big together (%{size}): one picture takes 40 MB at most. Export them smaller " \
                   "from a photo app, the biggest one first (%{file}), like 2000 pixels on its long side. " \
                   "(The number in image(\"cat.jpg\", 300) only changes how big it looks.)",
               ja: "この絵の写真は、合わせると大きすぎます（いまは %{size}）。1 つの絵で使えるのは、合わせて 40 MB までです。" \
                   "いちばん大きい %{file} から、写真アプリで小さく書き出してください。" \
                   "例：長い辺を 2000 画素にする（image(\"cat.jpg\", 300) の数が変えるのは、見た目の大きさだけです）")
  Messages.add(:too_many_images,
               en: "One picture can show 16 different photos at most. The same one may be in it as often as you like, " \
                   "like image(\"cat.jpg\").repeat(20).in_ring",
               ja: "1 つの絵に出せる写真は、16 種類までです。同じ写真なら、何回出してもかまいません。" \
                   "例：image(\"cat.jpg\").repeat(20).in_ring")
  Messages.add(:image_no_size,
               en: "%{file} doesn't say how big it is. Open it in a text editor and add a viewBox to its first tag, " \
                   "like <svg viewBox=\"0 0 100 100\" ...> (from the left, from the top, width, height)",
               ja: "%{file} には大きさが書いてありません。テキストエディターで開いて、最初の <svg に viewBox を足してください。" \
                   "例：<svg viewBox=\"0 0 100 100\" ...>（左、上、幅、高さの順）")
  Messages.add(:image_broken,
               en: "asobi can't read %{file}: it is broken, cut off partway, or not a file asobi may open. " \
                   "Open it in the app it came from, or in a photo app, and export it again. Then use the new file, like image(\"cat.jpg\")",
               ja: "%{file} を読めません。こわれているか、途中で切れているか、開く許可がありません。" \
                   "作ったアプリか写真アプリで開いて書き出し直し、新しいファイルを使ってください。例：image(\"cat.jpg\")")
end
