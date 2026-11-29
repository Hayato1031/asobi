# frozen_string_literal: true

require_relative "pure"

module Asobi
  # The shape words (and hsl, noise, bpm, beats: all of Shapes::WORDS),
  # everywhere, as private methods (like puts): you call them bare, never
  # on another object. circle and noise(0.5) work; 5.noise does not.
  module TopLevel
    include Shapes
    private(*Shapes::WORDS)
  end
end

Object.include(Asobi::TopLevel)
