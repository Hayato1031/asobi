# frozen_string_literal: true

module Asobi
  # Randomness with a memory.
  #
  # Without seed:, every run of a sketch looks different. But within one run
  # the picture stays put: the live view re-evaluates the sketch on every
  # save, and the dots must not jump around each time.
  #
  # So one "session seed" is picked when the program starts. Each evaluation
  # of a sketch begins with reset_calls!, and the n-th seedless random word
  # in that evaluation gets a seed made from (session seed, n).
  #
  # While a motion draws one moment, seedless calls draw from the motion's
  # own seed instead (drawing_from), so every moment scatters the same way.
  # The session seed itself stays put: seedless noise uses it, so noise is
  # one pattern all through the run, inside a motion and out.
  module Random
    MASK = (1 << 64) - 1
    MIX = 0x9E3779B97F4A7C15 # odd constant, spreads consecutive counts apart

    @session_seed = ::Random.new_seed & MASK
    @drawing = @session_seed # what seedless calls draw from now
    @calls = 0

    class << self
      attr_reader :session_seed, :calls

      # Fix the session seed (for tests, or to reproduce a run).
      def session_seed=(seed)
        @session_seed = @drawing = Integer(seed) & MASK
        @calls = 0
      end

      # Start counting from zero again; called before each sketch evaluation.
      def reset_calls!
        @calls = 0
      end

      # The seed for the next seedless call.
      def next_seed
        seed = (@drawing ^ ((@calls + 1) * MIX)) & MASK
        @calls += 1
        seed
      end

      # Seedless calls inside the block draw from +seed+, counting from the
      # first call; afterwards they draw on from where they were, as if
      # nothing had happened. (Asobi::Motion#at uses it.)
      def drawing_from(seed)
        saved_drawing = @drawing
        saved_calls = @calls
        @drawing = Integer(seed) & MASK
        @calls = 0
        yield
      ensure
        @drawing = saved_drawing
        @calls = saved_calls
      end

      # Does a motion draw a moment right now (drawing_from)?
      def drawing? = @drawing != @session_seed

      # A generator: from the explicit seed when there is one, otherwise
      # from the session seed and the call count.
      def generator(seed = nil)
        return ::Random.new(next_seed) if seed.nil?
        raise Messages.error(ArgumentError, :bad_seed, got: Check.shown(seed)) unless seed.is_a?(Integer)

        ::Random.new(seed)
      end
    end
  end
end
