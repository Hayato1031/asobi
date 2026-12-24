# frozen_string_literal: true

module Asobi
  # A picture file a sketch names (image "cat.jpg"): a PNG or a JPG. A plain
  # value, like a picture (DESIGN.md section 18, 写真とロゴ).
  #
  #   path    the file, as a full path
  #   id      the first 12 hex characters of the SHA-256 of the file (the
  #           player uses it to know "the same picture as before")
  #   kind    :png or :jpg: what is inside, whatever the name says
  #   width, height   its size, the right way up
  #   turn    how it has to be turned to be the right way up (EXIF's 1..8;
  #           1: not at all)
  #   data    the copy asobi hands out (frozen, binary)
  #
  # The pixels are never opened here; the browser draws them. asobi reads
  # what stands around them, for two reasons: to know the size, and to leave
  # out what cameras and apps write down about you. A photo says where and
  # when it was taken, and a saved page goes to other people. So data is not
  # the file. It is put together from a list of the parts a picture needs
  # (KEPT in the readers below), and everything else stays behind, whether
  # asobi knows it or not.
  ImageFile = Data.define(:path, :id, :kind, :width, :height, :turn, :data)

  class ImageFile
    # The kinds of file image takes, and their MIME types.
    KINDS = { ".png" => "image/png", ".jpg" => "image/jpeg", ".jpeg" => "image/jpeg" }.freeze
    # The biggest file image takes (10 MB), and the most pixels in one.
    LIMIT = 10 * 1024 * 1024
    PIXELS = 50_000_000
    # How many files asobi remembers: the 16 one picture may hold, twice
    # (the picture on show, and the one before it).
    REMEMBERED = 32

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
        raise Messages.error(ArgumentError, :image_needs_file, got: name.inspect) unless name?(name)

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
        require "digest"
        new(path: name, id: Digest::SHA256.hexdigest(bytes)[0, 12], kind:, width:, height:, turn:, data: data.freeze)
      end

      # The picture with this id, if a sketch opened it; nil for any other
      # id. Never a path taken from anywhere else.
      def find(id) = @mutex.synchronize { @files.each_value.find { _1.id == id } }

      # The teaching errors the readers raise, about the file +name+.
      def broken(name) = Messages.error(ArgumentError, :image_broken, file: name.inspect)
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

      def reader_of(bytes, name)
        return [:png, PNG] if bytes.start_with?(PNG::START)
        return [:jpg, JPG] if bytes.start_with?(JPG::START)

        other = OTHERS.find { |_, start| bytes.match?(start) }
        raise other ? other_kind(name, other.first) : broken(name)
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
        folder = path.nil? || File.join(from, name) == path ? from : File.dirname(path)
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

    # The MIME type.
    def type = KINDS.fetch(".#{kind}")

    # The copy as a data URI, to put inside a saved page or an SVG.
    def data_uri = "data:#{type};base64,#{[data].pack("m0")}"

    # The same bytes are the same picture. Pictures are compared and looked
    # up all the time, so never by going through the bytes.
    def ==(other) = other.is_a?(ImageFile) && id == other.id
    alias eql? ==
    def hash = id.hash

    def inspect = "#<Asobi::ImageFile #{File.basename(path)} #{id} #{width}x#{height}>"
    alias to_s inspect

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
              copy << bytes.byteslice(at, past - at)
            elsif kind.match?(/\A[A-Z]/) # a picture can't do without; the browser leaves the others out too
              raise ImageFile.broken(name)
            end
          end
          at = past
        end
        raise ImageFile.broken(name) unless drawn

        [*size, 1, copy << FINISH]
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
          elsif marker == 0xE2 && data.start_with?(ICC)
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

      # The colour profile put together from its +pieces+, as long as it says
      # it is (its first four bytes), as segments; "" when it is not whole.
      def icc(pieces)
        whole = pieces.sort.map(&:last).join
        length = whole.unpack1("N").to_i
        return "" unless length.between?(128, whole.bytesize) && whole.byteslice(36, 4) == "acsp"

        parts = whole.byteslice(0, length).scan(/.{1,#{ICC_PIECE}}/mno)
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
  end

  Messages.add(:image_needs_file,
               en: "image needs the name of a picture file, like image(\"cat.jpg\"). You gave %{got}.",
               ja: "image には絵のファイルの名前を渡してください（いまは %{got}）。例：image(\"cat.jpg\")")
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
  Messages.add(:image_broken,
               en: "asobi can't read %{file}: it is broken, cut off partway, or not a file asobi may open. " \
                   "Open it in a photo app and export it again, then use the new file, like image(\"cat.jpg\")",
               ja: "%{file} を読めません。こわれているか、途中で切れているか、開く許可がありません。" \
                   "写真アプリで開いて書き出し直し、新しいファイルを使ってください。例：image(\"cat.jpg\")")
end
