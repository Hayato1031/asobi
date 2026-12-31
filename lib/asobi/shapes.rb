# frozen_string_literal: true

module Asobi
  # The words that make shapes. Each answers a picture centred on the
  # origin; none of them draws anything. Every number may be left out, and
  # the first one may be given without its name:
  #
  #   circle                  radius 10
  #   circle(radius: 12)      or, once you know it,  circle(12)
  #
  # With require "asobi" they work everywhere, like puts. With
  # require "asobi/pure" write Asobi.circle(...).
  #
  # A number that is not a count may be a value (see Asobi::Value):
  # circle(10 + by(:music, :low) * 40). Shapes.size answers nil for one, and
  # the word makes a part of it.
  module Shapes
    def circle(radius_ = nil, radius: radius_ || 10)
      r = Shapes.size(radius, :circle, :radius, "circle(radius: 10)") or return Value.part(nil, :circle, radius)
      Circle.new(r)
    end

    def ellipse(width_ = nil, height_ = nil, width: width_ || 30, height: height_ || 20)
      w = Shapes.size(width, :ellipse, :width, "ellipse(width: 30, height: 20)")
      h = Shapes.size(height, :ellipse, :height, "ellipse(width: 30, height: 20)")
      w && h ? Ellipse.new(w / 2.0, h / 2.0) : Value.part(nil, :ellipse, width, height)
    end

    def rect(width_ = nil, height_ = nil, width: width_ || 30, height: height_ || 20)
      w = Shapes.size(width, :rect, :width, "rect(width: 30, height: 20)")
      h = Shapes.size(height, :rect, :height, "rect(width: 30, height: 20)")
      w && h ? Rect.new(w, h) : Value.part(nil, :rect, width, height)
    end

    def square(size_ = nil, size: size_ || 20)
      s = Shapes.size(size, :square, :size, "square(size: 20)") or return Value.part(nil, :square, size)
      Rect.new(s, s)
    end

    # Equilateral, pointing up; +size+ is the length of a side. Centred on
    # its bounding box, so it lines up with other shapes.
    def triangle(size_ = nil, size: size_ || 20)
      s = Shapes.size(size, :triangle, :size, "triangle(size: 20)") or return Value.part(nil, :triangle, size)
      h = s * Math.sqrt(3) / 2
      Path.through([[0.0, -h / 2], [s / 2.0, h / 2], [-s / 2.0, h / 2]], closed: true)
    end

    # +sides+ equal sides, one corner pointing straight up.
    def polygon(sides_ = nil, radius_ = nil, sides: sides_ || 6, radius: radius_ || 10)
      n = Check.whole(sides, word: :polygon, name: :sides, example: "polygon(sides: 6)", min: 3, max: Check::MOST_CORNERS)
      r = Shapes.size(radius, :polygon, :radius, "polygon(sides: 6, radius: 10)")
      return Value.part(nil, :polygon, n, radius) unless r

      Path.through(Array.new(n) { |i| Geometry.polar(r, i * 360.0 / n) }, closed: true)
    end

    def star(points_ = nil, radius_ = nil, points: points_ || 5, radius: radius_ || 10, inner: nil)
      n = Check.whole(points, word: :star, name: :points, example: "star(points: 5)", min: 2, max: Check::MOST_CORNERS)
      r = Shapes.size(radius, :star, :radius, "star(points: 5, radius: 10)")
      dent = Shapes.size(inner || r * 0.45, :star, :inner, "star(radius: 10, inner: 4)") if inner || r
      return Value.part(nil, :star, n, radius, inner:) unless r && dent

      corners = Array.new(n * 2) { |i| Geometry.polar(i.even? ? r : dent, i * 180.0 / n) }
      Path.through(corners, closed: true)
    end

    # A straight black line lying flat.
    def line(length_ = nil, length: length_ || 20)
      l = Shapes.size(length, :line, :length, "line(length: 20)") or return Value.part(nil, :line, length)
      Path.through([[-l / 2, 0.0], [l / 2, 0.0]]).outlined(:black, width: 1)
    end

    # Words. +weight+ is how thick the letters are: :normal, :bold or a number
    # from 1 to 1000 (400 and 700 are those two; a font without that weight
    # shows the nearest it has). +spacing+ is how much more room there is
    # between the letters, less when it is below 0.
    #   text("asobi", size: 64, weight: :bold, spacing: 12)
    # The two names, and what they are for, come from Kerrick Long's Rostrum
    # (text_weight.rb and text_spacing.rb, Copyright 2026 setdef, MIT-0):
    # github.com/motive-rb/Rostrum/blob/456df38563e2df7311b1d7098c9e396b10352a25/gems/asobi/lib/rostrum/asobi/asobi_ext/text_weight.rb
    # github.com/motive-rb/Rostrum/blob/456df38563e2df7311b1d7098c9e396b10352a25/gems/asobi/lib/rostrum/asobi/asobi_ext/text_spacing.rb
    def text(string = "asobi", size: 16, font: nil, weight: nil, spacing: nil)
      if (value = [string, *font].find { _1.is_a?(Value) })
        raise Messages.error(ArgumentError, :value_not_words, got: value.code, value: value.bare.code)
      end

      s = Shapes.size(size, :text, :size, "text(\"ruby\", size: 16)")
      w = Shapes.weight(weight)
      apart = Shapes.spacing(spacing)
      return Text.new(string.to_s, s, font, :center, w, apart) if s && !w.is_a?(Value) && !apart.is_a?(Value)

      # (what was not given is not said: that part is the one it always was)
      Value.part(nil, :text, string.to_s, size:, font:, **{ weight: w, spacing: apart }.compact)
    end

    # Joins the points in order, centred on the origin.
    #   path([0, 0], [40, -30], [80, 0])                 an open line
    #   path([0, 0], [40, -30], [80, 0], closed: true)   a filled shape
    #   path(..., smooth: true)                          a smooth curve
    def path(*points, closed: false, smooth: false)
      points = points.first if points.size == 1 && points.first.is_a?(Array) && points.first.first.is_a?(Array)
      points = [[0, 0], [40, -30], [80, 0]] if points.empty?
      given = points
      points = Shapes.points(given) or return Value.part(nil, :path, *given, closed:, smooth:)
      cx = (points.map(&:first).minmax.sum) / 2.0
      cy = (points.map(&:last).minmax.sum) / 2.0
      points = points.map { |x, y| [x - cx, y - cy] }
      shape = Path.through(points, closed:, smooth:)
      closed ? shape : shape.outlined(:black, width: 1)
    end

    # A piece of a circle, drawn as a line. Angles are in degrees: 0 is
    # straight up, and they grow clockwise, so 0 to 180 is the right half.
    # Centred on the middle of its circle, so arcs of one circle line up.
    #   arc                          the right half of a circle
    #   arc(30, from: 90, to: 360)   three quarters
    #   arc(from: 0, to: 360)        a whole circle (as a line)
    def arc(radius_ = nil, radius: radius_ || 20, from: 0, to: 180)
      return Value.part(nil, :arc, radius, from:, to:) if Value.any?(radius, from, to)

      r = Shapes.size(radius, :arc, :radius, "arc(radius: 20, from: 0, to: 180)")
      a = Check.number(from, word: :arc, name: :from, example: "arc(from: 0, to: 180)")
      b = Check.number(to, word: :arc, name: :to, example: "arc(from: 0, to: 180)")
      most = Check::MOST_DEGREES
      unless (b - a).abs <= most
        raise Messages.error(ArgumentError, :long_arc, turns: Check.commas(most / 360), degrees: Check.commas(most),
                                                       from: from.inspect, to: to.inspect)
      end

      Path.build do |pen|
        pen.move(*Geometry.polar(r, a))
        Shapes.arc_to(pen, 0.0, 0.0, r, a, b)
      end.outlined(:black, width: 1)
    end

    # A smooth line lying flat: +waves+ full ups and downs across +length+,
    # +height+ from the top of a crest to the bottom of a trough.
    def wave(length_ = nil, height_ = nil, waves_ = nil,
             length: length_ || 100, height: height_ || 10, waves: waves_ || 3)
      example = "wave(length: 100, height: 10, waves: 3)"
      raise Check.not_a_number(waves, :wave, :waves, example, :count) if waves.is_a?(Value) # (how many, though 2.5 is fine)
      return Value.part(nil, :wave, length, height, waves) if Value.any?(length, height)

      l = Shapes.size(length, :wave, :length, example)
      h = Shapes.size(height, :wave, :height, example)
      w = Check.number(waves, word: :wave, name: :waves, example:, min: 0)
      Check.number(waves, word: :wave, name: :waves, example:, min: 0, max: Check::MOST_PARTS)
      halves = [(w * 2).round, 1].max
      step = l / halves
      amp = h / 2.0
      Path.build do |pen|
        pen.move(-l / 2, 0.0)
        halves.times do |i|
          x0 = -l / 2 + i * step
          y = (i.even? ? -1 : 1) * amp * 4.0 / 3
          pen.curve(x0 + step * 0.4244, y, x0 + step * 0.5756, y, x0 + step, 0.0)
        end
      end.outlined(:black, width: 1)
    end

    # A doughnut; the hole really is a hole, so what is behind shows through.
    def ring(radius_ = nil, thickness_ = nil, radius: radius_ || 20, thickness: thickness_ || 4)
      example = "ring(radius: 20, thickness: 4)"
      r = Shapes.size(radius, :ring, :radius, example)
      t = Shapes.size(thickness, :ring, :thickness, example)
      return Value.part(nil, :ring, radius, thickness) unless r && t
      return Circle.new(r) if t >= r

      Path.build(fill_rule: :evenodd) do |pen|
        [r, r - t].each do |radius_here|
          pen.move(0.0, -radius_here)
          Shapes.arc_to(pen, 0.0, 0.0, radius_here, 0, 360)
          pen.close
        end
      end
    end

    # +size+ is the width of the whole heart.
    def heart(size_ = nil, size: size_ || 20)
      s = Shapes.size(size, :heart, :size, "heart(size: 20)") or return Value.part(nil, :heart, size)
      raw, box = Shapes.heart_outline
      k = s / box.width
      Shapes.map_path(raw) { |x, y| [(x - box.cx) * k, (y - box.cy) * k] }
    end

    # A leaf that starts at the origin and grows straight up, so
    # petal.repeat(8).in_fan is already a flower.
    def petal(length_ = nil, width_ = nil, length: length_ || 20, width: width_ || 10)
      example = "petal(length: 20, width: 10)"
      l = Shapes.size(length, :petal, :length, example)
      w = Shapes.size(width, :petal, :width, example)
      return Value.part(nil, :petal, length, width) unless l && w

      raw, box = Shapes.petal_outline
      Shapes.map_path(raw) { |x, y| [x * w / box.width, y * l] }
    end

    # A photo or a logo from a file (a PNG, a JPG or an SVG), looked for next
    # to the sketch. +size+ is its long side.
    #   image("cat.jpg")                        as it is, its long side 100
    #   image("cat.jpg", width: 80)             80 wide, or height: for how tall;
    #                                           with both it is stretched to fit
    #   image("logo.png").colored(:hotpink)     all you see of it in one colour
    # It keeps its own colours when a group around it is coloured.
    def image(file = nil, size_ = nil, size: size_, width: nil, height: nil)
      long = size.nil? ? nil : Shapes.size(size, :image, :size, "image(\"cat.jpg\", 80)")
      w = width.nil? ? nil : Shapes.size(width, :image, :width, "image(\"cat.jpg\", width: 80)")
      h = height.nil? ? nil : Shapes.size(height, :image, :height, "image(\"cat.jpg\", height: 80)")
      if size && (width || height)
        got = [Check.shown(size), *{ width:, height: }.compact.map { |name, value| "#{name}: #{Check.shown(value)}" }]
        raise Messages.error(ArgumentError, :image_size_twice, got: got.join(", "))
      end

      # (opened here also for a part: its pictures are made from other lines)
      file = ImageFile.open(file, from: ImageFile.folder_of_caller) unless file.is_a?(ImageFile)
      return Value.part(nil, :image, file, size, width:, height:) if Value.any?(size, width, height)

      long ||= 100.0 unless w || h
      w, h = file.fit(long, w, h)
      Styled.made(Image.new(file, w, h), { fill: Style::OWN }.freeze)
    end

    # Invisible, but takes up room.
    def space(width_ = nil, height_ = nil, width: width_ || 10, height: height_ || width)
      w = Shapes.size(width, :space, :width, "space(width: 10)")
      h = Shapes.size(height, :space, :height, "space(width: 10, height: 20)")
      w && h ? Space.new(w, h) : Value.part(nil, :space, width, height)
    end

    # The empty picture.
    def nothing = Many.new([])

    # hue in degrees (0..360), saturation and lightness 0..100.
    def hsl(hue = 0, saturation = 70, lightness = 50) = Color.hsl(hue, saturation, lightness)

    # The words below answer numbers, not pictures. They live here with the
    # shape words so that they work in the same places (everywhere with
    # require "asobi", as Asobi.noise with "asobi/pure", inside a class that
    # includes Asobi::Art) and are never called on another object. Their
    # work is done in tempo.rb and noise.rb.

    # The tempo in beats per minute. bpm 128 sets it (and answers 128.0);
    # bpm alone answers it: 120.0 until a sketch sets one. The beats can
    # also come from outside while the picture plays (0.6.0, Asobi::Tempo):
    #   bpm on_osc("/beat")                one message, one beat
    #   bpm on_midi(:clock)                the clock of a DAW or a drum machine
    #   bpm when_pressed("t")              tapped by hand
    #   bpm on_osc("/beat"), start: 128    the tempo until a beat comes (else 120)
    def bpm(tempo = nil, start: nil) = tempo.nil? && start.nil? ? Tempo.bpm : Tempo.set(tempo, start)

    # +count+ beats at the tempo, in seconds: beats(4) is 2.0 at 120 bpm.
    # They still know that they are beats (Asobi::Beats).
    #   flower.spin(every: beats(8)), dots.pulse.one_by_one(gap: beats(0.25))
    def beats(count = 1) = Tempo.beats(count)
    alias beat beats

    # A number from 0.0 to 1.0 that changes smoothly with x, y and z. With
    # loop: t (0.0 to 1.0) it goes round and is back where it started at
    # t = 1.0; radius: is how far it wanders in one loop. seed: picks
    # another pattern (see Asobi::Noise).
    #   noise(i * 0.1)    star.animate(4) { |s, t| s.move(up: noise(loop: t) * 20) }
    def noise(x = 0, y = 0, z = 0, loop: nil, radius: 1, seed: nil) = Noise.value(x, y, z, loop, radius, seed)

    # Every word of this module, made private wherever it is included
    # (Object, Asobi::Art): circle and noise work bare, 5.noise does not.
    WORDS = instance_methods(false).freeze

    # Adds the arc of a circle (centre cx, cy) from one angle to another as
    # cubic curves of at most 90 degrees each. The pen must already be at
    # the start.
    def self.arc_to(pen, cx, cy, r, from, to)
      span = (to - from).to_f
      pieces = [(span.abs / 90.0 - 1e-9).ceil, 1].max
      theta = span / pieces * Math::PI / 180
      k = 4.0 / 3 * Math.tan(theta / 4)
      pieces.times do |i|
        a0 = (from + span / pieces * i) * Math::PI / 180
        a1 = a0 + theta
        sin0, cos0, sin1, cos1 = Math.sin(a0), Math.cos(a0), Math.sin(a1), Math.cos(a1)
        pen.curve(cx + r * (sin0 + k * cos0), cy + r * (-cos0 + k * sin0),
                  cx + r * (sin1 - k * cos1), cy + r * (-cos1 - k * sin1),
                  cx + r * sin1, cy - r * cos1)
      end
    end

    # The left half of a symmetric outline, given as [x, y] (move) and
    # [c1x, c1y, c2x, c2y, x, y] (curve) from the bottom up to the middle
    # top, becomes the whole outline.
    def self.mirrored(half)
      move, *curves = half
      [[:move, *move]] + curves.map { [:cubic, *_1] } + mirror_tail(curves, move) + [[:close]]
    end

    def self.mirror_tail(curves, move)
      pts = [move, *curves.map { _1[-2, 2] }]
      curves.each_index.reverse_each.map do |i|
        c = curves[i]
        [:cubic, -c[2], c[3], -c[0], c[1], -pts[i][0], pts[i][1]]
      end
    end

    # The outlines that heart and petal resize, each with its box: they are
    # the same every time, so they are made once.
    def self.heart_outline
      @heart_outline ||= outline(mirrored([
        [0.0, 0.95], [-0.2, 0.75, -1.0, 0.25, -1.0, -0.28],
        [-1.0, -0.72, -0.68, -0.95, -0.38, -0.95],
        [-0.18, -0.95, -0.05, -0.82, 0.0, -0.62]
      ]))
    end

    def self.petal_outline
      @petal_outline ||= outline([
        [:move, 0.0, 0.0],
        [:cubic, -1.0, -0.15, -0.8, -0.75, 0.0, -1.0],
        [:cubic, 0.8, -0.75, 1.0, -0.15, 0.0, 0.0],
        [:close]
      ])
    end

    def self.outline(commands)
      path = Path.new(commands:)
      [path, path.box(IDENTITY)].freeze
    end

    # The path with each of its points where the block says.
    def self.map_path(path)
      commands = path.commands.map do |name, x1, y1, x2, y2, x, y|
        case name
        when :cubic then [name, *yield(x1, y1), *yield(x2, y2), *yield(x, y)].freeze
        when :close then Path::CLOSE
        else [name, *yield(x1, y1)].freeze
        end
      end
      Path.new(commands:, fill_rule: path.fill_rule)
    end

    # A length as a Float, or nil when it is a value (or no colour: Check
    # says what else it is).
    def self.size(value, word, name, example)
      return value.to_f if Check.plain?(value) && value >= 0
      return if value.is_a?(Value) && !value.color?

      Check.number(value, word:, name:, example:, min: 0)
    end

    # A text's weight as a whole number (what an animate block or a value works
    # out rarely is one); nil and a value as they are.
    def self.weight(given)
      return given if given.nil? || Value.number?(given)

      example = "text(\"ruby\", weight: :bold)"
      return Check.number(given, word: :text, name: :weight, example:, min: 1, max: 1000).round if Check.number?(given)

      Text::WEIGHTS.fetch(Anchor.name_of(given)) do
        raise Messages.error(ArgumentError, :bad_weight, example:, got: Check.shown(given), hint: Anchor.suggestion(given, Text::WEIGHTS.keys))
      end
    end

    # The room between a text's letters, likewise.
    def self.spacing(given)
      return given if given.nil? || Value.number?(given)

      Check.number(given, word: :text, name: :spacing, example: "text(\"ruby\", spacing: 4)")
    end

    def self.points(list)
      clean = list.map do |point|
        x, y = point if point.is_a?(Array) && point.size == 2
        next [x.to_f, y.to_f] if Check.plain?(x) && Check.plain?(y)
        return if Value.any?(point)
        raise Messages.error(ArgumentError, :bad_point, got: Check.shown(point)) unless Check.number?(x) && Check.number?(y)

        [x.to_f, y.to_f]
      end
      raise Messages.error(ArgumentError, :few_points, got: clean.size) if clean.size < 2

      clean
    end
  end

  # Asobi.circle(...) and friends, for require "asobi/pure".
  extend Shapes

  Messages.add(:bad_weight,
               en: "text needs weight: to be :normal, :bold or a number from 1 to 1000, like %{example}. You gave %{got}%{hint}.",
               ja: "text の weight: には :normal か :bold、または 1 から 1000 までの数を渡してください（いまは %{got}）%{hint}。例：%{example}")
end
