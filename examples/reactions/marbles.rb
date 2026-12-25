require "asobi"

# A photo of glass marbles in a kaleidoscope. Move the mouse, and the photo slides
# behind the mirrors. When you press play, the bass brings it closer.
x = by(:mouse_x)
bass = by(:music, :low)

photo = image("marbles.jpg", 900)
  .scale(1 + 0.25 * bass)
  .rotate(100 + 28 * x)
  .move(right: 178 - 58 * x, up: 190 + 60 * x)

play "beat.wav"
show photo.kaleidoscope(8), on: "#07050d", paper: [960, 540]
