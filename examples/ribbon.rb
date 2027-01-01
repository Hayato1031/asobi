require "asobi"

# A ribbon of 46 threads that beats 120 times a minute, or on the beat of a song: bpm on_midi(:clock)
# listens to the clock of a DAW. The knobs 21, 22 and 23 of a MIDI controller bend it, twist it and
# spread it, and the pad 36 glitches the screen. reactions/ribbon.rb says how to find your numbers.
bpm on_midi(:clock), start: 120
bend, twist, spread = [21, 22, 23].map { |n| by(:midi, cc: n) }
clover = 36.times.map do |i|
  angle = i * Math::PI / 18
  r = 48 + 14 * Math.cos(3 * angle)
  [r * Math.cos(angle), r * Math.sin(angle)]
end
ribbon = path(*clover, closed: true, smooth: true).repeat(46).change_each do |one, t|
  one.outlined(hsl(315 + t * 100, 95, 62), width: 0.45)
    .scale(1.05 + t * (0.4 + spread * 0.55)).rotate(t * (20 + twist * 110))
    .move(right: t * (bend * 70 - 25)).scale(width: 1.4, height: 1)
end
show ribbon.pulse(beats: 1, to: 1.05).glowing(2), on: "#05060c", paper: [480, 270],
     glitch: on_midi(note: 36)
