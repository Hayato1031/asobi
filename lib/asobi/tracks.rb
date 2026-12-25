# frozen_string_literal: true

module Asobi
  module Canvas
    # The frames of a frames part as items with tracks (DESIGN.md section 18,
    # "コマの新しい書き方"; docs/canvas-reel-v1.md, "Frames" and "Tracks"): a
    # picture that stays for many frames is written once, and of its numbers
    # only those that change are written for every frame, each as one track.
    #
    #   Tracks     numbers as the letters of a track
    #   Bones      what a picture is made of, all but its numbers
    #   Reader     a frame's nodes as bones and one row of numbers
    #   Follower   frame after frame: which picture is which of the frame before
    #   Items      (in the Builder) the pictures written back as nodes
    #
    # Every number is the one a whole frame has (Canvas.num), none left out.
    # When a picture is taken for another one the reel is only longer: its
    # numbers are right all the same.

    # The numbers of a track as text. Each letter says 0 to 89, the 90 of
    # ASCII that JSON and a page keep as they are.
    module Tracks
      LETTERS = ((33..126).map(&:chr) - ["\"", "<", ">", "\\"]).freeze
      BASE = 45 # a letter says 0 to 44, and from 45 on that there is more
      LEAST = -(2**31) # what a track's whole numbers may be
      MOST = (2**31) - 1
      TRIED = 48 # numbers the way of a track is chosen from

      module_function

      # Whole number +n+ (0 or more) in letters, the low ones first.
      def letters(n)
        out = +""
        while n >= BASE
          out << LETTERS[BASE + (n % BASE)]
          n /= BASE
        end
        out << LETTERS[n]
      end

      SHORT = Array.new(BASE * BASE) { letters(_1).freeze }.freeze # those of one or two letters

      # The track of the whole numbers +all+: how many thousandths each is,
      # or (+ones+) how many ones. +way+ says what is written of each: the
      # number (0), how far it is from the one before (1), or how much
      # farther than that one was from its own (2).
      def text(all, ones: false, way: best_way(all))
        out = +(ones ? way + 3 : way).to_s
        a = b = held = 0
        last = word = nil
        all.each do |x|
          d = way == 1 ? x - a : (way == 2 ? x - a - a + b : x)
          b = a
          a = x
          if d == last
            held += 1
          else
            hold(out, word, held) if held.positive?
            held = 0
            last = d
            n = d.negative? ? (-2 * d) - 1 : 2 * d
            out << (word = SHORT[n] || letters(n))
          end
        end
        hold(out, word, held) if held.positive?
        out
      end

      # The last word +held+ times more: a space and how many, or a few of it.
      def hold(out, word, held) = held > 2 ? out << " " << letters(held) : out << (word * held)

      # The way that makes the shortest text of TRIED of the numbers, spread
      # evenly over them.
      def best_way(all)
        count = all.size
        zero = one = two = 0
        if count <= TRIED + 2
          a = b = 0
          all.each do |x|
            d = x - a
            zero += length(x)
            one += length(d)
            two += length(d - a + b)
            b = a
            a = x
          end
        else
          TRIED.times do |i|
            k = 2 + ((count - 3) * i / (TRIED - 1))
            x = all[k]
            a = all[k - 1]
            zero += length(x)
            one += length(x - a)
            two += length(x - a - a + all[k - 2])
          end
        end
        two <= one && two <= zero ? 2 : (one <= zero ? 1 : 0)
      end

      # How many letters whole number +n+ takes (as the reel writes one below 0 too).
      def length(n)
        n = -n if n.negative?
        n < 23 ? 1 : (n < 1013 ? 2 : (n < 45_563 ? 3 : 4))
      end

      # The shortest of the three, each written out (when the reel is too long).
      def shortest(all, ones: false) = [0, 1, 2].map { |way| text(all, ones:, way:) }.min_by(&:size)

      # A number of a frame (Canvas.num) as a track's whole number: thousandths.
      def thousandths(number) = (number * 1000).round
    end

    # One thing a picture is made of: a transform, a shape, the look of it ...
    # +data+ is what it is besides numbers (a path's commands, a text's
    # words), +places+ what goes into the row for it, in order:
    #   :turn     a transform's first number, true when it only moves
    #   :number   a number
    #   :color    a colour, [r, g, b, alpha]: one place, as it is mostly the same one
    #   :points   all numbers of a path: likewise
    # The places of a group (+places+ nil) are those of its pictures, whose
    # bones are its data.
    class Token
      attr_reader :kind, :data, :size, :length

      def initialize(kind, places = [], data = nil)
        @kind = kind
        @data = data
        @places = places
        @size = places ? places.size : data.sum(&:size)
        # about how many characters it is in the reel, written once
        @length = 12 + (places ? places.size * 4 : data.sum(&:length))
        @length += data[0].size * 10 if kind == :path
      end

      def places = @places || data.flat_map(&:places)
    end

    # Tokens one inside the other, the outermost first. The same tokens are
    # the same Bones: two pictures are alike when their bones are equal?.
    class Bones
      attr_reader :up, :token, :size, :length

      def initialize(up = nil, token = nil)
        @up = up
        @token = token
        @size = up ? up.size + token.size : 0
        @length = up ? up.length + token.length : 12
        @under = nil
      end

      # These bones with +token+ under them.
      def [](token)
        (@under ||= {}.compare_by_identity)[token] ||= Bones.new(self, token)
      end

      def tokens
        @tokens ||= begin
          list = []
          bones = self
          while bones.token
            list << bones.token
            bones = bones.up
          end
          list.reverse
        end
      end

      # What each place in its row is.
      def places = @places ||= tokens.flat_map(&:places)

      # Where a transform's first number is.
      def turns = @turns ||= places.each_index.select { places[_1] == :turn }
    end

    # Reads the nodes of a frame, loose ones (Builder#loosely: a node holds
    # the shape, look, colour or shared part itself, not its number in a
    # table), into the bones of each and one row of all their numbers.
    #
    # Every node is read as one under a transform (one that moves it by 0, 0
    # when it has none), so a picture whose way goes through the origin
    # stays the same one.
    class Reader
      AT = Token.new(:at, %i[turn number number number number number])
      CIRCLE = Token.new(:circle, %i[number])
      ELLIPSE = Token.new(:ellipse, %i[number number])
      RECT = Token.new(:rect, %i[number number number number])
      FILL = Token.new(:look, %i[color], [["fill"]].freeze)
      A_HOLE = Token.new(:hole)
      PATH_NUMBERS = { 0 => 2, 1 => 2, 2 => 6, 3 => 4, 4 => 0 }.freeze # after each of Canvas::PATH's commands

      # What the first react at each place says: [its fields, its bands]
      # (see read_react).
      attr_reader :heads

      # +framed+ is the builder's: what its frames nodes were made of.
      def initialize(framed)
        @framed = framed
        @root = Bones.new
        @tokens = {} # kind => { data => Token }
        @frames = {}.compare_by_identity # a frames part => the tokens of the nodes that point to it
        @heads = []
        @known = {}.compare_by_identity # node => [bones, numbers, whether it has shared parts], of this frame
        @known_before = @known # and of the one before
      end

      # [the bones of each node of +list+, the row of their numbers]
      def read(list)
        @row = []
        @reacts = 0 # met so far in this frame
        @shares_met = 0
        @known_before = @known
        @known = {}.compare_by_identity
        [list.map { read_picture(_1) }, @row]
      end

      private

      # The bones of +node+, its numbers put into the row. A node met again,
      # in this frame or the one before, is not read again; one with a
      # react is, as its place may be another. +own+: with shared parts of
      # its own, not those of the picture it is in (read_shared).
      def read_picture(node, own: true)
        known = @known[node] || @known_before[node]
        if known && (own || !known[2])
          @known[node] = known
          @row.concat(known[1])
          return known[0]
        end

        row = @row
        bones = @bones
        shares = @shares
        reacts = @reacts
        met = @shares_met
        @row = []
        @bones = @root
        @shares = {}.compare_by_identity if own
        read_node(node)
        found = @bones
        @known[node] = [found, @row, @shares_met != met] if @reacts == reacts && (own || @shares_met == met)
        @row = row.concat(@row)
        @bones = bones
        @shares = shares
        found
      end

      def step(token) = @bones = @bones[token]

      def token(kind, data, places = [])
        (@tokens[kind] ||= {})[data] ||= Token.new(kind, places, data)
      end

      def read_node(node)
        inside = node
        case node[0]
        when "move"
          @row.push(true, 0, 0, 1, node[1], node[2])
          inside = node[3]
        when "place"
          @row.concat(node[1])
          inside = node[2]
        else @row.push(true, 0, 0, 1, 0, 0)
        end
        step(AT)
        inside[0] == "move" || inside[0] == "place" ? read_node(inside) : read_inside(inside)
      end

      def read_inside(node)
        case node[0]
        when "draw"
          read_shape(node[1])
          read_look(node[2])
        when "group", "tiles" then step(token(node[0].to_sym, node[1].map { read_picture(_1, own: false) }, nil))
        when "look" then read_layer(node)
        when "word"
          step(token(:word, [node[1], node[3]]))
          read_node(node[2])
        when "react" then read_react(node)
        when "later"
          step(token(:later, node[1]))
          read_node(node[2])
        when "use" then read_shared(node[1])
        when "frames" then read_frames(node)
        when "hole" then step(A_HOLE)
        else raise ArgumentError, "asobi met a canvas node it does not know: #{node[0].inspect}"
        end
      end

      def read_shape(shape)
        case shape[0]
        when "circle"
          @row << shape[1]
          step(CIRCLE)
        when "ellipse"
          @row.push(shape[1], shape[2])
          step(ELLIPSE)
        when "rect"
          @row.push(shape[1], shape[2], shape[3], shape[4])
          step(RECT)
        when "path"
          commands, points = path_apart(shape[1])
          @row << points
          step(token(:path, [commands, shape[2]], %i[points]))
        when "text"
          @row.push(shape[2], shape[5], shape[6])
          step(token(:text, [shape[1], shape[3], shape[4]], %i[number number number]))
        else raise ArgumentError, "asobi met a canvas shape it does not know: #{shape[0].inspect}"
        end
      end

      # A path's commands and its points, each as one list.
      def path_apart(numbers)
        commands = []
        points = []
        i = 0
        while i < numbers.size
          command = numbers[i]
          count = PATH_NUMBERS[command]
          commands << command
          points.concat(numbers[i + 1, count]) if count.positive?
          i += count + 1
        end
        [commands, points]
      end

      def read_look(look)
        if look.size == 1 && (color = look["fill"])
          @row << color
          return step(FILL)
        end

        places = []
        data = %w[fill stroke].filter_map do |name|
          if (color = look[name])
            @row << color
            places << :color
            [name]
          elsif (gradient = look["#{name}_gradient"]) then [name, *read_gradient(gradient, places)]
          elsif look["#{name}_shift"] then [name, "shift"]
          end
        end
        if look.key?("width")
          @row << look["width"]
          places << :number
          data << ["width"]
        end
        step(token(:look, data, places))
      end

      # Its kind and how many colours it has; its numbers go into the row.
      def read_gradient(gradient, places)
        kind, *numbers, colors = gradient
        read_numbers(numbers, places)
        @row.concat(colors)
        places.concat([:color] * colors.size)
        [kind, colors.size]
      end

      def read_numbers(numbers, places)
        @row.concat(numbers)
        places.concat([:number] * numbers.size)
      end

      # A look node: its own numbers, then what is in it, then the windows
      # it is cut by (the order in which a browser counts the reacts).
      def read_layer(node)
        places = []
        windows = []
        data = node[1].map do |name, value|
          case name
          when "alpha"
            read_numbers([value], places)
            [name]
          when "sheet"
            gradient = read_gradient(value[0], places)
            read_numbers(value[1..], places)
            [name, *gradient]
          when "effects" then [name, value.map { |effect| read_effect(effect, places, windows) }]
          when "region"
            read_numbers(value, places)
            [name]
          else [name, value]
          end
        end
        step(token(:layer, data, places))
        read_node(node[2])
        windows.each { read_node(_1) }
      end

      def read_effect(effect, places, windows)
        kind, *numbers = effect
        if kind == "clip" || kind == "tile"
          windows << numbers[0]
          return [kind]
        end

        color = numbers.pop if numbers.last.is_a?(Array)
        read_numbers(numbers, places)
        return [kind] unless color

        @row << color
        places << :color
        [kind, true]
      end

      # A react is told from the others by its place among those of its
      # frame, and what a react of a place reacts to is what the first one
      # there does: that of the first frame that has one (see write_react).
      def read_react(node)
        place = @reacts
        @reacts += 1
        head = [node[1], node[3]]
        @heads[place] ||= head
        step(token(:react, [*head, place]))
        read_node(node[2])
      end

      # A shared part: its bones where the picture first has it, then which
      # one of the picture's it is. One with reacts in it is in the reel's
      # table already (Builder#shared).
      def read_shared(shared)
        return step(token(:shared, shared)) if shared.is_a?(Integer)

        @shares_met += 1
        if (index = @shares[shared])
          return step(token(:use, index))
        end

        @shares[shared] = @shares.size
        step(token(:share, [read_picture(shared[0])], nil))
      end

      # A frames node goes into an item as it is: the first met of those
      # with the same part, times and child. (The reacts in a child count
      # among those of the frame.)
      def read_frames(node)
        framed = @framed[node]
        reacts = node[5] ? reacts_in(node[5]) : 0
        tokens = (@frames[node[1]] ||= [])
        found = tokens.find do |token|
          other, place = token.data
          with = @framed[other]
          other[2, 3] == node[2, 3] && with.context.equal?(framed.context) &&
            with.clock.child.equal?(framed.clock.child) && (reacts.zero? || place == @reacts)
        end
        step(found || Token.new(:frames, [], [node, @reacts]).tap { tokens << _1 })
        @reacts += reacts
      end

      def reacts_in(node)
        count = 0
        left = [node]
        while (node = left.pop)
          case node[0]
          when "move" then left << node[3]
          when "place", "word", "later" then left << node[2]
          when "group", "tiles" then left.concat(node[1])
          when "frames" then left << node[5] if node[5]
          when "react"
            count += 1
            left << node[2]
          when "look"
            left << node[2]
            node[1]["effects"]&.each { |kind, window| left << window if kind == "clip" || kind == "tile" }
          end
        end
        count
      end
    end

    # A picture for as long as it is there: from frame +from+ to frame +to+,
    # with the numbers of its first frame and those that moved since.
    class Life
      attr_reader :from, :bones, :first
      attr_accessor :to
      # The life written after it, and the last of those that were gone when
      # the next one there came (see Follower#follow).
      attr_accessor :after, :last

      def initialize(from, bones, first)
        @from = from
        @to = nil
        @bones = bones
        @first = first
        @moved = nil # place => [[frame, the numbers from it on], ...]
        @after = nil
        @last = self
      end

      # Its numbers at +place+ from +frame+ on are +numbers+ (a list of its own).
      def put(place, frame, numbers)
        runs = ((@moved ||= {})[place] ||= [])
        at, last = runs.last
        at && at + last.size == frame ? last.concat(numbers) : runs << [frame, numbers]
      end

      # { place => its number in every frame } of the places that moved.
      def columns
        return {} unless @moved

        size = to - from + 1
        @moved.to_h do |place, runs|
          at, numbers = runs[0]
          next [place, numbers] if at == from && numbers.size == size

          all = Array.new(size, first[place])
          runs.each { |frame, moved| all[frame - from, moved.size] = moved }
          [place, all]
        end
      end
    end

    # Follows the pictures of a frames part from frame to frame. A frame is
    # the bones of its pictures, in the order they are drawn, and one row of
    # all their numbers. The order of the lives (Life#after) is the order
    # of every frame.
    class Follower
      HELD = 64 # rows are looked through together, this many at most
      HELD_NUMBERS = 1_000_000 # and this many numbers
      FEW = 4 # fewer rows than this are looked through one by one
      AHEAD = 8 # how many pictures ahead one that moved up is looked for
      COMPARED = 10 # numbers of a picture that say how near it is to another
      SPOTS = 6 # places in a run of numbers that say how long it gets

      # About how many characters the tracks take, of the frames looked through.
      attr_reader :letters

      def initialize
        @frames = @letters = 0
        @news = [0, 0, 0, 0]
        @bones = []
        @lives = []
        @starts = [] # where in a row each one's numbers start
        @expected = [] # the row of their first numbers
        @rows = []
        @last = []
        @head = Life.new(0, nil, []) # before all others
      end

      def add(bones, row)
        unless bones == @bones
          settle
          follow(bones, row)
        end
        @rows << row
        @frames += 1
        settle if @rows.size == HELD || @frames == ESTIMATE_AFTER || @rows.size * row.size > HELD_NUMBERS
      end

      # What came with the frames looked through since it was last asked: how
      # many they are, about how many characters the lives and the tracks got
      # longer, how much of that came after the first frame, and about how
      # many numbers the tracks got. nil when no frame was looked through.
      def news
        return if @news[0].zero?

        @news.tap { @news = [0, 0, 0, 0] }
      end

      # The first life to write (Life#after: the next), once every frame is added.
      def finish
        settle
        @lives.each { _1.to = @frames - 1 }
        first = @head.after
        @bones = @lives = @starts = @expected = @last = @head = nil
        first
      end

      private

      # What moved in the rows held, put into the lives.
      def settle
        return if @rows.empty?

        frame = @frames - @rows.size
        if @rows.size < FEW
          @rows.each_with_index { |row, i| look_through(row, frame + i) }
        else
          look_through_all(frame)
        end
        @last = @rows.last
        @news[0] += @rows.size
        @rows = []
      end

      def look_through(row, frame)
        return if row == @expected

        @lives.each_with_index do |life, i|
          first = life.first
          numbers = row[@starts[i], first.size]
          next if numbers == first

          numbers.each_with_index do |number, place|
            next if number == first[place]

            life.put(place, frame, [number])
            moved(1, number.is_a?(Array) ? number.size : 1, 2)
          end
        end
      end

      def look_through_all(frame)
        count = @rows.size
        columns = @rows.transpose
        met = {} # numbers that move the same are one track
        at = -1
        @lives.each do |life|
          life.first.each_with_index do |number, place|
            column = columns[at += 1]
            next if column.count(number) == count

            life.put(place, frame, column)
            next if met.key?(column)

            met[column.dup] = true
            moved(count, *moving_in(column))
          end
        end
      end

      # In +count+ frames, +width+ numbers moved, about +letters+ in each frame.
      def moved(count, width, letters)
        letters *= count
        @letters += letters
        @news[1] += letters
        @news[2] += letters
        @news[3] += count * width
      end

      # How many numbers move in +column+ (a colour or the points of a path
      # are several in one place), and about how many letters they take a frame.
      def moving_in(column)
        count = column.size
        first = column[0]
        return [1, letters_for(Array.new(SPOTS) { spot(count, _1) }.map { column[_1 - 2, 3] })] unless first.is_a?(Array)

        spots = Array.new(first.size > 4 ? 1 : SPOTS) { column[spot(count, _1) - 2, 3] }
        moving = first.each_index.filter_map do |i|
          three = spots.map { |rows| rows.map { |row| row[i] } }
          letters_for(three) unless three.all? { |c, b, a| a == b && b == c }
        end
        moving.empty? ? [1, 1] : [moving.size, moving.sum]
      end

      def spot(count, i) = 2 + ((count - 3) * i / (SPOTS - 1))

      # From three numbers after each other in a few places: what is written
      # in the shortest way, nothing for a difference that comes again.
      def letters_for(spots)
        zero = one = two = 0
        spots.each do |c, b, a|
          next unless a.is_a?(Numeric) && b.is_a?(Numeric) && c.is_a?(Numeric)

          a = Tracks.thousandths(a)
          d = a - Tracks.thousandths(b)
          e = Tracks.thousandths(b) - Tracks.thousandths(c)
          zero += Tracks.length(a) unless d.zero?
          next if d == e

          one += Tracks.length(d)
          two += Tracks.length(d - e)
        end
        [zero, one, two].min.fdiv(spots.size)
      end

      # A frame with other pictures than the one before: some go on, some
      # are new, some are gone. A new one comes after the one on its left,
      # and after those that were there before it came: of all that were
      # ever at a place, the first is written first.
      def follow(bones, row)
        starts = []
        at = 0
        bones.each do |b|
          starts << at
          at += b.size
        end
        before = pairs(bones, row, starts)
        gone(before)
        left = @head
        lives = bones.each_with_index.map do |b, i|
          if (k = before[i])
            life = @lives[k]
          else
            life = Life.new(@frames, b, row[starts[i], b.size])
            life.after = left.last.after
            left.last.after = life
            @news[1] += b.length
            @news[2] += b.length if @frames.positive?
          end
          left = life
        end
        @lives = lives
        @bones = bones
        @starts = starts
        @expected = lives.flat_map(&:first)
      end

      # Those of @lives that are not in +before+ end with the frame before.
      def gone(before)
        going_on = before.compact # in order
        left = @head
        at = 0
        @lives.each_with_index do |life, k|
          if going_on[at] == k
            at += 1
            left = life
          else
            life.to = @frames - 1
            left.last = life.last
          end
        end
      end

      # For each picture of a frame, which one of the frame before it is, or
      # nil: always in the same order. As many as before, and nearly all
      # alike: each the one in its place. Otherwise those at the front and at
      # the back that are nearest to each other, and in between the nearest
      # of a few ahead.
      def pairs(bones, row, starts)
        count = bones.size
        before = @bones.size
        if count == before
          same = Array.new(count) { |i| i if bones[i].equal?(@bones[i]) }
          return same if same.count(nil) * 4 <= count
        end
        near = Near.new(@bones, @last, @starts, bones, row, starts)
        out = Array.new(count)
        front = 0
        shorter = [count, before].min
        while front < shorter && near.both?(front, front, 1)
          out[front] = front
          front += 1
        end
        back = 0
        while back < shorter - front && near.both?(before - 1 - back, count - 1 - back, -1)
          back += 1
          out[count - back] = before - back
        end
        from = front
        (front...count - back).each do |i|
          break if from >= before - back

          k = near.find(from...[from + AHEAD, before - back].min, i, count - back)
          next unless k

          out[i] = k
          from = k + 1
        end
        out
      end

      # How near the pictures of two frames are to each other.
      class Near
        def initialize(bones, row, starts, now_bones, now_row, now_starts)
          @bones = bones
          @row = row
          @starts = starts
          @now_bones = now_bones
          @now_row = now_row
          @now_starts = now_starts
        end

        # Is picture +k+ the one that is now +i+, neither being nearer to
        # the next one (+step+: 1 or -1)?
        def both?(k, i, step)
          far = apart(k, i) or return false
          return true if far.zero?

          other = apart(k + step, i)
          return false if other && other < far

          other = apart(k, i + step)
          !(other && other < far)
        end

        # The one of +range+ that is now +i+, or nil when none is, or when
        # one soon after +i+ (before +last+) is nearer to it.
        def find(range, i, last)
          best = nil
          least = nil
          range.each do |k|
            far = apart(k, i)
            next unless far && (least.nil? || far < least)

            best = k
            least = far
            break if far.zero?
          end
          return best if best.nil? || least.zero?

          nearer = (i + 1...[i + AHEAD, last].min).any? { |j| (far = apart(best, j)) && far < least }
          nearer ? nil : best
        end

        private

        # The difference of their first numbers (where they are, how big), or
        # nil when their bones differ.
        def apart(k, i)
          return nil if k.negative? || i.negative?

          bones = @bones[k]
          return nil unless bones && bones.equal?(@now_bones[i])

          a = @starts[k]
          b = @now_starts[i]
          far = 0
          [bones.size, COMPARED].min.times do |at|
            x = @row[a + at]
            y = @now_row[b + at]
            next if x == y

            far += x.is_a?(Numeric) && y.is_a?(Numeric) ? (x - y).abs : 1
          end
          far
        end
      end
    end

    # A life as one item, or a piece of one: from frame +from+ to frame +to+,
    # its +first+ numbers there, and { place => numbers } of those that move
    # (of a colour or a path: the numbers of each of its places).
    Span = Struct.new(:from, :to, :bones, :first, :columns)

    # The part of the Builder that writes the lives of a frames part as
    # items: its nodes with the numbers that stay and the tracks of those
    # that move, in the reel's own tables.
    module Items
      AT_ONCE = 20_000 # about how many numbers one piece of the writing takes

      # What is left to write of a part: the next life, spans, and numbers
      # to make tracks of before the spans they are in; and what is written.
      # +reacts+: the places of the reacts written so far.
      Writing = Struct.new(:part, :life, :spans, :numbers, :items, :reacts)

      private

      def start_writing(part)
        @writing = Writing.new(part, part.follower.finish, [], [], [], {})
      end

      # A piece of the writing: the items when all are written, nil before.
      def write_some
        left = AT_ONCE
        while left.positive?
          if !@writing.numbers.empty?
            numbers, ones = @writing.numbers.pop
            track_number(numbers, ones)
            left -= numbers.size
          elsif !@writing.spans.empty?
            span = @writing.spans.shift
            @writing.items << item(span)
            left -= span.first.size
          elsif (life = @writing.life)
            @writing.life = life.after
            spans(life).each { left -= queue(_1) }
          else
            items = @writing.items
            @writing = nil
            return items
          end
        end
        nil
      end

      def queue(span)
        @writing.spans << span
        places = span.bones.places
        span.columns.each do |place, numbers|
          case places[place]
          when :color then numbers.each_with_index { |some, i| @writing.numbers << [some, i < 3] unless steady?(some) }
          when :points then numbers.each { |some| @writing.numbers << [some, false] unless steady?(some) }
          else @writing.numbers << [numbers, false]
          end
        end
        span.first.size
      end

      def steady?(numbers) = numbers.count(numbers[0]) == numbers.size

      # The items a life is written as: one, or one for each piece of it
      # between only moving and any other transform (those are different
      # nodes), or one for each frame when a number of it is too big for a track.
      def spans(life)
        columns = life.columns
        size = life.to - life.from + 1
        cuts = columns.empty? ? [] : cuts(life, columns)
        [0, *cuts, size].each_cons(2).flat_map do |from, to|
          span = span(life, columns, from, to)
          fits?(span) ? span : (from...to).map { |i| span(life, columns, i, i + 1) }
        end
      end

      def cuts(life, columns)
        life.bones.turns.flat_map do |place|
          column = columns[place]
          next [] unless column&.include?(true)

          (1...column.size).select { |i| (column[i] == true) != (column[i - 1] == true) }
        end.uniq.sort
      end

      def span(life, columns, from, to)
        first = columns.empty? ? life.first : life.first.dup
        moving = {}
        columns.each do |place, column|
          some = to - from == column.size ? column : column[from...to]
          first[place] = some[0]
          next if steady?(some)

          moving[place] = some[0].is_a?(Array) ? some.transpose : some
        end
        Span.new(life.from + from, life.from + to - 1, life.bones, first, moving)
      end

      def fits?(span)
        places = span.bones.places
        span.columns.all? do |place, numbers|
          case places[place]
          when :color then true
          when :points then numbers.all? { fits_a_track?(_1) }
          else fits_a_track?(numbers)
          end
        end
      end

      def fits_a_track?(numbers)
        least, most = numbers.minmax
        Tracks.thousandths(least) >= Tracks::LEAST && Tracks.thousandths(most) <= Tracks::MOST
      end

      # The number of the track of +numbers+: of the same ones, the same.
      def track_number(numbers, ones = false)
        (ones ? @tracks_of_ones : @tracks_of)[numbers] ||= begin
          @tracked += numbers.size
          text = Tracks.text(ones ? numbers : numbers.map { Tracks.thousandths(_1) }, ones:)
          @letters += text.size
          (@tracks << text).size - 1
        end
      end

      def shorten_all_tracks
        @tracks_of.each do |numbers, track|
          @tracks[track] = Tracks.shortest(numbers.map { Tracks.thousandths(_1) })
        end
        @tracks_of_ones.each { |numbers, track| @tracks[track] = Tracks.shortest(numbers, ones: true) }
      end

      # --- a span as a node -----------------------------------------------------

      def item(span)
        @span = span
        @place = 0
        [span.from, span.to, write_picture(span.bones, own: true)]
      end

      # (+own+: with shared parts of its own, as Reader#read_picture)
      def write_picture(bones, own: false)
        saved = [@tokens, @token, @shares]
        @tokens = bones.tokens
        @token = -1
        @shares = [] if own
        node = write_node
        @tokens, @token, shares = saved
        @shares = shares if own
        node
      end

      def write_node
        token = @tokens[@token += 1]
        case token.kind
        when :at then write_transform
        when :circle then write_draw(["circle", write_number])
        when :ellipse then write_draw(["ellipse", write_number, write_number])
        when :rect then write_draw(["rect", write_number, write_number, write_number, write_number])
        when :path then write_draw(["path", write_points(token.data[0]), token.data[1]])
        when :text
          string, font, origin = token.data
          write_draw(["text", string, write_number, font, origin, write_number, write_number])
        when :group, :tiles then [token.kind.to_s, token.data.map { write_picture(_1) }]
        when :layer then write_layer(token.data)
        when :word then ["word", write_word(token.data[0]), write_node, token.data[1]]
        when :react then write_react(*token.data)
        when :later then ["later", token.data, write_node]
        when :share then write_shared(token.data[0])
        when :use then ["use", @shares[token.data]]
        when :shared then ["use", token.data]
        when :hole then HOLE
        when :frames then token.data[0]
        end
      end

      # A move by 0, 0 for as long as the item is there is none.
      def write_transform
        return ["place", Array.new(6) { write_number }, write_node] unless @span.first[@place] == true

        @place += 4
        x = write_number
        y = write_number
        x == 0 && y == 0 ? write_node : ["move", x, y, write_node]
      end

      def write_number
        place = @place
        @place += 1
        numbers = @span.columns[place]
        numbers ? [track_number(numbers)] : @span.first[place]
      end

      # One of several numbers in a place: a track's, or the one it stays at.
      def write_one_of(numbers, ones = false) = steady?(numbers) ? numbers[0] : [track_number(numbers, ones)]

      # A colour's number in the table.
      def write_color
        place = @place
        @place += 1
        numbers = @span.columns[place]
        return color_number(@span.first[place]) unless numbers

        color_number(numbers.each_with_index.map { |some, i| write_one_of(some, i < 3) }.freeze)
      end

      def write_points(commands)
        place = @place
        @place += 1
        points = @span.first[place]
        points = @span.columns[place].map { write_one_of(_1) } if @span.columns[place]
        at = 0
        commands.flat_map do |command|
          count = Reader::PATH_NUMBERS[command]
          at += count
          [command, *points[at - count, count]]
        end
      end

      # (The look of a shape is the token after it.)
      def write_draw(shape)
        number = shape_number(shape)
        look = {}
        @tokens[@token += 1].data.each do |name, kind, colors|
          if name == "width" then look[name] = write_number
          elsif kind.nil? then look[name] = write_color
          elsif kind == "shift" then look["#{name}_shift"] = true
          else look["#{name}_gradient"] = write_gradient(kind, colors)
          end
        end
        ["draw", number, look_entry(look)]
      end

      def write_gradient(kind, colors)
        numbers = Array.new(kind == "radial" ? 3 : 4) { write_number }
        gradient_entry([kind, *numbers, Array.new(colors) { write_color }.freeze])
      end

      def write_layer(data)
        look = {}
        windows = []
        data.each do |name, *more|
          look[name] =
            case name
            when "alpha" then write_number
            when "sheet" then [write_gradient(*more), *Array.new(4) { write_number }]
            when "effects" then more[0].map { |kind, color| write_effect(kind, color, windows) }
            when "region" then Array.new(4) { write_number }
            else more[0]
            end
        end
        inside = write_node
        windows.each { _1 << write_node }
        ["look", look, inside]
      end

      # (The window an effect cuts with comes after what it cuts.)
      def write_effect(kind, color, windows)
        case kind
        when "clip", "tile" then [kind].tap { windows << _1 }
        when "shadow" then [kind, write_number, write_number, write_number, write_color]
        else color ? [kind, write_number, write_color] : [kind, write_number]
        end
      end

      # The colours of a shift_color are numbers of the table.
      def write_word(fields)
        return fields unless fields["is"] == "shift_color"

        fields.to_h do |name, value|
          [name, case name
                 when "from", "to" then color_number(value)
                 when "more" then value.map { color_number(_1) }
                 else value
                 end]
        end
      end

      # A browser takes what a react reacts to from the first one of its
      # place in the reel. In whole frames that is the first frame's; so it
      # is here too, when another had to be written before that one.
      def write_react(fields, bands, place)
        fields, bands = @writing.part.reader.heads[place] unless @writing.reacts[place]
        @writing.reacts[place] = true
        out = ["react", fields.dup, write_node] # (each its own: Builder#numbered writes in it)
        @declared[out] = bands if bands
        out
      end

      def write_shared(bones)
        index = @shares.size
        @shares << nil
        @shares[index] = shared_number(write_picture(bones, own: true))
        ["use", @shares[index]]
      end

      # The number of a shared part of an item: of one that is in the table
      # already, when it is the same. (The scene puts its own there. Nothing
      # reacts in an item's, so two that are alike are one: Builder#shared.)
      def shared_number(node)
        (@shared_known...@shared.size).each { |i| @shared_index[@shared[i]] ||= i }
        number = @shared_index[node] ||= (@shared << node).size - 1
        @shared_known = @shared.size
        number
      end
    end
  end
end
