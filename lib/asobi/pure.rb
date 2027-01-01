# frozen_string_literal: true

# The core of asobi, without touching Ruby itself: no to_art on Integer,
# no shape words on Object. Write Asobi.circle(...) and Asobi.art(8).
require_relative "version"
require_relative "messages"
require_relative "geometry"
require_relative "color"
require_relative "random"
require_relative "tempo"
require_relative "noise"
require_relative "shapes"
require_relative "art"
require_relative "nodes"
require_relative "many"
require_relative "cycle"
require_relative "effects"
require_relative "drawing"
require_relative "svg"
require_relative "tracks"
require_relative "canvas"
require_relative "memo"
require_relative "image"

# Parts that live in their own files: pictures in motion, the reel a
# browser plays, reactions, sounds, values (Asobi.by ...) and what a picture
# sends over OSC. None touches Ruby's own classes.
%w[motion reel reaction sound midi values screen sending].each do |part|
  path = File.join(__dir__, "#{part}.rb")
  require path if File.exist?(path)
end
