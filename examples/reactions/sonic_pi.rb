require "asobi"

# A lace flower that moves with Sonic Pi, over OSC. Run it with `asobi examples/reactions/sonic_pi.rb`,
# then paste this into Sonic Pi (asobi listens on port 4568). Nothing else to set up.
#
#   use_bpm 120
#   use_osc "127.0.0.1", 4568
#   live_loop :kick do
#     sample :bd_haus
#     osc "/kick"
#     sleep 1
#   end
#   live_loop :bass do
#     osc "/bass", (ring 0.2, 0.6, 1.0, 0.6).tick
#     sleep 0.5
#   end
#   live_loop :melody do
#     n = scale(:c4, :minor_pentatonic).choose
#     play n
#     osc "/note", n
#     sleep 1
#   end
#
# The bass opens the petals, every kick jumps the beads and glitches the screen, and the note
# (0 to 127) sets how strong the old CRT screen is. Press L to see what arrives.
# The beads follow the kick as a value (`by(kick)`): biggest on the kick, back in half a second.
# (`pulse.on_osc("/kick")` would play a pulse of 1 s from each kick, biggest 0.5 s later.)
bass = by(:osc, "/bass")
note = by(:osc, "/note", in: 0..127)
kick = on_osc("/kick")
oval = ellipse(14, 120).outlined(:white, width: 0.4)
petals = oval.move(up: 60).drift(up: 30).by(bass).repeat(48).in_fan.spin(every: 30)
bloom = petals.colored(from: :hotpink, to: :cyan, around: true, all: true)
inner = bloom.mirror.scale(0.55)
beads = circle(2).repeat(72).in_ring(166).colored(:white).pulse(to: 1.8).by(kick)
show (bloom + inner + beads).glowing(2), on: "#05060c", paper: [480, 360], glitch: kick, crt: note
