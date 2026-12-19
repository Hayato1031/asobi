# frozen_string_literal: true

# OSC packets put together with pack, as a sender would (Sonic Pi,
# TidalCycles, TouchOSC ...), for test/osc_test.rb and test/live_test.rb.
module OscPackets
  def pad(bytes) = bytes.b + ("\0" * (-bytes.bytesize % 4))
  def str(text) = pad("#{text}\0".b)
  def i32(n) = [n].pack("l>")
  def f32(x) = [x].pack("g")
  def f64(x) = [x].pack("G")
  def i64(n) = [n].pack("q>")
  def blob(bytes) = i32(bytes.bytesize) + pad(bytes)

  # A message: its address, its type tags (without the comma; nil: no
  # type tag string at all) and its arguments, packed already. (Not
  # "message": Minitest's assertions use that name.)
  def osc_message(address, tags = "", *args)
    out = str(address)
    out << str(",#{tags}") if tags
    args.each { out << _1.b }
    out
  end

  # A time tag: Unix seconds as NTP (seconds from 1900, 32.32 fixed point).
  def ntp(unix) = ((unix.to_r + 2_208_988_800) * (2**32)).floor

  # A bundle: its time tag (1: at once) and its elements.
  def bundle(time, *elements)
    out = "#bundle\0".b + [time].pack("Q>")
    elements.each { out << i32(_1.bytesize) << _1.b }
    out
  end
end
