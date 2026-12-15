require "asobi"

# Twist: 36 squares spin once round on every kick. reduce(:+) stacks them six at a
# time, then the stacks: 36 in one go nest too deep for the playground.
play "beat.wav"
squares = (1..36).map do |i|
  box = square(i * 14).rotate(i * 4).outlined(:white, width: 0.6)
  box.spin(every: 0.4 + i * 0.02, ease: :snap).on_beat(:music)
end
stacks = squares.each_slice(6).map { |six| six.reduce(:+) }
spiral = stacks.reduce(:+).shift_color(:cyan, :magenta, :gold, beats: 8, all: true)
show spiral.glowing(2), on: "#05030c", paper: [480, 270], glitch: on_beat(:music)
