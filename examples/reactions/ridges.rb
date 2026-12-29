require "asobi"

# Ridges on the beat of Sonic Pi: each beat lifts the nearest one, and the wave runs to the far end,
# where it rings a bell in Sonic Pi. Run it with `asobi examples/reactions/ridges.rb`, then paste
# this into Sonic Pi and press Run there:
#
#   use_osc "127.0.0.1", 4568
#
#   live_loop :beat do
#     use_bpm 120
#     i = tick
#     osc "/beat", i
#     sample :bd_haus
#     if i % 4 == 2
#       sample :sn_dolf
#       osc "/snare"
#     end
#     loud = (ring 0.2, 0.6, 1.0, 0.6)[i]
#     synth :fm, note: (ring :e2, :e2, :g2, :d2)[i], amp: loud
#     osc "/bass", loud
#     sleep 1
#   end
#
#   live_loop :bell do
#     use_real_time
#     sync "/osc*/far"
#     synth :pretty_bell, note: scale(:e5, :minor_pentatonic).choose, amp: 0.4
#   end
#
# Change 120 to 140 and press Run: the picture follows. `osc "/beat", i` says which beat it is;
# `start:` is the tempo until the first one comes. The bass lifts all the ridges, and the snare
# glitches the screen. Step by step: https://asobi.myura.me/integrations/sonic-pi

bpm on_osc("/beat"), start: 120
bass  = by(:osc, "/bass")
snare = on_osc("/snare")

# 33 lines, from near (0) to far (1): high in the middle,
# smaller and closer together toward the back.
ridges = line.repeat(33).change_each do |_, far, i|
  peaks = (0..64).map do |x|
    middle = Math.sin(Math::PI * x / 64)**6
    rough = noise(x * 0.19, i * 0.3, seed: 5)**1.8
    [x * 7.5, -170 * middle * rough]
  end
  near  = (1 - far)**1.5
  hue   = hsl(190 + far * 140, 95, 64)
  ridge = path(*peaks, smooth: true).outlined(hue, width: 0.6)
  ridge.move(up: ridge.height / 2).scale(0.5 + near * 0.75)
       .move(down: near * 178 - 58)
end

# Up on the beat, and down again until the next one.
rise = lambda do |one, t|
  one.scale(height: 0.2 + 0.8 * (1 - t)**2, from: :bottom)
end
wave = ridges.animate(beats: 1, &rise)
             .one_by_one(gap: beats(4) / 32)
back = ridges.last.animate(beats: 1, &rise).sending("/far")

land = (wave + back).scale(height: 0.62 + bass * 0.38,
                           from: :bottom)
show land.glowing(2), on: "#05060c", paper: [480, 270],
     glitch: snare
