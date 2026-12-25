require "asobi"

# Look into the flower with the mouse. by(:mouse_x) is a number that moves, from 0 to 1:
# do sums with it, and write it where a number goes.
x = by(:mouse_x) - 0.5
y = by(:mouse_y) - 0.5
bass = by(:music, :low)
high = by(:music, :high)
rings = 60.times.map do |i|
  near = (1 - i / 60.0)**2
  petals = star(points: 6, radius: 12 + i * 2.2, inner: 9 + i * 1.5)
  petals.outlined(hsl(20 - i * 3, 95, 68), width: 0.6).opacity(0.4 + 0.6 * near)
    .scale(1 + bass * near).rotate(i + high * i)
    .move(right: x * 260 * near, down: y * 200 * near)
end
play "beat.wav"
show rings.reverse.reduce(:+).glowing(1.5), on: "#07050d", paper: [480, 320]
