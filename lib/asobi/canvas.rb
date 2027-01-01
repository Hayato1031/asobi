# frozen_string_literal: true

require "json"

module Asobi
  # The Canvas renderer, Ruby side: it follows a drawing (drawing.rb) and
  # writes a Canvas reel (DESIGN.md section 16, "Canvas リール v1"), which a
  # browser draws on a Canvas 2D (lib/asobi/web/paint.js). A still picture
  # is drawn as it is; a picture in motion or with reacting parts is drawn
  # from its clock parts (Asobi::Clock: words, frames, reacts, trails),
  # which the browser turns on the page's clock.
  #
  # The reel is plain data, ready for JSON.generate: tables of photos,
  # colours, gradients, looks, shapes, fonts, shared parts and frames parts,
  # each written once and referred to by its number, and the scene, a tree
  # of nodes:
  #
  #   ["draw", shape, look]          one shape (numbers in shapes and looks)
  #   ["group", [node, ...]]         in order, the last on top
  #   ["move", x, y, node]           moved
  #   ["place", [a, b, c, d, e, f], node]   under any transform (Affine)
  #   ["look", {...}, node]          see-through, effects, blend (one layer)
  #   ["tiles", [node, ...]]         a kaleidoscope's slices, added up
  #   ["use", shared]                a part written once in "shared"
  #   ["word", {...}, node, room]    a motion word, on the page's clock
  #   ["frames", part, every, delay, room(, child)]   a part of the frames table
  #   ["react", {...}, node]         what a click, a key, a beat or a value turns
  #   ["later", seconds, node]       the node some seconds ago (a trail)
  #   ["hole"]                       in a frame: the frames node's child
  #
  # A part of the frames table is written as the pictures it has, each once
  # with the frames it is there for; of their numbers those that change are
  # [k], the numbers of track k, one a frame (tracks.rb). The part of a word
  # that was given a value says "between": the browser shows also what is
  # between two of its frames.
  #
  # Every rule of asobi is already applied by the drawing; colours are
  # numbers ([r, g, b, alpha]), and every shape names its own look, so the
  # browser never inherits colours nor reads a colour name.
  module Canvas
    VERSION = 1
    FPS = 60 # the frames parts are made at this rate (fewer when there would be too many)
    MAX_NODES = 200_000 # nodes drawn in one frame, every copy of a shared part counted
    MAX_CHARS = 20_000_000 # the reel as JSON, in the characters a browser counts
    MAX_DEPTH = 1_000 # nodes inside nodes, from the scene down
    # What one frame draws: the numbers of its paths and the characters of
    # its words, every shape as often as it is drawn (each copy counted).
    MAX_WORK = 20_000_000
    MAX_TEXT = 10_000 # characters in one text (as a browser counts them, see length)
    MAX_FONT = 100 # characters in one font name
    MAX_NAMES = 32 # names in one font
    MAX_FRAMES = 3_600 # frames in one frames part: a minute at 60 a second
    MAX_ALL_FRAMES = 7_200 # frames in the whole frames table
    MAX_TRACKED = 8_000_000 # numbers in all tracks
    MAX_BANDS = 64 # the bands a reel may listen to (values.bands)
    MAX_SLIDERS = 16 # the sliders of one picture (values.sliders)
    MAX_TOGGLES = 16 # the keys one picture switches with, toggle: true (values.toggles)
    MAX_OSC = 16 # the OSC addresses one picture listens to (values.osc; DESIGN.md section 17)
    MAX_MIDI = 32 # the knobs, pads and keys one picture follows (values.midi; DESIGN.md section 19)
    MAX_SENDS = 16 # the OSC messages one picture sends (sends; DESIGN.md section 18)
    # A reel too long to send is made again with its frames parts at the
    # next of these rates, a frames part at FPS first.
    RATES = [60, 30, 15, 8, 4, 2, 1].freeze
    # A reel's length is foreseen from its first frames: once ESTIMATE_AFTER
    # frames of a picture are measured, its frames still to make are
    # counted at their mean length, and when that takes the reel past
    # MAX_CHARS * ESTIMATE_MARGIN it is made again at the next rate at
    # once, not after most of its frames (Builder#estimate). Lengths only,
    # never time: a sketch gets the same reel on every machine.
    ESTIMATE_AFTER = 8
    ESTIMATE_MARGIN = 1.1
    # How many times a frames table that grew past MAX_ALL_FRAMES while it
    # was made (frames parts inside frames) is planned again, smaller.
    REPLANS = 4
    PATH = { move: 0, line: 1, cubic: 2, quad: 3, close: 4 }.freeze # Q (3) is never written yet
    # Font names a browser knows as kinds of font, written without quotes.
    GENERIC_FONTS = %w[serif sans-serif monospace cursive fantasy system-ui].freeze
    # What a font name may hold: letters and marks of any script, digits,
    # spaces, hyphens, underscores and dots.
    FONT_NAME = /\A[\p{L}\p{M}\p{Nd} _.\-]+\z/
    BLACK = [0, 0, 0, 1].freeze
    NOWHERE = [0, 0, 0, 0].freeze # see-through
    REACTS = :asobi_canvas_reacts # thrown when a part reacts the SVG way (a Reaction, not a clock part)
    FOUR_BYTES = "\xF0-\xF4".b.freeze # the first bytes of UTF-8's four-byte characters
    HOLE = ["hole"].freeze
    # A word's own numbers, as the reel writes them, in this order (after
    # its ease, when it has one).
    WORD_PARAMS = { "spin" => %i[clockwise], "pulse" => %i[to height], "sway" => %i[by], "orbit" => %i[radius],
                    "fade" => %i[from to], "flash" => %i[from to], "bounce" => %i[height], "drift" => %i[dx dy],
                    "shift_color" => %i[from to more] }.freeze
    # A react's fields, as the reel writes them, in this order (check.js
    # copies them in it): a value's one source is from (with what or band),
    # slider, key, beat, osc (with lo and hi, or hit) or midi (with hit, and
    # toggle then), and a curve when it is a sum with one; once (a hover's),
    # toggle and hit are true. A react of turn "osc" has its osc, one of turn
    # "midi" its midi (and sound or note). One that sends has the number of its
    # message in sends last (Builder#numbered).
    REACT_FIELDS = %i[turn once key from slider beat what band osc midi lo hi hit curve toggle sound note].freeze

    module_function

    # The Canvas reel of +art+, or nil when a part of it reacts the SVG way
    # (an Asobi::Reaction: the SVG reel draws it). +art+ is a still picture,
    # or one whose moving and reacting parts are clock parts (Asobi::Clock).
    # +view+ is the view as Reel works it out, +background+ a CSS colour and
    # +grain+ a strength (or nil); code, controls and song as in an SVG reel.
    # With +preview+, each frames part holds only its first frame and the
    # reel says "pending" (a picture of words only is whole already, and
    # does not).
    #
    # Raises a teaching error when a font or a text cannot go into the reel
    # (FONT_NAME, MAX_FONT, MAX_NAMES, MAX_TEXT), or when the reel would be
    # too big for a browser (MAX_NODES, MAX_DEPTH, MAX_WORK, MAX_CHARS, and
    # MAX_ALL_FRAMES frames parts): those pictures can be drawn with
    # renderer: :svg. So does a picture with more than MAX_SLIDERS sliders,
    # switching with more than MAX_TOGGLES keys, listening to more than
    # MAX_OSC OSC addresses, following more than MAX_MIDI knobs and pads, or
    # sending more than MAX_SENDS messages.
    #
    # The reel declares the sliders, the keys of the switches, the OSC
    # addresses and the knobs and pads its reacts use, and only those
    # (values.sliders in the order they were made, Values.in_order;
    # values.toggles, values.osc and values.midi in the order the picture
    # first has them), as it declares the bands. +screen+
    # is what Asobi::Screen.read made of the screen effects: the reel's
    # "screen" field, and the sliders, keys and addresses they use go into
    # values too (Screen.values). So do those of what the picture sends:
    # its own sendings, and +sends+ (what send_osc asked for), in the
    # reel's "sends" field (Asobi::Sending).
    def reel(art, view:, background: "white", grain: nil, code: nil, controls: true, song: nil, preview: false,
             screen: {}, sends: [])
      build = Build.new(art, view:, background:, grain:, code:, controls:, song:, preview:, screen:, sends:)
      build.step until build.done?
      build.reel
    end

    # How long a browser finds +text+ (UTF-8): JavaScript counts a character
    # outside the Basic Multilingual Plane (most emoji) as two, and those
    # are the characters of four bytes, whose first byte is F0 to F4.
    def length(text)
      return text.length if text.ascii_only?

      text.length + text.b.count(FOUR_BYTES)
    end

    # A react's fields (REACT_FIELDS, as Drawing.turn names them): names,
    # keys and addresses as text, a band and a note as whole numbers, the
    # ends of an OSC value's in: (lo, hi) as they were written (not
    # rounded: an Integer stays one), once, toggle and hit as true (only true
    # is written), a curve as its numbers. Also the head of a value in the
    # reel's "screen" field (Asobi::Screen.field).
    def react_fields(fields)
      out = {}
      REACT_FIELDS.each do |name|
        value = fields.fetch(name) { fields[name.to_s] }
        next if value.nil? || value == false

        as_is = value.is_a?(Integer) || value.is_a?(Float) || value == true || value.is_a?(Array) || value.is_a?(Values::Slider)
        out[name.to_s] = as_is ? value : value.to_s
      end
      out
    end

    # A number as the reel writes it: rounded like SVG (Asobi.fmt), and an
    # Integer when it is whole, so JSON has no ".0" (and never "-0").
    def num(number)
      rounded = number.to_f.round(3)
      return 0 if rounded.zero?

      whole = rounded.to_i
      whole == rounded ? whole : rounded
    end

    # A clock's number (a time, a word's size) as the reel writes it: not
    # rounded (DESIGN.md section 16, "数の送り方": a beat of 128 BPM is
    # 0.46875 seconds), an Integer when it is whole, never "-0".
    def exact(number)
      value = number.to_f
      return 0 if value.zero?

      value.finite? && value.abs < 2**53 && value == value.round ? value.round : value
    end

    # A part's delay as the reel writes it: 0 or more, as it is (DESIGN.md
    # section 16: the clock is at the fraction of (t - delay) / every). A
    # delay below 0 is moved up by whole loops: the clock turns the same.
    def delay(seconds, every)
      seconds = seconds.to_f
      seconds.negative? ? seconds % every.to_f : seconds
    end

    # +seconds+ as beats of a tempo of +bpm+ a minute, as the reel writes
    # them (DESIGN.md section 19). The browser counts them back into seconds,
    # beats * 60 / bpm: written so that they are the very same ones, where
    # there is such a number.
    def beats(seconds, bpm)
      count = seconds * bpm / 60
      near = count.round(9)
      exact(near * 60 / bpm == seconds ? near : count)
    end

    # The largest share of their frames the frames +parts+ keep (the same
    # for all: each floor(natural * share), but at least its least) so that
    # the whole table has at most MAX_ALL_FRAMES; nil when it needs no less.
    def share(parts)
      return nil if parts.sum(&:natural) <= MAX_ALL_FRAMES

      fewest = parts.sum(&:least)
      if fewest > MAX_ALL_FRAMES
        by_value = parts.count { _1.node.value } > parts.size / 2 # (most often: in the frames of a click)
        raise Messages.error(ArgumentError, by_value ? :canvas_too_many_value_parts : :canvas_too_many_parts, count: fewest)
      end

      low = 0.0
      high = 1.0
      64.times do
        middle = (low + high) / 2
        total = parts.sum { |part| [(part.natural * middle).floor, part.least].max }
        total <= MAX_ALL_FRAMES ? low = middle : high = middle
      end
      low
    end

    # A CSS colour (Color.css) as [r, g, b, alpha]: r, g, b whole numbers
    # from 0 to 255, alpha from 0 to 1. nil for "none". currentcolor is
    # black, as in a page with no colour of its own.
    def rgba(css)
      key = css.to_s.strip.downcase
      return nil if key == "none"
      return BLACK if key == "currentcolor"

      r, g, b, a = Color.rgba(css)
      r ? [r.round, g.round, b.round, num(a)].freeze : BLACK
    end

    # The font names of a text's font, as the reel lists them:
    # "Menlo, monospace" is ["Menlo", "monospace"]. Spaces inside a name
    # are one space; a kind of font (GENERIC_FONTS, ui-...) is in small
    # letters, as a browser matches it. A name with anything but letters,
    # digits, spaces, hyphens, underscores and dots is a teaching error:
    # it could not be written safely into the browser's font. So are more
    # than MAX_NAMES names, and a name longer than MAX_FONT. A name is
    # checked as it is written (a kind of font in small letters can be
    # longer: "İ" is an "i" and a dot).
    def font(text)
      names = text.to_s.split(",").map { _1.strip.gsub(/\s+/, " ") }.reject(&:empty?)
      names = [Drawing::FONT] if names.empty?
      raise Messages.error(ArgumentError, :canvas_font_names, count: names.size) if names.size > MAX_NAMES

      names.map do |name|
        small = name.downcase
        name = small if GENERIC_FONTS.include?(small) || small.start_with?("ui-")
        raise Messages.error(ArgumentError, :canvas_font, got: text.inspect) unless name.match?(FONT_NAME)

        long = length(name)
        raise Messages.error(ArgumentError, :canvas_font_long, length: long) if long > MAX_FONT

        name
      end.freeze
    end

    # One Canvas reel, made a piece at a time (Reel.steps makes a moving
    # reel this way): the scene, then each frame of each frames part, then
    # the reel. step does one piece; Canvas.reel does them all. A picture
    # with no frames part is one piece. The rooms of the frames parts come
    # out of the frames (Clock::Film); of the frames that are not made (at a
    # lower rate) one more piece each. The pieces are always the same and in
    # the same order, so the reel is the same however it is made.
    #
    #   Build.new(picture, view: [...])             a picture as it is
    #   Build.new(motion, clock: true, paper: nil)  its clock parts
    #                                               (Clock.of), the view
    #                                               around their rooms
    #
    # When the reel comes out longer than MAX_CHARS, it is made again from
    # the start with its frames parts at the next rate (RATES), as soon as
    # its first frames foresee it (ESTIMATE_AFTER); when frames parts made
    # inside frames parts push the table past MAX_ALL_FRAMES, it is made
    # again with every part cut to a smaller share.
    #
    # The frames are written as items with tracks (tracks.rb), and whole
    # (+whole+, each one the list of its nodes) in a preview, and to check
    # the items by: the frames are the same ones.
    #
    # A preview (+preview+: the first frame of each frames part) does not
    # wait for the rooms of its frames parts: Clock.of guesses them (and
    # the view around them) from a few frames. Where a guess would go into
    # a frame, the preview is made again from the start with the real
    # rooms (Clock::Guessed), so its frames are always the ones a preview
    # with the real rooms has.
    class Build
      class << self
        # Whether every reel is written with whole frames, and whether the
        # items are read from the nodes of those only (without Walk): for the
        # tests and tools that compare them (nothing a sketch can say).
        attr_accessor :whole, :by_nodes
      end

      def initialize(art, view: nil, paper: nil, clock: false, background: "white", grain: nil, code: nil,
                     controls: true, song: nil, preview: false, screen: {}, sends: [], whole: Build.whole)
        @art = art
        @given_view = view
        @view = view
        @paper = paper
        @clock = clock
        @background = background
        @grain = grain
        @code = code
        @controls = controls
        @song = song
        @preview = preview
        @screen = screen
        @sends = sends
        @tempo = Tempo.now # what its beats are counted in, whatever a block says later
        @whole = whole || preview
        @guesses = preview ? {}.compare_by_identity : nil # the frames parts whose rooms it guessed (see unguess)
        @keeping = Clock::Keeping.new(preview ? Clock::Keeping::FEW : Clock::Keeping::ALL, staying: preview)
        @rates = RATES.dup
        @share = nil
        @replans = 0
        @notes = {} # Memo notes kept for the whole build
        @phase = :scene
        @done = false
        @reel = nil
      end

      # The reel, once done (nil when a part reacts the SVG way).
      attr_reader :reel

      def done? = @done

      # The frames a second the frames parts were made at (FPS, or fewer
      # when the reel would be too long), once done.
      def rate = @rates.first

      # Is +art+ made into clock parts first?
      def clock? = @clock

      # One piece of the work.
      def step
        return @reel if @done

        Clock.keeping(@keeping) { Memo.during(@notes) { piece } }
        if @done
          @keeping.finish
          @keeping = @notes = nil
        end
        @reel
      rescue Clock::Guessed
        raise unless @guesses

        unguess
        @reel
      end

      private

      def piece
        case @phase
        when :scene
          make_scene
          finish if @phase == :tables && !@builder.tables? # nothing more to make: one piece
        when :tables
          @phase = :rooms if @builder.tables_step
          again(rates: @rates.drop(1)) if too_long? && @rates.size > 1
        when :rooms then @phase = :finish if @builder.rooms_step
        else finish
        end
      end

      # Will the reel be longer than MAX_CHARS, or have more numbers in its
      # tracks than MAX_TRACKED? The frames made so far are longer already
      # (the floor), or the frames still to make, as long as the ones
      # measured, would take it well past (the estimates).
      def too_long?
        @builder.floor > MAX_CHARS || @builder.estimate > MAX_CHARS * ESTIMATE_MARGIN ||
          @builder.tracked_estimate > MAX_TRACKED * ESTIMATE_MARGIN
      end

      def make_scene
        @tree ||= @clock ? Clock.of(@art, guesses: @guesses) : Asobi.art(@art)
        @builder = Builder.new(fps: @rates.first, share: @share, first_only: @preview, guesses: @guesses, whole: @whole,
                               bpm: @tempo.bpm)
        scene = catch(REACTS) { [@builder.scene(@tree)] }
        if scene
          @scene = scene.first
          @builder.tables_from(@scene)
          @phase = :tables
        else
          @done = true # a part reacts the SVG way: the SVG reel draws it
        end
      end

      def finish
        scene = finished_scene or return
        if (share = @builder.replan)
          @replans += 1
          raise Messages.error(ArgumentError, :canvas_too_many_frames) if @replans > REPLANS

          return again(share:)
        end

        @view ||= SVG.view(@tree.box(IDENTITY), paper: @paper) # (last: the frames have told their rooms by now)
        reel = { "asobi" => "canvas", "v" => VERSION, "view" => @view.map { Canvas.num(_1) },
                 "background" => Canvas.rgba(@background) || NOWHERE, "fps" => FPS }
        field, name = @tempo.signal
        reel["tempo"] = { "bpm" => Canvas.exact(@tempo.bpm), field => name }.compact if field || @builder.beats?
        reel.merge!(@builder.tables)
        reel["scene"] = scene
        sends = Sending.table(@builder.sends, @art, @sends)
        reel["sends"] = sends unless sends.empty?
        values = Screen.values(@screen, @builder.values, @builder.declared_bands, sends, field == "osc" ? [name] : [])
        reel["values"] = values if values
        reel["grain"] = Canvas.num(@grain) if @grain
        reel["screen"] = Screen.field(@screen) unless @screen.empty?
        reel["code"] = @code
        reel["error"] = nil
        reel["controls"] = false unless @controls
        reel["song"] = @song if @song
        reel["pending"] = true if @preview && @builder.framed?
        length = Canvas.length(Reel.json(reel))
        if length > MAX_CHARS && @builder.shorten_tracks
          length = Canvas.length(Reel.json(reel)) # (the tracks are the reel's own)
        end
        if length > MAX_CHARS || @builder.tracked > MAX_TRACKED
          return again(rates: @rates.drop(1)) if @builder.framed? && !@preview && @rates.size > 1
          return again(whole: true) unless length > MAX_CHARS

          raise Messages.error(ArgumentError, :canvas_too_long, length:)
        end

        @reel = reel
        @done = true
      end

      # The scene, finished (Builder#finish). An item can have a move that
      # is by 0, 0 in some of its frames, one node more there than a whole
      # frame has: when that is too much, the whole frames say whether the
      # picture is (and it starts again with those: nil).
      def finished_scene
        @builder.finish(@scene)
      rescue ArgumentError
        raise unless @builder.items? && @builder.over

        again(whole: true)
        nil
      end

      # Start again from the scene: at the next rate, with a smaller share,
      # or with whole frames.
      def again(rates: @rates, share: nil, whole: @whole)
        @rates = rates
        @share = share
        @whole = whole
        @builder = nil
        @phase = :scene
      end

      # Start again from the start, with the real rooms: a guessed room
      # was about to go into a frame (Clock::Guessed).
      def unguess
        @guesses = nil
        @tree = nil
        @view = @given_view
        @notes = {}
        @replans = 0
        again
      end
    end

    # The painter that builds one Canvas reel (see Asobi::Drawing for what
    # each method is asked to draw). Each method answers a node, or nil
    # when nothing shows, and leaves in @nodes, @depth and @work how many
    # nodes that node is, how deep, and how many path numbers and
    # characters it draws (0 for nil), counted as the limits count them:
    # every node under it once, a use as its shared part. A still picture
    # is counted exactly as it is built; a picture with clock parts is
    # counted again, exactly, when it is finished (see finish), and the
    # counts while it is built are only at most that.
    #
    # Colours are inherited here, not in the browser: the look around a
    # part (its fill, line and line width, as Drawing::DEFAULTS start them)
    # is the context, and every shape is drawn in the look its context
    # gives. A part met again in the same context is built once (a trail,
    # a firework's one spark): the same node is used again.
    #
    # The frames of a frames part are made after the scene, a frame a
    # piece (tables_step): while the scene is built a frames node points to
    # its Part, and finish numbers the parts. Each frame is built loosely
    # (see loosely), read into bones and numbers and followed; the items
    # are written, a piece at a time, after the last one (tracks.rb).
    class Builder
      include Items

      DEFAULT = ["black", "none", 1.0].freeze # Drawing::DEFAULTS: fill, stroke, stroke_width

      # A part of the frames table, while the reel is built:
      #   node      the Clock::Frames whose frames it holds (the first met of
      #             those that share them: Clock::Frames#key)
      #   context   the look its frames are drawn in
      #   hollow    its holes draw nothing (a frames node without a child)
      #   inline    the picture its holes draw themselves (see fix), or nil
      #   natural   its frames at the build's rate (2 for a straight one: see
      #             look_along); count: as many as it gets; made: those made
      #             so far
      #   frames    its frames, whole (each a list of nodes) or as the reel
      #             has them with items ({ "n", "items", "between"? }, once made)
      #   reader, follower   while the frames of its items are made (tracks.rb)
      #   contexts  the looks its holes were drawn in
      #   holes     whether its frames draw the child (once made: done)
      #   split     its holes are in different looks: each node that points
      #             to it gets a part of its own, inline
      #   resting   in a preview: where the value that turns it starts (its one
      #             frame is that place's), or nil
      #   top       the scene points to it (its frames are in the reel)
      #   waiting   frames nodes to finish once it is made
      #   index     its number in the table; stats: see table_of
      Part = Struct.new(:node, :context, :hollow, :inline, :natural, :count, :made, :frames, :reader, :follower,
                        :contexts, :holes, :split, :resting, :top, :done, :queued, :waiting, :index, :stats,
                        keyword_init: true) do
        # (in a frame measured before the parts are numbered: see measure)
        def to_json(*) = "0"

        # Does it follow a value, shown also between two frames (Clock::Frames#value)?
        def between? = node.value == :between

        # The fewest frames it can do with: one alone would never move.
        def least = between? ? 2 : 1

        # One is never another (in a shared part's node: see Items#write_shared).
        def hash = object_id.hash
        def eql?(other) = equal?(other)
      end

      # What a frames node was made of: its Clock::Frames and the context
      # it was drawn in.
      Framed = Struct.new(:clock, :context)

      # Asks +builder+ only for the shape of a Text (Drawing.text).
      Words = Struct.new(:builder) do
        def text(...) = builder.words(...)
      end

      # What a react sends (an Asobi::Sending), until it has its number (see
      # numbered).
      Sent = Struct.new(:sending) do
        def to_json(*) = "0"
      end

      # What the estimates know of the frames of one picture (the parts
      # with one key): how many are measured, their length, the numbers
      # they put into tracks, and how many are still to make.
      Foreseen = Struct.new(:measured, :length, :numbers, :left)

      # What it remembers of what it built, to build each thing once:
      #   memo      context => { part => [node, nodes, depth, work, reacts?] }
      #   shared    context => { part => [number, nodes, depth, work] }
      #   contexts  the looks around a part: one object for each different one
      #   looks     context => look number, or false when it draws nothing
      #   colors    a CSS colour => its number, or nil when it cannot be seen
      Memory = Struct.new(:memo, :shared, :contexts, :looks, :colors) do
        def self.blank = new({}.compare_by_identity, {}.compare_by_identity, {}, {}.compare_by_identity, {})
      end

      def initialize(fps: FPS, share: nil, first_only: false, guesses: nil, whole: false, bpm: Tempo.bpm)
        @bpm = bpm # the reel's tempo
        @beats = false # a part in it is in beats (see finish)
        @colors = []
        @color_index = {}
        @gradients = []
        @gradient_index = {}
        @looks = []
        @look_index = {}
        @shapes = []
        @shape_index = {}
        @shape_work = [] # shape number => path numbers or characters
        @fonts = []
        @font_index = {}
        @font_of = {}
        @images = [] # the photos (ImageFile), in the order they were met
        @shared = []
        @shared_index = {} # shared part => its number (Items#shared_number), of the first @shared_known
        @shared_known = 0
        @tracks = []
        @tracks_of = {} # numbers => the number of their track (Items#track_number)
        @tracks_of_ones = {} # likewise, of r, g and b
        @tracked = 0
        @letters = 0 # in all tracks
        @memory = @lasting = Memory.blank
        @lasting.contexts[DEFAULT] = DEFAULT
        @loose = false # while a frame is built loosely
        @before = nil # then: the memory of the frame before
        @loose_memory = nil # of the last frame built so
        @context = DEFAULT
        @nodes = 0
        @depth = 0
        @work = 0
        @reacts_made = 0
        # clock parts
        @fps = fps
        @share = share
        @first_only = first_only
        @whole = whole || first_only
        @writing = nil # the items being written (Items#start_writing)
        @guesses = guesses # a preview's frames parts whose rooms Clock.of guessed (see inline_part)
        @clock = false # a clock part was written: finish counts the scene again
        @parts = {}.compare_by_identity # a frames part's key => { context => [Part, hollow Part] }
        @inline_parts = {}.compare_by_identity # Clock::Frames => { context => inline Part }
        @framed = {}.compare_by_identity # frames node => Framed
        @roomless = [] # [frames node, its Clock::Frames] for those whose room comes at the end
        @holes_made = 0
        @hole_contexts = nil # while a frame is made: the looks its holes are drawn in
        @hollow = false # while a frame is made whose holes draw nothing
        @inline = nil # while a frame is made whose holes draw this picture
        @declared = {}.compare_by_identity # react node => the bands its value listens to
        @bands = 0
        @banded = false
        @declared_bands = nil # how many bands a value said it listens in (by(:music, bands: n)), once
        @sliders = {} # the sliders' names the reacts use, as keys, in the order the picture has them (see finish)
        @toggles = {} # the keys of the switches, likewise
        @osc = {} # the OSC addresses, likewise (DESIGN.md section 17)
        @midi = {} # the knobs and pads, likewise (DESIGN.md section 19)
        @sends = [] # what the reacts send (Asobi::Sendings), likewise (DESIGN.md section 18)
        @walk = [] # nodes still to look through for frames parts
        @seen = {}.compare_by_identity
        @queue = [] # frames parts to make, in the order they were met
        @unlooked = [] # those of them that may be straight (look_along)
        @line = nil # the Straight of the first of these
        @making = nil
        @keeping = nil # the key whose frame pictures are kept for a part still to make (see picture_of)
        @pictures = {}.compare_by_identity # key => { [i, count] => picture }
        @planned = false
        @floor = 0
        @written = 0 # about how many characters the items made so far take (see follow)
        @moved = 0 # and how many numbers their tracks have
        @foreseen = {}.compare_by_identity # key => Foreseen, for the parts the estimate counts
        @tables = []
        @replan = nil
        @over = false
      end

      # How many nodes the node just built is, how deep, and how much it
      # draws (after scene: the whole scene's, as the limits count them).
      attr_reader :nodes, :depth, :work

      # A smaller share for every frames part, when the table grew past
      # MAX_ALL_FRAMES while it was made (see finish); nil otherwise.
      attr_reader :replan

      # Whether finish found more in it than the limits let it have.
      attr_reader :over

      # The fewest characters the reel can have, from the whole frames made
      # so far (see measure): past MAX_CHARS, the reel is too long already.
      attr_reader :floor

      # How many numbers are in its tracks.
      attr_reader :tracked

      # About how many characters the reel will have, foreseen from the
      # frames measured so far: those, and every frame still to make of
      # the parts the estimate counts (counted?), at the mean length of the
      # frames measured of the same pictures (the parts with one key), once
      # ESTIMATE_AFTER of them are. One picture's frames say nothing of
      # another's: a wall of 2,040 lights and a dot on a longer loop are
      # each foreseen from their own frames, and the dot's frames, not yet
      # made, count nothing. The length of a frame in items is what came
      # with it: the pictures that were not there before, and the numbers
      # that moved.
      def estimate = @floor + @written + foreseen(&:length)

      # About how many numbers its tracks will have, likewise.
      def tracked_estimate = @moved + foreseen(&:numbers)

      def tables
        out = {}
        out["tracks"] = @tracks unless @tracks.empty?
        out["images"] = ImageFile.entries(@images) unless @images.empty?
        out.merge!("colors" => @colors, "gradients" => @gradients, "looks" => @looks, "shapes" => @shapes,
                   "fonts" => @fonts, "shared" => @shared)
        out["frames"] = @tables unless @tables.empty?
        out
      end

      # Every track in the shortest way there is; false when it has none.
      def shorten_tracks
        return false if @tracks.empty?

        shorten_all_tracks
        true
      end

      # Whether its frames are written as items.
      def items? = !@whole && tables?

      # The bands the reel listens to (values.bands), or nil when no react
      # listens to a band.
      def bands = @banded ? @bands : nil

      # How many bands the picture's values said they listen in (the n of
      # by(:music, bands: n)), or nil when none said: the one number a
      # screen effect's band must be of too (Screen.values).
      attr_reader :declared_bands

      # What the reel declares its reacts use (once finished): the names of
      # the sliders, in the order they were made (Values.in_order), the keys
      # of the switches, in the order the picture first has them, the
      # bands, and the OSC addresses and the knobs and pads, in the order the
      # picture first has them; each only when a react uses it. nil when none
      # does.
      def values
        out = Values.sliding(Values.in_order(@sliders.keys))
        out["toggles"] = @toggles.keys unless @toggles.empty?
        out["bands"] = @bands if @banded
        out["osc"] = @osc.keys unless @osc.empty?
        out["midi"] = @midi.keys unless @midi.empty?
        out.empty? ? nil : out
      end

      # Whether something in it is written in beats (once finished): the
      # reel says its tempo then.
      def beats? = @beats

      # What the reacts send, each different message once (once finished):
      # the first of the reel's sends (Sending.table).
      attr_reader :sends

      # Whether the reel has a frames table.
      def framed? = !@tables.empty?

      # Whether the scene met a frames part: its frames are still to make.
      def tables? = !@parts.empty?

      # The scene of a whole picture: its root node (an empty group when
      # nothing shows).
      def scene(art) = build(art) || grown(["group", []], 0, 0, 0)

      # --- shapes --------------------------------------------------------------

      def circle(r)
        r = num(r)
        r.positive? ? draw(["circle", r]) : nothing
      end

      def ellipse(rx, ry)
        rx = num(rx)
        ry = num(ry)
        rx.positive? && ry.positive? ? draw(["ellipse", rx, ry]) : nothing
      end

      def rect(x, y, width, height)
        width = num(width)
        height = num(height)
        width.positive? && height.positive? ? draw(["rect", num(x), num(y), width, height]) : nothing
      end

      def path(commands, fill_rule)
        return nothing if commands.empty?

        numbers = []
        commands.each do |name, *n|
          numbers << PATH.fetch(name)
          n.each { numbers << num(_1) }
        end
        draw(["path", numbers, fill_rule.to_s])
      end

      def text(...)
        shape = words(...)
        shape ? draw(shape) : nothing
      end

      # The shape of some words, or nil when they draw nothing. Its weight and
      # spacing are there both or not at all (400 and 0 are a browser's own).
      def words(string, size, font, origin, x, y, weight: nil, spacing: nil)
        size = num(size)
        return nil if string.empty? || !size.positive?

        length = Canvas.length(string)
        raise Messages.error(ArgumentError, :canvas_text_long, length:) if length > MAX_TEXT

        shape = ["text", string, size, font_number(font), origin.to_s, num(x), num(y)]
        weight || spacing ? shape.push(num(weight || 400), num(spacing || 0)) : shape
      end

      # A photo: in its own colours (a look that says "own"), or painted, as
      # much of it as you can see. Where that is the whole rectangle (a JPG),
      # or only the line around it, a rectangle says it all, and the file
      # need not go in.
      def image(file, width, height)
        fill = @context[0]
        return rect(-width / 2.0, -height / 2.0, width, height) if fill == "none" || (file.kind == :jpg && fill != Style::OWN)

        width = num(width)
        height = num(height)
        return nothing unless width.positive? && height.positive? && look_number(@context)

        draw(["image", image_number(file), width, height])
      end

      def nothing
        @nodes = 0
        @depth = 0
        @work = 0
        nil
      end

      # --- putting together ------------------------------------------------------

      # Transforms directly inside each other become one.
      def transformed(matrix, part)
        while part.is_a?(Transformed)
          matrix *= part.matrix
          part = part.art
        end
        inside = build(part)
        return inside unless inside

        e = num(matrix.e)
        f = num(matrix.f)
        if matrix.translation?
          return inside if e.zero? && f.zero?

          grown(["move", e, f, inside], @nodes, @depth, @work)
        else
          numbers = [num(matrix.a), num(matrix.b), num(matrix.c), num(matrix.d), e, f]
          grown(["place", numbers, inside], @nodes, @depth, @work)
        end
      end

      def styled(style, part) = painted(style, [part])
      def group(style, parts) = painted(style, parts, one: parts.size == 1)

      # A part this frame draws several times (the picture in every slice of
      # a kaleidoscope): written once in "shared" for each look around it,
      # and a use of it for each copy. A shared part refers only to shared
      # parts written before it. A part with a hole in it (inside a frame)
      # is drawn where it is instead: a shared part has no hole.
      #
      # In a frame built loosely the use holds the part itself, unless
      # something reacts in it: then it is written at once, to be the same
      # one, clicked or not, in every frame that has it.
      def shared(part)
        table = (@memory.shared[@context] ||= {}.compare_by_identity)
        found = table[part] || (@before && (table[part] = @before.shared[@context]&.[](part)))
        unless found
          made = @holes_made
          reacts = @reacts_made
          inside = build(part)
          return inside if inside.nil? || @holes_made != made
          return lastingly { shared(part) } if @loose && @reacts_made != reacts

          number = @loose ? [inside].freeze : (@shared << inside).size - 1
          found = table[part] = [number, @nodes, @depth, @work].freeze
        end
        grown(["use", found[0]], found[1], found[2], found[3])
      end

      # A part that reacts the SVG way (an Asobi::Reaction): the SVG reel
      # draws it. A picture for the Canvas reel has clock parts instead.
      def reacting(_reaction) = throw(REACTS)

      # --- clock parts (Asobi::Clock) ----------------------------------------------

      # A motion word on the page's clock: its name and numbers, not rounded,
      # around its child, and its room.
      def word(node)
        inside = build(node.child)
        return inside unless inside

        @clock = true
        grown(["word", word_fields(node), inside, room_of(node.room)], @nodes, @depth, @work)
      end

      # A frames part: a node that points to it in the frames table (whose
      # frames are made after the scene, see tables_step), with its child,
      # which a hole in its frames draws, in the look the holes are in.
      # Frames parts with the same key and look share one part of the
      # table (each node with its own delay and child). It counts as one
      # node until its frames are made (finish counts it whole).
      def frames(node)
        return nothing unless node.drawn?

        @clock = true
        context = lasting_context
        child = node.child && lastingly { within_frame(context, false, nil) { build(node.child) } }
        part = part_for(node, context, node.child.nil?)
        out = ["frames", part, every_of(node), timed(node, Canvas.delay(node.delay, node.every)), nil]
        # (a node in a frame is told from the others there by its room too: see Reader#read_frames)
        if @making.nil? && node.measured.is_a?(Clock::Pending) then @roomless << [out, node]
        else out[4] = room_of(node.room)
        end
        out << child if child
        @framed[out] = Framed.new(node, context)
        grown(out, 0, 0, 0)
      end

      # What a click, a key, a beat or a value turns: the fields of
      # Drawing.turn, around the child.
      def react(node)
        around = @resting
        if @first_only && node.turn == "value"
          @resting = Value.along(node.fields[:curve], Values.start(node.fields[:slider]))
        end
        inside = build(node.child)
        @resting = around
        return inside unless inside

        @clock = true
        @reacts_made += 1
        fields = react_fields(node.fields)
        out = ["react", fields, inside]
        if fields.key?("band") && (bands = node.fields.fetch(:bands) { node.fields["bands"] })
          @loose ? out << bands : @declared[out] = bands
        end
        fields["send"] = Sent.new(node.fields[:sent]) if node.fields[:sent]
        grown(out, @nodes, @depth, @work)
      end

      # The child some seconds earlier on all its clocks (a trail's copy).
      def later(node)
        inside = build(node.child)
        return inside unless inside && node.seconds.to_f.positive?

        @clock = true
        grown(["later", Canvas.exact(node.seconds), inside], @nodes, @depth, @work)
      end

      # Inside a frame, where the frames node's child is drawn (nothing in a
      # hollow part, whose node has no child; the child itself in an inline
      # part).
      def hole
        contexts = @hole_contexts
        raise ArgumentError, "asobi met a clock hole outside a frame (a bug in asobi)" unless contexts

        @holes_made += 1 # what holds it is not kept: a hole draws what its frames node says
        context = lasting_context
        contexts << context unless contexts.any? { _1.equal?(context) }
        return nothing if @hollow

        inline = @inline
        return within_frame(@context, false, nil) { build(inline) } if inline

        @nodes = 1
        @depth = 1
        @work = 0
        HOLE
      end

      # --- the frames table --------------------------------------------------------

      # Start the frames table's work from the scene just built.
      def tables_from(scene)
        return if @parts.empty?

        @walk << scene
        walk
        @queue.each { _1.top = true }
      end

      # One piece of the frames table's work: a look through what is new
      # for frames parts, then one frame of one part, or some of its items
      # (or some frames of a part that may be straight). true when all is done.
      def tables_step
        walk
        if @writing
          write_items
        elsif @making
          make_frame
        elsif (part = @unlooked.first)
          look_along(part)
        elsif (part = @queue.shift)
          plan(part) unless @planned
          start(part)
          make_frame
        else
          return true
        end
        false
      end

      # One more picture for the rooms of the frames nodes, where the frames
      # did not tell all of it; true when they are all known.
      def rooms_step
        until @roomless.empty?
          out, node = @roomless.last
          return false unless node.measured.step

          out[4] = room_of(node.room)
          @roomless.pop
        end
        true
      end

      # The scene, finished: when it has clock parts, the shared parts and
      # the frames parts it uses are numbered in the order the check reads
      # them (each after what it uses), what it does not use is left out,
      # and everything is counted again exactly, against the limits: the
      # scene, each shared part and each frame (DESIGN.md section 16, "数え
      # 方"), and the sliders, the keys of the switches, the OSC addresses
      # (16 each) and the knobs and pads (32) its reacts use. A still picture
      # is as it was built.
      def finish(scene)
        return scene unless @clock

        rooms_step until @roomless.empty?
        @stats = {}.compare_by_identity
        @old_shared = @shared
        @shared = []
        @shared_now = {} # old number => [new number, counts]
        @tables = []
        @table_parts = []
        @sliders = {}
        @toggles = {}
        @osc = {}
        @midi = {}
        @sends = []
        @beats = false
        nodes, depth, work, = visit(scene)
        within_limits(nodes, depth, work)
        raise Messages.error(ArgumentError, :too_many_sliders, count: @sliders.size) if @sliders.size > MAX_SLIDERS
        raise Messages.error(ArgumentError, :too_many_toggles, count: @toggles.size) if @toggles.size > MAX_TOGGLES
        raise Messages.error(ArgumentError, :too_many_osc, count: @osc.size) if @osc.size > MAX_OSC
        raise Messages.error(ArgumentError, :too_many_midi, count: @midi.size) if @midi.size > MAX_MIDI
        if @table_parts.sum(&:made) > MAX_ALL_FRAMES
          share = Canvas.share(@table_parts)
          @replan = @share ? [share, @share * 0.999].min : share
        end
        scene
      end

      private

      # Canvas.num, here again: it is asked for every number of every node.
      def num(number)
        rounded = number.to_f.round(3)
        return 0 if rounded.zero?

        whole = rounded.to_i
        whole == rounded ? whole : rounded
      end

      # The node of +part+ in the current context: built once, then the
      # same node again (with its counts). A node with a hole in it is not
      # kept: a hole is the child of whichever frames node draws it.
      def build(part)
        memo = (@memory.memo[@context] ||= {}.compare_by_identity)
        found = memo[part] || (@before && (memo[part] = @before.memo[@context]&.[](part)))
        if found
          @nodes = found[1]
          @depth = found[2]
          @work = found[3]
          @reacts_made += 1 if found[4]
          return found[0]
        end
        made = @holes_made
        reacts = @reacts_made
        node = Drawing.draw(part, self)
        memo[part] = [node, @nodes, @depth, @work, @reacts_made != reacts].freeze if @holes_made == made
        node
      end

      # Build a frame loosely, to be read (Reader): with the shapes, looks,
      # gradients, colours and shared parts themselves in its nodes, not
      # their numbers, so that the tables get only what the items write.
      # What is remembered of it is let go after the next one.
      def loosely
        @before = @loose_memory || Memory.blank
        @memory = @loose_memory = Memory.blank
        @loose = true
        yield
      ensure
        @memory = @lasting
        @before = nil
        @loose = false
      end

      # Within a loose frame, build what is written as it is (the child of
      # a frames node, a shared part in which something reacts).
      def lastingly
        return yield unless @loose

        saved = [@memory, @before, @context]
        @context = lasting_context
        @memory = @lasting
        @before = nil
        @loose = false
        begin
          yield
        ensure
          @memory, @before, @context = saved
          @loose = true
        end
      end

      # The look around, as the whole reel knows it.
      def lasting_context = @loose ? (@lasting.contexts[@context] ||= @context) : @context

      # +node+, one node over what is under it (+nodes+ of them, +depth+
      # deep, drawing +work+), within the limits.
      def grown(node, nodes, depth, work)
        @nodes = nodes + 1
        @depth = depth + 1
        @work = work
        raise Messages.error(ArgumentError, :canvas_too_many) if @nodes > MAX_NODES
        raise Messages.error(ArgumentError, :canvas_too_deep) if @depth > MAX_DEPTH
        raise Messages.error(ArgumentError, :canvas_too_much) if @work > MAX_WORK

        node
      end

      def draw(shape)
        look = look_number(@context)
        return nothing unless look

        number = @loose ? shape : shape_number(shape)
        @nodes = 1
        @depth = 1
        @work = @loose ? work_of(shape) : @shape_work[number]
        raise Messages.error(ArgumentError, :canvas_too_much) if @work > MAX_WORK

        ["draw", number, look]
      end

      def shape_number(shape)
        @shape_index[shape] ||= begin
          @shape_work << work_of(shape)
          (@shapes << shape.freeze).size - 1
        end
      end

      # What drawing +shape+ takes, every time it is drawn: the numbers of
      # its path, or the characters of its words (as a browser counts them).
      def work_of(shape)
        case shape[0]
        when "path" then shape[1].size
        when "text" then Canvas.length(shape[1])
        else 0
        end
      end

      # Parts drawn in a style (Drawing.style): in its colours, then as one
      # layer for see-through, effects and blend (a "look" node), in the
      # order of Asobi::Drawing: the parts (or the sheet), opacity, each
      # effect, blend. Parts no one can see are not built at all. +one+: a
      # group of one picture (see apart?).
      def painted(style, parts, one: false)
        alpha = style[:opacity] && num(style[:opacity])
        return nothing if alpha && !alpha.positive?

        outer = @context
        sheet = style[:sheet]
        @context = sheet ? solid_context(style) : context_with(outer, style)
        inside =
          begin
            if style[:tiles] then many(parts, tiles: true)
            elsif parts.size == 1 && !Many.plain?(parts[0]) then build(parts[0])
            else many(parts)
            end
          ensure
            @context = outer
          end
        return nothing unless inside

        inside = grown(["group", [inside]], @nodes, @depth, @work) if one && apart?(inside)

        nodes = @nodes
        depth = @depth
        work = @work
        look = {}
        look["alpha"] = alpha if alpha && alpha < 1
        regions = []
        if sheet
          box = sheet[:box]
          box = box.grow([box.width, box.height].max * 0.01 + 0.5)
          look["sheet"] = [gradient_number(style[sheet[:paint]]), *area(box)]
          regions << box
        end
        if (list = style[:effects]) && !list.empty?
          effects = []
          list.each do |effect|
            entry = effect_entry(effect)
            return nothing unless entry

            if effect[:effect] == "clip"
              nodes += @nodes
              depth = @depth if @depth > depth
              work += @work
            end
            effects << entry
            regions << region(effect)
          end
          look["effects"] = effects
        end
        look["blend"] = style[:blend] if style[:blend]
        @nodes = nodes
        @depth = depth
        @work = work
        return inside if look.empty?

        if look.size == 1 && look.key?("alpha") && (faded = fade(inside, look["alpha"]))
          return faded
        end

        look["region"] = area(Box.union(regions)) unless regions.empty?
        grown(["look", look, inside], nodes, depth, work)
      end

      # Is a group with only +node+ in it to stay a group? Whatever fades it
      # tells the two apart: a picture is faded before its glow and its
      # shadow, and keeps its blend; a group is faded finished, with the
      # blend inside (Drawing, "Style"). Of frames still to make it is not
      # known yet, so they stay in a group; visit asks again.
      def apart?(node)
        case node[0]
        when "move" then apart?(node[3])
        when "place", "word", "react", "later" then apart?(node[2])
        when "use"
          part = node[1]
          return apart?(part[0]) if part.is_a?(Array) # built loosely (shared)

          @old_shared ? true : apart?(@shared[part]) # (while they get new numbers: it may be)
        when "frames"
          part = node[1].is_a?(Integer) ? @table_parts[node[1]] : node[1]
          return true unless part.done

          each_item(part) { |_, _, item| return true if apart?(item) }
          false
        when "look"
          look = node[1]
          return apart?(node[2]) if look.keys == ["alpha"]

          look.key?("blend") || (look["effects"] || []).any? { |kind,| kind == "glow" || kind == "shadow" }
        else false
        end
      end

      # The nodes of several parts: a group (a plain group inside is laid
      # into it, and one part is itself), or with +tiles+ the slices of a
      # kaleidoscope, added up. The pictures of plain groups are met here one
      # by one, however deep they are nested (Many.each_layer).
      def many(parts, tiles: false)
        list = []
        nodes = 0
        depth = 0
        work = 0
        Many.each_layer(parts) do |part|
          node = build(part)
          next unless node

          if !tiles && node[0] == "group"
            list.concat(node[1])
            nodes += @nodes - 1
            depth = @depth - 1 if @depth - 1 > depth
          else
            list << node
            nodes += @nodes
            depth = @depth if @depth > depth
          end
          work += @work
          raise Messages.error(ArgumentError, :canvas_too_many) if nodes > MAX_NODES
          raise Messages.error(ArgumentError, :canvas_too_much) if work > MAX_WORK
        end
        return nothing if list.empty?

        if list.size == 1
          @nodes = nodes
          @depth = depth
          @work = work
          return list[0]
        end
        grown([tiles ? "tiles" : "group", list], nodes, depth, work)
      end

      # One effect from the drawing as the reel writes it, or nil when it
      # leaves nothing to see (a clip whose window shows nothing). A clip
      # leaves the counts of its window in @nodes, @depth and @work.
      #
      # Each blur is written as its standard deviation (what CSS blur() and
      # SVG stdDeviation take), worked out as SVG does: a glow of size 4 is
      # the picture blurred by 2, twice over it, then the sharp picture on
      # top; a shadow of blur 3 is the picture's shape blurred by 1.5, moved,
      # in its colour (the shadow's opacity in its alpha), under the picture.
      def effect_entry(effect)
        case effect[:effect]
        when "glow"
          sigma = num(effect[:size] / 2.0)
          effect[:color] ? ["glow", sigma, color_number(rgba(effect[:color]) || BLACK)] : ["glow", sigma]
        when "blur" then ["blur", num(effect[:amount])]
        when "shadow"
          r, g, b, a = rgba(effect[:color]) || BLACK
          ["shadow", num(effect[:right]), num(effect[:down]), num(effect[:blur] / 2.0),
           color_number([r, g, b, num(a * effect[:opacity])].freeze)]
        when "clip"
          window = window_node(effect[:window])
          window && [effect[:tile] ? "tile" : "clip", window]
        end
      end

      # A window is a picture of its own: drawn in the default look, and
      # only where it covers counts.
      def window_node(window)
        outer = @context
        @context = DEFAULT
        build(window)
      ensure
        @context = outer
      end

      # Where an effect may paint, as SVG cuts it (its filter or mask region).
      def region(effect)
        if effect[:effect] == "clip"
          b = effect[:window_box]
          b.grow([b.width, b.height].max * 0.05 + 1)
        else
          b = effect[:area]
          b.grow([b.width, b.height].max * 0.05 + 2)
        end
      end

      def area(box) = [num(box.x0), num(box.y0), num([box.width, 0.001].max), num([box.height, 0.001].max)]

      # A part's room as the reel writes it: [x, y, width, height], rounded
      # like SVG, width and height 0 or more; [0, 0, 0, 0] when it draws
      # nothing. With all that its letters may reach (Box#whole): what is
      # see-through is drawn on a layer cut to it, and a click looks there.
      def room_of(box)
        return [0, 0, 0, 0] unless box

        box = box.whole
        [num(box.x0), num(box.y0), num([box.width, 0.0].max), num([box.height, 0.0].max)]
      end

      # A shape seen through a fade, as one shape: a draw in one plain
      # colour, filled or lined (not both, and not words), faded, is that
      # shape in the colour with the fade in its alpha, pixel for pixel.
      # nil when that does not hold (or for a photo, which the browser
      # paints once for each colour).
      def fade(node, alpha)
        case node[0]
        when "draw"
          look = @loose ? node[2] : @looks[node[2]]
          key = look.size == 1 ? "fill" : "stroke"
          return nil unless look.key?(key) && (look.size == 1 || look.size == 2 && look.key?("width"))
          return nil if %w[text image].include?((@loose ? node[1] : @shapes[node[1]])[0])

          r, g, b, a = @loose ? look[key] : @colors[look[key]]
          ["draw", node[1], look_entry(look.merge(key => color_number([r, g, b, num(a * alpha)].freeze)))]
        when "move" then (inside = fade(node[3], alpha)) && ["move", node[1], node[2], inside]
        when "place" then (inside = fade(node[2], alpha)) && ["place", node[1], inside]
        end
      end

      # --- clock parts: their fields ----------------------------------------------

      # A word's fields: its name, every, delay (when there is one), peak
      # (under a value react), its ease (only one that is not the word's
      # own way: Asobi::Ease.check) and its own numbers (WORD_PARAMS), none
      # of them rounded; shift_color's colours are numbers in the colour
      # table, more the third colour on (only when there are). A pulse's
      # height is there only when it differs from to (Motion#pulse).
      def word_fields(node)
        is = node.is.to_s
        names = WORD_PARAMS.fetch(is) { raise ArgumentError, "asobi has no motion word #{node.is.inspect} for a canvas" }
        every = node.every.to_f
        fields = { "is" => is, "every" => every_of(node) }
        delay = Canvas.delay(node.delay, every)
        fields["delay"] = timed(node, delay) if delay.positive?
        peak = node.peak&.to_f
        fields["peak"] = peak < every ? timed(node, peak) : beats_of(node) || Canvas.exact(every) if peak&.positive?
        params = node.params || {}
        fields["ease"] = params[:ease].to_s if params[:ease]
        names.each do |name|
          value = params[name]
          next if value.nil?

          case name
          when :clockwise then fields["clockwise"] = false if value == false
          when :from, :to
            fields[name.to_s] = is == "shift_color" ? color_number(rgba(value) || BLACK) : Canvas.exact(value)
          when :more then fields["more"] = value.map { color_number(rgba(_1) || BLACK) } unless value.empty?
          else fields[name.to_s] = Canvas.exact(value)
          end
        end
        fields
      end

      # How long the loop of a word or of frames is: seconds, or
      # { "beats" => 8 } of the reel's tempo (DESIGN.md section 19).
      def every_of(node) = (beats = beats_of(node)) ? { "beats" => beats } : Canvas.exact(node.every)

      # The beats as they were written, or when the sketch changed its tempo
      # after that, those that last as long at the reel's. nil: in seconds.
      def beats_of(node)
        return unless (beats = node.beats)

        beats.bpm == @bpm ? Canvas.exact(beats.count) : Canvas.beats(node.every, @bpm)
      end

      # +seconds+ in the loop of +node+ (its delay, its peak), in the unit
      # that is in.
      def timed(node, seconds) = node.beats && !seconds.zero? ? Canvas.beats(seconds, @bpm) : Canvas.exact(seconds)

      # A react's fields (Canvas.react_fields).
      def react_fields(fields) = Canvas.react_fields(fields)

      # --- clock parts: the frames table -------------------------------------------

      # The Part for a frames node: one for each key (Clock::Frames#key, or
      # the node itself), look and hollowness.
      def part_for(node, context, hollow)
        by_context = (@parts[node.key || node] ||= {}.compare_by_identity)
        pair = (by_context[context] ||= [nil, nil])
        pair[hollow ? 1 : 0] ||= Part.new(node:, context:, hollow:, natural: natural(node), resting: node.value && @resting)
      end

      # The part of its own for a frames node whose part is split (see
      # made): its holes draw the node's child themselves, each in its look.
      # So the child goes into frames, which never hold a guessed room.
      def inline_part(node, context)
        raise Clock::Guessed if @guesses && Clock.guessed?(node.child, @guesses)

        by_context = (@inline_parts[node] ||= {}.compare_by_identity)
        by_context[context] ||= Part.new(node:, context:, hollow: false, inline: node.child, natural: natural(node))
      end

      # The frames of a frames part at the build's rate: every * fps of
      # them (at most MAX_FRAMES, at least 1); when a value turns it, those
      # it has (61, from 0 to 1 both ends in: 60 steps; more for a part that
      # turns far with it: ValuePart::Step#places), with fewer steps at a
      # lower rate.
      def natural(node)
        return [(node.count - 1) * @fps / FPS, 1].max + 1 if node.value

        (node.every.to_f * @fps).round.clamp(1, MAX_FRAMES)
      end

      # Some frames of +part+, which follows a value: is it straight? Then the
      # first and the last say it all, and it has no others. (Before the
      # plan, which counts the frames of all parts. One whose holes are not
      # all in one look will be split: see made.)
      def look_along(part)
        @line ||= Straight.new(part.natural)
        part.reader ||= reader
        part.contexts ||= []
        film = part.node.frame
        left = AT_ONCE
        while left.positive? && (i = @line.next)
          Memo.turn
          pictures, = film.loose(i, part.natural)
          within_frame(part.context, part.hollow, part.contexts, part.inline) do
            loosely { left -= @line.look(*part.reader.read(pictures, film, false, *part.context)) }
          end
        end
        return if @line.next

        part.natural = 2 if @line.straight? && (part.inline || part.contexts.size < 2)
        part.reader = @line = @loose_memory = nil
        @unlooked.shift
      end

      # The frames +part+ gets: its natural frames, cut to the build's share.
      def planned(part) = @share ? [(part.natural * @share).floor, part.least].max : part.natural

      # Before the first frames part is made: the share every part gets,
      # when the parts the scene uses (+first+, just taken from the queue,
      # and the rest) would have more than MAX_ALL_FRAMES, and the frames
      # the estimate counts.
      def plan(first)
        @planned = true
        parts = [first, *@queue]
        share = Canvas.share(parts)
        @share = share if share && (@share.nil? || share < @share)
        parts.each do |part|
          (@foreseen[key_of(part)] ||= Foreseen.new(0, 0, 0, 0)).left += planned(part) if counted?(part)
        end
      end

      # What the frames still to make add to the estimates: as many as the
      # ones measured did (their length, or their numbers).
      def foreseen
        @foreseen.each_value.sum do |seen|
          seen.measured < ESTIMATE_AFTER ? 0 : yield(seen).fdiv(seen.measured) * seen.left
        end
      end

      # Does the estimate count +part+'s frames? Those of a part the scene
      # points to whose frames node has no child: no hole in its frames, so
      # they are measured (see measure).
      def counted?(part) = part.top && part.node.child.nil?

      def start(part)
        part.count = planned(part)
        part.made = 0
        part.contexts = []
        if @whole then part.frames = []
        else
          part.reader = reader
          part.follower = Follower.new
        end
        @making = part
        @keeping = (key = key_of(part)) && @queue.any? { key_of(_1).equal?(key) } ? key : nil
      end

      def reader = Reader.new(@framed, nodes: method(:nodes_in), words: ->(art) { Drawing.text(art, Words.new(self)) })

      # Make the next frame of the part being made.
      def make_frame
        part = @making
        i = part.made
        part.made += 1
        seen = counted?(part) && @foreseen[key_of(part)]
        seen.left -= 1 if seen
        holes = @holes_made
        Memo.turn
        within_frame(part.context, part.hollow, part.contexts, part.inline) do
          if @whole
            part.frames << (list = nodes_of(picture_of(part, i)))
            measure(list, seen) if part.top && @holes_made == holes && !@first_only
          else loosely { follow(part, i, seen) }
          end
        end
        return if part.made < (@first_only ? 1 : part.count)

        @making = nil
        made(part)
      end

      # A picture as a frame: the list of its nodes (a group of one, which
      # is there because it matters, is one: apart?).
      def nodes_of(picture)
        node = build(picture)
        return [] unless node

        node[0] == "group" && node[1].size > 1 ? node[1] : [node]
      end

      # The nodes of +art+ in a look, and how many nodes they are and how much
      # they draw: for a Reader.
      def nodes_in(art, fill, stroke, width)
        outer = @context
        @context = context_with(outer, { fill:, stroke:, stroke_width: width })
        list = nodes_of(art)
        [list, list.size > 1 ? @nodes - 1 : @nodes, @work]
      ensure
        @context = outer
      end

      # Frame +i+ of items: which of its pictures were there before, and how
      # much it makes the reel longer (of a part the estimates count). A Film
      # gives its pictures as they come, and has their box told.
      def follow(part, i, seen)
        film = part.node.frame
        if @keeping || @pictures.key?(key_of(part)) || film.is_a?(Proc)
          bones, row = part.reader.read([picture_of(part, i)], nil, false, *part.context)
        else
          pictures, k = film.loose(place_of(part, i), part.count)
          bones, row = part.reader.read(pictures, film, !k.nil?, *part.context)
          film.tell(k, part.reader.box) if k
        end
        part.follower.add(bones, row)
        frames, length, grown, numbers = part.follower.news if seen
        return unless frames

        @written += length
        @moved += numbers
        seen.measured += frames
        seen.length += grown
        seen.numbers += numbers
      end

      # The table a part's frames are: its Clock::Frames' key (frames parts
      # with one key have the same frames), or the node itself.
      def key_of(part) = part.node.key || part.node

      # Frame +i+ of +part+'s pictures. Clock.of makes a frame each time it
      # is asked (it keeps none made after it answered), so each is asked
      # for once: kept while a part still to make has the same key (the
      # table in another look, or drawing nothing in its holes), let go
      # when no such part is left (see made). A part split by its holes'
      # looks asks again for its parts of their own.
      def picture_of(part, i)
        i = place_of(part, i)
        key = key_of(part)
        at = [i, part.count]
        kept = @pictures[key]
        return kept[at] if kept&.key?(at)

        picture = part.node.frame.call(i, part.count)
        (@pictures[key] ||= {})[at] = picture if @keeping.equal?(key)
        picture
      end

      # Which frame is number +i+: a preview shows where the value starts.
      def place_of(part, i) = part.resting ? (part.resting * (part.count - 1)).round : i

      # A frame with no hole and no frames node in it, of a part the scene
      # points to, is in the reel as it is now, whatever happens to the
      # part (split or hollow, its frames without holes stay the same):
      # only its uses may get numbers of fewer digits. Its length counts
      # toward the floor, and toward what +seen+ (its picture's Foreseen,
      # or false) knows.
      def measure(list, seen)
        json = Reel.json(list)
        return if json.include?(%(["frames",))

        uses = json.scan(%(["use",)).size
        length = json.length - (uses * (@shared.size.to_s.length - 1))
        @floor += length
        return unless seen

        seen.measured += 1
        seen.length += length
      end

      # Draw in +context+, holes drawing nothing when +hollow+ (or +inline+
      # when it is given), their looks kept in +contexts+ (nil: no hole may
      # be met).
      def within_frame(context, hollow, contexts, inline = nil)
        saved = [@context, @hollow, @hole_contexts, @inline]
        @context = context
        @hollow = hollow
        @hole_contexts = contexts
        @inline = inline
        yield
      ensure
        @context, @hollow, @hole_contexts, @inline = saved
      end

      # The frames of a part are made. The holes of a part share one child,
      # drawn in one look; when they are in different looks (a block that
      # colours the picture it is given one way in some frames and another
      # way in others), the part is split: each of its frames nodes gets a
      # part of its own whose holes draw the child themselves.
      def made(part)
        contexts = part.contexts
        part.split = !part.hollow && !part.inline && contexts.size > 1
        part.holes = !part.hollow && !part.inline && !part.split && !contexts.empty?
        return done(part) if @whole || part.split

        start_writing(part)
      end

      # A piece of the items of the part whose frames are made.
      def write_items
        part = @writing.part
        letters = @letters
        items = write_some
        @written += @letters - letters if counted?(part)
        return unless items

        @written -= part.follower.letters if counted?(part) # (what it was thought its tracks would take)
        part.frames = { "n" => part.count, "items" => items }
        part.frames["between"] = true if part.between?
        done(part)
      end

      # A part is done: look through what is in its frames, and give the
      # frames nodes that wait for it their child.
      def done(part)
        part.done = true
        part.reader = part.follower = @loose_memory = nil
        case part.frames
        when Array then part.frames.reverse_each { |list| list.reverse_each { @walk << _1 } } unless part.split
        when Hash then in_time(part).reverse_each { |item| @walk << item[2] }
        end
        waiting = part.waiting || []
        part.waiting = nil
        waiting.each { fix(_1) }
        key = key_of(part)
        @pictures.delete(key) unless @queue.any? { key_of(_1).equal?(key) }
      end

      # Look through what is new for frames parts, the first met first.
      def walk
        until @walk.empty?
          node = @walk.pop
          next if @seen[node]

          @seen[node] = true
          case node[0]
          when "move" then @walk << node[3]
          when "place", "word", "react", "later" then @walk << node[2]
          when "look"
            node[1]["effects"]&.reverse_each { |effect| @walk << effect[1] if effect[0] == "clip" || effect[0] == "tile" }
            @walk << node[2]
          when "group", "tiles" then node[1].reverse_each { @walk << _1 }
          when "use" then @walk << @shared[node[1]]
          when "frames" then node[1].done ? fix(node) : wait_for(node, node[1])
          end
        end
      end

      # +node+ waits for +part+, which is made in its turn.
      def wait_for(node, part)
        (part.waiting ||= []) << node
        return if part.queued

        part.queued = true
        @queue << part
        @unlooked << part if part.between? && !@whole
      end

      # A frames node whose part is made: with the child its holes draw, in
      # the look they are drawn in; without one when no hole draws it (and
      # pointing to the hollow part when the child draws nothing there).
      def fix(node)
        part = node[1]
        framed = @framed[node]
        if part.split
          node.pop while node.size > 5
          part = node[1] = inline_part(framed.clock, framed.context)
          return wait_for(node, part) unless part.done
        end
        return if part.hollow
        unless part.holes
          node.pop while node.size > 5
          return
        end

        context = part.contexts.first
        child = node[5]
        child = within_frame(context, false, nil) { build(framed.clock.child) } unless context.equal?(framed.context)
        if child
          node[5] = child
          @walk << child
        else
          node.pop while node.size > 5
          part = node[1] = part_for(framed.clock, framed.context, true)
          wait_for(node, part) unless part.done
        end
      end

      # --- clock parts: counting at the end ----------------------------------------

      # [nodes, depth, work, holes, hole depth] of a node, as check.js
      # counts them: a use as 1 + its part, a frames node as 1 + its biggest
      # frame (each hole drawing the child). Numbers the shared parts and
      # the frames parts as they are met (after what they use), and gives
      # each use and frames node its number.
      def visit(node)
        found = @stats[node]
        return found if found

        @stats[node] =
          case node[0]
          when "draw" then [1, 1, @shape_work[node[1]], 0, 0]
          when "move" then under(visit(node[3]))
          when "word"
            @beats = true if node[1]["every"].is_a?(Hash)
            under(visit(node[2]))
          when "place", "later" then under(visit(node[2]))
          when "react"
            listens(node) if node[1].key?("band")
            uses(node[1])
            under(visit(node[2]))
          when "group" then alone(node) || together(node[1])
          when "tiles" then together(node[1])
          when "look"
            windows = node[1]["effects"]&.filter_map { |effect| effect[1] if effect[0] == "clip" || effect[0] == "tile" }
            together([node[2], *windows])
          when "use" then use_stats(node)
          when "frames" then frames_stats(node)
          when "hole" then [1, 1, 0, 1, 1]
          else raise ArgumentError, "asobi wrote a canvas node it does not know: #{node[0].inspect}"
          end
      end

      # A group of one that need not be a group (apart?) becomes the node in
      # it, and is counted so.
      def alone(node)
        inside, more = node[1]
        return if inside.nil? || more || apart?(inside)

        counts = visit(inside)
        node.replace(inside)
        counts
      end

      # A react on a band of the sound: the reel listens to that many bands
      # at least (values.bands), or to as many as its value says. One
      # picture listens in one number of bands: a value that says another
      # is :bands_differ.
      def listens(node)
        band = node[1]["band"]
        said = @declared[node]
        if said
          raise Messages.error(ArgumentError, :bands_differ, a: @declared_bands, b: said) if @declared_bands && @declared_bands != said

          @declared_bands = said
        end
        bands = [@bands, band.is_a?(Integer) ? band + 1 : 0, said || 0].max
        unless band.is_a?(Integer) && band >= 0 && bands <= MAX_BANDS
          raise ArgumentError, "asobi listens to at most #{MAX_BANDS} bands of a sound (band #{band.inspect} of #{bands})"
        end

        @banded = true
        @bands = bands
      end

      # A react on a slider, a switch of a key or a pad (a motion's, or a
      # value's: by(when_pressed("1", toggle: true))), OSC (a value, or turn
      # "osc") or MIDI (a value, or turn "midi"): the reel declares its name,
      # key or address, once, where the picture first has it. A click's switch
      # has no key to declare, nor a value of a key that is no switch.
      def uses(fields)
        slider = fields["slider"]
        @sliders[slider] = true if slider
        midi = fields["midi"]
        @midi[midi] = true if midi
        switch = fields["key"] || midi
        @toggles[switch] = true if fields["toggle"] && switch
        address = fields["osc"]
        @osc[address] = true if address
        numbered(fields) if fields["send"]
      end

      # A react's message gets its number: its place in the reel's sends.
      # (By eql?: 1 and 1.0 are two messages.)
      def numbered(fields)
        sending = fields["send"].sending
        fields["send"] = @sends.index { _1.eql?(sending) } || @sends.push(sending).size - 1
      end

      def under(counts)
        nodes, depth, work, holes, hole_depth = counts
        [nodes + 1, depth + 1, work, holes, hole_depth.positive? ? hole_depth + 1 : 0]
      end

      # A node over +items+ (a group's, or a look's child and windows).
      def together(items)
        nodes = 1
        depth = work = holes = hole_depth = 0
        items.each do |item|
          n, d, w, h, hd = visit(item)
          nodes += n
          depth = d if d > depth
          work += w
          holes += h
          hole_depth = hd if hd > hole_depth
        end
        [nodes, depth + 1, work, holes, hole_depth.positive? ? hole_depth + 1 : 0]
      end

      def use_stats(node)
        number, counts = (@shared_now[node[1]] ||= begin
          root = @old_shared[node[1]]
          counts = visit(root)
          raise ArgumentError, "asobi put a hole in a shared part (a bug in asobi)" if counts[3].positive?

          within_limits(*counts.first(3))
          @shared << root
          [@shared.size - 1, counts]
        end)
        node[1] = number
        [counts[0] + 1, counts[1] + 1, counts[2], 0, 0]
      end

      def frames_stats(node)
        @beats = true if node[2].is_a?(Hash)
        part = node[1]
        frames, deepest, hole_depth = table_of(part)
        node.pop while node.size > 5 && hole_depth.zero? # no hole is left to draw the child
        child = node.size > 5 ? visit(node[5]) : nil
        raise ArgumentError, "asobi put a hole in a frames node's child (a bug in asobi)" if child && child[3].positive?
        raise ArgumentError, "asobi left a frames node without its child (a bug in asobi)" if !child && hole_depth.positive?

        node[1] = part.index
        nodes = 0
        work = 0
        frames.each do |n, w, h|
          if child
            n += h * child[0]
            w += h * child[2]
          end
          nodes = n if n > nodes
          work = w if w > work
        end
        depth = child ? [deepest, hole_depth + child[1]].max : deepest
        [nodes + 1, depth + 1, work, 0, 0]
      end

      # [[nodes, work, holes] of each frame, the deepest frame, the deepest
      # hole] of a part, each frame within the limits by itself. The part
      # gets its number in the table here, after the parts it uses.
      def table_of(part)
        return part.stats if part.stats

        frames = Array.new(part.made + 1) { [0, 0, 0] } # what each has more than the one before
        deepest = hole_depth = 0
        each_item(part) do |from, to, item|
          nodes, depth, work, holes, deep = visit(item)
          at = frames[from]
          at[0] += nodes
          at[1] += work
          at[2] += holes
          at = frames[to + 1]
          at[0] -= nodes
          at[1] -= work
          at[2] -= holes
          deepest = depth if depth > deepest
          hole_depth = deep if deep > hole_depth
        end
        frames.pop
        frames.each_cons(2) { |before, now| 3.times { now[_1] += before[_1] } }
        frames.each { |nodes, work, _| within_limits(nodes, deepest, work) }
        part.index = @tables.size
        @tables << part.frames
        @table_parts << part
        part.stats = [frames, deepest, hole_depth]
      end

      # Every node of a part's frames, with the first and the last frame it is in.
      def each_item(part, &block)
        return in_time(part).each(&block) if part.frames.is_a?(Hash)

        part.frames.each_with_index { |list, i| list.each { |node| yield i, i, node } }
      end

      # The items of a part as its frames have them: those of the first frame,
      # then what is new in the second... (so what the reel declares is in the
      # order the picture first has it, however its frames are written).
      def in_time(part)
        items = part.frames["items"]
        items.sort_by.with_index { |item, i| (item[0] * items.size) + i }
      end

      def within_limits(nodes, depth, work)
        return if nodes <= MAX_NODES && depth <= MAX_DEPTH && work <= MAX_WORK

        @over = true
        raise Messages.error(ArgumentError, :canvas_too_many) if nodes > MAX_NODES
        raise Messages.error(ArgumentError, :canvas_too_deep) if depth > MAX_DEPTH

        raise Messages.error(ArgumentError, :canvas_too_much)
      end

      # --- looks and tables --------------------------------------------------------

      def context_with(outer, style)
        fill = style.fetch(:fill, outer[0])
        stroke = style.fetch(:stroke, outer[1])
        width = style.fetch(:stroke_width, outer[2])
        return outer if fill.equal?(outer[0]) && stroke.equal?(outer[1]) && width.equal?(outer[2])

        context([fill, stroke, width])
      end

      # Inside a sheet only where the shapes are counts (Drawing, :sheet):
      # the group's own look, a gradient as black, over the defaults.
      def solid_context(style)
        solid = ->(paint) { paint.is_a?(Hash) ? "black" : paint }
        context([style.key?(:fill) ? solid.call(style[:fill]) : DEFAULT[0],
                 style.key?(:stroke) ? solid.call(style[:stroke]) : DEFAULT[1],
                 style.fetch(:stroke_width, DEFAULT[2])])
      end

      # One object for each different context, so the notes on it are shared.
      def context(key) = @memory.contexts[key] ||= @before&.contexts&.[](key) || key.freeze

      # The number of the look a context gives a shape, or false when it
      # draws nothing (no fill, no line). A line is drawn only when it is
      # wider than 0.
      def look_number(context)
        found = @memory.looks[context]
        found = @memory.looks[context] = @before.looks[context] if found.nil? && @before
        return found unless found.nil?

        fill, stroke, width = context
        look = {}
        fill == Style::OWN ? look["own"] = true : paint(look, "fill", fill)
        width = num(width)
        if width.positive?
          before = look.size
          paint(look, "stroke", stroke)
          look["width"] = width if look.size > before
        end
        @memory.looks[context] = look.empty? ? false : look_entry(look)
      end

      def look_entry(look) = @loose ? look.freeze : @look_index[look] ||= (@looks << look.freeze).size - 1

      # A fill or a line: a colour, a gradient, the colour of the nearest
      # shift_color word around it (Clock::SHIFT: fill_shift, stroke_shift),
      # or nothing (none, or a colour that cannot be seen).
      def paint(look, name, value)
        if value.is_a?(Hash)
          look["#{name}_gradient"] = gradient_number(value)
        elsif value == Clock::SHIFT
          look["#{name}_shift"] = true
        elsif (number = visible_color(value))
          look[name] = number
        end
      end

      def visible_color(css)
        @memory.colors.fetch(css) do
          @memory.colors[css] =
            if @before&.colors&.key?(css) then @before.colors[css]
            else
              found = rgba(css)
              found && found[3].positive? ? color_number(found) : nil
            end
        end
      end

      def color_number(rgba) = @loose ? rgba : @color_index[rgba] ||= (@colors << rgba).size - 1

      # A gradient from the drawing: ["linear", x1, y1, x2, y2, colours] or
      # ["radial", cx, cy, r, colours], the colours evenly spaced. A colour
      # that does not mix (none) is black, as SVG draws it.
      def gradient_number(g)
        colors = g[:colors].map { color_number(rgba(_1) || BLACK) }.freeze
        entry =
          if g[:gradient] == "radial"
            ["radial", num(g[:cx]), num(g[:cy]), num(g[:r]), colors]
          else
            ["linear", num(g[:x1]), num(g[:y1]), num(g[:x2]), num(g[:y2]), colors]
          end
        gradient_entry(entry)
      end

      def gradient_entry(entry) = @loose ? entry.freeze : @gradient_index[entry] ||= (@gradients << entry.freeze).size - 1

      def font_number(font)
        @font_of.fetch(font) do
          names = Canvas.font(font)
          @font_of[font] = (@font_index[names] ||= (@fonts << names).size - 1)
        end
      end

      # The number of a photo in the reel. One too many, or too big with the
      # others, is a teaching error at once, not after all the frames.
      def image_number(file)
        @images.index(file) || begin
          ImageFile.check_together(@images + [file])
          @images.push(file).size - 1
        end
      end

      def rgba(css) = Canvas.rgba(css)
    end
  end

  Messages.add(:canvas_font,
               en: "A font can name only letters, digits, spaces, hyphens, underscores and dots, like " \
                   "text(\"hi\", font: \"Menlo, monospace\"). You gave %{got}. To use it as it is, draw with " \
                   "renderer: :svg.",
               ja: "書体の名前に使えるのは、文字・数字・空白・ハイフン・下線・点だけです（いまは %{got}）。" \
                   "そのまま使うなら renderer: :svg で描いてください。例：text(\"hi\", font: \"Menlo, monospace\")")
  Messages.add(:canvas_font_long,
               en: "A font name can be at most 100 characters long, like text(\"hi\", font: \"Menlo, monospace\"). " \
                   "You gave a name %{length} characters long. To use it as it is, draw with renderer: :svg.",
               ja: "書体の名前は 100 文字までです（いまは %{length} 文字）。" \
                   "そのまま使うなら renderer: :svg で描いてください。例：text(\"hi\", font: \"Menlo, monospace\")")
  Messages.add(:canvas_font_names,
               en: "A font can list at most 32 names, like text(\"hi\", font: \"Menlo, monospace\"). You gave %{count}. " \
                   "To use them all, draw with renderer: :svg.",
               ja: "1つの書体に並べられる名前は 32 個までです（いまは %{count} 個）。" \
                   "全部使うなら renderer: :svg で描いてください。例：text(\"hi\", font: \"Menlo, monospace\")")
  Messages.add(:canvas_text_long,
               en: "A text can be at most 10,000 characters long for the Canvas renderer, as a browser counts them " \
                   "(most emoji count as 2 or more), and this one is %{length}. Split it into shorter texts, or use the SVG " \
                   "renderer, like show flower, renderer: :svg",
               ja: "Canvas では1つの text に書けるのは 1 万文字までです（ブラウザの数え方で、絵文字の多くは2文字以上。" \
                   "いまは %{length} 文字）。短く分けるか、SVG で描いてください。例：show flower, renderer: :svg")
  Messages.add(:canvas_too_many,
               en: "This picture draws more than 200,000 shapes and groups in one frame (copies counted), too " \
                   "many for the Canvas renderer. Draw fewer, or use the SVG renderer, like show flower, renderer: :svg",
               ja: "この絵は1コマに描くもの（形とまとまり。写しも数える）が 20 万を超えていて、Canvas では描けません。" \
                   "減らすか、SVG で描いてください。例：show flower, renderer: :svg")
  Messages.add(:canvas_too_deep,
               en: "This picture has groups inside groups more than 1,000 deep, too deep for the Canvas renderer. " \
                   "Nest them less, or use the SVG renderer, like show flower, renderer: :svg",
               ja: "この絵はまとまりの入れ子が 1,000 段より深く、Canvas では描けません。" \
                   "入れ子を浅くするか、SVG で描いてください。例：show flower, renderer: :svg")
  Messages.add(:canvas_too_much,
               en: "This picture draws more than 20,000,000 path numbers and text characters in one frame (copies " \
                   "counted), too much for the Canvas renderer. Copy long lines and texts fewer times, or use the SVG " \
                   "renderer, like show flower, renderer: :svg",
               ja: "この絵は1コマに描く量（線の点の数値と文字の数。写しも数える）が 2000 万を超えていて、Canvas では描けません。" \
                   "長い線や文字の写しを減らすか、SVG で描いてください。例：show flower, renderer: :svg")
  Messages.add(:canvas_too_long,
               en: "This picture is %{length} characters long for the Canvas renderer, more than the 20,000,000 " \
                   "it can send. Use fewer or simpler shapes and words, or the SVG renderer, like show flower, renderer: :svg",
               ja: "この絵は Canvas で描くと %{length} 文字になり、送れる 2000 万文字を超えます。" \
                   "形や文字を減らすか、SVG で描いてください。例：show flower, renderer: :svg")
  Messages.add(:canvas_too_many_parts,
               en: "This picture has %{count} parts that each draw their own frames (animate, change_each), more than " \
                   "the 7,200 the Canvas renderer can play. Give the parts one motion together, like " \
                   "row.animate(2) { |r, t| ... } instead of one animate for each, or use the SVG renderer, like " \
                   "show flower, renderer: :svg",
               ja: "この絵には自分のコマを持つ部品（animate、change_each）が %{count} 個あり、Canvas で流せる 7,200 を超えます。" \
                   "部品ごとに animate を書く代わりに、まとめて1つの動きにするか（例：row.animate(2) { |r, t| ... }）、" \
                   "SVG で描いてください。例：show flower, renderer: :svg")
  Messages.add(:canvas_too_many_value_parts,
               en: "The pictures that follow a value come to %{count} frames here, more than the 7,200 the Canvas renderer can play. " \
                   "Write their colours and lines before the motion, like bar.outlined(:red, width: 1 + low * 3).pulse.one_by_one, " \
                   "or react to a key instead of a click, like when_pressed(\"a\")",
               ja: "値で変わる絵のコマが %{count} 枚になり、Canvas で流せる 7,200 を超えます。" \
                   "色や線は動きより先に書くか（例：bar.outlined(:red, width: 1 + low * 3).pulse.one_by_one）、" \
                   "クリックの代わりにキーで動かしてください。例：when_pressed(\"a\")")
  Messages.add(:canvas_too_many_frames,
               en: "This picture's motions inside motions make more than 7,200 frames for the Canvas renderer, even " \
                   "with fewer frames for each. Use fewer animate blocks inside each other, or the SVG renderer, like " \
                   "show flower, renderer: :svg",
               ja: "この絵は動きの中の動きが多く、コマを減らしても Canvas で流せる 7,200 コマを超えます。" \
                   "animate の入れ子を減らすか、SVG で描いてください。例：show flower, renderer: :svg")
end
