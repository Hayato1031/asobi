require "asobi"

# A crown of light: a ring for each of the song's 36 bands. reduce(:+) stacks the
# rings six at a time, then the stacks: 36 in one go nest too deep for the playground.
play "beat.wav"
rings = by(:music, bands: 36).each_with_index.map do |band, i|
  oval = ellipse(36 + i * 12, 11 + i * 3.6).outlined(:white, width: 0.5)
  oval.drift(up: 80).by(band)
end
stacks = rings.each_slice(6).map { |six| six.reduce(:+) }
crown = stacks.reduce(:+).colored(from: :hotpink, to: :cyan, all: true)
show crown.move(down: 40).glowing(2), on: "#05060c", paper: [480, 270]
