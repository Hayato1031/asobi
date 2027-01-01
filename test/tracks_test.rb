# frozen_string_literal: true

require "test_helper"
require "json"

# Frames parts written as items with tracks (lib/asobi/tracks.rb; DESIGN.md
# section 18, "コマの新しい書き方"). tools/canvas/whole.rb reads them back
# into frames with nothing of asobi's: those are, to the last number, the
# frames of a reel with whole frames (Asobi::Canvas::Build.whole), which
# stays for this. tools/canvas/same.rb does the same with every example.
class TracksTest < Minitest::Test
  Tracks = Asobi::Canvas::Tracks
  TAU = 2 * Math::PI

  # --- the letters of a track -----------------------------------------------

  def test_the_letters_of_the_examples_that_were_agreed
    assert_equal 90, Tracks::LETTERS.size
    assert_equal ["!", "~"], Tracks::LETTERS.values_at(0, 89)
    assert_equal "1fy+[8[8[8", Tracks.text([10_000, 10_500, 11_000, 11_500], way: 1)
    assert_equal "2!V-! '", Tracks.text(Array.new(8) { 250 * _1 }, way: 2)
    assert_equal "4a-! &", Tracks.text([255] * 6, ones: true, way: 1)
    assert_equal '0!#$', Tracks.text([0, -1, 1], way: 0)
  end

  # Every way, to both ends of what a track may hold, and right past what one
  # more letter is for.
  def test_every_whole_number_a_track_may_hold_reads_back
    ends = [-(2**31), (2**31) - 1]
    steps = [1, 22, 23, 1012, 1013, 45_562, 45_563, 2_050_312, 2_050_313, 92_264_062, 92_264_063].flat_map { [_1, -_1] }
    [[0], ends, ends.reverse, ends * 3, [0, *steps, *ends, 0, 0, 0, 0], steps.sort, [7] * 50].each do |all|
      [0, 1, 2].each do |way|
        [false, true].each do |ones|
          text = Tracks.text(all, ones:, way:)
          assert_equal [all, ones ? 1 : 1000], WholeReel.read(text), "way #{way}: #{all.first(8)}"
        end
      end
    end
  end

  def test_a_difference_that_comes_again_is_counted_from_the_third_on
    assert_equal ["1a-!", "1a-!!", "1a-!!!", "1a-! %"], [2, 3, 4, 5].map { Tracks.text([255] * _1, way: 1) }
    assert_equal "0a- /!", Tracks.text(([255] * 14) + [0], way: 0)
    assert_equal "0a- _#!!", Tracks.text(([255] * 59) + [0, 0], way: 0), "a count of two letters"
  end

  def test_random_numbers_read_back
    random = Random.new(18)
    300.times do
      size = [1, 1, 10, 1000, 100_000, 2**31][random.rand(6)]
      all = Array.new(random.rand(1..80)) { random.rand(-size..size - 1) }
      all = all.flat_map { [_1] * random.rand(1..9) } if random.rand(3).zero?
      all = all.each_with_index.map { |x, i| ((x / 7) + (i * size / 99)).clamp(-size, size - 1) } if random.rand(3).zero?
      texts = [0, 1, 2].map { |way| Tracks.text(all, way:) }
      texts.each { |text| assert_equal all, WholeReel.read(text)[0] }
      assert_includes texts, Tracks.text(all)
      assert_equal texts.map(&:size).min, Tracks.shortest(all).size
    end
  end

  # What the way of a track is chosen by: a steady one is a few letters.
  def test_the_way_is_the_one_that_makes_it_short
    assert_equal 2, Tracks.best_way(Array.new(300) { 1000 * _1 })
    random = Random.new(1)
    assert_equal 1, Tracks.best_way(Array.new(300) { 5_000_000 + random.rand(21) })
    assert_equal 0, Tracks.best_way(Array.new(300) { random.rand(-20..20) })
    assert_equal "2!V-! X$", Tracks.text(Array.new(100) { 250 * _1 })
    curve = Array.new(600) { (100_000 * Math.sin(TAU * _1 / 600)).round }
    assert_operator Tracks.text(curve).size, :<, 2 * curve.size
  end

  def test_a_number_of_a_frame_is_the_same_after_its_thousandths
    random = Random.new(3)
    2000.times do
      number = Asobi::Canvas.num(random.rand(-(10**random.rand(1..6)).to_f..10**random.rand(1..6)))
      assert_equal number, WholeReel.tidy(Tracks.thousandths(number) / 1000.0)
    end
  end

  # --- which picture is which -------------------------------------------------

  Bones = Asobi::Canvas::Bones
  Token = Asobi::Canvas::Token
  KINDS = [%i[turn number number number number number], %i[number], %i[color number], %i[points], []]
          .map { |places| Bones.new[Token.new(:kind, places)] }

  # The frames that the lives say, as they were given: [[bones, numbers], ...].
  def frames_of(life, count)
    frames = Array.new(count) { [] }
    while life
      columns = life.columns
      (life.from..life.to).each do |t|
        frames[t] << [life.bones, life.first.each_with_index.map { |n, place| columns[place] ? columns[place][t - life.from] : n }]
      end
      life = life.after
    end
    frames
  end

  def follow(frames)
    follower = Asobi::Canvas::Follower.new
    frames.each { |list| follower.add(list.map(&:first), list.flat_map(&:last)) }
    follower.finish
  end

  def lives(first) = [].tap { |all| (all << first; first = first.after) while first }

  def numbers_for(bones, random)
    bones.places.map do |kind|
      case kind
      when :turn then random.rand(4).zero? ? random.rand : true
      when :color then Array.new(4) { random.rand(3) }
      when :points then Array.new(6) { random.rand(5) }
      else random.rand(6)
      end
    end
  end

  # Whatever comes and goes, each frame has its pictures, in their order, and
  # every number: pictures are born, go, jump, change places and kinds.
  def test_every_frame_comes_back_from_random_pictures
    60.times do |seed|
      random = Random.new(seed)
      wild = random.rand(1..12) # how rarely something else happens
      list = Array.new(random.rand(0..9)) { KINDS.sample(random:).then { |b| [b, numbers_for(b, random)] } }
      frames = Array.new(random.rand(1..150)) do
        list = list.map do |bones, numbers|
          random.rand(3).zero? ? [bones, numbers.zip(numbers_for(bones, random)).map { |a, b| random.rand(2).zero? ? a : b }] : [bones, numbers]
        end
        next list unless random.rand(wild).zero?

        case random.rand(6)
        when 0 then list.delete_at(random.rand(list.size + 1))
        when 1 then list.insert(random.rand(list.size + 1), KINDS.sample(random:).then { |b| [b, numbers_for(b, random)] })
        when 2 then list = list.shuffle(random:)
        when 3 then list = list.rotate
        when 4 then list = []
        else list = Array.new(random.rand(9)) { KINDS.sample(random:).then { |b| [b, numbers_for(b, random)] } }
        end
        list = list.dup
      end
      assert_equal frames, frames_of(follow(frames), frames.size), "seed #{seed}"
    end
  end

  # Dots in a row, each [its bones, [x, y]], where they are.
  DOT = Bones.new[Token.new(:kind, %i[number number])]
  def dots(*places) = places.map { [DOT, [_1, 0]] }

  # [first frame, last frame, x in its first frame] of each life, in the order written.
  def spans(frames) = lives(follow(frames)).map { [_1.from, _1.to, _1.first[0]] }

  def test_a_picture_that_goes_on_is_one_life
    assert_equal [[0, 2, 0], [0, 2, 10]], spans([dots(0, 10), dots(1, 11), dots(2, 12)])
    assert_equal [[0, 1, 0], [0, 2, 10], [0, 2, 20]], spans([dots(0, 10, 20), dots(1, 11, 21), dots(12, 22)]), "the first goes"
    assert_equal [[0, 2, 0], [0, 1, 10], [0, 2, 20]], spans([dots(0, 10, 20), dots(1, 11, 21), dots(2, 22)]), "one between goes"
    assert_equal [[0, 2, 0], [0, 2, 10], [0, 1, 20]], spans([dots(0, 10, 20), dots(1, 11, 21), dots(2, 12)]), "the last goes"
    assert_equal [[2, 2, -9], [0, 2, 0], [0, 2, 10]], spans([dots(0, 10), dots(1, 11), dots(-9, 2, 12)]), "one is born in front"
    assert_equal [[0, 2, 0], [2, 2, 5], [0, 2, 10]], spans([dots(0, 10), dots(0, 10), dots(0, 5, 10)]), "one is born between"
    assert_equal [[0, 1, 0], [0, 2, 10], [0, 2, 20], [2, 2, 70], [2, 2, 80]],
                 spans([dots(0, 10, 20), dots(1, 11, 21), dots(12, 22, 70, 80)]), "each is the one nearest to it"
    assert_equal [[0, 2, 0], [0, 2, 10], [0, 2, 20]],
                 spans([dots(0, 10, 20), dots(9, 19, 29), dots(50, 0, 50)]), "as many as before: each in its place"
  end

  # Of all that were ever at a place, the first to come is written first: so
  # the first react of a place in the reel is the one of the first frame.
  def test_what_came_first_is_written_first
    assert_equal [[0, 0, 0], [1, 1, 0], [2, 2, 0]],
                 spans([[[DOT, [0, 0]]], [[KINDS[1], [0]]], [[DOT, [0, 0]]]])
    a, b, c = KINDS.first(3)
    frames = [[a, b], [c, b], [a, b], [b], [c, b]].map { |list| list.map { |k| [k, k.places.map { _1 == :color ? [0, 0, 0, 1] : 0 }] } }
    assert_equal [[0, 0], [1, 1], [2, 2], [4, 4], [0, 4]], lives(follow(frames)).map { [_1.from, _1.to] }
  end

  # --- the short way (Walk) -----------------------------------------------------

  COLORS = ["red", "none", "transparent", "#ff000000", "#12345678", "hsl(200, 50, 50)", "white"].freeze

  # A picture at random, with everything the short way reads by itself and
  # some of what it leaves to the nodes.
  def random_picture(r, depth)
    pick = ->(*those) { those[r.rand(those.size)] }
    some = ->(size) { pick.(0, 0.0, 0.0004, 1, r.rand(-size..size).round(2), r.rand(-size..size)) }
    inside = ->(count) { Array.new(count) { random_picture(r, depth - 1) } }
    case depth.positive? ? r.rand(9) : 8
    when 0, 1
      Asobi::Transformed.new(random_picture(r, depth - 1),
                             case r.rand(4)
                             when 0, 1 then Asobi::Affine.translate(some.(50.0), some.(50.0))
                             when 2 then Asobi::Affine.rotate(pick.(0, 90, r.rand * 360))
                             else Asobi::Affine.translate(some.(9.0), 3) * Asobi::Affine.scale(pick.(0, 1, r.rand), pick.(-1, r.rand * 3))
                             end)
    when 2, 3, 4
      style = {}
      style[:fill] = pick.(*COLORS) if r.rand(2).zero?
      style[:fill] = Asobi::Gradient.new(from: "red", to: "blue", angle: 90, around: false) if r.rand(30).zero?
      style[:stroke] = pick.(*COLORS) if r.rand(4).zero?
      style[:stroke_width] = pick.(0, 0.0003, 1, 2.5) if r.rand(4).zero?
      style[:opacity] = pick.(0, 0.0004, 0.5, r.rand, 1, 0.99999) if r.rand(3).zero?
      style[:effects] = { glow: { size: 4.0, color: nil } }.freeze if r.rand(14).zero?
      r.rand(3).zero? ? Asobi::Many.new(inside.(pick.(1, 2, 3)), style) : Asobi::Styled.new(random_picture(r, depth - 1), style)
    when 5, 6 then Asobi::Many.new(inside.(pick.(0, 1, 2, 3, 5)))
    when 7 then r.rand(4).zero? ? Asobi::Shared.new(random_picture(r, depth - 1)) : Asobi::Many.new(inside.(2))
    else
      case r.rand(8)
      when 0, 1 then Asobi::Circle.new(pick.(0, 0.0004, 3, r.rand * 9))
      when 2 then Asobi::Rect.new(pick.(0, 4, r.rand * 9), pick.(5, r.rand * 9))
      when 3 then Asobi::Ellipse.new(pick.(0, r.rand * 5), pick.(1, r.rand * 5))
      when 4 then Asobi::Path.polyline([[0, 0], [r.rand * 9, 1], [3, r.rand * 9]], closed: r.rand(2).zero?)
      when 5 then Asobi::Path.new(commands: [])
      when 6 then Asobi::Text.new(string: pick.("", "ab"), size: pick.(0, r.rand * 9), align: pick.(:center, :bottom_right), weight: pick.(nil, nil, 700), spacing: pick.(nil, nil, r.rand * 3))
      else Asobi::Space.new(r.rand * 9, 4)
      end
    end
  end

  # What is rare among those: a fade of a moved fade, and a line around a line
  # (its box, to the last bit).
  def rare_picture(r)
    x = r.rand * 99
    dot = Asobi::Styled.new(Asobi::Circle.new(1 + r.rand), { fill: "red" })
    moved = Asobi::Transformed.new(r.rand(2).zero? ? Asobi::Styled.new(dot, { opacity: 0.3 }) : dot, Asobi::Affine.translate(x, 1))
    return Asobi::Styled.new(moved, { opacity: 0.7 }) if r.rand(2).zero?

    Asobi::Many.new([Asobi::Many.new([moved], { stroke: "red", stroke_width: r.rand })], { stroke: "blue", stroke_width: r.rand })
  end

  # The frame of a picture that is read straight from it is the one its nodes
  # give (the bones, the numbers, and how much it draws), and its box the one
  # it has itself.
  def test_a_picture_is_read_as_its_nodes_are
    builder = Asobi::Canvas::Builder.new
    left = 0 # pictures with something the nodes had to say
    nodes = ->(*picture) { left += 1; builder.send(:nodes_in, *picture) }
    words = ->(text) { Asobi::Drawing.text(text, Asobi::Canvas::Builder::Words.new(builder)) }
    reader = Asobi::Canvas::Reader.new({}.compare_by_identity, nodes:, words:)
    random = Random.new(50)
    drawn = walked = 0
    2000.times do |i|
      art = i < 1800 ? random_picture(random, random.rand(1..6)) : rare_picture(random)
      look = random.rand(2).zero? ? ["black", "none", 1.0] : [COLORS.sample(random:), COLORS.sample(random:), [0, 1, 3.3].sample(random:)]
      before = left
      (bones, row, box, *much), (others, numbers, whole_box, *whole) = [false, true].map do |by_nodes|
        Asobi::Canvas::Build.by_nodes = by_nodes
        read = builder.send(:loosely) { reader.read([art], nil, true, *look) }
        walked += 1 if !by_nodes && left == before
        [*read, reader.box, *%i[@nodes @work].map { reader.instance_variable_get(_1) }]
      end
      drawn += 1 unless bones.empty?
      assert(bones.size == others.size && bones.zip(others).all? { |a, b| a.equal?(b) }, "picture #{i}: #{art.inspect}")
      assert_equal [numbers, whole], [row, much], "picture #{i}: #{art.inspect}"
      if (own = art.box(Asobi::IDENTITY)) then assert_equal [own] * 2, [box, whole_box], "picture #{i}: #{art.inspect}"
      else assert_nil(box || whole_box)
      end
    end
    assert_operator drawn, :>, 800
    assert_operator walked, :>, 1200, "most have no nodes at all"
    assert_operator walked, :<, 1900
  ensure
    Asobi::Canvas::Build.by_nodes = nil
  end

  # And so are whole reels.
  def test_reels_are_the_same_with_and_without_the_short_way
    [false, true].map do |by_nodes|
      Asobi::Canvas::Build.by_nodes = by_nodes
      moving_pictures.transform_values { Asobi::Reel.json(Asobi::Reel.of(_1, renderer: :canvas)) }
    end.then { |walked, read| walked.each { |name, reel| assert_equal read[name], reel, name.to_s } }
  ensure
    Asobi::Canvas::Build.by_nodes = nil
  end

  # --- items and whole frames are the same frames ------------------------------

  # The Canvas reel of +art+ with items, and with whole frames.
  def both(art, **options)
    [false, true].map do |whole|
      build = Asobi::Canvas::Build.new(art, clock: true, whole:, **options)
      build.step until build.done?
      build.reel
    end
  end

  # +art+ draws the same with items and with whole frames: its frames and all
  # the rest of its reel. Answers the one with items.
  def assert_same_frames(art, name = nil, **options)
    items, whole = both(art, **options)
    tables = %w[tracks colors gradients looks shapes fonts shared frames scene]
    assert_equal whole.except(*tables), items.except(*tables), name
    assert(items["frames"].all?(Hash), "#{name}: items")
    assert(whole["frames"].all?(Array), "#{name}: whole frames")
    book = {}
    a, b = [whole, WholeReel.unheld(items)].map { WholeReel.pictures(_1, book) }
    assert_equal a["scene"], b["scene"], "#{name}: the scene"
    a["frames"].zip(b["frames"]).each_with_index do |(x, y), part|
      differ = x.zip(y).each_with_index.filter_map { |(one, other), i| i if one != other }
      assert_equal [x.size, []], [y.size, differ], "#{name}: the frames of part #{part} that differ"
    end
    assert_places_stay(items, name)
    items
  end

  # A react is known by its place among those of its item's first frame, so
  # in every frame of the item it is at that place.
  def assert_places_stay(reel, name)
    reel["frames"].each do |part|
      lives = part["items"].map { |from, to, node| [from, to, reacts_in(node)] }
      next if lives.all? { _1[2].zero? }

      places = Hash.new { |hash, i| hash[i] = [] }
      part["n"].times do |t|
        at = 0
        lives.each_with_index do |(from, to, reacts), i|
          next unless t.between?(from, to)

          places[i] |= [at] if reacts.positive?
          at += reacts
        end
      end
      assert(places.values.all? { _1.size == 1 }, "#{name}: a react stays at its place among those of a frame")
    end
  end

  def reacts_in(node)
    case node[0]
    when "react" then 1 + reacts_in(node[2])
    when "group", "tiles" then node[1].sum { reacts_in(_1) }
    when "move" then reacts_in(node[3])
    when "place", "word", "later" then reacts_in(node[2])
    when "frames" then node[5] ? reacts_in(node[5]) : 0
    when "look" then reacts_in(node[2]) + (node[1]["effects"] || []).sum { |kind, w| %w[clip tile].include?(kind) ? reacts_in(w) : 0 }
    else 0
    end
  end

  # Several pictures where they are (an Array would put them in a row).
  def together(*pictures) = Asobi::Many.new(pictures.flatten.compact)
  def spread(count = 6) = together(Array.new(count) { |i| yield(i, i / count.to_f) })

  # One moving picture of every kind of thing a frame can have.
  def moving_pictures
    beat = star(5, 6).colored(:gold)
    {
      still: circle(3).animate(1) { |c, _| c },
      through_zero: circle(3).animate(1) { |c, t| c.move(right: 10 * Math.sin(TAU * t), down: 4 * Math.cos(TAU * t)) },
      size: circle(3).animate(1) { |c, t| c.scale(1 + t) + ellipse(2 + t, 3).move(right: 9) + rect(4 + t, 5 - t).move(down: 9) },
      turn: square(6).animate(1) { |c, t| c.rotate(360 * t).move(right: 3 * t) },
      turn_now_and_then: square(6).animate(1) { |c, t| c.rotate(t < 0.5 ? 0 : 90 * t).move(right: 3 * t) },
      colour: circle(3).animate(1) { |c, t| c.colored(hsl(360 * t, 80, 60)) + c.move(right: 8).outlined(hsl(90 * t, 90, 40), width: 1 + t) },
      paths: circle(3).animate(1) { |_, t| polygon(3 + (4 * t).to_i, 5 + t).colored(:teal) + line(10 + t).outlined(:navy, width: 2) },
      alpha_to_one: circle(3).animate(1) { |_, t| (circle(3) + square(4)).opacity([2 * t, 1].min) },
      alpha_of_one_shape: circle(3).animate(1) { |c, t| c.opacity([2 * t, 1].min) },
      layers: circle(3).animate(1) { |c, t| c.glowing(1 + (3 * t)) + c.move(right: 9).blurred(2 * t) + c.move(right: 18).shadowed(1 + t, color: hsl(360 * t, 80, 60)) },
      blend: circle(5).animate(1) { |c, t| (c + c.move(right: 5 * t).colored(:red)).blended(:screen) },
      window: circle(9).repeat(9).in_grid(3).animate(1) { |c, t| c.clipped_by(heart(20 + (9 * t)).move(right: 5 * t)) },
      gradient: circle(5).animate(1) { |c, t| c.colored(from: hsl(360 * t, 80, 60), to: :blue).move(right: 10 * t) },
      gradient_around: circle(5).animate(1) { |c, t| c.scale(1 + t).colored(from: :white, to: hsl(360 * t, 80, 60), around: true) },
      sheet: circle(3).animate(1) { |c, t| c.repeat(3).in_row(gap: 2 + (3 * t)).colored(from: :gold, to: :crimson) },
      kaleidoscope: beat.move(right: 10).animate(1) { |s, t| s.rotate(90 * t).kaleidoscope(6) },
      still_kaleidoscope: beat.move(right: 10).animate(1) { |s, t| s.kaleidoscope(4).rotate(90 * t) },
      kaleidoscopes: beat.move(right: 10).animate(1) { |s, t| s.scale(1 + t).kaleidoscope(3).move(right: 9).kaleidoscope(4) },
      words: text("0").animate(1) { |_, t| text((9 * t).to_i.to_s, size: 9 + (3 * t)).move(right: 10 * t) },
      words_that_get_heavier: circle(3).animate(1) { |_, t| text("ab", weight: 100 + (800 * t), spacing: 3 * t) + text("ab").move(down: 20 * t) },
      words_with_both_at_times: circle(3).animate(1) { |_, t| text("ab", weight: (700 if t > 0.5), spacing: (t if t < 0.7)).move(down: 20 * t) },
      a_hole: beat.spin.animate(1) { |s, t| s.move(right: 10 * t) + circle(2) },
      a_hole_in_two_looks: circle(2).spin.animate(1) { |s, t| s.colored(t < 0.5 ? :red : :blue).move(right: 10 * t) },
      a_hole_in_a_kaleidoscope: beat.spin.animate(1) { |s, t| s.kaleidoscope(4).rotate(90 * t) },
      frames_in_frames: beat.animate(0.5) { |s, t| s.scale(1 + t) }.animate(1) { |s, t| s.move(right: 10 * t) + circle(1 + t) },
      words_in_frames: circle(3).animate(1) { |_, t| beat.spin(every: 2).move(right: 10 * t) + circle(2).fade.move(down: 5 * t) },
      a_trail: beat.animate(1) { |s, t| s.move(right: 10 * t) }.trail,
      a_react: circle(3).animate(1) { |_, t| beat.spin.when_clicked.move(right: 10 * t) + circle(2).pulse.by(:mouse_x) },
      a_react_in_a_kaleidoscope: beat.animate(1) { |_, t| (beat.spin.when_clicked.move(right: 10 * t) + circle(2)).kaleidoscope(3) },
      as_a_value: circle(3).animate(1) { |c, t| c.move(right: 20 * t).colored(hsl(300 * t, 80, 60)) }.by(:mouse_x),
      when_clicked: circle(3).animate(1) { |c, t| c.scale(1 + t) }.when_clicked,
      nothing_at_times: circle(3).animate(1) { |c, t| t < 0.4 ? c.scale(0) : c.move(right: t) },
      nothing: circle(3).animate(1) { |c, _| c.opacity(0) }
    }
  end

  def test_every_kind_of_moving_picture_has_the_same_frames
    moving_pictures.each { |name, picture| assert_same_frames(picture, name.to_s) }
  end

  # Pictures that come and go, jump, change places, or change kind.
  def test_pictures_that_come_and_go_have_the_same_frames
    dot = circle(2)
    flicker = Random.new(7)
    lit = Array.new(60) { Array.new(8) { flicker.rand(3).positive? } }
    {
      born_one_by_one: dot.animate(1) { |c, t| spread(9) { |i, at| c.move(right: 5 * i, down: 9 * t) if at <= t } },
      gone_one_by_one: dot.animate(1) { |c, t| spread(9) { |i, at| c.move(right: 5 * i, down: 9 * t) if at >= t } },
      flicker: dot.animate(1) { |c, t| spread(8) { |i, _| c.move(right: 5 * i) if lit[(60 * t).round % 60][i] } },
      jumps: dot.animate(1) { |c, t| spread(8) { |i, _| c.move(right: (i * 37 + (60 * t).round * 53) % 101) } },
      change_places: dot.animate(1) { |c, t| Array.new(8) { |i| c.scale(1 + i).move(right: 5 * i) }.then { together(t < 0.5 ? _1 : _1.reverse) } },
      change_kind: dot.animate(1) { |c, t| spread(8) { |i, at| ((8 * t).to_i % 8 == i ? square(3) : c).move(right: 5 * i, down: at * t) } },
      sorted: dot.animate(1) do |c, t|
        together(Array.new(8) { |i| [(i * 5 % 8 * 4 * t) + (i * 4 * (1 - t)), c.scale(1 + (i * 5 % 8))] }.sort_by(&:first)
                   .map { |x, dot| dot.move(right: x) })
      end,
      groups: dot.animate(1) { |c, t| spread(5) { |i, at| (c + square(1 + i)).opacity(0.5).move(right: 6 * i) if (at - t).abs < 0.4 } },
      reacts: dot.animate(1) { |c, t| spread(6) { |i, at| (at < t ? c.pulse.when_pressed("a") : c.spin.when_clicked).move(right: 6 * i) if (at - t).abs < 0.5 } },
      # what they switch, hear and send is declared in the order the frames have it: the last one first here
      declared_in_turn: dot.animate(1) do |c, t|
        spread(4) { |i, at| (c.pulse.when_pressed(i.to_s, toggle: true).sending("/note", i) + c.pulse.on_osc("/drum/#{i}")).move(right: 6 * i) if t >= 0.75 - at }
      end,
      one_message_from_two_pictures: dot.animate(1) { |c, t| (t < 0.5 ? c : square(3)).pulse.when_clicked.sending("/note", by(:mouse_x), 60).move(right: 9 * t) }
    }.each { |name, picture| assert_same_frames(picture, name.to_s) }
  end

  # The react of a place among those of a frame is the same thing in every
  # frame: clicked, it goes on when the pictures around it come and go.
  def test_a_react_goes_on_when_pictures_around_it_come_and_go
    picture = circle(3).animate(1) do |c, t|
      together((square(4).move(right: 20) if t < 0.5), c.spin.when_clicked.move(right: 10 * t), (star.move(down: 9) if t > 0.3))
    end
    reel = assert_same_frames(picture)
    items = reel["frames"][0]["items"]
    assert_equal [[0, 29], [0, 59], [19, 59]], items.map { _1.first(2) }
    assert_equal ["move", "react"], [items[1][2][0], items[1][2][3][0]]
  end

  # The examples whose frames differ most, as whole reels.
  def test_examples_have_the_same_frames
    { "kaleidoscope_lace" => 50_000, "through_a_heart" => 50_000, "wormhole" => 50_000, "showcase/bubble_sort" => 50_000,
      "showcase/hanabi" => 30_000, "showcase/type_rings" => 200_000, "reactions/self_portrait" => nil }.each do |name, longest|
      path = File.expand_path("../examples/#{name}.rb", __dir__)
      reels = [false, true].map do |whole|
        Asobi::Random.session_seed = 5
        Asobi::Canvas::Build.whole = whole
        with_renderer(:canvas) { Asobi::Sketch.evaluate(path) }
      ensure
        Asobi::Canvas::Build.whole = nil
      end
      assert_nil reels[0]["error"], name
      next assert(reels.none? { _1.key?("frames") }, name) unless reels[0].key?("frames")

      book = {}
      assert(WholeReel.pictures(reels[1], book) == WholeReel.pictures(reels[0], book), "#{name}: the same frames")
      sizes = reels.map { Asobi::Reel.json(_1).size }
      assert_operator sizes[0], :<, longest || sizes[1], "#{name}: #{sizes}"
    end
  end

  # A column that is still at first and then moves by leaps: the way it is
  # written may turn out longer, never other numbers.
  def test_what_starts_quietly_and_then_leaps_is_right
    picture = circle(3).animate(4) do |c, t|
      i = (240 * t).round
      c.move(right: i < 80 ? 0 : ((i * 7919) % 2003) - 1000, down: i < 200 ? 0.001 * i : 100 * Math.sin(i))
    end
    assert_same_frames(picture)
  end

  # Numbers a track cannot hold are written in items of one frame.
  def test_numbers_too_big_for_a_track_are_written_whole
    reel = assert_same_frames(circle(3).animate(1) { |c, t| c.move(right: 3_000_000 * t) + c.move(down: 5 * t) })
    items = reel["frames"][0]["items"]
    assert_equal 61, items.size
    assert_equal 60, (items.count { |from, to, _| from == to })
    assert_equal [0, 59], items.find { |from, to, _| from != to }.first(2)
    long = assert_same_frames(circle(3).animate(1) { |_, t| polygon(5, 1_000_000 + (2_000_000 * t)) })
    assert_equal 60, long["frames"][0]["items"].size
    refute long.key?("tracks")
  end

  # What moves only by a turn's first number is one node; a move and a place
  # are two.
  def test_a_life_is_cut_where_its_node_would_be_another
    items = assert_same_frames(square(3).animate(1) { |c, t| c.rotate(t < 0.5 ? 0 : 90 * t).move(right: 1 + t) })["frames"][0]["items"]
    assert_equal [[0, 29, "move"], [30, 59, "place"]], items.map { |from, to, node| [from, to, node[0]] }
  end

  def test_the_same_numbers_are_one_track
    reel = assert_same_frames(circle(1).animate(1) { |c, t| spread(20) { |i, _| c.move(right: 10 * t, down: 3 * i) } })
    assert_equal 1, reel["tracks"].size
    assert_equal 20, reel["frames"][0]["items"].size
  end

  # A kaleidoscope's slices use one picture, written once: a shared part
  # with tracks in it.
  def test_a_kaleidoscope_s_picture_is_one_shared_part_with_tracks
    reel = assert_same_frames(star(5, 8).move(right: 10).animate(1) { |s, t| s.scale(1 + (0.5 * t)).kaleidoscope(6) })
    # (the slices' windows grow with the picture; a path of 3 to 5 lines has tracks for its points)
    assert_operator reel["shared"].size, :<=, 10
    assert_includes JSON.generate(reel["shared"]), "[["
  end

  # --- limits -----------------------------------------------------------------

  def with_limit(name, value)
    old = Asobi::Canvas.const_get(name)
    Asobi::Canvas.send(:remove_const, name)
    Asobi::Canvas.const_set(name, value)
    yield
  ensure
    Asobi::Canvas.send(:remove_const, name)
    Asobi::Canvas.const_set(name, old)
  end

  # More numbers in the tracks than a reel may have: fewer frames, foreseen
  # from the first of them; and when even one frame a second is too many
  # (it has no tracks to speak of), whole frames.
  def test_a_reel_with_too_many_numbers_in_its_tracks_gets_fewer_frames
    picture = circle(1).animate(2) { |c, t| spread(10) { |i, _| c.move(right: (i + 1) * 791.9 * t % 97, down: (i + 1) * 31 * t % 7) } }
    made = lambda do |limit|
      with_limit(:MAX_TRACKED, limit) do
        build = Asobi::Canvas::Build.new(picture, clock: true)
        steps = 0
        (build.step; steps += 1) until build.done?
        [build.rate, frame_counts(build.reel), steps]
      end
    end
    rate, counts, full = made.(8_000_000)
    assert_equal [60, [120]], [rate, counts]
    rate, counts, steps = made.(2000)
    assert_equal [30, [60]], [rate, counts], "2,400 numbers at 60 a second"
    assert_operator steps, :<, full, "foreseen from the first frames: not made twice"
    assert_equal [15, [30]], made.(700).first(2)
  end

  # Too long the way its tracks were first written, it is written in the
  # shortest ways before it gets fewer frames.
  def test_a_reel_a_little_too_long_is_written_shorter_first
    # still where the way is chosen from, then wild: the first choice is long
    picture = circle(1).animate(8) do |c, t|
      i = (480 * t).round
      picked = Array.new(48) { |k| 2 + (477 * k / 47) }.any? { (_1 - i).between?(0, 2) }
      c.move(right: picked ? i : ((i * 7919) % 100_003) - 50_000)
    end
    length = ->(reel) { Asobi::Canvas.length(Asobi::Reel.json(reel)) }
    build = lambda do
      made = Asobi::Canvas::Build.new(picture, clock: true)
      made.step until made.done?
      made
    end
    long = length.(build.().reel)
    # tracks, and nothing else, are what can be shorter
    numbers = WholeReel.read(build.().reel["tracks"][0])[0]
    shortest = Tracks.shortest(numbers).size
    first = build.().reel["tracks"][0].size
    skip "the first choice is the shortest" if shortest == first

    with_limit(:MAX_CHARS, long - 1) do
      shorter = build.()
      assert_equal 60, shorter.rate
      assert_equal long - first + shortest, length.(shorter.reel)
    end
  end

  # An item has a move by 0, 0 in the frames where its way goes through
  # there, one node more than those frames have when they are written whole.
  # At the limits the whole frames count.
  def test_a_picture_at_the_limits_is_not_too_much_because_of_its_items
    picture = circle(3).animate(1) { |c, t| spread(3) { |i, _| c.move(right: t < 0.5 ? 0 : t, down: t < 0.5 ? 0 : i * t) } }
    nodes = with_limit(:MAX_NODES, 1000) { both(picture) }
    assert(nodes.none? { _1["error"] })
    # with the scene's node: 3 moves and 3 circles in half of the frames
    with_limit(:MAX_NODES, 7) { assert_equal both(picture)[1]["frames"], whole_frames(both(picture)[1]) }
    with_limit(:MAX_NODES, 6) { assert_raises(ArgumentError) { both(picture) } }
  end

  # --- in the browser's check ---------------------------------------------------

  CHECK = File.expand_path("../lib/asobi/web/check.js", __dir__)

  # What Ruby writes passes the check as it is.
  def test_reels_with_items_pass_the_check_as_they_are
    skip "node is not here" unless system("which node > /dev/null 2>&1")

    reels = moving_pictures.map { |name, picture| [name, Asobi::Reel.of(picture, renderer: :canvas)] }
    script = <<~JS
      const { load } = require(process.argv[1]);
      const page = load(process.argv[2], process.argv[3], () => null);
      const reels = JSON.parse(require("fs").readFileSync(0, "utf8"));
      console.log(JSON.stringify(reels.map(([name, reel]) => {
        const r = page.AsobiCheck.reel(reel);
        return [name, r.error || null, JSON.stringify(r) === JSON.stringify(reel)];
      })));
    JS
    out, err, status = capture3_utf8("node", "-e", script, File.expand_path("web/paint-check.js", __dir__),
                                     File.expand_path("../lib/asobi/web/paint.js", __dir__), CHECK,
                                     stdin_data: JSON.generate(reels, max_nesting: false))
    assert status.success?, err
    assert_equal(reels.map { |name, _| [name.to_s, nil, true] }, JSON.parse(out))
  end
end
