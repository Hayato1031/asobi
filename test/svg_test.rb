# frozen_string_literal: true

require "test_helper"
require "tmpdir"

class SvgTest < Minitest::Test
  def test_document_white_paper_and_viewbox
    svg = circle.to_svg(margin: 5)
    assert svg.start_with?(%(<svg xmlns="http://www.w3.org/2000/svg" viewBox="-15 -15 30 30"))
    assert_includes svg, %(<rect x="-15" y="-15" width="30" height="30" fill="white"/>)
    assert_includes svg, %(<circle r="10"/>)
    assert svg.end_with?("</svg>\n")
  end

  def test_auto_margin_and_background_choices
    view = Asobi::SVG.view(circle)
    assert_operator view[0], :<, -10
    refute_includes circle.to_svg(background: nil), "<rect"
    assert_includes circle.to_svg(background: :black), %(fill="black")
  end

  def test_on_sets_the_background_of_svg_text_and_saved_files
    svg = circle.to_svg(on: :black)
    assert_includes svg, %(fill="black")
    refute_includes circle.to_svg(on: nil), "<rect"

    Dir.mktmpdir do |dir|
      path = File.join(dir, "circle.svg")
      circle.save(path, on: :black)
      assert_equal svg, File.read(path)
    end
  end

  # Centred words write what they always wrote. Words flush with a side
  # are anchored there (start or end, the font's top line or the baseline),
  # at that side of their box; only the far side is left to the font.
  def test_text_is_written_at_its_origin
    assert_equal %(<text text-anchor="middle" dominant-baseline="central" xml:space="preserve" ) +
                 %(font-family="sans-serif" font-size="16">a &lt; b</text>), text("a < b").svg
    words = text("ruby") # 38.4 x 19.2
    {
      left: %(<text x="-19.2" text-anchor="start" dominant-baseline="central"),
      right: %(<text x="19.2" text-anchor="end" dominant-baseline="central"),
      top: %(<text y="-9.6" text-anchor="middle" dominant-baseline="text-before-edge"),
      bottom: %(<text y="9.6" text-anchor="middle" dominant-baseline="alphabetic"),
      top_left: %(<text x="-19.2" y="-9.6" text-anchor="start" dominant-baseline="text-before-edge"),
      bottom_right: %(<text x="19.2" y="9.6" text-anchor="end" dominant-baseline="alphabetic")
    }.each do |side, start|
      flush = Asobi::Text.new(string: "ruby", align: side)
      assert flush.svg.start_with?(start), "#{side}: #{flush.svg}"
      assert flush.svg.end_with?(%( xml:space="preserve" font-family="sans-serif" font-size="16">ruby</text>))
      assert_equal words.box(Asobi::IDENTITY), flush.box(Asobi::IDENTITY) # the box is the same
    end
  end

  def test_text_with_a_weight_and_a_spacing
    start = %(text-anchor="middle" dominant-baseline="central" xml:space="preserve" font-family="sans-serif" font-size="16")
    { { weight: :bold } => %(<text #{start} font-weight="700">a</text>), { spacing: 0.5 } => %(<text x="0.25" #{start} letter-spacing="0.5">a</text>),
      { weight: 250.2, spacing: -12 } => %(<text x="-6" #{start} font-weight="250" letter-spacing="-12">a</text>) }
      .each { |given, svg| assert_equal svg, text("a", **given).svg }
    frames = text("a").animate(1) { |_, t| text("a", weight: 100 + (800 * t), spacing: 6 * t) }
    shown = Asobi::Reel.of(frames, renderer: :svg)["frames"]
    { 0 => %(100" letter-spacing="0">), 0.2 => %(260" letter-spacing="1.2">), 0.5 => %(500" letter-spacing="3">) }.each do |t, said|
      assert_includes frames.at(t).svg, %(font-weight="#{said})
      assert_includes shown[(t * shown.size).round], %(font-weight="#{said})
    end
  end

  def test_paper
    svg = circle.to_svg(paper: [800, 600])
    assert_includes svg, %(viewBox="-400 -300 800 600")
    assert_includes svg, %(width="800" height="600")
  end

  def test_helpers_for_the_player
    view = Asobi::SVG.view(Asobi::Box.new(-1.0, -2.0, 3.0, 4.0), margin: 0)
    assert_equal [-1.0, -2.0, 4.0, 6.0], view
    assert_includes Asobi::SVG.open_tag(view), %(viewBox="-1 -2 4 6")
    assert_equal "", Asobi::SVG.background(view, :none)
    assert_equal Asobi::SVG.view(nothing), Asobi::SVG.view(nil)
  end

  def test_fragment_has_no_svg_tag
    refute_includes circle.beside(square).svg, "<svg"
  end

  def test_transform_output
    assert_includes circle.move(right: 3).svg, %(transform="translate(3 0)")
    assert_includes circle.rotate(90).svg, %(transform="matrix(0 1 -1 0 0 0)")
  end

  # A window that tiles (a kaleidoscope's slice) is a <clipPath> of its one
  # shape, and cuts what is inside as one picture (isolation); a plain clip
  # is a mask as before. A window that tiles but is not one plain shape is
  # a mask with exact edges.
  def test_a_window_that_tiles_is_a_clip_path
    plain = square(20).clipped_by(circle(5)).svg
    tiled = square(20).clipped_by(Asobi::Tiling.new(Asobi.circle(5))).svg
    assert_match %r{\A<defs><mask id="(asobi-[0-9a-z]+)" maskUnits="userSpaceOnUse" style="mask-type:alpha" [^>]*><circle r="5"/></mask></defs><g mask="url\(#\1\)"><rect [^>]*/></g>\z}, plain
    assert_match %r{\A<defs><clipPath id="(asobi-[0-9a-z]+)"><circle r="5"/></clipPath></defs><g clip-path="url\(#\1\)"><g style="isolation:isolate"><rect [^>]*/></g></g>\z}, tiled
    odd = square(20).clipped_by(Asobi::Tiling.new(Asobi.circle(5).colored(:red))).svg
    assert_includes odd, %(<mask )
    assert_includes odd, %(<g shape-rendering="crispEdges"><g fill="red"><circle r="5"/></g></g></mask>)
    k = star.move(up: 5).kaleidoscope(3).svg
    assert_equal 6, k.scan("<clipPath ").size # one window for each slice
    refute_includes k, "<mask"
  end

  # A shared picture (the picture of a kaleidoscope's slices) is one
  # definition, <g id="...">, and a <use> of it. What it needs (a filter, a
  # mask ...) goes beside it, never inside it.
  def test_a_shared_picture_is_written_once_and_used
    gold = Asobi::Shared.new(circle(5).colored(:gold)).svg
    assert_match %r{\A<defs><g id="(asobi-[0-9a-z]+)"><g fill="gold"><circle r="5"/></g></g></defs><use href="#\1"/>\z}, gold
    glowing = Asobi::Shared.new(circle(5).glowing(2)).svg
    assert_match %r{\A<defs><filter id="asobi-[0-9a-z]+" [^>]*>.*?</filter><g id="(asobi-[0-9a-z]+)"><g filter="url\(#asobi-[0-9a-z]+\)">}, glowing
    assert_equal 1, glowing.scan("<defs>").size
    assert_equal "", Asobi::Shared.new(nothing).svg
    # a reacting part's marker is never copied: the part is written out
    marked = Asobi::Parts.during(Asobi::Parts::Collection.new) { Asobi::SVG.fragment(Asobi::Shared.new(circle(3).pulse.when_clicked)) }
    assert_equal "<!--asobi:p1-->", marked
  end

  # split_defs answers what scan(DEFS) and gsub(DEFS, "") would, in one pass.
  def test_split_defs_is_scan_and_gsub_in_one
    writer = Asobi::SVG::Writer
    ["", "<g/>", "<defs>a</defs>b<defs>c</defs>", "<defs><defs>x</defs>y</defs>", "a<defs>b", "<defs></defs>",
     petal.repeat(8).in_fan.kaleidoscope(5).svg, circle.glowing.clipped_by(heart).svg].each do |svg|
      assert_equal [svg.scan(writer::DEFS).flatten, svg.gsub(writer::DEFS, "")], writer.split_defs(svg), svg[0, 40]
    end
  end

  # Ids are the 64-bit FNV-1a of the definition, as ever (worked out in halves).
  def test_ids_are_fnv_1a_of_the_definition
    fnv = ->(s) { h = 0xcbf29ce484222325; s.each_byte { |b| h = ((h ^ b) * 0x100000001b3) & ((1 << 64) - 1) }; "asobi-#{h.to_s(36)}" }
    ["", "<g/>", "あそび", circle.glowing.svg, "\xff\x00".b].each { assert_equal fnv.(_1), Asobi::SVG.id_for(_1) }
  end

  # A repeat of a repeat of a repeat is a small string a billion times: the
  # words come before the memory is gone, and before a file is there.
  def test_a_picture_too_long_to_write_teaches
    many = circle.repeat(1000).repeat(1000).repeat(1000)
    message = Asobi::Messages.text(:svg_too_long)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "many.svg")
      [-> { many.to_svg }, -> { many.svg }, -> { many.save(path) }, -> { star(100_000).repeat(10_000).svg }].each do |write|
        assert_equal message, assert_raises(ArgumentError, &write).message
      end
      refute File.exist?(path)
    end
    assert_equal 1000, circle.repeat(100).repeat(10).svg.scan("<circle").size # as the words say
  end

  # All frames of a reel count together: each is kept until the reel is done.
  # Each is written before the next picture is made, or the pictures alone
  # could fill the memory before anything is counted.
  def test_the_frames_of_a_reel_count_together
    frame = star.svg.bytesize
    made = 0
    turning = Asobi.motion(1) { |t| star.rotate(t * 90).tap { made += 1 } }
    [turning, turning.when_clicked].each do |picture|
      Asobi::Reel.of(picture, renderer: :svg) # (its room is measured once)
      made = 0
      Asobi::Memo.during do
        Asobi::Memo.shelf(:written).store(:all, Asobi::SVG::MAX_CHARS - frame * 20)
        e = assert_raises(ArgumentError) { Asobi::Reel.of(picture, renderer: :svg) }
        assert_equal Asobi::Messages.text(:svg_too_long), e.message
      end
      assert_includes 2..15, made, "of 30"
    end
  end

  # a + b + c ... is a group in a group in a group. Each has the SVG of all in
  # it, but is not kept once the one around it is written: so the page of
  # 5,000 dots does not take a gigabyte, nor count as one.
  def test_a_long_sum_is_not_kept_step_by_step
    dots = (0...2000).map { |i| circle(2).move(right: i) }.reduce(:+)
    Asobi::Memo.during do
      svg = dots.svg
      assert_equal 2000, svg.scan("<circle").size
      assert_operator Asobi::Memo.shelf(:written)[:all], :<, svg.bytesize * 4
    end
  end

  # What a second picture asks for again stays, and what is in it does not.
  def test_a_sum_in_many_places_is_written_twice_and_then_kept
    base = (0...30).map { |i| circle(i + 1).glowing(i % 3 + 1) }.reduce(:+)
    pictures = [base + star, star + base, base.colored(:red), base.move(up: 3) + base, (base + star) + (base + circle)]
    alone = pictures.map(&:svg) # each with notes of its own
    Asobi::Memo.during do
      notes = Asobi::Memo.shelf(:svg)
      assert_equal alone[0], pictures[0].svg
      refute notes.key?(base)
      assert_equal alone[1], pictures[1].svg
      assert notes.key?(base)
      refute notes.key?(base.items.first), "only the sum around it ever asked"
      assert_equal alone, pictures.map(&:svg)
      assert_equal notes.values.uniq(&:object_id).sum(&:bytesize), Asobi::Memo.shelf(:written)[:all]
    end
  end

  # The writer puts down the colours the drawing gives, evenly spaced, one
  # <stop> each (the drawing chose them: see Drawing.colors).
  def stops(svg) = svg.scan(/<stop offset="([^"]+)" stop-color="([^"]+)"\/>/)

  def test_gradient_stops_are_the_drawings_colours_evenly_spaced
    vivid = circle.colored(from: :blue, to: :yellow).svg
    mixed = [0.25, 0.5, 0.75].map { Asobi::Color.mix(:blue, :yellow, _1) }
    assert_equal [%w[0 blue], ["0.25", mixed[0]], ["0.5", mixed[1]], ["0.75", mixed[2]], %w[1 yellow]], stops(vivid)
    assert_equal [%w[0 deeppink], %w[1 crimson]], stops(circle.colored(from: :deeppink, to: :crimson).svg)
    radial = circle.colored(from: :white, to: :navy, around: true).svg
    assert_includes radial, "<radialGradient"
    assert_equal 5, stops(radial).size
    # a group's one sheet gets the same stops
    assert_equal stops(vivid), stops(circle.repeat(3).in_row.colored(from: :blue, to: :yellow).svg)
  end

  def test_gradients_still_get_ids_from_their_content
    a = circle.colored(from: :blue, to: :yellow).svg
    assert_equal a, circle.colored(from: :blue, to: :yellow).svg # equal pictures, equal SVG
    id = a[/<linearGradient id="([^"]+)"/, 1]
    assert_match(/\Aasobi-[0-9a-z]+\z/, id)
    refute_equal id, circle.colored(from: :blue, to: :gold).svg[/<linearGradient id="([^"]+)"/, 1]
    document = circle.colored(from: :blue, to: :yellow).on(square(40).colored(from: :blue, to: :yellow)).to_svg
    assert_equal 1, document.scan(%(id="#{id}")).size # the same definition once on the page
  end
end
