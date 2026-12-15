require "asobi"

# A radar on an old CRT: the beam lights each target as it passes. Press g to jam the screen.
rings = [25, 50, 75, 100, 125].map { |radius| ring(radius, 0.35) }.reduce(:+)
spoke = line(125).rotate(90).move(up: 62.5)
tick = line(4).rotate(90).move(up: 127)
grid = rings + spoke.repeat(12).in_fan + tick.repeat(72).in_fan
scope = grid.colored(:seagreen, all: true).opacity(0.55)
beam = spoke.outlined(:springgreen, width: 0.9).spin(every: 4)
blip = circle(1.8) + ring(5, 0.35)
sizes = [1, 0.7, 0.4, 0.8, 0.5, 0.9, 0.6, 1, 0.7]
blips = blip.repeat(9).in_ring(110).change_each { |b, _, i| b.scale(sizes[i]) }
targets = blips.colored(:orange).flash(every: 4).one_by_one
radar = scope + beam.trail(count: 24, gap: 0.02) + targets
show radar.glowing(2), on: "#020604", paper: [480, 270], crt: true,
     glitch: when_pressed("g", toggle: true)
