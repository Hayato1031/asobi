require "asobi"
# Silk. Move fold and open to shape the ripples as the ellipses sway.
leaf = ellipse(64, 240).outlined
  .colored(:cornsilk, "#ff1c46", angle: 0, all: true)
  .sway(by: 139).by(:slider, :fold)
silk = (leaf * 210).change_each do |line, t|
  rise = 39 + 54 * Math.sin(4 * Math::PI * t)
  line.move(up: 161 - rise).drift(up: rise).by(:slider, :open)
end.in_fan.sway(6.4, by: 39).one_by_one(6.4 / 70)
show silk.glowing, on: :black, paper: [832, 624]
