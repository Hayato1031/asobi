# frozen_string_literal: true

require_relative "test_helper"
require "json"
require "tmpdir"

# Words with an effect keep their ends. asobi cannot measure words: their box
# is an estimate that pictures are lined up by (DESIGN.md section 4), and
# "WOW" is wider than it. An effect, a sheet of gradient and a window paint
# only within an area, so that is worked out from how far the letters may
# reach at most (Box#words). These check that the area is wide enough in both
# renderers whatever is done with the words, that nothing else goes by it,
# and, in a real browser, that no ink is lost.
class WordAreasTest < Minitest::Test
  B = Asobi::Box
  WIDE = 36.0 # as wide as a letter gets, at size 36
  GREEN = { from: :green, to: :blue }.freeze

  # What cuts a picture to an area, around +art+.
  CUTS = {
    glow: ->(art) { art.glowing(2) },
    blur: ->(art) { art.blurred(0.5) },
    shadow: ->(art) { art.shadowed(blur: 1) },
    sheet: ->(art) { Asobi.gather([art]) { Asobi::Many.new(_1) }.colored(**GREEN) }, # (a group of one)
    window: ->(art) { rect(700, 300).clipped_by(art) }
  }.freeze

  def words(string = "MOMO", **options) = text(string, size: 36, **options)

  # Every area that +art+ (a picture or a motion) is cut to, as Boxes: in
  # its SVG (the regions of filters and masks, of every frame of a reel) and
  # in its Canvas reel (the regions and sheets of its looks).
  def areas(art) = { svg: svg_areas(art), canvas: canvas_areas(art) }

  def svg_areas(art)
    reel = Asobi::Reel.of(art, renderer: :svg)
    svg = [*reel["frames"], *reel["parts"]&.values&.flat_map { _1["frames"] }].join
    number = '="([^"]+)"'
    boxes(svg.scan(/<(?:filter|mask) [^>]*?x#{number} y#{number} width#{number} height#{number}/).map { |found| found.map(&:to_f) })
  end

  def canvas_areas(art) = boxes(looks_of(art).flat_map { [_1["region"], _1["sheet"]&.drop(1)] }.compact)

  def boxes(areas) = areas.uniq.map { |x, y, w, h| B.new(x, y, x + w, y + h) }

  # The looks of a Canvas reel that cut to an area.
  def looks_of(art)
    reel = Asobi::Reel.of(art, renderer: :canvas)
    looks([reel["scene"], reel["shared"], whole_frames(reel)])
  end

  def looks(node)
    case node
    when Array then node.flat_map { looks(_1) }
    when Hash then node.key?("region") ? [node] : node.values.flat_map { looks(_1) }
    else []
    end
  end

  # Every area of +art+ holds +reach+ [left, top, right, bottom], and there is
  # one in each renderer.
  def assert_room_for(reach, art, message = nil)
    areas(art).each do |renderer, found|
      refute_empty found, "#{message}: #{renderer}"
      found.each do |b|
        inside = b.x0 <= reach[0] && b.y0 <= reach[1] && b.x1 >= reach[2] && b.y1 >= reach[3]
        assert inside, "#{message}: #{renderer} cuts to #{b.deconstruct}, the letters may reach #{reach}"
      end
    end
  end

  # --- wide enough --------------------------------------------------------------

  def test_every_area_has_room_for_wide_letters
    CUTS.each do |name, cut|
      assert_room_for [-2 * WIDE, -18, 2 * WIDE, 18], cut.(words), name
      row = [words("SUMMER"), circle(3), words("WOW")].to_art.in_row
      ends = [row[0].bounds.cx - 3 * WIDE, row[2].bounds.cx + 1.5 * WIDE]
      assert_room_for [ends[0], -18, ends[1], 18], cut.(row), "#{name} on a row"
    end
    CUTS.to_a.combination(2) do |(first, one), (second, other)|
      assert_room_for [-2 * WIDE, -18, 2 * WIDE, 18], other.(one.(words)), "#{first}, then #{second}"
    end
  end

  # An emoji is up to 1.25 of the size wide; other letters are guessed right.
  def test_wide_characters_have_room_too
    assert_room_for [-3 * 1.25 * WIDE, -20, 3 * 1.25 * WIDE, 20], words("⭐🎵⭐🎵⭐🎵").glowing(2)
  end

  def test_words_resized_and_turned
    CUTS.each do |name, cut|
      assert_room_for [-4 * WIDE, -9, 4 * WIDE, 9], cut.(words.scale(2, height: 0.5)), "#{name}, wide"
      assert_room_for [-WIDE, -54, WIDE, 54], cut.(words.scale(0.5, height: 3)), "#{name}, tall"
      assert_room_for [-18, -2 * WIDE, 18, 2 * WIDE], cut.(words.rotate(90)), "#{name}, on its side"
      assert_room_for [-2 * WIDE, -18, 2 * WIDE, 18], cut.(words).scale(3), "#{name}, resized after" # its own lengths
    end
  end

  # Flush with a side, all that is not known is on the far one.
  def test_words_that_keep_to_a_side
    CUTS.each do |name, cut|
      x = words.bounds.x1
      y = words.bounds.y1
      assert_room_for [-x, -18, 4 * WIDE - x, 18], cut.(words.flush_to(x: :left)), "#{name}, left"
      assert_room_for [x - 4 * WIDE, -18, x, 18], cut.(words.flush_to(x: :right)), "#{name}, right"
      assert_room_for [-2 * WIDE, -y, 2 * WIDE, y + 9], cut.(words.flush_to(y: :bottom)), "#{name}: the tails of g and y under the line"
      assert_room_for [-2 * WIDE, -y, 2 * WIDE, y + 9], cut.(words.flush_to(y: :top)), "#{name}, top"
    end
  end

  # Bold letters are wider, and a spacing is between the letters: once less
  # than there are. Put back by more than they are wide, letters go the other
  # way, and a browser's SVG lets those start where they should have their middle.
  def test_words_with_a_weight_and_a_spacing
    CUTS.each do |name, cut|
      wide = 4 * 1.25 * WIDE / 2
      assert_room_for [-wide, -18, wide, 18], cut.(words(weight: :bold)), "#{name}, bold"
      wide = 2 * WIDE + 1.5 * 20
      assert_room_for [-wide, -18, wide, 18], cut.(words(spacing: 20)), "#{name}, apart"
      x = words(spacing: 20).bounds.x1
      assert_room_for [-x, -18, 2 * wide - x, 18], cut.(words(spacing: 20).flush_to(x: :left)), "#{name}, apart, left"
      assert_room_for [x - 2 * wide, -18, x, 18], cut.(words(spacing: 20).flush_to(x: :right)), "#{name}, apart, right"
      assert_room_for [-150, -18, 150, 18], cut.(words("iiii", spacing: -50)), "#{name}, the other way"
    end
    canvas = ->(art) { B.union(canvas_areas(art)) }
    low = by(:music, :low)
    assert_operator canvas.(text("MOMO", size: 36, spacing: low * 40).glowing(2)).x1, :>=, 2 * WIDE + 60, "where the value is 1"
    assert_operator canvas.(words.animate(1) { |_, t| words(spacing: 80 * t) }.glowing(2)).x1, :>=, 2 * WIDE + 1.5 * 78
    assert_equal words.bounds.words, words(weight: 500).bounds.words
  end

  def test_words_that_move
    CUTS.each do |name, cut|
      at_rest = [-2 * WIDE, -18, 2 * WIDE, 18]
      assert_room_for at_rest, cut.(words).pulse, "#{name}, inside a pulse"
      assert_room_for at_rest, cut.(words.pulse), "#{name} on a pulse"
      assert_room_for at_rest, cut.(words.animate(1) { |art, t| art.move(right: t) }).move(left: 0), "#{name} on your own frames" unless name == :window
      assert_room_for at_rest, cut.(words.pulse.when_clicked), "#{name} on a reaction"
      assert_room_for at_rest, cut.(words.fade.pulse), "#{name} on two words"
    end
    canvas = ->(art) { B.union(canvas_areas(art)) }
    assert_operator canvas.(words.pulse(to: 2).glowing(2)).x1, :>=, 4 * WIDE, "as big as it gets"
    assert_operator canvas.(words.spin.glowing(2)).y1, :>=, 2 * WIDE, "as it turns"
    assert_operator canvas.(words.sway(by: 90).glowing(2)).y1, :>=, 2 * WIDE
    assert_operator canvas.(words.drift(right: 50).glowing(2)).x1, :>=, 2 * WIDE + 50
    assert_operator canvas.(words.bounce(height: 50).glowing(2)).y0, :<=, -18 - 50
    assert_operator canvas.(words.orbit(radius: 50).glowing(2)).x1, :>=, 2 * WIDE + 50
    assert_operator canvas.([words, words].to_art.in_column.pulse.one_by_one.glowing(2)).x1, :>=, 2 * WIDE
    low = by(:music, :low)
    assert_operator canvas.(words.scale(1 + low).glowing(2)).x1, :>=, 4 * WIDE, "where the value is 1"
    assert_operator canvas.(text("MOMO", size: 18 + low * 18).glowing(2)).x1, :>=, 2 * WIDE
    assert_operator canvas.(words.animate(1) { |art, t| art.scale(1 + Math.sin(t * Math::PI)) }.glowing(2)).x1, :>=, 4 * WIDE, "in your own frames"
    # Frames that a Canvas reel writes as numbers that change, each measured on the way.
    many = words.animate(1) { |art, t| art.repeat(9).change_each { |one, u| one.move(down: 40 * u).rotate(t * 20 * u) } }
    assert_operator canvas.(many.glowing(2)).x1, :>=, 2 * WIDE
  end

  # Every slice shares one picture, which keeps its ends; what cuts the
  # slices is the wedge of each, words or not (kaleidoscope_test.rb).
  def test_words_in_a_kaleidoscope
    [words.glowing(2).kaleidoscope(3), words.glowing(2).kaleidoscope(4, mirror: false), words.pulse.glowing(2).kaleidoscope(3)].each do |art|
      found = looks_of(art).filter_map { _1["region"] if _1["effects"].any? { |name, *| name == "glow" } }
      refute_empty found
      found.each { |x, _, w, _| assert_operator [-x, x + w].min, :>=, 2 * WIDE }
    end
  end

  # --- and nothing else ---------------------------------------------------------

  # Words are lined up and shown by their box as ever: each of these looks for
  # its place, its view and its gradient as a rectangle of that size does.
  def test_words_take_the_place_they_always_took
    box = words.bounds
    plain = rect(box.width, box.height)
    [*CUTS.values, ->(art) { art }, ->(art) { art.colored(**GREEN) }, ->(art) { art.beside(circle(9), gap: 3).glowing(4).above(square(5)) },
     ->(art) { art.repeat(3).in_grid.colored(**GREEN, around: true) }, ->(art) { art.rotate(30).glowing(3).repeat(5).in_ring }].each do |change|
      expected, found = [plain, words].map { change.(_1) }
      assert_equal expected.bounds, found.bounds
      views = [expected, found, expected.pulse, found.pulse].map { |art| %i[svg canvas].map { Asobi::Reel.of(art, renderer: _1)["view"] } }
      assert_equal views[0], views[1]
      assert_equal views[2], views[3]
      gradients = [expected, found].map { [_1.svg.scan(/<(?:linear|radial)Gradient [^>]*/).map { |tag| tag.sub(/id="[^"]*"/, "") }, Asobi::Reel.of(_1, renderer: :canvas)["gradients"]] }
      assert_equal(*gradients)
    end
  end

  # A picture without words has nothing to say about them, nor have words
  # that a window cuts: its area is the window's.
  # Only a letter is there, out of the box of its words: a window all the
  # same, and a shadow. It takes a point of that box (words that a window
  # wipes over take the place they always took).
  def test_words_cut_to_a_letter_out_of_their_box
    letter = text("WWWW", size: 50).clipped_by(rect(30, 80).move(right: 80))
    assert_equal B.new(60.0, 0.0, 60.0, 0.0), letter.bounds
    assert_includes square(300).clipped_by(letter).to_svg, "<mask"
    assert_includes letter.shadowed(right: 40, blur: 0).to_svg, "<filter"
    assert_nil text("WWWW", size: 50).clipped_by(rect(30, 80).move(right: 300)).box(Asobi::IDENTITY)
    wiped = text("asobi", size: 40).animate(2) { |s, t| s.clipped_by(rect(20, 60).move(right: -120 + (240 * t))) }
    assert_equal text("asobi", size: 40).bounds, wiped.bounds
  end

  # A part that moves says where its letters may reach: what is see-through
  # is drawn on a layer cut to it, and a click looks there.
  def test_the_room_of_words_that_move_has_their_ends
    wide = words("WWWWW")
    { fade: wide.bounce.fade, click: wide.bounce.when_clicked, beside: wide.pulse.on(circle(2)).opacity(0.5),
      animate: wide.animate(1) { |s, t| s.move(right: t) }.opacity(0.5) }.each do |name, art|
      rooms = JSON.generate(Asobi::Reel.of(art, renderer: :canvas)["scene"]).scan(/\[(-?[\d.]+),(-?[\d.]+),([\d.]+),([\d.]+)\]/).map { |x, _, w, _| [x.to_f, x.to_f + w.to_f] }
      refute_empty rooms, name
      rooms.each { |from, to| assert_operator from, :<=, -2.5 * WIDE + 1e-6, name; assert_operator to, :>=, 2.5 * WIDE - 1e-6, name }
    end
  end

  # What letters reached in another frame is no part of a picture.
  def test_equal_pictures_equal_areas
    wide = text("WWWW", size: 50)
    one, other = [rect(120, 60), wide].map { |last| circle(5).animate(1) { |c, t| t < 0.5 ? c : last }.colored(**GREEN).at(0).change_each { wide } }
    assert_equal one, other
    assert_equal one.to_svg, other.to_svg
  end

  def test_other_pictures_are_cut_as_ever
    [circle, rect(20, 5).glowing(3), star.repeat(5).in_ring.pulse.at(0.3), circle(9).clipped_by(square(5))].each { assert_nil _1.bounds.words }
    assert_equal areas(rect(300, 300).clipped_by(circle(20)).glowing(2)), areas(words.repeat(4).in_column.clipped_by(circle(20)).glowing(2))
    inside = words.on(circle(90)) # all of them well inside something bigger
    assert_equal areas(circle(90).glowing(2)), areas(inside.glowing(2))
  end

  # What the letters may reach is no part of a box: it is not seen, and boxes
  # with the same numbers are the same.
  def test_the_note_is_no_part_of_the_box
    noted = words.bounds
    bare = B.new(*noted.deconstruct)
    assert_nil bare.words
    assert_equal bare, noted
    assert_equal bare.hash, noted.hash
    assert_equal bare.inspect, noted.inspect
    assert_equal bare.to_h, noted.to_h
    assert_predicate noted, :frozen?
    assert_operator noted.words.x1, :>, noted.x1
    assert_equal noted.words.moved(1, 2), noted.moved(1, 2).words
    assert_equal noted.words.grow(3), noted.grow(3).words
  end

  # --- in a browser -------------------------------------------------------------

  # The ink of words with an effect reaches at least as far, each way, as
  # that of the same words without it, whatever the font here is. (0.5.1 took
  # 15 of 121 pixels off "MOMO".)
  def test_no_ink_is_lost_in_a_browser
    size = [420, 160]
    alike = [words, words("WWWWWWWW", font: "Helvetica"), words("SUMMER"), words("gypsy").flush_to(x: :left, y: :bottom),
             words("WOW").flush_to(x: :right), words("WOW").scale(2, height: 0.7), words("WOW").rotate(20)]
    pairs = alike.flat_map { |plain| CUTS.map { |name, cut| ["#{name} on #{plain.inspect[0, 90]}", plain, cut.(plain)] } }
    moving = [["glow on a pulse", words.pulse, words.pulse.glowing(2)], ["blur in a pulse", words.pulse, words.blurred(0.5).pulse]]
    assert_no_ink_lost size, pairs.map { [*_1, nil] } + moving.map { [*_1, 0.5] }
  end

  # Nor of words with a weight, or with room between their letters.
  def test_no_ink_of_words_with_a_weight_and_a_spacing_is_lost_in_a_browser
    size = [620, 160]
    alike = [words("MOMO", weight: :bold), words("WWWW", font: "Helvetica", weight: 1000, spacing: 9), words("SUMMER", spacing: 60), words("gypsy", spacing: 40).flush_to(x: :left, y: :bottom),
             words("WOW", weight: :bold, spacing: 90).flush_to(x: :right), words("iiiii", spacing: -60), words("iiiii", spacing: -50).flush_to(x: :left), words("WOW", spacing: 0.5).rotate(20)]
    pairs = alike.flat_map { |plain| CUTS.map { |name, cut| ["#{name} on #{plain.inspect[0, 120]}", plain, cut.(plain), nil] } }
    moving = words("WOW", weight: :bold, spacing: 80).pulse
    assert_no_ink_lost size, pairs << ["glow on a pulse", moving, moving.glowing(2), 0.5]
  end

  # The letters are where the words without a spacing are: around the same
  # middle, or from the same side, only further apart. (A browser puts the
  # spacing after the last letter too.) A pixel or so is the fonts' own.
  def test_letters_keep_to_their_place_with_a_spacing_in_a_browser
    size = [620, 160]
    # How much of what the spacing adds goes to the left and to the right.
    tries = { nil => [-0.5, 0.5], :left => [0, 1], :right => [-1, 0] }.flat_map do |side, ends|
      [["HHHHH", 24], ["HHHHH", 0.5], ["HHHHH", -6], ["HHHHH", -20], ["あいう", 30], ["H", 50]].product(%i[normal bold]).map do |(string, spacing), weight|
        pair = [nil, spacing].map do |given|
          art = words(string, weight:, spacing: given)
          art.flush_to(x: side).move(left: { left: art.bounds.x0, right: art.bounds.x1 }.fetch(side, 0)) # (that side in the middle)
        end
        ["#{string} with #{spacing}, #{weight}, #{side || "centred"}", ends.map { _1 * (string.length - 1) * spacing }, *pair]
      end
    end
    found = ink(size, tries.flat_map { |*, plain, apart| painted(plain, size) + painted(apart, size) })
    tries.zip(found.each_slice(4)).each do |(name, (left, right), *), (svg, canvas, apart_svg, apart_canvas)|
      { svg: [svg, apart_svg], canvas: [canvas, apart_canvas] }.each do |renderer, (plain, apart)|
        said = "#{name}, #{renderer}: #{plain} and #{apart}"
        assert_in_delta plain[0] + left, apart[0], 1.6, said
        assert_in_delta plain[2] + right, apart[2], 1.6, said
        assert_equal plain.values_at(1, 3), apart.values_at(1, 3), said
      end
      apart_svg.zip(apart_canvas) { |a, b| assert_in_delta a, b, 1, "#{name}: #{apart_svg} in svg, #{apart_canvas} on canvas" }
    end
  end

  def test_bold_words_are_bolder_in_a_browser
    size = [620, 160]
    light, heavy, moving = [words("HHHHH"), words("HHHHH", weight: :bold), words("H").animate(1) { |_, t| words("HHHHH", weight: 100 + (800 * t)) }]
                           .zip([nil, nil, 0.9]).map { |art, seconds| ink(size, painted(art, size, seconds)) }
    light.zip(heavy, moving) { |a, *others| others.each { |b| assert_operator b[2] - b[0], :>, a[2] - a[0] } }
  end

  # A canvas keeps the spacing it has when it gets another font: the words
  # drawn between some with a weight and a spacing (white here, so not seen on
  # the paper) are as they are between plain ones, on the canvas, on layers,
  # where they move and where many turned letters are copied from a sheet.
  def test_the_words_drawn_next_have_no_weight_and_spacing_of_others_in_a_browser
    size = [620, 160]
    black = words("asobi")
    whites = [{}, { weight: :bold, spacing: 25 }].map { words("asobi", **_1).colored(:white) }
    between = ->(art, white) { [white, art, white].to_art.in_column(gap: 8) }
    turned = ->(art, white) { Asobi::Many.new(Array.new(400) { |i| (i.odd? ? art : white).rotate(0.01 * (i + 1)).move(right: i.odd? ? 200 : -200) }) }
    tries = { "side by side" => [between, nil], "each on a layer" => [->(art, white) { between.(art.glowing(3), white.glowing(3, color: :white)) }, nil],
              "all on a layer" => [->(art, white) { between.(art, white).glowing(3) }, nil], "moving" => [->(art, white) { between.(art, white).drift(right: 40) }, 0.4],
              "each moving" => [->(art, white) { between.(art.drift(right: 40), white.drift(right: 40)) }, 0.4], "copied from a sheet" => [turned, nil] }
    pictures = tries.values.flat_map { |make, seconds| whites.flat_map { painted(make.(black, _1), size, seconds) } }
    found = ink(size, pictures.map { _1[:kind] == "canvas" ? _1.merge(draws: 6) : _1 })
    tries.keys.zip(found.each_slice(4)) do |name, (svg, canvas, svg_after, canvas_after)|
      assert_equal svg, svg_after, "#{name}, svg"
      assert_equal canvas, canvas_after, "#{name}, canvas"
    end
  end

  # The slices of a kaleidoscope of words reach as far as with wedges that
  # have no far side at all: only their straight sides cut the words. (0.5.2
  # took 14 pixels off either end of the first.)
  def test_a_kaleidoscope_cuts_words_only_at_its_wedges_in_a_browser
    wow = words("WOW")
    long = words("SUMMER")
    still = [[wow, 2, true], [wow, 2, false], [long.rotate(90), 6, true], [long.rotate(90), 6, false], [wow.move(right: 60), 4, true],
             [long.flush_to(x: :left), 2, true], [wow.on(circle(20).colored(:gold)), 2, true], [words.move(left: 60, down: 50), 4, true],
             [wow.opacity(0.5).rotate(90), 3, true], [wow.rotate(90).glowing(2), 4, true]]
    moving = [[wow.spin(every: 4), 4, false], [wow.pulse(to: 1.5, every: 1), 2, true],
              [wow.animate(1) { |art, t| art.rotate(90).move(right: 20 * t) }, 6, true]]
    tries = (still.map { [*_1, nil] } + moving.map { [*_1, 0.7] }).map do |art, n, mirror, seconds|
      k = art.kaleidoscope(n, mirror:)
      ["#{art.inspect[0, 90]} in #{n}, mirror: #{mirror}", without_far_sides(k, mirror ? 180.0 / n : 360.0 / n, mirror), k, seconds]
    end
    tries << ["a kaleidoscope in a kaleidoscope", without_far_sides(wow.kaleidoscope(2), 90.0, true), wow.kaleidoscope(2).kaleidoscope(2), nil]
    assert_no_ink_lost [440, 440], tries
  end

  # The kaleidoscope +k+ with each window a wedge +width+ degrees wide that
  # reaches off the paper.
  def without_far_sides(k, width, mirror)
    Asobi.change(k) do |slices|
      Asobi::Many.new(slices.each_with_index.map do |slice, i|
        from = (i * width) - (mirror ? 0 : width / 2)
        corners = [[0.0, 0.0], *[from, from + (width / 2), from + width].map { Asobi::Geometry.polar(2000.0, _1) }]
        Asobi::Styled.new(slice.art, { effects: { clip: Asobi::Tiling.new(Asobi::Path.polyline(corners, closed: true)) } })
      end)
    end
  end

  # +tries+: [name, a picture or motion, the same as it may be cut, at which
  # second (nil: a still picture)], on paper of +size+. The ink of the second
  # reaches as far each way as that of the first, in both renderers.
  def assert_no_ink_lost(size, tries)
    found = ink(size, tries.flat_map { |_, *arts, seconds| arts.flat_map { painted(_1, size, seconds) } })
    tries.map(&:first).zip(found.each_slice(4)).each do |name, (svg, canvas, cut_svg, cut_canvas)|
      { svg: [svg, cut_svg], canvas: [canvas, cut_canvas] }.each do |renderer, (plain, cut)|
        lost = [cut[0] - plain[0], cut[1] - plain[1], plain[2] - cut[2], plain[3] - cut[3]]
        assert_operator lost.max, :<=, 1, "#{name}, #{renderer}: #{lost} pixels lost on the left, top, right and bottom"
      end
    end
  end

  # The edges [left, top, right, bottom] of the ink of each of +pictures+ (see painted).
  def ink(size, pictures)
    node = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { File.join(_1, "node") }.find { File.executable?(_1) }
    skip "node is not installed" unless node

    Dir.mktmpdir("asobi-words") do |dir|
      file = File.join(dir, "pictures.json")
      File.write(file, JSON.generate(size:, pictures:))
      out, err, status = capture3_utf8(node, File.join(__dir__, "web", "word-areas-check.mjs"), file)
      skip "Chrome is not installed (set CHROME=/path/to/chrome)" if status.exitstatus == 2
      assert status.success?, err
      JSON.parse(out)
    end
  end

  # +art+ as pixels.mjs paints it: its SVG and its Canvas reel, a motion at
  # +seconds+.
  def painted(art, paper, seconds = nil)
    reel = Asobi::Reel.of(art, renderer: :canvas, paper:)
    canvas = { kind: "canvas", label: "canvas", reel:, background: "white", options: { t: seconds || 0 } }
    [{ kind: "svg", label: "svg", text: (seconds ? art.at(seconds) : art).to_svg(paper:) }, canvas]
  end
end
