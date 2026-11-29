require "asobi"

# A neon tunnel that bends with noise while waves of colour run through it,
# cyan to hot pink and back, in time with 120 bpm.
bpm 120
tunnel = ring.repeat(16).animate(beats: 8) do |all, t|
  all.change_each do |_, u, i|
    x = 40 * (noise(i * 0.15, loop: t, seed: 3) - 0.5)
    y = 40 * (noise(i * 0.15, 9, loop: t, seed: 3) - 0.5)
    ring(6 + 74 * u, 0.6).move(right: x * (1 - u), down: y * (1 - u))
  end
end
show tunnel.shift_color(:cyan, :hotpink, beats: 4, all: true).one_by_one.glowing(2), on: :black
