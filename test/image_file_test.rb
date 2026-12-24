# frozen_string_literal: true

require "test_helper"
require "digest"
require "pathname"
require "tmpdir"
require "zlib"

# Reading picture files (DESIGN.md section 18, "写真とロゴ"): Asobi::ImageFile.
# Every file here is put together byte by byte, and the plain ones are real:
# any program that shows pictures opens them.
class ImageFileTest < Minitest::Test
  ImageFile = Asobi::ImageFile

  # What a camera or an app writes about a person. It stands in every place
  # such a thing is written, and may be nowhere in a copy.
  SECRET = "35.6586N 139.7454E taken by Mei"

  def read(bytes, name: "cat.jpg") = ImageFile.read(bytes, name:)

  # The message of the teaching error the block raises. ArgumentError is also
  # what Ruby raises for its own mistakes, so the message has to be ours.
  def refused(why = nil, &)
    message = assert_raises(ArgumentError, why.to_s, &).message
    assert_match(/image\(|viewBox/, message, why.to_s)
    message
  end

  def in_folder(files = {})
    Dir.mktmpdir do |dir|
      dir = File.realpath(dir)
      files.each { |name, bytes| write(File.join(dir, name), bytes) }
      yield dir
    end
  end

  def write(path, bytes)
    FileUtils.mkdir_p(File.dirname(path))
    File.binwrite(path, bytes)
  end

  # The bytes Ruby asks the computer for while the block runs.
  def bytes_taken
    GC.start
    GC.disable
    before = GC.stat.fetch(:malloc_increase_bytes, 0)
    yield
    GC.stat.fetch(:malloc_increase_bytes, 0) - before
  ensure
    GC.enable
  end

  # ---- a PNG, put together ----

  def chunk(kind, data = "")
    data = data.b
    [data.bytesize].pack("N") << kind.b << data << [Zlib.crc32(kind.b + data)].pack("N")
  end

  # Red, green and blue over black, grey and white: 3 x 2 pixels, whatever
  # the header says.
  def png(width: 3, height: 2, header: [width, height, 8, 2, 0, 0, 0].pack("NNC5"), before: "", after: "", tail: "")
    rows = "\0\xFF\0\0\0\xFF\0\0\0\xFF\0\0\0\0\x80\x80\x80\xFF\xFF\xFF".b
    "\x89PNG\r\n\x1A\n".b << chunk("IHDR", header) << before.b << chunk("IDAT", Zlib.deflate(rows)) << after.b <<
      chunk("IEND") << tail.b
  end

  # The kinds of the chunks in a PNG, in order; checks that it is whole.
  def chunks(bytes)
    assert bytes.start_with?("\x89PNG\r\n\x1A\n".b)
    at = 8
    found = []
    while at < bytes.bytesize
      length, kind = bytes.unpack("Na4", offset: at)
      assert_equal Zlib.crc32(bytes.byteslice(at + 4, length + 4)), bytes.unpack1("N", offset: at + 8 + length), kind
      found << kind
      at += 12 + length
    end
    assert_equal bytes.bytesize, at
    found
  end

  # ---- a JPG, put together ----

  def segment(marker, data = "")
    data = data.b
    [0xFF, marker, data.bytesize + 2].pack("CCn") << data
  end

  JFIF = "JFIF\0\1\2\0\0\1\0\1\0\0".b
  ADOBE = "Adobe\0\x64\0\0\0\0\1".b

  # Blocks of 8 x 8 pixels, each all one colour: red and blue, side by side
  # (as Y, Cb and Cr). +between+ goes between the scans when there is one for
  # each part (parts: 3), +before+ first of all, +after+ once the pixels are
  # there, +tail+ once the picture is over.
  def jpg(width: 13, height: 7, sof: 0xC0, before: segment(0xE0, JFIF), scans: 1, between: "", after: "", tail: "", finish: "\xFF\xD9")
    colors = [[76, 85, 255], [29, 255, 107]]
    parts = [0, 1, 2].each_slice(3 / scans).to_a
    out = "\xFF\xD8".b << before.b << segment(0xDB, "\0" + "\x08" * 64) << size_segment(sof, width, height)
    out << segment(0xC4, "\0" + "\0\0\0\x09" + "\0" * 12 + (0..8).to_a.pack("C*")) << segment(0xC4, "\x10\1" + "\0" * 15 + "\0")
    out << parts.map do |some|
      segment(0xDA, [some.size, *some.flat_map { [_1 + 1, 0] }, 0, 63, 0].pack("C*")) << pixels(colors.flat_map { |c| some.map { [_1, c[_1]] } })
    end.join(between.b)
    out << after.b << finish.b << tail.b
  end

  def size_segment(sof, width, height) = segment(sof, [8, height, width, 3, 1, 0x11, 0, 2, 0x11, 0, 3, 0x11, 0].pack("CnnC*"))

  # The blocks [part, value] packed as a JPG packs them: how many bits the
  # step from the last value of that part takes (4 bits), the step, and "no
  # more in this block" (one bit). An FF is followed by 00.
  def pixels(blocks)
    last = Hash.new(128)
    bits = blocks.map do |part, value|
      step = value - last[part]
      last[part] = value
      size = step.abs.bit_length
      "#{format("%04b", size)}#{format("%0#{size}b", step.negative? ? step + (1 << size) - 1 : step) if size.positive?}0"
    end.join
    [bits + "1" * (-bits.size % 8)].pack("B*").gsub("\xFF".b, "\xFF\0".b)
  end

  # EXIF as a camera writes it: who made it, how it was held, and where it
  # was taken. +order+ is which end of a number comes first.
  def exif(turn, order: "MM", type: 3, many: 1, list: 8, count: 4, tail: SECRET)
    n, l = order == "II" ? %w[v V] : %w[n N]
    entries = [[0x010F, 2, 4, "Mei\0"], [0x0112, type, many, [turn, 0].pack(n + n)], [0x0132, 2, SECRET.bytesize, [62].pack(l)],
               [0x8825, 4, 1, [62].pack(l)]]
    tiff = order + [42].pack(n) + [list].pack(l) + [count].pack(n)
    entries.each { |tag, kind, size, value| tiff += [tag, kind].pack(n + n) + [size].pack(l) + value }
    "Exif\0\0".b + tiff.b + [0].pack(l) + tail.b
  end

  # A colour profile as far as asobi looks: how long it is, and its mark.
  def profile(length) = "#{[length].pack("N")}#{"\0" * 32}acsp".b.ljust(length, "colour")

  # It in pieces, as a JPG holds it.
  def icc(whole, piece = 65_519)
    pieces = whole.scan(/.{1,#{piece}}/mn)
    pieces.map.with_index(1) { |part, i| segment(0xE2, "ICC_PROFILE\0".b + [i, pieces.size].pack("CC") + part) }
  end

  # The markers in a JPG, in order, with what the segments hold: [0xC4, "…"].
  def segments(bytes)
    assert bytes.start_with?("\xFF\xD8".b)
    assert bytes.end_with?("\xFF\xD9".b)
    at = 2
    found = []
    until bytes.getbyte(at + 1) == 0xD9
      assert_equal 0xFF, bytes.getbyte(at)
      length = bytes.unpack1("n", offset: at + 2)
      found << [bytes.getbyte(at + 1), bytes.byteslice(at + 4, length - 2)]
      at += 2 + length
      at = bytes.index(/\xFF[^\0\xFF\xD0-\xD7]/n, at) if found.last.first == 0xDA
    end
    assert_equal bytes.bytesize, at + 2, "nothing after the end"
    found
  end

  # ---- opening a file ----

  def test_a_picture_is_its_path_id_kind_size_and_copy
    bytes = png
    in_folder("cat.png" => bytes) do |dir|
      file = ImageFile.open("cat.png", from: dir)
      assert_equal File.join(dir, "cat.png"), file.path
      assert_equal Digest::SHA256.hexdigest(bytes)[0, 12], file.id
      assert_equal [:png, 3, 2, 1, "image/png"], [file.kind, file.width, file.height, file.turn, file.type]
      assert_equal bytes, file.data, "nothing to leave out here"
      assert_equal Encoding::BINARY, file.data.encoding
      assert file.data.frozen?
      assert_equal "data:image/png;base64,#{[bytes].pack("m0")}", file.data_uri
    end
  end

  def test_names_are_looked_up_from_the_folder_of_the_sketch
    in_folder("cat.png" => png, "photos/dog.PNG" => png(tail: "x")) do |dir|
      [["cat.png", dir], ["./cat.png", dir], ["../cat.png", File.join(dir, "photos")], [File.join(dir, "cat.png"), "/"],
       [Pathname("cat.png"), dir], ["cat.png", Pathname(dir)]].each do |name, from|
        assert_equal File.join(dir, "cat.png"), ImageFile.open(name, from:).path, name.to_s
      end
      assert_equal File.join(dir, "photos/dog.PNG"), ImageFile.open("photos/dog.PNG", from: dir).path
      Dir.chdir(dir) { assert_equal File.join(dir, "cat.png"), ImageFile.open("cat.png").path }
    end
  end

  def test_a_name_in_any_language_and_without_a_locale
    in_folder("写真/猫.png" => png) do |dir|
      path = File.join(dir, "写真/猫.png")
      assert_equal path, ImageFile.open("写真/猫.png", from: dir).path
      plain = File.join(dir, "写真").b.force_encoding(Encoding::US_ASCII) # as LANG=C hands it to Ruby
      assert_equal path, ImageFile.open("猫.png", from: plain).path
      assert_equal path, ImageFile.open("猫.png".b, from: plain).path
      in_language(:ja) do
        message = refused { ImageFile.open("犬.png", from: plain) }
        assert_includes message, File.join(dir, "写真")
        assert message.valid_encoding?
      end
    end
  end

  def test_the_file_is_read_again_only_when_it_changes
    in_folder("cat.png" => png) do |dir|
      path = File.join(dir, "cat.png")
      first = ImageFile.open("cat.png", from: dir)
      assert_same first, ImageFile.open("cat.png", from: dir)
      assert_same first, ImageFile.open(path)

      # Written over with other bytes, as many as before, in the same second.
      File.binwrite(path, png(before: chunk("tEXt", "a")))
      File.utime(first_time = Time.at(1_800_000_000, 1, :nsec), first_time, path)
      second = ImageFile.open("cat.png", from: dir)
      File.binwrite(path, png(before: chunk("tEXt", "b")))
      File.utime(second_time = Time.at(1_800_000_000, 2000, :nsec), second_time, path)
      third = ImageFile.open("cat.png", from: dir)
      assert_equal 3, [first, second, third].map(&:id).uniq.size
      assert_equal first.data, third.data, "only a record changed, and records stay behind"
    end
  end

  def test_only_what_a_sketch_opened_is_found
    in_folder("cat.png" => png(before: chunk("tEXt", "found"))) do |dir|
      file = ImageFile.open("cat.png", from: dir)
      assert_same file, ImageFile.find(file.id)
      ["000000000000", "", nil, file.path, "../#{file.id}", file.id.upcase + " ", file.id[0, 11]].each do |id|
        assert_nil ImageFile.find(id), id.inspect
      end
      File.delete(file.path)
      assert_same file, ImageFile.find(file.id), "the copy is still there when the file is gone"

      only_read = read(png(before: chunk("tEXt", "only read")))
      assert_nil ImageFile.find(only_read.id), "read remembers nothing"
    end
  end

  def test_it_remembers_the_files_opened_last_and_no_more
    many = ImageFile::REMEMBERED + 5
    files = (0..many).to_h { |i| ["#{i}.png", png(before: chunk("tEXt", "number #{i}"))] }
    in_folder(files) do |dir|
      ids = files.keys.map do |name|
        ImageFile.open("0.png", from: dir) # opened again and again, so it stays
        ImageFile.open(name, from: dir).id
      end
      known = ids.select { ImageFile.find(_1) }
      assert_equal ImageFile::REMEMBERED, known.size
      assert_equal [ids.first, *ids.last(ImageFile::REMEMBERED - 1)], known
    end
  end

  def test_it_is_opened_from_many_threads
    files = (0...6).to_h { |i| ["#{i}.png", png(before: chunk("tEXt", "thread #{i}"))] }
    in_folder(files) do |dir|
      ids = Array.new(8) do
        Thread.new { files.keys.cycle(20).map { |name| ImageFile.open(name, from: dir).then { |file| [file, ImageFile.find(file.id)] } } }
      end.flat_map(&:value)
      assert_equal 6, ids.map { _1.first.id }.uniq.size
      assert(ids.all? { |file, found| file == found })
    end
  end

  # ---- a plain value ----

  def test_the_same_bytes_are_the_same_picture
    one = read(png, name: "a.png")
    two = read(png, name: "b.png")
    other = read(png(tail: "more"), name: "a.png")
    assert_equal one, two
    assert one.eql?(two)
    assert_equal one.hash, two.hash
    refute_equal one, other
    refute_equal one, one.id
    assert_equal 2, { one => 1, two => 2, other => 3 }.size
    assert one.frozen?
  end

  def test_inspect_is_short_and_names_no_folder
    in_folder("cat.png" => png) do |dir|
      file = ImageFile.open("cat.png", from: dir)
      assert_equal "#<Asobi::ImageFile cat.png #{file.id} 3x2>", file.inspect
      assert_equal file.inspect, file.to_s
    end
  end

  # ---- mistakes ----

  def test_it_needs_the_name_of_a_file
    [nil, :cat, 5, "", "  ", ["cat.png"], "a\0.png", "cat\xFF.png", "cat.png".encode("UTF-16LE")].each do |name|
      message = refused(name.inspect) { ImageFile.open(name) }
      assert_includes message, "image needs the name of a picture file, like image(\"cat.jpg\")", name.inspect
    end
    in_language(:ja) do
      assert_equal "image には絵のファイルの名前を渡してください（いまは :cat）。例：image(\"cat.jpg\")",
                   refused { ImageFile.open(:cat) }
    end
  end

  def test_a_missing_file_says_where_asobi_looked
    in_folder("folder.png/x" => "", "sub/x" => "") do |dir|
      assert_equal "image can't find \"cat.png\" in #{dir}. Put the file next to the sketch, or write where it is, " \
                   "like image(\"photos/cat.jpg\")", refused { ImageFile.open("cat.png", from: dir) }
      in_language(:ja) do
        assert_equal "#{dir} に \"cat.png\" が見つかりません。ファイルをスケッチと同じフォルダに置くか、場所も書いてください。" \
                     "例：image(\"photos/cat.jpg\")", refused { ImageFile.open("cat.png", from: dir) }
      end
      { "sub/cat.png" => dir, "none/cat.png" => dir, "sub/../cat.png" => dir, File.join(dir, "sub/cat.png") => File.join(dir, "sub"),
        "../cat.png" => File.dirname(dir), "folder.png" => dir, "~nobody-by-this-name/cat.png" => dir, "cat" => dir,
        "#{"long" * 200}.png" => dir }.each do |name, folder|
        assert_includes refused(name) { ImageFile.open(name, from: dir) }, "#{name.inspect} in #{folder}. ", name
      end
    end
  end

  def test_a_missing_file_with_a_near_name
    in_folder("sunset.png" => png, "Cat.PNG" => png, "notes.txt" => "", "photos/beach.png" => png) do |dir|
      { "sunst.png" => "sunset.png", "sunset" => "sunset.png", "photos/baech.png" => "photos/beach.png",
        "./sunst.png" => "sunset.png", "photos/BEACH2.png" => "photos/beach.png" }.each do |name, near|
        assert_includes refused(name) { ImageFile.open(name, from: dir) }, " (did you mean #{near}?). Put", name
        in_language(:ja) do
          assert_includes refused(name) { ImageFile.open(name, from: dir) }, "見つかりません（#{near} のことですか？）。", name
        end
      end
      %w[notes.png unlike.png photos/sunset.png].each do |name|
        refute_includes refused(name) { ImageFile.open(name, from: dir) }, "did you mean", name
      end
    end
  end

  def test_another_kind_of_name_is_said_before_the_file_is_looked_for
    { "cat.heic" => "HEIC", "cat.HEIF" => "HEIC", "cat.webp" => "WebP", "cat.gif" => "GIF", "cat.avif" => "AVIF",
      "cat.tif" => "TIFF", "cat.tiff" => "TIFF", "cat.bmp" => "BMP", "cat.pdf" => "PDF", "cat.psd" => "PSD",
      "none/cat.mov" => "MOV" }.each do |name, kind|
      assert_equal "image can draw PNG, JPG and SVG files, but #{name.inspect} is another kind (#{kind}). " \
                   "Open it in a photo app and export it as JPG or PNG, like image(\"cat.jpg\")",
                   refused(name) { ImageFile.open(name, from: "/nowhere") }
    end
    in_language(:ja) do
      assert_equal "image で絵にできるのは PNG・JPG・SVG のファイルです（いまは \"cat.heic\"、種類は HEIC）。" \
                   "写真アプリで開いて、JPG か PNG で書き出してください。例：image(\"cat.jpg\")",
                   refused { ImageFile.open("cat.heic") }
    end
  end

  def test_what_is_inside_says_the_kind
    { "GIF" => ["GIF89a\3\0\2\0", "GIF87a\3\0\2\0"], "WebP" => ["RIFF\x24\0\0\0WEBPVP8 "], "TIFF" => ["II*\0\x08\0\0\0", "MM\0*\0\0\0\x08"],
      "BMP" => ["BM\x46\0\0\0\0\0\0\0\x36\0\0\0"], "PDF" => ["%PDF-1.7\n"],
      "HEIC" => ["\0\0\0\x24ftypheic\0\0\0\0mif1MiHEheic", "\0\0\0\x18ftypmif1\0\0\0\0mif1heic", "\0\0\0\x18ftypmsf1\0\0\0\0hevc"],
      "AVIF" => ["\0\0\0\x1Cftypavif\0\0\0\0avifmif1miaf", "\0\0\0\x1Cftypmif1\0\0\0\0mif1avif"] }.each do |kind, starts|
      starts.each do |start|
        message = refused(kind) { read(start.b + "\0" * 40, name: "cat.png") }
        assert_includes message, "but \"cat.png\" is another kind (#{kind})", start.inspect
      end
    end
    ["", "\0" * 50, "hello", "BMX is a sport", "RIFF\x24\0\0\0WAVEfmt ", "\0\0\0\x18ftypmp42\0\0\0\0mp42isom"].each do |bytes|
      assert_includes refused(bytes) { read(bytes, name: "cat.png") }, "asobi can't read \"cat.png\"", bytes.inspect
    end
  end

  def test_a_file_over_10_mb_is_not_even_read
    in_folder do |dir|
      path = File.join(dir, "big.png")
      File.open(path, "wb") { _1.truncate(18 * 1024 * 1024) } # sparse: takes no room on the disk
      message = nil
      taken = bytes_taken { message = refused { ImageFile.open("big.png", from: dir) } }
      assert_equal "\"big.png\" is too big (18.0 MB): image takes 10 MB and 50 million pixels at most. " \
                   "Export it smaller from a photo app, like 2000 pixels on its long side. " \
                   "(The number in image(\"cat.jpg\", 300) only changes how big it looks.)", message
      assert_operator taken, :<, 1_000_000
      in_language(:ja) do
        message = refused { ImageFile.open("big.png", from: dir) }
        ["\"big.png\" は大きすぎます（いまは 18.0 MB）", "10 MB・5,000 万画素まで", "例：長い辺を 2000 画素にする"].each { assert_includes message, _1 }
      end
    end
    assert_includes refused { read("\0" * (ImageFile::LIMIT + 1)) }, "(10.0 MB)"
    most = png(before: chunk("tEXt", "\0" * (ImageFile::LIMIT - png.bytesize - 12)))
    assert_equal ImageFile::LIMIT, most.bytesize
    assert_equal png, read(most).data, "10 MB exactly is fine"
  end

  def test_a_file_asobi_may_not_open
    skip "this user may open every file" if Process.uid.zero?

    in_folder("cat.png" => png) do |dir|
      File.chmod(0o000, File.join(dir, "cat.png"))
      assert_includes refused { ImageFile.open("cat.png", from: dir) }, "or not a file asobi may open"
      in_language(:ja) { assert_includes refused { ImageFile.open("cat.png", from: dir) }, "開く許可がありません" }
    end
  end

  # ---- PNG ----

  def test_a_png_keeps_its_pixels_and_colours_and_nothing_else
    kept = { "PLTE" => "\0" * 6, "tRNS" => "\0" * 2, "cHRM" => "\1" * 32, "gAMA" => "\0\0\xB1\x8F", "iCCP" => "Display P3\0\0profile",
             "sBIT" => "\x08\x08\x08", "sRGB" => "\0", "cICP" => "\x0C\x0D\0\1", "mDCV" => "\2" * 24, "cLLI" => "\3" * 8 }
    dropped = %w[eXIf tEXt zTXt iTXt tIME acTL fcTL fdAT pHYs bKGD hIST sPLT caBX iDOT gIFx gIFt gIFg vpAg dSIG CgBI abCd]
    before = kept.map { |kind, data| chunk(kind, data) }.zip(dropped.map { chunk(_1, SECRET) }).join
    after = dropped.map { chunk(_1, SECRET) }.join
    file = read(png(before:, after:, tail: SECRET))
    assert_equal ["IHDR", *kept.keys, "IDAT", "IEND"], chunks(file.data)
    refute_includes file.data, SECRET
    assert_equal png(before: kept.map { |kind, data| chunk(kind, data) }.join), file.data, "byte for byte"
  end

  def test_a_png_leaves_out_colours_whose_checksum_is_wrong
    good = chunk("gAMA", "\0\0\xB1\x8F")
    bad = chunk("cHRM", "\1" * 32).sub("\1\1", "\1\2")
    assert_equal png(before: good), read(png(before: bad + good)).data, "as the browser does"
    # A chunk that says it is longer, to bring along the one behind it.
    text = chunk("tEXt", SECRET)
    longer = good.dup.tap { _1[0, 4] = [4 + text.bytesize].pack("N") }
    assert_equal png, read(png(before: longer + text)).data
  end

  def test_what_follows_a_png_stays_behind
    # An app that writes a cropped picture over the old file and does not
    # cut it leaves the rest of the old one after IEND.
    [SECRET, png, chunk("IDAT", SECRET), "\0"].each { |tail| assert_equal png, read(png(tail:)).data }
    ending = png(after: chunk("IEND", SECRET))
    assert_equal png, read(ending).data, "even inside IEND"
  end

  def test_the_pixels_of_a_png_are_all_there
    rows = Random.new(7).bytes(3000)
    data = Zlib.deflate(rows)
    parts = [0, 1, 2, 500].map { chunk("IDAT", data.byteslice(_1, 1)) } # small pieces, one of them empty in between
    split = "\x89PNG\r\n\x1A\n".b + chunk("IHDR", [10, 20, 8, 6, 0, 0, 0].pack("NNC5")) + chunk("tEXt", SECRET) + parts.first +
            chunk("IDAT") + data.byteslice(1..).scan(/.{1,700}/mn).map { chunk("IDAT", _1) }.join + chunk("IEND")
    copy = read(split).data
    refute_includes copy, SECRET
    pixels = "".b
    at = 8
    while at < copy.bytesize
      length, kind = copy.unpack("Na4", offset: at)
      pixels << copy.byteslice(at + 8, length) if kind == "IDAT"
      at += 12 + length
    end
    assert_equal rows, Zlib.inflate(pixels)
  end

  def test_the_size_of_a_png_is_only_its_word
    { [2_000_000_000, 10] => "2000000000 × 10 px", [0x7FFF_FFFF, 0x7FFF_FFFF] => "2147483647 × 2147483647 px",
      [10_000, 5_001] => "10000 × 5001 px", [1, 50_000_001] => "1 × 50000001 px" }.each do |(width, height), size|
      message = nil
      taken = bytes_taken { message = refused(size) { read(png(width:, height:), name: "wide.png") } }
      assert_includes message, "\"wide.png\" is too big (#{size})"
      assert_operator taken, :<, 1_000_000, "nothing is made as big as the file says"
    end
    assert_equal [10_000, 5_000], read(png(width: 10_000, height: 5_000)).then { [_1.width, _1.height] }
    assert_equal [1, 50_000_000], read(png(width: 1, height: 50_000_000)).then { [_1.width, _1.height] }
    [[0, 2], [3, 0], [0, 0]].each { |width, height| assert_includes refused { read(png(width:, height:)) }, "asobi can't read" }
  end

  def test_a_png_that_is_not_whole_or_not_in_order
    start = "\x89PNG\r\n\x1A\n".b
    header = chunk("IHDR", [3, 2, 8, 2, 0, 0, 0].pack("NNC5"))
    pixels = chunk("IDAT", Zlib.deflate("\0" * 20))
    {
      "no chunks" => start, "no header" => start + pixels + chunk("IEND"), "no pixels" => start + header + chunk("IEND"),
      "no end" => start + header + pixels, "two headers" => start + header + header + pixels + chunk("IEND"),
      "a header after the pixels" => start + header + pixels + header + chunk("IEND"),
      "something before the header" => start + chunk("CgBI", "\x50\0\x20\6") + header + pixels + chunk("IEND"),
      "a long header" => start + chunk("IHDR", [3, 2, 8, 2, 0, 0, 0].pack("NNC5") + SECRET) + pixels + chunk("IEND"),
      "a short header" => start + chunk("IHDR", [3, 2].pack("NN")) + pixels + chunk("IEND"),
      "a chunk of 4 GB" => start + header + "\xFF\xFF\xFF\xFFIDAT".b + "\0" * 100,
      "a chunk one byte longer than the file" => start + header + "\0\0\0\x05IDAT1234".b,
      "a header whose checksum is wrong" => png.sub("\0\0\0\3\0\0\0\2".b, "\0\0\0\3\0\0\0\7".b),
      "pixels whose checksum is wrong" => png.sub(/IDAT../mn, "IDAT\0\0".b)
    }.each do |what, bytes|
      message = nil
      taken = bytes_taken { message = refused(what) { read(bytes, name: "cat.png") } }
      assert_equal "asobi can't read \"cat.png\": it is broken, cut off partway, or not a file asobi may open. " \
                   "Open it in a photo app and export it again, then use the new file, like image(\"cat.jpg\")", message, what
      assert_operator taken, :<, 1_000_000, what
    end
    in_language(:ja) do
      assert_equal "\"cat.png\" を読めません。こわれているか、途中で切れているか、開く許可がありません。" \
                   "写真アプリで開いて書き出し直し、新しいファイルを使ってください。例：image(\"cat.jpg\")",
                   refused { read(start, name: "cat.png") }
    end
  end

  # ---- JPG ----

  def test_a_jpg_is_its_kind_size_and_copy
    bytes = jpg
    in_folder("cat.jpg" => bytes, "dog.JPEG" => bytes) do |dir|
      file = ImageFile.open("cat.jpg", from: dir)
      assert_equal [:jpg, 13, 7, 1, "image/jpeg"], [file.kind, file.width, file.height, file.turn, file.type]
      assert_equal bytes, file.data, "nothing to leave out here"
      assert_equal "data:image/jpeg;base64,#{[bytes].pack("m0")}", file.data_uri
      assert file.data.frozen?
      assert_equal Encoding::BINARY, file.data.encoding
      assert_equal file.id, ImageFile.open("dog.JPEG", from: dir).id
    end
  end

  def test_what_is_inside_counts_and_not_the_name
    in_folder("a.jpg" => png, "b.png" => jpg) do |dir|
      a = ImageFile.open("a.jpg", from: dir)
      b = ImageFile.open("b.png", from: dir)
      assert_equal [:png, "image/png", 3, 2], [a.kind, a.type, a.width, a.height]
      assert_equal [:jpg, "image/jpeg", 13, 7], [b.kind, b.type, b.width, b.height]
    end
    assert_includes refused { read("\0\0\0\x24ftypheic\0\0\0\0mif1heic".b, name: "IMG_1.jpg") }, "\"IMG_1.jpg\" is another kind (HEIC)"
  end

  def test_the_eight_ways_a_camera_is_held
    %w[II MM].each do |order|
      (1..8).each do |turn|
        [exif(turn, order:), exif(turn, order:).sub("Exif\0\0", "Exif\0\xFF".b)].each do |data|
          file = read(jpg(before: segment(0xE1, data) + segment(0xE0, JFIF)))
          assert_equal turn, file.turn, order
          assert_equal turn > 4 ? [7, 13] : [13, 7], [file.width, file.height], "#{order} #{turn}"
          assert_equal jpg, file.data, "the copy says nothing about how it was held"
        end
      end
    end
    assert_equal 6, read(jpg(before: segment(0xE1, "http://ns.adobe.com/xap/1.0/\0<x/>") + segment(0xE1, exif(6)))).turn, "XMP first"
  end

  def test_a_way_it_can_not_be_held_is_no_way
    before = {
      "no number" => exif(0), "too big a number" => exif(9), "not a short number" => exif(6, type: 4), "text" => exif(6, type: 2),
      "none" => exif(6, many: 0), "two" => exif(6, many: 2), "no entries" => exif(6, count: 0), "an entry too few" => exif(6, count: 1),
      "a list past the end" => exif(6, list: 5000), "a list 4 GB away" => exif(6, list: 0xFFFF_FFFF),
      "a list in the last byte" => exif(6, list: exif(6).bytesize - 7), "a list in itself" => exif(6, list: 0),
      "cut in the head" => exif(6).byteslice(0, 13), "cut in the list" => exif(6).byteslice(0, 30), "nothing" => "Exif\0\0",
      "no order" => exif(6).sub("MM", "XX"), "another number than 42" => exif(6).sub("MM\0*", "MM\0+"), "not EXIF" => exif(6).sub("Exif", "Exof")
    }
    before.each do |what, data|
      file = read(jpg(before: segment(0xE1, data)))
      assert_equal [1, 13, 7], [file.turn, file.width, file.height], what
    end
    assert_equal 6, read(jpg(before: segment(0xE1, exif(6, count: 65_535)))).turn, "more entries than there are: it stands among the first"
    assert_equal 6, read(jpg(before: segment(0xE1, exif(6, tail: "\0\0\0\x08" * 100)))).turn, "a next list that is the first again"
  end

  def test_a_jpg_keeps_its_pixels_and_colours_and_nothing_else
    dropped = [[0xE1, exif(1)], [0xE1, "http://ns.adobe.com/xap/1.0/\0<x:xmpmeta>#{SECRET}</x:xmpmeta>"],
               [0xE1, "http://ns.adobe.com/xmp/extension/\0#{SECRET}"], [0xE2, "MPF\0MM\0*#{SECRET}"], [0xE2, "FPXR\0#{SECRET}"],
               [0xE0, "JFXX\0\x10#{SECRET}"], [0xE0, "AVI1#{SECRET}"], [0xE0, "JFIF\0"], [0xEE, "Adobe"], [0xEE, SECRET], [0xE2, "ICC"],
               [0xED, "Photoshop 3.0\x008BIM\4\4#{SECRET}"], [0xEB, "JP\0\1#{SECRET}"], [0xFE, SECRET], [0xFE, ""], [0xDC, "\0\x07"],
               *(0xE3..0xEF).map { [_1, SECRET] }].map { |marker, data| segment(marker, data) }.join
    icc = icc(profile(70_000)).join
    with_thumbnail = segment(0xE0, JFIF.byteslice(0, 12) + "\4\1" + SECRET.byteslice(0, 12))
    colours = segment(0xE0, JFIF) + icc + segment(0xEE, ADOBE)
    [1, 3].each do |scans|
      file = read(jpg(before: dropped + with_thumbnail + icc + segment(0xEE, ADOBE + SECRET) + dropped, scans:, between: dropped,
                      after: dropped, tail: dropped + SECRET))
      refute_includes file.data, SECRET
      refute_includes file.data, "35.6586"
      assert_equal jpg(before: colours, scans:), file.data, "byte for byte, #{scans} scans"
      assert_equal [0xE0, 0xE2, 0xE2, 0xEE, 0xDB, 0xC0, 0xC4, 0xC4, *[0xDA] * scans], segments(file.data).map(&:first)
    end
  end

  def test_the_colour_profile_of_a_jpg
    whole = profile(548)
    assert_equal jpg(before: icc(whole).join), read(jpg(before: icc(whole).join)).data
    {
      "in small pieces" => icc(whole, 100).join, "in another order" => icc(whole, 100).reverse.join,
      "with more behind it" => icc(whole + SECRET).join, "a piece twice" => icc(whole, 100).flat_map { [_1, _1] }.join,
      "with others between" => icc(whole, 200).join(segment(0xE2, "MPF\0#{SECRET}"))
    }.each { |what, before| assert_equal jpg(before: icc(whole).join), read(jpg(before:)).data, what }
    {
      "one that lost a piece" => icc(whole, 100).drop(1).join, "one cut off" => icc(whole.byteslice(0, 500)).join,
      "no profile at all" => icc("P3 #{SECRET}".ljust(200)).join, "nothing" => segment(0xE2, "ICC_PROFILE\0\1\1"),
      "less than nothing" => segment(0xE2, "ICC_PROFILE\0"), "one that says it is 4 GB" => icc("\xFF\xFF\xFF\xFF".b + whole.byteslice(4..)).join
    }.each { |what, before| assert_equal jpg(before: ""), read(jpg(before:)).data, what }
  end

  def test_what_follows_a_jpg_stays_behind
    film = "\0\0\0\x18ftypmp42\0\0\0\0mp42isom\0\0\0\x1Fmoov\xA9xyz+35.6586+139.7454/".b # a moving photo's
    samsung = "\0\0\xA1\x0A\x0E\0\0\0Image_UTC_Data1766650000123SEFH\x6B\0\0\0\1\0\0\0SEFT".b
    [film, samsung, jpg(before: segment(0xE1, exif(6))), SECRET, "\0", "\xFF", "\xFF\xD9".b].each do |tail|
      file = read(jpg(tail:))
      assert_equal jpg, file.data
      assert_equal 1, file.turn, "the picture behind it was held another way"
    end
  end

  def test_a_jpg_without_an_end_is_not_mended
    # A Samsung panorama: no end after the pixels, but the phone's notes, with
    # the country it was taken in. Up to where these are pixels can't be known.
    notes = "\0\0\xA1\x0A\x08\0\0\0MCC_Data440SEFH\x6B\0\0\0\1\0\0\0SEFT".b
    ["", notes].each do |tail|
      assert_includes refused { read(jpg(finish: "", tail:)) }, "asobi can't read \"cat.jpg\": it is broken, cut off partway"
    end
  end

  def test_the_pixels_of_a_jpg_are_all_there
    # FF 00, the numbered marks for starting afresh (RST), padding, and scans
    # one after the other: everything among the pixels stays as it is.
    random = Random.new(11)
    parts = Array.new(5) { random.bytes(4000).gsub(/\xFF/n, "\xFF\0".b) + "\xFF".b + (0xD0 + random.rand(8)).chr.b }
    scan = parts.join + "\xFF\xFF\xFF".b
    head = segment(0xDD, [40].pack("n")) + size_segment(0xC2, 640, 480)
    sos = segment(0xDA, "\1\1\0\0\x3F\0")
    bytes = "\xFF\xD8".b + segment(0xE1, exif(1)) + head + sos + scan + segment(0xFE, SECRET) + segment(0xC4, "\x01" + "\0" * 16) + sos + scan +
            "\xFF\xD9".b
    file = read(bytes)
    assert_equal "\xFF\xD8".b + head + sos + scan + segment(0xC4, "\x01" + "\0" * 16) + sos + scan + "\xFF\xD9".b, file.data
    assert_equal [640, 480], [file.width, file.height]
  end

  def test_padding_and_stray_bytes_between_segments
    file = read(jpg(before: "\0\0\0" + SECRET + "\xFF\xFF\xFF".b + segment(0xE0, JFIF) + "\0" + segment(0xE1, exif(3)) + "\0\0"))
    assert_equal [3, jpg], [file.turn, file.data]
  end

  def test_every_kind_of_jpg_says_its_size
    sizes = [*0xC0..0xCF] - [0xC4, 0xC8, 0xCC]
    sizes.each do |sof|
      file = read(jpg(sof:, width: 300, height: 2))
      assert_equal [300, 2], [file.width, file.height], sof.to_s(16)
    end
    dac = segment(0xCC, "\0\x10\x10\5")
    file = read(jpg(sof: 0xC9, before: dac + segment(0xDD, "\0\1")))
    assert_equal jpg(sof: 0xC9, before: dac + segment(0xDD, "\0\1")), file.data
    assert_equal [65_535, 700], read(jpg(width: 65_535, height: 700)).then { [_1.width, _1.height] }
  end

  def test_the_size_of_a_jpg_is_only_its_word
    message = nil
    taken = bytes_taken { message = refused { read(jpg(width: 65_535, height: 65_535), name: "wide.jpg") } }
    assert_includes message, "\"wide.jpg\" is too big (65535 × 65535 px)"
    assert_operator taken, :<, 1_000_000
    assert_includes refused { read(jpg(width: 12_000, height: 9000, before: segment(0xE1, exif(6)))) }, "(12000 × 9000 px)"
    [[0, 7], [13, 0], [0, 0]].each { |width, height| assert_includes refused { read(jpg(width:, height:)) }, "asobi can't read" }
  end

  def test_a_jpg_that_is_not_whole_or_not_in_order
    size = size_segment(0xC0, 13, 7)
    sos = segment(0xDA, "\1\1\0\0\x3F\0")
    finish = "\xFF\xD9".b
    {
      "nothing but a start" => "", "a start and an end" => finish, "no pixels" => size + finish, "no size" => sos + "\x12" + finish,
      "the size after the pixels" => sos + "\x12" + size + finish, "two sizes" => size + size_segment(0xC0, 900, 900) + sos + "\x12" + finish,
      "a second size after the pixels" => size + sos + "\x12" + size + finish, "a start in the middle" => "\xFF\xD8".b + size + sos + "\x12" + finish,
      "a marker nobody knows" => "\xFF\x02\0\2".b + size + sos + "\x12" + finish, "one among the pixels" => size + sos + "\x12\xFF\x02".b + finish,
      "a restart outside the pixels" => size + "\xFF\xD0".b + sos + "\x12" + finish,
      "a segment of no length" => "\xFF\xE1\0\0".b + size + sos + "\x12" + finish, "of length 1" => "\xFF\xE1\0\1".b + size + sos + "\x12" + finish,
      "a segment longer than the file" => "\xFF\xE1\xFF\xFF".b + size + sos + "\x12" + finish,
      "a size too short" => segment(0xC0, "\x08\0\7") + sos + "\x12" + finish, "a size of nothing" => segment(0xC0, "\x08\0\7\0\x0D\0") + sos + "\x12" + finish
    }.each do |what, rest|
      assert_includes refused(what) { read("\xFF\xD8".b + rest, name: "cat.jpg") }, "asobi can't read \"cat.jpg\"", what
    end
  end

  # A table that says it is longer than what it holds would bring what
  # follows it into the copy.
  def test_a_table_that_lies_about_its_length_brings_nothing_along
    record = segment(0xE1, exif(1))
    whole = jpg(before: segment(0xDD, "\0\0") + segment(0xCC, "\0\0\1\1"))
    [0xDB, 0xC4, 0xDD, 0xCC, 0xC0, 0xDA].each do |marker|
      at = whole.index([0xFF, marker].pack("CC"))
      length = whole.unpack1("n", offset: at + 2)
      past = marker == 0xDA ? whole.bytesize - 2 : at + 2 + length # after SOS come the pixels
      with_record = whole.dup.insert(past, record)
      assert_equal whole, read(with_record).data, "before it lies"
      (1..past - at - 2 - length + record.bytesize + 1).each do |more|
        longer = with_record.dup.tap { _1[at + 2, 2] = [length + more].pack("n") }
        refused("#{marker.to_s(16)} longer by #{more}") { read(longer) }
      end
    end
  end

  def test_a_jpg_cut_anywhere_is_told_so
    whole = jpg(before: segment(0xE1, exif(6)) + segment(0xE0, JFIF), scans: 3, between: segment(0xFE, SECRET))
    whole.bytesize.times { |length| refused(length) { read(whole.byteslice(0, length)) } }
  end

  # ---- PNG, cut ----

  def test_a_png_cut_anywhere_is_told_so
    whole = png(before: chunk("tEXt", SECRET) + chunk("gAMA", "\0\0\xB1\x8F"))
    whole.bytesize.times { |length| refused(length) { read(whole.byteslice(0, length)) } }
  end
end
