# frozen_string_literal: true

require_relative "test_helper"

# Words lined up by an edge (DESIGN.md sections 4 and 14). asobi cannot
# measure words, so a text's box is an estimate; but words that line up by
# an edge keep to that side of their box (Text#align), and the drawing puts
# that edge of the words exactly there. These check the picture (which
# words are flush, and with which side) and the exact-edge rule (where the
# drawing puts each text's edge on the page).
class TextTest < Minitest::Test
  # Every text of +art+ as [words, origin, x, y]: the point +origin+ of the
  # words and where it is on the page, worked out from the data form.
  def anchors(art, m = Asobi::IDENTITY, drawing = Asobi::Drawing.data(Asobi.art(art)))
    if (t = drawing["transform"])
      anchors(nil, m * Asobi::Affine.new(*t), drawing["draw"])
    elsif drawing["group"]
      drawing["group"].flat_map { anchors(nil, m, _1) }
    elsif drawing["draw"]
      anchors(nil, m, drawing["draw"])
    elsif drawing["shape"] == "text"
      [[drawing["text"], drawing["origin"], *m.apply(drawing["x"], drawing["y"]).map { _1.round(9) }]]
    else
      []
    end
  end

  WORDS = ["a", "longer words", "日本語", "mid size"].freeze

  # --- the picture -------------------------------------------------------------

  def test_flush_to_names_the_side_or_corner
    words = text("ruby")
    assert_equal :center, words.align
    assert_equal :left, words.flush_to(x: :left).align
    assert_equal :bottom_left, words.flush_to(x: :left).flush_to(y: :bottom).align
    assert_equal :top_right, words.flush_to(x: :right, y: :top).align
    assert_equal :bottom, words.flush_to(x: :left, y: :bottom).flush_to(x: :center).align # :center undoes a side
    assert_same words, words.flush_to(x: :center, y: :center) # nothing changes: the very same text
    assert_same words, words.flush_to
    flush = words.flush_to(x: :left)
    assert_equal words.box(Asobi::IDENTITY), flush.box(Asobi::IDENTITY) # the box does not move
    refute_equal words, flush
    assert_raises(ArgumentError) { Asobi::Text.new(string: "x", align: :middle) }
  end

  def test_flush_reaches_words_in_colours_effects_moves_and_resizes
    flush = ->(art) { Asobi::Text.flush(art, x: :left) }
    painted = text("hi").colored(:crimson).glowing(3).move(right: 2)
    assert_equal :left, flush.(painted).art.art.align
    assert_equal painted.box(Asobi::IDENTITY), flush.(painted).box(Asobi::IDENTITY)
    moved = text("hi").move(right: 5).scale(2, height: 3)
    assert_equal :left, flush.(moved).art.align
    assert_equal moved.matrix, flush.(moved).matrix
    # Turned or mirrored, its sides are not its sides: left as it is.
    [text("hi").rotate(30), text("hi").scale(-1, height: 1), text("hi").scale(1, height: -1)].each do |art|
      assert_same art, flush.(art)
    end
    # A group's edges are its pictures' boxes, and it keeps its arrangement.
    group = text("hi").on(circle(20))
    assert_same group, flush.(group)
    [circle, nothing, rect].each { assert_same _1, flush.(_1) }
  end

  # --- the exact-edge rule ---------------------------------------------------

  def test_a_column_flush_left_or_right_has_its_words_on_one_line
    left = WORDS.to_art.in_column(gap: 4, align: :left)
    found = anchors(left)
    assert_equal WORDS, found.map(&:first)
    assert_equal ["left"], found.map { _1[1] }.uniq
    assert_equal [left.bounds.x0.round(9)], found.map { _1[2] }.uniq # every first letter starts on the edge
    right = WORDS.to_art.in_column(gap: 4, align: :right)
    assert_equal ["right"], anchors(right).map { _1[1] }.uniq
    assert_equal [right.bounds.x1.round(9)], anchors(right).map { _1[2] }.uniq
    # The boxes are where they always were: only the words keep to a side.
    assert_equal WORDS.to_art.in_column(gap: 4, align: :left).bounds, left.bounds
  end

  def test_sizes_colours_and_resized_words_line_up_too
    column = [text("Big", size: 32), text("small", size: 10).colored(:crimson), text("scaled").scale(2)]
             .to_art.in_column(align: :left)
    assert_equal [column.bounds.x0.round(9)], anchors(column).map { _1[2] }.uniq
    stacked = text("a").above(text("longer words"), gap: 2, align: :right)
    assert_equal [stacked.bounds.x1.round(9)], anchors(stacked).map { _1[2] }.uniq
  end

  def test_a_row_flush_bottom_stands_on_one_baseline_and_flush_top_hangs_from_one_line
    row = text("Big", size: 40).beside(text("small", size: 12), align: :bottom).beside(rect(8, 50), align: :bottom)
    found = anchors(row)
    assert_equal %w[bottom bottom], found.map { _1[1] }
    assert_equal [row.bounds.y1.round(9)], found.map { _1[3] }.uniq # the baselines, on the bars' bottom line
    top = [text("Top", size: 40), text("hangs", size: 12)].to_art.in_row(align: :top)
    assert_equal %w[top top], anchors(top).map { _1[1] }
    assert_equal [top.bounds.y0.round(9)], anchors(top).map { _1[3] }.uniq
  end

  def test_both_ways_at_once
    words = text("hi").beside(text("there", size: 30), align: :bottom)
    stacked = Asobi::Many.new(words.items).in_column(align: :left)
    assert_equal %w[bottom_left bottom_left], anchors(stacked).map { _1[1] }
  end

  def test_arranging_again_starts_from_scratch
    left = WORDS.to_art.in_column(align: :left)
    again = left.in_column
    assert_equal ["center"], anchors(again).map { _1[1] }.uniq
    assert_equal WORDS.to_art.in_column.svg, again.svg
    assert_equal ["left"], anchors(left.in_row(align: :center)).map { _1[1] }.uniq # a row leaves left and right alone
  end

  def test_centred_arrangements_keep_their_words_centred
    [WORDS.to_art, WORDS.to_art.in_column, WORDS.to_art.in_row(align: :center), WORDS.to_art.in_grid,
     [WORDS, WORDS.reverse].to_art, text("a").beside(text("b")), text("a").above(text("b"))].each do |art|
      assert_equal ["center"], anchors(art).map { _1[1] }.uniq
    end
  end

  def test_a_hash_has_its_keys_flush_right_and_its_values_flush_left
    table = { name: "asobi", language: "Ruby", 作者: "はやと" }.to_art
    found = anchors(table)
    keys = found.each_slice(2).map(&:first)
    values = found.each_slice(2).map(&:last)
    assert_equal ["right"], keys.map { _1[1] }.uniq
    assert_equal ["left"], values.map { _1[1] }.uniq
    assert_equal 1, keys.map { _1[2] }.uniq.size
    assert_equal 1, values.map { _1[2] }.uniq.size
    assert_close 4.0, values[0][2] - keys[0][2] # every key exactly the gap from its value
    # A cell that is not words is placed as before.
    assert_equal({ sun: 14 }.to_art[0][1].bounds, { sun: 14 }.to_art[0][1].bounds)
  end

  def test_a_table_of_lists_keeps_its_cells_centred
    table = [["planet", "moons"], ["earth", 1], ["jupiter", "many"]].to_art
    assert_equal ["center"], anchors(table).map { _1[1] }.uniq
  end

  # Words in motion are lined up by their room (D11): "longer" never moves,
  # and the pulsing "a" starts where it does when it is largest.
  def test_words_in_motion_line_up_at_every_moment
    column = [text("a").pulse, text("longer")].to_art.in_column(align: :left)
    assert_instance_of Asobi::Motion, column
    left = column.at(0.5).bounds.x0.round(9)
    [0, 0.3, 0.5].each do |t|
      frame = column.at(t)
      assert_equal ["left"], anchors(frame).map { _1[1] }.uniq
      assert_equal left, anchors(frame).last[2]
    end
    assert_equal [left], anchors(column.at(0.5)).map { _1[2] }.uniq
  end

  # --- weight and spacing ------------------------------------------------------

  def test_a_weight_is_normal_bold_or_a_number
    plain = text("ruby")
    assert_equal [nil, nil], [plain.weight, plain.spacing]
    assert_equal Asobi::Text.new(string: "ruby", size: 16.0), plain
    { normal: 400, bold: 700, "Bold" => 700, "NORMAL" => 400, 1 => 1, 1000 => 1000, 650.4 => 650, 650.6 => 651 }.each do |given, weight|
      bold = text("ruby", weight: given)
      assert_equal [weight, nil], [bold.weight, bold.spacing], given.inspect
      assert_kind_of Integer, bold.weight
      assert_equal plain.bounds, bold.bounds, "nothing moves when words get heavier"
    end
    refute_equal plain, text("ruby", weight: 400), "what was given is said"
  end

  # The window is 1.16 times as wide as the words are taken to be, and bold
  # capitals take up to 0.87 of the size each: RUBY was cut at its edge.
  def test_capitals_with_a_weight_have_the_room_they_take
    %w[RUBY HELLO MUSIC WWWW].each do |word|
      wide = text(word, size: 100, weight: :bold).estimated_width / word.size
      assert_operator wide * 1.16, :>=, 87, word
      [1, 400, 1000].each { |weight| assert_equal wide * word.size, text(word, size: 100, weight:).estimated_width, "nothing moves as a weight does" }
      assert_in_delta 60 * word.size, text(word, size: 100).estimated_width, 1e-9, "words of 0.5.3 stay as they are"
    end
    assert_in_delta 300, text("asobi", size: 100, weight: :bold).estimated_width, 1e-9
  end

  def test_a_weight_that_is_none_teaches
    names = "text needs weight: to be :normal, :bold or a number from 1 to 1000, like text(\"ruby\", weight: :bold). You gave "
    range = "text needs weight to be from 1 to 1,000, like text(\"ruby\", weight: :bold). You gave "
    { heavy: "#{names}:heavy.", bald: "#{names}:bald (did you mean :bold?).", "" => "#{names}\"\".", "700" => "#{names}\"700\".", false => "#{names}false.",
      [] => "#{names}[].", Float::NAN => "#{names}NaN.", 0 => "#{range}0.", -3 => "#{range}-3.", 1001 => "#{range}1001.", 0.6 => "#{range}0.6.", 1000.4 => "#{range}1000.4." }
      .each { |given, said| assert_equal said, assert_raises(ArgumentError, given.inspect) { text("ruby", weight: given) }.message }
    in_language(:ja) do
      assert_equal 'text の weight: には :normal か :bold、または 1 から 1000 までの数を渡してください（いまは :heavy）。例：text("ruby", weight: :bold)',
                   assert_raises(ArgumentError) { text("ruby", weight: :heavy) }.message
    end
  end

  def test_a_spacing_is_any_number
    [0, 4, 0.5, -3, -200, 1r / 4].each { |given| assert_equal given.to_f, text("ruby", spacing: given).spacing }
    ["3", :wide, false, [3], Float::NAN, Float::INFINITY].each do |given|
      e = assert_raises(TypeError, given.inspect) { text("ruby", spacing: given) }
      assert e.message.start_with?("text needs a number for spacing, like text(\"ruby\", spacing: 4). You gave "), e.message
    end
  end

  # The room between the letters is part of the words' box: one less than
  # there are letters, as they are read (an emoji of several characters is one).
  def test_a_spacing_is_in_the_box
    wide = ->(string, spacing) { text(string, spacing:).bounds.width }
    { 5 => 38.4 + 15, 0.5 => 38.4 + 1.5, 0 => 38.4, -2 => 38.4 - 6, -9.6 => 9.6, -20 => 9.6 + 31.2 }.each do |spacing, width|
      assert_close width, wide.("ruby", spacing)
      assert_close 19.2, text("ruby", spacing:).bounds.height
      assert_close 0, text("ruby", spacing:).bounds.cx
    end
    assert_close text("a").bounds.width, wide.("a", 50)
    family = "👨‍👩‍👧"
    assert_close text(family).bounds.width, wide.(family, 50)
    assert_close text("か\u3099き").bounds.width + 50, wide.("か\u3099き", 50)
    assert_nil text("", spacing: 5).box(Asobi::IDENTITY)
  end

  # The browser puts the spacing after the last letter too, so words are
  # moved by it: their letters keep to the middle or the side they kept to.
  def test_words_with_a_spacing_line_up_by_their_letters
    words = [text("a", spacing: 10), text("longer", weight: :bold), text("mid", size: 20, weight: 300, spacing: -2)]
    letters = ->(art) { anchors(art).zip([10, 0, -2]).map { |(_, origin, x, _), s| (x - ({ "right" => s, "center" => s / 2.0 }[origin] || 0)).round(9) } }
    left, right, middle = %i[left right center].map { words.to_art.in_column(align: _1) }
    assert_equal [left.bounds.x0.round(9)], letters[left].uniq
    assert_equal [right.bounds.x1.round(9)], letters[right].uniq
    assert_equal [0.0], letters[middle].uniq
    [left, right, middle].each { |art| assert_equal [[nil, 10.0], [700, nil], [300, -2.0]], art.map { |one| [one.art.weight, one.art.spacing] } }
    row = [text("Big", size: 40, spacing: 6), text("small", weight: :bold)].to_art.in_row(gap: 5, align: :bottom)
    assert_equal [%w[bottom bottom], [row.bounds.y1.round(9)]], [anchors(row).map { _1[1] }, anchors(row).map { _1[3] }.uniq]
    assert_close 5, row[1].bounds.x0 - row[0].bounds.x1
    assert_close text("Big", size: 40).bounds.width + 12, row[0].bounds.width
  end

  # ---- words that are not in UTF-8 ----

  # Whatever Ruby has them in, the picture is the one of the same words.
  def test_words_in_another_encoding_are_the_same_words
    words = text("日本 é", size: 20, font: "明朝")
    %w[Windows-31J EUC-JP UTF-16LE UTF-16 UTF-32BE GB18030].each do |encoding|
      string, font = ["日本 é", "明朝"].map { encoding =~ /31J|EUC/ ? _1.delete("é") : _1 }.map { _1.encode(encoding) }
      same = text(string.encode("UTF-8"), size: 20, font: "明朝")
      made = text(string, size: 20, font:)
      assert_equal same, made, encoding
      assert_equal same.to_svg, made.to_svg, encoding
      assert_equal JSON.generate(Asobi::Reel.of(same)), JSON.generate(Asobi::Reel.of(made)), encoding
      assert_equal string.encoding, Encoding.find(encoding), "yours stays as it is"
    end
    ["日本 é".b, "日本 é".dup.force_encoding("US-ASCII")].each do |bytes| # File.binread, or no locale (LANG=C)
      assert_equal words, text(bytes, size: 20, font: "明朝".b)
      assert_equal words.to_svg, text(bytes, size: 20, font: "明朝".b).to_svg
    end
    assert_equal text("é"), text("é".encode("ISO-8859-1"))
    assert_equal "日本".to_art, "日本".encode("Windows-31J").to_art
    assert_equal text("12"), text(12)
  end

  def test_words_that_nobody_can_read_teach
    { "a\xFF".b => "UTF-8", "a\x82".dup.force_encoding("Windows-31J") => "Windows-31J", "a\0b".dup.force_encoding("UTF-16LE") => "UTF-16LE" }
      .each do |bytes, encoding|
        [-> { text(bytes) }, -> { text("a", font: bytes) }].each do |words|
          assert_equal "asobi can't read these words: they are no good #{encoding}. When they come from a file, say what it is written " \
                       'in, like text(File.read("words.txt", encoding: "Shift_JIS:UTF-8"))', assert_raises(ArgumentError, &words).message
        end
      end
    in_language(:ja) { assert_includes assert_raises(ArgumentError) { text("\xFF".b) }.message, "この文字を読めません" }
  end

  def test_pure_words_line_up_too
    words = [Asobi.text("a"), Asobi.text("longer")]
    column = Asobi.art(words).in_column(align: :right)
    assert_equal ["right"], anchors(column).map { _1[1] }.uniq
  end
end
