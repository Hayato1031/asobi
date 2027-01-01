# frozen_string_literal: true

require_relative "test_helper"
require "json"

# Asobi::Drawing: a picture as drawing instructions, the layer between the
# pictures and the renderers. Whatever it says, SVG must already do (the
# SVG tests check the output); these check what it says.
class DrawingTest < Minitest::Test
  # A painter that writes down the call it gets, to see the step-by-step form.
  module Spy
    module_function

    %i[circle ellipse rect path text nothing transformed styled group].each do |name|
      define_method(name) { |*args, **named| [name, *args, *([named] unless named.empty?)] }
    end
  end

  def step(picture) = Asobi::Drawing.draw(picture, Spy)
  def data(picture) = Asobi::Drawing.data(picture)
  def style_of(picture) = data(picture)["style"]

  # --- shapes ----------------------------------------------------------------

  def test_each_shape_with_its_own_numbers
    assert_equal({ "shape" => "circle", "r" => 12.0 }, data(circle(12)))
    assert_equal({ "shape" => "ellipse", "rx" => 15.0, "ry" => 5.0 }, data(ellipse(width: 30, height: 10)))
    # A rectangle is centred on the origin: x, y is its top-left corner.
    assert_equal({ "shape" => "rect", "x" => -15.0, "y" => -10.0, "width" => 30.0, "height" => 20.0 }, data(rect))
    assert_equal({ "shape" => "nothing" }, data(space))
  end

  def test_text_is_centred_and_always_has_a_font
    assert_equal({ "shape" => "text", "text" => "ruby", "size" => 16.0, "font" => "sans-serif",
                   "origin" => "center", "x" => 0.0, "y" => 0.0 },
                 data(text("ruby")))
    assert_equal "serif", data(text("x", font: "serif"))["font"]
    assert_equal "<&>", data(text("<&>"))["text"] # the words as they are: escaping is a renderer's business
    assert_equal [:text, "ruby", 16.0, "sans-serif", :center, 0.0, 0.0], step(text("ruby"))
  end

  # Words flush with a side of their box: the drawing says which point of
  # them goes where, on that side of the box (the box is the same).
  def test_flush_text_puts_its_edge_on_the_side_of_its_box
    words = text("ruby") # estimated 38.4 wide, 19.2 tall
    box = words.box(Asobi::IDENTITY)
    {
      left: [box.x0, 0.0], right: [box.x1, 0.0], top: [0.0, box.y0], bottom: [0.0, box.y1],
      top_left: [box.x0, box.y0], bottom_right: [box.x1, box.y1]
    }.each do |side, (x, y)|
      flush = words.flush_to(x: side.to_s[/left|right/]&.to_sym, y: side.to_s[/top|bottom/]&.to_sym)
      assert_equal side, flush.align
      assert_equal({ "shape" => "text", "text" => "ruby", "size" => 16.0, "font" => "sans-serif",
                     "origin" => side.to_s, "x" => x, "y" => y }, data(flush))
      assert_equal [:text, "ruby", 16.0, "sans-serif", side, x, y], step(flush)
    end
    # Nothing to put anywhere: an empty text is centred whatever its align.
    assert_equal [:text, "", 16.0, "sans-serif", :center, 0.0, 0.0], step(text("").flush_to(x: :left))
  end

  # A weight and a spacing are said only for words that were given them, so a
  # painter that knows neither still draws all the others. x is moved on by the
  # room a browser puts after the last letter.
  def test_text_with_a_weight_and_a_spacing
    plain = data(text("ruby"))
    assert_equal plain.merge("weight" => 700), data(text("ruby", weight: :bold))
    assert_equal plain.merge("spacing" => 4.0, "x" => 2.0), data(text("ruby", spacing: 4))
    assert_equal [:text, "ruby", 16.0, "sans-serif", :center, -1.5, 0.0, { weight: 300, spacing: -3.0 }], step(text("ruby", weight: 300, spacing: -3))
    words = text("ruby", weight: :bold, spacing: 4)
    box = words.bounds
    { left: box.x0, right: box.x1 + 4, bottom: 2.0, top_left: box.x0, bottom_right: box.x1 + 4 }.each do |side, x|
      flush = words.flush_to(x: side.to_s[/left|right/]&.to_sym, y: side.to_s[/top|bottom/]&.to_sym)
      assert_equal [700, 4.0, side.to_s, x], data(flush).values_at("weight", "spacing", "origin", "x")
    end
  end

  def test_path_commands_and_fill_rule
    tri = Asobi::Path.polyline([[0, 0], [10, 0], [5, 8]], closed: true)
    assert_equal({ "shape" => "path", "fill_rule" => "nonzero",
                   "commands" => [["move", 0.0, 0.0], ["line", 10.0, 0.0], ["line", 5.0, 8.0], ["close"]] }, data(tri))
    assert_equal "evenodd", data(ring)["fill_rule"]
    assert(data(heart)["commands"].any? { _1.first == "cubic" && _1.size == 7 })
  end

  # --- putting together ------------------------------------------------------

  def test_a_transform_is_six_numbers
    moved = circle.move(right: 3, down: 4)
    assert_equal [1.0, 0.0, 0.0, 1.0, 3.0, 4.0], data(moved)["transform"]
    turned = data(square.rotate(90))
    assert_equal [0.0, 1.0, -1.0, 0.0, 0.0, 0.0], turned["transform"]
    assert_equal "rect", turned["draw"]["shape"]
    # Step by step, the painter gets the Affine and the part to draw.
    name, matrix, part = step(moved)
    assert_equal :transformed, name
    assert_equal Asobi::Affine.translate(3, 4), matrix
    assert_same moved.art, part
  end

  def test_groups_nest_in_order
    inner = circle.beside(square)
    outer = inner.above(star)
    d = data(outer)
    assert_equal 2, d["group"].size
    assert_equal 2, d["group"][0]["group"].size # the row (moving a group moves each of its parts)
    assert_equal({}, d["style"])
    name, style, parts = step(outer)
    assert_equal :group, name
    assert_same outer.style, style
    assert_equal outer.items, parts
  end

  # --- styles ----------------------------------------------------------------

  def test_plain_style_is_handed_over_as_it_is
    pic = circle.colored(:crimson).stroke(:navy, width: 2).opacity(0.5)
    name, style, part = step(pic)
    assert_equal :styled, name
    assert_same pic.style, style # nothing new is made for a plain style
    assert_equal pic.art, part
    assert_equal({ "fill" => "crimson", "stroke" => "navy", "stroke_width" => 2.0, "opacity" => 0.5 }, style_of(pic))
    assert_equal({ "fill" => "none", "stroke" => "black", "stroke_width" => 1.0 }, style_of(line))
  end

  # The colour of a group stays on the group: shapes inside that have no
  # colour of their own take it (the rule renderers follow), and colours
  # inside are kept.
  def test_group_colours_are_inherited_not_copied
    group = [circle, square.colored(:gold)].to_art.colored(:navy)
    d = data(group)
    assert_equal "navy", d["style"]["fill"]
    plain_circle = d["group"][0]["draw"]
    assert_equal({ "shape" => "circle", "r" => 10.0 }, plain_circle)
    assert_equal "gold", d["group"][1]["draw"]["style"]["fill"]
    assert_equal({ fill: "black", stroke: "none", stroke_width: 1.0, opacity: 1.0 }, Asobi::Drawing::DEFAULTS)
  end

  # --- gradients ---------------------------------------------------------------

  def test_linear_gradient_is_two_points_in_the_pictures_coordinates
    fill = style_of(circle.colored(from: :gold, to: :crimson))["fill"]
    assert_equal({ "gradient" => "linear", "x1" => 0.0, "y1" => -10.0, "x2" => 0.0, "y2" => 10.0,
                   "colors" => ["gold", Asobi::Color.mix(:gold, :crimson, 0.5), "crimson"] }, fill)
    turned = style_of(circle.colored(from: :gold, to: :crimson, angle: 90))["fill"]
    assert_equal [10.0, 0.0, -10.0, 0.0], turned.values_at("x1", "y1", "x2", "y2")
  end

  def test_radial_gradient_is_a_centre_and_a_radius
    fill = data(rect(width: 40, height: 10).colored(from: :white, to: :navy, around: true))["style"]["fill"]
    assert_equal({ "gradient" => "radial", "cx" => 0.0, "cy" => 0.0, "r" => 20.0,
                   "colors" => ["white", *[0.25, 0.5, 0.75].map { Asobi::Color.mix(:white, :navy, _1) }, "navy"] }, fill)
  end

  # The colours are evenly spaced, and mixed in Oklab as Color.mix mixes
  # them. A renderer blends neighbours plainly (sRGB), so the drawing gives
  # as many as that needs: the two ends when they blend cleanly anyway, 3,
  # or at most 5. The ends are the colours as written.
  def test_gradient_colours_are_mixed_in_oklab_with_as_few_as_needed
    colors = ->(from, to) { style_of(circle.colored(from:, to:))["fill"]["colors"] }
    assert_equal %w[deeppink crimson], colors.(:deeppink, :crimson)          # near hues: two are enough
    assert_equal %w[crimson orchid], colors.(:crimson, :orchid)
    assert_equal 3, colors.(:hotpink, :gold).size
    blue_yellow = colors.(:blue, :yellow)                                    # in sRGB, gray in the middle
    assert_equal ["blue", *[0.25, 0.5, 0.75].map { Asobi::Color.mix(:blue, :yellow, _1) }, "yellow"], blue_yellow
    assert_equal 5, colors.(:cyan, :hotpink).size
    assert_equal 5, colors.(:black, :white).size
    # how many is a matter of the two colours only, never of the picture
    assert_equal blue_yellow, style_of(star.repeat(3).in_row.colored(from: :blue, to: :yellow, around: true))["fill"]["colors"]
    # see-through ends always get five; colours that do not mix stay as they are
    assert_equal ["transparent", "rgba(255, 0, 0, 0.25)", "rgba(255, 0, 0, 0.5)", "rgba(255, 0, 0, 0.75)", "red"],
                 colors.(:transparent, :red)
    assert_equal %w[none red], Asobi::Drawing.colors("none", "red")
  end

  # A plain blend between neighbouring colours stays near the Oklab mix:
  # what the renderer shows is what asobi means.
  def test_gradient_colours_keep_the_plain_blend_close_to_the_mix
    %i[blue yellow cyan hotpink gold crimson white navy red lime].each_slice(2) do |from, to|
      list = Asobi::Drawing.colors(Asobi::Color.css(from), Asobi::Color.css(to))
      rgbs = list.map { Asobi::Color.rgb(_1) }
      (1..31).each do |k|
        t = k / 32.0
        place = t * (list.size - 1)
        i = [place.floor, list.size - 2].min
        blend = rgbs[i].zip(rgbs[i + 1]).map { |p, q| p + (q - p) * (place - i) }
        mixed = Asobi::Color.oklab(Asobi::Color.mix(from, to, t))
        gap = Math.sqrt(mixed.zip(Asobi::Color.oklab_of(*blend)).sum { |p, q| (p - q)**2 })
        assert_operator gap, :<, 0.04, "#{from} to #{to} at #{t}"
      end
    end
  end

  def test_a_line_gradient_flows_along_the_line
    fill = style_of(line(20).colored(from: :gold, to: :red))["stroke"]
    assert_equal [-10.0, 0.0, 10.0, 0.0], fill.values_at("x1", "y1", "x2", "y2")
  end

  # A gradient on a group is ONE sheet over the whole group.
  def test_group_gradient_is_one_sheet
    group = circle.repeat(2).in_row.colored(from: :gold, to: :navy)
    style = style_of(group)
    assert_equal [0.0, -10.0, 0.0, 10.0], style["fill"].values_at("x1", "y1", "x2", "y2")
    assert_equal({ "paint" => "fill", "box" => [-20.0, -10.0, 40.0, 20.0] }, style["sheet"])
    # A group of lines gets the sheet on its line, and the sheet reaches
    # over the group's line width too.
    lines = line(10).repeat(2).in_column(gap: 4).outlined(:black, width: 2).colored(from: :gold, to: :navy)
    inside = Asobi::Box.union(lines.items.map { _1.box(Asobi::IDENTITY) })
    assert_equal({ "paint" => "stroke", "box" => inside.grow(1.0).to_a }, style_of(lines)["sheet"])
    # A single picture has no sheet: its gradient is simply its colour.
    refute style_of(circle.colored(from: :gold, to: :navy)).key?("sheet")
  end

  # --- effects -----------------------------------------------------------------

  def test_glow_with_its_box_and_area
    glow, = style_of(circle(10).glowing(4))["effects"]
    assert_equal({ "effect" => "glow", "size" => 4.0, "color" => nil,
                   "box" => [-10.0, -10.0, 20.0, 20.0], "area" => [-16.0, -16.0, 32.0, 32.0] }, glow)
    assert_equal "gold", style_of(circle.glowing(color: :gold))["effects"][0]["color"]
  end

  def test_blur_and_shadow
    blur, = style_of(circle.blurred(3))["effects"]
    assert_equal({ "effect" => "blur", "amount" => 3.0, "box" => [-10.0, -10.0, 20.0, 20.0],
                   "area" => [-19.0, -19.0, 38.0, 38.0] }, blur)
    shadow, = style_of(circle.shadowed(4, right: 3, color: :navy, opacity: 0.6))["effects"]
    assert_equal({ "effect" => "shadow", "right" => 3.0, "down" => 4.0, "blur" => 3.0, "color" => "navy", "opacity" => 0.6 },
                 shadow.slice("effect", "right", "down", "blur", "color", "opacity"))
  end

  def test_clip_is_a_nested_drawing
    clip, = style_of(square(20).clipped_by(circle(5).move(right: 2)))["effects"]
    assert_equal "clip", clip["effect"]
    assert_equal({ "transform" => [1.0, 0.0, 0.0, 1.0, 2.0, 0.0], "draw" => { "shape" => "circle", "r" => 5.0 } }, clip["window"])
    assert_equal [-3.0, -5.0, 10.0, 10.0], clip["window_box"]
    assert_equal [-3.0, -5.0, 10.0, 10.0], clip["area"] # what is left: where both are
  end

  # The windows of a kaleidoscope's slices tile (Asobi::Tiling): the drawing
  # says so, and a renderer draws their edges exactly, so windows that meet
  # along an edge leave no pixel between them and cover none twice. A plain
  # clip never has the key.
  def test_a_window_that_tiles_says_so
    window = Asobi::Tiling.new(Asobi.circle(5))
    plain, = style_of(square(20).clipped_by(circle(5)))["effects"]
    tiled, = style_of(square(20).clipped_by(window))["effects"]
    refute plain.key?("tile")
    assert_equal plain.merge("tile" => true), tiled # drawn as its picture, with tile: true
    assert_equal true, Asobi::Drawing.effect(:clip, window, Asobi::Box.new(-10.0, -10.0, 10.0, 10.0)).first[:tile]
    # Moved along with a group, it still tiles.
    group = circle(3).repeat(2).in_row.clipped_by(window).rotate(30)
    assert_equal true, style_of(group)["effects"].first["tile"]
    # Anywhere else it is simply its picture.
    assert_equal data(circle(5)), data(window)
    assert_equal step(circle(5)), step(window)
    # Every slice of a kaleidoscope is clipped by a window that tiles.
    slices = data(star.move(up: 5).kaleidoscope(3))["group"]
    assert_equal 6, slices.size
    assert(slices.all? { _1["style"]["effects"].first["tile"] == true })
  end

  # A part a frame draws several times (the picture in every slice of a
  # kaleidoscope, Asobi::Shared) says so: painter.shared(part), and
  # { "shared" => ... } in the data form. A painter without shared simply
  # gets the part.
  def test_a_shared_picture_says_so
    picture = circle(5).colored(:gold)
    shared = Asobi::Shared.new(picture)
    assert_equal({ "shared" => data(picture) }, data(shared))
    assert_equal step(picture), step(shared) # the Spy has no shared: it draws the part itself
    assert_equal JSON.parse(JSON.generate(data(shared))), data(shared)
    slices = data(star.move(up: 5).kaleidoscope(3))["group"]
    first = slices[0]["draw"] # the first slice is not turned
    assert_equal ["shared"], first.keys
    slices.drop(1).each { assert_equal first, _1["draw"]["draw"] } # the others turn the same picture
  end

  # Effects come in the order written, each covering everything before it.
  def test_effects_in_order_each_around_the_last
    effects = style_of(circle(10).shadowed(down: 10, blur: 0).glowing(2))["effects"]
    assert_equal %w[shadow glow], effects.map { _1["effect"] }
    assert_equal effects[0]["area"], effects[1]["box"]
    assert_equal [-10.0, -10.0, 20.0, 30.0], effects[1]["box"] # the shadow made it taller
  end

  def test_a_line_counts_in_the_box_an_effect_covers
    glow, = style_of(circle(10).stroke(:black, width: 4).glowing)["effects"]
    assert_equal [-12.0, -12.0, 24.0, 24.0], glow["box"]
  end

  def test_blend_is_always_outermost_and_normal_is_nothing
    style = style_of(circle.blended(:screen).glowing)
    assert_equal "screen", style["blend"]
    assert_equal %w[glow], style["effects"].map { _1["effect"] }
    normal = style_of(circle.blended(:normal))
    refute normal.key?("blend")
    assert_equal [], normal["effects"] # effects were given; none to draw
  end

  def test_effects_on_nothing_are_left_out
    assert_equal [], style_of(Asobi.nothing.glowing)["effects"]
  end

  # A window that shows nothing lets nothing through: the picture is drawn
  # as nothing at all (effects after the clip too), as its box already says.
  def test_a_window_that_shows_nothing_draws_nothing
    nothing = { "shape" => "nothing" }
    windows = [Asobi.nothing, [], text(""), circle(5).clipped_by(circle(1).move(right: 50))]
    windows.each do |window|
      picture = circle(10).colored(:red).clipped_by(window)
      assert_nil picture.box(Asobi::IDENTITY)
      assert_equal [:nothing], step(picture)
      assert_equal nothing, data(picture)
      assert_equal nothing, data(picture.shadowed.glowing(2))
      assert_equal "", picture.svg
    end
  end

  def test_a_group_with_a_window_that_shows_nothing
    nothing = { "shape" => "nothing" }
    assert_equal nothing, data(circle(5).repeat(3).in_row.clipped_by(Asobi.nothing))
    # Inside a group, only that picture is nothing.
    group = [circle(5).clipped_by(Asobi.nothing).shadowed, circle(3)].to_art
    assert_equal [nothing, { "shape" => "circle", "r" => 3.0 }], data(group)["group"]
  end

  def test_a_window_that_shows_nothing_only_at_some_moments
    window = circle(8).animate(2) { |picture, t| t < 0.5 ? picture : Asobi.nothing }
    motion = square(20).clipped_by(window).glowing(2)
    assert_equal %w[clip glow], style_of(motion.at(0))["effects"].map { _1["effect"] }
    assert_equal({ "shape" => "nothing" }, data(motion.at(1.5)))
    # A window that shrinks to size 0 still has a place: it is a clip that
    # lets nothing through, not "nothing".
    shrunk = square(20).clipped_by(circle(8).pulse(to: 0)).at(0.5)
    assert_equal "clip", style_of(shrunk)["effects"].first["effect"]
  end

  def test_a_moved_group_moves_its_effects
    style = style_of(circle(5).repeat(2).in_row.shadowed(down: 2).scale(2))
    shadow, = style["effects"]
    assert_equal [4.0, 6.0], shadow.values_at("down", "blur")
  end

  # --- the page ----------------------------------------------------------------

  def test_page
    page = Asobi::Drawing.of(circle(10), on: :black, grain: true)
    assert_equal [-12.0, -12.0, 24.0, 24.0], page["view"]
    assert_equal "black", page["background"]
    assert_in_delta 0.12, page["grain"]
    assert_nil page["paper"]
    assert_equal %w[round round], page.values_at("line_join", "line_cap")
    assert_equal({ "fill" => "black", "stroke" => "none", "stroke_width" => 1.0, "opacity" => 1.0 }, page["defaults"])
    assert_equal({ "shape" => "circle", "r" => 10.0 }, page["picture"])

    clear = Asobi::Drawing.of(circle, on: nil, paper: [80, 40], grain: 0.3)
    assert_nil clear["background"]
    assert_equal [80.0, 40.0], clear["paper"]
    assert_equal [-40.0, -20.0, 80.0, 40.0], clear["view"]
    assert_in_delta 0.3, clear["grain"]
    assert_nil Asobi::Drawing.of(circle)["grain"]
    assert_raises(TypeError) { Asobi::Drawing.of(circle.spin) } # a motion: one moment at a time
  end

  def test_view_and_page_rules_are_the_svg_ones
    assert_equal Asobi::SVG.view(circle(10)), Asobi::Drawing.view(circle(10))
    assert_equal Asobi::SVG.grain_strength(true), Asobi::Drawing.grain_strength(true)
    assert_equal Asobi::SVG.paper_size([3, 4]), Asobi::Drawing.paper_size([3, 4])
  end

  # --- the data form -------------------------------------------------------------

  def everything
    sheet = petal.repeat(6).in_fan.colored(from: :gold, to: :crimson, angle: 30)
    clipped = square(20).colored(from: :white, to: :navy, around: true).clipped_by(heart(16)).shadowed
    words = text("asobi <&>", font: "serif").rotate(10).stroke(:black, width: 0.5).opacity(0.7)
    [[sheet, clipped, words], [circle.blurred.blended(:multiply), ring.glowing(color: :gold), space, line(9)]].to_art
  end

  def test_json_round_trip
    page = Asobi::Drawing.of(everything, on: :ivory, grain: true)
    assert_equal page, JSON.parse(JSON.generate(page))
  end

  def test_only_plain_values
    walk = lambda do |value|
      case value
      when Hash then value.each { |k, v| assert_kind_of String, k; walk.(v) }
      when Array then value.each { walk.(_1) }
      else assert([String, Integer, Float, TrueClass, FalseClass, NilClass].any? { value.is_a?(_1) }, value.inspect)
      end
    end
    walk.(Asobi::Drawing.of(everything))
  end

  # No SVG in the drawing: no markup, no references, no SVG words.
  def test_no_markup_in_the_drawing
    json = JSON.generate(Asobi::Drawing.of(everything, grain: true))
    %w[url( translate( matrix( viewBox stdDeviation feGaussian <defs <g <path <filter <mask asobi-].each do |svg_word|
      refute_includes json, svg_word
    end
    strings = json.scan(/"((?:[^"\\]|\\.)*)"/).flatten
    markup = strings.grep(/<\w|\/>/) - ["asobi <&>"] # the words written in the picture itself
    assert_empty markup
  end

  # A reacting part says what it sounds next to who turns it: a named
  # sound or a MIDI note, never both, nothing when it is silent.
  def test_a_reacting_part_carries_its_sound_in_the_data_form
    pulse = circle(radius: 2).pulse(every: 0.1)
    page = Asobi::Drawing.of([pulse.when_clicked.sounding(:snare), pulse.when_pressed("x").sounding(:db4),
                              pulse.while_hovered, pulse.when_hovered].to_art)
    reacting = JSON.generate(page).scan(/"reacting":(\{[^}]*\})/).flatten.map { JSON.parse(_1) }
    assert_equal [{ "turn" => "click", "sound" => "snare" }, { "turn" => "key", "key" => "x", "note" => 61 },
                  { "turn" => "hover" }, { "turn" => "hover", "once" => true }], reacting
    assert_equal page, JSON.parse(JSON.generate(page))
  end

  # The data form is made while a reel is built too, and a part shared by
  # many frames is recorded once.
  def test_data_is_remembered_during_a_build
    pic = circle.glowing
    refute_same data(pic), data(pic)
    Asobi::Memo.during { assert_same data(pic), data(pic) }
  end

  # --- one definition of the rules -------------------------------------------------

  def test_svg_follows_the_drawing
    pic = everything
    assert_equal Asobi::SVG.fragment(pic), pic.svg
    refute Asobi::Circle.instance_methods(false).include?(:svg), "pictures do not write SVG themselves"
    refute Asobi::Many.instance_methods(false).include?(:svg)
    assert_equal Asobi::Art, Asobi::Circle.instance_method(:svg).owner
  end
end
