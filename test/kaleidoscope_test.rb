# frozen_string_literal: true

require "test_helper"
require "json"
require "open3"
require "rbconfig"

# kaleidoscope: a wedge of the picture laid round the circle (DESIGN.md
# sections 5 and 14).
class KaleidoscopeTest < Minitest::Test
  def flower = petal(20, 10).repeat(8).in_fan.colored(:crimson, :navy)

  # The picture every slice shows: one and the same object, marked as
  # shared (Asobi::Shared), which the first slice shows unturned.
  def shared(kaleidoscope) = kaleidoscope.items.first.art
  def inside(kaleidoscope) = shared(kaleidoscope).art

  # Each slice's window, where the slice lies, as [x, y] corners.
  def windows(kaleidoscope)
    kaleidoscope.map { |slice| slice.style[:effects][:clip].art.commands.filter_map { |name, *xy| xy unless name == :close } }
  end

  # Is the point inside a convex polygon (edges included)?
  def inside?(corners, x, y)
    signs = corners.each_with_index.map do |(ax, ay), i|
      bx, by = corners[(i + 1) % corners.size]
      (bx - ax) * (y - ay) - (by - ay) * (x - ax)
    end
    signs.all? { _1 >= -1e-9 } || signs.all? { _1 <= 1e-9 }
  end

  # How far the point is from a convex polygon (0 inside).
  def distance(corners, x, y)
    return 0.0 if inside?(corners, x, y)

    corners.each_with_index.map do |(ax, ay), i|
      bx, by = corners[(i + 1) % corners.size]
      t = (((x - ax) * (bx - ax)) + ((y - ay) * (by - ay))) / [((bx - ax)**2) + ((by - ay)**2), 1e-12].max
      t = t.clamp(0.0, 1.0)
      Math.hypot(x - (ax + (bx - ax) * t), y - (ay + (by - ay) * t))
    end.min
  end

  # The matrix that puts each slice's picture in its place (the first
  # slice's is not turned).
  def places(kaleidoscope) = kaleidoscope.each_with_index.map { |slice, i| i.zero? ? Asobi::IDENTITY : slice.art.matrix }

  # How many slices' windows hold the point (x, y).
  def seen_by(kaleidoscope, x, y) = windows(kaleidoscope).count { inside?(_1, x, y) }

  def assert_matrix(expected, actual, message = nil)
    %i[a b c d e f].each { assert_in_delta expected.public_send(_1), actual.public_send(_1), 1e-9, message }
  end

  # The mirror line at +degrees+ (clockwise from straight up).
  def reflection(degrees) = Asobi::Affine.rotate(2 * degrees) * Asobi::Affine.scale(-1, 1)

  def test_a_many_of_slices_clockwise_from_the_top
    k = star.kaleidoscope
    assert_instance_of Asobi::Many, k
    assert_equal 12, k.size # 6 slices and their mirror images
    assert_equal 10, star.kaleidoscope(5).size
    assert_equal 5, star.kaleidoscope(5, mirror: false).size
    assert_equal 4, star.kaleidoscope(2).size
    assert_equal star.kaleidoscope(8), star.kaleidoscope(slices: 8)
    assert_equal star.kaleidoscope, star.kaleidoscope(6, mirror: true)
    assert_equal star.kaleidoscope(6), star.kaleidoscope(6.0)
  end

  def test_every_slice_shows_one_picture_through_its_own_window
    k = flower.kaleidoscope(6)
    picture = shared(k)
    assert_instance_of Asobi::Shared, picture
    k.each_with_index do |slice, i|
      assert_instance_of Asobi::Styled, slice
      assert_instance_of Asobi::Tiling, slice.style[:effects][:clip]
      assert_same picture, (i.zero? ? slice.art : slice.art.art) # so a renderer works it out once
    end
    svg = k.svg
    assert_equal 12, svg.scan(%r{<clipPath id="asobi-[0-9a-z]+"><path d="[^"]*"/></clipPath>}).size # a window for each slice
    refute_includes svg, "<mask"
    refute_includes svg, "crispEdges"
    # the slices added up (each cut by its window, as one picture), all in a group of their own
    slice = %r{<g style="mix-blend-mode:plus-lighter" clip-path="url\(#asobi-[0-9a-z]+\)"><g style="isolation:isolate">}
    assert_equal 12, svg.scan(slice).size
    assert_match %r{\A<defs>.*</defs><g style="isolation:isolate">(?:#{slice}.*?</g></g>){12}</g>\z}, svg
    # the picture written once, and a <use> of it in every slice
    definitions = svg.scan(/<g id="(asobi-[0-9a-z]+)">/).flatten
    assert_equal 1, definitions.size
    assert_equal 12, svg.scan("<use ").size
    assert_equal 12, svg.scan(%(<use href="##{definitions.first}"/>)).size
    assert_equal 8, svg.scan(/<path d="M 0 0 C/).size # the 8 petals once, not 8 in every slice
  end

  # The shared picture is a definition like a mask or a gradient: its id is
  # made from what it draws, its own definitions sit beside it (never inside
  # it), and a slice alone is still complete.
  def test_the_shared_picture_is_one_definition_named_by_its_content
    k = flower.glowing(3).kaleidoscope(5)
    svg = k.svg
    id = svg[/<g id="(asobi-[0-9a-z]+)">/, 1]
    inner_defs, body = Asobi::SVG::Writer.split_defs(Asobi::SVG.fragment(inside(k)))
    assert_equal id, Asobi::SVG.id_for("<g>#{body}</g>"), "the id comes from the picture"
    assert_includes svg, %(<g id="#{id}">#{body}</g>)
    refute_includes body, "<defs>"
    assert(inner_defs.any? { _1.include?("<filter") }) # the glow's filter goes beside it
    inner_defs.each { assert_includes svg, _1 }
    assert_equal id, flower.glowing(3).kaleidoscope(5).svg[/<g id="(asobi-[0-9a-z]+)">/, 1]
    refute_equal id, flower.glowing(4).kaleidoscope(5).svg[/<g id="(asobi-[0-9a-z]+)">/, 1]
    alone = k[3].svg
    assert_includes alone, %(<g id="#{id}">)
    assert_includes alone, %(<use href="##{id}"/>)
    # two kaleidoscopes of one picture share the one definition
    both = [k, k.move(right: 80)].to_art.svg
    assert_equal 1, both.scan(%(<g id="#{id}">)).size
    assert_equal 20, both.scan(%(<use href="##{id}"/>)).size
  end

  # The box of all it can be reaches the first slice, and the picture itself
  # does not: it was blank for most of the slider.
  def test_a_picture_that_follows_a_value_is_seen_at_its_values
    size = by(:slider, :size)
    facing = ->(picture, n = 8, mirror = true) do
      count = mirror ? n * 2 : n
      Asobi::Kaleidoscope.facing(picture, n, mirror, count, 360.0 / count, mirror ? 0.0 : -180.0 / count).first
    end
    assert_equal facing[circle(6).move(right: 20)], facing[circle(6 + size * 14).move(right: 20)]
    refute_equal 0, facing[circle(6 + size * 14).move(right: 20)]
    assert_equal facing[circle(6).move(right: 20), 6, false], facing[circle(6 + size * 14).move(right: 20), 6, false]
    assert_includes 4..7, facing[circle(8).move(right: 20).rotate(size * 90)]
    # where the first slice sees it at every value, it stays that one
    assert_equal 0, facing[circle(6 + size * 14).move(up: 25, right: 5)]
    assert_equal 0, facing[circle(6 + size * 14)]
  end

  def test_every_frame_of_a_moving_kaleidoscope_writes_its_picture_once
    reel = Asobi::Reel.of(petal.repeat(8).in_fan.colored(:crimson, :navy).spin(every: 2).kaleidoscope(6), renderer: :svg)
    reel["frames"].each do |frame|
      ids = frame.scan(/<g id="(asobi-[0-9a-z]+)">/).flatten
      assert_equal 1, ids.size
      assert_equal 12, frame.scan(%(<use href="##{ids.first}"/>)).size
    end
    assert_equal reel["frames"].size, reel["frames"].map { _1[/<g id="(asobi-[0-9a-z]+)">/, 1] }.uniq.size # a new picture each frame
  end

  # A picture with a reacting part is written out in every slice: the player
  # puts the part's frames into each copy of its marker, and a click lands on
  # the copy itself.
  def test_a_reacting_part_is_drawn_in_every_slice_not_copied
    k = circle(3).pulse.when_clicked.move(up: 10).kaleidoscope(4)
    reel = Asobi::Reel.of(k, renderer: :svg)
    refute_includes reel["frames"][0], "<use"
    assert_equal 8, reel["frames"][0].scan("<!--asobi:p1-->").size
    assert_instance_of Asobi::Shared, shared(k) # still marked: a painter that can copy parts may
  end

  def test_with_mirrors_each_seam_is_a_mirror_line_and_the_ring_closes
    [2, 3, 5, 6, 7, 12].each do |n|
      span = 180.0 / n
      matrices = places(star.move(up: 5).kaleidoscope(n))
      assert_equal 2 * n, matrices.size
      matrices.each_with_index do |m, k|
        determinant = m.a * m.d - m.b * m.c
        assert_in_delta(k.even? ? 1 : -1, determinant, 1e-9, "slice #{k} of #{n}: every other one is mirrored")
        # Slice k + 1 is slice k reflected in the seam between them; for the
        # last one that seam is straight up again, so the ring closes.
        following = matrices[(k + 1) % (2 * n)]
        assert_matrix following, reflection((k + 1) * span) * m, "seam #{k + 1} of #{n}"
      end
    end
  end

  def test_without_mirrors_slices_are_only_turned
    [2, 5, 6].each do |n|
      matrices = places(star.move(up: 5).kaleidoscope(n, mirror: false))
      assert_equal n, matrices.size
      matrices.each_with_index { |m, k| assert_matrix Asobi::Affine.rotate(k * 360.0 / n), m }
    end
  end

  def test_the_windows_tile_the_circle_edge_to_edge
    disc = circle(40)
    [[6, true], [5, true], [7, true], [5, false], [2, false]].each do |n, mirror|
      k = disc.kaleidoscope(n, mirror:)
      seam = mirror ? 180.0 / n : 360.0 / n
      first_seam = mirror ? 0.0 : -seam / 2
      (0...72).each do |step|
        degrees = step * 5 + 1.25
        [0.5, 8, 20, 37].each do |r|
          assert_equal 1, seen_by(k, *Asobi::Geometry.polar(r, degrees)), "#{n} #{mirror}: #{degrees} degrees at #{r}"
        end
      end
      # On a seam the two neighbours meet edge to edge; just beside it, only one.
      [first_seam, first_seam + seam].each do |degrees|
        [1, 20, 39].each do |r|
          assert_equal 2, seen_by(k, *Asobi::Geometry.polar(r, degrees)), "#{n} on #{degrees}"
          [-0.01, 0.01].each { |d| assert_equal 1, seen_by(k, *Asobi::Geometry.polar(r, degrees + d)) }
        end
      end
    end
  end

  # Both windows that meet at a seam have exactly the same corners on it
  # (the same Floats, so the same numbers in the SVG): drawn with exact
  # edges, every pixel there then belongs to one slice only.
  def test_neighbouring_windows_share_their_corners_on_the_seam_exactly
    pictures = [star(5, 30).move(right: 12, up: 8), circle(40), text("asobi", size: 22).move(right: 26, up: 30)]
    [[6, true], [7, true], [5, false], [2, false]].each do |n, mirror|
      pictures.each do |picture|
        corners = windows(picture.kaleidoscope(n, mirror:))
        count = corners.size
        width = 360.0 / count
        first = mirror ? 0.0 : -width / 2
        corners.each_with_index do |window, i|
          ux, uy = Asobi::Geometry.polar(1.0, first + (i + 1) * width) # the seam after slice i
          on = ->(list) { list.select { |x, y| (ux * y - uy * x).abs < 1e-6 && ux * x + uy * y > -1e-6 }.sort }
          assert_equal on.(window), on.(corners[(i + 1) % count]), "#{picture.class} #{n} #{mirror}: seam #{i + 1}"
        end
      end
    end
  end

  def test_the_window_is_the_wedge_cut_to_the_picture_so_nothing_is_cut_at_the_rim
    pic = star(5, 30).move(right: 12, up: 8)
    corners = windows(pic.kaleidoscope(6)).first # the first slice is not turned
    box = pic.bounds
    # Every point of the picture's box that lies in the wedge (0 to 30
    # degrees) is inside the window.
    (0..20).each do |i|
      (0..20).each do |j|
        x = box.x0 + box.width * i / 20.0
        y = box.y0 + box.height * j / 20.0
        degrees = Math.atan2(x, -y) * 180 / Math::PI
        next unless degrees.between?(0, 30)

        assert inside?(corners, x, y), "#{x}, #{y} is cut off"
      end
    end
    # The window stays within the wedge: no overlap with its neighbours.
    corners.each do |x, y|
      next if Math.hypot(x, y) < 1e-9 # the point at the centre

      degrees = Math.atan2(x, -y) * 180 / Math::PI
      assert degrees.between?(-1e-9, 30 + 1e-9), "corner at #{degrees} degrees"
    end
  end

  # The box of words is an estimate, and letters may reach out of it
  # (Box#words): they are cut by the wedge, never where their box ends.
  def test_words_are_cut_by_the_wedge_alone
    wow = text("WOW", size: 36)
    pictures = [wow, wow.move(right: 60), wow.rotate(30).move(down: 40), text("SUMMER", size: 36).rotate(90),
                wow.flush_to(x: :left).move(up: 20), wow.on(circle(20)), wow.kaleidoscope(3)]
    pictures.product([[2, true], [4, true], [6, true], [2, false], [5, false]]).each do |picture, (n, mirror)|
      k = picture.kaleidoscope(n, mirror:)
      name = "#{picture.inspect[0, 80]} #{n} #{mirror}"
      width = (mirror ? 180.0 : 360.0) / n
      from = (mirror ? 0.0 : -width / 2) + facing(k) * width
      corners = windows(k)[facing(k)]
      in_wedge = ->(x, y, spare = 0) { ((Math.atan2(x, -y) * 180 / Math::PI) - from + spare) % 360 <= width + 2 * spare }
      art, turned = picture.is_a?(Asobi::Transformed) ? [picture.art, picture.matrix] : [picture, Asobi::IDENTITY]
      reach = art.bounds.whole
      assert_operator reach.width, :>, art.bounds.width, name
      (0..20).to_a.product((0..20).to_a).each do |i, j|
        x, y = turned.apply(reach.x0 + reach.width * i / 20.0, reach.y0 + reach.height * j / 20.0)
        assert inside?(corners, x, y), "#{name}: #{x}, #{y} is cut off" if in_wedge.(x, y)
      end
      corners.each { |x, y| assert in_wedge.(x, y, 1e-6), "#{name}: a corner out of the wedge" unless Math.hypot(x, y) < 1e-9 }
    end
    # 54 to the side and 28.8 up, and a little: as the reels have it.
    assert_includes wow.kaleidoscope(2).to_svg, '<path d="M 0 -35.2 L 60.4 -35.2 L 60.4 0 L 0 0 Z"/>'
    assert_includes Asobi::Reel.of(wow.kaleidoscope(2), renderer: :canvas)["shapes"].map { _1[1] }, [0, 0, -35.2, 1, 60.4, -35.2, 1, 60.4, 0, 1, 0, 0, 4]
  end

  def test_only_words_need_a_wider_window
    plans = ->(k) { k.map { _1.style[:effects][:clip].plan } }
    wow = text("WOW", size: 36)
    assert_equal [nil] * 12, plans.(flower.kaleidoscope)
    assert_equal [nil] * 12, plans.(wow.on(circle(90)).kaleidoscope) # all of them well inside something bigger
    assert_equal 12, plans.(wow.kaleidoscope).compact.size
    assert_equal 12, plans.(wow.spin.kaleidoscope.at(0.3)).compact.size
    # The window that their box asks for says how big a slice is, as it would for a plain shape.
    plain = rect(wow.bounds.width, wow.bounds.height)
    assert_equal plain.kaleidoscope.map(&:bounds), wow.kaleidoscope.map(&:bounds)
    assert_equal windows(plain.kaleidoscope), plans.(wow.kaleidoscope).map { |path| path.commands.filter_map { |name, *xy| xy unless name == :close } }
  end

  # A word that only its letters bring into the wedge is not left out.
  def test_slices_keep_a_word_whose_letters_may_show
    word = text("WWWW", size: 36).flush_to(x: :left)
    seen, gone = [95, 135].map { |left| word.move(left:, up: 40) } # its box ends 52 and 92 left of the wedge
    k = Asobi::Many.new([circle(5), seen, gone]).kaleidoscope(6)
    assert_equal 0, facing(k)
    assert_equal [circle(5), seen], inside(k).items
  end

  def test_what_lies_on_the_seam_is_mirrored_into_a_whole
    k = circle(10).move(up: 30).kaleidoscope(6)
    # Half the dot and its mirror image make a whole dot, six times round.
    assert_box k.bounds, -(30 * Math.sin(Math::PI / 3) + 10), -40, 30 * Math.sin(Math::PI / 3) + 10, 40, 0.1
    assert_box k[0].bounds, 0, -40, 10, -20, 0.1
    assert_box k[11].bounds, -10, -40, 0, -20, 0.1
  end

  def test_the_bounds_are_about_what_is_seen
    word = text("asobi", size: 22).move(right: 26, up: 30)
    reach = word.kaleidoscope(8).bounds
    # Only the part of the word in the 22.5 degree wedge is seen, within 48 of the centre.
    assert_operator reach.width, :<, 2 * 48
    assert_operator reach.height, :<, 2 * 48
  end

  # The wider window of words is room for their letters, no more: turned
  # round, a kaleidoscope of words is as big as one of a plain shape with
  # the same box.
  def test_a_turning_kaleidoscope_of_words_is_as_big_as_its_box_says
    wow = text("WOW", size: 36)
    plain = rect(wow.bounds.width, wow.bounds.height)
    moves = [->(k) { k.spin }, ->(k) { k.glowing(3).spin }, ->(k) { k.sway(by: 40) }, ->(k) { k.rotate(20).pulse.spin }]
    places = [->(art) { art }, ->(art) { art.move(up: 40) }, ->(art) { art.rotate(50).move(right: 60) }, ->(art) { art.pulse }]
    [[2, true], [4, true], [6, true], [5, false]].product(places, moves) do |(n, mirror), place, move|
      expected, found = [plain, wow].map { move.(place.(_1).kaleidoscope(n, mirror:)) }
      assert_equal expected.bounds, found.bounds, "#{n} #{mirror}"
      views = [expected, found].map { Asobi::Reel.of(_1, renderer: :canvas)["view"] }
      assert_equal(*views, "#{n} #{mirror}")
    end
  end

  # Words beside the wedge, with only a corner of their box in it, or a gap
  # between two letters: the slice that sees most of them looks. (It was blank,
  # and the picture 11 to 51 across.)
  def test_words_beside_the_wedge_are_looked_at
    [["MOMO", 30, -30, 30, 6, true], ["MOMO", 60, -30, 0, 3, true], ["MOMO", 120, 30, 30, 3, true], ["WOW", 60, 30, 30, 3, true],
     ["WOW", 120, 30, 0, 6, false], ["WOW", 330, -30, 30, 6, false], ["asobi", 150, 0, 30, 6, true], ["asobi", 0, 40, 20, 6, true]].each do |string, degrees, right, down, n, mirror|
      word = text(string, size: 36).rotate(degrees).move(right:, down:)
      [word, word.colored(:red), word + Asobi::Space.new(w: 1, h: 1), word.scale(2)].each do |picture|
        k = picture.kaleidoscope(n, mirror:)
        assert_operator [k.width, k.height].min, :>, 100, "#{string} #{degrees}"
      end
    end
    # In the middle the first slice sees letters, and nothing is turned.
    assert_box text("asobi", size: 36).kaleidoscope(6).bounds, -32.33, -28, 32.33, 28, 0.005
    refute_nil text(" ", size: 36).move(right: 40, down: 20).kaleidoscope(6), "nothing to look for"
  end

  def test_a_motion_in_is_a_motion_out_with_one_window_for_the_whole_loop
    orbiting = star.orbit(30)
    k = orbiting.kaleidoscope(8)
    assert_instance_of Asobi::Motion, k
    assert_equal 4.0, k.every
    windows_at = [0, 0.7, 1.9, 3.3].map { |t| k.at(t).map { _1.style[:effects][:clip] } }
    windows_at.each { |list| list.each_with_index { |w, i| assert_same windows_at.first[i], w } }
    [0, 0.7, 1.9, 3.3].each { assert_equal 16, k.at(_1).size }
    # The window holds the star wherever it is in the wedge during the loop.
    corners = windows(k.at(0)).first
    (0...40).each do |step|
      box = orbiting.at(step / 10.0).bounds
      [[box.x0, box.y0], [box.x1, box.y0], [box.x0, box.y1], [box.x1, box.y1], [box.cx, box.cy]].each do |x, y|
        degrees = Math.atan2(x, -y) * 180 / Math::PI
        assert inside?(corners, x, y), "cut off at #{step / 10.0}s" if degrees.between?(0, 22.5)
      end
    end
    spinning = flower.kaleidoscope(6).spin(every: 8)
    assert_instance_of Asobi::Motion, spinning
    assert_equal flower.kaleidoscope(6).rotate(90), spinning.at(2)
  end

  def test_a_reacting_part_stays_one_part
    k = circle(3).pulse.when_clicked.move(up: 10).kaleidoscope(4)
    assert_instance_of Asobi::Many, k
    reel = Asobi::Reel.of(k, renderer: :svg)
    assert_equal %w[p1], reel["parts"].keys
    assert_equal 8, reel["frames"][0].scan("<!--asobi:p1-->").size
  end

  def test_equal_pictures_give_equal_kaleidoscopes_and_svg
    assert_equal flower.kaleidoscope(5), flower.kaleidoscope(5)
    assert_equal flower.kaleidoscope(5).to_svg, flower.kaleidoscope(5).to_svg
    refute_equal flower.kaleidoscope(5), flower.kaleidoscope(5, mirror: false)
    ids = flower.kaleidoscope(5).to_svg.scan(/id="(asobi-[0-9a-z]+)"/).flatten
    assert_equal 11, ids.uniq.size # one window for each slice, and the shared picture
    assert_equal ids, flower.kaleidoscope(5).svg.scan(/id="(asobi-[0-9a-z]+)"/).flatten
  end

  def test_nothing_draws_nothing
    assert_equal nothing, nothing.kaleidoscope
    assert_equal "", nothing.kaleidoscope(5, mirror: false).svg
    empty = nothing.spin.kaleidoscope
    assert_instance_of Asobi::Motion, empty
    assert_equal "", empty.at(1).svg
  end

  # --- a picture away from straight up ------------------------------------

  # Which slice shows the picture unturned (the one that looks at it).
  def facing(kaleidoscope) = kaleidoscope.items.index { _1.art.is_a?(Asobi::Shared) }
  def matrices(kaleidoscope) = kaleidoscope.map { _1.art.is_a?(Asobi::Transformed) ? _1.art.matrix : Asobi::IDENTITY }

  # Placed anywhere, a picture still becomes a kaleidoscope: when the
  # usual wedge would show nothing, the slice facing the picture looks at
  # it instead.
  def test_a_picture_away_from_the_wedge_is_seen_by_the_slice_facing_it
    k = circle(8).move(right: 20).kaleidoscope(6)
    assert_equal 12, k.size
    assert_includes [2, 3], facing(k) # the slices either side of 90 degrees
    # Six whole dots round the circle, as from circle(8).move(up: 20).
    assert_box k.bounds, -28, -(20 * Math.sin(Math::PI / 3) + 8), 28, 20 * Math.sin(Math::PI / 3) + 8, 0.1
    [star.move(down: 30).kaleidoscope, star.move(left: 40).kaleidoscope, star.move(left: 40, down: 10).kaleidoscope(7),
     circle(8).move(right: 20).kaleidoscope(5, mirror: false), heart.move(down: 50, right: 5).kaleidoscope(3)].each do |turned|
      refute_empty turned.svg
      assert_includes turned.svg, "<use "
      assert_operator turned.bounds.width, :>, 10
    end
  end

  # The box of the picture may reach into a wedge where there is nothing of
  # the picture itself: beside a point of the star, between two dots.
  def test_a_slice_that_catches_only_an_empty_corner_of_the_box_does_not_look
    dots = circle(5).repeat(2).in_column(gap: 40)
    [star(5, 25).move(right: 30).kaleidoscope(5), triangle(24).move(right: 25, up: 25).kaleidoscope(6),
     dots.move(right: 30).kaleidoscope(8), dots.move(right: 30).kaleidoscope(8, mirror: false), dots.move(down: 30).kaleidoscope(3),
     rect(4, 60).move(down: 30).kaleidoscope(3), circle(4).repeat(2).in_row(gap: 40).kaleidoscope(6),
     circle(3).repeat(5).in_ring(22).move(right: 30).kaleidoscope(5)].each_with_index do |k, i|
      refute_nil facing(k), "picture #{i} is looked at by the slice where it is"
    end
    dot = circle(5).move(right: 30, up: 22.5)
    assert_equal dot.kaleidoscope(8).size, dots.move(right: 30).kaleidoscope(8).size
  end

  # What is not to be seen does not count: a gap, a clear picture, a window
  # that leaves nothing of it.
  def test_a_slice_does_not_look_at_what_is_not_there
    far = circle(4).move(right: 50)
    [space(10) + far, square.opacity(0) + far].each_with_index do |picture, i|
      refute_equal ["group", []], Asobi::Reel.of(picture.kaleidoscope(6), renderer: :canvas)["scene"], "picture #{i} is blank"
    end
    nothing = circle.clipped_by(circle.move(right: 16, up: 16))
    assert_box (square + nothing).kaleidoscope(4).bounds, *square.kaleidoscope(4).bounds.then { [_1.x0, _1.y0, _1.x1, _1.y1] }
  end

  def test_the_facing_slice_shows_the_picture_where_it_is
    pic = star(5, 20).move(down: 40, left: 6)
    k = pic.kaleidoscope(6)
    j = facing(k)
    refute_nil j
    corners = windows(k)[j]
    # Every point of the picture's box in that slice's wedge is inside its window.
    from = j * 30.0
    box = pic.bounds
    (0..20).each do |a|
      (0..20).each do |b|
        x = box.x0 + box.width * a / 20.0
        y = box.y0 + box.height * b / 20.0
        degrees = (Math.atan2(x, -y) * 180 / Math::PI) % 360
        assert inside?(corners, x, y), "#{x}, #{y} is cut off" if degrees.between?(from, from + 30)
      end
    end
    # The same as turning the picture into the first wedge and back.
    back = pic.rotate(-from).kaleidoscope(6).rotate(from)
    assert_equal 0, facing(pic.rotate(-from).kaleidoscope(6))
    assert_box k.bounds, *back.bounds.then { [_1.x0, _1.y0, _1.x1, _1.y1] }, 1e-6
  end

  def test_turned_the_seams_are_still_mirror_lines_and_the_ring_closes
    [2, 3, 5, 6, 7, 12].each do |n|
      span = 180.0 / n
      k = star.move(down: 30, left: 4).kaleidoscope(n)
      refute_equal 0, facing(k)
      ms = matrices(k)
      assert_equal 2 * n, ms.size
      ms.each_with_index do |m, i|
        following = ms[(i + 1) % (2 * n)]
        assert_matrix following, reflection((i + 1) * span) * m, "seam #{i + 1} of #{n}"
      end
    end
    [2, 5, 6].each do |n|
      k = star.move(down: 30).kaleidoscope(n, mirror: false)
      ms = matrices(k)
      j = facing(k)
      ms.each_with_index { |m, i| assert_matrix Asobi::Affine.rotate((i - j) * 360.0 / n), m }
    end
  end

  def test_turned_the_windows_still_tile_and_share_their_seams_exactly
    # All below the middle, so even two slices (the top half first) turn.
    [circle(12).move(right: 30, down: 20), star(5, 30).move(down: 45, left: 8), text("asobi", size: 22).move(left: 40, down: 30)].each do |picture|
      [[6, true], [5, true], [7, true], [5, false], [2, false], [3, false]].each do |n, mirror|
        k = picture.kaleidoscope(n, mirror:)
        refute_equal 0, facing(k), "#{picture.class} #{n} #{mirror}"
        corners = windows(k)
        count = corners.size
        width = 360.0 / count
        first = mirror ? 0.0 : -width / 2
        corners.each_with_index do |window, i|
          ux, uy = Asobi::Geometry.polar(1.0, first + (i + 1) * width)
          on = ->(list) { list.select { |x, y| (ux * y - uy * x).abs < 1e-6 && ux * x + uy * y > -1e-6 }.sort }
          assert_equal on.(window), on.(corners[(i + 1) % count]), "#{n} #{mirror}: seam #{i + 1}"
        end
        # No point inside two windows, all round the ring.
        (0...72).each do |step|
          degrees = step * 5 + 1.25
          [10, 30, 45].each { |r| assert_operator seen_by(k, *Asobi::Geometry.polar(r, degrees)), :<=, 1 }
        end
      end
    end
  end

  def test_turned_a_motion_keeps_one_window_for_the_whole_loop
    orbiting = star(5, 12).orbit(10).move(right: 40)
    k = orbiting.kaleidoscope(8)
    assert_instance_of Asobi::Motion, k
    times = [0, 0.7, 1.9, 3.3]
    windows_at = times.map { |t| k.at(t).map { _1.style[:effects][:clip] } }
    windows_at.each { |list| list.each_with_index { |w, i| assert_same windows_at.first[i], w } }
    assert_equal [facing(k.at(0))] * times.size, times.map { facing(k.at(_1)) }
    refute_equal 0, facing(k.at(0))
    j = facing(k.at(0))
    corners = windows(k.at(0))[j]
    (0...40).each do |step|
      box = orbiting.at(step / 10.0).bounds
      [[box.x0, box.y0], [box.x1, box.y0], [box.x0, box.y1], [box.x1, box.y1], [box.cx, box.cy]].each do |x, y|
        degrees = (Math.atan2(x, -y) * 180 / Math::PI) % 360
        assert inside?(corners, x, y), "cut off at #{step / 10.0}s" if degrees.between?(j * 22.5, (j + 1) * 22.5)
      end
    end
    reel = Asobi::Reel.of(k, renderer: :svg)
    assert(reel["frames"].all? { _1.scan("<use ").size == 16 || _1.empty? })
  end

  # Away from the middle, with only a corner in the usual wedge, a picture
  # would be a few crumbs, or nothing at all: the slice facing it looks.
  def test_a_corner_in_the_usual_wedge_is_not_enough_for_a_picture_away_from_the_middle
    upright = rect(26, 40).move(right: 20) # a photo taken with the phone held upright, say
    [6, 8].each { |n| refute_equal 0, facing(upright.kaleidoscope(n)) }
    k = circle(10).move(right: 21, up: 21).kaleidoscope(8)
    refute_equal 0, facing(k)
    far = 21 * Math.sqrt(2) # eight whole dots round the circle, where there was nothing
    assert_box k.bounds, -far - 10, -far - 10, far + 10, far + 10, 0.1
    (0...8).each { |i| assert_equal 1, seen_by(k, *Asobi::Geometry.polar(far, i * 45 + 1)) }
    # Over the middle it is cut as before, however little of it that is.
    assert_equal 0, facing(rect(100, 4).move(right: 30).kaleidoscope(8))
  end

  # A picture the usual wedge catches, even a little, is cut just as before.
  def test_a_picture_the_usual_wedge_catches_is_not_turned
    [star, circle(40), star(5, 30).move(right: 12, up: 8), circle(8).move(right: 10, up: 2), rect(100, 4),
     circle(10).move(up: 30), heart.move(up: 20, left: 5)].each do |picture|
      [[6, true], [5, false]].each { |n, mirror| assert_equal 0, facing(picture.kaleidoscope(n, mirror:)) }
    end
  end

  def test_the_picture_keeps_its_own_effects_inside_each_slice
    clipped = flower.clipped_by(circle(10))
    assert_equal circle(10), inside(clipped.kaleidoscope).style[:effects][:clip]
    assert inside(flower.glowing(3).kaleidoscope).style[:effects].key?(:glow)
  end

  def test_slices_leave_out_what_cannot_show
    crowd = circle(2).repeat(40).scattered(over: 100, seed: 4).colored(:gold)
    k = crowd.kaleidoscope(6)
    kept = inside(k)
    assert_operator kept.size, :<, crowd.size / 2
    assert_equal crowd.style, kept.style
    corners = windows(k).first
    (crowd.items - kept.items).each do |gone|
      b = gone.box(Asobi::IDENTITY) # each dot is a circle of radius 2
      assert_operator distance(corners, b.cx, b.cy), :>, 2, "a dot that could show was left out"
    end
    # A group whose look spans all of it is kept whole: a glow reaches past
    # each picture, a gradient spans the whole group.
    assert_equal crowd.glowing(3), inside(crowd.glowing(3).kaleidoscope)
    shaded = crowd.colored(from: :gold, to: :navy)
    assert_equal shaded, inside(shaded.kaleidoscope)
    # A reacting part stays, seen or not (its sound still plays).
    far = Asobi::Many.new([circle(2).move(left: 50), circle(2).pulse.when_pressed("a").sounding(:kick).move(left: 50), circle(4)])
    assert_equal [far[1], far[2]], inside(far.kaleidoscope).items
  end

  def test_bad_slices_and_mirror_teach_in_both_languages
    [1, 0, -3, 2.5, "6", :six].each do |bad|
      e = assert_raises(ArgumentError) { star.kaleidoscope(bad) }
      assert_includes e.message, "kaleidoscope needs a whole number of slices (2 or more), like kaleidoscope(6)"
      assert_includes e.message, "You gave #{bad.inspect}"
    end
    [nil, 1, "yes", :true].each do |bad|
      e = assert_raises(ArgumentError) { star.kaleidoscope(6, mirror: bad) }
      assert_includes e.message, "kaleidoscope's mirror: can be true or false"
      assert_includes e.message, "kaleidoscope(6, mirror: false). You gave #{bad.inspect}."
    end
    assert_raises(ArgumentError) { star.spin.kaleidoscope(1) }
    in_language(:ja) do
      e = assert_raises(ArgumentError) { star.kaleidoscope(1) }
      assert_includes e.message, "kaleidoscope の slices には 2 以上の整数を渡してください（いまは 1）。例：kaleidoscope(6)"
      e = assert_raises(ArgumentError) { star.kaleidoscope(mirror: :yes) }
      assert_includes e.message, "kaleidoscope の mirror: には true か false を渡してください（いまは :yes）"
      assert_includes e.message, "例：kaleidoscope(6, mirror: false)"
    end
  end

  def test_a_moving_kaleidoscope_has_the_same_windows_in_every_frame
    reel = Asobi::Reel.of(petal.repeat(8).in_fan.colored(:crimson, :navy).spin(every: 8).kaleidoscope(6), renderer: :svg)
    assert_equal 240, reel["frames"].size
    windows = reel["frames"].map { _1.scan(%r{<clipPath .*?</clipPath>}) }
    assert(windows.all? { _1.size == 12 })
    assert_equal 1, windows.uniq.size
    assert(reel["frames"].all? { _1.scan("mix-blend-mode:plus-lighter").size == 12 })
  end

  # The slices are added up only where the kaleidoscope put them: picked
  # (take, [1..3]) or moved, turned and spun as a whole they still meet edge
  # to edge; one slice alone, slices moved apart, or slices of two
  # kaleidoscopes mixed in one group are drawn like any picture.
  def test_slices_are_added_up_only_where_they_meet
    k = flower.kaleidoscope(6)
    added = ->(picture) { picture.svg.scan("mix-blend-mode:plus-lighter").size }
    isolated = ->(picture) { picture.svg.include?(%(<g style="isolation:isolate"><g style="mix-blend-mode:plus-lighter")) }
    assert_equal 12, added.(k)
    assert_equal 12, added.(k.move(right: 20).rotate(30).scale(2))
    assert_equal 3, added.(k.take(3))
    assert_equal 3, added.(k[1..3])
    assert isolated.(k.take(3))
    assert_equal 12, added.([k, star].to_art)
    assert_equal 0, added.(k[3])
    assert_equal 0, added.(k.in_row(gap: 4))
    assert_equal 0, added.(k.scattered(seed: 2))
    assert_equal 0, added.(Asobi::Many.new(k.items + star.kaleidoscope(3).items))
    assert_equal 0, added.(Asobi::Many.new(k.items.first(5) + [star]))
    spinning = k.spin(every: 2)
    assert_equal 12, added.(spinning.at(0.5))
    # the same in the data form: the group says it tiles
    assert_equal true, Asobi::Drawing.of(k)["picture"]["style"]["tiles"]
    refute Asobi::Drawing.of(k.in_row)["picture"]["style"].key?("tiles")
    # a plain clip is still a mask, byte for byte
    plain = flower.clipped_by(circle(10))
    assert_includes plain.svg, '<g mask="url(#'
    refute_includes plain.svg, "clipPath"
  end

  # A kaleidoscope inside a kaleidoscope measures the picture inside under
  # every product of the slices' turns: once each, not once for every way
  # to get there (slices to the power of the depth). The frame grows by
  # about the same for every level, and so does the time.
  def test_nested_kaleidoscopes_take_time_in_step_with_their_depth
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    picture = petal
    sizes = Array.new(5) do
      picture = picture.kaleidoscope(12)
      picture.bounds
      picture.svg.bytesize
    end
    reel = Asobi::Reel.of(picture, renderer: :svg) # 12 ** 5 copies: too many for a Canvas reel
    spinning = flower.spin(every: 2).kaleidoscope(6).kaleidoscope(6).kaleidoscope(6)
    Asobi::Reel.of(spinning)
    Asobi::Reel.of(spinning, renderer: :svg)
    took = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
    # (before: 55 s for the five levels alone, 18 s for the spinning three)
    assert_operator took, :<, 10, "took #{took.round(2)} s"
    steps = sizes.each_cons(2).map { _2 - _1 }
    assert(steps.all? { (_1 - steps.first).abs < steps.first * 0.05 }, "the frame grows by one level at a time: #{sizes}")
    assert_equal 1, reel["frames"].size
  end

  # The new words with require "asobi/pure" (no shape words on Object).
  # A picture outside the first slice at the start may come into it later.
  def test_the_room_of_moving_pictures_side_by_side_is_that_of_all_their_frames
    [heart(12).animate(2) { |h, t| h.scale(1 + 2 * t) }.repeat(3).in_row(gap: 6), star(5, 12).orbit(20).drift.repeat(3).in_row(gap: 3)].each do |row|
      turned = row.kaleidoscope(4)
      room = Asobi::Motion.extent(turned)
      48.times.filter_map { turned.at(turned.every * _1 / 48).bounds }.each do |frame|
        assert_operator frame.x1, :<=, room.x1 + 0.01
        assert_operator frame.y0, :>=, room.y0 - 0.01
      end
      assert_operator Asobi::Motion.extent(turned.beside(square(10))).width, :>=, room.width + 10
    end
  end

  def test_the_new_words_with_pure
    lib = File.expand_path("../lib", __dir__)
    script = <<~RUBY
      require "asobi/pure"
      k = Asobi.star.kaleidoscope
      raise "kaleidoscope" unless k.is_a?(Asobi::Many) && k.size == 12 && k.svg.include?("mix-blend-mode:plus-lighter")
      raise "motion" unless Asobi.star.orbit(30).kaleidoscope(8).is_a?(Asobi::Motion)
      raise "turned" unless Asobi.circle(8).move(right: 20).kaleidoscope(6).svg.include?("<use ")
      bar = Asobi.rect(8, 20).scale(height: 2, from: :bottom)
      raise "from" unless bar.bounds.y1 == 10.0
      needle = Asobi.rect(2, 40).move(up: 10).rotate(90, around: :bottom)
      raise "around" unless (needle.bounds.x1 - 40).abs < 1e-9
      chart = Asobi.art([Asobi.rect(8, 10), Asobi.rect(8, 30)]).in_row(gap: 4, align: :bottom)
      raise "align" unless chart.map { _1.bounds.y1 } == [15.0, 15.0]
      dots = Asobi.circle(3).repeat(6).in_row
      raise "pick" unless dots.take(2).is_a?(Asobi::Many) && dots.select.with_index { |_, i| i.even? }.size == 3
      table = Asobi.art([[1, 20, 3], [15, 2, 8]])
      raise "table" unless table.size == 2 && table.bounds.width == 94.0
      print "ok"
    RUBY
    out, err, status = capture3_utf8(RbConfig.ruby, "-I", lib, "-e", script)
    assert status.success?, err
    assert_equal "ok", out
  end
end
