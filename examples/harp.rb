require "asobi"

# A harp of light: draw the mouse across the strings. when_hovered plays each motion once,
# to its end, so a string goes on ringing when the mouse has left it.
notes = %i[d3 f3 g3 a3 c4 d4 f4 g4 a4 c5 d5 f5 g5 a5 c6]
strings = notes.each_with_index.map do |note, i|
  color = hsl(30 - i * 14, 95, 70)
  long = 220 - i * 8
  string = circle(1.6).colored(color).animate(2.4) do |pin, now|
    swing = 1 + 4 * [now * 30, 1].min * (1 - now)**2
    waves = (1..6).map { |n| wave(long, n * swing / 2, 2.5).outlined(color, width: 0.35) }
    ribbon = waves.reduce(:+).rotate(90)
    ribbon + ribbon.mirror + pin.move(up: long / 2) + pin.move(down: long / 2)
  end
  string.when_hovered.sounding(note)
end
show strings.to_art.in_row(gap: 2).glowing(1.5), on: "#07050d"
