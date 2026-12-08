require "asobi"

# Kaleidoscope lace for a VJ set: three wavy threads drift with noise in one
# slice, the kaleidoscope mirrors them round, and it all pulses at 128 bpm.
bpm 128
lace = wave.repeat(3).animate(beats: 8) do |threads, t|
  threads.change_each do |_, _, i|
    height = 6 + 24 * noise(i, loop: t, radius: 0.35, seed: 2)
    angle = -6 + 42 * noise(i, 4, loop: t, radius: 0.35, seed: 2)
    wave(80, height, 3).outlined(:white, width: 0.4).rotate(90).move(up: 40 + i * 10).rotate(angle)
  end
end
show lace.kaleidoscope(6).colored(from: :cyan, to: :hotpink, around: true).glowing(2).pulse(beats: 1, to: 1.04), on: :black
