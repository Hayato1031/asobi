require "asobi"

# Three drums from Sonic Pi, over OSC: the kick opens the middle, the snare shakes the rim and the
# screen, the hat swells the dots. Run it with `asobi examples/reactions/drums.rb`, then paste this
# into Sonic Pi and press Run. Step by step: https://asobi.myura.me/integrations/sonic-pi
#
#   use_bpm 120
#   use_osc "127.0.0.1", 4568
#
#   live_loop :kick do
#     sample :bd_haus
#     osc "/kick"
#     sleep 1
#   end
#
#   live_loop :snare do
#     sleep 1
#     sample :sn_dolf
#     osc "/snare"
#     sleep 1
#   end
#
#   live_loop :hat do
#     sample :drum_cymbal_closed
#     osc "/hat"
#     sleep 0.5
#   end

kick  = on_osc("/kick")
snare = on_osc("/snare")
hat   = on_osc("/hat")

lace = ellipse(20, 150).outlined(:white, width: 0.6).repeat(48).in_fan
rim  = ellipse(40, 90).outlined(:white, width: 0.6).move(up: 105).repeat(48).in_fan
lace = lace.colored(from: :hotpink, to: :gold, around: true, all: true)
rim  = rim.colored(from: :cyan, to: :blueviolet, around: true, all: true)
dots = circle(2).colored(:white).pulse(to: 3.5).by(hat).repeat(72).in_ring(168)

art = rim.pulse(to: 1.2).by(snare) + lace.pulse(to: 2).by(kick) + dots
show art.glowing(2), on: "#05060c", paper: [480, 400], glitch: snare
