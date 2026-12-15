require "asobi"

# A lace flower on two knobs: twist turns each petal, open pushes the petals out.
twist = by(:slider, :twist)
open = by(:slider, :open)
oval = ellipse(18, 110).outlined(:white, width: 0.4)
twisted = oval.sway(by: 90).by(twist)
opened = twisted.move(up: 66).drift(up: 14).by(open)
flower = opened.repeat(36).in_fan.spin(every: 60)
outer = flower.colored(from: :orangered, to: :gold, around: true, all: true)
inner = flower.mirror.scale(0.5)
lace = outer + inner
show lace.glowing(2), on: "#05060c", paper: [480, 270]
