# frozen_string_literal: true

require "test_helper"

class MessagesTest < Minitest::Test
  def test_english_matches_design
    e = assert_raises(ArgumentError) { square.repeat(4).in_grid(columns: 0) }
    assert e.message.start_with?("in_grid needs a whole number of columns (1 or more), like in_grid(columns: 3)")
  end

  def test_japanese_matches_design
    in_language(:ja) do
      e = assert_raises(ArgumentError) { square.repeat(4).in_grid(columns: 0) }
      assert_equal "in_grid の columns には 1 以上の整数を渡してください（いまは 0）。例：in_grid(columns: 3)", e.message
      e = assert_raises(TypeError) { Asobi.art(Object.new) }
      assert_includes e.message, "to_art を書いてください"
    end
  end

  def test_every_message_has_an_example_in_both_languages
    Asobi::Messages::TEXTS.each do |key, texts|
      next if key == :did_you_mean

      assert_match(/like|Example|Use|Give|Make/, texts[:en], key.to_s)
      assert_includes texts[:ja], "例：", key.to_s
    end
  end

  # Stage 5's teaching errors (DESIGN.md section 16, "⑤ の細部"), in both
  # languages, as the design writes them.
  def test_stage_5_s_errors_match_design
    {
      -> { circle.pulse(beats: 1, ease: :bouncy) } =>
        ["pulse can move with ease: :smooth, :linear, :snap, :bounce, like pulse(beats: 1, ease: :bounce). " \
         "You gave :bouncy (did you mean :bounce?).",
         "pulse の ease: には :smooth, :linear, :snap, :bounce のどれかを渡してください（いまは :bouncy）（:bounce のことですか？）。" \
         "例：pulse(beats: 1, ease: :bounce)"],
      -> { circle.shift_color(:magenta, :cyan, :gold, to: :navy) } =>
        ["shift_color goes round the colours in the order you list them, so with three or more it takes no from: or to:. " \
         "List them all in order, like shift_color(:magenta, :cyan, :gold, every: 6)",
         "shift_color は並べた順に色を巡るので、3色以上のときは from: と to: は書けません。色を全部、順に並べてください。" \
         "例：shift_color(:magenta, :cyan, :gold, every: 6)"]
    }.each do |action, (en, ja)|
      assert_equal en, assert_raises(ArgumentError) { action.call }.message
      in_language(:ja) { assert_equal ja, assert_raises(ArgumentError) { action.call }.message }
    end
  end

  def test_detects_language_from_environment
    assert_equal :ja, Asobi::Messages.detect({ "LANG" => "ja_JP.UTF-8" })
    assert_equal :en, Asobi::Messages.detect({ "LANG" => "en_US.UTF-8" })
    assert_equal :en, Asobi::Messages.detect({ "LC_ALL" => "C", "LANG" => "ja_JP.UTF-8" })
    assert_equal :ja, Asobi::Messages.detect({ "LC_ALL" => "", "LC_MESSAGES" => "ja_JP", "LANG" => "en_US" })
    assert_equal :en, Asobi::Messages.detect({})
  end

  def test_language_setter
    Asobi.language = "ja"
    assert_equal :ja, Asobi.language
    Asobi.language = :en
    assert_equal :en, Asobi.language
    assert_raises(ArgumentError) { Asobi.language = :fr }
  end

  def test_wrong_inputs_raise_with_examples
    {
      -> { circle.repeat(1.5) } => "repeat(12)",
      -> { circle.rotate("a lot") } => "rotate(45)",
      -> { circle.move(up: nil) } => "move(right: 10, up: 5)",
      -> { circle.scale("x") } => "scale(width: 2, height: 1)",
      -> { circle.repeat(3).in_ring(radius: -1) } => "in_ring(radius: 60)",
      -> { circle.repeat(3).in_spiral(spacing: :big) } => "in_spiral(spacing: 8)",
      -> { circle.repeat(3).in_fan(over: "all") } => "in_fan(over: 180)",
      -> { circle.colored(:nope) } => "colored(:crimson)",
      -> { circle.to_svg(paper: 800) } => "paper: [800, 800]"
    }.each do |action, example|
      e = assert_raises(ArgumentError, TypeError) { action.call }
      assert_includes e.message, example
    end
  end

  # --- the bands of a sound (stage 5) -------------------------------------------------

  def test_the_bands_messages_are_in_both_languages
    {
      bands_on_motion: ["bands: makes a list of values, one for each band", "bands: は帯ごとの値の並びを作る"],
      bands_differ: ["listens in 8 bands and in 16 bands", "8 本の帯と 16 本の帯"],
      bands_need_sound: ["bands: splits a sound into bands, so it goes with :mic or :music alone", "bands: は音を帯に分けるので"]
    }.each do |key, (en, ja)|
      assert_includes Asobi::Messages.text(key, a: 8, b: 16, got: "x"), en
      in_language(:ja) { assert_includes Asobi::Messages.text(key, a: 8, b: 16, got: "x"), ja }
    end
    assert_includes Asobi::Messages.text(:svg_values), "bands:"
    in_language(:ja) { assert_includes Asobi::Messages.text(:svg_values), "bands:" }
  end
end
