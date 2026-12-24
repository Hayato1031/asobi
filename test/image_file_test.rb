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
      "a chunk one byte longer than the file" => start + header + "\0\0\0\x05IDAT1234".b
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

  def test_a_png_cut_anywhere_is_told_so
    whole = png(before: chunk("tEXt", SECRET) + chunk("gAMA", "\0\0\xB1\x8F"))
    whole.bytesize.times { |length| refused(length) { read(whole.byteslice(0, length)) } }
  end
end
