require "asobi"

# A harp of light. Draw the pointer across the strings: each one swings here, and rings in Sonic Pi.
# Run it with `asobi examples/reactions/harp.rb`, then paste this into Sonic Pi and press Run there:
#
#   live_loop :harp do
#     use_real_time
#     i, = sync "/osc*/pluck"
#     synth :pluck, note: scale(:d3, :minor_pentatonic, num_octaves: 3)[i], release: 3
#   end
#
# At rest a string is a twisted ribbon of fine lines. Plucked, it swings open, first in three bellies, then in
# one, until it is still again (+now+ goes from 0 to 1).
night = "#07050d"
strings = 15.times.map do |i|
  x = i / 14.0
  hue = 28 - 205 * x
  top = -236 + 120 * x**2 + 34 * Math.sin(x * 6.6) * (1 - x)
  bottom = 240 - 58 * (1 - x)**2.4
  light = circle(2.4).colored(hsl(hue, 96, 76)).animate(2.4) do |pin, now|
    swing = [now * 40, 1].min * (1 - now)**1.2
    three = [1 - now * 3, 0].max
    edge = (0..32).map do |k|
      y = k / 32.0
      twist = 9.5 * Math.cos(y * (15.7 - 6.9 * x) + i * 1.7) * Math.sin(Math::PI * y)**0.6
      belly = 28 * ((1 - three) * Math.sin(Math::PI * y) + three * Math.sin(Math::PI * y * 3))
      [0.6 + twist * (1 - swing) + belly * swing, top + (bottom - top) * y]
    end
    line = path(*edge, smooth: true).move(right: edge.map(&:first).minmax.sum / 2, down: (top + bottom) / 2)
    fine = (-15..15).step(2).map do |n| # (a line made narrower gets thinner too, so it starts thicker)
      line.outlined(hsl(hue + n * 2, 96, 58 + 14 * swing), width: (0.55 + 0.35 * swing) * 15 / n.abs)
          .opacity((0.34 + 0.55 * swing) * (1 - n.abs / 50.0)).scale(width: n / 15.0)
    end
    pins = pin.scale(1 + 1.25 * swing)
    fine.reduce(:+) + pins.move(down: top) + pins.move(down: bottom)
  end
  box = rect(26, 500).colored(night).opacity(0.01) # nothing to see: it feels the pointer
  (box + light).when_hovered.sending("/pluck", i).move(right: 820 * x - 410)
end
show strings.reduce(:+).glowing(2.4), on: night, paper: [960, 540]
