# frozen_string_literal: true

require_relative "pure"

module Asobi
  # The shape words (and hsl, noise, bpm, beats: all of Shapes::WORDS) and
  # the value words (by, on_beat, when_pressed, on_osc, on_midi: Values::WORDS),
  # everywhere, as private methods (like puts): you call them bare, never on
  # another object. circle, noise(0.5) and by(:slider, :size) work; 5.noise does
  # not. Values comes before Shapes, so a bare WORDS still names the shape
  # words, as it did.
  module TopLevel
    include Values
    include Shapes
    private(*Shapes::WORDS)
    private(*Values::WORDS)
  end
end

Object.include(Asobi::TopLevel)
