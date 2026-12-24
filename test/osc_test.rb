# frozen_string_literal: true

require_relative "test_helper"
require_relative "osc_packets"
require "asobi/osc"
require "rbconfig"

# Reading OSC packets (DESIGN.md section 17, "受け口"): Asobi::OSC.read.
# Every packet here is put together with pack, as a sender would
# (test/osc_packets.rb). And writing the messages asobi sends (section 18):
# Asobi::OSC.write, against the same packets.
class OscTest < Minitest::Test
  include OscPackets

  OSC = Asobi::OSC
  NOW = 1_800_000_000.0 # 2027-01-15, the "now" of every read here

  def read(bytes, now: NOW) = OSC.read(bytes, now:)

  # The address and number of each message read.
  def pairs(bytes, now: NOW) = read(bytes, now:).map { [_1.address, _1.number] }

  # What any read answers, whatever the bytes: Messages with a good
  # address, a finite Float or nil, a time within AHEAD of now or nil.
  def assert_good(list, now = NOW)
    assert_kind_of Array, list
    assert_operator list.size, :<=, OSC::MAX_MESSAGES
    list.each do |found|
      assert_kind_of OSC::Message, found
      assert_match(%r{\A/[!-~]{0,254}\z}, found.address)
      assert_equal Encoding::UTF_8, found.address.encoding
      assert found.number.nil? || (found.number.is_a?(Float) && found.number.finite?), found.inspect
      assert found.at.nil? || (found.at > now && found.at <= now + OSC::AHEAD), found.inspect
    end
  end

  # ---- messages ----

  def test_a_message_is_its_address_its_first_number_and_when
    found = read(osc_message("/bass", "f", f32(0.62)))
    assert_equal [OSC::Message.new(address: "/bass", number: 0.62, at: nil)], found
    assert found.first.address.frozen?
    assert_equal Encoding::UTF_8, found.first.address.encoding
  end

  def test_every_kind_of_number_big_endian
    assert_equal [["/n", 258.0]], pairs(osc_message("/n", "i", "\x00\x00\x01\x02".b))
    assert_equal [["/n", -2.0]], pairs(osc_message("/n", "i", "\xFF\xFF\xFF\xFE".b))
    assert_equal [["/n", 2_147_483_647.0]], pairs(osc_message("/n", "i", i32(2_147_483_647)))
    assert_equal [["/n", 1.0]], pairs(osc_message("/n", "f", "\x3F\x80\x00\x00".b))
    assert_equal [["/n", -0.5]], pairs(osc_message("/n", "f", f32(-0.5)))
    assert_equal [["/n", 0.1]], pairs(osc_message("/n", "d", f64(0.1)))
    assert_equal [["/n", 1.0]], pairs(osc_message("/n", "d", "\x3F\xF0\x00\x00\x00\x00\x00\x00".b))
    assert_equal [["/n", 4_294_967_296.0]], pairs(osc_message("/n", "h", "\x00\x00\x00\x01\x00\x00\x00\x00".b))
    assert_equal [["/n", -5.0]], pairs(osc_message("/n", "h", i64(-5)))
    read(osc_message("/n", "i", i32(7))).each { assert_instance_of Float, _1.number }
  end

  def test_a_float32_reads_as_the_number_the_sender_wrote
    [0.62, 0.1, 0.3, 127.5, 1e-7, 1234.567, -0.75, 16_777_216.0].each do |x|
      assert_equal [["/v", x]], pairs(osc_message("/v", "f", f32(x))), x
    end
    assert_equal [["/v", 0.0]], pairs(osc_message("/v", "f", f32(0.0)))
    largest = "\x7F\x7F\xFF\xFF".b # the largest float32: no shorter number packs back to it
    number = read(osc_message("/v", "f", largest)).first.number
    assert_equal largest, [number].pack("g")
  end

  def test_true_and_false_are_one_and_zero
    assert_equal [["/t", 1.0]], pairs(osc_message("/t", "T"))
    assert_equal [["/t", 0.0]], pairs(osc_message("/t", "F"))
    assert_equal [["/t", 0.0]], pairs(osc_message("/t", "Fi", i32(9)))
  end

  def test_the_first_number_counts
    assert_equal [["/x", 3.0]], pairs(osc_message("/x", "if", i32(3), f32(0.5)))
    assert_equal [["/x", 0.5]], pairs(osc_message("/x", "fi", f32(0.5), i32(3)))
  end

  def test_the_address_is_padded_to_four_bytes_whatever_its_length
    (1..12).each do |length|
      address = "/#{"a" * (length - 1)}"
      bytes = osc_message(address, "i", i32(length))
      assert_equal 0, bytes.bytesize % 4
      assert_equal [[address, length.to_f]], pairs(bytes), address
    end
  end

  def test_a_message_with_no_number
    assert_equal [["/kick", nil]], pairs(osc_message("/kick", ""))
    assert_equal [["/kick", nil]], pairs(osc_message("/kick", nil)) # no type tag string at all (old senders)
    assert_equal [["/kick", nil]], pairs("/kick\0".b) # not even padded
    assert_equal [["/kick", nil]], pairs(osc_message("/kick", "s", str("hello")))
    assert_equal [["/kick", nil]], pairs(osc_message("/kick", "N"))
  end

  def test_numbers_after_other_arguments
    assert_equal [["/a", 2.0]], pairs(osc_message("/a", "si", str("name"), i32(2)))
    assert_equal [["/a", 2.0]], pairs(osc_message("/a", "si", str("abc"), i32(2))) # "abc\0": no padding needed
    assert_equal [["/a", 2.0]], pairs(osc_message("/a", "Si", str("symbol"), i32(2)))
    assert_equal [["/a", 2.0]], pairs(osc_message("/a", "bi", blob("\x01\x02\x03\x04\x05".b), i32(2)))
    assert_equal [["/a", 2.0]], pairs(osc_message("/a", "bi", blob("".b), i32(2)))
    assert_equal [["/a", 2.0]], pairs(osc_message("/a", "ci", i32(65), i32(2)))
    assert_equal [["/a", 2.0]], pairs(osc_message("/a", "ri", i32(0xFF00FFFF), i32(2)))
    assert_equal [["/a", 2.0]], pairs(osc_message("/a", "mi", "\x00\x90\x3C\x7F".b, i32(2)))
    assert_equal [["/a", 2.0]], pairs(osc_message("/a", "ti", "\x00" * 8, i32(2)))
    assert_equal [["/a", 2.0]], pairs(osc_message("/a", "NIi", i32(2)))
    assert_equal [["/a", 2.0]], pairs(osc_message("/a", "[s]i", str("x"), i32(2)))
    tidal = osc_message("/dirt/play", "sssfsi", str("s"), str("bd"), str("cps"), f32(0.5625), str("orbit"), i32(0))
    assert_equal [["/dirt/play", 0.5625]], pairs(tidal)
  end

  def test_nan_and_infinity_are_skipped_for_the_next_number
    assert_equal [["/v", 0.5]], pairs(osc_message("/v", "ff", f32(Float::NAN), f32(0.5)))
    assert_equal [["/v", 0.5]], pairs(osc_message("/v", "df", f64(Float::INFINITY), f32(0.5)))
    assert_equal [["/v", 2.0]], pairs(osc_message("/v", "fdi", f32(-Float::INFINITY), f64(Float::NAN), i32(2)))
    assert_equal [["/v", nil]], pairs(osc_message("/v", "f", f32(Float::NAN)))
    assert_equal [["/v", nil]], pairs(osc_message("/v", "d", "\x7F\xF8\x00\x00\x00\x00\x00\x01".b))
  end

  def test_a_type_asobi_does_not_know_stops_the_reading_there
    assert_equal [["/u", nil]], pairs(osc_message("/u", "ui", i32(5), i32(2)))
    assert_equal [["/u", 5.0]], pairs(osc_message("/u", "iu", i32(5), i32(2)))
    assert_equal [["/u", nil]], pairs(osc_message("/u", "\x01i".b, i32(5)))
  end

  def test_an_address_must_start_with_a_slash_and_be_plain_printable_ascii
    assert_equal [], read(osc_message("bass", "f", f32(1)))
    [" ", "\t", "\x7F", "\x01", "\xC3\xA9", "\xFF"].each do |odd|
      assert_equal [], read(osc_message("/a#{odd}b".b, "f", f32(1))), odd.inspect
    end
    assert_equal [["/a!~*?[]{},#", 1.0]], pairs(osc_message("/a!~*?[]{},#", "f", f32(1)))
  end

  def test_an_address_is_255_bytes_at_most
    long = "/#{"a" * 254}"
    assert_equal [[long, 1.0]], pairs(osc_message(long, "i", i32(1)))
    assert_equal [], read(osc_message("#{long}a", "i", i32(1)))
    assert_equal [], read(osc_message("/#{"a" * 5000}", "i", i32(1)))
  end

  def test_a_message_keeps_what_was_read_before_where_it_was_cut
    whole = osc_message("/v", "sf", str("x"), f32(0.5))
    assert_equal [["/v", nil]], pairs(whole[0, whole.bytesize - 1]) # the float is cut
    assert_equal [["/v", nil]], pairs(osc_message("/v", "f")) # tags say f, but no bytes
    assert_equal [["/v", 1.0]], pairs("/v\0\0,T".b) # tags cut, but T needs no bytes
  end

  def test_a_packet_of_any_length_is_read_as_far_as_it_goes
    assert_equal [["/kick", nil]], pairs("/kick\0\0".b)
    assert_equal [["/a", 7.0]], pairs(osc_message("/a", "i", i32(7)) + "\x00\x01".b)
  end

  # ---- bundles ----

  def test_a_bundle_holds_messages_in_order
    packet = bundle(1, osc_message("/a", "i", i32(1)), osc_message("/b"), osc_message("/c", "f", f32(0.25)))
    assert_equal [["/a", 1.0], ["/b", nil], ["/c", 0.25]], pairs(packet)
  end

  def test_bundles_inside_bundles
    inner = bundle(1, osc_message("/in", "i", i32(2)), bundle(1, osc_message("/deep", "T")))
    packet = bundle(1, osc_message("/out", "i", i32(1)), inner, osc_message("/after", "F"))
    assert_equal [["/out", 1.0], ["/in", 2.0], ["/deep", 1.0], ["/after", 0.0]], pairs(packet)
  end

  def nested(levels, inside = osc_message("/deep", "i", i32(8)))
    levels.times.reduce(inside) { |packet, _| bundle(1, packet) }
  end

  def test_bundles_go_eight_deep_and_no_deeper
    assert_equal [["/deep", 8.0]], pairs(nested(8))
    assert_equal [], read(nested(9))
    assert_equal [], read(nested(40))
    nine = bundle(1, osc_message("/top"), nested(8)) # the ninth bundle is dropped, not what is beside it
    assert_equal [["/top", nil]], pairs(nine)
  end

  def test_an_empty_bundle_and_empty_elements
    assert_equal [], read(bundle(1))
    assert_equal [], read(bundle(1, "".b))
    assert_equal [["/a", nil]], pairs(bundle(1, "".b, osc_message("/a")))
    assert_equal [], read("#bundle\0".b) # no time tag
    assert_equal [], read("#bundle\0\0\0\0\0\0\0\0".b) # no room for even one element
  end

  def test_an_element_that_cannot_be_read_is_dropped_and_the_others_read
    packet = bundle(1, osc_message("/a", "i", i32(1)), osc_message("no slash"), "junk".b, osc_message("/a b"), osc_message("/b", "i", i32(2)))
    assert_equal [["/a", 1.0], ["/b", 2.0]], pairs(packet)
  end

  # ---- times ----

  def test_a_time_tag_ahead_by_two_seconds_at_most_waits
    found = read(bundle(ntp(NOW + 0.3), osc_message("/kick")))
    assert_equal 1, found.size
    assert_in_delta NOW + 0.3, found.first.at, 1e-6
    assert_in_delta NOW + 1.9, read(bundle(ntp(NOW + 1.9), osc_message("/k"))).first.at, 1e-6
  end

  def test_immediately_the_past_and_further_ahead_are_at_once
    assert_nil read(bundle(1, osc_message("/k"))).first.at
    assert_nil read(bundle(ntp(NOW - 0.5), osc_message("/k"))).first.at
    assert_nil read(bundle(ntp(NOW), osc_message("/k"))).first.at
    assert_nil read(bundle(ntp(NOW + 2.5), osc_message("/k"))).first.at
    assert_nil read(bundle(0, osc_message("/k"))).first.at
    assert_nil read(bundle(2**64 - 1, osc_message("/k"))).first.at
    assert_nil read(osc_message("/k")).first.at # no bundle
  end

  def test_the_innermost_bundle_says_when
    inner = bundle(ntp(NOW + 0.5), osc_message("/late"))
    packet = bundle(1, osc_message("/now"), inner, osc_message("/now_too"))
    now, late = read(packet)
    assert_nil now.at
    assert_in_delta NOW + 0.5, late.at, 1e-6
    outer = bundle(ntp(NOW + 1), osc_message("/one"), bundle(1, osc_message("/at_once")))
    assert_equal [NOW + 1, nil], read(outer).map { _1.at&.round(6) }
  end

  def test_now_is_the_clock_unless_given
    found = OSC.read(bundle(ntp(Time.now.to_f + 1), osc_message("/k")))
    refute_nil found.first.at
  end

  # ---- limits ----

  def test_a_packet_over_64_kib_is_dropped_whole
    room = OSC::MAX_PACKET - str("/big").bytesize - str(",b").bytesize - 4
    exact = osc_message("/big", "bi", blob("x" * room))
    assert_equal OSC::MAX_PACKET, exact.bytesize
    assert_equal [["/big", nil]], pairs(exact)
    assert_equal [], read(exact + "\0\0\0\0".b)
  end

  def test_256_messages_at_most_from_one_packet
    many = bundle(1, *Array.new(300) { osc_message("/m#{_1}", "i", i32(_1)) })
    found = read(many)
    assert_equal 256, found.size
    assert_equal "/m255", found.last.address
    deep = bundle(1, *Array.new(3) { bundle(1, *Array.new(100) { |i| osc_message("/d#{i}") }) })
    assert_equal 256, read(deep).size
  end

  # ---- anything else never raises ----

  def test_what_is_not_a_packet
    assert_equal [], OSC.read(nil)
    assert_equal [], OSC.read(42)
    assert_equal [], OSC.read("")
    assert_equal [], OSC.read("hello")
    assert_equal [["/ok", 1.0]], OSC.read(osc_message("/ok", "T").force_encoding(Encoding::UTF_8).freeze, now: NOW).map { [_1.address, _1.number] }
  end

  def test_the_bytes_given_are_never_changed
    packet = osc_message("/a", "i", i32(1)).freeze
    copy = packet.dup
    read(packet)
    assert_equal copy, packet
  end

  def test_lying_sizes
    good = osc_message("/ok", "i", i32(1))
    lies = [-1, -2**31, good.bytesize + 1, 2**31 - 1]
    lies.each do |size|
      packet = bundle(1, good) + i32(size) + good
      assert_equal [["/ok", 1.0]], pairs(packet), size # the lie ends the bundle; what came before stays
    end
    # a size that reaches exactly the end is no lie
    assert_equal [["/ok", 1.0], ["/ok", 1.0]], pairs(bundle(1, good) + i32(good.bytesize) + good)
    # a blob that says more than there is, or less than nothing
    [-1, -2**31, 5, 2**31 - 1].each do |size|
      packet = str("/b") + str(",bi") + i32(size) + "\x01\x02\x03\x04".b + i32(9)
      assert_equal [["/b", nil]], pairs(packet), size
    end
    # a string with no end
    assert_equal [["/s", nil]], pairs(str("/s") + str(",si") + "abcdefgh".b)
  end

  def test_no_comma_means_no_arguments
    assert_equal [["/a", nil]], pairs(str("/a") + str("fi") + f32(1) + i32(2))
    assert_equal [["/a", nil]], pairs(str("/a") + f32(1))
  end

  # Some good packets of every kind, for cutting and breaking.
  def samples
    [
      osc_message("/bass", "f", f32(0.62)),
      osc_message("/kick"),
      osc_message("/dirt/play", "sssfsi", str("s"), str("bd"), str("cps"), f32(0.5625), str("orbit"), i32(0)),
      osc_message("/blob", "bhdTF", blob("\x00\x01\x02".b), i64(-3), f64(0.25)),
      osc_message("/all", "ifdhsSbcrmtNITF[]", i32(1), f32(2), f64(3), i64(4), str("s"), str("S"), blob("bb"), i32(5),
              i32(6), i32(7), "\0" * 8),
      bundle(1, osc_message("/a", "i", i32(1)), osc_message("/b")),
      bundle(ntp(NOW + 0.5), osc_message("/late", "f", f32(0.5)), bundle(1, osc_message("/in", "T"))),
      bundle(1, osc_message("/s", "sbf", str("name"), blob("\x01\x02\x03\x04\x05".b), f32(0.25)),
             bundle(ntp(NOW + 1), osc_message("/t", "Si", str("sym"), i32(3)), osc_message("/u", "F")), osc_message("/v", "d", f64(0.5))),
      nested(8)
    ]
  end

  def test_every_cut_of_a_good_packet
    cuts = 0
    samples.each do |packet|
      whole = read(packet)
      refute_empty whole
      (0..packet.bytesize).each do |length|
        found = read(packet.byteslice(0, length))
        assert_good found
        assert_operator found.size, :<=, whole.size
        cuts += 1
      end
    end
    assert_operator cuts, :>=, 600
  end

  TAGS = "ifdhsSbcrmtNITF[]u?,\0".chars.freeze
  NUMBERS = [0.0, -0.0, 1.0, 0.5, Float::NAN, Float::INFINITY, -Float::INFINITY, 1e300, -1e-300, Float::MAX].freeze

  def random_address(rng)
    chars = Array.new(rng.rand(0..12)) { rng.rand(8).zero? ? rng.rand(256).chr : rng.rand(0x21..0x7E).chr }
    "#{rng.rand(10).zero? ? '' : '/'}#{chars.join}".b
  end

  def random_argument(rng)
    case rng.rand(8)
    when 0 then i32(rng.rand(-2**31...2**31))
    when 1 then f32(NUMBERS.sample(random: rng))
    when 2 then f64(NUMBERS.sample(random: rng))
    when 3 then i64(rng.rand(-2**63...2**63))
    when 4 then str(rng.bytes(rng.rand(0..9)).delete("\0"))
    when 5 then i32([rng.rand(-3..12), -2**31, 2**31 - 1].sample(random: rng)) + rng.bytes(rng.rand(0..12))
    else rng.bytes(rng.rand(0..9))
    end
  end

  def random_message(rng)
    tags = rng.rand(4).zero? ? nil : Array.new(rng.rand(0..6)) { TAGS.sample(random: rng) }.join
    out = osc_message(random_address(rng), tags)
    rng.rand(0..6).times { out << random_argument(rng) }
    out
  end

  def random_time(rng)
    [0, 1, 2**64 - 1, rng.rand(2**64), ntp(NOW + rng.rand(-3.0..3.0))].sample(random: rng)
  end

  def random_bundle(rng, depth)
    out = "#bundle\0".b + [random_time(rng)].pack("Q>")
    rng.rand(0..5).times do
      element = depth < 10 && rng.rand(3).zero? ? random_bundle(rng, depth + 1) : random_message(rng)
      size = rng.rand(6).zero? ? [-1, -2**31, element.bytesize + rng.rand(1..9), element.bytesize - 1].sample(random: rng) : element.bytesize
      out << i32(size) << element
    end
    out
  end

  # A good packet with some of its bytes changed, cut, added or taken out.
  def broken(rng)
    packet = samples.sample(random: rng).dup
    rng.rand(1..4).times do
      at = rng.rand(0..packet.bytesize)
      case rng.rand(4)
      when 0 then packet.setbyte(at, rng.rand(256)) if at < packet.bytesize
      when 1 then packet = packet.byteslice(0, at)
      when 2 then packet = packet.byteslice(0, at) + rng.bytes(rng.rand(1..8)) + packet.byteslice(at..)
      else packet = packet.byteslice(0, at) + packet.byteslice((at + rng.rand(1..8))..).to_s
      end
    end
    packet
  end

  def test_ten_thousand_random_packets_never_raise
    rng = Random.new(20_261_219)
    read_any = 0
    10_000.times do |n|
      packet =
        case n % 4
        when 0 then rng.bytes(rng.rand(0..128))
        when 1 then random_message(rng)
        when 2 then random_bundle(rng, 1)
        else broken(rng)
        end
      found = read(packet)
      assert_good found
      read_any += 1 unless found.empty?
    end
    assert_operator read_any, :>, 2_000 # the random packets reach the reading, not only the first byte
  end

  # ---- writing ----

  def test_a_message_as_it_is_written
    assert_equal "/step\0\0\0,i\0\0\0\0\0\x03".b, OSC.write("/step", [3])
    assert_equal "/bang\0\0\0,\0\0\0".b, OSC.write("/bang")
    assert_equal osc_message("/note", "ifs", i32(60), f32(0.5), str("piano")), OSC.write("/note", [60, 0.5, "piano"])
    assert_equal osc_message("/say", "ss", str(""), str("ピアノ")), OSC.write("/say", ["", "ピアノ"])
    assert_equal osc_message("/ends", "iii", i32(-2**31), i32(2**31 - 1), i32(-1)), OSC.write("/ends", [-2**31, 2**31 - 1, -1])
    assert_equal osc_message("/eight", "ffffffff", *([f32(0.25)] * 8)), OSC.write("/eight", [0.25] * 8)
  end

  def test_what_is_written_is_padded_bytes_that_read_back
    (1..40).each do |length|
      address = "/#{"a" * length}"
      ["", "x", "xy", "xyz", "wxyz"].each do |word|
        bytes = OSC.write(address, [word, 0.62])
        assert_equal Encoding::BINARY, bytes.encoding
        assert_equal 0, bytes.bytesize % 4
        assert_equal [[address, 0.62]], pairs(bytes)
      end
    end
  end

  def test_what_is_given_to_write_is_never_changed
    address = "/note".dup
    word = "piano".dup
    OSC.write(address, args = [1, word])
    assert_equal ["/note", "piano", [1, "piano"]], [address, word, args]
  end

  # ---- where it is loaded ----

  def test_require_asobi_leaves_it_out_and_the_live_view_brings_it
    lib = File.expand_path("../lib", __dir__)
    out, err, status = capture3_utf8(RbConfig.ruby, "-I", lib, "-e",
                                     'require "asobi"; p defined?(Asobi::OSC); require "asobi/live"; p defined?(Asobi::OSC)')
    assert status.success?, err
    assert_equal "nil\n\"constant\"\n", out
  end
end
