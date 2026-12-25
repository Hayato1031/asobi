# frozen_string_literal: true

module Asobi
  # The tempo of a sketch, in beats per minute, so that motions can follow
  # a song without working out seconds by hand:
  #
  #   bpm 128
  #   show flower.spin(beats: 8).pulse(every: beats(1))
  #
  # bpm and beats are words (see Asobi::Shapes); this module keeps the
  # tempo they share. It is 120 until a sketch says otherwise (two beats a
  # second), and every run of a sketch starts at 120 again (Sketch.run and
  # Sketch.forget call reset!), so one sketch's tempo never reaches the next.
  #
  # Words turn beats into seconds when they are called. A block that runs
  # later, while frames are made (animate { ... beats(1) ... }), reads the
  # tempo then: Sketch.finish and finish_some put the sketch's own tempo
  # back for that time (during).
  module Tempo
    DEFAULT = 120.0 # beats per minute, before a sketch sets one

    @bpm = DEFAULT

    class << self
      # The tempo now, in beats per minute (a Float).
      attr_reader :bpm

      # Make +value+ (a number above 0) the tempo, and answer it as a Float.
      def set(value)
        Check.number(value, word: :bpm, name: :tempo, example: "bpm 128", of: :time)
        raise Messages.error(ArgumentError, :bad_bpm, got: value.inspect) unless value.positive?

        @bpm = value.to_f
      end

      # Back to 120, as at the start of every run of a sketch.
      def reset!
        @bpm = DEFAULT
      end

      # Run the block at +bpm+, then put the tempo back as it was (also
      # when the block fails or is stopped).
      def during(bpm)
        saved = @bpm
        @bpm = bpm
        yield
      ensure
        @bpm = saved
      end

      # +count+ beats in seconds at the tempo now. +count+ must be a number
      # above 0; +word+, +name+ and +example+ say where it was given, for
      # the teaching error.
      def seconds(count, word: :beats, name: :count, example: "beats(4)")
        Check.number(count, word:, name:, example:, of: :time)
        raise Messages.error(ArgumentError, :need_beats, word:, name:, example:, got: count.inspect) unless count.positive?

        count * 60.0 / @bpm
      end
    end
  end

  Messages.add(:bad_bpm,
               en: "bpm needs a tempo above 0, in beats per minute, like bpm 128. You gave %{got}.",
               ja: "bpm には 0 より大きいテンポ（1分あたりの拍の数）を渡してください（いまは %{got}）。例：bpm 128")
  Messages.add(:need_beats,
               en: "%{word} needs %{name} to be more than 0 beats, like %{example}. You gave %{got}.",
               ja: "%{word} の %{name} には 0 より大きい拍の数を渡してください（いまは %{got}）。例：%{example}")
  Messages.add(:every_and_beats,
               en: "%{word} takes its loop in seconds (every:, or the first number) or in beats (beats:), not both, " \
                   "like %{example}. You gave %{every} seconds and %{beats} beats.",
               ja: "%{word} の長さは、秒（every: か最初の数）か拍（beats:）のどちらか一方で書いてください" \
                   "（いまは %{every} 秒と %{beats} 拍）。例：%{example}")
end
