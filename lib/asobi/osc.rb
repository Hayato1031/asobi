# frozen_string_literal: true

module Asobi
  # Reads OSC packets (Open Sound Control) as far as asobi needs them: for
  # each message, its address and its first number, and when a bundle's
  # time tag asks it to wait (DESIGN.md section 17). And writes the one kind
  # asobi sends, a message (section 18). Only bytes: no sockets here
  # (Live::OSCIn and Live::OSCOut have them). Not loaded by require "asobi";
  # asobi/live loads it.
  #
  #   Asobi::OSC.read(bytes)   # => [#<data Asobi::OSC::Message address="/bass", number=0.62, at=nil>]
  #   Asobi::OSC.write("/note", [60, 0.5, "piano"])   # => "/note\0\0\0,ifs\0\0\0\0 ..."
  #
  # Whatever the bytes, read never raises: anything it cannot read is left
  # out, and a message keeps what was read before the place it could not.
  module OSC
    # +number+: the first number (a Float), or nil when the message has
    # none. +at+: when to let it out (Unix seconds, a Float), or nil for at
    # once.
    Message = Data.define(:address, :number, :at)

    MAX_PACKET = 65_536   # bytes in one packet
    MAX_MESSAGES = 256    # messages read from one packet
    MAX_ADDRESS = 255     # bytes in an address
    MAX_DEPTH = 8         # bundles inside bundles
    AHEAD = 2.0           # seconds a time tag may wait
    NTP_TO_UNIX = 2_208_988_800 # seconds from 1900 (NTP) to 1970 (Unix)
    IMMEDIATELY = 1       # the time tag that means "at once"
    BUNDLE = "#bundle\0".b.freeze
    COMMA = ",".ord
    SLASH = "/".ord

    # Arguments skipped by their size in bytes (s, S and b are read by
    # their own length).
    FIXED = { "c" => 4, "r" => 4, "m" => 4, "t" => 8, "N" => 0, "I" => 0, "[" => 0, "]" => 0 }.freeze
    # The numbers: unpack format and size.
    NUMBERS = { "i" => ["l>", 4], "f" => ["g", 4], "d" => ["G", 8], "h" => ["q>", 8] }.freeze
    # What write sends a number as: its type tag. Anything else is a string (s).
    WRITTEN = { Integer => "i", Float => "f" }.freeze

    module_function

    # The messages in one packet, in the order they come.
    def read(bytes, now: Time.now.to_f)
      return [] unless bytes.is_a?(String) && bytes.bytesize <= MAX_PACKET

      found = []
      item(bytes.b, 0, bytes.bytesize, nil, 0, now, found)
      found
    end

    # The bytes of one message to +address+: +args+ are Integers (sent as 32
    # bits), Floats (32 bits) and Strings (UTF-8), as Asobi::Sending checked
    # them.
    def write(address, args = [])
      tags = args.map { WRITTEN.fetch(_1.class, "s") }
      values = args.zip(tags).map { |arg, tag| tag == "s" ? text(arg) : [arg].pack(NUMBERS[tag].first) }
      [text(address), text(",#{tags.join}"), *values].join
    end

    # +string+ as OSC writes it: its bytes, a NUL, and NULs up to 4 bytes.
    def text(string)
      bytes = "#{string}\0".b
      bytes.ljust(align(bytes.bytesize), "\0")
    end

    # One packet, or one element of a bundle: data[from...to].
    def item(data, from, to, time, depth, now, found)
      return if found.size >= MAX_MESSAGES || from >= to

      if data.getbyte(from) == SLASH
        message = message(data, from, to, time, now)
        found << message if message
      elsif to - from >= 16 && data.byteslice(from, 8) == BUNDLE && depth < MAX_DEPTH
        bundle(data, from, to, depth + 1, now, found)
      end
    end

    # A bundle: "#bundle\0", a time tag, then elements (an int32 size and
    # that many bytes). An element whose size is a lie (negative, or past
    # the end) ends the bundle; the elements before it are kept.
    def bundle(data, from, to, depth, now, found)
      time = data.unpack1("Q>", offset: from + 8)
      at = from + 16
      while at + 4 <= to && found.size < MAX_MESSAGES
        size = data.unpack1("l>", offset: at)
        return if size.negative? || size > to - at - 4

        item(data, at + 4, at + 4 + size, time, depth, now, found)
        at += 4 + size
      end
    end

    # A message: the address (up to its NUL, padded to 4 bytes), the type
    # tags (starting with ","; none: no arguments), then the arguments. Only
    # the first number counts; the arguments before it are skipped. A type
    # asobi does not know, or an argument cut off by the end, stops the
    # reading there.
    def message(data, from, to, time, now)
      nul = data.index("\0", from)
      return nil if nul.nil? || nul >= to || nul - from > MAX_ADDRESS

      address = data.byteslice(from, nul - from)
      return nil unless address.match?(%r{\A/[!-~]*\z}n)

      Message.new(address: -address.force_encoding(Encoding::UTF_8), number: number(data, from, pad(from, nul), to),
                  at: when_to(time, now))
    end

    # The first number of a message whose type tags start at +at+.
    def number(data, from, at, to)
      return nil unless at < to && data.getbyte(at) == COMMA

      nul = data.index("\0", at)
      tags = data.byteslice(at + 1, (nul.nil? || nul >= to ? to : nul) - at - 1)
      at = nul && nul < to ? pad(from, nul) : to
      tags.each_char do |tag|
        case tag
        when "T" then return 1.0
        when "F" then return 0.0
        when "i", "f", "d", "h"
          format, size = NUMBERS[tag]
          return nil if at + size > to

          value = data.unpack1(format, offset: at)
          return tag == "f" ? short(value) : value.to_f if value.finite?

          at += size
        when "s", "S"
          nul = data.index("\0", at)
          return nil if nul.nil? || nul >= to

          at = pad(from, nul)
        when "b"
          return nil if at + 4 > to

          size = data.unpack1("l>", offset: at)
          return nil if size.negative? || size > to - at - 4

          at = from + align(at + 4 + size - from)
        else
          size = FIXED[tag]
          return nil if size.nil? || at + size > to

          at += size
        end
      end
      nil
    end

    # Just past the NUL at +nul+, padded to 4 bytes from the message's start.
    def pad(from, nul) = from + align(nul + 1 - from)

    def align(count) = (count + 3) & ~3

    # A float32 as the fewest digits that read back as the same float32
    # (0.62, not 0.6200000047683716): the number the sender wrote.
    def short(value)
      packed = [value].pack("g")
      1.upto(9) do |digits|
        decimal = format("%.#{digits}g", value).to_f
        return decimal if [decimal].pack("g") == packed
      end
      value
    end

    # The Unix time a bundle's time tag names, when it is ahead of +now+ by
    # AHEAD seconds at most; nil (at once) for "immediately", the past, or
    # further ahead.
    def when_to(time, now)
      return nil if time.nil? || time == IMMEDIATELY

      at = (time >> 32) - NTP_TO_UNIX + ((time & 0xFFFF_FFFF) / 4_294_967_296.0)
      at > now && at - now <= AHEAD ? at : nil
    end
  end
end
