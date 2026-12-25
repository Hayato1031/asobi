require "asobi"

# A photo in a kaleidoscope: the mouse slides it behind the mirrors, and the bass
# brings it closer. Put a photo of your own next to this file, and write its name.
x = by(:mouse_x)
bass = by(:music, :low)
photo = image("marbles.jpg", 450).scale(1 + 0.25 * bass).rotate(100 + 28 * x)
photo = photo.move(right: 89 - 29 * x, up: 95 + 30 * x)
play "beat.wav"
show photo.kaleidoscope(8), on: "#07050d", paper: [480, 270]
