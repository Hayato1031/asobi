require "asobi"

# Ridges on the beat. Each beat lifts the nearest one, and the wave runs to the far end in four.
# It follows Sonic Pi, or any program that sends "/beat" over OSC, when you run it with asobi;
# until then it beats 120 times a minute. reactions/ridges.rb has the code for Sonic Pi, too.
bpm on_osc("/beat"), start: 120
ridges = line.repeat(33).change_each do |_, far, i|
  peaks = (0..64).map do |x|
    hill = Math.sin(Math::PI * x / 64)**6 * noise(x * 0.19, i * 0.3, seed: 5)**1.8
    [x * 7.5, -170 * hill]
  end
  near = (1 - far)**1.5
  ridge = path(*peaks, smooth: true).outlined(hsl(190 + far * 140, 95, 64), width: 0.6)
  ridge.move(up: ridge.height / 2).scale(0.5 + near * 0.75).move(down: near * 178 - 58)
end
wave = ridges.animate(beats: 1) do |one, t|
  one.scale(height: 0.2 + 0.8 * (1 - t)**2, from: :bottom)
end
show wave.one_by_one(gap: beats(4) / 32).glowing(2), on: "#05060c", paper: [480, 270]
