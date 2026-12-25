# frozen_string_literal: true

require "tmpdir"
require "zlib"

# Picture files put together byte by byte, for tests that need photos and
# logos: squares of colour that any program opens. (test/image_file_test.rb
# has its own, with the records of cameras and apps in them.)
module PhotoFiles
  RED = [255, 0, 0].freeze
  GREEN = [0, 255, 0].freeze
  BLUE = [0, 0, 255].freeze
  WHITE = [255, 255, 255].freeze
  CLEAR = [0, 0, 0, 0].freeze
  # Red and green over blue and white: whichever way it is turned, it shows.
  QUARTERS = [[RED, GREEN], [BLUE, WHITE]].freeze

  # A PNG of +rows+ of colours ([r, g, b] or [r, g, b, alpha], 0..255), each
  # a square of +each+ pixels.
  def png(rows, each: 1)
    lines = rows.flat_map do |row|
      ["\0".b + row.flat_map { |color| [color.size == 3 ? [*color, 255] : color] * each }.flatten.pack("C*")] * each
    end
    size = [rows.first.size * each, rows.size * each]
    "\x89PNG\r\n\x1A\n".b << png_chunk("IHDR", [*size, 8, 6, 0, 0, 0].pack("NNC5")) << png_chunk("IDAT", Zlib.deflate(lines.join)) <<
      png_chunk("IEND")
  end

  def png_chunk(kind, data = "") = [data.bytesize].pack("N") << kind.b << data.b << [Zlib.crc32(kind.b + data.b)].pack("N")

  # A JPG of +rows+ of colours, each a square of +each+ blocks of 8 x 8
  # pixels, all one colour. +turn+: what EXIF says about how the camera was
  # held (1..8).
  def jpg(rows, each: 1, turn: nil)
    blocks = rows.flat_map { |row| [row.flat_map { |color| [color] * each }] * each }
    size = [blocks.size * 8, blocks.first.size * 8]
    exif = "Exif\0\0MM\0*\0\0\0\x08\0\x01".b + [0x0112, 3, 1, turn, 0].pack("nnNnn") + "\0\0\0\0" if turn
    "\xFF\xD8".b << (exif ? jpg_segment(0xE1, exif) : "") << jpg_segment(0xDB, "\0" + "\x08" * 64) <<
      jpg_segment(0xC0, [8, *size, 3, 1, 0x11, 0, 2, 0x11, 0, 3, 0x11, 0].pack("CnnC*")) <<
      jpg_segment(0xC4, "\0" + "\0\0\0\x09" + "\0" * 12 + (0..8).to_a.pack("C*")) << jpg_segment(0xC4, "\x10\1" + "\0" * 16) <<
      jpg_segment(0xDA, [3, 1, 0, 2, 0, 3, 0, 0, 63, 0].pack("C*")) << jpg_pixels(blocks.flatten(1)) << "\xFF\xD9".b
  end

  def jpg_segment(marker, data) = [0xFF, marker, data.bytesize + 2].pack("CCn") << data.b

  # The colours of the blocks as a JPG packs them (Y, Cb and Cr): how many
  # bits the step from the last one takes, the step, and "nothing finer in
  # this block" (one bit). An FF is followed by 00.
  def jpg_pixels(colors)
    last = [128, 128, 128]
    bits = colors.map do |r, g, b|
      now = [0.299 * r + 0.587 * g + 0.114 * b, 128 - 0.168736 * r - 0.331264 * g + 0.5 * b, 128 + 0.5 * r - 0.418688 * g - 0.081312 * b]
      now = now.map { _1.round.clamp(0, 255) }
      steps = now.zip(last).map { _1 - _2 }
      last = now
      steps.map do |step|
        size = step.abs.bit_length
        "#{format("%04b", size)}#{format("%0#{size}b", step.negative? ? step + (1 << size) - 1 : step) if size.positive?}0"
      end.join
    end.join
    [bits + "1" * (-bits.size % 8)].pack("B*").gsub("\xFF".b, "\xFF\0".b)
  end

  # An SVG of +width+ x +height+ with +inside+ drawn in it.
  def svg_file(inside, width: 20, height: 10)
    %(<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 #{width} #{height}" width="#{width}" height="#{height}">#{inside}</svg>)
  end

  # Runs the block in a folder that holds +files+ (name => bytes), as in the
  # folder of a sketch, and hands it the folder.
  def in_folder(files = {})
    Dir.mktmpdir do |dir|
      dir = File.realpath(dir)
      files.each { |name, bytes| File.binwrite(File.join(dir, name), bytes) }
      yield dir
    end
  end
end
