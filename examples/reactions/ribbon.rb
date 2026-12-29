require "asobi"

# A ribbon of light to play with a MIDI controller: three knobs bend it, twist it and spread it,
# and a pad glitches the screen. Run it with `asobi examples/reactions/ribbon.rb`, click the
# picture once, and let the browser use MIDI (Chrome, Edge or Firefox; Safari has no MIDI).
#
# The numbers are yours to change. To find them, press L in the picture and turn a knob: the last
# line at the bottom right says `cc 21  0.50`. Write that number after `cc:`. A pad or a key says
# `note 36  0.80`: that one goes after `note:`.
#
# It beats 120 times a minute, and with a DAW or a drum machine that sends MIDI clock, on the
# beat of the song. Step by step: https://asobi.myura.me/integrations/midi

bend   = by(:midi, cc: 21)
twist  = by(:midi, cc: 22)
spread = by(:midi, cc: 23)
pad    = on_midi(note: 36)
bpm on_midi(:clock), start: 120

# One thread: a circle with three waves in it.
clover = 36.times.map do |i|
  angle = i * Math::PI / 18
  r = 48 + 14 * Math.cos(3 * angle)
  [r * Math.cos(angle), r * Math.sin(angle)]
end
thread = path(*clover, closed: true, smooth: true)

# 46 of them, each a little further on (t goes from 0 to 1).
ribbon = thread.repeat(46).change_each do |one, t|
  one.outlined(hsl(315 + t * 100, 95, 62), width: 0.45)
     .scale(1.05 + t * (0.4 + spread * 0.55))
     .rotate(t * (20 + twist * 110))
     .move(right: t * (bend * 70 - 25))
     .scale(width: 1.4, height: 1)
end
show ribbon.pulse(beats: 1, to: 1.05).glowing(2),
     on: "#05060c", paper: [480, 270], glitch: pad
