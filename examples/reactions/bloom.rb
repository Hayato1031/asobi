require "asobi"

# Look into the flower with the mouse. When you press play, the bass opens its heart
# and the high notes twist it.
#
# by(:mouse_x) is a number that moves, from 0 to 1. Add to it, multiply it, and write
# it where a number goes.
x = by(:mouse_x) - 0.5
y = by(:mouse_y) - 0.5
bass = by(:music, :low)
high = by(:music, :high)

rings = 130.times.map do |i|
  out = i / 129.0       # 0 is the heart, 1 is the outermost ring
  near = (1 - out)**2   # how much a ring goes with the mouse and the music
  edge = 72.times.map do |k|
    turn = k * Math::PI / 36
    r = (17 + 198 * out**1.5) * (1 + (0.05 + 0.15 * out) * Math.sin(6 * turn))
    [r * Math.cos(turn), r * Math.sin(turn)]
  end
  hue = out < 0.5 ? 18 - 120 * out : 456 - 276 * out
  path(*edge, closed: true, smooth: true)
    .outlined(hsl(hue % 360, 96, 66 - 8 * out), width: 1.1 - 0.4 * out)
    .opacity(0.42 + 0.58 * near)
    .scale(1 + bass * 0.8 * near)
    .rotate(i + high * 1.2 * i)
    .move(right: x * 520 * near, down: y * 330 * near)
end

play "beat.wav"
show rings.reverse.reduce(:+).glowing(1.6), on: "#07050d", paper: [960, 540]
