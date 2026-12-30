# frozen_string_literal: true

require "test_helper"

# Rooms (D11) and the clock parts of a canvas build (Asobi::Clock): DESIGN.md
# section 16, "時計の部品" and "② で決めた細部".
class RoomTest < Minitest::Test
  include Asobi::Shapes

  ID = Asobi::IDENTITY

  def dot = circle(5).move(right: 10)
  def row = circle(4).repeat(4).in_row

  # --- rooms from the formulas -------------------------------------------------

  def test_rooms_of_the_words_come_from_their_formulas
    assert_box [-20, -20, 20, 20], circle(10).pulse(to: 2).room
    assert_box [-10, -10, 10, 10], circle(10).pulse(to: 0.5).room, "both ends of a pulse count"
    assert_box [-5, -25, 5, 5], square(10).bounce(height: 20).room
    assert_box [-5, -5, 35, 15], square(10).drift(right: 30, down: 10).room
    assert_box [-25, -25, 25, 25], circle(5).orbit(radius: 20).room
    assert_box [-15, -15, 15, 15], dot.spin.room, "a circle reaches its centre's distance + its radius"
    r = Math.hypot(15, 10)
    assert_box [-r, -r, r, r], rect(30, 20).spin.room, "a rectangle reaches its corners"
    %i[fade flash shift_color].each { |word| assert_box [5, -5, 15, 5], dot.public_send(word).room, word }
    assert_box [-15, -15, 15, 15], dot.spin.trail.room, "a trail takes its picture's room"
  end

  def test_an_outer_word_works_from_how_far_the_inner_part_reaches
    assert_box [-20, -20, 20, 20], circle(10).pulse(to: 2).spin.room, "a growing circle turned is still a circle"
    assert_box [-30, -30, 30, 30], dot.pulse(to: 2).spin.room, "its centre's distance and its radius, both grown"
    r = Math.hypot(20, 20)
    assert_box [-r, -r, r, r], square(20).pulse(to: 2).spin.room, "a square reaches its corners"
    assert_box [-25, -25, 25, 25], dot.orbit(radius: 10).spin.room, "an orbit adds its radius"
    sway = circle(10).pulse(to: 2).sway(by: 40).room
    [sway.x0, sway.y0].each { assert_in_delta(-20, _1, 1e-3, "a sway turns it no farther out") }
    [sway.x1, sway.y1].each { assert_in_delta 20, _1, 1e-3, "a sway turns it no farther out" }
    wheel = petal(40, 14).repeat(12).in_fan
    turning = wheel.shift_color(:navy, :gold).by(:mouse_y).spin.by(:mouse_x)
    assert_box [-40, -40, 40, 40], turning.box(ID), "a wheel that only changes colour turns within its petals' tips"
    burst = star(points: 8, radius: 60, inner: 24).pulse(to: 1.6).by(:mic, :low).spin(every: 8)
    assert_box [-96, -96, 96, 96], burst.room, "a star that swells with a value turns within its largest tips"
  end

  def test_a_turned_room_is_no_bigger_than_the_circle_its_part_reaches
    turn = Asobi::Affine.rotate(30)
    grow = circle(10).pulse(to: 2)
    assert_box [-20, -20, 20, 20], grow.rotate(30).room, "a moving part turned in a picture put together"
    assert_box [-20, -20, 20, 20], grow.by(:mic).box(turn), "a reacting picture turned"
    corners = Asobi::Box.around([[-20, -20], [20, -20], [20, 20], [-20, 20]].map { turn.apply(*_1) })
    assert_box corners.to_a.then { |x, y, w, h| [x, y, x + w, y + h] }, square(20).pulse(to: 2).rotate(30).room,
               "a square's corners do get there"
    centre = 67.5 / Math.sqrt(2) # the room's centre, (67.5, 0), turned 45 degrees
    moved = dot.pulse(to: 2).move(right: 50).rotate(45).room
    assert_box [centre - 12.5, centre - 12.5, centre + 12.5, centre + 12.5], moved,
               "the circle is round the centre of the room, wherever that goes"
  end

  def test_each_picture_of_a_moving_group_turns_within_its_own_reach
    grow = row.pulse(to: 2)
    reaches = row.items.map { |item| 2 * Math.hypot(item.box(ID).cx, item.box(ID).cy) + 8 }
    grow.spin.item_rooms.zip(reaches).each { |room, r| assert_box [-r, -r, r, r], room, "each circle, grown, turned" }
    assert_equal [8.0] * 4, row.pulse(to: 2).one_by_one.item_reaches, "one by one: around each circle's own centre"
    turn = Asobi::Affine.rotate(30)
    pieces = Asobi::Room.make(grow, grow.at(0)).many.items
    pieces.each_with_index do |piece, i|
      room = grow.item_rooms[i]
      x, y = turn.apply(room.cx, room.cy)
      r = grow.item_reaches[i]
      assert_box [x - r, y - r, x + r, y + r], piece.box(turn), "a piece of the group turned"
    end
  end

  def test_clock_parts_turn_within_the_same_reach
    turn = Asobi::Affine.rotate(30)
    [circle(10).pulse(to: 2), dot.pulse(to: 2).spin, star.shift_color(:red, :blue), square(20).pulse(to: 2),
     dot.orbit(radius: 10).sway(by: 20), rect(6, 40).pulse(height: 4), circle(10).pulse(width: 0.5, height: 3).spin(every: 3),
     dot.sway(by: 20, ease: :snap).spin(ease: :bounce)].each do |motion|
      part = Asobi::Clock.of(motion)
      assert_box [motion.room.x0, motion.room.y0, motion.room.x1, motion.room.y1], part.room, motion.plan.is
      expected = Asobi::Room.make(motion, motion.at(0)).box(turn)
      assert_box [expected.x0, expected.y0, expected.x1, expected.y1], part.box(turn), motion.plan.is
      assert_in_delta motion.room_reach, Asobi::Clock.reach_of(part), 1e-9, motion.plan.is
    end
  end

  def test_a_room_covers_every_moment_of_the_loop
    motions = {
      "sway" => square(8).move(right: 20).sway(by: 30),
      "pulse.spin" => dot.pulse(to: 2).spin(every: 3),
      "one_by_one" => row.spin.pulse(to: 2).one_by_one,
      "animate" => star.animate(2) { |s, t| s.rotate(t * 90).scale(1 + t) },
      "trail" => dot.orbit(radius: 20).trail,
      "together" => [dot.spin, square(5).bounce].to_art,
      "eased sway" => square(8).move(right: 20).sway(by: 30, ease: :bounce),
      "pulse from its foot, turned" => rect(6, 40).pulse(height: 4, from: :bottom).spin(every: 3),
      "pulse from a moving room" => dot.spin(every: 3).pulse(height: 2, from: :top),
      "pulse one_by_one" => rect(4, 20).repeat(3).in_row(gap: 2).pulse(height: 3, from: :bottom, ease: :bounce).one_by_one
    }
    motions.each do |name, motion|
      room = motion.room
      120.times do |i|
        box = motion.at(motion.every * i / 120.0).box(ID)
        assert box.x0 >= room.x0 - 1e-9 && box.y0 >= room.y0 - 1e-9 && box.x1 <= room.x1 + 1e-9 && box.y1 <= room.y1 + 1e-9,
               "#{name} at #{i}/120: #{box.to_a} outside #{room.to_a}"
      end
    end
  end

  def test_a_value_reaction_takes_only_the_way_out
    swing = square(10).move(right: 20).sway(by: 30)
    out = swing.by(:mouse_x).box(ID)
    whole = swing.when_clicked.box(ID)
    assert_equal swing.room(:peak), out
    assert_equal swing.room, whole
    assert_in_delta(-5.0, out.y0, 0.01, "a value turns the square one way only: its top stays where it was")
    assert_operator out.height, :<, whole.height - 10
    assert out.x0 >= whole.x0 && out.x1 <= whole.x1 && out.y0 >= whole.y0 && out.y1 <= whole.y1
  end

  # --- stage 5's words (DESIGN.md section 16, "⑤ の細部") --------------------------

  # No ease goes outside 0 to 1, so the rooms, the reaches and scale_bound
  # are the same with any ease.
  def test_an_ease_changes_no_room
    words = { spin: {}, pulse: { to: 2 }, sway: { by: 30 }, orbit: { radius: 20 }, fade: {}, flash: {}, bounce: { height: 20 },
              drift: { right: 30, down: 10 }, shift_color: {} }
    [dot, square(8).move(right: 20), row].each do |picture|
      words.each do |word, options|
        plain = picture.public_send(word, **options)
        Asobi::Ease::NAMES.each do |ease|
          eased = picture.public_send(word, **options, ease:)
          said = "#{word} #{ease} on #{picture.inspect}"
          assert_equal plain.room, eased.room, said
          assert_equal plain.room(:peak), eased.room(:peak), said
          assert_equal [plain.room_reach, plain.scale_bound, plain.item_rooms],
                       [eased.room_reach, eased.scale_bound, eased.item_rooms], said
          assert_equal plain.spin(every: 3).room, eased.spin(every: 3).room, said
          assert_equal Asobi::Clock.of(plain).box(ID), Asobi::Clock.of(eased).box(ID), said
        end
      end
    end
  end

  # A pulse across and down takes its box and the box grown (w, h) times
  # about its point; its reach is worked out at both ends.
  def test_a_pulse_across_and_down_takes_its_box_grown_about_its_point
    bar = rect(6, 40)
    assert_box [-3, -140, 3, 20], bar.pulse(height: 4, from: :bottom).room, "up from its foot"
    assert_box [-3, -80, 3, 80], bar.pulse(height: 4).room, "about the origin"
    assert_box [-6, -20, 6, 20], bar.pulse(width: 2).room
    assert_box [-3, -20, 9, 20], bar.pulse(width: 2, from: :left).room
    assert_box [-3, -20, 3, 60], bar.pulse(to: 0.5, height: 2, from: :top).room, "both ends: narrower and taller"
    assert_box [5, -14, 27, 6], dot.pulse(to: 2, from: [3, 4]).room, "about a point"
    assert_box [-15, -15, 15, 45], dot.spin(every: 3).pulse(height: 2, from: :top).room, "from its room's top"
    bars = rect(4, 20).repeat(3).in_row(gap: 2)
    rooms = bars.pulse(height: 3, from: :bottom).one_by_one.item_rooms
    bars.items.zip(rooms).each do |item, room|
      b = item.box(ID)
      assert_box [b.x0, b.y1 - 60, b.x1, b.y1], room, "one by one, each from its own foot"
    end
    assert_equal [4.0, 1.0, 2.0, 3.0], [bar.pulse(height: 4), bar.pulse(to: 0.5), bar.pulse(to: 2, height: 0.5),
                                        bar.pulse(width: 3, from: :left)].map(&:scale_bound)
    tall = circle(10).pulse(height: 3, from: :bottom)
    assert_box [-10, -50, 10, 10], tall.room
    assert_in_delta 30, tall.room_reach, 1e-9, "the ellipse at its tallest reaches 30 from the room's centre, as the circle"
    assert_box [-50, -50, 50, 50], tall.spin.room, "turned: 20 to the room's centre, and 30"
    assert_in_delta 20, circle(10).pulse(to: 2, from: :bottom).room_reach, 1e-9
    [bar.pulse(height: 4, from: :bottom), tall, dot.pulse(to: 2, from: [3, 4]), bars.pulse(height: 3, from: :bottom),
     dot.spin(every: 3).pulse(height: 2, from: :top)].each do |motion|
      assert_box motion.room.to_a.then { |x, y, w, h| [x, y, x + w, y + h] }, Asobi::Clock.of(motion).box(ID), motion.plan.params
    end
  end

  # --- D11: parts placed by their rooms ------------------------------------------

  def test_moving_parts_are_placed_by_their_rooms_at_every_moment
    art = [circle(10).pulse(to: 2), square(20)].to_art
    places = [0.0, 0.25, 0.5, 0.75].map { |t| art.at(t).items.last.box(ID) }
    assert_equal 1, places.uniq.size, "the square does not move while the circle pulses"
  end

  def test_a_moment_with_nothing_held_is_the_picture_at_that_time
    nothing = {}.compare_by_identity
    [dot.spin.pulse, [dot.spin, square(5)].to_art, dot.orbit(radius: 9).trail, row.bounce.one_by_one].each do |motion|
      [0.0, 0.3, 1.7].each { |t| assert_equal motion.at(t), Asobi::Room.resolve(motion.moment(t, nothing)) }
    end
  end

  # --- clock parts ---------------------------------------------------------------

  def test_a_word_becomes_a_word_part_with_its_numbers_and_room
    motion = dot.spin(every: 3, clockwise: false)
    word = Asobi::Clock.of(motion)
    assert_instance_of Asobi::Clock::Word, word
    assert_equal ["spin", 3.0, 0.0, nil, { clockwise: false }], [word.is, word.every, word.delay, word.peak, word.params]
    assert_equal dot, word.child
    assert_box motion.room.to_a.then { |x, y, w, h| [x, y, x + w, y + h] }, word.room
    assert_equal word.room, word.box(ID)
  end

  def test_shift_color_paints_its_picture_with_the_shift_colour
    word = Asobi::Clock.of(dot.shift_color(:navy, :gold, every: 2))
    assert_equal({ from: "navy", to: "gold" }, word.params)
    assert_equal Asobi::Clock::SHIFT, word.child.art.style[:fill]
  end

  def test_words_on_a_moving_part_reach_it_as_they_reached_its_picture
    painted = Asobi::Clock.of(dot.spin.colored(:red))
    assert_equal "spin", painted.is, "one colour goes inside"
    assert_equal "red", painted.child.art.style[:fill]
    glowing = Asobi::Clock.of(dot.spin.glowing(3))
    assert_instance_of Asobi::Styled, glowing, "an effect stays outside"
    assert_equal "spin", glowing.art.is
    sheet = Asobi::Clock.of(petal.spin.colored(from: :red, to: :blue))
    assert_kind_of Asobi::Gradient, sheet.style[:fill], "a gradient is one sheet over the room"
    assert_equal "spin", sheet.items.first.is
    covered = Asobi::Clock.of(dot.shift_color(:navy, :gold).colored(:red))
    assert_equal dot.colored(:red), covered, "a colour over shift_color leaves no word"
  end

  def test_one_by_one_gives_each_picture_its_own_delay
    tree = Asobi::Clock.of(row.pulse(every: 2).one_by_one)
    assert_equal [0.0, 0.5, 1.0, 1.5], tree.items.map { _1.art.delay }
    assert(tree.items.all? { _1.art.is == "pulse" })
  end

  def test_a_trail_draws_its_picture_once_and_copies_it_earlier
    tree = Asobi::Clock.of(dot.orbit(radius: 20).trail(count: 3, gap: 0.1))
    *copies, shared = tree.items
    assert_kind_of Asobi::Shared, shared
    assert_equal [0.1, 0.3, 0.5], copies.map { _1.style[:opacity] }
    copies.zip([0.3, 0.2, 0.1]).each do |copy, seconds|
      assert_instance_of Asobi::Clock::Later, copy.art
      assert_in_delta seconds, copy.art.seconds, 1e-12
      assert_same shared, copy.art.child
    end
  end

  def test_animate_on_a_moving_picture_keeps_it_in_a_hole_on_its_own_clock
    tree = Asobi::Clock.of(star.spin(every: 7).animate(4) { |s, t| s.scale(1 + t) })
    assert_instance_of Asobi::Clock::Frames, tree
    assert_equal [4.0, 240], [tree.every, tree.count], "the frames count the block's own 4 seconds, not 28"
    assert_equal ["spin", 7.0], [tree.child.is, tree.child.every]
    assert_equal Asobi::Transformed.new(Asobi::Clock::Hole.new, Asobi::Affine.scale(1.25)), tree.frame.call(60, 240)
  end

  # A look that changes what is in the picture (its own colour, one for each
  # picture, one for all) cannot go round a hole: each frame has the moving
  # picture itself, so changed, still on the page clock. (0.5.0 made frames
  # of the pictures at each moment: a click on the block then turned the
  # star, too, which stood still until it.)
  def test_a_block_that_paints_a_moving_picture_again_leaves_it_on_its_own_clock
    {
      "a colour of its own" => [star.colored(:gold), ->(s, _) { s.colored(:red) }],
      "all of them" => [star, ->(s, t) { s.move(up: 10 * t).colored(:red, all: true) }],
      "one for each" => [row, ->(s, _) { s.colored(:red, :blue) }],
      "in the middle of it" => [[star.colored(:gold), circle(3)].to_art, ->(s, t) { t < 0.5 ? s : s.colored(:red, all: true) }],
      "after the block" => [star.colored(:gold), ->(s, t) { s.move(up: 10 * t) }, ->(m) { m.colored(:red) }],
      "all, after it" => [star, ->(s, t) { s.move(up: 10 * t) }, ->(m) { m.colored(:red, all: true) }],
      "one each, after it" => [row, ->(s, t) { s.move(up: 10 * t) }, ->(m) { m.colored(:red, :blue) }]
    }.each do |name, (picture, look, after)|
      motion = picture.spin(every: 7).animate(2, &look)
      motion = after.call(motion) if after
      tree = Asobi::Clock.of(motion.when_clicked)
      frames = tree.child
      assert_equal [Asobi::Clock::React, Asobi::Clock::Frames, 2.0, 120], [tree.class, frames.class, frames.every, frames.count], name
      assert_nil frames.child, name
      plan = motion.when_clicked.plan
      [[0.0, 0.0], [1.3, 0.0], [3.1, 0.6], [6.0, 0.95]].each do |t, d|
        expected = Asobi::Room.resolve(plan.source.moment(t, Asobi::Motion.resting(plan), d))
        assert_same_drawing expected, Asobi::Clock.at(tree, t, d), "#{name} at #{t}, clicked #{d}"
        assert_same_drawing motion.at(t), Asobi::Clock.at(Asobi::Clock.of(motion), t), "#{name} at #{t}"
      end
    end
  end

  # ... also when only a later frame says so, and it runs once a frame.
  def test_a_block_that_paints_a_moving_picture_later_is_made_again_once
    runs = 0
    motion = star.colored(:gold).spin(every: 7).animate(1) do |s, t|
      runs += 1
      t > 0.5 ? s.colored(:red) : s.move(up: t)
    end
    reel = Asobi::Reel.of(motion.when_clicked, renderer: :canvas)
    assert_operator runs, :<=, 2 * 60 + 2, "the hole, then the picture itself"
    assert_equal %w[react frames], [reel["scene"][0], reel["scene"][2][0]]
    assert_includes Asobi::Reel.json(reel["frames"]), '["word",{"is":"spin","every":7'
  end

  # A look on a look: the second one is for the picture in the hole too, not
  # only for the look the first one put around it. (Until 0.5.0 Canvas drew
  # the first of these in gold, not in red.)
  def test_a_second_look_in_a_block_is_on_the_moving_picture_as_the_first_is
    flower = petal(20, 9).repeat(6).in_fan
    {
      "a colour after a line" => [flower.colored(:gold), ->(f) { f.stroke(:white, width: 2).colored(:red) }],
      "a line after an opacity" => [flower.outlined(:gold), ->(f) { f.opacity(0.5).outlined(:red, width: 3) }],
      "an opacity after a colour" => [flower.opacity(0.5), ->(f) { f.colored(:red).opacity(0.3) }],
      "a glow after a colour" => [flower.glowing(5), ->(f) { f.colored(:red).glowing(3) }],
      "a colour each after a line" => [flower, ->(f) { f.stroke(:white).colored(:red, :blue, all: true) }],
      "one by one" => [flower.colored(:gold), ->(f) { f.stroke(:white).colored(:red) }, :one_by_one]
    }.each do |name, (picture, look, *after)|
      motion = after.empty? ? picture.spin : picture
      motion = after.reduce(motion.animate(1) { |f, t| look.call(f).move(right: t * 10) }) { |made, word| made.public_send(word) }
      tree = Asobi::Clock.of(motion)
      [0.0, 0.3, 0.7].each { |t| assert_same_drawing motion.at(t), Asobi::Clock.at(tree, t), "#{name} at #{t}" }
    end
    tree = Asobi::Clock.of(flower.spin.animate(1) { |f, t| f.colored(:red).stroke(:white, width: 1 + t).colored(:blue) })
    assert_equal "spin", tree.child.is, "where the picture has no look of its own it stays in its hole"
    assert_equal({ fill: "blue", stroke: "white", stroke_width: 1.0 }, tree.frame.call(0, 60).style)
  end

  # A bounce goes up, whatever the ring that it is on does. (Until 0.6.0 Canvas
  # turned the way it goes with the ring, and made it longer in a pulse.)
  def test_one_by_one_moves_the_same_way_on_a_group_that_turns_or_grows
    ring = circle(3).repeat(5).in_ring(20)
    bars = rect(4, 16).repeat(3).in_row(gap: 9)
    {
      "bounce" => ring.spin.bounce, "drift" => ring.sway.drift(right: 9), "orbit" => ring.pulse(to: 2).orbit(9),
      "stretched" => bars.pulse(height: 2, from: :bottom).bounce, "glow" => ring.glowing(4).spin.bounce,
      "glow that grows" => ring.glowing(4).pulse.bounce, "shadow" => ring.shadowed(4).spin.bounce,
      "gradient" => ring.colored(from: :red, to: :blue).pulse.bounce, "colours" => ring.shift_color(:red, :blue).spin.bounce,
      "fade between" => ring.spin.fade.pulse.bounce, "turned after a stretch" => bars.pulse(height: 2).spin
    }.each do |name, motion|
      motion = motion.one_by_one
      tree = Asobi::Clock.of(motion)
      [0.0, 0.3, 0.7, 1.9].each { |t| assert_same_drawing motion.at(t), Asobi::Clock.at(tree, t), "#{name} at #{t}" }
    end
    # a click plays the bounce, and the ring turns on
    tree = Asobi::Clock.of(ring.spin.bounce.one_by_one.when_clicked)
    assert_equal ["click", 5], [tree.turn, tree.child.size]
    assert_equal %w[bounce spin], [tree.child.items[0].is, tree.child.items[0].child.is]
  end

  # A colour for each copy of a trail, on a picture that has one already. (Until
  # 0.6.0 Canvas kept the first: the .svg was red and blue, the browser gold.)
  def test_a_colour_for_each_copy_of_a_trail_takes_the_place_of_its_own
    gold = star.colored(:gold)
    {
      "turning" => gold.spin, "a line" => star.outlined(:navy, width: 3).spin, "a group" => star.repeat(3).in_row.colored(:gold).spin,
      "a colour that goes round" => gold.shift_color(:red, :blue), "a block" => gold.animate(1) { |s, t| s.rotate(t * 72) },
      "a trail of a trail" => gold.spin.trail(count: 2).colored(:navy, :green)
    }.each do |name, motion|
      copies = motion.trail(count: 4).colored(:red, :blue)
      tree = Asobi::Clock.of(copies)
      [0.0, 0.3].each { |t| assert_same_drawing copies.at(t), Asobi::Clock.at(tree, t), "#{name} at #{t}" }
    end
    # two colours, two pictures: the copies in one colour share theirs
    assert_equal 2, Asobi::Reel.of(gold.spin.trail(count: 8).colored(:red, :blue), renderer: :canvas)["shared"].size
  end

  # (Until 0.5.0 Canvas drew both stars in red.)
  def test_one_animated_picture_in_two_colours_each_with_a_glow
    turning = star.animate(1) { |s, t| s.rotate(t * 72) }
    pair = turning.colored(:red).glowing(3) + turning.colored(:blue).move(right: 50).glowing(3)
    tree = Asobi::Clock.of(pair)
    [0.0, 0.4].each { |t| assert_same_drawing pair.at(t), Asobi::Clock.at(tree, t), "at #{t}" }
  end

  # (Until 0.5.0 Canvas drew both glows.)
  def test_the_same_effect_again_takes_the_place_of_the_one_a_moving_group_has
    flower = petal(20, 9).repeat(6).in_fan
    # (a glow around a blurred picture is a look of its own there, around the moving part)
    apart = ->(node) { drawing(node).map { |*place, look| [place, look[:effects].flat_map(&:to_a).sort_by(&:first)] } }
    [flower.glowing(5).spin.glowing(3), flower.glowing(5).blurred(1).spin.animate(1) { |f, t| f.glowing(3 + t) }].each do |motion|
      tree = Asobi::Clock.of(motion)
      [0.0, 0.5].each { |t| assert close?(apart.(motion.at(t)), apart.(Asobi::Clock.at(tree, t))), "at #{t}" }
    end
  end

  def test_one_by_one_of_an_animate_block_shares_one_table_of_frames
    tree = Asobi::Clock.of(row.animate(2) { |pic, t| pic.scale(1 + t) }.one_by_one)
    parts = tree.items.map(&:art)
    assert(parts.all?(Asobi::Clock::Frames))
    assert_equal [0.0, 0.5, 1.0, 1.5], parts.map(&:delay)
    refute_nil parts.first.key
    assert_equal 1, parts.map { _1.key.object_id }.uniq.size
    assert_equal 1, parts.map { _1.frame.call(30, 120) }.uniq.size, "frame i is the same for every part"
    assert_equal circle(4), parts.first.child
  end

  def test_one_by_one_of_a_block_that_draws_random_numbers_is_frames_of_the_whole_group
    dots = circle(1).repeat(3)
    motion = row.animate(2) { |pic, t| [pic.scale(1 + t), dots.scattered(10)].to_art }.one_by_one
    tree = Asobi::Clock.of(motion)
    assert_instance_of Asobi::Clock::Frames, tree, "at(t) draws the pictures one after another from one seed"
    [0.0, 0.5, 1.25].each { |t| assert_same_drawing motion.at(t), Asobi::Clock.at(tree, t), "at #{t}" }
  end

  def test_parts_changed_in_different_ways_stop_sharing_a_table
    motion = row.animate(2) { |pic, t| pic.scale(1 + t) }.one_by_one
    one = Asobi::Clock.of(motion.colored(:red)).items.map(&:art)
    assert_equal 1, one.map(&:key).uniq.size, "one colour for all: still one table"
    two = Asobi::Clock.of(motion.colored(:red, :blue)).items.map(&:art)
    assert_equal 2, two.map(&:key).uniq.size, "a colour each: a table for each colour"
    two.each_with_index do |part, i|
      assert_equal two[i % 2].key, part.key
      assert_equal two[i % 2].frame.call(30, 120), part.frame.call(30, 120)
    end
    [0.0, 0.7].each { |t| assert_same_drawing motion.colored(:red, :blue).at(t), Asobi::Clock.at(Asobi::Clock.of(motion.colored(:red, :blue)), t) }
  end

  # A part changed one way, and changed another way first, then that way:
  # two different parts.
  def test_a_part_changed_twice_is_not_the_part_changed_once
    flag = (circle(3).colored(:green) + square(2)).animate(2) { |p, t| p.move(right: 10 * t) }
    once = flag.colored(:blue)
    twice = flag.colored(:red, all: true).colored(:blue)
    [once + twice.move(down: 20), twice + once.move(down: 20)].each_with_index do |both, i|
      [0.0, 0.7].each { |t| assert_same_drawing both.at(t), Asobi::Clock.at(Asobi::Clock.of(both), t), "#{i} at #{t}" }
    end
  end

  def test_frames_side_by_side_become_one_part
    cells = Array.new(5) { |i| circle(3).move(right: i * 10).animate(2) { |s, t| s.scale(1 + t) } }
    tree = Asobi::Clock.of(cells.to_art)
    assert_instance_of Asobi::Clock::Frames, tree
    assert_equal 120, tree.count
    assert_equal 5, tree.frame.call(0, 120).items.size
    [0.0, 0.5, 1.25].each { |t| assert_same_drawing cells.to_art.at(t), Asobi::Clock.at(tree, t), "at #{t}" }
  end

  # Copies of frames side by side (the same parts, each copy under its own
  # move, turn or size, and a look around the whole copy) share one frames
  # part, each copy that part under its own transform (DESIGN.md section
  # 16, 型紙とまとめ). The group's block runs again for each copy: the
  # parts it changes the same way are the same parts (Clock.each_frame).
  def test_copies_of_frames_side_by_side_share_one_part
    cells = Array.new(5) { |i| circle(3).move(right: i * 10).animate(2) { |s, t| s.scale(1 + t) } }.to_art
    picture = cells.scale(2).opacity(0.5) + cells.rotate(30).move(right: 7) + cells
    tree = Asobi::Clock.of(picture)
    parts = frames_parts(tree)
    assert_equal [3, 1], [parts.size, parts.uniq(&:object_id).size], "one frames part, drawn 3 times"
    assert_equal 5, parts.first.frame.call(0, 120).items.size
    [0.0, 0.5, 1.25].each { |t| assert_same_drawing picture.at(t), Asobi::Clock.at(tree, t), "at #{t}" }
  end

  # A run of frames side by side never holds the same part twice: a copy of
  # it is that part again, under its own transform, not one more picture
  # in each of its frames.
  def test_a_part_and_its_copies_side_by_side_stay_one_part
    dot = circle(2).animate(1) { |c, t| c.move(right: 10 * t) }
    row = [dot, dot.move(right: 10), dot.scale(2)].to_art
    tree = Asobi::Clock.of(row)
    parts = frames_parts(tree)
    assert_equal [3, 1], [parts.size, parts.uniq(&:object_id).size]
    refute_kind_of Asobi::Many, parts.first.frame.call(0, 60), "the dot's own frames"
    [0.0, 0.4].each { |t| assert_same_drawing row.at(t), Asobi::Clock.at(tree, t), "at #{t}" }
    other = [dot, circle(2).animate(1) { |c, t| c.move(right: 10 * t) }].to_art
    assert_equal 1, frames_parts(Asobi::Clock.of(other)).size, "two parts alike, not the same: one frames part"
  end

  # A turned copy keeps the box it had with frames of its own: each of its
  # parts turned (D11), not the corners of the shared part's room turned.
  # A turned copy that took more room would make the view bigger than
  # renderer: :svg's.
  def test_a_turned_copy_keeps_the_box_of_its_parts
    cells = lambda do
      Array.new(4) { |i| rect(1, 3 + i).move(right: i * 4).animate(2) { |s, t| s.scale(height: 1 + t) } }.to_art
    end
    group = cells.call
    [[30, 0], [40, 9], [-75, -4]].each do |angle, right|
      copies = Asobi::Clock.of(group + group.rotate(angle).move(right:))
      apart = Asobi::Clock.of(group + cells.call.rotate(angle).move(right:))
      assert_equal [2, 1], [frames_parts(copies).size, frames_parts(copies).uniq(&:object_id).size], "turned #{angle}"
      assert_equal 1, frames_parts(apart).size, "parts alike, not the same: one frames part (#{angle})"
      expected = apart.box(Asobi::IDENTITY)
      found = copies.box(Asobi::IDENTITY)
      %i[x0 y0 x1 y1].each do |side|
        assert_in_delta expected.public_send(side), found.public_send(side), 1e-9, "#{side}, turned #{angle}"
      end
    end
  end

  def test_frames_asked_for_after_clock_of_are_the_same_each_time
    cells = Array.new(3) { |i| circle(3).move(right: i * 10).animate(2) { |s, t| s.scale(1 + t) } }
    merged = Asobi::Clock.of(cells.to_art)
    live = Asobi::Clock.of(star.spin(every: 7).animate(4) { |s, t| s.scale(1 + t) })
    [[merged, 7], [live, 100]].each do |frames, i|
      first = frames.frame.call(i, frames.count)
      assert_equal first, frames.frame.call(i, frames.count), "made again, not kept: the same picture"
    end
  end

  # A step of your block that a clock part cannot keep, met only in a
  # later frame than the first: the part is what it would be if the first
  # frame had it.
  def test_a_step_no_rule_keeps_may_come_in_a_later_frame
    pair = circle(2) + square(3)
    shaded = circle(2).repeat(3).in_row.colored(from: :red, to: :blue)
    late = ->(before, after) { ->(p, t) { t < 0.6 ? before.(p, t) : after.(p, t) } }
    move = ->(p, t) { p.move(right: 10 * t) }
    {
      "paints it again" => [pair.colored(:red).spin(every: 2), ->(p, _t) { p.colored(:blue) }],
      "spreads a gradient again" => [shaded.pulse(every: 2), ->(p, _t) { p.scale(width: 2) }],
      "looks inside" => [pair.spin(every: 2), ->(p, _t) { p.items.first }],
      "looks inside, another loop" => [pair.spin(every: 3), ->(p, _t) { p.items.first }]
    }.each do |name, (picture, step)|
      motion = picture.animate(2, &late.(move, step))
      room = picture.animate(2, &late.(move, step)).room
      tree = Asobi::Clock.of(motion)
      assert_instance_of Asobi::Clock::Frames, tree, name
      assert_nil tree.child, "#{name}: no hole"
      assert_equal (motion.every * 60).round, tree.count, name
      assert_box [room.x0, room.y0, room.x1, room.y1], tree.box(ID), name
      [0.0, 0.5, 1.5, 3.7].each { |t| assert_same_drawing motion.at(t), Asobi::Clock.at(tree, t), "#{name} at #{t}" }
    end
  end

  # The room of frames your block looks inside of is that of the pictures
  # of the whole loop, and of no others, also when only a later frame says
  # so (the moments of the block's own loop are others then).
  def test_the_room_of_a_look_inside_is_that_of_every_picture
    pair = [circle(2).move(right: 3), square(3)].to_art
    [0.0, 0.6].each do |from|
      sizes = []
      motion = pair.spin(every: 1.01).animate(0.505) do |c, t|
        sizes << ((t - 0.6).abs < 1e-9 ? 90 : 1 + (30 * t))
        t < from ? c : [c.items.first, circle(sizes.last)].to_art
      end
      room = motion.room
      assert_equal from.positive?, sizes.include?(90), "the first frame that looks inside is not one of the whole loop's"
      boxes = Array.new(61) { |i| motion.at(1.01 * i / 61).box(ID) }
      assert_equal Asobi::Box.union(boxes), room, "from #{from}"
    end
  end

  # A look inside a moving part is noticed by the words around it too, when
  # the build is the first to measure its room: they are then frames of the
  # whole picture, and the room is that of the very pictures. The numbers
  # are 0.4's, also after a preview.
  def test_a_look_inside_a_moving_part_and_the_words_around_it
    both = [circle(1).move(right: 10), circle(1)].to_art
    pair = -> { both.spin(every: 4) }
    sheet = -> { both.colored(from: :red, to: :blue).drift(right: 3, every: 1) }
    steps = { always: ->(c, _t) { c.items.first }, late: ->(c, t) { t > 0.5 ? c.items.first : c } }
    over = ->(a) { a.animate(1) { |c, t| c.rotate(30 * t).move(right: t) } }
    words = {
      turned: ->(a) { a.rotate(30, around: :center) },
      scaled: ->(a) { a.scale(2, from: :top) },
      beside: ->(a) { a.beside(circle(2)) },
      put: ->(a) { a + circle(2) },
      moved: ->(a) { a.animate(1) { |c, t| c.rotate(30, around: :center).move(right: t) } },
      moved_apart: ->(a) { over.(a).spin(every: 2) },
      moved_turned: ->(a) { over.(a).rotate(30, around: :center) },
      # (0.25 seconds of its own never come to the late look: the part under it tells)
      moved_put: ->(a) { a.animate(0.25) { |c, t| c.rotate(30 * t).move(right: t) } + circle(2) },
      apart: ->(a) { a.spin(every: 2) },
      # (what is drawn as frames for another reason than a look of its own, and a block over that)
      mirrored: ->(a) { a.drift(right: 4, every: 1).mirror.animate(1) { |c, t| c.rotate(90 * t, around: :center) } },
      sheet: ->(a) { a.spin(every: 1).animate(1) { |c, t| c.scale(1 + t) } }
    }
    turned = [-7.464, -7.464, 14.928, 14.928]
    {
      %i[always turned] => [[-6, -6, 12, 12], "frames", "frames"],
      %i[always scaled] => [[-10, -6, 20, 20], "frames", "place"],
      %i[always beside] => [[-8, -6, 16, 12], "frames", "frames"],
      %i[always put] => [[-6, -6, 12, 12], "frames", "group"],
      %i[always moved] => [[-5.598, -6, 12.333, 12], "frames", "frames"],
      %i[always moved_apart] => [[-8.239, -8.239, 16.478, 16.478], "word", "word"],
      %i[always moved_turned] => [[-5.545, -5.956, 12.06, 12.019], "frames", "frames"],
      %i[always apart] => [[-7.657, -7.657, 15.314, 15.314], "word", "word"],
      %i[always mirrored] => [[-9.349, -7.756, 15.349, 15.338], "frames", "frames"],
      %i[always sheet] => [[-9.885, -5.464, 14.177, 12.879], "frames", "frames"],
      %i[late turned] => [turned, "frames", "place"],
      %i[late scaled] => [[-10, -6, 20, 20], "frames", "place"],
      %i[late beside] => [[-8, -6, 16, 12], "frames", "frames"],
      %i[late put] => [[-6, -6, 12, 12], "frames", "group"],
      %i[late moved] => [[-5.598, -6, 12.333, 12], "frames", "frames"],
      %i[late moved_apart] => [[-8.239, -8.239, 16.478, 16.478], "word", "word"],
      %i[late moved_turned] => [[-7.411, -7.661, 15.61, 15.322], "frames", "frames"],
      %i[late moved_put] => [[-6.482, -7.41, 14.825, 14.819], "frames", "group"],
      %i[late apart] => [[-7.657, -7.657, 15.314, 15.314], "word", "word"],
      %i[late mirrored] => [[-9.454, -7.454, 15.454, 15.442], "frames", "frames"],
      %i[late sheet] => [[-12.5, -5.464, 18.619, 14.928], "frames", "frames"]
    }.each do |(step, word), (view, alone, known)|
      make = -> { (word == :sheet ? sheet : pair).call.animate(1, &steps[step]) }
      reel = Asobi::Reel.of(words[word].(make.call), renderer: :canvas)
      assert_equal [view, alone], [reel["view"], reel["scene"].first], "#{step} #{word}"
      part = make.call.tap(&:room)
      reel = Asobi::Reel.of(words[word].(part), renderer: :canvas)
      assert_equal [view, known], [reel["view"], reel["scene"].first], "#{step} #{word}, the room known"
      picture = words[word].(make.call)
      Asobi::Reel.preview(picture, renderer: :canvas)
      assert_equal view, Asobi::Reel.of(picture, renderer: :canvas)["view"], "#{step} #{word}, after a preview"
    end
  end

  # Two steps that look inside, one over the other, and a kaleidoscope,
  # which measures its picture where it is written: whether it is one
  # picture in every slice or frames of them all is as in 0.4, whatever the
  # frames of the outer step do.
  def test_looks_inside_one_over_the_other
    steps = {
      always: ->(c, _t) { c.items.first },
      early: ->(c, t) { t < 0.5 && c.respond_to?(:items) ? c.items.first : c },
      late: ->(c, t) { t > 0.5 && c.respond_to?(:items) ? c.items.first : c }
    }
    {
      %i[late early] => [[-7.464, -7.4, 14.928, 14.8], "tiles"],
      %i[always late] => [[-6, -6, 12, 12], "frames"],
      %i[early late] => [[-6, -6, 12, 12], "frames"]
    }.each do |(inner, outer), expected|
      make = lambda do
        turning = [circle(1).move(right: 10), circle(1)].to_art.spin(every: 4).animate(1, &steps[inner]).spin(every: 1)
        turning.animate(0.5, &steps[outer]).kaleidoscope(6)
      end
      reel = Asobi::Reel.of(make.call, renderer: :canvas)
      assert_equal expected, [reel["view"], reel["scene"].first], "#{inner}, then #{outer}"
      Asobi::Reel.preview(picture = make.call, renderer: :canvas)
      reel = Asobi::Reel.of(picture, renderer: :canvas)
      assert_equal expected, [reel["view"], reel["scene"].first], "#{inner}, then #{outer}, after a preview"
    end
  end

  # A part that is painted, made fainter ... still says that a frame of it
  # looks inside: the room of a block over it is that of the very pictures,
  # also when the part's own room was known and nothing else tells.
  def test_a_changed_part_still_looks_inside
    pair = [circle(1).move(right: 10), circle(1)].to_art
    look = ->(c, t) { t > 0.5 ? c.items.first : c }
    {
      "painted" => [->(a) { a.colored(:red) }, 6], "all painted" => [->(a) { a.colored(:red, all: true) }, 6],
      "fainter" => [->(a) { a.opacity(0.5) }, 6], "outlined" => [->(a) { a.outlined(:red, width: 1) }, 6.5],
      "glowing" => [->(a) { a.glowing(1) }, 7.5]
    }.each do |name, (change, far)|
      [true, false].each do |known|
        part = pair.spin(every: 4).animate(1, &look)
        part.room if known
        motion = change.(part).animate(1) { |c, t| c.rotate(90 * t, around: :center) }
        view = Asobi::Reel.of(motion, renderer: :canvas)["view"]
        assert_equal [-far, -far, 2 * far, 2 * far], view, "#{name}#{", its room known" if known}"
      end
    end
  end

  # A look that comes outside the loop of the block that takes it: the
  # room of that part, known before the build, does not tell of it, and by
  # the time a frame does, the block over it has been measured. The build
  # starts again then, and so does the measuring.
  def test_a_room_measured_before_a_late_look_is_measured_again
    late = ->(c, t) { t > 0.5 && c.respond_to?(:items) ? c.items.first : c }
    part = lambda do
      [circle(1).move(right: 10), circle(1)].to_art.spin(every: 4)
                                            .animate(0.5) { |c, t| t > 0.5 ? c : circle(1 + t) }.animate(0.2, &late)
    end
    over = ->(a) { a.animate(0.5) { |c, t| c.rotate(30 * t).move(right: t) } }
    [false, true].each do |known|
      [false, true].each do |preview|
        picture = over.(part.call.tap { _1.room if known })
        Asobi::Reel.preview(picture, renderer: :canvas) if preview
        reel = Asobi::Reel.of(picture, renderer: :canvas)
        assert_equal [-5.455, -6, 12.283, 12], reel["view"], "known: #{known}, preview: #{preview}"
      end
    end
  end

  # Only the part a later frame of which cannot be kept is frames: the
  # words around it are tried again over those, before any of them is given
  # up for it (gold for all cannot go into the part as it was tried first).
  # A preview does not wait for all the frames to know.
  def test_only_the_part_that_cannot_be_kept_is_frames
    runs = 0
    part = [square(2), circle(1).move(right: 5)].to_art.spin(every: 1).animate(0.25) do |c, t|
      runs += 1
      t > 0.7 && c.respond_to?(:items) ? c.items.last : c.move(right: 5 * t)
    end
    picture = part.drift(right: 4, every: 0.25).colored(:gold, all: true)
    part.room
    runs = 0
    Asobi::Reel.preview(picture, renderer: :canvas)
    assert_operator runs, :<, 10
    reel = Asobi::Reel.of(picture, renderer: :canvas)
    assert_equal [-6, -6.121, 19.297, 12.241], reel["view"]
    kind, word, inside = reel["scene"]
    assert_equal %w[word drift frames], [kind, word["is"], inside.first]
  end

  # A row is laid out where it is written, before there is a build: the
  # room of a part is then measured in the frames of the block over it, and
  # a look it takes on the way counts for that block as well. Its own loop
  # (0.25 seconds) never comes to that look.
  def test_a_look_taken_while_a_frame_is_measured
    late = -> { [circle(1).move(right: 10), circle(1)].to_art.spin(every: 4).animate(1) { |c, t| t > 0.5 ? c.items.first : c } }
    over = ->(a) { a.animate(0.25) { |c, t| c.rotate(30 * t).move(right: t) } }
    room = ->(a) { a.room.to_a.map { _1.round(3) } }
    motion = over.(late.call)
    reel = Asobi::Reel.of([motion, circle(1)].to_art.in_row, renderer: :canvas)
    assert_equal [-7.463, -6, 14.926, 12], reel["view"]
    assert_equal [-4.0, -4.0, 8.926, 8.0], room.(motion)
    assert_equal [-4.482, -5.41, 10.825, 10.819], room.(over.(late.call.tap(&:room))), "the room was known: no look on the way"
  end

  # Nobody asks about looks outside Room.watching_bakes: none is noted (it
  # would be found by the next one who does).
  def test_a_look_that_nobody_watches_for_leaves_no_mark
    motion = row.spin.animate(1) { |c, _t| c.items.first }
    motion.room
    motion.at(0.2)
    refute_predicate Asobi::Room, :watched?
    assert_nil Thread.current[Asobi::Room::BAKED]
  end

  # Parts whose frames are kept until a later one cannot be, inside words
  # that need their rooms: the scene is what it was in 0.4.
  def test_a_later_frame_changes_no_room_that_was_asked_for
    many = ->(c, t) { Asobi::Many.of(c).in_column.move(right: 3 * t) }
    {
      "beside, then above" => [
        circle(1).pulse(every: 0.5).animate(0.5) { |c, t| c.beside(circle(1 + t)) }
                 .animate(0.5) { |c, t| t < 0.3 ? c : c.colored(:red) }.above(square(1)),
        [-5.167, -4.467, 10.333, 8.933], ["group", [["move", 0, -0.5, ["frames", 0, 0.5, 0, [-3.167, -1.967, 6.333, 3.933]]]]]
      ],
      "in a kaleidoscope" => [
        circle(1).move(right: 6).animate(0.5, &many).animate(0.25, &many).animate(0.4) { |c, t| c.outlined(:red, width: 1 + t) }.kaleidoscope(6),
        [-5.828, -5.315, 11.656, 10.63], ["tiles", []]
      ]
    }.each do |name, (picture, view, (kind, inside))|
      reel = Asobi::Reel.of(picture, renderer: :canvas)
      assert_equal [view, kind], [reel["view"], reel["scene"].first], name
      assert_equal inside, reel["scene"][1].first(inside.size), name
    end
  end

  # Whoever asks for the room, and when, it is the same: before a build,
  # and after one that made the frames another way.
  def test_a_build_leaves_the_rooms_as_they_are
    grow = ->(c, t) { c.scale(1 + t, from: :bottom) }
    {
      "a picture" => -> { star.animate(2, &grow) },
      "a moving picture" => -> { star.spin(every: 3).animate(2, &grow) },
      "one looked inside of" => -> { (circle(2) + star).spin(every: 3).animate(2) { |c, t| c.items.last.scale(1 + t) } },
      "one put together" => -> { (star.spin + dot.animate(2, &grow)).animate(1) { |c, t| c.rotate(40 * t) } },
      "two blocks" => -> { star.animate(2, &grow).animate(3) { |c, t| c.rotate(90 * t, around: :center) } },
      "one by one" => -> { row.animate(2, &grow).one_by_one }
    }.each do |name, make|
      before = make.call.room
      motion = make.call
      Asobi::Reel.of(motion, renderer: :canvas)
      assert_same_box before, motion.room, name
    end
  end

  # The same for one_by_one, also where it reacts in another picture's frames.
  def test_a_later_frame_may_say_that_one_by_one_shares_no_frames
    late = ->(step) { row.animate(2) { |p, t| t < 0.6 ? p.move(right: 10 * t) : step.(p) }.one_by_one }
    {
      "when it measures its picture, each has frames of its own" => [->(p) { p.move(right: p.bounds.width) }, 4],
      "when it draws random numbers, there are frames of the whole group" => [->(p) { p + circle(1).scattered(5) }, 1]
    }.each do |name, (step, count)|
      motion = late.(step)
      tree = Asobi::Clock.of(motion)
      assert_equal [[nil, nil]] * count, frames_parts(tree).map { [_1.key, _1.child] }, name
      [0.0, 0.5, 1.5].each { |t| assert_same_drawing motion.at(t), Asobi::Clock.at(tree, t), "#{name} at #{t}" }

      reaction = late.(step).when_clicked
      outer = square(9).animate(0.1) { |s, t| s + reaction.move(down: 20 * t) }
      inside = frames_parts(Asobi::Clock.of(outer).frame.call(3, 6))
      assert_equal [[nil, nil, 120]] * count, inside.map { [_1.key, _1.child, _1.count] }, "#{name}, inside a frame"
      whole = Asobi::Clock.of(reaction).child
      inside.zip(frames_parts(whole)) { |a, b| assert_same_drawing b.frame.call(90, 120), a.frame.call(90, 120), name }
    end
  end

  def test_a_step_no_rule_keeps_is_drawn_as_frames_of_the_same_pictures
    motion = row.fade.in_column # a fade on a group, then each picture of it arranged
    tree = Asobi::Clock.of(motion)
    assert_instance_of Asobi::Clock::Frames, tree
    assert_equal (motion.every * 60).round, tree.count
    [0.0, 0.5, 1.25].each { |t| assert_same_drawing motion.at(t), Asobi::Clock.at(tree, t), "at #{t}" }
  end

  # --- gradients on moving pictures (DESIGN.md section 16, "ほかに場所を使う決まり") ---

  def test_a_gradient_on_pictures_with_a_moving_part_is_one_sheet_over_their_rooms
    orbit = dot.orbit(radius: 40, every: 2) # out of the ring
    sheet = Asobi::Gradient.make(:cyan, :deeppink, 30, false)
    room = Asobi::Box.union([ring(30, 2).box(ID), orbit.room])
    together = (ring(30, 2) + orbit).colored(from: :cyan, to: :deeppink, angle: 30)
    assert_sheet together, Asobi::Drawing.gradient(sheet, room).values_at(:x1, :y1, :x2, :y2), "a group"

    lace = petal.spin(every: 2).kaleidoscope(6)
    round = Asobi::Gradient.make(:cyan, :hotpink, 0, true)
    painted = lace.colored(from: :cyan, to: :hotpink, around: true)
    room = Asobi::Box.union([lace.room])
    assert_sheet painted, Asobi::Drawing.gradient(round, room).values_at(:cx, :cy, :r), "one picture"
  end

  def test_a_turn_that_spreads_a_gradient_again_is_drawn_as_frames
    stripes = rect(4, 30).repeat(5).in_row(gap: 2).colored(from: :crimson, to: :gold, angle: 90)
    ring_of_dots = circle(3).repeat(12).in_ring.colored(from: :white, to: :gold, around: true)
    {
      "spin" => stripes.spin(every: 6), "sway" => stripes.sway(by: 20), "inside a moving part" => stripes.pulse.spin(every: 3),
      "clipped" => stripes.spin(every: 6).clipped_by(heart(30)), "radial on dots" => ring_of_dots.spin,
      "turned moving part" => stripes.pulse.rotate(30),
      "stretched" => stripes.pulse(height: 3, from: :bottom), "stretched round" => ring_of_dots.pulse(width: 2)
    }.each do |name, motion|
      tree = Asobi::Clock.of(motion)
      frames = tree
      frames = frames.art while frames.is_a?(Asobi::Styled)
      assert_instance_of Asobi::Clock::Frames, frames, name
      [0.0, 0.7, 2.2].each { |t| assert_same_drawing motion.at(t), Asobi::Clock.at(tree, t), "#{name} at #{t}" }
    end
    reaction = stripes.spin.when_clicked
    tree = Asobi::Clock.of(reaction)
    assert_instance_of Asobi::Clock::Frames, tree.child, "a reaction"
    [0.0, 0.3, 0.9].each { |d| assert_same_drawing reaction.picture_at(d), Asobi::Clock.at(tree, 0.0, d), "a reaction at #{d}" }
    fan = petal(20, 8).repeat(10).in_fan.colored(from: :white, to: :gold, around: true) # within 1.2 % at every turn
    {
      "one picture" => rect(4, 30).colored(from: :crimson, to: :gold).spin, "round" => fan.spin(every: 6),
      "no gradient" => rect(4, 30).repeat(5).in_row.spin, "a pulse" => stripes.pulse, "moved" => stripes.pulse.move(right: 10),
      "a pulse from its foot" => stripes.pulse(to: 2, from: :bottom),
      "one picture stretched" => rect(4, 30).colored(from: :crimson, to: :gold).pulse(height: 3)
    }.each do |name, motion|
      tree = Asobi::Clock.of(motion)
      tree = tree.art while tree.is_a?(Asobi::Transformed)
      assert_instance_of Asobi::Clock::Word, tree, name
    end
  end

  # --- the clock parts draw what at(t) draws ----------------------------------------

  def corpus
    words = text("hi").repeat(3).in_column(align: :left)
    {
      "spin" => dot.spin, "pulse" => dot.pulse(to: 2), "sway" => square(8).sway(by: 30),
      "orbit" => dot.orbit(radius: 20), "fade" => dot.fade, "fade from" => dot.opacity(0.5).fade(from: 0.2, to: 0.9),
      "flash" => dot.flash, "bounce" => dot.bounce, "drift" => dot.drift(right: 30),
      "shift_color" => dot.shift_color(:navy, :gold), "shift_color all" => row.colored(:red).shift_color(:navy, :gold, all: true),
      "nested" => dot.pulse.spin(every: 3), "group" => row.spin, "together" => [dot.spin, square(10), circle(3).pulse(to: 2)].to_art,
      "colored" => dot.spin.colored(:red), "colours" => row.spin.colored(:red, :blue), "outlined" => dot.pulse.outlined(:blue),
      "glowing" => dot.glowing(2).spin.glowing(5), "rotate around" => dot.orbit(radius: 20).rotate(45, around: :center),
      "gradient" => petal.spin.colored(from: :red, to: :blue), "one_by_one" => row.pulse(to: 2).one_by_one,
      "one_by_one moving" => row.spin(every: 3).pulse(to: 2).one_by_one, "trail" => dot.orbit(radius: 20).trail,
      "trail of flash" => dot.flash.trail(count: 3), "animate" => star.animate(2) { |pic, t| pic.rotate(t * 360).scale(1 + t) },
      "animate moving" => star.spin(every: 7).animate(4) { |s, t| s.colored(:red).rotate(t * 90) },
      "animate repaints" => star.colored(:gold).spin(every: 7).animate(4) { |s, t| s.colored(:red).rotate(t * 90) },
      "animate paints a gradient" => star.colored(:gold).spin(every: 7).animate(4) { |s, t| s.colored(from: :red, to: :blue).scale(1 + t) },
      "animate faded" => dot.opacity(0.5).spin(every: 7).animate(4) { |s, t| s.scale(1 + t) }.fade(from: 0.2),
      "animate paints each" => row.spin(every: 7).animate(4) { |s, t| s.colored(:red, :blue).rotate(t * 90) },
      "animate paints all" => [star.colored(:gold), dot].to_art.sway.animate(4) { |s, t| s.colored(t < 2 ? :red : :blue, all: true) },
      "animate looks inside" => row.spin(every: 3).animate(2) { |s, _| Asobi::Many.of(s).items.first },
      "animate random" => star.spin(every: 7).animate(4) { |s, t| [s.rotate(t * 90), circle(1).repeat(3).scattered(9)].to_art },
      "animate one_by_one" => row.animate(2) { |pic, t| pic.colored(:red).scale(1 + t) }.one_by_one,
      "kaleidoscope" => petal.spin(every: 2).kaleidoscope(6), "shift in shift" => dot.shift_color(:red, :blue, every: 3).shift_color(:navy, :gold),
      "pieces" => row.spin.in_column, "beside" => dot.spin.beside(square(10)), "words" => words.pulse.in_column(align: :left),
      "on" => square(30).on(dot.spin), "clip" => square(40).clipped_by(dot.orbit(radius: 10)),
      "scale from" => dot.pulse(to: 2).scale(2, from: :top), "opacity on flash" => dot.flash.opacity(0.5),
      "loops" => [dot.spin(every: 7), square(5).pulse(every: 11)].to_art
    }.merge(fifth_corpus, group_corpus)
  end

  # Groups that a block arranges again, picture by picture: under a look,
  # and pictures that are a group at some moments only.
  def group_corpus
    swaying = row.sway(by: 20, every: 2)
    {
      "a glowing group" => swaying.glowing(3), "a group in a window" => swaying.clipped_by(circle(12)),
      "a group later" => dot.animate(3) { |c, t| t > 0.5 ? c.repeat(3).in_row(gap: 1) : c },
      "a moving group later" => swaying.animate(3) { |c, t| t > 0.5 ? c : circle(1) },
      "a picture away for a while" => dot.animate(3) { |c, t| t > 0.5 ? c.repeat(0) : c },
      "a group away for a while" => swaying.animate(3) { |c, t| t > 0.5 ? c.repeat(0) : c }
    }.to_h { |name, group| ["#{name}, in a ring", group.animate(2) { |c, t| c.in_ring(40).scale(1 + t) }] }
  end

  # Stage 5's words (DESIGN.md section 16, "⑤ の細部"): every ease, three
  # colours or more, and a pulse across, down and from a point.
  def fifth_corpus
    bar = rect(6, 40).move(right: 12)
    bars = rect(4, 20).repeat(4).in_row(gap: 3)
    {
      "spin snap" => dot.spin(every: 2, ease: :snap), "spin bounce back" => dot.spin(clockwise: false, ease: :bounce),
      "spin smooth" => square(8).spin(every: 3, ease: :smooth), "pulse bounce" => dot.pulse(to: 2, ease: :bounce),
      "pulse linear" => dot.pulse(to: 0.5, every: 3, ease: :linear), "sway snap" => square(8).sway(by: 30, ease: :snap),
      "sway bounce" => square(8).sway(by: 30, every: 3, ease: :bounce), "sway linear" => bar.sway(by: 20, ease: :linear),
      "orbit smooth" => dot.orbit(radius: 20, ease: :smooth), "orbit snap" => dot.orbit(radius: 20, every: 3, ease: :snap),
      "fade linear" => dot.fade(ease: :linear), "fade from snap" => dot.opacity(0.5).fade(from: 0.2, to: 0.9, ease: :snap),
      "flash snap" => dot.flash(ease: :snap), "flash smooth" => dot.flash(every: 1.5, from: 0.2, ease: :smooth),
      "bounce bounce" => dot.bounce(ease: :bounce), "bounce snap" => dot.bounce(height: 30, every: 2, ease: :snap),
      "drift snap" => dot.drift(right: 30, ease: :snap), "drift bounce" => dot.drift(down: 20, every: 3, ease: :bounce),
      "shift linear" => dot.shift_color(:navy, :gold, ease: :linear),
      "eased inside" => dot.pulse(ease: :bounce).sway(by: 20, ease: :snap).shift_color(:navy, :gold, ease: :linear),
      # three colours or more
      "three colours" => dot.shift_color(:magenta, :cyan, :gold, every: 3),
      "four colours snap" => row.colored(:red).shift_color(:red, :lime, :blue, :gold, ease: :snap, all: true),
      "colours inside" => dot.sway(by: 20, ease: :bounce).shift_color(:navy, :gold, :teal, ease: :linear),
      # a pulse across, down and from a point
      "pulse down" => bar.pulse(height: 4), "pulse across" => dot.pulse(width: 2, every: 3),
      "pulse from bottom" => bar.pulse(height: 4, from: :bottom), "pulse from a point" => dot.pulse(to: 2, from: [3, 4]),
      "pulse both from" => bar.pulse(to: 2, height: 0.5, from: :top_left, ease: :snap),
      "pulse from a moving room" => dot.spin(every: 3).pulse(height: 2, from: :top),
      "pulse of a group" => bars.pulse(height: 3, from: :bottom),
      "pulse one_by_one" => bars.pulse(height: 3, from: :bottom).one_by_one,
      "pulse one_by_one moving" => bars.drift(right: 10).pulse(height: 3, from: :bottom).one_by_one,
      "pulse one_by_one turning" => bars.spin(every: 3).pulse(height: 2, from: :bottom).one_by_one,
      "pulse inside" => bar.pulse(height: 3, from: :bottom).spin(every: 3)
    }
  end

  # One picture that a block takes away for a while is no group: what is
  # below a block that looks into it keeps its own clock, also while the
  # block waits for a click (D1).
  def test_a_picture_away_for_a_while_keeps_its_own_clock
    [->(c) { c.repeat(0) }, ->(c) { c.repeat(0).move(up: 3).glowing(1) }].each do |away|
      blinking = dot.animate(0.5) { |c, t| t > 0.5 ? away.call(c) : c.move(up: 9 * t) }
      looking = blinking.animate(0.25) { |c, _| Asobi::Many.of(c).items.first }
      tree = Asobi::Clock.of(looking.when_clicked)
      assert_equal [Asobi::Clock::React, Asobi::Clock::Frames, Asobi::Clock::Frames], [tree, tree.child, tree.child.child].map(&:class)
      assert_equal [0.25, 0.5], [tree.child.every, tree.child.child.every]
      [0.0, 0.1, 0.2, 0.3, 0.4].each { |t| assert_same_drawing blinking.at(t), Asobi::Clock.at(tree, t), "waiting for a click, at #{t}" }
    end
    # a group at a later moment is one
    grouped = dot.animate(0.5) { |c, t| t > 0.5 ? c.repeat(2).in_row(gap: 1) : c }.animate(0.25) { |c, _| Asobi::Many.of(c).items.first }
    assert_nil Asobi::Clock.of(grouped).child
  end

  def test_the_clock_parts_draw_what_at_draws
    corpus.each do |name, motion|
      tree = Asobi::Clock.of(motion)
      [0.0, 0.25, 0.5, 1.0, 1.75, 2.5, 8.3].each do |t|
        assert_same_drawing motion.at(t), Asobi::Clock.at(tree, t), "#{name} at #{t}"
      end
    end
  end

  def test_a_reacting_picture_draws_its_frames_by_its_drive
    {
      "click" => [dot.pulse.when_clicked, [0.0, 0.2, 0.5, 0.9]],
      "two parts" => [[dot.pulse, square(5).spin].to_art.when_clicked, [0.0, 0.3, 0.9]],
      "value" => [dot.pulse.by(:mic), [0.0, 0.5, 1.0]],
      "value spin" => [dot.spin.by(:mic), [0.0, 0.5, 1.0]],
      "trail" => [dot.pulse.trail.when_clicked, [0.0, 0.2, 0.5]],
      "one_by_one" => [row.pulse.one_by_one.when_clicked, [0.0, 0.2, 0.5]],
      "animate" => [star.animate(2) { |s, t| s.rotate(t * 90) }.when_clicked, [0.0, 0.5, 1.5]],
      "animate value" => [star.animate(2) { |s, t| s.rotate(t * 90) }.by(:mic), [0.0, 0.5, 1.0]],
      "animate trail value" => [star.animate(2) { |s, t| s.rotate(t * 90) }.trail(3, gap: 0.5).by(:mic), [0.0, 0.5, 0.75, 1.0]],
      "animate one_by_one value" => [row.animate(1) { |s, t| s.rotate(t * 90) }.one_by_one(gap: 0.25).by(:mic), [0.0, 0.5, 0.75, 1.0]],
      # (each word is in the frames the value turns, not only in those of the loop)
      "coloured value" => [star.animate(2) { |s, t| s.rotate(t * 90) }.colored(:red).by(:mic), [0.0, 0.5, 1.0]],
      "outlined value" => [star.animate(2) { |s, t| s.rotate(t * 90) }.outlined(:red, width: 2).by(:mic), [0.0, 0.5, 1.0]],
      "stretched value" => [row.colored(from: :red, to: :blue).pulse(every: 2, height: 2).by(:mic), [0.0, 0.5, 1.0]],
      "faint stretched value" => [row.colored(from: :red, to: :blue).pulse(every: 2, height: 2).opacity(0.5).by(:mic), [0.0, 0.5, 1.0]],
      "outlined stretched value" =>
        [row.colored(from: :red, to: :blue).pulse(every: 2, height: 2).outlined(:red, width: 3).by(:mic), [0.0, 0.5, 1.0]],
      "faint value" => [star.animate(2) { |s, t| s.rotate(t * 90) }.opacity(0.5).colored(:red, all: true).by(:mic), [0.0, 0.5, 1.0]]
    }.each do |name, (reaction, drives)|
      tree = Asobi::Clock.of(reaction)
      assert_instance_of Asobi::Clock::React, tree, name
      to = reaction.turn == "value" ? reaction.motion.peak || reaction.motion.every : 1
      drives.each do |d|
        assert_same_drawing reaction.picture_at(to * d), Asobi::Clock.at(tree, 0.0, d), "#{name} at #{d}"
      end
    end
  end

  def test_d1_the_reaction_moves_its_parts_and_the_rest_keeps_the_page_clock
    {
      "spin.pulse" => dot.spin.pulse.when_clicked, "value" => dot.spin.pulse.by(:mic),
      "trail" => dot.spin.pulse.trail.when_clicked,
      "animate" => star.spin(every: 7).animate(4) { |s, t| s.scale(1 + t) }.when_clicked,
      "together" => [dot.spin.pulse, square(5).spin.bounce].to_art.when_clicked,
      "one_by_one moving" => row.spin(every: 3).pulse(to: 2).one_by_one.when_clicked
    }.each do |name, motion|
      tree = Asobi::Clock.of(motion)
      plan = motion.plan
      moving = Asobi::Motion.resting(plan)
      [[0.0, 0.0], [0.7, 0.3], [2.3, 0.5]].each do |t, d|
        own = plan.turn == "value" ? d * (plan.source.peak || plan.source.every) : d
        expected = Asobi::Room.resolve(plan.source.moment(t, moving, own))
        assert_same_drawing expected, Asobi::Clock.at(tree, t, d), "#{name} at #{t} with #{d}"
      end
      [0.0, 0.7, 2.3].each { |t| assert_same_drawing motion.at(t), Asobi::Clock.at(tree, t), "#{name} at rest, #{t}" }
    end
  end

  def test_a_reaction_moves_the_parts_it_meets_first
    tree = Asobi::Clock.of(dot.spin.pulse.when_clicked)
    assert_equal({ turn: "click" }, tree.fields)
    assert_equal %w[pulse spin], [tree.child.is, tree.child.child.is]
    value = Asobi::Clock.of(dot.pulse(every: 2).by(:mic))
    assert_equal({ turn: "value", from: "mic" }, value.fields)
    assert_equal 1.0, value.child.peak, "a value runs the pulse to its farthest point"
    frames = Asobi::Clock.of(star.animate(2) { |s, t| s.rotate(t * 90) }.by(:mic)).child
    assert_equal [61, true], [frames.count, frames.value]
  end

  private

  # The gradient of +motion+ at several moments (its SVG) and in its Canvas
  # reel: every time +expected+ (x1 y1 x2 y2, or cx cy r).
  def assert_sheet(motion, expected, message)
    [0.0, 0.4, 1.3, 2.9].each do |t|
      svg = Asobi.art(motion.at(t)).to_svg
      numbers = svg[/<(?:linear|radial)Gradient [^>]*>/].scan(/ (?:x1|y1|x2|y2|cx|cy|r)="([-\d.]+)"/).flatten.map(&:to_f)
      expected.zip(numbers).each { |e, n| assert_in_delta e, n, 1e-3, "#{message} at #{t}: #{numbers}" }
    end
    reel = Asobi::Reel.of(motion, renderer: :canvas)
    assert_equal 1, reel["gradients"].size, message
    expected.zip(reel["gradients"].first[1, expected.size]).each { |e, n| assert_in_delta e, n, 1e-3, "#{message}: the Canvas reel's" }
  end

  def assert_same_box(expected, box, message = nil)
    assert_box [expected.x0, expected.y0, expected.x1, expected.y1], box, message
  end

  def assert_box(expected, box, message = nil)
    actual = [box.x0, box.y0, box.x1, box.y1]
    expected.zip(actual).each { |e, a| assert_in_delta e, a, 1e-9, "#{message} #{actual}" }
  end

  # The frames parts of a clock tree, each time it is drawn.
  def frames_parts(node, found = [])
    case node
    when Asobi::Clock::Frames then found << node
    when Asobi::Many then node.items.each { frames_parts(_1, found) }
    when Asobi::Transformed, Asobi::Styled then frames_parts(node.art, found)
    when Asobi::Clock::Word, Asobi::Clock::Later, Asobi::Clock::React then frames_parts(node.child, found)
    end
    found
  end

  # Two pictures draw the same: each shape with every move, look and group
  # around it written out (opacity multiplied, effects in order), so they
  # compare equal however they are grouped, numbers to 1e-6.
  def assert_same_drawing(expected, actual, message = nil)
    assert close?(drawing(expected), drawing(actual)), message
  end

  def drawing(node, m = ID, looks = [])
    case node
    when Asobi::Transformed then drawing(node.art, m * node.matrix, looks)
    when Asobi::Styled then drawing(node.art, m, looks + [Asobi::Style.transform(node.style, m)])
    when Asobi::Many then node.items.flat_map { drawing(_1, m, looks + [Asobi::Style.transform(node.style, m)]) }
    when Asobi::Shared, Asobi::Tiling then drawing(node.art, m, looks)
    else [[node, m, look(looks)]]
    end
  end

  def look(looks)
    out = {}
    opacity = 1.0
    effects = []
    looks.each do |style|
      style.each do |key, value|
        case key
        when :opacity then opacity *= value
        when :effects then effects << value
        when :spread then nil
        else out[key] = value
        end
      end
    end
    out[:opacity] = opacity unless (opacity - 1.0).abs < 1e-9
    out[:effects] = effects unless effects.empty?
    out
  end

  def close?(a, b)
    case a
    when Numeric then b.is_a?(Numeric) && (a - b).abs < 1e-6
    when Array then b.is_a?(Array) && a.size == b.size && a.zip(b).all? { close?(_1, _2) }
    when Hash then b.is_a?(Hash) && a.keys.sort_by(&:to_s) == b.keys.sort_by(&:to_s) && a.all? { |k, v| close?(v, b[k]) }
    when Data, Asobi::Affine, Asobi::Box then a.instance_of?(b.class) && close?(a.to_h, b.to_h)
    else a == b
    end
  end
end
