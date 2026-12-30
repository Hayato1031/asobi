# frozen_string_literal: true

module Asobi
  # Plain sentences that are not errors (greetings, hints). They live apart
  # from Messages, whose every entry must teach with an example.
  module Say
    TEXTS = {}

    module_function

    def add(key, en:, ja:) = TEXTS[key] = { en:, ja: }
    def text(key, **vars) = format(TEXTS.fetch(key).fetch(Messages.language), **vars)
  end

  Messages.add(:sketch_no_show,
               en: "%{file} never calls show, so there is nothing to see yet. Add a line at the end, like:  show circle",
               ja: "%{file} に show がありません。最後に1行足してください。例：show circle")
  Messages.add(:sketch_endless,
               en: "%{word} calls itself and never stops. To draw something inside itself, like a tree, count down and stop at 0, " \
                   "like return line(20) if n == 0",
               ja: "%{word} が自分自身を呼び続けて、終わりません。木のように自分の中に自分を描くときは、数を減らしていって 0 で止めてください。" \
                   "例：return line(20) if n == 0")
  Say.add(:sketch_this_line, en: "This line", ja: "この行")
  Messages.add(:sketch_exit,
               en: "exit stops everything, so the picture could not be finished. To leave a block early, " \
                   "use next with a picture, like next circle if t > 0.5",
               ja: "exit は全部を終わらせるので、絵を最後まで作れませんでした。ブロックを途中で抜けるには、next に絵を渡してください。" \
                   "例：next circle if t > 0.5")
  Say.add(:sketch_did_you_mean,
               en: " Did you mean: %{words}?",
               ja: " もしかして：%{words}")
  Messages.add(:sketch_unreadable,
               en: "asobi can't read %{file}. Check that the file exists, like:  asobi flower.rb",
               ja: "%{file} を読めません。ファイルがあるか確かめてください。例：asobi flower.rb")
  Messages.add(:retired_scale,
               en: "%{word} was retired in asobi 0.3.0. Use scale instead (more than 1 is bigger, less than 1 is smaller), like %{example}",
               ja: "%{word} は asobi 0.3.0 でなくなりました。かわりに scale を使ってください（1 より大きいと大きく、小さいと小さくなります）。例：%{example}")
  Messages.add(:retired_turn,
               en: "%{word} was retired in asobi 0.3.0. Angles are plain degrees now: %{value}.%{word} is %{degrees} degrees, like rotate(%{degrees})",
               ja: "%{word} は asobi 0.3.0 でなくなりました。角度はそのまま度で書きます（%{value}.%{word} は %{degrees} 度）。例：rotate(%{degrees})")
  Messages.add(:retired_gray,
               en: "gray was retired in asobi 0.3.0. Use the colour :gray, or hsl for any shade of gray, like colored(:gray) or colored(%{example})",
               ja: "gray は asobi 0.3.0 でなくなりました。色の :gray か、好きな明るさの灰色なら hsl を使ってください。例：colored(:gray)、colored(%{example})")
  Messages.add(:retired_shape,
               en: "%{word} was retired in asobi 0.3.0. Make it from simpler shapes, like %{example}",
               ja: "%{word} は asobi 0.3.0 でなくなりました。かんたんな形を組み合わせて作れます。例：%{example}")
  Messages.add(:retired_moon,
               en: "moon was retired in asobi 0.3.0. Make one from circles: a full moon is circle(20).colored(:ivory).glowing(8), and a crescent is a circle with one in the colour of the paper on it, like %{example}",
               ja: "moon は asobi 0.3.0 でなくなりました。丸で作れます。満月は circle(20).colored(:ivory).glowing(8)、三日月は丸に紙の色の丸を重ねます。例：%{example}")

  # The words asobi 0.3.0 retired: cloud, drop, moon, gray (the helper;
  # the colour :gray stays), Numeric#turn and turns, grow and shrink. They
  # are not methods any more and nothing answers to them, but an old sketch
  # that still says one is told what to write now, not only Ruby's bare
  # "undefined method". The sketch runner (live view, web playground) puts
  # the hint in its error, and NameError#detailed_message (what Ruby
  # prints for plain `ruby sketch.rb` and irb) adds it under Ruby's own.
  module Retired
    SHAPES = {
      moon: "circle(20).colored(:gold) + circle(17).move(right: 8, up: 4).colored(:white)",
      drop: "petal(30, 20)",
      cloud: "circle(12).repeat(3).in_row(gap: -8)"
    }.freeze

    module_function

    # The teaching text for +error+, or nil when it is not about a retired
    # word. Asked narrowly, so other libraries' errors stay as they are:
    # grow and shrink of something that has scale, turn of a number, and
    # the others only when called on their own (or as Asobi.moon).
    def hint(error)
      return nil unless error.is_a?(NameError)

      name = error.name
      receiver = begin
        error.receiver
      rescue ArgumentError
        nil
      end
      case name
      when :grow, :shrink
        return nil unless receiver.respond_to?(:scale)

        Messages.text(:retired_scale, word: name, example: "scale(#{amount(error, name == :grow ? 2 : 0.5)})")
      when :turn, :turns
        return nil unless receiver.is_a?(Numeric) && receiver.real?

        degrees = receiver * 360
        degrees = degrees.round if degrees == degrees.round
        Messages.text(:retired_turn, word: name, value: receiver.inspect, degrees:)
      when :gray
        Messages.text(:retired_gray, example: "hsl(0, 0, #{amount(error, 50)})") if alone?(error, receiver)
      when *SHAPES.keys
        return nil unless alone?(error, receiver)

        Messages.text(name == :moon ? :retired_moon : :retired_shape, word: name, example: SHAPES[name])
      end
    rescue StandardError
      nil
    end

    # Called with no receiver (or on Asobi itself), as the shape words were.
    def alone?(error, receiver)
      return true if receiver.equal?(Asobi)

      !error.is_a?(NoMethodError) || error.private_call?
    end

    # The number the old call gave (grow(3), grow(to: 3), gray(30)), or +usual+.
    def amount(error, usual)
      given = error.is_a?(NoMethodError) ? error.args.first : nil
      given = given[:to] if given.is_a?(Hash)
      Check.number?(given) ? given : usual
    end

    # What Ruby prints for an error nobody rescued (and irb shows): its own
    # message, then the hint on the next line. "Did you mean" is left out where
    # it would lead away: under a hint on how to write it, and when it knows
    # only words of Ruby's own (redo for red).
    module Detailed
      def detailed_message(highlight: false, **options)
        hint = Retired.hint(self) || InMath.hint(self)
        writing = Writing.hint(self) unless hint
        options[:did_you_mean] = false if writing || (!hint && Writing.misleading?(self))
        text = super(highlight:, **options)
        hint ||= writing
        return text unless hint

        text = text.dup.force_encoding(message.encoding) if text.encoding == Encoding::BINARY # (as Ruby 3.2 gives it)
        "#{text}\n#{hint}"
      rescue Encoding::CompatibilityError # (a file in Shift_JIS)
        text
      end

      # The same text and bytes, but as UTF-8: irb shows the hint in the
      # encoding of this, and Ruby's own words are in plain ASCII.
      def message
        text = super
        Messages.language == :ja && text.encoding != Encoding::UTF_8 && text.ascii_only? ? text.dup.force_encoding(Encoding::UTF_8) : text
      end
    end
  end

  # Math.sin(low), rand(low): Ruby's own functions make a number of what they
  # get without asking it, so no word of asobi can teach there, and "can't
  # convert Asobi::Value into Float" does not. The hint for it is shown where
  # the one for a retired word is.
  module InMath
    # The teaching text for +error+, or nil when it is about anything else.
    def self.hint(error)
      return unless error.is_a?(TypeError)

      name = error.message[/\bAsobi::(\w+) into (?:Float|Integer)\b/, 1]
      given = Asobi.const_get(name) if name && Asobi.const_defined?(name)
      return unless given.is_a?(Class)

      if given <= Value then Messages.text(:value_in_math)
      elsif given <= Art then Messages.text(:picture_in_math)
      end
    rescue StandardError
      nil
    end
  end

  # show, play and send_osc, and running a sketch file.
  #
  # What show does depends on where it runs:
  #   1. ASOBI_LIVE=0                          only remember (tests, CI)
  #   2. inside Sketch.evaluate (live server)  only remember
  #   3. a script run with plain `ruby x.rb`   remember; show it live after the script ends
  #   4. irb and friends                       start the live server, push on every show
  module Sketch
    Shown = Data.define(:thing, :on, :paper, :grain, :controls, :renderer, :screen) do
      def initialize(thing:, on: :white, paper: nil, grain: nil, controls: true, renderer: nil, screen: {}) = super

      # The options for Reel.of, Reel.steps and Reel.preview (the screen
      # effects as written, in the order they were written).
      def options = { on:, paper:, grain:, controls:, renderer:, **screen }
    end

    @mutex = Mutex.new
    @shown = nil
    @song = nil # what the last play asked for (an Asobi::Song), or nil
    @sends = [].freeze # what send_osc asked for (Asobi::Sendings), one for each address
    @playground = false
    @evaluating = false
    @waiting = nil # what finish will make: { shown:, song:, sends:, code:, path:, tempo: } (and steps: once finish_some began), or nil
    @exit_hook = false
    @live = false
    @server = nil
    @began = Time.now
    @stopped_in = [].freeze

    class << self
      # What the last show asked for (a Shown with thing, on, paper, grain,
      # controls, renderer, screen), or nil.
      attr_reader :shown

      # The song the last play asked for (an Asobi::Song), or nil. Every
      # run of a sketch starts without one, so taking out the play line
      # stops the song.
      attr_reader :song

      # What the send_osc lines asked for (Asobi::Sendings), one for each
      # address. Every run of a sketch starts without any, as with song.
      attr_reader :sends

      # The web playground, which has no files, sets this to the songs the
      # site ships (file name => Asobi::Song, like "beat.wav"): there, play
      # takes only those names and teaches that any other file works on
      # your computer. true means no songs at all. false everywhere else.
      attr_accessor :playground

      # The files the last run was in when a mistake, or the live view (after
      # too long), stopped it. A file the sketch requires that could not be
      # read to its end is in no list of Ruby's.
      attr_reader :stopped_in

      # Drop what the last sketch showed, played and sent, the whole Reel
      # still waiting to be made, its tempo (back to 120 bpm, with nothing
      # that says the beats from outside) and the sliders it made
      # (Values.sliders).
      def forget
        @shown = nil
        @song = nil
        @sends = [].freeze
        @waiting = nil
        Tempo.reset!
        Values.reset!
      end

      def evaluating? = @evaluating

      # Does the live view run already (Live.run)? Then a show that comes late,
      # from a Thread or from inside a block, does not start it once more (nor
      # when it ends: a Thread may show until the very last moment).
      attr_writer :live

      # Is +thing+ what the last sketch ran on, its self at the top?
      def main?(thing) = !@main.nil? && @main.equal?(thing)

      def show(picture, on: :white, paper: nil, grain: nil, controls: true, renderer: nil, **screen)
        # Fail on the line of the show, with a teaching message.
        seen = Reel.seen(picture)
        Color.background(on)
        SVG.paper_size(paper) if paper
        SVG.grain_strength(grain)
        Reel.controls(controls)
        effects = Screen.read(screen)
        Screen.no_svg!(effects) if Reel.renderer(renderer) == :svg
        thing = Reel.motion?(seen) ? seen : picture # (one motion for the first look and the whole reel)
        @shown = Shown.new(thing, on, paper, grain, controls, renderer, screen.select { effects.key?(_1) })

        if ENV["ASOBI_LIVE"] == "0" || @evaluating
          # only remember
        elsif (path = script_file)
          register_exit_hook(path) unless @live
        else
          push_to_server
        end
        picture
      end

      # Play a song while the sketch shows, round and round. The file is
      # found from the folder of the sketch file (the current folder when
      # there is none). One song per sketch: a later play replaces it. It
      # goes with what the sketch shows and with every .html it saves
      # afterwards (a saved .svg has no sound).
      def play(name, volume: 1)
        @song = if @playground
                  Song.offered(name, @playground.is_a?(Hash) ? @playground : {}, volume:)
                else
                  Song.open(name, volume:, from: ImageFile.folder_of_caller)
                end
        push_again # irb: what shows now gets the song
        nil
      end

      # Send values over OSC while the sketch shows in the live view: at the
      # start, and then whenever they change (30 times a second at most, the
      # last number always). One send_osc for each address: a later line for
      # the same address replaces it, so irb can change it. A saved page and
      # the playground send nothing.
      def send_osc(address = nil, *args)
        sent = Sending.of(:change, address, args, word: :send_osc)
        if sent.values.empty?
          raise Messages.error(ArgumentError, :send_osc_needs_value,
                               got: "send_osc #{[address, *args].map(&:inspect).join(", ")}")
        end

        @sends = [*@sends.reject { _1.address == sent.address }, sent].freeze
        push_again
        nil
      end

      # A path as UTF-8 text. With no locale (LANG and LC_ALL unset) Ruby tags
      # file names it hands us as US-ASCII or binary, and meeting a UTF-8
      # string they fail with Encoding::CompatibilityError. File names are
      # UTF-8 on macOS and nearly everywhere else, so say so when the bytes fit.
      def utf8_path(path)
        text = path.to_s
        return text if text.encoding == Encoding::UTF_8

        fixed = text.dup.force_encoding(Encoding::UTF_8)
        fixed.valid_encoding? ? fixed : text
      end

      # File.expand_path that survives the same (the folder it starts from too).
      def expand_path(path) = File.expand_path(utf8_path(path), utf8_path(Dir.pwd))

      # `if __FILE__ == $0` is true in a sketch, as it is for ruby itself: +path+
      # is the program while it runs. (Only for a sketch that asks: it also
      # changes what the computer lists as the name of this process.)
      def as_program(code, path)
        return yield unless code.scrub.match?(/\$0|\$PROGRAM_NAME/)

        was = $PROGRAM_NAME
        $PROGRAM_NAME = path
        begin
          yield
        ensure
          $PROGRAM_NAME = was
        end
      end

      # The script being run by plain `ruby x.rb`, or nil (irb, ruby -e ...).
      def script_file
        return nil if defined?(::IRB) || defined?(::Pry)

        name = $PROGRAM_NAME.to_s
        return nil if name.empty? || name == "-e" || name == "-" || !File.file?(name)

        expand_path(name)
      end

      # Run a sketch file and answer its Reel. Never raises for mistakes in
      # the sketch: they come back as an error Reel. preview: as for run.
      def evaluate(path, preview: false)
        path = expand_path(path)
        begin
          code = File.read(path, encoding: "UTF-8")
        rescue SystemCallError
          return Reel.error(Messages.text(:sketch_unreadable, file: File.basename(path)))
        end
        run(code, name: path, preview:)
      end

      # Run a sketch given as a String (the web playground, the site builder)
      # and answer its Reel. Errors name `name` and the line, like a file.
      #   Asobi::Sketch.run("show circle\n", name: "play.rb")
      #
      # A motion can take seconds to become a whole Reel. With preview: true
      # a motion answers a quick preview instead (Reel.preview: one frame,
      # "pending" => true), and finish then makes the whole Reel. The
      # sketch itself runs only once.
      #   first = Asobi::Sketch.run(source, name: "play.rb", preview: true)
      #   whole = Asobi::Sketch.finish if first["pending"]
      def run(source, name: "sketch.rb", preview: false)
        code = source.to_s.dup.force_encoding(Encoding::UTF_8)
        at_work { run_now(code, name.to_s, preview:) }
      end

      # Is a motion waiting for finish?
      def waiting? = !@waiting.nil?

      # The whole Reel of the motion whose preview run (or evaluate) just
      # answered, or nil when nothing is waiting. Never raises for mistakes
      # in the sketch: they come back as an error Reel.
      #
      # The frames are made now, after the sketch ran, and a block in them
      # can ask for the tempo (animate { ... beats(1) ... }): they are made
      # at the tempo the sketch ended with, whatever it is now, and the
      # tempo is put back afterwards. So is finish_some.
      def finish
        at_work do
          waiting = @waiting
          @waiting = nil
          next nil unless waiting

          shown = waiting[:shown]
          Tempo.during(waiting[:tempo]) do
            guarded(waiting[:path], waiting[:code]) do
              Reel.of(shown.thing, **shown.options, **waiting.slice(:code, :song, :sends))
            end
          end
        end
      end

      # finish, a little at a time: works for about +seconds+, then answers
      # nil while the whole Reel is not ready yet (waiting? stays true: call
      # it again). At the end it answers the whole Reel (the same as finish
      # would) or an error Reel, and nothing is waiting any more. The web
      # playground uses it so that a newer edit can stop a long build.
      #   whole = Asobi::Sketch.finish_some(0.08) while Asobi::Sketch.waiting?
      # To give up halfway, forget: the half-made Reel goes with it.
      #
      # One frame is never cut in two, but some pictures need their room
      # first, and then every frame is made in one go, however little
      # +seconds+ is. A block, if there is one, is asked before each of
      # those: when it answers true, all is forgotten and the answer is nil.
      # The live view asks whether the file was saved again.
      #   Asobi::Sketch.finish_some(0.05) { saved_again? }
      def finish_some(seconds, &stop)
        at_work do
          waiting = @waiting
          next nil unless waiting

          shown = waiting[:shown]
          made = Clock.unless_stopped(stop) do
            Tempo.during(waiting[:tempo]) do
              guarded(waiting[:path], waiting[:code]) do
                waiting[:steps] ||= Reel.steps(shown.thing, **shown.options, **waiting.slice(:code, :song, :sends))
                waiting[:steps].step(seconds)
              end
            end
          end
          whole = made&.first
          @waiting = nil if whole || made.nil?
          whole
        end
      end

      # The Reel for whatever was shown last (with the song and the
      # send_oscs, if any).
      def reel(code: nil)
        s = @shown
        Reel.of(s.thing, **s.options, code:, song: @song, sends: @sends)
      end

      private

      # One run, or the making of its reel, at a time (Values.running).
      def at_work(&) = @mutex.synchronize { Values.running(&) }

      # Every run starts afresh: the random call counter at 0, the tempo at
      # 120, no sliders, nothing shown, played or sent. (The tempo the sketch sets
      # then stays, like what it showed and the order of the sliders it
      # made, until the next run or forget: the Reel is made at that tempo,
      # also later by finish.)
      def run_now(code, path, preview: false)
        Random.reset_calls!
        Tempo.reset!
        Values.reset!
        @waiting = nil
        @shown = nil
        @song = nil
        @sends = [].freeze
        @evaluating = true
        begin
          # Like load(path, true): the sketch runs on a fresh "main" of its
          # own, so its classes, constants and methods never leak into Object.
          main = Object.new
          def main.inspect = "main"
          def main.to_s = "main"
          @main = main
          @stopped_in = [].freeze
          as_program(code, path) { noting_where { run_on(main, code, path) } }
        rescue SystemExit
          # a sketch that says exit still gets to show what it showed
        rescue *MISTAKES => e
          return Reel.error(describe(e, path, code), code:)
        ensure
          @evaluating = false
        end

        return Reel.error(Messages.text(:sketch_no_show, file: File.basename(path)), code:) unless @shown
        return first_reel(code, path) if preview

        guarded(path, code) { reel(code:) }
      end

      # See stopped_in. (A SyntaxError and a LoadError know the file that is
      # not on the way there: the broken one, the one that is missing.)
      def noting_where
        yield
      rescue Exception => e # rubocop:disable Lint/RescueException
        named = case e
                when SyntaxError then [e.path]
                when LoadError then [e.path, "#{e.path}.rb"]
                end
        @stopped_in = [*named, *e.backtrace_locations&.map(&:path)].compact.uniq.freeze
        raise
      end

      # The first Reel to show for what was shown last. A still picture is
      # already whole. A motion gets a quick preview, and is remembered
      # (in @waiting) so that finish can make its whole Reel; a motion
      # whose preview is whole already (a Canvas reel of words only) has
      # nothing to wait for.
      def first_reel(code, path)
        shown = @shown
        return guarded(path, code) { reel(code:) } unless Reel.motion?(shown.thing)

        song = @song
        sends = @sends
        first = guarded(path, code) do
          Reel.preview(shown.thing, **shown.options, code:, song:, sends:)
        end
        @waiting = { shown:, song:, sends:, code:, path:, tempo: Tempo.now } if first["pending"]
        first
      end

      # The block's Reel, or an error Reel if the sketch's own code fails
      # while the pictures are being made.
      def guarded(path, code)
        yield
      rescue SystemExit, *MISTAKES => e
        Reel.error(describe(e, path, code), code:)
      end

      # What a sketch can get wrong. Not Ctrl-C, nor what Live raises to stop it.
      # (Plain is `raise Exception` itself, not the other kinds of it.)
      Plain = Module.new { def self.===(error) = error.instance_of?(Exception) }
      MISTAKES = [ScriptError, StandardError, SystemStackError, SecurityError, NoMemoryError, Plain].freeze
      private_constant :Plain, :MISTAKES

      # "flower.rb:4  undefined local variable or method 'petl' ..."
      # (parts.rb:2, when it is in a file the sketch requires.)
      def describe(error, path, code = nil)
        part = part_of(error, path)
        path, code = part, (File.read(part, encoding: "UTF-8") rescue nil) if part
        name = File.basename(path)
        message = readable(error.message.to_s).gsub(path, name).gsub(/#<Class:0x\h+>::/, "") # (a class of the sketch)
        # the sketch's own "main" reads as main, like the top level of a file
        message = message.sub(/ for (?:an instance of Object|main:Object|#<Object:0x\h+>)/, " for main") if error.respond_to?(:receiver) && (error.receiver.equal?(@main) rescue false)
        hint = Retired.hint(error) || InMath.hint(error) || Writing.hint(error, code) || without_end(error, path)
        if error.is_a?(SyntaxError) && !hint
          lines = message.lines.map(&:rstrip).reject(&:empty?).first(4)
          lines[0] = "#{name}: #{lines[0]}" unless lines[0].to_s.start_with?("#{name}:")
          return lines.join("\n")
        end

        line = error.is_a?(SyntaxError) ? Writing.line(error) : line_in(error, path)
        head = hint || message.lines.first.to_s.strip
        text = line ? "#{name}:#{line}  #{head}" : head
        hint ? text : text + suggestion(error)
      end

      # Text of any encoding (what a file or another program said) as UTF-8.
      def readable(text)
        text = text.dup.force_encoding(Encoding::UTF_8) if [Encoding::BINARY, Encoding::US_ASCII].include?(text.encoding)
        text.encode(Encoding::UTF_8, invalid: :replace, undef: :replace).scrub
      end

      # The sketch's own file +error+ is in, when that is not the sketch.
      def part_of(error, path)
        return unless path.start_with?("/") && File.file?(path)

        at, = error.instance_variable_get(:@asobi_at) # (see line_in)
        places = if at then [File.expand_path(at)]
                 elsif error.is_a?(SyntaxError) then [error.path]
                 else (error.backtrace_locations || []).map { _1.absolute_path || _1.path } # (the sketch itself has only a path)
                 end
        own = [path, File.realpath(path)]
        folders = own.map { File.join(File.dirname(_1), "") }
        place = places.find { _1 && (own.include?(_1) || (_1.start_with?(*folders) && !_1.start_with?(__dir__) && !_1.include?("/gems/") && File.file?(_1))) }
        place unless own.include?(place)
      rescue SystemCallError, NoMethodError
        nil
      end

      # tree(n - 1) in tree(n), and nothing that stops it; exit in a block.
      def without_end(error, path)
        return Messages.text(:sketch_exit) if error.is_a?(SystemExit)
        return unless error.is_a?(SystemStackError)

        inside = (error.backtrace_locations || []).select { _1.absolute_path == path || _1.path == path }
        word, times = inside.map(&:base_label).tally.max_by(&:last)
        return unless times.to_i > 50

        # (a lambda that calls itself has no name: it is in run_on, below)
        Messages.text(:sketch_endless, word: word == "run_on" ? Say.text(:sketch_this_line) : word)
      end

      def line_in(error, path)
        file, line = error.instance_variable_get(:@asobi_at) # (raised where the frames are made: Outside)
        return line if file && File.expand_path(file) == File.expand_path(path)

        spot = (error.backtrace_locations || []).find { _1.absolute_path == path || _1.path == path }
        spot&.lineno
      end

      def suggestion(error)
        words = Writing.suggestions(error).first(3)
        words.empty? ? "" : Say.text(:sketch_did_you_mean, words: words.join(", "))
      rescue StandardError
        ""
      end

      def register_exit_hook(path)
        return if @exit_hook

        @exit_hook = true
        at_exit do
          failure = $!
          next if failure && !(failure.is_a?(SystemExit) && failure.success?)

          begin
            require_relative "live"
            code = File.read(path, encoding: "UTF-8")
            # A preview first; Live.run asks finish for the rest. Not kept
            # in a variable here, so it goes once Live.run has pushed it.
            Live.run(path, began: @began, initial: @mutex.synchronize { first_reel(code, path) })
          rescue Interrupt
            nil
          end
        end
      end

      # irb: a quick preview of a motion first, then the whole Reel (unless
      # the preview is whole already).
      def push_to_server
        require_relative "live"
        @server ||= Live.start(announce: true)
        shown = @shown
        first = Reel.preview(shown.thing, **shown.options, song: @song, sends: @sends)
        @server.push(first) if first
        @server.push(reel) if first.nil? || first["pending"]
      end

      # In irb, what shows now again, with what play or send_osc just changed.
      def push_again
        push_to_server if !@evaluating && ENV["ASOBI_LIVE"] != "0" && @server && @shown
      end
    end
  end

  # Show a picture on screen. The last show wins.
  #   show flower
  #   show flower, on: :black
  #   show flower, paper: [800, 800]
  #   show flower, grain: true
  #   show flower, controls: false     never show the record / code buttons
  #   show flower, renderer: :svg      drawn as SVG frames (see Asobi::Reel.of)
  #   show flower, crt: true           a screen effect over it (see Asobi::Screen):
  #                                    crt:, chromatic:, glitch:, pixelated:, feedback:
  def self.show(picture, on: :white, paper: nil, grain: nil, controls: true, renderer: nil, **screen)
    Sketch.show(picture, on:, paper:, grain:, controls:, renderer:, **screen)
  end

  # Play a song while the sketch shows (see Sketch.play).
  #   play "song.mp3"
  #   play "song.mp3", volume: 0.5
  def self.play(name, volume: 1) = Sketch.play(name, volume:)

  # Send values over OSC while the sketch shows (see Sketch.send_osc).
  #   send_osc "/cutoff", by(:slider, :cutoff)
  #   send_osc "/xy", by(:mouse_x), by(:mouse_y)
  def self.send_osc(address = nil, *args) = Sketch.send_osc(address, *args)

  # The word itself, available everywhere like puts.
  module ShowWord
    def show(picture, on: :white, paper: nil, grain: nil, controls: true, renderer: nil, **screen)
      Asobi::Sketch.show(picture, on:, paper:, grain:, controls:, renderer:, **screen)
    end
    private :show
  end

  # play, available everywhere like show.
  module PlayWord
    def play(name, volume: 1) = Asobi::Sketch.play(name, volume:)
    private :play
  end

  # send_osc, available everywhere like show.
  module SendOscWord
    def send_osc(address = nil, *args) = Asobi::Sketch.send_osc(address, *args)
    private :send_osc
  end
end

# Runs a sketch's code on +main+. Written out here, outside module Asobi, on
# purpose: code given to instance_eval as a String sees the constants of the
# place that calls it. Called from inside the module, a sketch's Random was
# Asobi::Random (not Ruby's own), and the class Room of a helper file was
# Asobi::Room. From here they are what plain `ruby sketch.rb` finds.
def (Asobi::Sketch).run_on(main, code, path) = main.instance_eval(code, path, 1)
Asobi::Sketch.private_class_method :run_on

Object.include(Asobi::ShowWord)
Object.include(Asobi::PlayWord)
Object.include(Asobi::SendOscWord)
[NameError, TypeError, ArgumentError, SyntaxError].each { _1.prepend(Asobi::Retired::Detailed) }
