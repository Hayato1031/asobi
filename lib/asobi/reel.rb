# frozen_string_literal: true

require "json"

module Asobi
  # The reel is what the browser plays (DESIGN.md section 9): a list of SVG
  # fragments, how fast to play them, the viewBox, the background colour and
  # (for the live view) the code and any error.
  #
  # Pure Ruby on purpose: no sockets, threads or file watching, so it also
  # runs inside ruby.wasm.
  module Reel
    MAX_FRAMES = 900
    PLAYER = File.join(__dir__, "web", "player.js")
    # What a page needs besides the player to draw a Canvas reel: its check and its painter.
    PAINTER = %w[check.js paint.js].map { File.join(__dir__, "web", _1) }.freeze
    # What a page needs besides, only when its reel has "screen" (the screen effects).
    SCREEN = File.join(__dir__, "web", "screen.js")
    RENDERERS = %i[canvas svg].freeze
    # A moving picture, or a picture with a reacting part, is a Canvas reel
    # for the default renderer too (DESIGN.md section 16; it was false while
    # stage 2 was made, when only renderer: :canvas made them Canvas reels).
    CANVAS_MOVES_BY_DEFAULT = true

    @default_renderer = :canvas

    class << self
      # The renderer a reel is made for when renderer: does not say:
      # :canvas (a Canvas reel, see Asobi::Canvas) or :svg (this module's
      # reel of SVG frames). :canvas, the player draws both (DESIGN.md
      # section 16); the site stays on :svg until stage 6.
      attr_reader :default_renderer

      def default_renderer=(value)
        raise Messages.error(ArgumentError, :bad_renderer, got: Check.shown(value)) unless RENDERERS.include?(value)

        @default_renderer = value
      end
    end

    module_function

    # A Hash that JSON.generate turns into the Reel contract.
    #
    #   Reel.of(flower)                         one frame, fps 1
    #   Reel.of(flower.spin(every: 4), fps: 30) 120 frames
    #   Reel.of(flower, grain: true)            fine grain on every frame
    #   Reel.of(flower, controls: false)        the player never shows its buttons
    #   Reel.of(flower, song: song)             with a song (an Asobi::Song, made by play)
    #   Reel.of(flower, renderer: :svg)         SVG frames, whatever the default renderer
    #   Reel.of(flower, crt: true)              screen effects (Asobi::Screen): the reel's "screen"
    #   Reel.of(flower, sends: sends)           with what send_osc asked for (Asobi::Sendings, Sketch.sends)
    #
    # renderer: :canvas makes a Canvas reel (Asobi::Canvas, DESIGN.md
    # section 16): a motion, or a picture with reacting parts, as its clock
    # parts (Asobi::Clock.of), which the browser turns. renderer: :svg is
    # always the reel below, exactly as before, and a teaching error for
    # what it cannot draw (D13: a reaction word that leaves other motion
    # words on the clock, heart.spin.pulse.when_clicked; a reaction that
    # moves parts each in its own loop, (a.spin(every: 2) + b.pulse(every:
    # 3)).when_clicked; ③: a slider, a switch, a value of a key or of the
    # beat, :svg_values; when_hovered). Without renderer:, Reel.default_renderer: :canvas
    # (the default) makes every picture a Canvas reel, moving and reacting
    # ones too (CANVAS_MOVES_BY_DEFAULT); :svg, the reel below. A motion
    # that is your own object with every and at(t) is the reel below
    # either way (planned?).
    #
    # Grain is a small constant fragment (a noise filter and one rectangle
    # over the view) added to the end of every frame, so the player needs
    # nothing new and the grain stays still while the picture moves.
    #
    # While one reel is built, boxes, SVG and trail moments that were
    # already worked out are reused, then forgotten (see Asobi::Memo).
    #
    # Reacting parts (flower.pulse.when_clicked) are not drawn into the
    # frames. Each frame holds a marker <!--asobi:p1--> where a part goes,
    # and "parts" holds each part's own frames and who turns them:
    #
    #   "parts" => { "p1" => { "frames" => [...], "fps" => 30, "turn" => "click" },
    #                "p2" => { "frames" => [...], "turn" => "value", "from" => "mouse_x" } }
    #
    # Equal parts share one id; a part's frames may hold markers of other
    # parts. With no reacting part there is no "parts" at all, and the reel
    # is exactly what it always was. (See Asobi::Parts and DESIGN.md
    # section 9.) A part that makes a sound says so with "sound" => "pop"
    # or "note" => 60.
    #
    # With a song there is "song" => { "id" => ..., "src" => "/song/ID" }
    # (and "volume" when it is not 1): the live view serves the file at src.
    # A saved page puts the whole file there instead (see Reel.html).
    # Without one there is no "song" at all.
    #
    # What the picture sends over OSC (flower.pulse.sending("/a"), and
    # sends:) is the Canvas reel's "sends" (Asobi::Sending). The live view
    # sends them. An SVG reel sends nothing: it is only a picture.
    def of(thing, **options) = Memo.during { build(thing, **options) }

    # Reel.of itself, without the Memo around it: all the steps at once.
    def build(thing, **options) = Steps.new(thing, **options).step

    # Reel.of, a little at a time. The web playground builds a motion's
    # whole reel this way, so that between two pieces it can notice a
    # newer edit and stop. Same options as Reel.of.
    #
    #   steps = Reel.steps(flower.spin(every: 4))
    #   reel = steps.step(0.08) until steps.done?   # about 80 ms of work per call
    #   reel == Reel.of(flower.spin(every: 4))      # => true, byte for byte
    #
    # Reuse (Asobi::Memo) spans the whole build: the steps keep their own
    # notes from one call to the next. Dropping the steps object drops
    # the notes too.
    def steps(thing, **options) = Steps.new(thing, **options)

    # The work of one reel: each picture, its box and its SVG, one picture
    # after the other, so that one with too much to write (SVG::MAX_CHARS)
    # stops early; then the reel itself. step(seconds) works until about that much time has passed (always
    # at least one piece), then answers the reel, or nil if it is not
    # ready yet. step without seconds does everything.
    class Steps
      def initialize(thing, fps: 30, on: :white, paper: nil, code: nil, grain: nil, controls: true, song: nil,
                     sends: [], renderer: nil, **screen)
        @screen = Screen.read(screen)
        canvas = Reel.renderer(renderer) == :canvas
        @moves = canvas && Reel.canvas_moves?(renderer) # moving and reacting pictures as Canvas reels too
        @background = Color.background(on)
        @strength = SVG.grain_strength(grain)
        @paper = paper
        @code = code
        @controls = Reel.controls(controls)
        @song = Reel.song(song)
        @sends = sends
        @part_fps = fps
        thing = Reel.seen(thing)
        if Reel.motion?(thing)
          @motion = thing
          @moments, @fps = Reel.moments(thing, fps)
          @pictures = []
        else
          @motion = nil
          @moments = []
          @fps = 1
          @pictures = [thing]
        end
        @canvas = canvas && (!@motion || (@moves && Reel.planned?(@motion))) # a Canvas reel is tried first (see work_once)
        @build = nil # the Canvas reel being made (Canvas::Build)
        Screen.no_svg!(@screen) unless @canvas # before the errors of the SVG reel: it has no effects
        Reel.svg_draws!(@motion) if @motion && !@canvas
        @boxes = []
        @svgs = []
        @notes = {} # Memo notes kept for the whole build
        @parts = Parts::Collection.new # the reacting parts found so far
        @built = {} # id => the part's finished Hash
        @part = nil # the part being built: { seconds:, fps:, pictures:, svgs: }
        @reel = nil
      end

      def done? = !@reel.nil?

      def step(seconds = nil)
        return @reel if @reel

        stop = seconds && now + seconds
        Memo.during(@notes) do
          Parts.during(@parts) do
            until @reel
              work_once
              break if stop && now >= stop
            end
          end
        end
        @notes = @parts = nil if @reel # finished: let the notes go now
        @reel
      end

      private

      def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      # One small piece of work: one picture, one box or one SVG (of the
      # reel, then of each reacting part found while writing them). A still
      # picture for the Canvas renderer is first tried as a Canvas reel, in
      # one piece: when a part of it reacts, it is made again from its
      # clock parts (when moving pictures are Canvas reels), or the work
      # goes on as an SVG reel. A motion for the Canvas renderer is made
      # from its clock parts, a piece at a time (Canvas::Build).
      def work_once
        return canvas_piece if @canvas

        work_on_svg
      end

      def canvas_piece
        @build ||= canvas_build(@motion || @pictures.first, clock: !@motion.nil?)
        @build.step
        return unless @build.done?

        @reel = @build.reel
        return if @reel

        if @moves && !@build.clock?
          @build = canvas_build(@pictures.first, clock: true)
        else
          Screen.no_svg!(@screen)
          @canvas = false # on as an SVG reel (a motion's clock parts never have a Reaction left)
          @build = nil
          Reel.svg_draws!(@motion) if @motion
        end
      end

      def canvas_build(art, clock:)
        Canvas::Build.new(art, paper: @paper, clock:, background: @background, grain: @strength, code: @code,
                               controls: @controls, song: @song, screen: @screen, sends: @sends)
      end

      def work_on_svg
        if @boxes.size < @pictures.size
          @boxes << @pictures.last.box(IDENTITY)
        elsif @svgs.size < @pictures.size
          @svgs << (@motion ? Reel.svg_frame(@pictures.last) : @pictures.last.svg)
        elsif @pictures.size < @moments.size
          @pictures << Asobi.art(@motion.at(@moments[@pictures.size]))
        elsif @built.size < @parts.size
          work_on_part(@parts.list[@built.size])
        else
          @reel = finished_reel
        end
      end

      # One picture or one SVG of a reacting part, or its finished Hash.
      # Writing its frames may find new parts (parts inside parts): they
      # join the end of the list and are built in their turn.
      def work_on_part(reaction)
        unless @part
          Reel.svg_values!(reaction)
          Reel.svg_reacts!(reaction)
          seconds, fps = reaction.moments(@part_fps)
          @part = { seconds:, fps:, pictures: [], svgs: [] }
        end
        pictures = @part[:pictures]
        svgs = @part[:svgs]
        if svgs.size < pictures.size
          svgs << Reel.svg_frame(pictures.last)
        elsif pictures.size < @part[:seconds].size
          pictures << reaction.picture_at(@part[:seconds][pictures.size])
        else
          @built["p#{@built.size + 1}"] = part_reel(reaction, svgs, @part[:fps])
          @part = nil
        end
      end

      # One part as the reel carries it: frames, fps (not for a value),
      # then who turns them.
      def part_reel(reaction, svgs, fps)
        out = { "frames" => svgs }
        out["fps"] = fps if fps
        Drawing.turn(reaction).each { |name, value| out[name.to_s] = value }
        out
      end

      def finished_reel
        box = @motion ? Box.union(@boxes) : @boxes.first
        view = SVG.view(box, paper: @paper).map { _1.to_f.round(3) }
        svgs = @svgs
        if @strength
          noise = SVG.grain(view, @strength)
          svgs = svgs.map { _1 + noise }
        end
        reel = { "frames" => svgs, "fps" => @fps, "view" => view, "background" => @background, "code" => @code,
                 "error" => nil }
        reel["controls"] = false unless @controls
        reel["song"] = @song if @song
        reel["parts"] = @built unless @built.empty?
        reel
      end
    end

    # How many moments of a motion the preview looks at to guess the room
    # the whole loop needs. Few, so the preview is quick.
    PREVIEW_MOMENTS = 8

    # A quick first look at a motion, to show while the whole reel is still
    # being made (it can take seconds). Same options as Reel.of.
    #
    #   Reel.preview(flower.spin(every: 4))
    #   # => { "frames" => [<the picture at 0 seconds>], "pending" => true, ... }
    #
    # - One frame: the picture at 0 seconds, exactly the first frame of the
    #   whole reel.
    # - "pending" => true says "the motion is still on its way".
    # - "fps" is what the whole reel will have.
    # - "view" is a guess, so the picture does not jump in size when the
    #   whole reel arrives: the room taken by a few moments spread over the
    #   loop (or the paper, when there is one). Those moments are frames of
    #   the whole reel, so the guess is never bigger than the real view.
    # - Never "parts": a reacting part is drawn in place, at rest.
    # - The "song", when there is one, so the music can start (or go on)
    #   before the motion is ready.
    #
    # A still picture has nothing to wait for: the answer is nil. A motion
    # for the Canvas renderer (see Reel.of) is its Canvas reel with only the
    # first frame of each frames part and "pending" => true; a motion of
    # words only has nothing more to make, and its preview is its whole
    # Canvas reel (no "pending").
    #
    # Like Reel.of, it reuses what it has already worked out while it runs
    # (see Asobi::Memo).
    def preview(thing, **options)
      thing = seen(thing)
      renderer = options[:renderer]
      moves = Reel.renderer(renderer) == :canvas && canvas_moves?(renderer) && planned?(thing)
      return nil unless motion?(thing)

      Memo.during { moves ? canvas_preview(thing, **options) : build_preview(thing, **options) }
    end

    # Reel.preview of a motion for the Canvas renderer.
    def canvas_preview(thing, fps: 30, on: :white, paper: nil, code: nil, grain: nil, controls: true, song: nil,
                       sends: [], renderer: nil, **screen)
      Check.whole(fps, word: :save, name: :fps, example: "save(\"flower.html\", fps: 30)", min: 1, of: :time)
      build = Canvas::Build.new(thing, paper:, clock: true, background: Color.background(on), grain: SVG.grain_strength(grain),
                                       code:, controls: Reel.controls(controls), song: Reel.song(song), preview: true,
                                       screen: Screen.read(screen), sends:)
      build.step until build.done?
      build.reel
    end

    # Reel.preview itself, without the Memo around it.
    def build_preview(thing, fps: 30, on: :white, paper: nil, code: nil, grain: nil, controls: true, song: nil,
                      sends: [], renderer: nil, **screen) # (sends: an SVG reel sends nothing)
      Reel.renderer(renderer)
      Screen.no_svg!(Screen.read(screen))
      background = Color.background(on)
      strength = SVG.grain_strength(grain)
      shows_controls = Reel.controls(controls)
      song = Reel.song(song)
      svg_draws!(thing)

      # The same loop as Reel.moments: frame i is at every * i / count seconds.
      fps = Check.whole(fps, word: :save, name: :fps, example: "save(\"flower.html\", fps: 30)", min: 1, of: :time)
      every = Check.number(thing.every, word: :every, name: :every, example: "spin(every: 4)", min: 0)
      count = every.positive? ? ((every * fps).round).clamp(1, MAX_FRAMES) : 1
      rate = every.positive? ? count / every : 1
      rate = rate.round if (rate - rate.round).abs < 1e-9

      first = Asobi.art(thing.at(0))
      box = first.box(IDENTITY)
      if paper.nil? && count > 1
        # Frame numbers spread evenly over the loop, like 0, 15, 30 ... of 120.
        moments = Array.new(PREVIEW_MOMENTS) { |k| k * count / PREVIEW_MOMENTS }.uniq - [0]
        boxes = moments.map { |i| Asobi.art(thing.at(every * i / count)).box(IDENTITY) }
        box = Box.union([box, *boxes])
      end

      view = SVG.view(box, paper:).map { _1.to_f.round(3) }
      svg = svg_frame(first)
      svg += SVG.grain(view, strength) if strength
      reel = { "frames" => [svg], "fps" => rate, "view" => view, "background" => background, "code" => code,
               "error" => nil, "pending" => true }
      reel["controls"] = false unless shows_controls
      reel["song"] = song if song
      reel
    end

    # Does +renderer+ (as given: nil for the default) make moving and
    # reacting pictures Canvas reels? (See CANVAS_MOVES_BY_DEFAULT.)
    def canvas_moves?(renderer) = renderer == :canvas || (renderer.nil? && CANVAS_MOVES_BY_DEFAULT)

    # Can the motion +thing+ be a Canvas reel? Every motion asobi makes can
    # (Asobi::Clock.of reads its plan). Your own object with every and
    # at(t) has no plan to read: it stays an SVG reel, as in 0.3, whichever
    # renderer is asked for.
    def planned?(thing) = thing.is_a?(Motion)

    # D13 (DESIGN.md section 16): the SVG reel cannot draw a reaction word
    # that leaves other motion words of +motion+ on the page clock (D1:
    # heart.spin.pulse.when_clicked; the Motion's plan has a Plan::React);
    # nor one with a slider, a switch, a band of a sound or a value of a key
    # or of the beat, or when_hovered (svg_values!): when one of those is such a
    # word, its own error is raised (leaving out renderer: :svg is the way for all).
    def svg_draws!(motion)
      raise Messages.error(ArgumentError, :svg_values) if outside_beats?(motion)

      found = []
      clock_reactions(motion, {}.compare_by_identity, found)
      return if found.empty?

      found.each { svg_values!(_1) }
      raise Messages.error(ArgumentError, :svg_reaction_clock)
    end

    # The SVG of +picture+ for a list of frames, of a motion or of a reacting
    # part. Each frame is whole by itself, so each would carry the photos in
    # it along: a teaching error instead (DESIGN.md section 18). The one
    # frame of a still picture may have them.
    def svg_frame(picture)
      svg = picture.svg
      raise Messages.error(ArgumentError, :svg_image) if svg.include?("<image ")

      svg
    end

    # The Plan::React of +motion+ and of the motions it is made of, into
    # +found+.
    def clock_reactions(motion, seen, found)
      return if seen[motion] || !motion.respond_to?(:plan)

      seen[motion] = true
      plan = motion.plan
      case plan
      when Motion::Plan::React then found << plan
      when Motion::Plan::Combine then plan.parts.each { clock_reactions(_1, seen, found) if _1.is_a?(Motion) }
      end
      source = plan.respond_to?(:source) ? plan.source : nil
      clock_reactions(source, seen, found) if source.is_a?(Motion)
    end

    # ③ (DESIGN.md section 16, "③ の細部"): the SVG reel, 0.3's, cannot
    # play a slider, a switch (toggle: true: a click's, a key's, or a
    # value's) or a value of a key or of the beat (by(when_pressed("1")),
    # by(on_beat)): its parts would only rest, and nothing would say why;
    # nor when_hovered (0.5.0), whose parts would go round and round.
    # A teaching error says to leave out renderer: :svg. A still picture
    # saved as .svg draws them at rest, as always (no reel).
    def svg_values!(reaction)
      raise Messages.error(ArgumentError, :svg_values) if svg_values?(reaction)
      raise Messages.error(ArgumentError, :svg_hovered) if reaction.once
    end

    # Does +reaction+ (a Reaction or a Plan::React) use a slider, a switch,
    # a band of a sound, a value of a key or of the beat, OSC (a value, or
    # on_osc after a motion: DESIGN.md section 17) or MIDI (section 19)? Or is
    # it the part of a word that was given a value, circle(10 + low * 40), or
    # a sum in by (section 18)?
    def svg_values?(reaction)
      reaction.is_a?(ValuePart) || (reaction.is_a?(Reaction) && outside_beats?(reaction.motion)) ||
        !reaction.slider.nil? || !reaction.band.nil? || reaction.toggle == true || !reaction.beat.nil? ||
        !reaction.osc.nil? || !reaction.midi.nil? || !reaction.curve.nil? || (reaction.turn == "value" && !reaction.key.nil?)
    end

    # Does something in +motion+ follow beats from outside (bpm on_osc(...),
    # DESIGN.md section 19)?
    def outside_beats?(motion) = !Tempo.signal.nil? && motion.is_a?(Motion) && Motion.loops(motion).any?(&:beats)

    # D13: nor a reaction (a click, a key, a beat or a value) that moves
    # parts each in its own loop (D12: (a.spin(every: 2) + b.pulse(every:
    # 3)).when_clicked), where the loops differ: 0.3's reel turned them as
    # one. A value moves each part to v times its own peak (or its every),
    # where 0.3 moved them all to v times one peak (when every part had the
    # same every and the same peak) or the whole loop: for a value the
    # parts must have the same every and the same peak. A hover is the same
    # in both (the loop plays while the pointer is over it).
    def svg_reacts!(reaction)
      return if reaction.turn == "hover" || !reaction.motion.respond_to?(:plan)

      value = reaction.turn == "value"
      loops = Motion.targets(reaction.motion).map { loop_of(_1.plan, value) }
      return if loops.all? { same_loop?(_1, loops.first) }

      raise Messages.error(ArgumentError, :svg_reaction_periods)
    end

    # How a reaction moves a part of +plan+: [every, peak], the peak (for a
    # value) the seconds to its farthest point as Clock.of has it, or nil
    # (the whole loop).
    def loop_of(plan, value)
      every = plan.every.to_f
      far = value && plan.is_a?(Motion::Plan::Word) && plan.farthest && !plan.stagger
      [every, far ? every * plan.farthest : nil]
    end

    def same_loop?(one, other)
      return false unless (one[0] - other[0]).abs <= 1e-9
      return other[1].nil? if one[1].nil?

      !other[1].nil? && (one[1] - other[1]).abs <= 1e-9
    end

    # :canvas or :svg (nil is the default renderer), or a teaching error.
    def renderer(value)
      return Reel.default_renderer if value.nil?
      raise Messages.error(ArgumentError, :bad_renderer, got: Check.shown(value)) unless RENDERERS.include?(value)

      value
    end

    # true or false (nil counts as true: the buttons show), or a teaching error.
    def controls(value)
      return true if value.nil?
      raise Messages.error(ArgumentError, :bad_controls, got: Check.shown(value)) unless [true, false].include?(value)

      value
    end

    # The "song" of a reel for an Asobi::Song (as the live view serves it),
    # or nil for no song.
    def song(song)
      return nil if song.nil?
      raise ArgumentError, "song: takes the Asobi::Song that play makes, not #{song.inspect}" unless song.is_a?(Song)

      song.entry
    end

    # What the screen shows when the sketch is broken.
    def error(message, code: nil) = { "error" => message.to_s, "code" => code }

    # A complete page that plays the reel by itself, full window. With a
    # song (song: an Asobi::Song), the whole file goes inside the page, so
    # the page plays it anywhere; a song over Song::EMBED_LIMIT is a
    # teaching error. So does the song of +thing+ when that is a reel, and the
    # photos of the reel ("images"), each once, as the copies asobi makes. A Canvas reel brings its check
    # and painter (PAINTER) into the page too, and is drawn with its grain,
    # and with screen.js when it has "screen" (the screen effects); the page
    # of an SVG reel is as it always was.
    def html(thing, title: "asobi", song: nil, **options)
      Reel.renderer(options[:renderer])
      src = Reel.song(song) && song.data_uri # the song is checked before the work of the reel
      reel = reel?(thing) ? thing : of(thing, song:, **options)
      sound = song ? song.entry(src) : reel["song"] && with_sound(reel["song"])
      reel = reel.merge("song" => sound) if sound
      reel = reel.merge("images" => reel["images"].map { embedded(_1) }) if reel["images"]
      page(reel, title)
    end

    # One of the "images" of a reel with the photo itself in it: a saved page
    # has no live view to ask. A reel that was made somewhere else may name a
    # photo asobi doesn't have. That is a teaching error, not a page with a
    # hole in it, unless the photo can stand next to the page ("assets/...").
    def embedded(image)
      return image if image["src"].start_with?("data:")

      file = ImageFile.find(image["id"])
      return image.merge("src" => file.data_uri) if file
      return image if image["src"].start_with?("assets/")

      raise Messages.error(ArgumentError, :reel_image_missing, id: image["id"])
    end

    # The "song" of a reel with the sound itself in it, likewise.
    def with_sound(song)
      id, src, volume = song.values_at("id", "src", "volume")
      return song unless src == "/song/#{id}" # (only the live view has that)

      path = Song.find(id)
      found = Song.open(path, volume: volume || 1) if path && File.file?(path)
      raise Messages.error(ArgumentError, :reel_song_missing, id:) unless found&.id == id

      found.entry(found.data_uri)
    end

    # Write the page of Reel.html to +path+. Unless song: says otherwise, a
    # sketch's song (play "song.mp3", see Asobi::Sketch.song) goes with it:
    # every .html a sketch saves after its play line plays the song.
    def save(thing, path, **options)
      options = { song: Reel.sketch_song }.merge(options)
      File.write(path.to_s, html(thing, **options), encoding: "UTF-8")
      path
    end

    # The song the sketch running now asked for, or nil.
    def sketch_song = defined?(Asobi::Sketch) && Asobi::Sketch.respond_to?(:song) ? Asobi::Sketch.song : nil

    # Is +thing+ a reel already (an SVG reel or a Canvas reel)?
    # (A Hash of your own may well have "frames": 4 in it.)
    def reel?(thing)
      thing.is_a?(Hash) && (thing["asobi"] == "canvas" || (thing["frames"].is_a?(Array) && thing.key?("view")))
    end

    # The player program, safe to put between <script> tags.
    def player_js = inline_js(PLAYER)

    # A browser file of lib/asobi/web, safe to put between <script> tags.
    def inline_js(path) = File.read(path, encoding: "UTF-8").gsub("</script", "<\\/script")

    # A reel as JSON. A Canvas reel's scene can nest deeper than
    # JSON.generate goes by itself (100 levels); Canvas.reel keeps it to
    # Canvas::MAX_DEPTH nodes.
    def json(reel) = JSON.generate(reel, max_nesting: false)

    # JSON that can sit inside a <script> tag: "<" never appears raw.
    def script_json(data) = json(data).gsub("<", "\\u003c")

    def motion?(thing) = thing.respond_to?(:at) && thing.respond_to?(:every)

    # +thing+ as a reel sees it: a motion as it is, and of anything else the
    # picture it becomes, or the motion, when something in it moves
    # ([circle(2), circle(5).pulse], as with to_art).
    def seen(thing) = motion?(thing) ? thing : Motion.reach(thing)

    # The moments of one loop of a motion: [seconds of each frame, fps].
    # They are spread evenly over exactly one loop (frame i is at
    # every * i / count seconds, as in Motion#frames), so the last frame
    # leads straight back to the first. The fps reported is count / every:
    # an Integer when it is whole, else a Float. Never more than
    # MAX_FRAMES; a longer loop gets a lower fps.
    def moments(motion, fps)
      fps = Check.whole(fps, word: :save, name: :fps, example: "save(\"flower.html\", fps: 30)", min: 1, of: :time)
      every = Check.number(motion.every, word: :every, name: :every, example: "spin(every: 4)", min: 0)
      return [[0], 1] unless every.positive?

      count = ((every * fps).round).clamp(1, MAX_FRAMES)
      rate = count / every
      [Array.new(count) { |i| every * i / count }, (rate - rate.round).abs < 1e-9 ? rate.round : rate]
    end

    def page(reel, title)
      canvas = reel["asobi"] == "canvas"
      files = canvas ? PAINTER : []
      files += [SCREEN] if canvas && reel.key?("screen")
      painter = files.map { "<script>#{inline_js(_1)}</script>\n" }.join
      <<~HTML
        <!doctype html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>#{Asobi.escape(title)}</title>
        <style>
          html, body { margin: 0; height: 100%; overflow: hidden; }
          #stage { position: fixed; inset: 0; }
        </style>
        </head>
        <body>
        <div id="stage"></div>
        <script>#{player_js}</script>
        #{painter}<script>
          AsobiPlayer.mount(document.getElementById("stage")).update(#{script_json(reel)});
        </script>
        </body>
        </html>
      HTML
    end
  end

  Messages.add(:bad_renderer,
               en: "renderer can be :canvas or :svg, like show flower, renderer: :svg. You gave %{got}.",
               ja: "renderer には :canvas か :svg を渡してください（いまは %{got}）。例：show flower, renderer: :svg")

  Messages.add(:svg_reaction_clock,
               en: "renderer: :svg cannot draw a reaction word that leaves other motion words on the clock, like " \
                   "heart.spin.pulse.when_clicked (the spin keeps turning, the pulse waits for a click). Without " \
                   "renderer: :svg (with the Canvas renderer, renderer: :canvas) it is drawn as written.",
               ja: "renderer: :svg では、反応の言葉の前に時計で動く言葉が残る形（例：heart.spin.pulse.when_clicked。" \
                   "spin は回り続け、pulse はクリックを待つ）は描けません。renderer: :svg を外せば（Canvas で描けば。" \
                   "renderer: :canvas）、書いたとおりに描けます。")

  Messages.add(:svg_hovered,
               en: "when_hovered plays only on the Canvas renderer. Leave out renderer: :svg, like show flower",
               ja: "when_hovered は Canvas でだけ動きます。renderer: :svg を外してください。例：show flower")

  Messages.add(:svg_reaction_periods,
               en: "renderer: :svg cannot draw a reaction that moves parts each in its own loop, like " \
                   "(a.spin(every: 2) + b.pulse(every: 3)).when_clicked (each part moves once, in its own loop). " \
                   "Without renderer: :svg (with the Canvas renderer, renderer: :canvas) it is drawn as written; " \
                   "with renderer: :svg, give the parts the same every: (for a value, the same motion word too).",
               ja: "renderer: :svg では、自分の周期で動く部品をまとめて反応させる形（例：(a.spin(every: 2) + " \
                   "b.pulse(every: 3)).when_clicked。部品ごとに自分の周期で1回動く）は描けません。renderer: :svg を" \
                   "外せば（Canvas で描けば。renderer: :canvas）、書いたとおりに描けます。renderer: :svg のままなら、" \
                   "部品の every をそろえてください（値で動かすときは動きの言葉も）。")

  Messages.add(:svg_image,
               en: "renderer: :svg cannot draw a photo in a picture that moves or reacts: every frame would carry the whole " \
                   "file. Leave out renderer: :svg, like show image(\"cat.jpg\").spin",
               ja: "renderer: :svg では、動く絵や反応する絵に写真を入れられません（コマごとに写真が丸ごと入り、" \
                   "大きくなりすぎるため）。renderer: :svg を消せば動きます。例：show image(\"cat.jpg\").spin")

  Messages.add(:reel_image_missing,
               en: "A photo of this reel is not here (%{id}), and a saved page needs the photo itself. Save the picture " \
                   "instead of its reel, like flower.save(\"flower.html\")",
               ja: "このリールの写真（%{id}）が、いま手元にありません。保存するページには、写真そのものが要ります。" \
                   "リールではなく、絵のほうを保存してください。例：flower.save(\"flower.html\")")

  Messages.add(:reel_song_missing,
               en: "The song of this reel is not here (%{id}), and a saved page needs the sound itself. Save the picture " \
                   "instead of its reel, after its play line, like flower.save(\"flower.html\")",
               ja: "このリールの曲（%{id}）が、いま手元にありません。保存するページには、音のファイルそのものが要ります。" \
                   "リールではなく、絵のほうを play の行のあとで保存してください。例：flower.save(\"flower.html\")")

  Messages.add(:bad_controls,
               en: "controls can be true or false, like show flower, controls: false. You gave %{got}.",
               ja: "controls には true か false を渡してください（いまは %{got}）。例：show flower, controls: false")

  Art::SAVERS[".html"] = ->(art, path, **options) { Reel.save(art, path, **options) }
end
