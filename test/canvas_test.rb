# frozen_string_literal: true

require "test_helper"
require "json"
require "tmpdir"

# The Canvas renderer, Ruby side (lib/asobi/canvas.rb): the Canvas reel v1
# of DESIGN.md section 16, and the renderer: option.
class CanvasTest < Minitest::Test
  KEYS = %w[asobi v view background fps colors gradients looks shapes fonts shared scene].freeze
  ORIGINS = %w[center left right top bottom top_left top_right bottom_left bottom_right].freeze
  BLENDS = %w[screen multiply overlay lighten darken difference].freeze
  FONT_NAME = /\A[\p{L}\p{M}\p{Nd} _.\-]+\z/

  def reel(picture, **options) = Asobi::Reel.of(picture, renderer: :canvas, **options)
  def json(reel) = Asobi::Reel.json(reel)

  # --- a strict reader of the format, as a browser's check would be --------

  # Checks every field of +reel+ against Canvas reel v1 and answers
  # [nodes, depth, work] of its scene, counted as the limits count them.
  def check(reel)
    assert_equal KEYS, reel.keys.first(KEYS.size)
    assert_empty reel.keys - KEYS - %w[grain code error controls song]
    assert_equal ["canvas", 1, 60], [reel["asobi"], reel["v"], reel["fps"]]
    assert_numbers reel["view"], 4
    assert_operator reel["view"][2], :>, 0
    assert_color reel["background"]
    assert_kind_of Numeric, reel["grain"] if reel.key?("grain")
    assert_equal false, reel["controls"] if reel.key?("controls")
    reel["colors"].each { assert_color _1 }
    colors = reel["colors"].size
    reel["gradients"].each do |g|
      assert_includes %w[linear radial], g[0]
      assert_numbers g[1..-2], g[0] == "linear" ? 4 : 3
      assert_operator g.last.size, :>=, 2
      g.last.each { assert_index _1, colors }
    end
    reel["looks"].each { check_look(_1, colors, reel["gradients"].size) }
    reel["shapes"].each { check_shape(_1, reel["fonts"].size) }
    reel["fonts"].each do |names|
      refute_empty names
      names.each { assert_match FONT_NAME, _1 }
    end
    counts = []
    reel["shared"].each_with_index { |node, i| counts << walk(node, reel, counts, i) }
    walk(reel["scene"], reel, counts, counts.size)
  end

  # [nodes, depth, work] of one node (work: the path numbers and the text
  # characters, in UTF-16 as a browser counts, it draws); +counts+ of the
  # shared parts it may use (only those before +limit+).
  def walk(node, reel, counts, limit)
    assert_kind_of Array, node
    kind, *rest = node
    case kind
    when "draw"
      assert_equal 2, rest.size
      assert_index rest[0], reel["shapes"].size
      assert_index rest[1], reel["looks"].size
      shape, what = reel["shapes"][rest[0]]
      work = 0
      work = what.size if shape == "path"
      work = what.encode("UTF-16LE").bytesize / 2 if shape == "text"
      [1, 1, work]
    when "group", "tiles"
      assert_equal 1, rest.size
      under = rest[0].map { walk(_1, reel, counts, limit) }
      [1 + under.sum(&:first), 1 + (under.map { _1[1] }.max || 0), under.sum(&:last)]
    when "move"
      assert_numbers rest[0, 2], 2
      nodes, depth, work = walk(rest[2], reel, counts, limit)
      [nodes + 1, depth + 1, work]
    when "place"
      assert_numbers rest[0], 6
      nodes, depth, work = walk(rest[1], reel, counts, limit)
      [nodes + 1, depth + 1, work]
    when "use"
      assert_equal 1, rest.size
      assert_index rest[0], limit
      nodes, depth, work = counts[rest[0]]
      [nodes + 1, depth + 1, work]
    when "look"
      look, inside = rest
      under = [walk(inside, reel, counts, limit)]
      assert_empty look.keys - %w[alpha sheet effects blend region]
      refute_empty look.keys - %w[region]
      assert_operator look["alpha"], :<, 1 if look.key?("alpha")
      assert_operator look["alpha"], :>, 0 if look.key?("alpha")
      if look.key?("sheet")
        assert_index look["sheet"][0], reel["gradients"].size
        assert_numbers look["sheet"][1..], 4
      end
      assert_includes BLENDS, look["blend"] if look.key?("blend")
      assert_equal look.key?("sheet") || look.key?("effects"), look.key?("region")
      assert_numbers look["region"], 4 if look.key?("region")
      Array(look["effects"]).each do |effect|
        case effect[0]
        when "glow"
          assert_includes [2, 3], effect.size
          assert_index effect[2], reel["colors"].size if effect.size == 3
        when "blur" then assert_numbers effect[1..], 1
        when "shadow"
          assert_numbers effect[1, 3], 3
          assert_index effect[4], reel["colors"].size
        when "clip", "tile"
          assert_equal 2, effect.size
          under << walk(effect[1], reel, counts, limit)
        else flunk "unknown effect #{effect.inspect}"
        end
      end
      refute_empty look["effects"] if look.key?("effects")
      [1 + under.sum(&:first), 1 + under.map { _1[1] }.max, under.sum(&:last)]
    else flunk "unknown node #{node.inspect}"
    end
  end

  def check_look(look, colors, gradients)
    refute_empty look
    assert_empty look.keys - %w[fill fill_gradient stroke stroke_gradient width]
    refute(look.key?("fill") && look.key?("fill_gradient"))
    refute(look.key?("stroke") && look.key?("stroke_gradient"))
    %w[fill stroke].each { assert_index look[_1], colors if look.key?(_1) }
    %w[fill_gradient stroke_gradient].each { assert_index look[_1], gradients if look.key?(_1) }
    lined = look.key?("stroke") || look.key?("stroke_gradient")
    assert_equal lined, look.key?("width")
    assert_operator look["width"], :>, 0 if lined
  end

  def check_shape(shape, fonts)
    case shape[0]
    when "circle" then assert_numbers shape[1..], 1, positive: true
    when "ellipse" then assert_numbers shape[1..], 2, positive: true
    when "rect"
      assert_numbers shape[1..], 4
      assert(shape[3].positive? && shape[4].positive?)
    when "path"
      assert_equal 3, shape.size
      assert_includes %w[nonzero evenodd], shape[2]
      numbers = shape[1]
      at = 0
      while at < numbers.size
        size = { 0 => 2, 1 => 2, 2 => 6, 3 => 4, 4 => 0 }.fetch(numbers[at])
        assert_numbers numbers[at + 1, size], size
        at += 1 + size
      end
      assert_equal numbers.size, at
    when "text"
      assert_equal 7, shape.size
      assert_kind_of String, shape[1]
      refute_empty shape[1]
      assert_operator shape[2], :>, 0
      assert_index shape[3], fonts
      assert_includes ORIGINS, shape[4]
      assert_numbers shape[5, 2], 2
    else flunk "unknown shape #{shape.inspect}"
    end
  end

  def assert_numbers(list, size, positive: false)
    assert_kind_of Array, list
    assert_equal size, list.size, list.inspect
    list.each do |n|
      assert(n.is_a?(Integer) || (n.is_a?(Float) && n.finite? && n != n.round), "#{n.inspect} is not written short")
      assert_operator n, :>, 0 if positive
    end
  end

  def assert_color(color)
    assert_equal 4, color.size
    color.first(3).each { assert(_1.is_a?(Integer) && _1.between?(0, 255)) }
    assert(color[3].is_a?(Numeric) && color[3].between?(0, 1))
  end

  def assert_index(number, size)
    assert_kind_of Integer, number
    assert_operator number, :>=, 0
    assert_operator number, :<, size
  end

  # Every kind of node, look and effect (as tools/canvas/fixtures.rb draws).
  def pictures
    {
      shapes: [circle(8), ellipse(12, 7), rect(16, 10), triangle(14), ring(12, 4), text("hi", font: "serif")].to_art,
      inherit: [[circle(6), square(12).colored(:gold)].to_art.colored(:crimson), triangle(12),
                [circle(5), circle(3)].to_art.outlined(:teal, width: 2)].to_art.colored(:navy),
      place: [rect(20, 8).rotate(30), square(10).scale(width: 2, height: 0.5)].to_art,
      fade: [circle(10).colored(:crimson).opacity(0.5), [circle(4), circle(4).move(right: 3)].to_art.opacity(0.5)].to_art,
      gradients: [circle(12).colored(from: :gold, to: :crimson), circle(8).colored(from: :white, to: :navy, around: true),
                  circle(4).repeat(4).in_row(gap: 2).colored(from: :deeppink, to: :teal)].to_art,
      effects: [circle(6).glowing(4), circle(6).glowing(6, color: :gold).blurred(1), square(10).shadowed(3, color: :navy),
                circle(3).repeat(9).in_grid(3, gap: 1).clipped_by(heart(20)).blended(:screen)].to_art,
      every_look: [circle(8), square(12).move(right: 10)].to_art.colored(from: :orange, to: :purple).opacity(0.7)
                                                         .glowing(3).shadowed(2).blended(:multiply),
      kaleidoscope: star(5, 8).colored(:gold).move(right: 10).kaleidoscope(6).move(right: 12).kaleidoscope(4)
    }
  end

  # --- the format -------------------------------------------------------------

  def test_a_still_picture_is_a_canvas_reel
    r = reel(circle(10))
    assert_equal KEYS + %w[code error], r.keys
    assert_equal({ "asobi" => "canvas", "v" => 1, "view" => [-12, -12, 24, 24], "background" => [255, 255, 255, 1],
                   "fps" => 60, "colors" => [[0, 0, 0, 1]], "gradients" => [], "looks" => [{ "fill" => 0 }],
                   "shapes" => [["circle", 10]], "fonts" => [], "shared" => [], "scene" => ["draw", 0, 0],
                   "code" => nil, "error" => nil }, r)
    assert_equal '{"asobi":"canvas","v":1,"view":[-12,-12,24,24],"background":[255,255,255,1],"fps":60,' \
                 '"colors":[[0,0,0,1]],"gradients":[],"looks":[{"fill":0}],"shapes":[["circle",10]],"fonts":[],' \
                 '"shared":[],"scene":["draw",0,0],"code":null,"error":null}', json(r)
  end

  def test_every_picture_reads_strictly_and_counts_as_the_builder_counts
    pictures.each do |name, picture|
      r = reel(picture)
      builder = Asobi::Canvas::Builder.new
      Asobi::Memo.during { builder.scene(picture) }
      assert_equal [builder.nodes, builder.depth, builder.work], check(r), name.to_s
      assert_equal r, JSON.parse(json(r)), "#{name}: JSON keeps every value as it is"
    end
  end

  def test_numbers_are_rounded_like_svg_and_whole_ones_have_no_point
    r = reel(Asobi::Many.new([circle(1.23456), circle(2.0).move(right: 3.0004, down: -0.0001)]))
    assert_equal [["circle", 1.235], ["circle", 2]], r["shapes"]
    assert_equal ["move", 3, 0, ["draw", 1, 0]], r["scene"][1][1]
    refute_match(/\d\.0[,\]]|-0[,\]]/, json(r))
    assert_equal 0, Asobi::Canvas.num(-0.0001)
    assert_kind_of Integer, Asobi::Canvas.num(5.0)
  end

  def test_each_colour_look_and_shape_is_written_once
    dots = Asobi::Many.new(Array.new(50) { |i| circle(3).colored(:crimson).move(right: (i + 1) * 7) })
    r = reel(dots)
    assert_equal [[[220, 20, 60, 1]], [{ "fill" => 0 }], [["circle", 3]]], [r["colors"], r["looks"], r["shapes"]]
    assert_equal 50, r["scene"][1].size
    assert(r["scene"][1].all? { _1[3] == ["draw", 0, 0] })
  end

  def test_colours_are_given_to_every_shape_in_ruby
    r = reel(pictures[:inherit])
    colors = r["colors"]
    looks = r["looks"].map { |look| look.to_h { |k, v| [k, k == "width" ? v : colors[v]] } }
    draws = r["scene"][1].map { looks[_1[3][2]] }
    assert_equal [{ "fill" => [220, 20, 60, 1] }, { "fill" => [255, 215, 0, 1] }, { "fill" => [0, 0, 128, 1] },
                  { "stroke" => [0, 128, 128, 1], "width" => 2 }, { "stroke" => [0, 128, 128, 1], "width" => 2 }], draws
    assert_equal [{ "fill" => 0 }], reel(circle)["looks"], "black, with no line, when nothing says otherwise"
  end

  def test_colours_are_red_green_blue_and_alpha
    r = reel([circle.colored("#ff000080"), circle.colored("rgba(0, 0, 255, 0.5)"), circle.colored("hsl(120, 100%, 50%)"),
              circle.colored(:currentcolor)].to_art)
    assert_equal [[255, 0, 0, 0.502], [0, 0, 255, 0.5], [0, 255, 0, 1], [0, 0, 0, 1]], r["colors"]
    assert_equal [0, 0, 0, 1], reel(circle, on: :black)["background"]
    assert_equal [0, 0, 0, 0], reel(circle, on: nil)["background"]
    assert_equal [0, 0, 0, 0], reel(circle, on: :transparent)["background"]
  end

  def test_what_cannot_be_seen_is_left_out
    assert_equal ["group", []], reel(circle.colored(:none))["scene"]
    assert_equal ["group", []], reel(circle.colored(:transparent))["scene"]
    assert_equal ["group", []], reel(circle(0))["scene"]
    assert_equal ["group", []], reel(Asobi::Many.new([]))["scene"]
    hidden = reel(circle.opacity(0))
    assert_equal ["group", []], hidden["scene"]
    assert_empty hidden["shapes"], "what no one can see is not built at all"
    assert_equal ["group", []], reel(circle.repeat(300_000).opacity(0))["scene"], "nor counted"
    no_line = Asobi::Styled.new(circle, { fill: "black", stroke: "navy", stroke_width: 0 })
    assert_equal [{ "fill" => 0 }], reel(no_line)["looks"], "a line of width 0 is no line"
  end

  def test_paths_are_numbers
    r = reel(path([0, 0], [10, 0], [10, 10], closed: true)) # centred on the origin, as every shape
    assert_equal [["path", [0, -5, -5, 1, 5, -5, 1, 5, 5, 4], "nonzero"]], r["shapes"]
    ring = reel(ring(10, 2))["shapes"].first
    assert_equal "evenodd", ring[2]
    assert_includes ring[1], 2, "curves are C (2)"
  end

  def test_words_name_their_font_and_their_origin
    r = reel([text("a", font: "Menlo, monospace"), text("b"), text("c", font: "  Helvetica   Neue ,Serif")].to_art.in_column(align: :left))
    assert_equal [%w[Menlo monospace], ["sans-serif"], ["Helvetica Neue", "serif"]], r["fonts"]
    assert_equal [["text", "a", 16, 0, "left", -4.8, 0], ["text", "b", 16, 1, "left", -4.8, 0],
                  ["text", "c", 16, 2, "left", -4.8, 0]], r["shapes"]
    assert_equal [["ヒラギノ角ゴシック", "ui-monospace"]], reel(text("あ", font: "ヒラギノ角ゴシック, UI-Monospace"))["fonts"]
    assert_equal [["sans-serif"]], reel(text("a", font: ""))["fonts"]
  end

  # Words that were given neither are written as ever, the others with both.
  def test_words_with_a_weight_and_a_spacing
    r = reel([text("a"), text("b", weight: :bold), text("c", spacing: 3), text("d", size: 9, weight: 250, spacing: -0.5)].to_art.in_column(align: :right))
    assert_equal 1, r["v"]
    assert_equal [["text", "a", 16, 0, "right", 4.8, 0], ["text", "b", 16, 0, "right", 4.8, 0, 700, 0], ["text", "c", 16, 0, "right", 7.8, 0, 400, 3],
                  ["text", "d", 9, 0, "right", 2.2, 0, 250, -0.5]], r["shapes"]
    low = by(:music, :low)
    r = reel(text("a", weight: 100 + low * 800, spacing: low * 4))
    shape = r["shapes"].first
    assert_equal [9, "text", "a", 16], [shape.size, *shape.first(3)]
    assert_equal [[100, 900], [0, 4], [0, 2]], [7, 8, 5].map { |i| WholeReel.numbers(r["tracks"][shape[i][0]]).minmax }, "x goes with the spacing"
  end

  def test_a_font_with_other_signs_is_a_teaching_error_in_both_languages
    ["'Comic Sans MS'", "Menlo; color: red", "a\"b", "x(y)"].each do |font|
      error = assert_raises(ArgumentError) { reel(text("a", font:)) }
      assert_includes error.message, font.inspect
      assert_includes error.message, "renderer: :svg"
      assert_includes error.message, "like text"
    end
    in_language(:ja) do
      error = assert_raises(ArgumentError) { reel(text("a", font: "'Comic Sans MS'")) }
      assert_includes error.message, "文字・数字・空白・ハイフン・下線・点"
      assert_includes error.message, "例："
    end
    # SVG draws any font, as before.
    assert_includes Asobi::Reel.of(text("a", font: "'Comic Sans MS'"), renderer: :svg)["frames"][0], "Comic Sans MS"
    assert_includes text("a", font: "'Comic Sans MS'").to_svg, "Comic Sans MS"
  end

  def test_a_transform_is_a_move_or_a_place
    r = reel(Asobi::Many.new([circle.move(right: 5), circle.move(right: 1).rotate(90), circle.move(right: 1).scale(2)]))
    moves = r["scene"][1]
    assert_equal ["move", 5, 0, ["draw", 0, 0]], moves[0]
    assert_equal ["place", [0, 1, -1, 0, 0, 1], ["draw", 0, 0]], moves[1]
    assert_equal ["place", [2, 0, 0, 2, 2, 0], ["draw", 0, 0]], moves[2]
    inner = Asobi::Transformed.new(Asobi::Transformed.new(circle, Asobi::Affine.translate(1, 2)), Asobi::Affine.translate(3, 4))
    assert_equal ["move", 4, 6, ["draw", 0, 0]], reel(inner)["scene"], "transforms inside each other are one"
  end

  def test_a_plain_group_inside_a_group_is_laid_into_it
    nested = Asobi::Many.new([Asobi::Many.new([circle(1), circle(2)]), circle(3)])
    assert_equal ["group", [["draw", 0, 0], ["draw", 1, 0], ["draw", 2, 0]]], reel(nested)["scene"]
    assert_equal ["draw", 0, 0], reel(Asobi::Many.new([circle(1)]))["scene"], "a group of one is that one"
  end

  # Unless what fades it tells the two apart: a picture is faded before its
  # glow or shadow and keeps its blend, a group is faded finished.
  def test_a_group_of_one_is_a_group_where_it_matters
    dot = circle(3)
    alone = ->(art) { reel(art)["scene"] }
    [dot.glowing(2), dot.shadowed(2), dot.blended(:multiply), dot.glowing(2).move(right: 3), dot.glowing(2).spin].each do |art|
      assert_equal ["group", [alone[art]]], alone[art.repeat(1)], art.inspect
      assert_equal alone[art.repeat(1)], alone[art.repeat(1).repeat(1)], "a group of a group"
      assert_equal alone[art + dot], alone[art.repeat(1) + dot], "among others"
    end
    [dot, dot.opacity(0.5), dot.blurred(2), dot.clipped_by(circle(2)), dot.spin, dot.fade, text("hi"), dot.repeat(2).in_row].each do |art|
      assert_equal alone[art], alone[art.repeat(1)], art.inspect
    end
    # frames: known once they are made
    plain = dot.animate(1) { |c, t| c.move(right: t) }
    glowing = dot.animate(1) { |c, t| c.glowing(1 + t) }
    assert_equal "frames", alone[plain.repeat(1)][0]
    assert_equal "group", alone[glowing.repeat(1)][0]
    assert_equal alone[plain], alone[plain.repeat(1)]
  end

  # --- see-through, gradients and effects ------------------------------------------

  def test_one_faded_shape_is_drawn_in_a_faded_colour
    r = reel(circle.colored(:crimson).opacity(0.5))
    assert_equal ["draw", 0, 1], r["scene"]
    assert_equal [[220, 20, 60, 1], [220, 20, 60, 0.5]], r["colors"]
    assert_equal [0, 0, 0, 0.25], reel(Asobi::Many.new([circle.opacity(0.5)]).opacity(0.5))["colors"].last
    assert_equal ["move", 4, 0, ["draw", 0, 1]], reel(circle.move(right: 4).opacity(0.5))["scene"]
  end

  def test_a_faded_group_or_fill_and_line_is_one_layer
    group = reel([circle(4), circle(4).move(right: 3)].to_art.opacity(0.5))["scene"]
    assert_equal ["look", { "alpha" => 0.5 }], group.first(2)
    both = reel(circle.colored(:gold).stroke(:navy, width: 4).opacity(0.5))["scene"]
    assert_equal ["look", { "alpha" => 0.5 }, ["draw", 0, 0]], both
    words = reel(text("hi").opacity(0.5))["scene"]
    assert_equal "look", words[0], "letters may overlap: words fade as one layer"
  end

  def test_a_gradient_is_a_table_entry_in_the_shapes_own_look
    r = reel(circle(12).colored(from: :gold, to: :crimson))
    assert_equal [{ "fill_gradient" => 0 }], r["looks"]
    assert_equal [["linear", 0, -12, 0, 12, [0, 1, 2]]], r["gradients"]
    assert_equal [[255, 215, 0, 1], [255, 123, 0, 1], [220, 20, 60, 1]], r["colors"]
    radial = reel(circle(8).colored(from: :white, to: :navy, around: true))
    assert_equal "radial", radial["gradients"][0][0]
    assert_equal [0, 0, 8], radial["gradients"][0][1, 3]
  end

  def test_a_gradient_on_a_group_is_one_sheet_as_svg_draws_it
    picture = circle(4).repeat(4).in_row(gap: 2).colored(from: :deeppink, to: :teal)
    r = reel(picture)
    look = r["scene"][1]
    assert_equal %w[sheet region], look.keys
    assert_equal [{ "fill" => 0 }], r["looks"], "inside the sheet only where the shapes are counts"
    svg = picture.svg
    rect = svg.match(/<rect x="([^"]+)" y="([^"]+)" width="([^"]+)" height="([^"]+)" fill="url/).captures
    assert_equal rect.map { Asobi::Canvas.num(_1.to_f) }, look["sheet"][1..]
    assert_equal look["sheet"][1..], look["region"]
  end

  def test_effects_keep_their_order_inside_one_look
    glow_then_clip = reel(star(5, 12).glowing(5).clipped_by(circle(10)))["scene"]
    clip_then_glow = reel(star(5, 12).clipped_by(circle(10)).glowing(5))["scene"]
    assert_equal [["glow", 2.5], ["clip", ["draw", 1, 0]]], glow_then_clip[1]["effects"]
    assert_equal [["clip", ["draw", 1, 0]], ["glow", 2.5]], clip_then_glow[1]["effects"]
    picture = square(10).glowing(6, color: :gold).blurred(1).shadowed(3, right: 1, color: :navy, opacity: 0.6)
    r = reel(picture)
    effects = r["scene"][1]["effects"]
    assert_equal [["glow", 3, 1], ["blur", 1], ["shadow", 1, 3, 1.5, 2]], effects
    assert_equal [[0, 0, 0, 1], [255, 215, 0, 1], [0, 0, 128, 0.6]], r["colors"]
    sigmas = picture.svg.scan(/stdDeviation="([^"]+)"/).flatten.map { Asobi::Canvas.num(_1.to_f) }
    assert_equal sigmas, [effects[0][1], effects[1][1], effects[2][3]], "each blur is SVG's standard deviation"
  end

  def test_the_region_of_an_effect_is_where_svg_lets_it_paint
    picture = circle(6).glowing(4)
    region = reel(picture)["scene"][1]["region"]
    filter = picture.svg.match(/<filter [^>]*x="([^"]+)" y="([^"]+)" width="([^"]+)" height="([^"]+)"/).captures
    assert_equal filter.map { Asobi::Canvas.num(_1.to_f) }, region
  end

  def test_a_window_is_drawn_in_the_default_look_and_one_showing_nothing_hides_all
    r = reel(circle(10).colored(:gold).clipped_by(square(8).colored(:navy)))
    assert_equal ["clip", ["draw", 1, 1]], r["scene"][1]["effects"][0]
    assert_equal({ "fill" => 1 }, r["looks"][1])
    assert_equal [0, 0, 128, 1], r["colors"][1], "the window's own colour (only where it covers counts)"
    assert_equal ["group", []], reel(circle(10).clipped_by(square(8).colored(:none)))["scene"]
  end

  def test_blend_is_the_outermost_step
    look = reel(Asobi::Many.new([circle, circle.move(right: 3)]).opacity(0.5).glowing(2).blended(:screen))["scene"][1]
    assert_equal %w[alpha effects blend region], look.keys
    assert_equal "screen", look["blend"]
  end

  def test_a_kaleidoscope_is_tiles_cut_by_windows_of_one_shared_picture
    r = reel(star(5, 8).colored(:crimson).move(right: 10).kaleidoscope(6))
    assert_equal "tiles", r["scene"][0]
    slices = r["scene"][1]
    assert_equal 12, slices.size
    slices.each do |slice|
      assert_equal "look", slice[0]
      assert_equal "tile", slice[1]["effects"][0][0]
      assert_includes [["use", 0]], slice[2][0] == "place" ? slice[2][2] : slice[2]
    end
    assert_equal 1, r["shared"].size
    nested = reel(pictures[:kaleidoscope])
    assert_equal 2, nested["shared"].size
    assert_includes JSON.generate(nested["shared"][1]), '["use",0]', "a shared part uses only those before it"
  end

  def test_grain_paper_controls_code_and_song
    r = reel(circle, grain: true, paper: [800, 600], controls: false, code: "show circle\n")
    assert_equal 0.12, r["grain"]
    assert_equal [-400, -300, 800, 600], r["view"]
    assert_equal false, r["controls"]
    assert_equal "show circle\n", r["code"]
    assert_equal KEYS + %w[grain code error controls], r.keys
    refute reel(circle, grain: 0).key?("grain")
  end

  def test_the_same_picture_gives_the_same_json
    a = json(reel(pictures[:every_look]))
    assert_equal a, json(reel(pictures[:every_look]))
    assert_equal json(reel(pictures[:kaleidoscope])), json(reel(pictures[:kaleidoscope]))
  end

  # --- limits -------------------------------------------------------------------

  def test_more_than_200_000_nodes_is_a_teaching_error
    builder = Asobi::Canvas::Builder.new
    builder.scene(circle.repeat(199_999))
    assert_equal 200_000, builder.nodes, "a group and its shapes"
    many = circle.repeat(200_000)
    error = assert_raises(ArgumentError) { reel(many) }
    assert_includes error.message, "200,000"
    assert_includes error.message, "renderer: :svg"
    in_language(:ja) do
      assert_includes assert_raises(ArgumentError) { reel(many) }.message, "20 万"
    end
    assert Asobi::Reel.of(many, renderer: :svg)["frames"], "SVG draws it"
  end

  def test_more_than_1_000_deep_is_a_teaching_error
    deep = circle
    499.times { deep = Asobi::Many.new([deep, circle]).opacity(0.9) } # a look and a group a level
    r = reel(deep)
    assert_equal 999, check(r)[1]
    assert_includes Asobi::Reel.json(r), '"alpha":0.9', "JSON goes deeper than 100"
    deeper = Asobi::Many.new([deep, circle]).opacity(0.9)
    error = assert_raises(ArgumentError) { reel(deeper) }
    assert_includes error.message, "1,000"
    assert_includes error.message, "renderer: :svg"
    in_language(:ja) { assert_includes assert_raises(ArgumentError) { reel(deeper) }.message, "1,000 段" }
  end

  def test_more_than_20_000_000_characters_is_a_teaching_error
    long = "x" * 20_000_000 # words that long are over the caps below: the code makes it long
    error = assert_raises(ArgumentError) { reel(circle, code: long) }
    assert_includes error.message, "20,000,000"
    in_language(:ja) { assert_includes assert_raises(ArgumentError) { reel(circle, code: long) }.message, "2000 万" }
    assert_equal 2, Asobi::Canvas.length("😀"), "as a browser counts"
    assert_equal 3, Asobi::Canvas.length("aあ😀".delete("a"))
  end

  def test_more_than_20_000_000_path_numbers_and_characters_to_draw_is_a_teaching_error
    words = text("x" * 10_000).repeat(2_000) # one shape drawn 2,000 times: no use, a short reel
    builder = Asobi::Canvas::Builder.new
    Asobi::Memo.during { builder.scene(words) }
    assert_equal 20_000_000, builder.work
    r = reel(words)
    assert_equal 20_000_000, check(r)[2], "the limit itself"
    assert_operator json(r).length, :<, 40_000
    more = Asobi::Many.new([words, text("y")])
    error = assert_raises(ArgumentError) { reel(more) }
    assert_includes error.message, "more than 20,000,000 path numbers and text characters in one frame"
    assert_includes error.message, "renderer: :svg"
    in_language(:ja) { assert_includes assert_raises(ArgumentError) { reel(more) }.message, "2000 万" }
    assert Asobi::Reel.of(more, renderer: :svg)["frames"], "SVG draws it"
  end

  def test_a_use_bomb_of_a_heavy_path_is_a_teaching_error
    heavy = path(*Array.new(1_000) { |i| [i, (i * 7) % 13] }) # 3,000 numbers
    twice = heavy.kaleidoscope(12).kaleidoscope(12)
    r = reel(twice)
    nodes, _, work = check(r)
    assert_equal 1_734_000, work, "144 copies of the path, and the slices' windows"
    assert_operator nodes, :<, 3_000
    bomb = twice.kaleidoscope(12) # 12 times as much, from a reel of some 25,000 characters
    error = assert_raises(ArgumentError) { reel(bomb) }
    assert_includes error.message, "20,000,000 path numbers", "the work, not the nodes"
    assert Asobi::Reel.of(bomb, renderer: :svg)["frames"], "SVG draws it"
  end

  def test_a_text_of_more_than_10_000_characters_is_a_teaching_error
    assert reel(text("x" * 10_000))
    assert reel(text("😀" * 5_000)), "10,000 as a browser counts"
    ["x" * 10_001, "#{"😀" * 5_000}x", "😀" * 5_001].each do |words|
      error = assert_raises(ArgumentError) { reel(text(words)) }
      assert_includes error.message, "at most 10,000 characters"
      assert_includes error.message, "renderer: :svg"
    end
    assert_includes assert_raises(ArgumentError) { reel(text("😀" * 5_001)) }.message, "this one is 10002",
                    "5,001 emoji, 10,002 as a browser counts"
    in_language(:ja) { assert_includes assert_raises(ArgumentError) { reel(text("x" * 10_001)) }.message, "1 万文字まで" }
    assert Asobi::Reel.of(text("😀" * 5_001), renderer: :svg)["frames"], "SVG draws it"
  end

  def test_a_font_name_over_100_characters_or_more_than_32_names_is_a_teaching_error
    assert_equal [["a" * 100]], reel(text("a", font: "a" * 100))["fonts"]
    assert_equal [["𝒜" * 50]], reel(text("a", font: "𝒜" * 50))["fonts"], "100 as a browser counts"
    # 101, 102 as a browser counts, and 197 as written in small letters
    ["a" * 101, "𝒜" * 51, "ui-#{"İ" * 97}"].each do |font|
      error = assert_raises(ArgumentError) { reel(text("a", font:)) }
      assert_includes error.message, "at most 100 characters"
      assert_includes error.message, "renderer: :svg"
    end
    names = Array.new(32) { "f#{_1}" }
    assert_equal [names], reel(text("a", font: names.join(", ")))["fonts"]
    error = assert_raises(ArgumentError) { reel(text("a", font: [*names, "f32"].join(", "))) }
    assert_includes error.message, "at most 32 names"
    assert_includes error.message, "You gave 33"
    in_language(:ja) do
      assert_includes assert_raises(ArgumentError) { reel(text("a", font: "a" * 101)) }.message, "100 文字まで"
      assert_includes assert_raises(ArgumentError) { reel(text("a", font: [*names, "f32"].join(","))) }.message, "32 個まで"
    end
    assert_includes Asobi::Reel.of(text("a", font: "a" * 101), renderer: :svg)["frames"][0], "a" * 101, "SVG draws it"
  end

  # --- the renderer: option ---------------------------------------------------------

  def test_renderer_is_canvas_or_svg_and_anything_else_teaches
    [:png, "svg", 1].each do |bad|
      error = assert_raises(ArgumentError) { Asobi::Reel.of(circle, renderer: bad) }
      assert_includes error.message, "renderer can be :canvas or :svg"
      assert_includes error.message, bad.inspect
    end
    in_language(:ja) do
      assert_includes assert_raises(ArgumentError) { Asobi::Reel.of(circle, renderer: :png) }.message,
                      "renderer には :canvas か :svg を渡してください"
    end
    assert_raises(ArgumentError) { Asobi::Reel.preview(circle.spin, renderer: :png) }
    assert_raises(ArgumentError) { Asobi::Reel.preview(circle, renderer: :png) }
    assert_raises(ArgumentError) { Asobi::Reel.steps(circle, renderer: :png) }
    assert_raises(ArgumentError) { Asobi::Reel.html(circle, renderer: :png) }
    assert_raises(ArgumentError) { show circle, renderer: :png }
    assert_raises(ArgumentError) { Asobi::Reel.default_renderer = :png }
    Dir.mktmpdir { |dir| assert_raises(ArgumentError) { circle.save(File.join(dir, "x.html"), renderer: :png) } }
  end

  def test_svg_is_the_reel_as_it_always_was_and_nil_is_the_default
    with_renderer(:canvas) do
      assert_equal "canvas", Asobi::Reel.of(circle)["asobi"]
      assert_equal Asobi::Reel.of(circle, renderer: :svg),
                   { "frames" => [circle.svg], "fps" => 1, "view" => [-12.0, -12.0, 24.0, 24.0], "background" => "white",
                     "code" => nil, "error" => nil }
    end
    with_renderer(:svg) { assert Asobi::Reel.of(circle, renderer: nil)["frames"] }
  end

  # renderer: :canvas draws moving and reacting pictures from their clock
  # parts, and so does the default renderer (Reel::CANVAS_MOVES_BY_DEFAULT,
  # since the end of stage 2); with default_renderer :svg (the site's,
  # until stage 6) they are the SVG reels of 0.3.
  def test_motions_and_reacting_pictures_are_canvas_reels_when_renderer_canvas_says_so
    spin = circle.move(right: 3).spin
    canvas = reel(spin)
    assert_equal "canvas", canvas["asobi"]
    assert_equal "word", canvas["scene"][0]
    assert_equal canvas, Asobi::Reel.preview(spin, renderer: :canvas), "words only: the preview is the whole reel"
    reacting = [circle, square.pulse.when_clicked].to_art
    assert_includes json(reel(reacting)), '["react",{"turn":"click"},["word",{"is":"pulse"'
    svg = Asobi::Reel.of(reacting, renderer: :svg)
    assert svg["parts"]
    assert_equal canvas, Asobi::Reel.of(spin)
    assert_equal reel(reacting), Asobi::Reel.of(reacting)
    with_renderer(:svg) do
      assert_equal Asobi::Reel.of(spin, renderer: :svg), Asobi::Reel.of(spin)
      assert_equal true, Asobi::Reel.preview(spin)["pending"]
      assert_equal svg, Asobi::Reel.of(reacting)
    end
  end

  # Your own object with every and at(t): a motion without a plan.
  class Slide
    def every = 2.0
    def at(seconds) = Asobi.circle(radius: 5).move(right: seconds * 10)
  end

  def test_your_own_motion_stays_an_svg_reel_as_in_0_3
    slide = Slide.new
    svg = Asobi::Reel.of(slide, renderer: :svg)
    assert_equal 60, svg["frames"].size
    assert_equal svg, reel(slide), "no plan to read clock parts from"
    assert_equal svg, Asobi::Reel.of(slide)
    assert_equal Asobi::Reel.preview(slide, renderer: :svg), Asobi::Reel.preview(slide, renderer: :canvas)
    assert_equal svg, Asobi::Reel.steps(slide, renderer: :canvas).step
  end

  def test_steps_make_the_canvas_reel_in_one_piece
    steps = Asobi::Reel.steps(pictures[:every_look], renderer: :canvas)
    whole = steps.step(0.0001)
    assert steps.done?
    assert_equal reel(pictures[:every_look]), whole
  end

  def test_show_save_and_html_take_the_renderer
    Asobi::Sketch.forget
    canvas = Asobi::Sketch.run("show circle, renderer: :canvas\n", name: "c.rb")
    assert_equal "canvas", canvas["asobi"]
    assert_equal "show circle, renderer: :canvas\n", canvas["code"]
    assert Asobi::Sketch.run("show circle, renderer: :svg\n", name: "s.rb")["frames"]
    assert_match(/\Ab\.rb:1 .*renderer can be/, Asobi::Sketch.run("show circle, renderer: :png\n", name: "b.rb")["error"])
    page = Asobi::Reel.html(circle, renderer: :canvas)
    assert_includes page, '{"asobi":"canvas","v":1,'
    assert_equal page, Asobi::Reel.html(reel(circle)), "a Canvas reel is put in the page as it is"
    Dir.mktmpdir do |dir|
      path = File.join(dir, "x.html")
      circle.save(path, renderer: :canvas)
      assert_includes File.read(path, encoding: "UTF-8"), '"asobi":"canvas"'
    end
  ensure
    Asobi::Sketch.forget
  end

  def test_words_with_a_script_end_are_safe_in_the_page
    page = Asobi::Reel.html(text("</script><b>"), renderer: :canvas)
    refute_includes page[page.index("update(")..], "</script><b>"
    assert_includes page, "\\u003c/script>\\u003cb>"
  end

  # --- moving and reacting pictures: clock parts (DESIGN.md section 16, ② ) ------

  CLOCK = Asobi::Clock
  ROOM = Asobi::Box.new(-10.0, -10.0, 10.0, 10.0)

  # Clock parts put together by hand, as Clock.of makes them.
  def clock_word(is, every, child, delay: 0.0, peak: nil, room: :box, **params)
    child = Asobi.art(child)
    room = child.box(Asobi::IDENTITY) if room == :box
    CLOCK::Word.new(is:, every: every.to_f, delay: delay.to_f, peak:, params:, child:, room:)
  end

  def clock_frames(every, delay: 0.0, child: nil, value: false, key: nil, room: ROOM, &frame)
    count = value ? 61 : (every * 60).round.clamp(1, 3600)
    CLOCK::Frames.new(every: every.to_f, delay: delay.to_f, room:, child: child && Asobi.art(child), count:, frame:,
                      value:, key:)
  end

  def a_hole = CLOCK::Hole.new
  def group_of(*items) = Asobi::Many.new(items)
  def in_fill(thing, fill) = Asobi::Styled.new(art: Asobi.art(thing), style: { fill: })
  def clock_reel(picture, **options) = Asobi::Canvas.reel(picture, view: [-10, -10, 20, 20], **options)

  # +reel+ with its frames parts written out (see whole_frames), and plain
  # tables for them.
  def whole(reel) = WholeReel.of(reel)

  # What each frame of each part draws: the same number for the same frame,
  # in every reel asked with the same +book+, whatever is where in the tables.
  def frame_pictures(reel, book) = WholeReel.pictures(reel, book)["frames"]

  # The colour each draw of +list+ (a frame) is filled with.
  def fills(reel, list) = list.map { |draw| reel["colors"][reel["looks"][draw[2]]["fill"]] }

  # Runs the block with Canvas's limit +name+ at +value+, to reach it with a
  # small picture.
  def with_limit(name, value, place = Asobi::Canvas)
    old = place.const_get(name)
    place.send(:remove_const, name)
    place.const_set(name, value)
    yield
  ensure
    place.send(:remove_const, name)
    place.const_set(name, old)
  end

  # The uses and the frames nodes in +node+, not in the parts they point
  # to: [uses, frames].
  def pointers(node, uses = [], frames = [])
    case node[0]
    when "use" then uses << node[1]
    when "frames"
      frames << node[1]
      pointers(node[5], uses, frames) if node.size > 5
    when "move" then pointers(node[3], uses, frames)
    when "place", "word", "react", "later" then pointers(node[2], uses, frames)
    when "look"
      Array(node[1]["effects"]).each { |e| pointers(e[1], uses, frames) if %w[clip tile].include?(e[0]) }
      pointers(node[2], uses, frames)
    when "group", "tiles" then node[1].each { pointers(_1, uses, frames) }
    end
    [uses, frames]
  end

  # The order check.js reads the tables in: a use in shared part j points
  # before j; a frames node in frames part k points before k; when shared
  # part j has a frames node of part k, the uses in frames parts 0 to k
  # point before j.
  def assert_order(reel)
    table = reel.fetch("frames", [])
    of_part = ->(part) { pointers(["group", part.is_a?(Hash) ? part["items"].map(&:last) : part.flatten(1)]) }
    reel["shared"].each_with_index do |node, j|
      uses, frames = pointers(node)
      assert(uses.all? { _1 < j }, "shared #{j} uses only shared parts before it")
      frames.each do |k|
        assert(table[0..k].all? { |part| of_part.(part)[0].all? { _1 < j } }, "frames 0..#{k} use only shared parts before #{j}")
      end
    end
    table.each_with_index do |part, k|
      assert(of_part.(part)[1].all? { _1 < k }, "frames part #{k} points only to parts before it")
    end
  end

  # Every frames node of +reel+: in the scene, the shared parts and the frames.
  def frames_nodes(reel)
    found = []
    look = lambda do |node|
      node = node["items"] if node.is_a?(Hash)
      return unless node.is_a?(Array)

      found << node if node[0] == "frames" && node[1].is_a?(Integer)
      node.each { look.(_1) }
    end
    [reel["scene"], reel["shared"], reel.fetch("frames", [])].each { look.(_1) }
    found
  end

  def test_a_word_writes_its_name_every_delay_peak_and_own_numbers_not_rounded
    dot = circle(2)
    r = clock_reel(group_of(clock_word("spin", 7 / 3.0, dot, clockwise: true),
                            clock_word("spin", 2, dot, delay: -0.5, clockwise: false),
                            clock_word("pulse", 0.46875, dot, delay: 0.25, peak: 9.0, to: 1.23456789),
                            clock_word("shift_color", 2, in_fill(dot, CLOCK::SHIFT), from: "crimson", to: "#ffd70080", all: true),
                            clock_word("drift", 4, dot, dx: 40, dy: -3.5, room: nil)))
    spin, back, pulse, shift, drift = r["scene"][1]
    assert_equal ["word", { "is" => "spin", "every" => 7 / 3.0 }, ["draw", 0, 0], [-2, -2, 4, 4]], spin
    assert_includes json(r), '"every":2.3333333333333335', "times are not rounded"
    assert_equal({ "is" => "spin", "every" => 2, "delay" => 1.5, "clockwise" => false }, back[1], "a delay below 0, in the loop")
    assert_kind_of Integer, back[1]["every"]
    assert_equal({ "is" => "pulse", "every" => 0.46875, "delay" => 0.25, "peak" => 0.46875, "to" => 1.23456789 }, pulse[1])
    assert_equal %w[is every from to], shift[1].keys, "all: is Ruby's, not the reel's"
    assert_equal [[220, 20, 60, 1], [255, 215, 0, 0.502]], shift[1].values_at("from", "to").map { r["colors"][_1] }
    assert_equal({ "fill_shift" => true }, r["looks"][shift[2][2]])
    assert_equal [%w[is every dx dy], [0, 0, 0, 0]], [drift[1].keys, drift[3]], "no room: [0, 0, 0, 0]"
  end

  def test_a_line_in_shift_color_s_colour_keeps_its_width
    line = Asobi::Styled.new(art: square(4), style: { fill: "none", stroke: CLOCK::SHIFT, stroke_width: 2.5 })
    r = clock_reel(clock_word("shift_color", 2, line, from: "navy", to: "teal"))
    assert_equal [{ "stroke_shift" => true, "width" => 2.5 }], r["looks"]
  end

  # Stage 5 (DESIGN.md section 16, "⑤ の細部"): a word's ease is written
  # only when it is not the word's own way, where the check reads it
  # ("is every delay? peak? ease?", then the word's own numbers). A sway
  # with an ease starts x*/2 of its loop early: Ruby writes it in its
  # delay (0 is not written, as ever).
  def test_an_ease_is_written_only_when_used
    dot = circle(2)
    r = clock_reel(group_of(clock_word("spin", 4, dot, ease: :snap),
                            clock_word("pulse", 0.5, dot, delay: 0.25, peak: 9.0, to: 1.6, ease: :bounce),
                            clock_word("sway", 2, dot, by: 10.0)))
    spin, pulse, sway = r["scene"][1]
    assert_equal({ "is" => "spin", "every" => 4, "ease" => "snap" }, spin[1])
    assert_equal({ "is" => "pulse", "every" => 0.5, "delay" => 0.25, "peak" => 0.5, "ease" => "bounce", "to" => 1.6 }, pulse[1])
    assert_equal %w[is every delay peak ease to], pulse[1].keys
    assert_equal({ "is" => "sway", "every" => 2, "by" => 10 }, sway[1])
    scene = ->(motion) { Asobi::Reel.of(motion, renderer: :canvas)["scene"] }
    assert_equal({ "is" => "spin", "every" => { "beats" => 8 }, "ease" => "snap" }, scene.(circle(8).spin(beats: 8, ease: :snap))[1])
    assert_equal({ "is" => "pulse", "every" => { "beats" => 1 }, "ease" => "bounce", "to" => 1.6 },
                 scene.(circle(8).pulse(to: 1.6, beats: 1, ease: :bounce))[1])
    sway = scene.(square(8).sway(by: 10, ease: :bounce))[1]
    assert_equal %w[is every delay ease by], sway.keys
    assert_in_delta 2 * (1 - Asobi::Ease.half(:bounce) / 2), sway["delay"], 1e-12
    wave = scene.(rect(4, 20).repeat(4).in_row.sway(by: 10, ease: :linear).one_by_one)
    assert_equal [1.5, nil, 0.5, 1.0], words_in(wave).map { _1["delay"] }, "one by one: each picture's delay too"
    {
      circle(5).spin(ease: :linear) => circle(5).spin, circle(5).orbit(radius: 9, ease: "LINEAR") => circle(5).orbit(radius: 9),
      square.sway(ease: :smooth) => square.sway, circle(5).pulse(to: 2, ease: nil) => circle(5).pulse(to: 2),
      circle(5).shift_color(:navy, :gold, ease: :smooth) => circle(5).shift_color(:navy, :gold)
    }.each do |written, plain|
      assert_equal Asobi::Reel.of(plain, renderer: :canvas), Asobi::Reel.of(written, renderer: :canvas), written.plan.params
    end
  end

  # shift_color's colours from the third on are more, numbers in the
  # colour table (only with three colours or more).
  def test_more_holds_the_third_colour_on
    shift = clock_word("shift_color", 3, in_fill(circle(2), CLOCK::SHIFT), from: "magenta", to: "cyan", more: %w[gold #00808080],
                                                                           ease: :linear)
    r = clock_reel(shift)
    assert_equal %w[is every ease from to more], r["scene"][1].keys
    assert_equal [[255, 0, 255, 1], [0, 255, 255, 1], [255, 215, 0, 1], [0, 128, 128, 0.502]],
                 [r["scene"][1]["from"], r["scene"][1]["to"], *r["scene"][1]["more"]].map { r["colors"][_1] }
    three = Asobi::Reel.of(circle(30).shift_color(:magenta, :cyan, :gold, beats: 3), renderer: :canvas)
    assert_equal({ "is" => "shift_color", "every" => { "beats" => 3 }, "from" => 0, "to" => 1, "more" => [2] }, three["scene"][1])
    assert_equal [[255, 0, 255, 1], [0, 255, 255, 1], [255, 215, 0, 1]], [0, 1, 2].map { three["colors"][_1] }
    two = Asobi::Reel.of(circle(30).shift_color(:magenta, :cyan, beats: 3), renderer: :canvas)
    assert_equal %w[is every from to], two["scene"][1].keys, "two colours: as before"
  end

  # A pulse writes height only when it differs from to (across); one that
  # grows from a point is moved there, pulsed and moved back (one by one,
  # each picture to its own point), the reel as before otherwise.
  def test_a_pulse_writes_its_height_and_is_moved_to_its_point
    tall = clock_reel(clock_word("pulse", 1, circle(2), to: 1.0, height: 4.0))
    assert_equal({ "is" => "pulse", "every" => 1, "to" => 1, "height" => 4 }, tall["scene"][1])
    scene = ->(motion) { Asobi::Reel.of(motion, renderer: :canvas)["scene"] }
    assert_equal ["move", 0, 20, ["word", { "is" => "pulse", "every" => 1, "to" => 1, "height" => 4 },
                                  ["move", 0, -20, ["draw", 0, 0]], [-3, -160, 6, 160]]],
                 scene.(rect(6, 40).pulse(height: 4, from: :bottom))
    bars = scene.(rect(4, 20).repeat(3).in_row(gap: 2).pulse(height: 3, from: :bottom).one_by_one)
    assert_equal [[-6, 10], [0, 10], [6, 10]], bars[1].map { _1[1, 2] }, "one by one: each picture's own foot"
    assert(bars[1].all? { _1[3][2] == ["move", 0, -10, ["draw", 0, 0]] })
    {
      circle(5).pulse(to: 2, height: 2) => circle(5).pulse(to: 2),
      circle(5).pulse(width: 2, height: 2, from: [0, 0]) => circle(5).pulse(to: 2),
      circle(5).pulse(to: 2, from: :center) => circle(5).pulse(to: 2)
    }.each do |written, plain|
      assert_equal Asobi::Reel.of(plain, renderer: :canvas), Asobi::Reel.of(written, renderer: :canvas), written.plan.params
    end
  end

  # The fields of every word node under +node+, in order.
  def words_in(node, found = [])
    return found unless node.is_a?(Array)

    found << node[1] if node[0] == "word"
    node.each { words_in(_1, found) }
    found
  end

  def test_a_react_writes_its_fields_in_order_and_a_band_says_how_many_bands
    pulse = clock_word("pulse", 1, circle(2), to: 2)
    r = clock_reel(group_of(CLOCK::React.new(turn: "key", fields: { sound: "kick", key: "a", turn: "key" }, child: pulse),
                            CLOCK::React.new(turn: "value", fields: { "band" => 7, "from" => "music", "turn" => "value" }, child: pulse),
                            CLOCK::React.new(turn: "beat", fields: { turn: "beat", from: :mic, note: 60 }, child: pulse)))
    key, band, beat = r["scene"][1]
    assert_equal ["react", { "turn" => "key", "key" => "a", "sound" => "kick" }], key.first(2)
    assert_equal ["react", { "turn" => "value", "from" => "music", "band" => 7 }], band.first(2)
    assert_equal ["react", { "turn" => "beat", "from" => "mic", "note" => 60 }], beat.first(2)
    assert_equal({ "bands" => 8 }, r["values"])
    assert_equal r.keys.index("scene") + 1, r.keys.index("values")
    declared = CLOCK::React.new(turn: "value", fields: { turn: "value", from: "mic", band: 2, bands: 16 }, child: pulse)
    assert_equal({ "bands" => 16 }, clock_reel(declared)["values"])
    refute clock_reel(pulse).key?("values"), "no band, no values"
    too_many = CLOCK::React.new(turn: "value", fields: { turn: "value", from: "mic", band: 64 }, child: pulse)
    assert_raises(ArgumentError) { clock_reel(too_many) }
  end

  # --- stage 3: sliders, switches and values of keys and beats (DESIGN.md
  # section 16, "Canvas リール v1" and "上限") -------------------------------------

  # The rehearsal sketch (DESIGN.md section 16, "確かめ方" of ③).
  REHEARSAL = <<~RUBY
    size = by(:slider, :size)
    show [
      star(radius: 40).colored(:white).spin(every: 4).when_pressed("1", toggle: true),
      circle(20).colored(:hotpink).pulse(to: 3).by(size),
      circle(10).colored(:gold).pulse(to: 2).by(on_beat),
      star(radius: 30).colored(:cyan).fade(from: 0, to: 1).by(when_pressed("2", toggle: true)),
      square(20).colored(:white).spin.when_clicked(toggle: true)
    ].to_art, on: :black
  RUBY

  # The rehearsal's reel, as the live view makes it.
  def rehearsal = Asobi::Sketch.run(REHEARSAL, name: "rehearsal.rb")

  # The fields of each react in +node+ (a scene, a frame, a shared part),
  # depth first.
  def reacts_in(node, out = [])
    return out unless node.is_a?(Array)

    out << node[1] if node[0] == "react"
    node.each { reacts_in(_1, out) }
    out
  end

  # Parts on +count+ sliders, or switched with +count+ keys ("a", "b" ...;
  # +value+ of them by the value of the key's switch, the others by the
  # key itself).
  def on_sliders(count) = Array.new(count) { |i| circle(2).pulse(to: 2).by(Asobi.by(:slider, "s#{i}")).move(right: 5 * i) }.to_art

  def on_keys(count, value: 0)
    Array.new(count) do |i|
      key = (i + 10).to_s(36)
      dot = circle(2).move(right: 5 * i)
      i < value ? dot.pulse(to: 2).by(Asobi.when_pressed(key, toggle: true)) : dot.spin(every: 2).when_pressed(key, toggle: true)
    end.to_art
  end

  # Each react writes only the fields it has, in the order check.js copies
  # them (turn key from slider beat what band toggle sound note), and the
  # reel declares the sliders and the keys of the switches its reacts use,
  # after the scene: the rehearsal sketch's as DESIGN.md writes them.
  def test_stage_3_reacts_write_their_fields_in_order_and_the_reel_declares_what_they_use
    r = rehearsal
    assert_nil r["error"]
    assert_equal [{ "turn" => "key", "key" => "1", "toggle" => true }, { "turn" => "value", "slider" => "size" },
                  { "turn" => "value", "beat" => "mic" }, { "turn" => "value", "key" => "2", "toggle" => true },
                  { "turn" => "click", "toggle" => true }], reacts_in(r["scene"])
    assert_equal({ "sliders" => ["size"], "toggles" => %w[1 2] }, r["values"])
    assert_equal r.keys.index("scene") + 1, r.keys.index("values")
    { star.spin.when_pressed("ArrowUp", toggle: true).sounding(:e4) => %w[turn key toggle note],
      star.spin.when_clicked(toggle: true).sounding(:pop) => %w[turn toggle sound],
      star.pulse.by(Asobi.on_beat(:music)) => %w[turn beat], star.pulse.by(Asobi.when_pressed("a")) => %w[turn key],
      star.pulse.by(Asobi.by(:slider, "大きさ")) => %w[turn slider], star.pulse.by(:mic, :low) => %w[turn from what],
      star.spin.pulse.when_pressed("1", toggle: true) => %w[turn key toggle],
      star.spin.pulse.when_hovered.sounding(:c4) => %w[turn once note] }.each do |picture, keys|
      fields = reacts_in(reel(picture)["scene"])
      assert_equal [keys], fields.map(&:keys), picture.inspect
      assert_equal true, fields[0]["toggle"] if keys.include?("toggle")
    end
    assert_equal({ "toggles" => ["ArrowUp"] }, reel(star.spin.when_pressed("ArrowUp", toggle: true))["values"])
    %i[when_clicked while_hovered when_hovered on_beat].each { refute reel(star.spin.public_send(_1))["values"], "#{_1}: nothing to declare" }
    refute reel(star.spin.when_clicked(toggle: true))["values"], "a click's switch has no key"
    refute reel(star.pulse.by(Asobi.when_pressed("a")))["values"], "a key's value that is no switch"
    refute reel(star.pulse.by(Asobi.on_beat))["values"]
  ensure
    Asobi::Sketch.forget
  end

  # values.sliders in the order the sliders were made (Values.in_order),
  # values.toggles in the order the picture first has them; each once,
  # wherever it is (a shared part, a frames part's child, the motion and
  # the value of one key), and none that no react uses.
  def test_the_reel_declares_sliders_as_they_were_made_and_keys_as_the_picture_has_them
    r = Asobi::Sketch.run(<<~RUBY, name: "order.rb")
      b = by(:slider, :b)
      unused = by(:slider, :unused)
      a = by(:slider, :a)
      show [circle.pulse.by(a), circle.pulse.by(b), circle.pulse.by(a),
            circle.spin.when_pressed("2", toggle: true), circle.pulse.by(when_pressed("1", toggle: true)),
            circle.spin.when_pressed("2", toggle: true), circle.pulse.by(when_pressed("1")), circle.spin.when_pressed("4"),
            circle.spin.when_clicked(toggle: true), circle.pulse.by(when_pressed("3", toggle: true)).orbit(radius: 5, every: 2).trail(2),
            [circle.pulse.by(when_pressed("5", toggle: true))].to_art.animate(1) { |p, t| p.move(right: 10 * t) }].to_art.in_row
    RUBY
    assert_nil r["error"]
    assert_equal({ "sliders" => %w[b a], "toggles" => %w[2 1 3 5] }, r["values"])
    assert_equal [{ "turn" => "value", "key" => "3", "toggle" => true }], reacts_in(r["shared"]), "a trail's shared part"
    assert_equal 60, reacts_in(whole_frames(r)).size, "one in each frame"
  ensure
    Asobi::Sketch.forget
  end

  # 16 sliders, and 16 keys of switches (a key in both forms counts once),
  # make a reel; the 17th is a teaching error when the reel is made
  # (DESIGN.md section 16, "上限"), in English and in Japanese, also in a
  # sketch.
  def test_sixteen_sliders_and_sixteen_keys_make_a_reel_and_seventeen_teach
    assert_equal Array.new(16) { "s#{_1}" }, reel(on_sliders(16))["values"]["sliders"]
    assert_equal 16, reel(on_keys(16, value: 8))["values"]["toggles"].size
    both = [on_keys(16), on_keys(16, value: 16).move(down: 10)].to_art
    assert_equal 16, reel(both)["values"]["toggles"].size, "the motion and the value of one key: one switch"
    error = assert_raises(ArgumentError) { reel(on_sliders(17)) }
    assert_includes error.message, "This picture has 17 sliders, more than the 16 asobi can show"
    error = assert_raises(ArgumentError) { reel(on_keys(17, value: 8)) }
    assert_includes error.message, "This picture switches with 17 keys and pads (toggle: true), more than the 16 asobi can keep"
    assert_raises(ArgumentError) { Asobi::Reel.preview(on_sliders(17).one_by_one, renderer: :canvas) }
    in_language(:ja) do
      assert_includes assert_raises(ArgumentError) { reel(on_sliders(17)) }.message, "この絵のつまみは 17 個で、出せる 16 個を超えています"
      assert_includes assert_raises(ArgumentError) { reel(on_keys(17)) }.message, "この絵で toggle: true に使うキーとパッドは 17 個で、16 個を超えています"
    end
    code = "show Array.new(17) { |i| circle(2).pulse.by(by(:slider, \"s\#{i}\")).move(right: 5 * i) }.to_art\n"
    assert_includes Asobi::Sketch.run(code, name: "many.rb")["error"], "This picture has 17 sliders"
  ensure
    Asobi::Sketch.forget
  end

  # --- 0.4.1: OSC (DESIGN.md section 17: 値と反応の形, リールと check.js) ----

  # The OSC sketch of the design: a value, a value with in:, on_osc as a
  # value, and on_osc after a motion (with a sound), on the page clock too.
  OSC_SKETCH = <<~RUBY
    bass = by(:osc, "/bass")
    show [
      circle(20).colored(:hotpink).pulse(to: 3).by(bass),
      circle(10).colored(:gold).pulse(to: 2).by(:osc, "/note", in: 0..127),
      star(radius: 30).colored(:cyan).fade(from: 1, to: 0.2).by(on_osc("/kick")),
      ring(radius: 40).colored(:white).flash.on_osc("/kick").sounding(:kick),
      square(20).colored(:white).spin.pulse(to: 2).on_osc("/hat"),
      circle(5).pulse.by(:osc, "/fader", in: 1.0..0.25)
    ].to_art, on: :black, glitch: on_osc("/glitch"), crt: bass
  RUBY

  # Each react writes only the fields it has, in REACT_FIELDS' order (turn
  # osc lo hi hit sound note), and the reel declares the addresses its
  # reacts and its effects use, in the order the picture first has them,
  # then the effects' (values.osc, after bands).
  def test_osc_reacts_write_their_fields_in_order_and_the_reel_declares_the_addresses
    r = Asobi::Sketch.run(OSC_SKETCH, name: "osc.rb")
    assert_nil r["error"]
    assert_equal [{ "turn" => "value", "osc" => "/bass" }, { "turn" => "value", "osc" => "/note", "lo" => 0, "hi" => 127 },
                  { "turn" => "value", "osc" => "/kick", "hit" => true }, { "turn" => "osc", "osc" => "/kick", "sound" => "kick" },
                  { "turn" => "osc", "osc" => "/hat" }, { "turn" => "value", "osc" => "/fader", "lo" => 1.0, "hi" => 0.25 }],
                 reacts_in(r["scene"])
    assert_equal({ "osc" => %w[/bass /note /kick /hat /fader /glitch] }, r["values"])
    assert_equal({ "glitch" => { "turn" => "value", "osc" => "/glitch", "hit" => true }, "crt" => { "turn" => "value", "osc" => "/bass" } },
                 r["screen"])
    assert_equal r.keys.index("scene") + 1, r.keys.index("values")
    json = json(r)
    assert_includes json, '{"turn":"value","osc":"/note","lo":0,"hi":127}', "an Integer stays one: no .0"
    assert_includes json, '{"turn":"value","osc":"/fader","lo":1.0,"hi":0.25}', "a Float as it was written, not rounded"
    assert_includes json, '"values":{"osc":["/bass","/note","/kick","/hat","/fader","/glitch"]}'
    { star.pulse.by(Asobi.by(:osc, "/a")) => %w[turn osc], star.pulse.by(Asobi.by(:osc, "/a", in: 5..1)) => %w[turn osc lo hi],
      star.pulse.by(Asobi.on_osc("/a")) => %w[turn osc hit], star.flash.on_osc("/a") => %w[turn osc],
      star.flash.on_osc("/a").sounding(:c4) => %w[turn osc note], star.spin.flash.on_osc("/a").sounding(:pop) => %w[turn osc sound] }
      .each do |picture, keys|
        fields = reacts_in(reel(picture)["scene"])
        assert_equal [keys], fields.map(&:keys), picture.inspect
        assert_equal({ "osc" => ["/a"] }, reel(picture)["values"], picture.inspect)
      end
    assert_equal 1e-4, reacts_in(reel(star.pulse.by(Asobi.by(:osc, "/a", in: 0.0001..0.0002)))["scene"]).first["lo"],
                 "not Canvas.num: no rounding to 3 places"
  ensure
    Asobi::Sketch.forget
  end

  # values.osc keeps each address once, wherever the picture has it (a
  # shared part, a frames part's frames, a trail), in the order the
  # picture first has it, and a picture with no OSC writes none.
  def test_the_reel_declares_each_address_once_where_the_picture_first_has_it
    r = Asobi::Sketch.run(<<~RUBY, name: "order.rb")
      unused = by(:osc, "/unused")
      show [circle.pulse.by(:osc, "/b"), circle.flash.on_osc("/a"), circle.pulse.by(on_osc("/b")),
            circle.pulse.by(:osc, "/c", in: 0..1).orbit(radius: 5, every: 2).trail(2),
            [circle.flash.on_osc("/d")].to_art.animate(1) { |p, t| p.move(right: 10 * t) },
            circle.pulse.by(by(:osc, "/a", in: 9..0))].to_art.in_row
    RUBY
    assert_nil r["error"]
    assert_equal({ "osc" => %w[/b /a /c /d] }, r["values"])
    assert_equal [{ "turn" => "value", "osc" => "/c", "lo" => 0, "hi" => 1 }], reacts_in(r["shared"]), "a trail's shared part"
    assert_equal [{ "turn" => "osc", "osc" => "/d" }] * 60, reacts_in(whole_frames(r)), "in each frame"
    mixed = reel([star.pulse.by(Asobi.by(:slider, :size)), star.spin.when_pressed("1", toggle: true), star.flash.on_osc("/k"),
                  Asobi.by(:music, bands: 4).first.then { star.pulse.by(_1) }].to_art)
    assert_equal({ "sliders" => ["size"], "toggles" => ["1"], "bands" => 4, "osc" => ["/k"] }, mixed["values"])
    assert_equal %w[sliders toggles bands osc], mixed["values"].keys
    refute reel(star.spin.on_beat)["values"], "no OSC, no values"
    refute_includes json(reel(star.pulse.by(:mic, :low))), "osc"
  ensure
    Asobi::Sketch.forget
  end

  # 16 addresses (the reacts' and the effects' together, an address in
  # several forms once) make a reel; the 17th is :too_many_osc, in English
  # and Japanese, also in a sketch and a preview.
  def test_sixteen_osc_addresses_make_a_reel_and_seventeen_teach
    on_osc = ->(count, from = 0) { Array.new(count) { |i| circle(2).pulse(to: 2).by(Asobi.by(:osc, "/a#{from + i}")).move(right: 5 * i) }.to_art }
    assert_equal Array.new(16) { "/a#{_1}" }, reel(on_osc.(16))["values"]["osc"]
    both = [on_osc.(8), Array.new(8) { |i| circle(2).flash.on_osc("/a#{i}") }.to_art, on_osc.(8, 8),
            circle.pulse.by(Asobi.on_osc("/a15"))].to_art
    assert_equal 16, reel(both)["values"]["osc"].size, "a value, on_osc and its value of one address: one address"
    error = assert_raises(ArgumentError) { reel(on_osc.(17)) }
    assert_equal Asobi::Messages.text(:too_many_osc, count: 17), error.message
    assert_includes error.message, "This picture listens to 17 OSC addresses, more than the 16 asobi can follow"
    assert_raises(ArgumentError) { reel([on_osc.(16), circle.flash.on_osc("/z")].to_art) }
    assert_raises(ArgumentError) { Asobi::Reel.preview(on_osc.(17).one_by_one, renderer: :canvas) }
    in_language(:ja) do
      assert_includes assert_raises(ArgumentError) { reel(on_osc.(17)) }.message, "この絵が聞く OSC のアドレスは 17 個で、16 個を超えています"
    end
    code = "show Array.new(17) { |i| circle(2).flash.on_osc(\"/k\#{i}\").move(right: 5 * i) }.to_art\n"
    assert_includes Asobi::Sketch.run(code, name: "many.rb")["error"], "This picture listens to 17 OSC addresses"
  ensure
    Asobi::Sketch.forget
  end

  # Every stage-3 reel Ruby makes passes the browser's check as it is
  # (lib/asobi/web/check.js, in Node): its copy is the same reel, the keys
  # in the same order. The rehearsal sketch, its parts in shared parts, in
  # frames and under a trail, the first look of a motion with frames, 16
  # sliders and 16 keys. Skipped without node.
  def test_stage_3_reels_ruby_makes_pass_the_check_as_they_are
    node_path = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { File.join(_1, "node") }.find { File.executable?(_1) }
    skip "node is not installed" unless node_path
    size = Asobi.by(:slider, :size)
    key = ->(k) { Asobi.when_pressed(k, toggle: true) }
    framed = [circle(3).repeat(4).in_row.bounce(every: 1).one_by_one.by(size),
              [star.spin.when_pressed("1", toggle: true)].to_art.animate(1) { |p, t| p.move(right: 10 * t) },
              circle(3).orbit(radius: 10, every: 2).trail(3).when_pressed("2", toggle: true)].to_art.in_row(gap: 10)
    trailed = circle(4).pulse.by(key["3"]).orbit(radius: 5, every: 2).trail(2)
    reels = {
      "rehearsal" => rehearsal,
      "framed" => reel(framed),
      "framed-preview" => Asobi::Reel.preview(framed, renderer: :canvas),
      "shared" => reel([trailed, star.spin.pulse.when_pressed("3", toggle: true).sounding(:e4),
                        circle.pulse.by(Asobi.on_beat(:music)), circle.pulse.by(Asobi.when_pressed("ArrowUp")),
                        circle.spin.when_clicked(toggle: true).sounding(:pop)].to_art.in_row),
      "sixteen" => reel([on_sliders(16), on_keys(16, value: 8).move(down: 10)].to_art)
    }
    assert_equal true, reels["framed-preview"]["pending"], "the first look: the first frame of each frames part"
    Dir.mktmpdir("asobi-stage-3") do |dir|
      reels.each { |name, r| File.write(File.join(dir, "#{name}.json"), Asobi::Reel.json(r)) }
      script = <<~JS
        const fs = require("fs"), path = require("path"), Check = require(process.argv[1]), out = {};
        for (const file of fs.readdirSync(process.argv[2]).sort()) {
          const value = JSON.parse(fs.readFileSync(path.join(process.argv[2], file), "utf8"));
          try { out[file] = JSON.stringify(Check.reel(value)) === JSON.stringify(value) ? "same" : "changed"; }
          catch (e) { out[file] = e.name + ": " + e.message; }
        }
        process.stdout.write(JSON.stringify(out));
      JS
      out, err, status = capture3_utf8(node_path, "-e", script, File.expand_path("../lib/asobi/web/check.js", __dir__), dir)
      assert status.success?, err
      assert_equal reels.keys.to_h { ["#{_1}.json", "same"] }, JSON.parse(out)
    end
    assert_equal({ "sliders" => ["size"], "toggles" => %w[1 2] }, reels["framed"]["values"])
    assert_equal reels["framed"]["values"], reels["framed-preview"]["values"]
    assert_equal({ "toggles" => ["3"] }, reels["shared"]["values"])
  ensure
    Asobi::Sketch.forget
  end

  def test_a_later_is_its_child_some_seconds_ago
    pulse = clock_word("pulse", 1, circle(2), to: 2)
    r = clock_reel(group_of(CLOCK::Later.new(seconds: 0.25, child: pulse), CLOCK::Later.new(seconds: 0, child: pulse)))
    word = r["scene"][1][1]
    assert_equal [["later", 0.25, word], word], r["scene"][1], "a later of 0 seconds is its child"
    assert_equal "word", word[0]
  end

  def test_a_frames_part_has_60_frames_a_second_at_most_3_600_and_61_for_a_value
    sizes = ->(every, **o) { frame_counts(clock_reel(clock_frames(every, **o) { |i, _n| circle(1 + (i % 3)) })) }
    assert_equal [60], sizes.(1)
    assert_equal [28], sizes.(0.46875)
    assert_equal [1], sizes.(0.001)
    assert_equal [61], sizes.(2, value: true)
    assert_equal [3600], sizes.(100)
    r = clock_reel(clock_frames(0.05, delay: 0.5) { |i, n| circle(1 + i).move(right: n) })
    assert_equal ["frames", 0, 0.05, 0.5, [-10, -10, 20, 20]], r["scene"]
    assert_equal [%w[tracks colors], %w[shared frames scene]], [r.keys[5, 2], r.keys[11, 3]]
    r = whole(r)
    assert_equal [[["move", 3, 0, ["draw", 0, 0]]], [["move", 3, 0, ["draw", 1, 0]]], [["move", 3, 0, ["draw", 2, 0]]]], r["frames"][0]
    assert_equal [["circle", 1], ["circle", 2], ["circle", 3]], r["shapes"]
  end

  def test_frames_parts_with_one_key_share_one_table_each_with_its_own_delay_and_child
    key = Object.new
    lift = ->(i, _n) { group_of(a_hole).move(up: i) }
    a = clock_frames(4 / 60.0, key:, child: circle(2), &lift)
    b = clock_frames(4 / 60.0, key:, delay: 0.5, child: square(4), &lift)
    c = clock_frames(4 / 60.0, key:, delay: 1, child: circle(2), &lift)
    r = clock_reel(group_of(a, b, in_fill(c, "gold")))
    first, second, third = r["scene"][1]
    assert_equal [0, 0, 1, 2], [first[1], second[1], third[1], r["frames"].size], "in a look of its own: a part of its own"
    assert_equal [0, 0.5, 1], [first[3], second[3], third[3]]
    assert_equal [["circle", 2], ["rect", -2, -2, 4, 4]], [first[5], second[5]].map { r["shapes"][_1[1]] }
    assert_equal [[255, 215, 0, 1]], fills(r, [third[5]]), "the child in the look its holes are in"
    frames = whole_frames(r)
    assert_equal [[["hole"]], [["move", 0, -1, ["hole"]]], [["move", 0, -2, ["hole"]]], [["move", 0, -3, ["hole"]]]], frames[0]
    assert_equal frames[0], frames[1]
  end

  # Clock.of keeps no frame it makes after it answered: the build asks for
  # each once, and keeps it for the other parts of the same table.
  def test_each_frame_is_asked_for_once
    key = Object.new
    asked = Hash.new(0)
    lift = lambda do |i, n|
      asked[[i, n]] += 1
      group_of(a_hole).move(up: i)
    end
    a = clock_frames(4 / 60.0, key:, child: circle(2), &lift)
    b = clock_frames(4 / 60.0, key:, child: square(4), &lift)
    r = clock_reel(group_of(a, in_fill(b, "gold"), clock_frames(4 / 60.0, key:, &lift)))
    assert_equal 3, r["frames"].size, "the table in two looks, and once with holes that draw nothing"
    assert_equal({ [0, 4] => 1, [1, 4] => 1, [2, 4] => 1, [3, 4] => 1 }, asked)
  end

  # Copies of a moving group (bars.scale(2.4) of bars: only a move, turn or
  # size, and a look around each copy) are its one frames part, each under
  # its own transform: the reel holds the frames once, number for number
  # the frames of the group alone (DESIGN.md section 16, 型紙とまとめ).
  def test_copies_of_a_moving_group_draw_its_one_frames_part
    bars = rect(1, 2).repeat(6).change_each do |bar, _, i|
      bar.animate(1) { |b, t| b.move(right: 3 * i).scale(height: 1 + ((i + 1) * t)) }
    end
    picture = bars.scale(2.4).opacity(0.25) + bars.scale(-0.7).opacity(0.3) + bars
    alone = reel(bars)
    copies = reel(picture)
    assert_order(copies)
    assert_equal [[60], [60]], [alone, copies].map { frame_counts(_1) }
    assert_equal json(alone.slice("tracks", "frames")), json(copies.slice("tracks", "frames")), "the frames of the group alone"
    assert_equal frame_pictures(alone, book = {}), frame_pictures(copies, book)
    assert_equal [0, 0, 0], frames_nodes(copies).map { _1[1] }
    scene = json(copies["scene"])
    assert_includes scene, '["look",{"alpha":0.25},["place",[2.4,0,0,2.4,0,0],["frames",0,'
    assert_includes scene, '["look",{"alpha":0.3},["place",[-0.7,0,0,-0.7,0,0],["frames",0,'
    assert_equal frame_pictures(copies, book).map { [_1.first] }, frame_pictures(Asobi::Reel.preview(picture, renderer: :canvas), book)
    assert_equal [60, 60], frame_counts(reel(bars + bars.colored(:red).scale(2))), "in another colour: its own"
  end

  # A turned copy draws the frames of what it copies too, and the reel's
  # view and a glow's region around it stay as they were with a frames
  # part of its own (the box of each part turned, D11).
  def test_a_turned_copy_keeps_its_view_and_region
    group = lambda do
      rect(1, 2).repeat(6).change_each do |bar, _, i|
        bar.animate(1) { |b, t| b.move(right: 3 * i).scale(height: 1 + ((i + 1) * t)) }
      end
    end
    bars = group.call
    copies = reel(bars + bars.rotate(45).scale(3).glowing(2))
    apart = reel(bars + group.call.rotate(45).scale(3).glowing(2))
    assert_order(copies)
    assert_equal [[60], [60, 60]], [copies, apart].map { frame_counts(_1) }
    assert_equal [0, 0], frames_nodes(copies).map { _1[1] }, "one frames part, drawn twice"
    assert_equal apart["view"], copies["view"]
    region = /"region":\[[^\]]*\]/
    assert_equal json(apart["scene"])[region], json(copies["scene"])[region]
  end

  def test_a_frames_node_has_a_child_exactly_when_its_frames_have_holes
    plain = clock_frames(2 / 60.0, child: circle(2)) { |i, _n| circle(5 + i) }
    hollow = clock_frames(2 / 60.0) { |i, _n| group_of(a_hole, circle(5 + i)) }
    nothing = clock_frames(2 / 60.0, child: Asobi::Many.new([])) { |i, _n| group_of(a_hole, circle(5 + i)) }
    some = clock_frames(2 / 60.0, child: square(4)) { |i, _n| i.zero? ? circle(5) : a_hole }
    r = clock_reel(group_of(plain, hollow, nothing, some))
    assert_equal [5, 5, 5, 6], r["scene"][1].map(&:size)
    assert_equal [0, 1, 2, 3], r["scene"][1].map { _1[1] }
    r = whole(r)
    radii = r["frames"].first(3).map { |part| part.map { |list| list.map { r["shapes"][_1[1]] } } }
    assert_equal [[[["circle", 5]], [["circle", 6]]]] * 3, radii, "a child that draws nothing: holes that draw nothing"
    assert_equal [[["draw", r["shapes"].index(["circle", 5]), 0]], [["hole"]]], r["frames"][3]
    assert_equal ["rect", -2, -2, 4, 4], r["shapes"][r["scene"][1][3][5][1]]
  end

  def test_a_hole_draws_the_child_in_the_look_it_is_in
    crimson = clock_frames(2 / 60.0, child: circle(2)) { |_i, _n| in_fill(a_hole, "crimson") }
    r = clock_reel(crimson)
    assert_equal [[220, 20, 60, 1]], fills(r, [r["scene"][5]])
    assert_equal [[["hole"]], [["hole"]]], whole_frames(r)[0]
    # holes in different looks cannot share one child: each frames node
    # gets frames of its own, the child drawn in them
    two = clock_frames(2 / 60.0, child: circle(2)) { |i, _n| in_fill(a_hole, i.zero? ? "crimson" : "gold") }
    r = whole(clock_reel(group_of(two, two.with(child: square(4)))))
    assert_equal [["frames", 0, 2 / 60.0, 0, [-10, -10, 20, 20]], ["frames", 1, 2 / 60.0, 0, [-10, -10, 20, 20]]], r["scene"][1]
    assert_equal [[[220, 20, 60, 1]], [[255, 215, 0, 1]]], r["frames"][0].map { fills(r, _1) }
    assert_equal r["frames"][0].map { fills(r, _1) }, r["frames"][1].map { fills(r, _1) }
    assert_equal [["circle", 2], ["rect", -2, -2, 4, 4]], r["frames"].map { r["shapes"][_1[0][0][1]] }
    refute_includes json(r), "hole"
  end

  def test_frames_inside_frames_and_shared_parts_come_after_what_they_use
    inner = clock_frames(2 / 60.0) { |i, _n| circle(1 + i) }
    part = Asobi::Shared.new(group_of(circle(3), inner))
    outer = clock_frames(3 / 60.0, child: square(2)) do |i, _n|
      i.zero? ? group_of(inner, a_hole) : group_of(part, in_fill(group_of(a_hole, a_hole), "gold"))
    end
    trail = Asobi::Shared.new(clock_frames(2 / 60.0) { |i, _n| square(2 + i) })
    r = clock_reel(group_of(outer, part, in_fill(part, "teal"), CLOCK::Later.new(seconds: 0.1, child: trail), trail))
    assert_order(r)
    assert_equal 4, r["frames"].size
    assert_equal 3, r["shared"].size, "the part in two looks, and the trail"
    # a part made but not drawn is not written: the frames of a child that draws nothing
    unused = clock_frames(2 / 60.0, child: Asobi::Many.new([])) { |_i, _n| a_hole }
    assert_equal [[[], []]], whole_frames(clock_reel(unused))
  end

  # A frames node counts its biggest frame, each hole drawing the child
  # (DESIGN.md section 16, "数え方"); the child is one level below the
  # deepest hole.
  def test_frames_count_their_biggest_frame_with_the_child_at_each_hole
    holes = ->(child) { clock_frames(1 / 60.0, child:) { |_i, _n| Asobi::Many.new(Array.new(1000) { a_hole }) } }
    child = ->(nodes) { Asobi::Many.new(Array.new(nodes - 1) { circle(1) }) }
    assert clock_reel(holes.(child.(198))), "1 + 1,000 + 1,000 x 198 = 199,001 nodes"
    error = assert_raises(ArgumentError) { clock_reel(holes.(child.(199))) }
    assert_includes error.message, "more than 200,000 shapes and groups"

    deep = circle(1)
    498.times { deep = Asobi::Many.new([deep, circle(1)]).opacity(0.9) }
    assert_equal 997, check(reel(deep))[1]
    one_hole = ->(inside) { clock_frames(1 / 60.0, child: inside) { |_i, _n| a_hole } }
    assert clock_reel(one_hole.(deep)), "the frames node, the hole, the child 997 deep under it: 999"
    deeper = Asobi::Many.new([deep, circle(1)]).opacity(0.9)
    assert_includes assert_raises(ArgumentError) { clock_reel(one_hole.(deeper)) }.message, "more than 1,000 deep"

    long = text("x" * 10_000)
    assert clock_reel(clock_frames(1 / 60.0, child: long) { |_i, _n| Asobi::Many.new(Array.new(2_000) { a_hole }) })
    error = assert_raises(ArgumentError) do
      clock_reel(clock_frames(1 / 60.0, child: long) { |_i, _n| Asobi::Many.new(Array.new(2_001) { a_hole }) })
    end
    assert_includes error.message, "more than 20,000,000 path numbers"
  end

  def test_a_reel_too_long_is_made_again_at_half_the_frames_a_second
    motion = clock_frames(1) { |i, n| circle(1 + jumping(i * 60 / n)) }
    full = clock_reel(motion)
    half = with_limit(:MAX_CHARS, json(full).size - 1) do
      build = Asobi::Canvas::Build.new(motion, view: [-10, -10, 20, 20])
      build.step until build.done?
      assert_equal 30, build.rate
      build.reel
    end
    assert_equal [[30], 60], [frame_counts(half), half["fps"]], "fps: the rate frames parts are made from"
    radii = ->(r) { whole(r).then { |w| w["frames"][0].map { |(draw)| w["shapes"][draw[1]][1] } } }
    assert_equal radii.(full).each_slice(2).map(&:first), radii.(half)
    error = with_limit(:MAX_CHARS, 100) { assert_raises(ArgumentError) { clock_reel(motion) } }
    assert_includes error.message, "more than the 20,000,000 it can send"
  end

  # A number from 0 to 1 that says nothing of the next one: a track of
  # them is as long as it can be, whatever way it is written.
  def jumping(i) = (((i * i * 7919) + (i * 104_729)) % 997) / 997.0

  # Frames of one length (20 dots, the sizes jumping about), counted as the
  # block makes them.
  def counted_dots(every, calls)
    clock_frames(every) do |i, n|
      calls[0] += 1
      group_of(*Array.new(20) { |k| circle(1 + jumping((k * 60) + (i * 60 / n))).move(right: k) })
    end
  end

  # A reel too long is made again at the next rate as soon as its first
  # frames foresee it (ESTIMATE_AFTER): the frames it keeps and those 8,
  # not most of its frames twice. A reel too long by less than the margin
  # is made whole first, and its length, checked at the end, makes it
  # again (the last guard).
  def test_a_reel_foreseen_too_long_is_made_again_after_its_first_frames
    calls = [0]
    dots = counted_dots(1, calls)
    full = clock_reel(dots)
    calls = [0]
    dots = counted_dots(1, calls)
    half = with_limit(:MAX_CHARS, (json(full).size / 1.25).floor) { clock_reel(dots) }
    assert_equal [[30], 60], [frame_counts(half), half["fps"]]
    assert_equal 30 + Asobi::Canvas::ESTIMATE_AFTER, calls[0], "8 frames at 60 a second, then 30 at 30"
    assert_equal json(half), json(with_limit(:RATES, [30]) { clock_reel(dots) }), "the reel made at 30 at once"

    calls[0] = 0
    within = with_limit(:MAX_CHARS, json(full).size - 1) { clock_reel(dots) }
    assert_equal [30], frame_counts(within)
    assert_equal 60 + 30, calls[0], "too long by less than the margin: made whole, then again"
  end

  # Each picture's frames are foreseen from its own: a light picture with
  # many frames, made after a heavy one, does not count at the heavy
  # one's length. The reel fits, and stays at 60 a second.
  def test_a_pictures_frames_foresee_only_its_own
    calls = [0]
    light = clock_frames(8) { |i, n| circle(1).move(right: i.fdiv(n)) }
    two = group_of(counted_dots(1, calls), light)
    full = clock_reel(two)
    assert_equal [60, 480], frame_counts(full)
    heavy = clock_reel(counted_dots(1, calls))["tracks"].sum(&:size) / 60.0
    assert_operator heavy * (60 + 480), :>, json(full).size * 2, "the heavy frames' length, given to all of them"
    calls[0] = 0
    fits = with_limit(:MAX_CHARS, json(full).size) { clock_reel(two) }
    assert_equal [60, 480], frame_counts(fits)
    assert_equal 60, calls[0]
  end

  def test_a_table_of_more_than_7_200_frames_gives_every_part_the_same_share
    two = group_of(clock_frames(1) { |_i, _n| circle(1) }, clock_frames(1.5) { |_i, _n| circle(2) })
    assert_equal [60, 90], frame_counts(clock_reel(two))
    assert_equal [40, 60], with_limit(:MAX_ALL_FRAMES, 100) { frame_counts(clock_reel(two)) }
    three = group_of(*Array.new(3) { |k| clock_frames(1 + k) { |_i, _n| circle(1) } })
    error = with_limit(:MAX_ALL_FRAMES, 2) { assert_raises(ArgumentError) { clock_reel(three) } }
    assert_includes error.message, "This picture has 3 parts that each draw their own frames"
    in_language(:ja) do
      error = with_limit(:MAX_ALL_FRAMES, 2) { assert_raises(ArgumentError) { clock_reel(three) } }
      assert_includes error.message, "自分のコマを持つ部品（animate、change_each）が 3 個あり"
    end
  end

  # The share is worked out from every part the scene uses, the first one
  # made too, before any is made: none is made whole and then again.
  def test_the_share_counts_every_part_before_the_first_is_made
    calls = Hash.new(0)
    two = group_of(clock_frames(1) { |_i, _n| calls[:one] += 1; circle(1) },
                   clock_frames(1.5) { |_i, _n| calls[:two] += 1; circle(2) })
    assert_equal [40, 60], with_limit(:MAX_ALL_FRAMES, 100) { frame_counts(clock_reel(two)) }
    assert_equal({ one: 40, two: 60 }, calls)
  end

  # Frames parts made inside frames parts: the table is planned again,
  # every part smaller, when they push it past the limit.
  def test_frames_inside_frames_are_planned_again_when_they_are_too_many
    nested = clock_frames(5 / 60.0) { |i, _n| clock_frames(5 / 60.0) { |j, _m| circle(1 + i + j) } }
    assert_equal [5] * 6, frame_counts(clock_reel(nested))
    assert_equal [1, 1], with_limit(:MAX_ALL_FRAMES, 10) { frame_counts(clock_reel(nested)) }
    error = with_limit(:MAX_ALL_FRAMES, 10) { with_limit(:REPLANS, 0) { assert_raises(ArgumentError) { clock_reel(nested) } } }
    assert_includes error.message, "make more than 7,200 frames for the Canvas renderer"
    in_language(:ja) do
      error = with_limit(:MAX_ALL_FRAMES, 10) { with_limit(:REPLANS, 0) { assert_raises(ArgumentError) { clock_reel(nested) } } }
      assert_includes error.message, "動きの中の動きが多く"
    end
  end

  def test_a_preview_holds_the_first_frame_of_each_part_and_says_pending
    animate = [circle(4).animate(1) { |c, t| c.scale(1 + t) }, square(3).spin(every: 2)].to_art.in_row
    preview = Asobi::Reel.preview(animate, renderer: :canvas)
    full = reel(animate)
    assert_equal [true, "pending"], [preview["pending"], preview.keys.last]
    refute full.key?("pending")
    assert_equal [[60], [1]], [full, preview].map { frame_counts(_1) }
    assert_equal frame_pictures(full, book = {})[0][0], frame_pictures(preview, book)[0][0]
    assert_equal full["scene"], preview["scene"], "a row needs the real rooms: the preview takes them"
    assert_equal full["view"], preview["view"]
  end

  # A preview does not wait for the room of a frames part: it takes the
  # boxes of 8 of its frames, evenly over the loop (Clock.picks). The guess
  # is never bigger, and it is not the room: its boxes are kept for the
  # room, which then measures only the other frames, and its pictures for
  # the whole reel's frames. The preview's frames are the whole reel's
  # first frames, and the whole reel is the same as ever.
  def test_a_preview_guesses_the_rooms_of_its_frames_parts_from_a_few_frames
    assert_equal [0, 15, 30, 45, 60, 75, 90, 105], Asobi::Clock.picks(120)
    assert_equal [0, 1, 2, 3, 4], Asobi::Clock.picks(5)
    frames = 0
    slide = lambda do
      circle(2).animate(2) do |c, t|
        frames += 1
        c.move(right: 40 * t)
      end
    end
    moving = slide.call
    preview = Asobi::Reel.preview(moving, renderer: :canvas)
    assert_operator frames, :<, 12, "a few frames, not the 120 of the loop"
    refute moving.room_known?, "the guess is not the room"
    frames = 0
    full = reel(moving)
    assert moving.room_known?
    assert_equal 120 - 8, frames, "each frame once: the 8 pictures of the guess are there still"
    frames = 0
    assert_equal json(reel(slide.call)), json(full), "the whole reel is the one made without a preview"
    assert_equal 120, frames, "each frame once without a preview too"
    guessed = slide.call
    Asobi::Reel.preview(guessed, renderer: :canvas)
    frames = 0
    guessed.room
    assert_equal 120 - 8, frames, "the 8 frames the guess measured are not measured again"
    assert_equal frame_pictures(full, book = {}).map { [_1.first] }, frame_pictures(preview, book)
    guess, room = [preview, full].map { |r| frames_nodes(r).first[4] }
    assert_operator guess[2], :<, room[2], "8 frames do not reach the end of the slide"
    [guess, preview["view"]].zip([room, full["view"]]).each do |small, big|
      assert_operator small[0], :>=, big[0]
      assert_operator small[1], :>=, big[1]
      assert_operator small[0] + small[2], :<=, big[0] + big[2]
      assert_operator small[1] + small[3], :<=, big[1] + big[3]
    end
    assert_equal [-200, -100, 400, 200], Asobi::Reel.preview(slide.call, renderer: :canvas, paper: [400, 200])["view"]
  end

  # A gradient over moving parts spreads over their rooms, so a preview
  # needs the real rooms too (led_wall's 2,040 lights): each room takes
  # the boxes of the frames its guess measured and measures the others.
  def test_a_preview_that_needs_the_real_rooms_measures_each_frame_once
    frames = 0
    lights = lambda do |gradient|
      row = circle(2).repeat(3).in_row(gap: 4).change_each do |c, _, i|
        c.animate(2) do |d, t|
          frames += 1
          d.move(down: (10 * t) + i)
        end
      end
      gradient ? row.colored(from: :red, to: :blue) : row
    end
    counted = [true, false].map do |gradient|
      frames = 0
      Asobi::Reel.preview(lights.call(gradient), renderer: :canvas)
      frames
    end
    assert_equal 3 * (120 - 8), counted.first - counted.last, "the 120 frames of each light once, its guess's 8 among them"
  end

  # A room is measured from the very pictures that are its frames
  # (Clock::Film), so the block runs once a moment, not twice, and the reel
  # is the same as when the rooms were known before the build.
  def test_a_whole_reel_runs_the_block_once_a_moment
    frames = 0
    lights = lambda do
      circle(2).repeat(3).in_row(gap: 4).change_each do |c, _, i|
        c.animate(2) do |d, t|
          frames += 1
          d.move(down: (10 * t) + i).opacity(0.5 + (0.5 * t))
        end
      end
    end
    kept = json(reel(lights.call))
    assert_equal 3 * 120, frames, "the 120 frames of each light, once each"

    known = lights.call
    known.room
    assert known.plan.parts.all?(&:room_known?), "the lights' rooms are known before the build"
    frames = 0
    assert_equal kept, json(reel(known)), "nothing kept: the same reel"
    assert_equal 3 * 120, frames, "the rooms known, the frames run the block"
  end

  # The same for every way your block gets into a reel, and across a
  # preview and the whole reel after it: [for the reel alone, for a
  # preview, for the reel after that].
  def kinds_of_frames(run)
    counted = ->(picture, every = 2, &block) { picture.animate(every) { |p, t| run.call && block.(p, t) } }
    slide = ->(every = 2) { counted.(circle(3), every) { |c, t| c.move(right: 10 * t) } }
    turning = -> { square(3).spin(every: 3) }
    dots = -> { circle(3).repeat(3).in_row(gap: 2) }
    look = ->(c, t) { [c.items.first, c].to_art.move(right: 9 * t) }
    twice = ->(c, t) { c.colored(:red) + c.move(right: 9 * t).colored(:blue) }
    green = -> { square(3).colored(:green).spin(every: 3) }
    {
      "12 seconds" => [-> { slide.(12) }, [720, 8, 712]],
      "by a value" => [-> { slide.().by(:mouse_x) }, [61, 0, 61]],
      "a word, by a value" => [-> { slide.().opacity(0.5).by(:mouse_x) }, [61, nil, nil]],
      "clicked" => [-> { slide.().when_clicked }, [120, 0, 120]],
      "hovered" => [-> { slide.().spin(every: 2).while_hovered }, [120, 8, 112]],
      "words after it" => [-> { slide.().colored(:red).move(up: 5).glowing(2).spin(every: 4) }, [120, 8, 112]],
      "words that measure" => [-> { slide.().outlined(:red, width: 2).opacity(0.5) }, [120, 120, 0]],
      "a gradient over it" => [-> { slide.().colored(from: :red, to: :blue) }, [120, 120, 0]],
      "side by side" => [-> { slide.() + slide.() + circle(9) }, [240, 16, 224]],
      "copies" => [-> { slide.().then { |a| a + a.move(right: 9) + a.scale(2) } }, [120, 8, 112]],
      "a trail" => [-> { slide.().trail(3) }, [120, 8, 112]],
      "a moving picture" => [-> { counted.(turning.()) { |c, t| c.scale(1 + t) } }, [120, 8, 120]],
      "a moving picture, by a value" => [-> { counted.(turning.()) { |c, t| c.scale(1 + t) }.by(:mouse_x) }, [61, nil, nil]],
      "a moving picture, clicked" => [-> { counted.(turning.()) { |c, t| c.scale(1 + t) }.when_clicked }, [120, nil, nil]],
      "a moving picture twice" => [-> { counted.(turning.(), &twice) }, [120, 8, 120]],
      "a moving picture twice, by a value" => [-> { counted.(turning.(), &twice).by(:mouse_x) }, [61, 68, 61]],
      # (a hole cannot give up its picture's 0.5 for the fade: the block runs again with the picture itself)
      "a moving picture, faded by what a later frame shows" =>
        [-> { counted.(square(3).opacity(0.5).spin(every: 3)) { |c, t| t > 0.5 ? c.scale(2) : circle(1 + t) }.fade(from: 0.2) }, [240, 8, 240]],
      "a moving picture, painted over" =>
        [-> { (counted.(green.()) { |c, t| c.scale(1 + t) }.opacity(0.4) + circle(2)).colored(:gold, all: true) }, [120, nil, 120]],
      # (the first frame says that the block looks inside: the pictures of the whole loop then)
      "a moving picture, looked inside" => [-> { counted.(dots.().spin(every: 2), &look) }, [121, 121, 1]],
      "a moving picture, looked inside, another loop" => [-> { counted.(dots.().spin(every: 3), &look) }, [361, 361, 1]],
      # (the row measures its parts where it is written, before there is a build)
      "a row" => [-> { [slide.(), slide.(), slide.()].to_art.in_row }, [360 + 363, 360, 0]],
      "one by one" => [-> { counted.(dots.()) { |c, t| c.scale(1 + t) }.one_by_one }, [120, 120, 120]],
      "one by one, by a value" => [-> { counted.(dots.()) { |c, t| c.scale(1 + t) }.one_by_one.by(:mouse_x) }, [61, nil, nil]],
      # (one call says that the block measures its picture: each has frames of its own)
      "one by one, measured" => [-> { counted.(dots.()) { |c, t| c.move(up: t * c.width) }.one_by_one }, [361, 361, 361]],
      "one by one, measured, by a value" =>
        [-> { counted.(dots.()) { |c, t| c.move(up: t * c.width) }.one_by_one.by(:mouse_x) }, [1 + (3 * 61), nil, nil]]
    }
  end

  def test_the_block_runs_once_a_frame_in_every_kind_of_frames_part
    runs = 0
    kinds_of_frames(-> { runs += 1 }).each do |name, (make, (alone, first, after))|
      runs = 0
      expected = json(reel(make.call))
      assert_equal alone, runs, name
      picture = make.call
      runs = 0
      Asobi::Reel.preview(picture, renderer: :canvas)
      assert_equal first, runs, "#{name}: a preview" if first
      runs = 0
      assert_equal expected, json(reel(picture)), name
      assert_equal after, runs, "#{name}: after a preview" if after
    end
  end

  # However many frames one piece of the work makes, whether to stop is
  # asked in between: no block runs more than once a part before it is (and
  # once more to see whether it measures its picture). A picture that was
  # stopped is as good as new.
  def test_a_build_can_be_stopped_before_the_next_frame
    runs = 0
    kinds_of_frames(-> { runs += 1 }).each do |name, (make, _)|
      expected = json(reel(make.call))
      steps = Asobi::Reel.steps(make.call, renderer: :canvas)
      runs = asked = most = 0
      look = -> { most = [most, runs].max and runs = 0 }
      until steps.done?
        Asobi::Clock.unless_stopped(-> { (asked += 1) && look.call && false }) { steps.step(0) }
        look.call
      end
      assert_operator most, :<=, 4, name

      [1, (asked / 2) + 1, asked].uniq.each do |last|
        picture = make.call
        steps = Asobi::Reel.steps(picture, renderer: :canvas)
        count = 0
        assert_nil Asobi::Clock.unless_stopped(-> { (count += 1) == last }) { steps.step }, "#{name}: #{last}"
        assert_equal last, count, "#{name}: asked no more"
        assert_equal expected, json(reel(picture)), "#{name}: #{last}"
      end
    end
  end

  # A frame takes its kept picture by its moment (the very same Float, at
  # any frame rate), and lets it go with the ones before it. At the end of
  # the build they are all let go.
  def test_kept_pictures_are_taken_once_in_order
    made = []
    film = Asobi::Clock::Film.new(2.0, 120) { |t, _end| circle(1 + made.push(t).last) }
    keeping = Asobi::Clock::Keeping.new(1000)
    taken = lambda do |i, count|
      made.clear
      picture = Asobi::Clock.keeping(keeping) { film.call(i, count) }
      assert_equal circle(1 + (2.0 * i / count)), picture
      made.empty? ? :kept : :made
    end
    refute film.done?
    Asobi::Clock.keeping(keeping) { assert_equal circle(1 + (2.0 * 119 / 120)).box(Asobi::IDENTITY), film.box }
    assert_equal [120, true], [made.size, film.done?]
    assert_equal %i[kept made], [taken.(0, 120), taken.(0, 120)], "taken: let go"
    assert_equal :kept, taken.(2, 60), "30 frames a second: frame 2 is frame 4 of 120"
    assert_equal :made, taken.(1, 60), "before the last one taken: let go"
    assert_equal :made, taken.(7, 13), "a moment that is not one of its own"
    assert_equal %i[kept kept], [taken.(5, 120), taken.(58, 60)]
    keeping.finish
    assert_equal :made, taken.(119, 120), "the build is done"
  end

  # The seconds of a frame are the very ones every * i / count comes to, at
  # any frame rate: 7 / 20 of a loop is not 21 / 60 of it to the last bit.
  def test_a_frame_is_made_at_its_own_moment
    every = 0.7
    refute_equal every * 7 / 20, every * 21 / 60
    film = Asobi::Clock::Film.new(every, 60) { |t, _end| circle(1 + t) }
    Asobi::Clock.keeping(Asobi::Clock::Keeping.new(1000)) do
      film.box
      20.times { |i| assert_equal circle(1 + (every * i / 20)), film.call(i, 20), "frame #{i} of 20" }
    end
  end

  # A frame shown twice counts once: the room is known when every frame has
  # told its box, whichever comes when.
  def test_a_room_is_known_when_every_frame_has_told_its_box
    film = Asobi::Clock::Film.new(1.0, 4) { |t, _end| circle(1).move(right: 40 * t) }
    show = lambda do |k, times = 1|
      pictures, at = film.loose(k, 4)
      times.times { film.tell(at, pictures.first.box(Asobi::IDENTITY)) } if at
    end
    [2, 0, 2, 0].each(&show)
    show.(1, 2)
    refute film.done?, "frame 3 has not been made"
    show.(3)
    assert film.done?
    assert_equal Asobi::Box.new(-1.0, -1.0, 31.0, 1.0), film.box
  end

  # A build keeps so many pictures and no more; those it has no place for
  # are made again. A big picture counts for more than a small one.
  def test_a_build_keeps_only_so_many_pictures
    made = 0
    film = ->(&block) { Asobi::Clock::Film.new(1.0, 60) { |t, _end| (made += 1) && block.(t) } }
    runs = lambda do |left, &block|
      made = 0
      shown = film.(&block)
      Asobi::Clock.keeping(Asobi::Clock::Keeping.new(left)) do
        shown.box
        60.times { shown.call(_1, 60) }
      end
      made
    end
    dot = ->(t) { circle(1).move(right: t) }
    assert_equal [60, 60 + 20, 120], [runs.(60, &dot), runs.(40, &dot), runs.(0, &dot)]
    three = ->(t) { circle(1).repeat(3).in_row.move(right: t) }
    assert_equal [60, 60 + 45], [runs.(240, &three), runs.(60, &three)], "a group of 3 counts for 4"

    made = 0
    Asobi::Clock.keeping(Asobi::Clock::Keeping.new(60)) do
      Array.new(2) { film.(&dot) }.each do |one|
        one.box
        60.times { one.call(_1, 60) }
      end
    end
    assert_equal 120, made, "what a frame has taken makes place for the next film"
    made = 0
    shown = film.(&dot)
    Asobi::Clock.keeping(Asobi::Clock::Keeping.new(1000, staying: true)) do
      shown.box
      2.times { shown.call(0, 60) }
      assert_equal 60, made, "a preview keeps the first frame, the one it shows"
      shown.call(1, 60)
    end
    assert_equal 61, made, "and no other"

    weigh = Asobi::Clock::Keeping.method(:weight)
    assert_equal [1, 1, 4], [circle(1), circle(1).move(right: 3).colored(:red).glowing(2), circle(1).repeat(3)].map(&weigh)
    assert_operator weigh.(heart), :>, 1, "a path"
    sum = Array.new(20_000) { |i| circle(1).move(right: i) }.reduce(:+)
    assert_equal 39_999, weigh.(sum), "a group in a group for each +"
  end

  # A part whose frames a word has changed is measured through its own
  # frames, and those it changes tell their boxes on the way: also where
  # nothing can be kept, the block runs once for the room (a word around
  # the part needs it before the frames), and once more for the frames.
  def test_a_changed_part_is_measured_through_its_own_frames
    frames = 0
    make = -> { circle(3).animate(2) { |c, t| (frames += 1) && c.move(right: 10 * t) }.outlined(:red, width: 2).spin(every: 3) }
    expected = json(reel(make.call))
    assert_equal 120, frames
    frames = 0
    assert_equal expected, json(with_limit(:ALL, 0, Asobi::Clock::Keeping) { reel(make.call) })
    assert_equal 2 * 120, frames
  end

  # What is measured from the rooms of others (Clock::Late): only as many
  # frames are made as are needed to answer, and one at a time.
  def test_a_room_made_of_others_asks_for_no_more_frames_than_it_needs
    made = 0
    film = -> { Asobi::Clock::Film.new(1.0, 60) { |t, _end| (made += 1) && circle(1).move(right: 60 * t) } }
    together = -> { film.call.then { |one| Asobi::Clock::Late.new([nil, one]) { one.box } } }
    assert together.call.any?
    assert_equal 1, made, "one frame draws something"
    made = 0
    late = together.call
    59.times { |i| refute late.step, "frame #{i}" }
    assert_equal 59, made
    late.step until late.step
    assert_equal [60, Asobi::Box.new(-1.0, -1.0, 60.0, 1.0)], [made, late.box]

    nothing = film.call
    window = Asobi::Clock::Late.new([nothing], any: false) { nothing.box && nil }
    refute window.any?, "a window may leave nothing of what is there"
  end

  # Moving parts in windows where they never come draw nothing, and there
  # is nothing of them in the reel.
  def test_parts_that_never_come_into_their_windows_are_not_in_the_reel
    gone = Array.new(4) { |i| circle(3).animate(1) { |c, t| c.move(right: 5 * t) }.clipped_by(circle(2).move(right: 50 + i)) }
    made = reel(gone.to_art + circle(2))
    refute made.key?("frames")
    assert_equal ["draw", 0, 0], made["scene"]
  end

  # The same part in three colours: each in its own (0.4 drew them all in
  # the first one here).
  def test_one_part_in_several_colours
    grow = circle(3).animate(2) { |c, t| c.scale(1 + t) }
    turn = square(3).spin(every: 3).animate(2) { |c, t| c.scale(1 + t) }
    [grow, turn].each do |part|
      made = reel([part, part.colored(:red), part.colored(:blue)].to_art.in_row)
      assert_equal [[0, 0, 0, 1], [0, 0, 255, 1], [255, 0, 0, 1]], made["colors"].sort
      assert_equal 3, made["looks"].size
    end
  end

  # A block that does not answer the same for the same moment, so that a
  # frame which could be kept once cannot be kept the next time: there is
  # no right picture then, but a reel all the same. (One that does so
  # from its first calls on is told to use t: test/motion_test.rb.)
  def test_a_block_that_changes_its_mind_still_makes_a_reel
    pair = [circle(1).move(right: 10), circle(1)].to_art.spin(every: 3)
    [1, 8, 9, 10, 40, 130].each do |last|
      calls = 0
      picture = pair.animate(2) { |c, t| (calls += 1) <= last ? c.scale(1 + t) : c.items.first.move(right: t) }
      Asobi::Reel.preview(picture, renderer: :canvas)
      assert_equal 1, reel(picture)["frames"].size, "the first #{last} calls"
    end
  end

  # A block may make motions itself, new ones for every frame, and measure
  # them (a row of them). Nobody asks for the frames of those: their
  # pictures are not kept until the reel is done.
  def test_motions_made_in_a_block_are_not_kept
    kept = []
    keeping = Asobi::Clock::Keeping
    watch = Module.new { define_method(:keep?) { |film, k, picture| super(film, k, picture).tap { |yes| kept << film if yes } } }
    keeping.prepend(watch)
    inner = -> { circle(2).animate(1) { |c, s| c.move(right: 10 * s) } }
    row = square(4).animate(0.1) { |s, t| [s, inner.call].to_art.in_row.at(t) }
    reel(row.colored(from: :red, to: :blue)) # (the gradient needs the room: the outer pictures are kept)
    Asobi::Reel.preview(square(4).animate(0.1) { |s, t| [s, inner.call].to_art.in_row.at(t) }, renderer: :canvas)
    refute_empty kept
    assert_equal [6], kept.map(&:count).uniq, "the 6 frames of the outer block only"
  ensure
    watch&.send(:remove_method, :keep?)
  end

  # Fewer frames a second: some of the frames the rooms are measured from
  # are not made then, and the rooms and the view are the same all the same.
  def test_fewer_frames_leave_the_rooms_as_they_are
    # (its farthest point is at an odd frame of the 60 a second)
    make = lambda do |known|
      jump = ->(t) { ((t * 60).round - 31).abs < 1 ? 50 : 10 * t }
      hop = circle(3).animate(1) { |c, t| c.move(right: jump.(t)) }
      swing = square(3).spin(every: 2).animate(1) { |c, t| c.move(down: jump.(t)) }
      moved = [hop, swing].to_art.move(right: 20)
      moved.room if known
      moved
    end
    rooms = ->(made) { json([made["view"], frames_nodes(made).map { _1[4] }]) }
    full = reel(make.(true))
    assert_equal [60, 60], frame_counts(full)
    [30, 8, 1].each do |rate|
      slow = with_limit(:RATES, [rate]) { reel(make.(false)) }
      assert_equal [rate, rate], frame_counts(slow)
      assert_equal rooms.(full), rooms.(slow), "#{rate} a second"
      value = with_limit(:RATES, [rate]) { reel(make.(false).by(:mouse_x)) }
      assert_equal [rate + 1], frame_counts(value).uniq
      assert_equal rooms.(reel(make.(true).by(:mouse_x))), rooms.(value), "by a value, #{rate} a second"
    end
  end

  # Where a guessed room would go into a frame (frames are in the reel as
  # they are), the preview is made again with the real rooms: it is the
  # preview of the same picture whose rooms are all known.
  def test_a_preview_is_made_again_where_a_guessed_room_would_go_into_a_frame
    {
      # the same reaction outside every frame, then inside one
      "remembered" => lambda {
        r = square(3).animate(1) { |s, t| s.move(right: 30 * t) }.when_clicked
        (r + (circle(2) + r).animate(2) { |p, t| p.move(down: 10 * t) }.when_clicked).spin(every: 4)
      },
      # a part split by its holes' looks: its frames draw the child, which holds a frames part
      "split" => lambda {
        (circle(2).animate(1) { |c, t| c.move(right: 10 * t) } + square(2))
          .animate(1) { |p, t| p.colored(:red) + p.colored(:blue).move(right: 12 * t) }
      }
    }.each do |name, make|
      known = make.call
      reel(known)
      assert_equal json(Asobi::Reel.preview(known, renderer: :canvas)), json(Asobi::Reel.preview(make.call, renderer: :canvas)), name
    end
    tree = Asobi::Clock.of(circle(2).animate(1) { |c, t| c.move(right: 10 * t) }, guesses: guesses = {}.compare_by_identity)
    assert guesses.key?(tree), "the frames part, its room guessed"
    assert Asobi::Clock.guessed?(Asobi::Many.new([square(1), tree]), guesses)
    refute Asobi::Clock.guessed?(square(1), guesses)
    refute Asobi::Clock.guessed?(tree, {}.compare_by_identity)
  end

  # A guessed room changes rooms, look regions and the view, never what is
  # drawn: the preview draws what the preview with the real rooms draws.
  # Where a room decides what is drawn (a row, a kaleidoscope, a gradient
  # over moving parts), the parts' rooms are known before they are made:
  # nothing is guessed.
  def test_guessed_rooms_never_change_what_a_preview_draws
    slide = -> { circle(2).animate(1) { |c, t| c.move(right: 20 * t) } }
    previews = lambda do |make|
      known = make.call
      reel(known)
      [Asobi::Reel.preview(known, renderer: :canvas), Asobi::Reel.preview(make.call, renderer: :canvas)]
    end
    [
      -> { slide.call.glowing(3) },
      -> { slide.call.colored(from: :red, to: :blue).opacity(0.5) },
      -> { slide.call.spin(every: 3).glowing(3) + square(3) },
      -> { circle(3).move(right: 8).spin(every: 2).animate(1) { |p, t| p.scale(1 + t) } }
    ].each_with_index do |make, i|
      real, guessed = previews.(make)
      refute_equal json(real), json(guessed), "picture #{i}: guessed"
      assert_equal json(real["frames"]), json(guessed["frames"]), "picture #{i}: the frames"
      assert_equal json(unroomed(real)), json(unroomed(guessed)), "picture #{i}: the rest"
    end
    [
      -> { [slide.call, square(5)].to_art.in_row },
      -> { [slide.call, square(4).spin].to_art.colored(from: :red, to: :blue) },
      -> { [circle(2).animate(1) { |c, t| c.move(right: 5, up: 20 + t) }, slide.call].to_art.kaleidoscope(3) }
    ].each_with_index do |make, i|
      real, guessed = previews.(make)
      assert_equal json(real), json(guessed), "picture #{i}: the real rooms"
    end
  end

  # +reel+ without its view, and with the rooms of its frames and word
  # nodes and the regions of its looks left out.
  def unroomed(reel)
    out = lambda do |node|
      next node.transform_values { out.(_1) } if node.is_a?(Hash)
      next node unless node.is_a?(Array)

      copy = node.map { out.(_1) }
      copy[4] = nil if node[0] == "frames" && node[1].is_a?(Integer)
      copy[3] = nil if node[0] == "word" && node[1].is_a?(Hash)
      copy[1] = copy[1].merge("region" => nil) if node[0] == "look" && node[1].is_a?(Hash) && node[1].key?("region")
      copy
    end
    out.(reel.except("view"))
  end

  def test_steps_make_a_moving_canvas_reel_a_frame_at_a_time
    animate = [circle(4).animate(1) { |c, t| c.scale(1 + t) }, square(3).spin(every: 2)].to_art.in_row
    steps = Asobi::Reel.steps(animate, renderer: :canvas)
    pieces = 0
    made = nil
    until steps.done?
      made = steps.step(0)
      pieces += 1
    end
    assert_operator pieces, :>, 60, "the scene, then a frame a piece"
    assert_equal json(reel(animate)), json(made)
    words = Asobi::Reel.steps(circle.spin, renderer: :canvas)
    words.step(0)
    assert words.done?, "words only: one piece"
  end

  def test_the_view_of_a_moving_picture_holds_the_rooms_of_its_parts
    spin = circle(3).move(right: 10).spin(every: 2)
    view = Asobi::SVG.view(Asobi::Clock.of(spin).box(Asobi::IDENTITY)).map { Asobi::Canvas.num(_1) }
    assert_equal view, reel(spin)["view"]
    assert_operator view[2], :>, 26, "the whole turn"
    assert_equal [-200, -100, 400, 200], reel(spin, paper: [400, 200])["view"]
  end

  # --- stage 5: picking, while it moves (DESIGN.md section 16) -------------------

  # The fields of each word in +node+ (a scene, a shared part), depth first.
  def words_in(node, out = [])
    return out unless node.is_a?(Array)

    out << node[1] if node[0] == "word"
    node.each { words_in(_1, out) }
    out
  end

  def picking_ring = star(radius: 6).repeat(12).in_ring

  # A ring of stars that pulse by themselves, turning.
  def pulsing_ring = star.pulse.repeat(12).in_ring.spin(every: 8)

  # The stage-5 rehearsal's ring: the same with ease and beats.
  def rehearsal_ring
    star(radius: 8).colored(:gold).pulse(to: 1.6, beats: 1, ease: :bounce).repeat(12).in_ring(radius: 70)
                   .spin(beats: 8, ease: :snap)
  end

  # Picked pictures in motion, and the words their reels hold.
  def picked_reels
    ring = picking_ring
    turning = ring.spin(every: 8)
    {
      turning.take(6) => %w[spin] * 6, turning[0..5] => %w[spin] * 6, turning.drop(9) => %w[spin] * 3,
      turning.select.with_index { |_, i| i.even? } => %w[spin] * 6, turning.first => %w[spin],
      turning.reject { _1.bounds.cx > 1e-9 } => %w[spin] * 7, ring.pulse(every: 1).one_by_one.take(6) => %w[pulse] * 6,
      star.spin.repeat(3).in_row.take(2) => %w[spin] * 2, [circle(4).spin, square(5).pulse].to_art.drop(1) => %w[pulse],
      ring.pulse.when_clicked.take(3) => %w[pulse] * 3, turning.pulse(every: 1).when_clicked.take(2) => %w[pulse spin] * 2,
      turning.trail(count: 2).take(3) => %w[spin] * 3,
      # a word over pictures that move by themselves: a spin over each pulse
      pulsing_ring.take(6) => %w[spin pulse] * 6, pulsing_ring.select.with_index { |_, i| i.odd? } => %w[spin pulse] * 6,
      rehearsal_ring.take(6) => %w[spin pulse] * 6, rehearsal_ring.select.with_index { |_, i| i.odd? } => %w[spin pulse] * 6,
      ring.pulse(every: 1).one_by_one.spin(every: 8).take(6) => %w[spin pulse] * 6
    }.to_h { |picked, words| [picked, [reel(picked), words]] }
  end

  # A motion word over pictures that move by themselves moves each of them
  # alike, so it splits as it does over still pictures: what is picked is
  # a spin over each pulse, each word with its own fields (ease too), not
  # a table of 188 KB of frames; and Many's other words lay them out by
  # their rooms (D11), with no table of frames either.
  def test_a_word_over_moving_pictures_splits_as_over_still_ones
    [pulsing_ring.take(6), rehearsal_ring.select.with_index { |_, i| i.odd? }].each do |picked|
      assert_operator json(reel(picked)).bytesize, :<, 4_000, picked.inspect
    end
    eased = words_in(reel(rehearsal_ring.take(6))["scene"]).map { _1.slice("is", "ease") }
    assert_equal [{ "is" => "spin", "ease" => "snap" }, { "is" => "pulse", "ease" => "bounce" }] * 6, eased
    row = reel(pulsing_ring.in_row(gap: 2))
    assert_order(row)
    refute row.key?("frames")
    assert_equal %w[spin pulse] * 12, words_in([row["scene"], row["shared"]]).map { _1["is"] }
  end

  # What is picked keeps its clock parts, one for each picture picked: no
  # table of frames is made, and a reaction or a trail is made again on
  # them. Frames (animate) are picked frame by frame: a table of frames.
  def test_picked_pictures_stay_word_parts_and_make_no_table_of_frames
    picked_reels.each do |picked, (r, words)|
      assert_order(r)
      refute r.key?("frames"), "#{picked.inspect}: no table of frames"
      assert_equal words, words_in([r["scene"], r["shared"]]).map { _1["is"] }, picked.inspect
    end
    ring = picking_ring
    turning = ring.spin(every: 8)
    delays = words_in(reel(ring.pulse(every: 1).one_by_one.drop(6))["scene"]).map { _1.fetch("delay", 0) * 12 }
    assert_equal [6, 7, 8, 9, 10, 11], delays.map(&:round), "each keeps its delay: the second half of the wave"
    assert_equal [{ "turn" => "click" }], reacts_in(reel(ring.pulse.when_clicked.take(3))["scene"])
    assert_equal [{ "turn" => "key", "key" => "1", "toggle" => true }],
                 reacts_in(reel(turning.pulse(every: 1).when_pressed("1", toggle: true).last(2))["scene"])
    trailed = reel(turning.trail(count: 2).take(3))
    assert_equal 2, json(trailed["scene"]).scan('["later",').size, "the trail made again: 2 copies"
    assert_equal 1, trailed["shared"].size, "of the three stars, written once"
    framed = reel(star.repeat(4).in_row.animate(2) { |s, t| s.rotate(90 * t) }.take(2))
    assert framed.key?("frames"), "your own block: picked in every frame"
  end

  # The reels of picked pictures pass the browser's check as they are
  # (lib/asobi/web/check.js, in Node): picking adds nothing to the reel.
  # Skipped without node.
  def test_picked_reels_pass_the_check_as_they_are
    node_path = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { File.join(_1, "node") }.find { File.executable?(_1) }
    skip "node is not installed" unless node_path
    reels = picked_reels.values.map(&:first)
    reels << reel(star.repeat(4).in_row.animate(2) { |s, t| s.rotate(90 * t) }.take(2))
    Dir.mktmpdir("asobi-picking") do |dir|
      reels.each_with_index { |r, i| File.write(File.join(dir, format("%02d.json", i)), Asobi::Reel.json(r)) }
      script = <<~JS
        const fs = require("fs"), path = require("path"), Check = require(process.argv[1]), out = {};
        for (const file of fs.readdirSync(process.argv[2]).sort()) {
          const value = JSON.parse(fs.readFileSync(path.join(process.argv[2], file), "utf8"));
          try { out[file] = JSON.stringify(Check.reel(value)) === JSON.stringify(value) ? "same" : "changed"; }
          catch (e) { out[file] = e.name + ": " + e.message; }
        }
        process.stdout.write(JSON.stringify(out));
      JS
      out, err, status = capture3_utf8(node_path, "-e", script, File.expand_path("../lib/asobi/web/check.js", __dir__), dir)
      assert status.success?, err
      assert_equal Array.new(reels.size) { [format("%02d.json", _1), "same"] }.to_h, JSON.parse(out)
    end
  end

  def test_the_tables_are_in_the_order_the_check_reads_them
    stars = star(5, 6).repeat(3).in_row.animate(1) { |s, t| s.rotate(90 * t) }.one_by_one
    sparks = circle(2).colored(:gold).move(right: 6).spin(every: 1).trail(3).kaleidoscope(4)
    turning = [circle(2), square(2).spin].to_art.in_row.animate(1) { |c, t| c.move(right: 5 * t) }.kaleidoscope(3)
    r = reel([stars, sparks, turning.animate(2) { |x, t| x.scale(1 + t) }].to_art.in_row)
    assert_order(r)
    assert_equal [3, 3], [r["frames"].size, r["shared"].size]
  end

  # Templates, frames side by side made one and copies drawing the frames
  # of what they copy (Clock.of) keep the showcase's tables small, all at
  # 60 frames a second.
  def test_the_showcase_s_frames_tables_stay_small
    { "lace" => 480, "tunnel" => 240, "spectrum" => 240 }.each do |name, frames|
      Asobi::Sketch.evaluate(File.expand_path("../examples/showcase/#{name}.rb", __dir__), preview: true)
      r = reel(Asobi::Sketch.shown.thing)
      counts = frame_counts(r)
      assert_equal frames, counts.sum, name
      frames_nodes(r).each { |node| assert_equal (node[2] * 60).round, counts[node[1]], name }
    end
  ensure
    Asobi::Sketch.forget
  end

  # one_by_one on a moving group goes below its words, and a reaction among
  # them stays around the motion it plays: written the other way round, it is
  # the same picture. The reaction, and what it sends, were gone from the reel.
  def test_one_by_one_after_a_reaction_keeps_it
    stars = star.repeat(2).in_row
    { "pad" => ->(m) { m.on_midi(note: 36).sending("/n") }, "key" => ->(m) { m.when_pressed("a") }, "osc" => ->(m) { m.on_osc("/a") },
      "click" => ->(m) { m.when_clicked }, "value" => ->(m) { m.by(:mouse_x) } }.each do |name, react|
      assert_equal reel(react.call(stars.bounce.one_by_one.spin.pulse)), reel(react.call(stars.spin.pulse).bounce.one_by_one), name
    end
  end

  # Clock.at asks for the frames of a tree when the build that made it is over.
  def test_frames_are_changed_outside_a_build_too
    moving = Asobi::Clock.of(star.spin(every: 2).animate(1) { |s, t| s.scale(1 + t) })
    changed = Asobi::Clock.each_frame(moving) { |frame| Asobi.transform(frame, Asobi::Affine.scale(2)) }
    assert_equal moving.count, changed.count
  end

  # Where it cannot be kept, a reaction would be a picture at rest: a key that
  # does nothing on stage. That is said, with what to write.
  def test_a_reaction_that_would_never_play_teaches
    stars = star.repeat(2).in_row
    pressed = stars.spin.pulse.when_pressed("a")
    { "another one_by_one" => stars.spin.pulse.one_by_one.when_pressed("a").bounce.one_by_one, "in_grid" => pressed.in_grid.bounce.one_by_one,
      "your block" => pressed.animate(1) { |s, t| s.rotate(t * 90) }.one_by_one, "in a row" => [pressed, circle].to_art.in_row.bounce.one_by_one }.each do |name, picture|
      error = assert_raises(ArgumentError, name) { reel(picture) }
      assert_includes error.message, "when_pressed would never play here", name
      assert_includes error.message, 'stars.bounce.one_by_one.spin.pulse.when_pressed("a")', name
    end
    in_language(:ja) { assert_includes assert_raises(ArgumentError) { reel(pressed.in_grid.bounce.one_by_one) }.message, "ここでは when_pressed が動きません" }
    # what it says to write
    assert_includes JSON.generate(reel(stars.bounce.one_by_one.spin.pulse.when_pressed("a"))), '"turn":"key"'
  end

  # D13: what an SVG reel cannot draw is a teaching error, not a different motion.
  def test_svg_reels_teach_about_reactions_they_cannot_draw
    d1 = heart.spin.pulse.when_clicked
    error = assert_raises(ArgumentError) { Asobi::Reel.of(d1, renderer: :svg) }
    assert_includes error.message, "renderer: :svg cannot draw a reaction word that leaves other motion words on the clock"
    assert_includes error.message, "renderer: :canvas"
    assert_raises(ArgumentError) { Asobi::Reel.preview(d1, renderer: :svg) }
    assert_raises(ArgumentError) { Asobi::Reel.steps(d1, renderer: :svg) }
    assert_raises(ArgumentError) { Asobi::Reel.of([d1, circle].to_art, renderer: :svg) }
    assert_equal "canvas", reel(d1)["asobi"]
    d12 = (circle(3).spin(every: 2) + square(4).pulse(every: 3)).when_clicked
    error = assert_raises(ArgumentError) { Asobi::Reel.of(d12, renderer: :svg) }
    assert_includes error.message, "renderer: :svg cannot draw a reaction that moves parts each in its own loop"
    assert_raises(ArgumentError) { Asobi::Reel.of([d12, circle.spin].to_art, renderer: :svg) }
    assert_equal "canvas", reel(d12)["asobi"]
    in_language(:ja) do
      assert_includes assert_raises(ArgumentError) { Asobi::Reel.of(d1, renderer: :svg) }.message,
                      "renderer: :svg では、反応の言葉の前に時計で動く言葉が残る形"
      assert_includes assert_raises(ArgumentError) { Asobi::Reel.of(d12, renderer: :svg) }.message,
                      "renderer: :svg では、自分の周期で動く部品をまとめて反応させる形"
    end
    # the same loops, and hover, are 0.3's reels; a value moves each part to its own peak (or its every)
    assert Asobi::Reel.of((circle(3).spin(every: 2) + square(4).pulse(every: 2)).when_clicked, renderer: :svg)["parts"]
    assert Asobi::Reel.of((circle(3).spin(every: 2) + square(4).pulse(every: 3)).while_hovered, renderer: :svg)["parts"]
    assert Asobi::Reel.of((circle(3).pulse(every: 2) + square(4).pulse(every: 2, to: 3)).by(:mouse_x), renderer: :svg)["parts"]
    assert Asobi::Reel.of((circle(3).pulse(every: 2) + square(4).bounce(every: 2)).by(:mouse_x), renderer: :svg)["parts"],
           "the same every and the same peak (pulse and bounce are farthest half way)"
    assert Asobi::Reel.of((circle(3).spin(every: 2) + square(4).spin(every: 2)).by(:mouse_x), renderer: :svg)["parts"]
    assert_raises(ArgumentError) { Asobi::Reel.of((circle(3).spin(every: 2) + square(4).pulse(every: 2)).by(:mouse_x), renderer: :svg) }
    assert_raises(ArgumentError) { Asobi::Reel.of((circle(3).pulse(every: 2) + square(4).sway(every: 2)).by(:mouse_x), renderer: :svg) }
    same_reach = (circle(3).pulse(every: 2) + square(4).spin(every: 1)).by(:mouse_x) # both reach 1 s, the loops differ
    assert_raises(ArgumentError) { Asobi::Reel.of(same_reach, renderer: :svg) }
    assert_equal "canvas", reel(same_reach)["asobi"]
    Asobi::Sketch.forget
    error = Asobi::Sketch.run("show heart.spin.pulse.when_clicked, renderer: :svg\n", name: "d.rb")["error"]
    assert_includes error, "renderer: :svg cannot draw a reaction word"
  ensure
    Asobi::Sketch.forget
  end

  # --- stage 5: the bands a value declares (by(:music, bands: n)) -------------------

  # Every react node in +node+ (a scene), deep.
  def band_nodes(node)
    return [] unless node.is_a?(Array)

    (node[0] == "react" ? [node] : []) + node.flat_map { band_nodes(_1) }
  end

  def band_art(source, n, index = 0)
    Asobi.circle(radius: 3).pulse(to: 2).by(Asobi.by(source, bands: n)[index])
  end

  def test_a_value_of_bands_declares_how_many_and_writes_its_band_only
    r = Asobi::Reel.of([band_art(:music, 32, 3), band_art(:music, 32, 5)].to_art)
    assert_equal({ "bands" => 32 }, r["values"])
    reacts = band_nodes(r["scene"])
    assert_equal [{ "turn" => "value", "from" => "music", "band" => 3 }, { "turn" => "value", "from" => "music", "band" => 5 }],
                 reacts.map { _1[1] }
    assert(reacts.none? { _1[1].key?("bands") }, "bands stays out of the react")
    one = Asobi::Reel.of(band_art(:mic, 1))
    assert_equal({ "bands" => 1 }, one["values"])
  end

  def test_a_hand_written_band_without_a_declaration_is_as_before
    pulse = clock_word("pulse", 1, circle(2), to: 2)
    r = clock_reel(CLOCK::React.new(turn: "value", fields: { turn: "value", from: "music", band: 4 }, child: pulse))
    assert_equal({ "bands" => 5 }, r["values"])
  end

  # What moves the picture of each reel at each of +times+, drawn by the
  # page's own painter: what the reacts say that change it when they are at
  # +drive+ (seconds, or a value), and those around what is in the middle.
  def turning(reels, times:, drive: 0.03)
    node_path = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { File.join(_1, "node") }.find { File.executable?(_1) }
    skip "node is not installed" unless node_path
    script = <<~JS
      const [tools, paint, check] = process.argv.slice(1), { Recorder, load } = require(tools), page = load(paint, check, Recorder), out = {};
      const { reels, times, drive } = JSON.parse(require("fs").readFileSync(0, "utf8"));
      for (const name in reels) {
        const p = page.AsobiPaint.prepare(page.AsobiCheck.reel(reels[name])), canvas = Recorder(200, 200), ctx = canvas.getContext("2d");
        const says = (i) => { const { length, everys, is, ...head } = p.reacts[i]; return head; };
        const draw = (t, i) => {
          p.draw(ctx, 200, 200, { t, drive: p.reacts.map((_, k) => (k === i ? drive : 0)) });
          return JSON.stringify(canvas.shapes);
        };
        draw(0, -1);
        out[name] = times.map((t) => {
          const still = draw(t, -1), hit = Array.from(p.hit(100, 100), says);
          return { moves: p.reacts.map((_, i) => i).filter((i) => draw(t, i) !== still).map(says), hit };
        });
      }
      process.stdout.write(JSON.stringify(out));
    JS
    web = File.expand_path("../lib/asobi/web", __dir__)
    out, err, status = capture3_utf8(node_path, "-e", script, File.expand_path("web/paint-check.js", __dir__), "#{web}/paint.js", "#{web}/check.js",
                                     stdin_data: JSON.generate({ reels:, times:, drive: }, max_nesting: false))
    assert status.success?, err
    JSON.parse(out)
  end

  # A browser tells the reacts of a frames part apart by their place in a
  # frame, and takes what they react to from the first there. (Until 0.5.0
  # every frame then had the first frame's: "b" did nothing, "a" did all.)
  def test_a_block_may_react_to_something_else_in_another_frame
    ball = ->(c) { c.pulse(every: 0.1) }
    key = ->(k) { { "turn" => "key", "key" => k } }
    click = { "turn" => "click" }
    pictures = {
      "a key each half" => [->(c, t) { ball.(c).when_pressed(t < 0.5 ? "a" : "b") }, [key["a"]], [key["b"]]],
      "a click, then a key" => [->(c, t) { t < 0.5 ? ball.(c).when_clicked : ball.(c).when_pressed("b") }, [click], [key["b"]]],
      "a sound each half" =>
        [->(c, t) { ball.(c).when_clicked.sounding(t < 0.5 ? :pop : :bell) }, [click.merge("sound" => "pop")], [click.merge("sound" => "bell")]],
      "one goes" => [lambda do |c, t|
        a, b = ball.(c.move(right: 9)).when_pressed("a"), ball.(c).when_pressed("b")
        t < 0.5 ? a + b : b
      end, [key["a"], key["b"]], [key["b"]]],
      "one comes before" => [lambda do |c, t|
        a, b = ball.(c.move(right: 9)).when_pressed("a"), ball.(c).when_pressed("b")
        t < 0.5 ? b : a + b
      end, [key["b"]], [key["a"], key["b"]]],
      "one in the other, in a glow" =>
        [->(c, t) { [circle(1), ball.(ball.(c).when_pressed(t < 0.5 ? "a" : "b")).when_clicked].to_art.glowing(1) }, [click, key["a"]], [click, key["b"]]],
      "two in one glow" => [lambda do |c, t|
        [ball.(c.move(right: 9)).when_pressed("x"), ball.(c).when_pressed(t < 0.5 ? "a" : "b")].to_art.glowing(1)
      end, [key["x"], key["a"]], [key["x"], key["b"]]]
    }
    reels = pictures.transform_values { |(block, *)| reel(circle(5).animate(1, &block)) }
    found = turning(reels, times: [0.0, 0.3, 0.5, 0.9])
    pictures.each do |name, (_, first, second)|
      told = found[name].map { |at| at["moves"].sort_by(&:to_s) }
      assert_equal [first, first, second, second].map { |heads| heads.sort_by(&:to_s) }, told, name
    end
    hits = found["a click, then a key"].map { _1["hit"] }
    assert_equal [[click], [click], [key["b"]], [key["b"]]], hits, "nobody clicks what keeps a place"
  end

  # The other half of the loop is the same reaction again: what keeps its
  # place there is one item, however many frames it is for.
  # A group with a window that reacts is changed as one picture with one is,
  # in a frame too.
  def test_a_window_that_reacts_on_a_group_in_a_frame
    [circle.pulse.on_beat, circle.pulse.when_clicked, circle.scale(0.5 + by(:music, :low))].each do |window|
      made = reel(square(40).repeat(2).animate(1) { |s, _| s.clipped_by(window) })
      assert_nil made["error"]
      assert_includes json(made), '"react"'
    end
  end

  # What is picked from a group that a value moves, when an effect is on it.
  def test_pictures_picked_from_a_glowing_group_that_follows_a_value
    group = square(30).repeat(2).move(right: by(:slider, :size) * 9).rotate(30).glowing(3)
    [group.change_each { _1 }, group.select { true }].each { |art| assert_equal 2, json(reel(art)["scene"]).scan('"frames"').size }
    assert_equal 1, json(reel(group.first)).scan('["rect"').size

    window = circle(12).pulse(every: 1)
    cut = [square(30), circle(15)].to_art.scale(by(:slider, :size)).glowing(3).animate(1) { |g| g.clipped_by(window) }
    refute_includes json(reel(cut[1])), '["rect"' # (all of the group was drawn)
    all = json(reel(cut.in_column))
    ['["rect"', '["circle"'].each { |shape| assert_includes all, shape }
  end

  def test_a_reaction_that_changes_every_frame_keeps_one_place_each
    moving = circle(5).animate(2) { |c, t| c.pulse(every: 1).by(Asobi.by(:mouse_x) * t) }
    r = reel(moving)
    items = r["frames"].last["items"]
    assert_equal 120, r["frames"].last["n"]
    assert_equal 120 + 119, items.size
    assert_operator json(r).bytesize, :<, 60_000
    ends = turning({ "sum" => r }, times: [0.01, 1.0, 1.99], drive: 0.5)["sum"].map { |at| at["moves"].map { _1["curve"] } }
    assert_equal 3, ends.uniq.size
    assert_equal [0, 0.5], ends[1][0]
  end

  def test_one_picture_has_one_number_of_bands
    {
      "music and mic" => [band_art(:music, 32), band_art(:mic, 8)],
      "two numbers of music" => [band_art(:music, 8), band_art(:music, 16, 2)]
    }.each do |name, parts|
      e = assert_raises(ArgumentError, name) { Asobi::Reel.of(parts.to_art) }
      assert_includes e.message, "one picture uses one number of bands. Make the bands once and use them again, like bands = by(:music, bands: 32)"
      assert_match(/listens in (8|32|16) bands and in (8|32|16) bands/, e.message)
    end
    same = Asobi::Reel.of([band_art(:music, 8), band_art(:mic, 8, 7)].to_art)
    assert_equal({ "bands" => 8 }, same["values"], "mic and music in the same number are fine")
    in_language(:ja) do
      e = assert_raises(ArgumentError) { Asobi::Reel.of([band_art(:music, 8), band_art(:music, 16)].to_art) }
      assert_includes e.message, "この絵は 8 本の帯と 16 本の帯を使っています。1つの絵の帯の数は1つです。"
      assert_includes e.message, "例：bands = by(:music, bands: 32)"
    end
  end

  def test_different_bands_in_hand_written_reacts_are_caught_too
    pulse = clock_word("pulse", 1, circle(2), to: 2)
    a = CLOCK::React.new(turn: "value", fields: { turn: "value", from: "music", band: 1, bands: 8 }, child: pulse)
    b = CLOCK::React.new(turn: "value", fields: { turn: "value", from: "mic", band: 1, bands: 16 }, child: pulse)
    assert_includes assert_raises(ArgumentError) { clock_reel(group_of(a, b)) }.message, "listens in 8 bands and in 16 bands"
  end

  def test_a_picture_with_no_bands_has_no_bands_in_its_reel
    r = Asobi::Reel.of(Asobi.circle(radius: 3).pulse(to: 2).by(:music, :low))
    refute r.key?("values")
  end
end
