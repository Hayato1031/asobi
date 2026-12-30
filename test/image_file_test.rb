# frozen_string_literal: true

require "test_helper"
require "digest"
require "pathname"
require "timeout"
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

  # A colour profile as asobi writes it: the colours of sRGB, with a curve of
  # +curve+ numbers. One that says no more is its own copy. With +records+ it
  # is one a computer made for its screen, and says so in every place it can.
  def profile(curve: 1, version: 2, records: false)
    xyz = ->(*numbers) { "XYZ \0\0\0\0".b + numbers.map { (_1 * 65_536).round }.pack("N*") }
    curve = "curv\0\0\0\0".b + [curve, *[0x0233] * curve].pack("Nn*")
    white = [0.9642, 1, 0.8249]
    name = version == 2 ? ["desc", 0, 6, "asobi", "", 0].pack("a4NNa6a77C") : ["mluc", 0, 1, 12, "enUS", 10, 28, *"asobi".bytes].pack("a4N3a4NNn5")
    rights = "Copyright of the makers of this profile"
    rights = version == 2 ? "text\0\0\0\0#{rights}\0".b : ["mluc", 0, 1, 12, "enUS", 78, 28, *rights.bytes].pack("a4N3a4NNn39")
    entries = { "desc" => name, "cprt" => rights, "wtpt" => xyz.(*white), "rXYZ" => xyz.(0.4361, 0.2225, 0.0139),
                "gXYZ" => xyz.(0.3851, 0.7169, 0.0971), "bXYZ" => xyz.(0.1431, 0.0606, 0.7141), "rTRC" => curve, "gTRC" => curve, "bTRC" => curve }
    screen = %w[mmod dscm vcgt ndin dmnd dmdd calt targ meas abcd].to_h { [_1, "#{_1}\0\0\0\0#{SECRET}"] } if records
    entries = { **screen.first(4).to_h, **entries, "desc" => screen["dscm"], "cprt" => "text\0\0\0\0#{SECRET}\0", **screen } if records
    start = 132 + 12 * entries.size
    body = "".b
    places = entries.values.uniq.to_h { |part| [part, start + body.bytesize].tap { body << part << "\0" * (-part.bytesize % 4) } }
    who = records ? SECRET : ""
    day = records ? [2026, 12, 24, 18, 30, 0] : [2000, 1, 1, 0, 0, 0]
    [start + body.bytesize, who, version, "mntrRGB XYZ ", *day, "acsp", who, 0, xyz.(*white).byteslice(8..), who, entries.size].pack("Na4Cx3a12n6a4a24Na12a48N") +
      entries.map { |entry, part| [entry, places[part], part.bytesize].pack("a4NN") }.join.b + body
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

  # A colour profile as a PNG holds it.
  def iccp(packed, name = "ICC\0\0") = chunk("iCCP", name.b + packed)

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

  # A colour profile in pieces, as a JPG holds it.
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

  # ---- an SVG ----

  # The outermost tag as asobi writes it, for a drawing of 10 x 10: as many
  # pixels as the browser keeps of a photo. An SVG that says it the same way,
  # with nothing to leave out, is its own copy.
  SVG = '<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" viewBox="0 0 10 10" width="2048" height="2048">'

  def svg(inside = "") = "#{SVG}#{inside}</svg>"
  def read_svg(text) = read(text, name: "logo.svg")
  def copy_of(text) = read_svg(text).data.dup.force_encoding("UTF-8")

  # What stays of +inside+, in a drawing.
  def drawn(inside)
    copy = copy_of(svg(inside))
    assert copy.start_with?(SVG), copy[0, 200]
    copy.delete_prefix(SVG).delete_suffix("</svg>")
  end

  def base64(bytes) = [bytes].pack("m0")

  # The pictures inside the copy of an SVG, as bytes.
  def pictures(copy) = copy.scan(/base64,([^"')]*)/).map { |(data)| data.unpack1("m") }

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

  # As long, and as old by its time stamp (cp -p, a tool that keeps it).
  def test_another_file_in_its_place_is_read
    old = Time.at(1_800_000_000)
    files = %w[a b].to_h { |name| ["#{name}.png", png(before: chunk("tEXt", name))] }
    in_folder(files) do |dir|
      a, b = files.keys.map { |name| File.join(dir, name).tap { File.utime(old, old, _1) } }
      ids = files.values.map { Digest::SHA256.hexdigest(_1)[0, 12] }
      now = File.join(dir, "now.png")
      File.symlink(a, now)
      assert_equal ids[0], ImageFile.open(now).id
      File.unlink(now)
      File.symlink(b, now)
      assert_equal ids[1], ImageFile.open(now).id, "a link that leads somewhere else"
      assert_equal ids[0], ImageFile.open(a).id
      File.rename(b, a)
      assert_equal ids[1], ImageFile.open(a).id, "one put in its place"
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
        "https://example.com/cat.png" => dir, "file:///cat.png" => dir,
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
    kept = { "PLTE" => "\0" * 6, "tRNS" => "\0" * 2, "cHRM" => "\1" * 32, "gAMA" => "\0\0\xB1\x8F", "iCCP" => "ICC\0\0".b + Zlib.deflate(profile),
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
                   "Open it in the app it came from, or in a photo app, and export it again. Then use the new file, like image(\"cat.jpg\")", message, what
      assert_operator taken, :<, 1_000_000, what
    end
    in_language(:ja) do
      assert_equal "\"cat.png\" を読めません。こわれているか、途中で切れているか、開く許可がありません。" \
                   "作ったアプリか写真アプリで開いて書き出し直し、新しいファイルを使ってください。例：image(\"cat.jpg\")",
                   refused { read(start, name: "cat.png") }
    end
  end

  # ---- the colour profile in a PNG or a JPG ----

  # Every screen has its own, with its name and its serial number, and a
  # screenshot carries it along.
  def test_a_colour_profile_says_nothing_about_the_screen
    [2, 4].each do |version|
      clean = profile(version:)
      whole = profile(version:, records: true)
      assert_equal 13, whole.scan("35.6586N").size
      assert_equal png(before: iccp(Zlib.deflate(clean))), read(png(before: iccp(Zlib.deflate(whole, 9), "Mei's screen\0\0"))).data, version.to_s
      assert_equal jpg(before: icc(clean).join), read(jpg(before: icc(whole, 300).join)).data, version.to_s
    end
  end

  # Every number in a profile may be a lie. The picture is fine without it.
  def test_a_colour_profile_that_can_not_be_true_is_left_out
    whole = profile
    with = ->(at, number) { whole.dup.tap { _1[at, 4] = [number].pack("N") } }
    {
      "nothing" => "", "only a head" => whole.byteslice(0, 132), "a byte too few" => whole.byteslice(0, whole.bytesize - 1),
      "4 GB" => with.(0, 0xFFFF_FFFF), "shorter than its head" => with.(0, 100), "shorter than its list" => with.(0, 150),
      "another mark" => with.(36, 0), "4 billion entries" => with.(128, 0xFFFF_FFFF), "101 entries" => with.(128, 101),
      "an entry more than there are" => with.(128, 10), "an entry past the end" => with.(136, whole.bytesize), "one 4 GB away" => with.(136, 0xFFFF_FFFF),
      "one of 4 GB" => with.(140, 0xFFFF_FFFF), "one in the head" => with.(136, 0), "one in the list" => with.(136, 140),
      "one that reaches into the next" => with.(140, 97), "one that begins in the one before" => with.(148, 132 + 12 * 9 + 95),
      "one with nothing in it" => with.(164, 0), "one that is not where the list says" => whole.dup.tap { |b| b[300, 0] = b.slice!(400, 9) }
    }.each do |what, lie|
      taken = bytes_taken do
        assert_equal png, read(png(before: iccp(Zlib.deflate(lie)))).data, what
        assert_equal jpg(before: ""), read(jpg(before: icc(lie).join)).data, what
      end
      assert_operator taken, :<, 1_000_000, what
    end
  end

  def test_a_colour_profile_of_a_png_that_is_packed_wrong_is_left_out
    packed = Zlib.deflate(profile)
    zlib = Zlib::Deflate.new
    zeros = Array.new(2) { zlib.deflate("\0" * 1_000_000, Zlib::FULL_FLUSH) }
    zlib.finish
    zlib.close
    { "nothing" => "", "a name" => "ICC", "an end" => "ICC\0", "no profile" => "ICC\0\0", "packed another way" => "ICC\0\1".b + packed,
      "cut off" => "ICC\0\0".b + packed.byteslice(0, 100), "another checksum" => "ICC\0\0".b + packed.sub(/.\z/mn) { (_1.ord ^ 1).chr },
      "4 GB of zeros" => "ICC\0\0".b + zeros.first + zeros.last * 4000 }.each do |what, data|
      whole = png(before: iccp("", data))
      taken = bytes_taken { assert_equal png, read(whole).data, what }
      assert_operator taken, :<, 60_000_000, what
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
    icc = icc(profile(curve: 35_000)).join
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
    whole = profile(curve: 100)
    assert_equal jpg(before: icc(whole).join), read(jpg(before: icc(whole).join)).data
    {
      "in small pieces" => icc(whole, 100).join, "in another order" => icc(whole, 100).reverse.join,
      "with more behind it" => icc(whole + SECRET).join, "a piece twice" => icc(whole, 100).flat_map { [_1, _1] }.join,
      "with others between" => icc(whole, 200).join(segment(0xE2, "MPF\0#{SECRET}")),
      "with pieces that hold nothing" => ["", "\1", "\1\1", "", "\2"].map { segment(0xE2, "ICC_PROFILE\0#{_1}") }.join + icc(whole, 300).join
    }.each { |what, before| assert_equal jpg(before: icc(whole).join), read(jpg(before:)).data, what }
    {
      "one that lost a piece" => icc(whole, 100).drop(1).join, "one cut off" => icc(whole.byteslice(0, 500)).join,
      "one that lost bytes and swallows the next" => icc(whole).join.byteslice(0...-150) + segment(0xE1, exif(1)) * 2,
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
      "a size too short" => segment(0xC0, "\x08\0\7") + sos + "\x12" + finish, "a size of nothing" => segment(0xC0, "\x08\0\7\0\x0D\0") + sos + "\x12" + finish,
      "a table that lost bytes" => segment(0xDB, "\0" * 65).byteslice(0, 40) + segment(0xE1, exif(1)) + size + sos + "\x12" + finish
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

  # ---- SVG ----

  def test_an_svg_is_its_kind_size_and_copy
    text = svg(%(<g fill="#cc342d"><path d="M0 0L10 10"/><circle cx="5" cy="5" r="2.5"/></g><text x="1" y="9">猫 &amp; 犬</text>))
    in_folder("logo.svg" => text, "photo.PNG" => text) do |dir|
      file = ImageFile.open("logo.svg", from: dir)
      assert_equal [:svg, 2048, 2048, 1, "image/svg+xml"], [file.kind, file.width, file.height, file.turn, file.type]
      assert_equal [Integer, Integer], [file.width.class, file.height.class]
      assert_equal text.b, file.data, "nothing to leave out here"
      assert file.data.frozen?
      assert_equal Encoding::BINARY, file.data.encoding
      assert_equal "data:image/svg+xml;base64,#{base64(text)}", file.data_uri
      assert_equal file, ImageFile.open("photo.PNG", from: dir), "what is inside counts"
    end
  end

  def test_where_an_svg_says_how_big_it_is
    {
      'width="24" height="12"' => [24, 12, "0 0 24 12"], "width=' 24px ' height='12.5PX'" => [24, 12.5, "0 0 24 12.5"],
      'width="24" height="12" viewBox="0 0 240 1"' => [24, 12, "0 0 240 1"], 'viewBox="-5 -5 10.5 1e2"' => [10.5, 100, "-5 -5 10.5 1e2"],
      'width="210mm" height="297mm" viewBox="0 0 21 29.7"' => [21, 29.7, "0 0 21 29.7"], 'viewBox="0,0 , 30,40"' => [30, 40, "0,0 , 30,40"],
      'width="100%" height="100%" viewBox="0 0 3 4"' => [3, 4, "0 0 3 4"], 'width="24" viewBox="0 0 3 4"' => [3, 4, "0 0 3 4"],
      'width="5" height="6" viewBox="0 0 10"' => [5, 6, "0 0 5 6"], 'width="5" height="6" viewBox="0 0 0 10"' => [5, 6, "0 0 5 6"],
      'width="0" height="6" viewBox="0 0 3 4"' => [3, 4, "0 0 3 4"], 'width="1e99" height="1" viewBox="0 0 .5 +4.25"' => [0.5, 4.25, "0 0 .5 +4.25"],
      'width="5" height="6" style="width:100%;stroke-width:2;max-width: 300px; height :1em"' => [5, 6, "0 0 5 6"]
    }.each do |attributes, (width, height, box)|
      file = read_svg("<svg #{attributes}/>")
      assert_equal [width, height], [file.width, file.height], attributes
      assert_equal [width.class, height.class], [file.width.class, file.height.class], attributes
      root = file.data[/\A<svg [^>]*>/]
      shown = %w[width height viewBox].map { root[/ #{_1}="([^"]*)"/, 1] }
      assert_equal box, shown.pop, attributes
      assert_equal 2048, shown.map(&:to_f).max, "#{attributes}: as many pixels as the browser keeps, always in numbers"
      assert_in_delta width.fdiv(height), shown.map(&:to_f).reduce(:/), 0.001, attributes
      assert_match(/\A\d+(\.\d+)?\z/, shown.min_by(&:to_f), attributes)
      assert_equal 1, root.scan(" width=").size, attributes
      assert_includes ["", "stroke-width:2;"], root[/ style="([^"]*)"/, 1].to_s.strip, attributes
    end
  end

  def test_an_svg_without_a_size
    ["", 'width="100%" height="100%"', 'width="10mm" height="10mm"', 'width="10"', 'viewBox="0 0 0 0"', 'viewBox="0 0 -1 5"',
     'viewBox="0 0 10"', 'viewBox="0 0 10 10 10"', 'viewBox="none"', 'width="0" height="0"', 'width="auto" height="5"', 'width="1e99" height="1"',
     'width="NaN" height="1"', 'width="-5" height="5"', "viewBox=\"0 0 #{"9" * 400} 1\"", "width=\"#{"9" * 400}\" height=\"1\""].each do |attributes|
      message = refused(attributes) { read_svg("<svg #{attributes}><rect width=\"5\" height=\"5\"/></svg>") }
      assert_includes message, "\"logo.svg\" doesn't say how big it is", attributes
      assert_includes message, "<svg viewBox=\"0 0 100 100\" ...>"
    end
    in_language(:ja) do
      message = refused { read_svg("<svg/>") }
      assert_includes message, "\"logo.svg\" には大きさが書いてありません"
      assert_includes message, "例：<svg viewBox=\"0 0 100 100\" ...>"
    end
  end

  def test_what_may_stand_around_an_svg
    path = '<path d="M0 0L9 9"/>'
    root = 'viewBox="0 0 10 10" width="10" height="10"'
    xmlns = 'xmlns="http://www.w3.org/2000/svg"'
    [
      "\uFEFF#{svg(path)}", "\n \t#{svg(path)}\r\n", "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n#{svg(path)}", "<!-- <svg> -->#{svg(path)}<!-- -->",
      "<!DOCTYPE svg>#{svg(path)}", "<!DOCTYPE svg PUBLIC \"-//W3C//DTD SVG 1.1//EN\"\n \"http://www.w3.org/Graphics/SVG/1.1/DTD/svg11.dtd\">#{svg(path)}",
      "#{svg(path)}<svg/>#{SECRET}", "<svg #{root}>#{path}</svg>", "<svg #{xmlns} #{root}>#{path}</svg>",
      "<svg:svg xmlns:svg=\"http://www.w3.org/2000/svg\" #{root}><svg:path d='M0 0L9 9'/></svg:svg>", "<svg:svg #{root}><svg:path d=\"M0 0L9 9\"/></svg:svg>",
      "<x:svg xmlns:x=\"http://www.w3.org/2000/svg\" xmlns=\"urn:other\" #{root}><path/><x:path d=\"M0 0L9 9\"/></x:svg >",
      "<svg\n#{root}\n><path\n d\n=\n\"M0 0L9 9\"\n/></svg\n>"
    ].each { |text| assert_equal svg(path), copy_of(text), text }
  end

  # As Inkscape saves it, with what other apps add: draw.io its whole diagram
  # (content), Illustrator the names of layers (data-name).
  def test_an_svg_keeps_its_drawing_and_nothing_else
    copy = copy_of(<<~TEXT)
      <?xml version="1.0" encoding="UTF-8" standalone="no"?>
      <!-- Created with Inkscape by #{SECRET} -->
      <?app #{SECRET}?>
      <svg xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:cc="http://creativecommons.org/ns#"
         xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#" xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink"
         xmlns:sodipodi="http://sodipodi.sourceforge.net/DTD/sodipodi-0.dtd" xmlns:inkscape="http://www.inkscape.org/namespaces/inkscape"
         viewBox="0 0 10 10" width="10" height="10" sodipodi:docname="#{SECRET}.svg" sodipodi:docbase="/Users/mei/Desktop"
         inkscape:export-filename="/Users/mei/Desktop/#{SECRET}.png" content="&lt;mxfile host=&quot;/Users/mei&quot;&gt;" onload="#{SECRET}">
        <title>#{SECRET}</title><desc>#{SECRET}</desc>
        <metadata id="metadata7"><rdf:RDF><cc:Work rdf:about=""><dc:title/><dc:creator>#{SECRET}</dc:creator></cc:Work></rdf:RDF></metadata>
        <sodipodi:namedview id="base" inkscape:current-layer="#{SECRET}"><inkscape:grid id="grid1"/></sodipodi:namedview>
        #{SECRET}
        <script>"#{SECRET}"</script>
        <style type="text/css">
          /* #{SECRET} */ @import "file:///Users/mei/a.css"; @import url("/Users/mei/a;b.css");
          @font-face { font-family: "Mei"; src: url('file:///Users/mei/mei.ttf'), url(/Users/mei/mei.woff ) }
          path>.a { fill: url(#g); stroke: url( "#g" ) } /* #{SECRET}
        </style>
        <g inkscape:label="#{SECRET}" inkscape:groupmode="layer" id="layer1" data-name="#{SECRET}" aria-label="#{SECRET}">
          <!-- #{SECRET} -->
          <path style="fill:#cc342d;/* #{SECRET} */stroke:none" d="M0 0L9 9" inkscape:original-d="#{SECRET}" onclick="#{SECRET}"/>
          <image xlink:href="file:///Users/mei/cat.jpg" sodipodi:absref="/Users/mei/cat.jpg" width="5" height="5"/>
          <image href="../mei/cat.jpg" x="5"/><use href="/Users/mei/a.svg#b"/><use xlink:href=" #layer2"/>
          <a xlink:href="https://example.com/mei" xlink:title="#{SECRET}" target="mei"><rect width="1" height="1" fill="url(/Users/mei/a.svg#c) red"/></a>
          <foreignObject width="5" height="5"><body xmlns="http://www.w3.org/1999/xhtml"><p>#{SECRET}</p><svg/></body></foreignObject>
          <text x="1"><title>#{SECRET}</title>cat<tspan dy="1"> sat</tspan><!-- #{SECRET} --></text>
          <other>#{SECRET}<path d="#{SECRET}"/></other>
          <image><animate attributeName="xlink:href" values="/Users/mei/1.jpg;/Users/mei/2.jpg"/><set attributeName="x" to="2"/>
            <set attributeName="onclick" to="#{SECRET}"/><set attributeName=" href" to="#{SECRET}"/></image>
        </g>
      </svg>
      <!-- #{SECRET} -->
    TEXT
    ["35.6586", "Users/mei", "example.com"].each { |record| refute_includes copy, record }
    style = <<~CSS.chomp
      \s @import &quot;&quot;; @import url();
          @font-face { font-family: &quot;Mei&quot;; src: url(), url() }
          path&gt;.a { fill: url(#g); stroke: url( &quot;#g&quot; ) }\s
    CSS
    assert_equal svg('<style type="text/css">STYLE</style><g id="layer1">' \
                     '<path style="fill:#cc342d; stroke:none" d="M0 0L9 9"/><image width="5" height="5"/>' \
                     '<image x="5"/><use/><use xlink:href="#layer2"/><a><rect width="1" height="1" fill="url() red"/></a>' \
                     '<text x="1">cat<tspan dy="1"> sat</tspan></text><image><set attributeName="x" to="2"/></image></g>'),
                 copy.sub(%r{(?<=css">).*(?=</style>)}m, "STYLE")
    assert_equal style.split, copy[%r{css">(.*)</style>}m, 1].split
  end

  # A browser reads a style in more ways than one would write it.
  def test_names_of_other_files_written_in_odd_ways
    {
      'a{fill:\75rl(mei.svg)}' => "a{fill:url()}", 'a{fill:\000055\52 L( "mei.svg" ) red}' => "a{fill:url() red}", 'a{fill:u\rl(mei.svg)}' => "a{fill:url()}",
      'a{fill:URL(mei.svg)}' => "a{fill:url()}", 'a{fill:u/**/rl(mei)}' => "a{fill:u rl(mei)}", # (that is no address, and may not become one)
      '@\69mport "mei.css";a{}' => '@import "";a{}', "@IMPORT/* */\n'mei.css' print;a{}" => "@IMPORT \n\"\" print;a{}", '@import "mei.css' => '@import ""',
      'a{fill:url("mei.svg' => "a{fill:url()", "a{fill:url(mei.svg" => "a{fill:url()", 'a{fill:url("a\"mei.svg")}' => "a{fill:url()}",
      "a{fill:url('a\\'mei.svg')}" => "a{fill:url()}", 'a{fill:url(a\)mei.svg)}' => "a{fill:url()}", "a{fill:url(a'mei.svg)}" => "a{fill:url()}",
      "a{b:'\n;fill:url(mei.svg)}" => "a{b:'\n;fill:url()}", "a{b:\"a\\\nb\";fill:url(mei.svg)}" => "a{b:\"ab\";fill:url()}"
    }.each { |style, copy| assert_equal "<style>#{copy}</style>", drawn("<style>#{style}</style>").gsub("&quot;", "\""), style }
    # An @import ends at its ;, so the font below stays.
    ["@import url(mei.css);a{font-family:\"M\"}", "@import 'mei.css';a{font-family:\"M\"}", "@import;a{font-family:\"M\"}"].each do |style|
      once = read_svg(svg("<style>#{style}</style>")).data
      assert_includes once, "a{font-family:&quot;M&quot;}"
      refute_includes once, "mei"
      assert_equal once, read_svg(once).data
    end
    # A new line in an attribute is a space, so this 'word' is closed.
    assert_equal "<g style=\"b:' ';fill:url();b:''\"/>", drawn("<g style=\"b:'&#10;';fill:url(mei.svg);b:''\"/>")
    [
      "a{font-family:\"/*\", '*/ url(a'}", '.\31 a{b:"\30a2 \"\\\\"}'.gsub('\"', '\22 '), "@namespace url(http://www.w3.org/2000/svg);", "a{fill:url(#b);b:url()}", "a{b:url(  )}", "a{b:\\"
    ].each { |style| assert_equal "<style>#{style}</style>", drawn("<style>#{style}</style>").gsub("&quot;", "\""), style }
    assert_equal '<g id="a/*b" class="\\a /*"/>', drawn('<g id="a/*b" class="\\a /*"/>')
  end

  def test_an_svg_from_an_old_illustrator
    copy = copy_of(<<~TEXT)
      <?xml version="1.0" encoding="utf-8"?>
      <!DOCTYPE svg PUBLIC "-//W3C//DTD SVG 1.0//EN"    "http://www.w3.org/TR/2001/REC-SVG-20010904/DTD/svg10.dtd" [
        <!ENTITY ns_extend "http://ns.adobe.com/Extensibility/1.0/">
        <!ENTITY ns_ai 'http://ns.adobe.com/AdobeIllustrator/10.0/'>
        <!ENTITY ns_svg "http://www.w3.org/2000/svg"> <!-- <!ENTITY st0 "fill:blue;"> ]> -->
        <!ENTITY ns_xlink "http://www.w3.org/1999/xlink">
        <!ENTITY cat "&#29483;&#x1F408;">
        <!ENTITY st0 "fill:#CC342D;font-family:'Helvetica';">
        <!ATTLIST svg
          xmlns:a3 CDATA #IMPLIED
          a3:scriptImplementation CDATA #IMPLIED>
      ]>
      <svg xmlns:x="&ns_extend;" xmlns:i="&ns_ai;" xmlns="&ns_svg;" xmlns:xlink="&ns_xlink;" i:viewOrigin="1 2" viewBox="0 0 10 10" width="10" height="10">
        <switch>
          <foreignObject requiredExtensions="&ns_ai;" x="0" y="0" width="1" height="1"><i:pgfRef xlink:href="#adobe_illustrator_pgf"/></foreignObject>
          <g i:extraneous="self"><path i:knockout="Off" style="&st0;stroke:none" d="M0 0L9 9"/><text>&cat; &lt;3</text></g>
        </switch>
        <i:pgf id="adobe_illustrator_pgf">#{SECRET}</i:pgf>
      </svg>
    TEXT
    assert_equal svg("<switch><g><path style=\"fill:#CC342D;font-family:'Helvetica';stroke:none\" d=\"M0 0L9 9\"/><text>猫🐈 &lt;3</text></g></switch>"),
                 copy
  end

  def test_letters_and_quotes_in_an_svg
    {
      '<text>a &amp; b &#60; &#x3c; &gt; &quot; &apos; &#233;</text>' => '<text>a &amp; b &lt; &lt; &gt; &quot; \' é</text>',
      '<text>a<![CDATA[<b> & ]]>c</text>' => '<text>a&lt;b&gt; &amp; c</text>', "<path id='say \"hi\"'/>" => '<path id="say &quot;hi&quot;"/>',
      "<path id=\"it's>\"/>" => '<path id="it\'s&gt;"/>', '<path style="font-family:&quot;A B&quot;"></path>' => '<path style="font-family:&quot;A B&quot;"></path>',
      '<style>/*<![CDATA[*/ a>b{} /*]]>*/</style>' => '<style>  a&gt;b{}  </style>', '<style/>' => '<style/>', '<g><!-- - -- ></g> --></g>' => '<g></g>',
      '<text xml:space="preserve"> a  <a> b </a> </text>' => '<text xml:space="preserve"> a  <a> b </a> </text>', '<text></text>' => '<text></text>',
      '<style><g>a{}</g>b{}</style>' => '<style>b{}</style>', '<g xmlns:y="urn:x"><y:g y:id="a"/><path y:d="a" id="b"/></g>' => '<g><path id="b"/></g>',
      '<g xmlns:y="http://www.w3.org/2000/svg"><y:path id="b"/></g><y:path/>' => '<g><path id="b"/></g>',
      '<g xmlns="urn:x"><g/></g><g/>' => '<g/>', '<g xmlns="urn:x"/><g/>' => '<g/>',
      '<use xmlns:l="http://www.w3.org/1999/xlink" l:href="#a" href="#b"/>' => '<use xlink:href="#a" href="#b"/>'
    }.each { |inside, copy| assert_equal copy, drawn(inside), inside }
  end

  def test_photos_inside_an_svg_have_no_records_either
    before = segment(0xE1, exif(6)) + segment(0xFE, SECRET)
    photo = jpg(before:, tail: SECRET)
    icon = png(before: chunk("tEXt", "Author\0#{SECRET}"), tail: SECRET)
    lines = base64(photo).scan(/.{1,76}/)
    [
      %(<image width="5" height="5" xlink:href="data:image/jpeg;base64,#{base64(photo)}"/>), %(<image href=' data:image/jpg;BASE64 ,#{lines.join("\n")}'/>),
      %(<image href="data:image/jpeg;base64,#{lines.join("&#10;")}"/>), %(<image href="data:image/png;charset=x;base64,#{base64(photo)}"/>),
      %(<image href="data:image/jpeg,#{photo.unpack("C*").map { format("%%%02x", _1) }.join}"/>),
      %(<feImage href="data:image/jpeg;base64,#{base64(photo).gsub("+", "%2B").gsub("/", "%2f").gsub("=", "%3D")}"/>),
      %(<style>a{fill:url(data:image/jpeg;base64,#{base64(photo)})}</style>), %(<g style="fill:url( &quot;data:image/jpeg;base64,#{base64(photo)}&quot; )"/>),
      %(<g fill="url('data:image/jpeg;base64,#{base64(photo)}')"/>)
    ].each do |inside|
      copy = drawn(inside)
      assert_includes copy, "data:image/jpeg;base64,", inside[0, 60]
      copy, = pictures(copy)
      refute_includes copy, "35.6586", inside[0, 60]
      # The browser turns a photo in an SVG, so its copy says how, and nothing else.
      turn = segment(0xE1, "Exif\0\0MM\0*\0\0\0\x08\0\x01\x01\x12\0\x03\0\0\0\x01\0\x06\0\0\0\0\0\0")
      assert_equal jpg(before: turn), copy, inside[0, 60]
      assert_equal [6, 7, 13], read(copy).then { [_1.turn, _1.width, _1.height] }
    end
    assert_equal %(<image href="data:image/png;base64,#{base64(png)}"/>), drawn(%(<image href="data:image/png;base64,#{base64(icon)}"/>))
    assert_equal %(<image href="data:image/jpeg;base64,#{base64(jpg)}"/>), drawn(%(<image href="data:;base64,"/><image href="data:image/jpeg;base64,#{base64(jpg)}"/>))
      .sub("<image/>", "")
  end

  def test_an_svg_inside_an_svg
    photo = "<image href=\"data:image/jpeg;base64,#{base64(jpg(after: segment(0xFE, SECRET)))}\"/><!-- #{SECRET} -->"
    clean = "<image href=\"data:image/jpeg;base64,#{base64(jpg)}\"/>"
    wrap = ->(text) { svg("<image href=\"data:image/svg+xml;base64,#{base64(text)}\"/>") }
    assert_equal wrap.(svg(clean)), copy_of(wrap.(svg(photo)))
    written = svg("<image href='data:image/svg+xml;utf8,#{svg(photo).gsub("%", "%25").gsub("&", "&amp;").gsub("<", "&lt;")}'/>")
    assert_equal wrap.(svg(clean)), copy_of(written)
    assert_equal wrap.(wrap.(wrap.(svg(clean)))), copy_of(wrap.(wrap.(wrap.(svg(photo)))))
    assert_includes refused { read_svg(wrap.(wrap.(wrap.(wrap.(svg))))) }, "asobi can't read \"logo.svg\"", "no end of them"
    small = copy_of(wrap.("<svg width=\"8\" height=\"0.5\"/>"))
    assert_includes pictures(small).first, 'width="8" height="0.5" viewBox="0 0 8 0.5"', "one inside another is as big as it says"
  end

  def test_other_pictures_inside_an_svg
    webp = "RIFF\x24\0\0\0WEBPVP8 \x18\0\0\0".b
    assert_includes refused { drawn("<image href=\"data:image/webp;base64,#{base64(webp)}\"/>") }, "\"logo.svg\" is another kind (SVG + WebP)"
    assert_includes refused { drawn("<image href=\"data:image/gif;base64,#{base64("GIF89a")}\"/>") }, "(SVG + GIF)"
    assert_includes refused { drawn("<image href=\"data:image/jpeg;base64,#{base64(jpg(finish: ""))}\"/>") }, "asobi can't read \"logo.svg\""
    assert_includes refused { drawn("<image href=\"data:image/png;base64,#{base64(png(width: 9000, height: 9000))}\"/>") }, "too big (9000 × 9000 px)"
    assert_includes refused { drawn("<image href=\"data:image/png;base64,\"/>") }, "asobi can't read \"logo.svg\""
    # What is no picture is left out; a font is not a picture, and stays in a style.
    assert_equal "<image/><image/><use/>", drawn('<image href="data:text/html,mei"/><image href="data:,"/><use href="javascript:mei()"/>')
    %w[data:font/woff2;base64,d09GMgAB data:application/x-font-ttf;charset=utf-8;base64,AAEAAAAP data:application/font-woff;base64,d09GRgAB].each do |font|
      css = "@font-face{font-family:M;src:url(#{font}) format('woff')}"
      assert_equal "<style>#{css}</style>", drawn("<style>#{css}</style>")
    end
  end

  def test_an_svg_that_is_not_whole_or_not_an_svg
    {
      "not closed" => SVG, "a tag not closed" => svg("<g>"), "closed twice" => svg("</g>"), "crossed" => svg("<g><a></g></a>"), "another end" => "#{SVG}</Svg>",
      "a web page" => "<!DOCTYPE html>\n<html><body>#{svg}</body></html>", "another language" => "<svg xmlns=\"urn:other\" viewBox=\"0 0 1 1\"/>",
      "a piece of one" => "<path d=\"M0 0\"/>", "words before it" => "logo #{svg}", "words before its tag" => "<!-- -->logo#{svg}", "nothing" => "<?xml version=\"1.0\"?>",
      "a value without quotes" => svg("<g id=a/>"), "a name without a value" => svg("<g id/>"), "a value twice" => svg("<g id=\"a\" id=\"b\"/>"),
      "values that touch" => svg("<g id=\"a\"x=\"b\"/>"), "a < in a value" => svg("<g id=\"<\"/>"), "a < alone" => svg("<text>1 < 2</text>"),
      "an & alone" => svg("<text>cat & dog</text>"), "nobody's entity" => svg("<text>&nbsp;</text>"), "one in a value" => svg("<g id=\"&cat;\"/>"),
      "no character" => svg("<text>&#0;</text>"), "half a character" => svg("<text>&#xD83D;</text>"), "past the last one" => svg("<text>&#x110000;</text>"),
      "a comment without an end" => svg("<!-- "), "a CDATA without one" => svg("<text><![CDATA[a</text>"), "a note without one" => "<?xml #{svg}",
      "a DOCTYPE inside" => svg("<!DOCTYPE svg>"), "a DOCTYPE without an end" => "<!DOCTYPE svg [ <!ENTITY a \"b\"> #{svg}",
      "a file as an entity" => "<!DOCTYPE svg [<!ENTITY a SYSTEM \"file:///etc/passwd\">]>#{svg("<text>&a;</text>")}",
      "tags in an entity" => "<!DOCTYPE svg [<!ENTITY a \"<g/>\">]>#{svg("&a;")}", "a byte XML has not" => svg("<text>\0</text>"), "another one" => svg("<text>\e</text>"),
      "Shift_JIS" => svg("<text>猫</text>").encode("Shift_JIS"), "UTF-16" => "\uFEFF#{svg}".encode("UTF-16LE"), "a name too long" => svg("<#{"g" * 300}/>"),
      "too deep" => svg("<g>" * 5000 + "</g>" * 5000)
    }.each do |what, text|
      assert_includes refused(what) { read_svg(text) }, "asobi can't read \"logo.svg\"", what
    end
    assert_equal "<g>" * 4999 + "</g>" * 4999, drawn("<g>" * 4999 + "</g>" * 4999)
  end

  # A few words that spell out gigabytes.
  def test_entities_that_grow
    grow = ("b".."z").map { |name| "<!ENTITY #{name} \"#{"&#{name.ord.pred.chr};" * 10}\">" }.join
    [
      "<!DOCTYPE svg [<!ENTITY a \"#{"x" * 100}\">#{grow}]>#{svg("<text>&z;</text>")}",
      "<!DOCTYPE svg [<!ENTITY a \"#{"x" * 50_000}\">]>#{svg("<text>#{"&a;" * 20_000}</text>")}",
      "<!DOCTYPE svg [<!ENTITY a \"#{"x" * 50_000}\">]>#{svg("<g id=\"#{"&a;" * 20_000}\"/>")}",
      "<!DOCTYPE svg [<!ENTITY a \"&a;\">]>#{svg("<text>&a;</text>")}"
    ].each do |text|
      taken = bytes_taken { assert_includes refused { read_svg(text) }, "asobi can't read" }
      assert_operator taken, :<, 60_000_000, text[0, 40]
    end
  end

  def test_an_svg_whose_copy_grows_too_long
    message = refused { read_svg(svg("<g id='#{"\"" * 2_000_000}'/>")) }
    assert_includes message, "\"logo.svg\" is too big (11.4 MB)"
  end

  def test_the_copy_of_a_copy_is_the_same
    text = svg("<style>a{fill:url( '#b' )}/* */</style><image href=\"data:image/jpeg;base64,#{base64(jpg(before: segment(0xE1, exif(3))))}\"/>")
    once = read_svg(text).data
    refute_equal text.b, once
    assert_equal once, read_svg(once).data
  end

  # Long odd files take a time and a memory that grow with their length, not
  # with its square.
  def test_long_odd_svgs
    long = ->(piece, size = 200_000) { piece * (size / piece.bytesize) }
    {
      "tags" => svg(long.("<g/>")), "open tags" => SVG + long.("<g>"), "ends" => SVG + long.("</g>"), "styles" => svg("#{long.("<style>")}a{}#{long.("</style>")}"),
      "less" => long.("<"), "less inside" => SVG + long.("<"), "comments" => SVG + long.("<!--"), "notes" => SVG + long.("<?"), "quotes" => svg("<g id='#{long.("\"")}'/>"),
      "a name" => SVG + "<" + long.("a"), "an attribute" => SVG + "<g " + long.("a"), "spaces" => long.(" "), "spaces in a tag" => SVG + "<g" + long.(" "),
      "spaces around =" => SVG + "<g a" + long.(" ") + "=" + long.(" "), "attributes" => SVG + "<g" + (0..20_000).map { " a#{_1}=\"\"" }.join,
      "prefixes" => svg((0..5000).map { "<g xmlns:p#{_1}=\"u\">" }.join), "&" => svg("<text>#{long.("&")}</text>"), "&a" => svg("<text>&#{long.("a")}</text>"),
      "&lt;" => svg("<text>#{long.("&lt;")}</text>"), "DOCTYPE" => "<!DOCTYPE " + long.("\""), "entities" => "<!DOCTYPE svg [" + long.("<!ENTITY a \""),
      "spaces in it" => "<!DOCTYPE svg [" + long.(" "), "notes in a style" => svg("<style>#{long.("/*")}</style>"), "url(" => svg("<style>#{long.("url(")}</style>"),
      "url(\"" => svg("<style>#{long.("url(\"")}'</style>"), "url('" => svg("<style>#{long.("url('")}\"</style>"), "url( " => svg("<style>#{long.("url(     ")}</style>"),
      "url(#{" " * 9}" => svg("<style>url(#{long.(" ")}</style>"), "url(a " => svg("<style>#{long.("url(a ")}</style>"), "url('') " => svg("<style>#{long.("url('')  ")}</style>"),
      "@import" => svg("<style>#{long.("@import ")}</style>"), "@import \"" => svg("<style>#{long.("@import \"\n")}'</style>"),
      "@import  " => svg("<style>@import#{long.(" ")}</style>"), "@import and notes" => svg("<style>@import#{long.("/**/")}</style>"),
      ";" => svg("<style>/**/#{long.(";")}</style>"), "\\" => svg("<style>#{long.("\\")}</style>"), "\\75" => svg("<style>#{long.("\\75 ")}</style>"), "\\\"" => svg("<style>'#{long.("\\\"")}</style>"),
      "width" => "<svg viewBox=\"0 0 1 1\" style=\"#{long.("width ")}\"/>", "width  " => "<svg viewBox=\"0 0 1 1\" style=\"width#{long.(" ")}\"/>",
      "viewBox" => "<svg viewBox=\"#{long.("1 ")}\"/>", "viewBox  " => "<svg viewBox=\"1#{long.(" ")}1 1 1\"/>", "data:" => svg("<image href=\"data:image/#{long.(";")},\"/>"),
      "% in data" => svg("<image href=\"data:image/png,#{long.("%")}\"/>")
    }.each do |what, text|
      Timeout.timeout(20, nil, "too slow: #{what}") do
        taken = bytes_taken do
          read_svg(text)
        rescue ArgumentError => e
          assert_match(/logo\.svg/, e.message, what)
        end
        assert_operator taken, :<, 40_000_000, what
      end
    end
  end

  def test_long_values_in_an_svg_take_little_memory
    long = "a" * 2_000_000
    ["<path d=\"#{long}\"/>", "<path d='#{long}'/>", "<text>#{long}</text>", "<style>#{long}</style>", "<style>url(#{long})</style>", "<!--#{long}-->",
     "<style>url('#{long}')</style>", "<style>/*#{long}</style>", "<style>\\ '#{long}</style>", "<style>\\ \"#{long}\"</style>",
     "<image href=\"data:image/jpeg;base64,#{base64(jpg(before: segment(0xFE, "a" * 60_000) * 30))}\"/>", "<g#{" " * 2_000_000}/>"].each do |inside|
      taken = bytes_taken { drawn(inside) }
      assert_operator taken, :<, 50_000_000, inside[0, 40] # a pattern that keeps every step would take 92 MB
    end
  end

  def test_an_svg_cut_anywhere_is_told_so
    whole = "\uFEFF<?xml version=\"1.0\"?><!DOCTYPE svg [<!ENTITY a \"猫\">]><!-- --><svg viewBox=\"0 0 1 1\"><style><![CDATA[a{}]]></style>" \
            "<text id='b'>&a;</text><image href=\"data:image/png;base64,#{base64(png)}\"/></svg >".b
    assert_equal [1, 1], read_svg(whole).then { [_1.width, _1.height] }
    whole.bytesize.times { |length| refused(length) { read_svg(whole.byteslice(0, length)) } }
  end

  # ---- broken files ----

  # Whatever happened to a file, asobi reads it or says what is wrong with it.
  # When it reads it, no record that was in it is in the copy, and the copy is
  # a file asobi can read.
  def test_files_changed_at_random
    random = Random.new(20_261_225)
    files_with_records.each do |name, (plain, whole)|
      good = 0
      Timeout.timeout(120, nil, "too slow: #{name}") do
        2000.times do |i|
          file = read_or_told(changed(whole, random, i.odd? ? plain : nil), name) or next
          good += 1
          assert_equal file.data, read(file.data, name:).data, name
          # (A piece of a good file may land right in front of a record and
          # make it part of the picture. Only noise can't do that.)
          [file.data, *pictures(file.data)].each { |copy| refute_includes copy, "35.6586", name } if i.even?
        end
      end
      assert_operator good, :>, 100, "#{name}: many changes do no harm"
    end
  end

  # One of each kind: with nothing to leave out, and full of records.
  def files_with_records
    gamma = chunk("gAMA", "\0\0\xB1\x8F")
    record = segment(0xE1, exif(6)) + segment(0xFE, SECRET)
    note = "<!-- #{SECRET} --><title>#{SECRET}</title><metadata a:b=\"#{SECRET}\"><c:d>#{SECRET}</c:d></metadata>" \
           "<g data-name=\"#{SECRET}\">#{SECRET}</g><image href=\"/Users/#{SECRET}\"/>"
    drawing = "<style>a{fill:url(#b)}</style><text x='1'>&amp;</text>"
    photo = "<image href=\"data:image/jpeg;base64,#{base64(jpg(before: record))}\"/>"
    {
      "cat.png" => [png(before: gamma), png(before: chunk("tEXt", SECRET) + gamma, after: chunk("eXIf", SECRET), tail: SECRET)],
      "cat.jpg" => [jpg(scans: 3), jpg(before: record + segment(0xE0, JFIF) + icc(profile(records: true)).join + record, scans: 3, tail: record)],
      "logo.svg" => [svg(drawing), "<?xml version=\"1.0\"?>#{svg("#{note}#{drawing}#{photo}#{note}")}#{note}"]
    }
  end

  def test_noise
    random = Random.new(1225)
    ["", "\x89PNG\r\n\x1A\n", "\x89PNG\r\n\x1A\n\0\0\0\x0DIHDR", "\xFF\xD8", "\xFF\xD8\xFF\xE1\0\x30Exif\0\0MM\0*", "\xFF\xD8\xFF\xC0\0\x11\x08", "<svg", SVG, "<!DOCTYPE svg [",
     "\0\0\0\x18ftyp", "RIFF"].each do |start|
      200.times do
        read_or_told(start.b + random.bytes(random.rand(200)), "noise.png")
        read_or_told(start.b + Array.new(random.rand(60)) { random.rand(32..126).chr }.join, "noise.svg")
      end
    end
  end

  # The file in +bytes+, or nil when asobi says what is wrong with it. Any
  # other error is a mistake of asobi's.
  def read_or_told(bytes, name)
    file = read(bytes, name:)
    assert_operator file.width, :>, 0
    assert_operator file.height, :>, 0
    file
  rescue ArgumentError => e
    assert_match(/#{name}.*(image\(|viewBox)/, e.message)
    nil
  end

  # +bytes+ after one to four accidents: a byte that changed, a piece that is
  # gone, noise (or a piece of +plain+) in between, a number as big or as
  # small as they get, an end that is missing.
  def changed(bytes, random, plain = nil)
    bytes = bytes.b
    random.rand(1..4).times do
      at = random.rand(bytes.bytesize + 1)
      some = random.rand(1..40)
      case random.rand(10)
      when 0..3 then bytes[at, 1] = random.bytes(1)
      when 4, 5 then bytes[at, some] = ""
      when 6, 7 then bytes.insert(at, plain ? plain.b.byteslice(random.rand(plain.bytesize), some) : random.bytes(some))
      when 8 then bytes[at, 4] = ["\xFF\xFF\xFF\xFF", "\x7F\xFF\xFF\xFF", "\0\0\0\0", "\0\0\0\1"][random.rand(4)].b
      else bytes = bytes.byteslice(0, at)
      end
    end
    bytes
  end

  def test_a_png_cut_anywhere_is_told_so
    whole = png(before: chunk("tEXt", SECRET) + chunk("gAMA", "\0\0\xB1\x8F"))
    whole.bytesize.times { |length| refused(length) { read(whole.byteslice(0, length)) } }
  end
end
