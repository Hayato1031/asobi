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

  # 0.4.1's teaching errors for OSC (DESIGN.md section 17, "教えるエラー"),
  # in both languages: each shows a line that works (by(:osc, "/bass"),
  # in: 0..127).
  def test_osc_errors_match_design
    dot = Asobi.circle(radius: 5)
    {
      -> { by(:osc) } =>
        ["by(:osc) needs the OSC address it listens to, in quotes and starting with / (the address the sender sends to), " \
         "like by(:osc, \"/bass\")",
         "by(:osc) には、聞く OSC のアドレスを / で始まる文字列で書いてください（送り手が送る先のアドレスです）。" \
         "例：by(:osc, \"/bass\")"],
      -> { dot.flash.on_osc(nil) } =>
        ["on_osc needs the OSC address it listens to, in quotes and starting with / (the address the sender sends to), " \
         "like on_osc(\"/kick\")",
         "on_osc には、聞く OSC のアドレスを / で始まる文字列で書いてください（送り手が送る先のアドレスです）。" \
         "例：on_osc(\"/kick\")"],
      -> { by(:osc, :bass) } =>
        ["An OSC address is text that starts with / and has only letters, digits, _, -, . and /, up to 64 characters, " \
         "like by(:osc, \"/bass\"). You gave :bass.",
         "OSC のアドレスは、/ で始まり、英数字と _ - . / だけの 64 字までの文字列です（いまは :bass）。例：by(:osc, \"/bass\")"],
      -> { on_osc("/kick snare") } =>
        ["An OSC address is text that starts with / and has only letters, digits, _, -, . and /, up to 64 characters, " \
         "like on_osc(\"/kick\"). You gave \"/kick snare\".",
         "OSC のアドレスは、/ で始まり、英数字と _ - . / だけの 64 字までの文字列です（いまは \"/kick snare\"）。" \
         "例：on_osc(\"/kick\")"],
      -> { by(:osc, "/note", in: 0..) } =>
        ["in: is the range the sender's numbers move in, from one number to another (both ends written, neither infinite), " \
         "like by(:osc, \"/note\", in: 0..127). You gave 0.. for in:.",
         "in: には、送り手の数が動く範囲を「数..別の数」で書いてください。両端とも有限の数です（いまは in: 0..）。" \
         "例：by(:osc, \"/note\", in: 0..127)"],
      -> { dot.pulse.by(:mic, in: 0..1) } =>
        ["in: goes inside by(:osc, ...), after the address: it says the range the numbers an OSC sender sends move in, " \
         "like by(:osc, \"/note\", in: 0..127). You gave by(:mic, in: 0..1).",
         "in: は by(:osc, ...) の中、アドレスの後ろに書きます。OSC の送り手が送る数の範囲を書くものです" \
         "（いまは by(:mic, in: 0..1)）。例：by(:osc, \"/note\", in: 0..127)"],
      -> { Asobi::Reel.of(Array.new(17) { |i| dot.flash.on_osc("/k#{i}") }.to_art) } =>
        ["This picture listens to 17 OSC addresses, more than the 16 asobi can follow. Use fewer, " \
         "or give one address to several motions, like bass = by(:osc, \"/bass\")",
         "この絵が聞く OSC のアドレスは 17 個で、16 個を超えています。減らすか、1つのアドレスをいくつもの動きに" \
         "使ってください。例：bass = by(:osc, \"/bass\")"]
    }.each do |action, (en, ja)|
      assert_equal en, assert_raises(ArgumentError) { action.call }.message
      in_language(:ja) { assert_equal ja, assert_raises(ArgumentError) { action.call }.message }
    end
    %i[osc_needs_address bad_osc_address bad_osc_range in_only_osc too_many_osc].each do |key|
      assert Asobi::Messages::TEXTS.key?(key), key
    end
  end

  # 0.6.0's for MIDI (DESIGN.md section 19).
  def test_midi_errors_match_design
    dot = Asobi.circle(radius: 5)
    {
      -> { by(:midi, 21) } =>
        ["by(:midi) needs the number of what you touch, with its name: cc: for a knob, a fader or a button, note: for a " \
         "pad or a key, like by(:midi, cc: 21). You gave by(:midi, 21). To find the number, show a picture with that " \
         "example in it, press L in the browser and touch the knob or the pad: its number is there.",
         "by(:midi) には、動かすものの番号を名前つきで書いてください。つまみ・フェーダー・ボタンは cc:、パッド・鍵盤は " \
         "note: です（いまは by(:midi, 21)）。例：by(:midi, cc: 21)。" \
         "番号は、この例を使った絵を出してブラウザで L を押し、つまみやパッドに触ると分かります"],
      -> { on_midi(note: 128) } =>
        ["note: needs a whole number from 0 to 127, like on_midi(note: 36). You gave 128. To find the number, press L in " \
         "the browser and touch the knob or the pad.",
         "note: には 0 から 127 までの整数を渡してください（いまは 128）。例：on_midi(note: 36)。" \
         "番号は、ブラウザで L を押してからつまみやパッドに触ると分かります"],
      -> { by(:midi, note: :c4) } =>
        ["note: needs a whole number from 0 to 127, like by(:midi, note: 60). You gave :c4. To find the number, press L " \
         "in the browser and touch the knob or the pad.",
         "note: には 0 から 127 までの整数を渡してください（いまは :c4）。例：by(:midi, note: 60)。" \
         "番号は、ブラウザで L を押してからつまみやパッドに触ると分かります"],
      -> { by(:midi, cc: 21, channel: 0) } =>
        ["channel: needs a whole number from 1 to 16, like by(:midi, cc: 21, channel: 2). Leave it out to follow every " \
         "channel. You gave 0.",
         "channel: には 1 から 16 までの整数を渡してください（いまは 0）。例：by(:midi, cc: 21, " \
         "channel: 2)。書かなければ、どのチャンネルにもついていきます"],
      -> { on_midi(cc: 21, note: 36) } =>
        ["on_midi follows one thing at a time. You gave on_midi(cc: 21, note: 36). Write one of them, like on_midi(cc: 21)",
         "on_midi がついていけるのは1つだけです（いまは on_midi(cc: 21, note: 36)）。" \
         "どれか1つにしてください。例：on_midi(cc: 21)"],
      -> { by(:slider, :size, cc: 21) } =>
        ["cc:, note: and channel: say which knob or pad of a MIDI controller to follow, so they go with :midi, like " \
         "by(:midi, cc: 21). You gave by(:slider, :size, cc: 21).",
         "cc:・note:・channel: は、MIDI の機材のどのつまみやパッドかを書くものなので、:midi " \
         "と一緒に使います（いまは by(:slider, :size, cc: 21)）。例：by(:midi, cc: 21)"],
      -> { circle(on_midi(:clock)) } =>
        ["on_midi(:clock) is the beat of a DAW or a drum machine, so it goes after bpm: bpm on_midi(:clock). Then what " \
         "you write in beats follows it, like flower.pulse(beats: 1).",
         "on_midi(:clock) は DAW やドラムマシンの拍なので、bpm の後ろに書きます。例：bpm " \
         "on_midi(:clock)。すると、拍で書いた動き（flower.pulse(beats: 1) など）がそれに合います"],
      -> { Asobi::Reel.of(Array.new(33) { |i| dot.pulse.by(:midi, cc: i) }.to_art) } =>
        ["This picture follows 33 knobs, pads and keys over MIDI, more than the 32 asobi can follow. Use fewer, or give " \
         "one to several motions, like knob = by(:midi, cc: 21)",
         "この絵が使う MIDI のつまみ・パッド・鍵盤は 33 個で、32 個を超えています。" \
         "減らすか、1つをいくつもの動きに使ってください。例：knob = by(:midi, cc: 21)"]
    }.each do |action, (en, ja)|
      assert_equal en, assert_raises(ArgumentError) { action.call }.message
      in_language(:ja) { assert_equal ja, assert_raises(ArgumentError) { action.call }.message }
    end
  end

  # What a picture sends (DESIGN.md section 18: 教えるエラー).
  def test_osc_sending_errors_match_design
    dot = Asobi.circle(radius: 5)
    moment = ["sending sends a message each time a motion's loop starts, or each time a reaction happens, so write it right after " \
              "a motion word or a reaction word, like dot.pulse.when_clicked.sending(\"/note\", 60). A still picture, a picture " \
              "that follows a value (by), and a motion inside another motion's block (animate) have no such moment. To send a " \
              "value whenever it changes, use send_osc, like send_osc \"/cutoff\", by(:slider, :cutoff)",
              "sending は、動きの1周が始まるたび、または反応が起きるたびに送る言葉です。動きの言葉か反応の言葉のすぐ後ろに書いてください。" \
              "例：dot.pulse.when_clicked.sending(\"/note\", 60)。止まった絵、by で値に合わせた絵、ほかの動きのブロック（animate など）の" \
              "中の動きには、送る瞬間がありません。値が変わるたびに送るなら send_osc を使ってください。" \
              "例：send_osc \"/cutoff\", by(:slider, :cutoff)"]
    {
      -> { dot.sending("/a") } => moment,
      -> { dot.pulse.by(:mouse_x).sending("/a") } => moment,
      -> { dot.pulse.sending("/a").when_clicked } =>
        ["when_clicked decides when this motion plays, so its sending goes after when_clicked, not before it, " \
         "like dot.pulse.when_clicked.sending(\"/a\")",
         "この動きがいつ動くかは when_clicked が決めるので、sending は when_clicked の前ではなく後ろに書いてください。" \
         "例：dot.pulse.when_clicked.sending(\"/a\")"],
      -> { dot.flash.sending("/level", by(:music, :low)) } =>
        ["The sending of a motion that goes round by itself can send only numbers and texts that stay the same, and " \
         "by(:music, :low) changes. Use send_osc to send it whenever it changes, like send_osc \"/level\", by(:music, :low)",
         "くり返す動きの sending で送れるのは、変わらない数と文字だけです（by(:music, :low) は変わる値です）。" \
         "変わるたびに送る send_osc を使ってください。例：send_osc \"/level\", by(:music, :low)"],
      -> { Asobi.send_osc("/a", 5) } =>
        ["send_osc sends a value whenever it changes, so it needs one that changes, like " \
         "send_osc \"/cutoff\", by(:slider, :cutoff) * 70 + 60. You gave send_osc \"/a\", 5. To send something at a moment, " \
         "use sending, like dot.pulse.when_clicked.sending(\"/note\", 60)",
         "send_osc は、値が変わるたびに送る言葉です。変わる値を1つは書いてください（いまは send_osc \"/a\", 5）。" \
         "例：send_osc \"/cutoff\", by(:slider, :cutoff) * 70 + 60。決まったときに送るなら sending を使ってください。" \
         "例：dot.pulse.when_clicked.sending(\"/note\", 60)"],
      -> { dot.pulse.sending("/a", :b) } =>
        ["sending can send up to 8 things after the address, each a number (a whole one from -2147483648 to 2147483647) or a " \
         "text (up to 1000 bytes), like sending(\"/note\", 60, \"piano\"). You gave :b.",
         "sending でアドレスの後ろに書けるのは、数（整数は -2147483648 から 2147483647 まで）か文字（1000 バイトまで）が 8 個までです" \
         "（いまは :b）。例：sending(\"/note\", 60, \"piano\")"],
      -> { Asobi::Reel.of(Array.new(17) { |i| dot.pulse.sending("/a#{i}") }.to_art) } =>
        ["One picture can send up to 16 different messages, and up to 1000 a second from its loops. This one has 17 different " \
         "messages, and 17 a second from loops. Use one sending for a whole group, like " \
         "dots.flash(beats: 4).one_by_one.sending(\"/step\")",
         "1つの絵で送れるのは 16 種類まで、くり返す動きからは合わせて1秒に 1000 回までです（いまは 17 種類、くり返しは1秒に 17 回）。" \
         "集まりにまとめて1つの sending を書くと減らせます。例：dots.flash(beats: 4).one_by_one.sending(\"/step\")"]
    }.each do |action, (en, ja)|
      assert_equal en, assert_raises(ArgumentError) { action.call }.message
      in_language(:ja) { assert_equal ja, assert_raises(ArgumentError) { action.call }.message }
    end
    %i[sending_needs_moment sending_before_reaction value_in_loop send_osc_needs_value bad_osc_args too_many_sends].each do |key|
      assert Asobi::Messages::TEXTS.key?(key), key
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

  # An everyday number goes straight on; any other real number still counts
  # as one, and is read as a Float (Asobi::Check).
  def test_everyday_numbers_and_the_others
    check = Asobi::Check
    metres = Class.new(Numeric) do
      def finite? = true
      def to_f = 2.5
    end
    [0, -3, 2**70, 2.5, -0.0, 5e-324].each { |n| assert check.plain?(n) && check.number?(n), n.inspect }
    [1/3r, metres.new].each { |n| assert !check.plain?(n) && check.number?(n), n.inspect }
    assert_equal 2.5, check.number(metres.new, word: :move, name: :right, example: "")
    [Float::NAN, Float::INFINITY, -Float::INFINITY, Complex(0, 0), Complex(3, 0), nil, true, "3", :three, [], by(:slider, :size)].each do |n|
      refute check.plain?(n), n.inspect
      refute check.number?(n), n.inspect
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
