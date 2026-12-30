# frozen_string_literal: true

module Asobi
  # An OSC message a picture sends while the live view shows it (0.5.0,
  # DESIGN.md section 18, "OSC を送る"), to Sonic Pi or anything else that
  # listens:
  #
  #   dots.flash(beats: 4).one_by_one.sending("/step")        each time its loop starts: /step 0, /step 1 ...
  #   dot.pulse.when_clicked.sending("/note", 60)             each time it reacts
  #   dot.pulse.when_clicked.sending("/note", by(:mouse_x))   the same, a value as it is at that moment
  #   send_osc "/cutoff", by(:slider, :cutoff)                each time the value changes (Sketch.send_osc)
  #
  # Where it goes is not here: the command says so (asobi --osc-to), so a
  # sketch from someone else cannot send into your home by itself.
  #
  # The reel holds these ("sends"), but tells the browser only the address
  # and which values go with it (to_json). What is sent, and when a loop
  # starts, stay in Ruby: the live view sends (Live::OSCOut).
  #
  #   on       what it is sent on: :loop, :reaction or :change
  #   address  "/note" (Value::OSC_ADDRESS)
  #   args     what goes with it: Integers, Floats, Strings and Values, 8 at
  #            most (a :loop has no Value, a :change has one at least)
  #   loops    of a :loop in a reel (Sending.loops), when it is sent:
  #            [[every, [[at, number], ...]], ...]: +at+ seconds into a loop
  #            of +every+ seconds, for copy +number+ of a one_by_one (added
  #            to args), or nil. A third element true: the loop was written
  #            in beats, and goes by them when they come from outside
  Sending = Data.define(:on, :address, :args, :loops) do
    def initialize(on:, address:, args: [], loops: nil) = super

    # The values that go with it, in the order they were written.
    def values = args.grep(Value)

    # How it is written: sending("/note", 60).
    def code
      written = [address, *args].map { Check.shown(_1) }.join(", ")
      on == :change ? "send_osc #{written}" : "sending(#{written})"
    end

    # What the browser gets: ["/note", {"turn" => "value", "from" => "mouse_x"}].
    def to_json(*state)
      [address, *values.map { Canvas.react_fields(turn: "value", **_1.reaction) }].to_json(*state)
    end

    # What goes with it when its values are +numbers+ (0 to 1, one for each):
    # a value as the number its sum makes, always a Float.
    def filled(numbers = [])
      left = numbers.dup
      args.map { _1.is_a?(Value) ? _1.at(left.shift).to_f : _1 }
    end
  end

  class Sending
    MAX_RATE = 1_000 # messages a second the loops of one picture send (Canvas::MAX_SENDS: different ones)
    MAX_ARGS = 8     # what goes with one message
    MAX_TEXT = 1_000 # bytes in one of its texts
    WHOLE = (-2**31..2**31 - 1) # an Integer goes in 32 bits,
    LARGEST = 3.4028234663852886e38 # and so does a Float

    class << self
      # The sending of +word+ (:sending or :send_osc), its address and what
      # goes with it checked.
      def of(on, address, args, word: :sending)
        address = Value.osc_address(address, word)
        new(on:, address:, args: checked(args, word))
      end

      # +args+ as they are sent, or the teaching error :bad_osc_args.
      def checked(args, word)
        bad = args.map { Check.shown(_1) }.join(", ") if args.size > MAX_ARGS
        sent = args.map do |given|
          fine = one(given)
          bad ||= Check.shown(given) if fine.nil?
          fine
        end
        return sent.freeze unless bad

        example = word == :send_osc ? "send_osc \"/xy\", by(:mouse_x), by(:mouse_y)" : "sending(\"/note\", 60, \"piano\")"
        raise Messages.error(ArgumentError, :bad_osc_args, word:, example:, got: bad.size > 80 ? "#{bad[0, 77]}..." : bad)
      end

      # The teaching error for a sending with no moment to be sent at.
      def needs_moment = Messages.error(ArgumentError, :sending_needs_moment)

      # Raises it when the loops of +motion+ send something: a motion that a
      # block of another motion answers is drawn moment by moment there, so
      # asobi never sees its loop start.
      def none!(motion) = (raise needs_moment unless loops(motion).empty?)

      # What the loops of +art+ (a picture, or a Motion) send: a :loop
      # Sending with its loops for each different message, in the order the
      # picture has them. However often the same moving part is drawn, a
      # start is sent once.
      def loops(art)
        found = {} # [address, args] => { [every, in beats?] => { [at, number] => true } }
        words = Hash.new { |all, motion| all[motion] = Motion.targets(motion).uniq(&:__id__) }.compare_by_identity
        seen = Hash.new { |all, taken| all[taken] = {}.compare_by_identity }.compare_by_identity
        left = [[art, nil]] # (each with the words that a sending around it has taken)
        until left.empty?
          motion, taken = left.pop
          next if !motion.is_a?(Motion) || seen[nil].key?(motion) || seen[taken].key?(motion)

          seen[taken][motion] = true
          if (sent = motion.sent)
            own = words[motion]
            # dot.spin.sending("/a").colored(:red).sending("/b"): the second replaces the first
            own.each { |word| add(found, sent, word.plan) } unless own == taken
            taken = own
          end
          case (plan = motion.plan)
          when Motion::Plan::Combine then left.concat(plan.parts.reverse.map { [_1, taken] })
          when Motion::Plan::Trail then left << [plan.source, taken]
          else left << [plan.source, nil]
          end
        end
        found.map do |(address, args), table|
          loops = table.map { |(every, beats), at| [every, at.keys.freeze, *(true if beats)].freeze }
          new(on: :loop, address:, args:, loops: loops.freeze)
        end
      end

      # The "sends" of a reel: what its reactions send, its loops and its
      # send_oscs, in this order; :too_many_sends when it is too much.
      def table(reactions, art, changes)
        sends = reactions + loops(art) + changes
        rate = sends.sum { |sent| (sent.loops || []).sum { |every, at| at.size / every } }
        return sends if sends.size <= Canvas::MAX_SENDS && rate <= MAX_RATE + 1e-6

        raise Messages.error(ArgumentError, :too_many_sends, count: sends.size, rate: rate.ceil)
      end

      private

      # +given+ as it is sent (a number of Ruby's other kinds as a Float), or
      # nil when it cannot be.
      def one(given)
        case given
        when Value then given unless given.color? || !given.reaction # (on_midi(:clock) has none, and says so)
        when Integer then given if WHOLE.cover?(given)
        when Numeric
          number = given.to_f if given.real?
          number if number && number.abs <= LARGEST # (not NaN)
        when String then text(given)
        end
      end

      def text(given)
        text = given.encode(Encoding::UTF_8)
        -text if text.valid_encoding? && text.bytesize <= MAX_TEXT && !text.include?("\0")
      rescue EncodingError
        nil
      end

      # The starts of +plan+ (a word's, or frames') send +sent+: into +found+ of
      # loops. (circle.repeat(0).pulse.one_by_one has none.)
      def add(found, sent, plan)
        times = starts(plan)
        return if times.empty?

        loops = (found[[sent.address, sent.args]] ||= {})
        at = (loops[[plan.every, !plan.beats.nil?]] ||= {})
        times.each { at[_1] = true }
      end

      # When in its loop the word or frames of +plan+ start: [[0.0, nil]], or
      # after one_by_one each copy of the group, with its number.
      def starts(plan)
        gap = plan.stagger
        return [[0.0, nil]] unless gap

        # (as Motion.word: your own animate block gets a moving group whole)
        group = plan.source unless plan.is_a?(Motion::Plan::Frames) && plan.source.is_a?(Motion)
        group = group.at(0) if group.is_a?(Motion)
        count = group.is_a?(Many) ? group.size : 1
        gap = plan.every / count if gap == :even
        Array.new(count) do |i|
          at = i * gap % plan.every
          [plan.every - at < 1e-9 ? 0.0 : at, i]
        end
      end
    end
  end

  class Motion
    # What it sends each time its loop starts (a Sending), or nil. Internal.
    attr_reader :sent

    # Send an OSC message each time the loop starts, on the page's clock, to
    # Sonic Pi or whatever listens (0.5.0; asobi sketch.rb sends, a saved
    # page and the playground do not). +args+ are numbers and texts, 8 at
    # most. After (or before) one_by_one each picture sends its own start,
    # with its number (0, 1, 2 ...) added at the end:
    #   dots.flash(beats: 4).one_by_one.sending("/step")    /step 0, /step 1 ...
    #   dot.pulse(beats: 1).sending("/beat")
    #
    # As a reaction word would, it takes the nearest motion word:
    # dot.spin.pulse.sending("/a") sends with the pulse. Right after a
    # reaction word it sends when that happens: see Reaction#sending. A
    # value that changes cannot go with a loop (Ruby keeps the time, and the
    # value is in the browser): send_osc sends it.
    #
    # A second sending replaces the first.
    def sending(address = nil, *args)
      if plan.is_a?(Plan::React)
        raise Sending.needs_moment if plan.turn == "value"

        return reacting(sent: Sending.of(:reaction, address, args))
      end
      # A motion made again at every moment (in the block of animate) starts at none.
      raise Sending.needs_moment if Motion.targets(self).empty? || Asobi::Random.drawing?

      sent = Sending.of(:loop, address, args)
      if (value = sent.values.first)
        example = Sending.new(on: :change, address: sent.address, args: [value]).code
        raise Messages.error(ArgumentError, :value_in_loop, value: value.code, example:)
      end

      carrying(sent)
    end

    # The same motion with +sent+ as what it sends, also once one_by_one
    # staggers it. Internal.
    def carrying(sent)
      stagger = @stagger && ->(gap) { stagger_by(gap).carrying(sent) }
      dup.carry(sent, stagger)
    end

    class << self
      # What the parts that a reaction word on +motion+ would move send with
      # their loops (the first Sending), or nil.
      def sent_by(motion)
        return motion.sent if motion.sent && !targets(motion).empty?

        case (plan = motion.plan)
        when Plan::Combine then plan.parts.grep(Motion).uniq(&:__id__).filter_map { sent_by(_1) }.first
        when Plan::Trail then sent_by(plan.source)
        end
      end

      # The teaching error for +sent+, written before the reaction +word+:
      # what follows a value (by) has no moment to send it at.
      def sent_early(sent, word)
        return Sending.needs_moment if word == :by

        example = "#{Reactions::EXAMPLES.fetch(word).sub(/\Aflower\.\w+/, "dot.pulse")}.#{sent.code}"
        Messages.error(ArgumentError, :sending_before_reaction, word:, example:)
      end
    end

    protected

    def carry(sent, stagger)
      @sent = sent
      @stagger = stagger
      self
    end
  end

  class Reaction
    # The same reaction, sending an OSC message each time it happens, at the
    # moment sounding makes its sound (a click, the pointer coming over it,
    # a key, a beat, an OSC message; a switch only as it goes on). +args+
    # are numbers, texts and values, 8 at most; a value goes as it is then:
    #   dot.pulse.when_clicked.sending("/note", 60)
    #   dot.pulse.when_clicked.sending("/note", by(:mouse_x)).sounding(:pop)
    # A second sending replaces the first.
    def sending(address = nil, *args)
      raise Sending.needs_moment if turn == "value"

      Reaction.new(**to_h, sent: Sending.of(:reaction, address, args))
    end
  end

  module Art
    # sending belongs right after a motion word or a reaction word. On a
    # still picture it teaches that; on something that becomes a motion (a
    # list holding one) it works on that motion.
    def sending(address = nil, *args)
      found = Motion.reach(self) unless Cycle.inside?(self)
      raise Sending.needs_moment unless found.is_a?(Motion)

      found.sending(address, *args)
    end
  end

  class Value
    # A value changes all the time, so it has no moment to be sent at:
    # send_osc sends it.
    def sending(*) = raise(Sending.needs_moment)
  end

  Messages.add(:sending_needs_moment,
               en: "sending sends a message each time a motion's loop starts, or each time a reaction happens, so write it " \
                   "right after a motion word or a reaction word, like dot.pulse.when_clicked.sending(\"/note\", 60). A still " \
                   "picture, a picture that follows a value (by), and a motion inside another motion's block (animate) " \
                   "have no such moment. To send a value whenever it changes, use send_osc, like " \
                   "send_osc \"/cutoff\", by(:slider, :cutoff)",
               ja: "sending は、動きの1周が始まるたび、または反応が起きるたびに送る言葉です。動きの言葉か反応の言葉のすぐ後ろに" \
                   "書いてください。例：dot.pulse.when_clicked.sending(\"/note\", 60)。止まった絵、by で値に合わせた絵、ほかの動きの" \
                   "ブロック（animate など）の中の動きには、送る瞬間がありません。値が変わるたびに送るなら send_osc を" \
                   "使ってください。例：send_osc \"/cutoff\", by(:slider, :cutoff)")
  Messages.add(:sending_before_reaction,
               en: "%{word} decides when this motion plays, so its sending goes after %{word}, not before it, like %{example}",
               ja: "この動きがいつ動くかは %{word} が決めるので、sending は %{word} の前ではなく後ろに書いてください。例：%{example}")
  Messages.add(:value_in_loop,
               en: "The sending of a motion that goes round by itself can send only numbers and texts that stay the same, and " \
                   "%{value} changes. Use send_osc to send it whenever it changes, like %{example}",
               ja: "くり返す動きの sending で送れるのは、変わらない数と文字だけです（%{value} は変わる値です）。" \
                   "変わるたびに送る send_osc を使ってください。例：%{example}")
  Messages.add(:send_osc_needs_value,
               en: "send_osc sends a value whenever it changes, so it needs one that changes, like " \
                   "send_osc \"/cutoff\", by(:slider, :cutoff) * 70 + 60. You gave %{got}. To send something at a moment, use " \
                   "sending, like dot.pulse.when_clicked.sending(\"/note\", 60)",
               ja: "send_osc は、値が変わるたびに送る言葉です。変わる値を1つは書いてください（いまは %{got}）。" \
                   "例：send_osc \"/cutoff\", by(:slider, :cutoff) * 70 + 60。決まったときに送るなら sending を使ってください。" \
                   "例：dot.pulse.when_clicked.sending(\"/note\", 60)")
  Messages.add(:bad_osc_args,
               en: "%{word} can send up to 8 things after the address, each a number (a whole one from -2147483648 to " \
                   "2147483647) or a text (up to 1000 bytes), like %{example}. You gave %{got}.",
               ja: "%{word} でアドレスの後ろに書けるのは、数（整数は -2147483648 から 2147483647 まで）か文字（1000 バイトまで）が " \
                   "8 個までです（いまは %{got}）。例：%{example}")
  Messages.add(:too_many_sends,
               en: "One picture can send up to 16 different messages, and up to 1000 a second from its loops. This one has " \
                   "%{count} different messages, and %{rate} a second from loops. Use one sending for a whole group, like " \
                   "dots.flash(beats: 4).one_by_one.sending(\"/step\")",
               ja: "1つの絵で送れるのは 16 種類まで、くり返す動きからは合わせて1秒に 1000 回までです（いまは %{count} 種類、" \
                   "くり返しは1秒に %{rate} 回）。集まりにまとめて1つの sending を書くと減らせます。" \
                   "例：dots.flash(beats: 4).one_by_one.sending(\"/step\")")
end
