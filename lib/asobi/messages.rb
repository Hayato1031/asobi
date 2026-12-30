# frozen_string_literal: true

module Asobi
  # Every message a person might read, in English and Japanese.
  #
  # Errors are teachers: each one says what is wrong and shows a line of
  # code that would work. The language follows the computer (LC_ALL, then
  # LC_MESSAGES, then LANG) unless you choose one with Asobi.language = :ja.
  module Messages
    TEXTS = {
      not_art: {
        en: "%{thing} can't become a picture yet. Give its class a to_art method, like:  def to_art = circle(radius: 10)",
        ja: "%{thing} はまだ絵になれません。そのクラスに to_art を書いてください。例：def to_art = circle(radius: 10)"
      },
      to_art_loop: {
        en: "to_art of %{thing} never answered a picture. Make to_art return a picture, like:  def to_art = circle(radius: 10)",
        ja: "%{thing} の to_art が絵を返しませんでした。to_art では絵を返してください。例：def to_art = circle(radius: 10)"
      },
      need_number: {
        en: "%{word} needs a number for %{name}, like %{example}. You gave %{got}.",
        ja: "%{word} の %{name} には数を渡してください（いまは %{got}）。例：%{example}"
      },
      need_at_least: {
        en: "%{word} needs %{name} to be %{min} or more, like %{example}. You gave %{got}.",
        ja: "%{word} の %{name} には %{min} 以上の数を渡してください（いまは %{got}）。例：%{example}"
      },
      need_between: {
        en: "%{word} needs %{name} to be from %{min} to %{max}, like %{example}. You gave %{got}.",
        ja: "%{word} の %{name} には %{min} から %{max} までの数を渡してください（いまは %{got}）。例：%{example}"
      },
      need_whole: {
        en: "%{word} needs a whole number of %{name} (%{min} or more), like %{example}. You gave %{got}.",
        ja: "%{word} の %{name} には %{min} 以上の整数を渡してください（いまは %{got}）。例：%{example}"
      },
      need_whole_between: {
        en: "%{word} needs a whole number of %{name} from %{min} to %{max}, like %{example}. You gave %{got}.",
        ja: "%{word} の %{name} には %{min} から %{max} までの整数を渡してください（いまは %{got}）。例：%{example}"
      },
      bad_color: {
        en: "%{got} is not a colour asobi knows%{hint}. Use a CSS colour name or a colour code, like colored(:crimson) or colored(\"#ff0066\").",
        ja: "%{got} は知らない色です%{hint}。CSS の色の名前か色のコードを渡してください。例：colored(:crimson)、colored(\"#ff0066\")"
      },
      did_you_mean: {
        en: " (did you mean :%{name}?)",
        ja: "（:%{name} のことですか？）"
      },
      bad_point: {
        en: "path needs points as [x, y] pairs of numbers, like path([0, 0], [40, -30], [80, 0]). You gave %{got}.",
        ja: "path の点は数2つの組 [x, y] で渡してください（いまは %{got}）。例：path([0, 0], [40, -30], [80, 0])"
      },
      few_points: {
        en: "path needs at least 2 points, like path([0, 0], [40, -30]). You gave %{got}.",
        ja: "path には点を2つ以上渡してください（いまは %{got} 個）。例：path([0, 0], [40, -30])"
      },
      long_arc: {
        en: "arc can go round %{turns} times at most (%{degrees} degrees), like arc(from: 0, to: 360). " \
            "You gave from: %{from}, to: %{to}.",
        ja: "arc が回れるのは %{turns} 周（%{degrees} 度）までです（いまは from: %{from}, to: %{to}）。" \
            "例：arc(from: 0, to: 360)"
      },
      bad_area: {
        en: "scattered needs an area as a number or [width, height], like scattered(over: 200) or scattered(over: [300, 100]). You gave %{got}.",
        ja: "scattered の over には数か [横, 縦] を渡してください（いまは %{got}）。例：scattered(over: 200)、scattered(over: [300, 100])"
      },
      bad_seed: {
        en: "seed needs a whole number, like scattered(seed: 7). You gave %{got}.",
        ja: "seed には整数を渡してください（いまは %{got}）。例：scattered(seed: 7)"
      },
      bad_save: {
        en: "save can write %{kinds} files, like save(\"flower.svg\"). You gave %{got}.",
        ja: "save で書き出せるのは %{kinds} です（いまは %{got}）。例：save(\"flower.svg\")"
      },
      # (The website's pages that run sketches have no files of yours: site/playground/runner.rb.)
      image_in_playground: {
        en: "%{file} is not here (a link carries only the code). Drop it here, or choose it with “Choose file”. " \
            "Any other picture works too, like image(\"marbles.jpg\")",
        ja: "%{file} はここにありません（リンクに入るのはコードだけです）。ここにドロップするか、「ファイルを選ぶ」で選んでください。" \
            "別の写真でも動きます。例：image(\"marbles.jpg\")"
      },
      need_block: {
        en: "%{word} needs a block that changes one picture, like %{example}",
        ja: "%{word} には1つの絵を変えるブロックを付けてください。例：%{example}"
      },
      endless: {
        en: "%{got} never ends, so it can't become a picture. Give the range an end, like (1..10).to_art",
        ja: "%{got} は終わりがないので絵にできません。終わりのある範囲にしてください。例：(1..10).to_art"
      },
      long_range: {
        en: "%{got} is too long to become a picture: %{most} things at most. Give it a nearer end, like (1..10).to_art",
        ja: "%{got} は長すぎて絵にできません（%{most} 個までです）。もっと短い範囲にしてください。例：(1..10).to_art"
      },
      bad_paper: {
        en: "paper needs [width, height], like paper: [800, 800]. You gave %{got}.",
        ja: "paper には [横, 縦] を渡してください（いまは %{got}）。例：paper: [800, 800]"
      },
      bad_language: {
        en: "the language can be :en or :ja, like Asobi.language = :ja. You gave %{got}.",
        ja: "言語は :en か :ja を選んでください（いまは %{got}）。例：Asobi.language = :ja"
      },

      # Motion words: ease: and shift_color's colours (0.4.0, DESIGN.md
      # section 16: ease: and ⑤ の細部).
      bad_ease: {
        en: "%{word} can move with ease: %{names}, like %{example}. You gave %{got}%{hint}.",
        ja: "%{word} の ease: には %{names} のどれかを渡してください（いまは %{got}）%{hint}。例：%{example}"
      },
      colors_and_from_to: {
        en: "shift_color goes round the colours in the order you list them, so with three or more it takes no from: or to:. " \
            "List them all in order, like shift_color(:magenta, :cyan, :gold, every: 6)",
        ja: "shift_color は並べた順に色を巡るので、3色以上のときは from: と to: は書けません。色を全部、順に並べてください。" \
            "例：shift_color(:magenta, :cyan, :gold, every: 6)"
      },

      # Values, sliders and switches (0.4.0, DESIGN.md section 16: 値, トグル,
      # 上限 and ③ の細部). All of them are here, also those the reel
      # raises (too_many_sliders, too_many_toggles, svg_values).
      value_in_class: {
        en: "Inside a class that includes Asobi::Art, %{word} without a receiver is the picture's own reaction word, " \
            "so to_art would wait for itself. Write a value with Asobi. in front, and a reaction right after a " \
            "motion word, like %{example}",
        ja: "Asobi::Art を include したクラスの中では、受け手なしの %{word} はその絵自身の反応の言葉なので、" \
            "to_art が自分を待ち続けます。値は前に Asobi. を付けて、反応は動きの言葉のすぐ後ろに書いてください。例：%{example}"
      },
      # Sums with values (0.5.0, DESIGN.md section 18). %{value}, %{one} and
      # %{other} are the sketch's own values, and %{follow} the word that a
      # motion follows one with, so each example runs as it is.
      value_math: {
        en: "Only numbers go into a sum with a value, like circle(10 + %{value} * 40). You wrote %{got}.",
        ja: "値と計算できるのは数だけです（いまは %{got}）。例：circle(10 + %{value} * 40)"
      },
      two_values: {
        en: "One number can follow one value, and this sum has two: %{got}. Give each value a word of its own, " \
            "like circle(%{one} * 40).move(up: %{other} * 40)",
        ja: "1つの数が追える値は1つです（いまは %{got} に2つあります）。値ごとに言葉を分けてください。" \
            "例：circle(%{one} * 40).move(up: %{other} * 40)"
      },
      value_compared: {
        en: "%{value} changes in the browser while the picture plays, so Ruby can't compare it (max, min and sort " \
            "compare too) or turn it into one number: %{got}. To keep it within limits use clamp, " \
            "like %{value}.clamp(0.5, 1). To show something while it is high, like star.fade(from: 0, to: 1).%{follow}",
        ja: "%{value} は、絵が動いている間にブラウザの中で変わる値です。Ruby は比べたり（max・min・sort も比べる言葉です）、" \
            "いまの数を取り出したりできません（いまは %{got}）。範囲を決めるなら clamp を使います。例：%{value}.clamp(0.5, 1)。" \
            "値が大きい間だけ見せるなら、動きの後ろに by で付けます。例：star.fade(from: 0, to: 1).%{follow}"
      },
      value_in_math: {
        en: "by(...) is a number that keeps changing while the picture plays, so Ruby's own words, such as Math.sin, " \
            "can't take it. Work with + - * / **, abs and clamp, like circle(10 + by(:music, :low) * 40). " \
            "To go back and forth, use a word that moves with the clock (sway, animate).",
        ja: "by(…) の数は、絵が動いている間ずっと変わるので、Ruby の Math.sin などには渡せません。" \
            "計算に使えるのは + - * / ** と abs と clamp です。例：circle(10 + by(:music, :low) * 40)。" \
            "行ったり来たりさせるなら、時計で動く言葉（sway・animate）を使ってください。"
      },
      picture_in_math: {
        en: "A picture is not a number, also when it moves or reacts, so Ruby's own words, such as Math.sin, " \
            "can't take it. The time an animate block gets is a number, " \
            "like star.animate(2) { |s, t| s.move(up: Math.sin(t * 6.28) * 20) }",
        ja: "絵は（動く絵や、反応する絵も）数ではないので、Ruby の Math.sin などには渡せません。" \
            "animate のブロックが受け取る時間 t は数なので、計算に使えます。" \
            "例：star.animate(2) { |s, t| s.move(up: Math.sin(t * 6.28) * 20) }"
      },
      value_by_zero: {
        en: "%{got} divides by 0 when %{value} is %{v}, and nothing can be divided by 0. Add something so that it " \
            "never gets there, like 10 / (1 + %{value})",
        ja: "%{got} は、%{value} が %{v} のとき 0 で割ることになります。0 では割れないので、割るほうの数に足して " \
            "0 にならないようにしてください。例：10 / (1 + %{value})"
      },
      value_no_number: {
        en: "%{got} is no number when %{value} is %{v} (the root of a number below 0, or one too big to draw). " \
            "Keep it within limits first, like (%{value} - 0.5).clamp(0, 1) ** 0.5",
        ja: "%{got} は、%{value} が %{v} のとき数になりません（0 より小さい数の平方根か、大きすぎる数です）。" \
            "先に clamp で範囲を決めてください。例：(%{value} - 0.5).clamp(0, 1) ** 0.5"
      },
      value_clamp: {
        en: "clamp keeps a value from one number to another, the smaller one first, like (%{value} * 40).clamp(0, 30). " \
            "You wrote %{got}.",
        ja: "clamp には、いちばん小さい数といちばん大きい数を、この順に書いてください（いまは %{got}）。" \
            "例：(%{value} * 40).clamp(0, 30)"
      },
      value_too_long: {
        en: "This sum with %{value} has more than %{most} steps. (A loop that uses its own answer twice doubles it every " \
            "time.) Work out the numbers first and use the value once, like circle(10 + %{value} * 40)",
        ja: "%{value} の計算が長すぎます（%{most} 回までです。くり返しの中で自分の答えを2回使うと、毎回2倍に増えます）。" \
            "数だけを先に計算して、値は1回だけ使ってください。例：circle(10 + %{value} * 40)"
      },
      # A value where a word takes a number: each example is the sketch's own
      # sum, or made with its own values.
      two_values_in_word: {
        en: "One word can follow one value, and this %{word} has two: %{one} and %{other}. Give each a word of its own, " \
            "like rect(40, 40).scale(width: %{one}).scale(height: %{other})",
        ja: "1つの言葉が追える値は1つです（いまの %{word} には %{one} と %{other} の2つがあります）。" \
            "値ごとに言葉を分けてください。例：rect(40, 40).scale(width: %{one}).scale(height: %{other})"
      },
      value_out_of_range: {
        en: "When %{value} is %{v}, the %{name} of this %{word} is %{got}, and %{word} can't take that. Keep it within " \
            "limits with clamp, like %{example}",
        ja: "%{value} が %{v} のとき、この %{word} の %{name} は %{got} になり、使える範囲から外れます。" \
            "clamp で範囲を決めてください。例：%{example}"
      },
      value_not_picture: {
        en: "%{got} is a number that changes, not a picture. Write it where a picture word takes a number, like %{example}",
        ja: "%{got} は変わっていく数で、絵ではありません。絵の言葉が数を取る所に書いてください。例：%{example}"
      },
      value_not_color: {
        en: "%{word} needs a colour, and %{got} is a number. Turn it into a colour with hsl, " \
            "like star.colored(hsl(%{value} * 360, 90, 60))",
        ja: "%{word} には色を渡してください（%{got} は数です）。hsl で、値といっしょに変わる色を作れます。" \
            "例：star.colored(hsl(%{value} * 360, 90, 60))"
      },
      value_not_words: {
        en: "text writes words that stay the same, and %{got} is a number that changes in the browser. Let the words " \
            "follow it another way, like text(\"ruby\", size: 16 + %{value} * 40)",
        ja: "text が書くのは変わらない言葉です。%{got} はブラウザの中で変わる数なので、書けません。" \
            "大きさなどを値に合わせてください。例：text(\"ruby\", size: 16 + %{value} * 40)"
      },
      value_many_parts: {
        en: "More than %{most} parts of this picture follow a value, each with numbers of its own. In an animate block, " \
            "give the value the same numbers in every frame, like " \
            "star.animate(2) { |s, t| s.rotate(t * 72).scale(1 + %{value}) }",
        ja: "値を追う部品が %{most} 個を超えました（数が違うと、別の部品になります）。animate の中では、" \
            "値の付く数をどのコマでも同じにしてください。例：star.animate(2) { |s, t| s.rotate(t * 72).scale(1 + %{value}) }"
      },
      # A value where no word can follow one: how many, how long, the
      # background, the colours of shift_color, and any other number that
      # stays the same.
      value_count: {
        en: "How many there are is settled when Ruby makes the picture, so a value can't change it. You gave %{word} " \
            "%{got} for %{name}. To bring pictures in and out, fade them, like dots.fade(from: 0, to: 1).%{follow}",
        ja: "数を増やしたり減らしたりは、絵を作るとき（Ruby の側）に決まるので、値では変えられません" \
            "（いまは %{word} の %{name} が %{got}）。出したり消したりするなら、濃さを値に合わせます。" \
            "例：dots.fade(from: 0, to: 1).%{follow}"
      },
      value_time: {
        en: "How long a motion takes is settled when Ruby makes the picture, so a value can't change it. You gave " \
            "%{word} %{got} for %{name}. Let the value move the motion itself, like star.spin.%{follow}",
        ja: "動きの1回の長さは、絵を作るとき（Ruby の側）に決まるので、値では変えられません" \
            "（いまは %{word} の %{name} が %{got}）。動きそのものを、値で進めてください。例：star.spin.%{follow}"
      },
      value_in_background: {
        en: "The background keeps one colour while the picture plays, so a value can't change it (on: %{got}). " \
            "Put a big rectangle behind the picture and colour that, like show rect(400, 300).colored(%{color}) + flower",
        ja: "背景は、絵が動いている間ずっと同じ色なので、値では変えられません（いまは on: %{got}）。" \
            "絵の後ろに大きな四角を置いて、その色を変えてください。例：show rect(400, 300).colored(%{color}) + flower"
      },
      value_in_shift: {
        en: "The colours of shift_color stay the same while the picture plays. You gave %{got}. Let the value move " \
            "the picture from one colour to the next, like star.shift_color(:navy, :gold).%{follow}",
        ja: "shift_color には、動いている間に変わらない色を渡してください（いまは %{got}）。" \
            "色の移り変わりを、値で進められます。例：star.shift_color(:navy, :gold).%{follow}"
      },
      value_as_number: {
        en: "%{word} needs a number for %{name} that stays the same. You gave %{got}, which changes while the picture " \
            "plays. Let a value move a motion with by, like flower.pulse(to: 3).%{follow}, or write it where a " \
            "picture word takes a number, like flower.scale(1 + %{value})",
        ja: "%{word} の %{name} には、変わらない数を渡してください（いまの %{got} は、動いている間に変わる値です）。" \
            "動きを値で進めるなら、後ろに by で付けます。例：flower.pulse(to: 3).%{follow}。" \
            "大きさや場所などには、値をそのまま書けます。例：flower.scale(1 + %{value})"
      },
      by_no_block: {
        en: "by takes no block. Use what it answers instead, like %{example}",
        ja: "by にブロックは付けられません。by(…) が返すものを、そのまま使ってください。例：%{example}"
      },
      slider_needs_name: {
        en: "A slider needs a name, which is also its label, like by(:slider, :size). You gave %{got}.",
        ja: "つまみには名前を付けてください。名前がそのままラベルになります（いまは %{got}）。例：by(:slider, :size)"
      },
      bad_slider_name: {
        en: "A slider's name starts with a letter and has up to 32 letters, digits, spaces, _ or -, " \
            "like by(:slider, :size) or by(:slider, \"trail length\"). You gave %{got}.",
        ja: "つまみの名前は文字で始め、文字・数字・空白・_・- で 32 字までにしてください（いまは %{got}）。" \
            "例：by(:slider, :size)、by(:slider, :大きさ)"
      },
      bad_start: {
        en: "start: is where a slider starts, a number from 0 to 1, like by(:slider, :size, start: 0.5). You gave %{got}.",
        ja: "start: には、つまみの始まりの場所を 0 から 1 までの数で書いてください（いまは %{got}）。" \
            "例：by(:slider, :size, start: 0.5)"
      },
      start_differs: {
        en: "The slider %{name} starts at %{one} in one place and at %{other} in another, and a slider has one start. " \
            "Make it once and use it again, like knob = by(:slider, %{name}, start: %{other})",
        ja: "つまみ %{name} の始まりが、%{one} と %{other} の2つあります。1つのつまみの始まりは1つです。" \
            "1回だけ作って使い回してください。例：knob = by(:slider, %{name}, start: %{other})"
      },
      too_many_sliders: {
        en: "This picture has %{count} sliders, more than the 16 asobi can show. Use fewer, " \
            "or give one slider to several motions, like knob = by(:slider, :size)",
        ja: "この絵のつまみは %{count} 個で、出せる 16 個を超えています。減らすか、1つのつまみをいくつもの動きに" \
            "使ってください。例：knob = by(:slider, :size)"
      },
      too_many_toggles: {
        en: "This picture switches with %{count} keys and pads (toggle: true), more than the 16 asobi can keep. " \
            "Use fewer: one can switch many motions, like [flower.spin, dot.pulse].to_art.when_pressed(\"1\", toggle: true)",
        ja: "この絵で toggle: true に使うキーとパッドは %{count} 個で、16 個を超えています。減らしてください。" \
            "1つでいくつもの動きを入・切できます。例：[flower.spin, dot.pulse].to_art.when_pressed(\"1\", toggle: true)"
      },
      bad_toggle: {
        en: "toggle: can be true or false (true: each press switches it on or off), " \
            "like flower.spin.when_pressed(\"1\", toggle: true). You gave %{got}.",
        ja: "toggle: には true か false を渡してください（いまは %{got}）。true にすると、押すたびに入・切が変わります。" \
            "例：flower.spin.when_pressed(\"1\", toggle: true)"
      },
      value_needs_key: {
        en: "when_pressed needs its key here (as a value, or with toggle: true), " \
            "like when_pressed(\"1\") or flower.spin.when_pressed(\"1\", toggle: true).",
        ja: "値として使う when_pressed と、toggle: true の when_pressed には、キーを書いてください。" \
            "例：when_pressed(\"1\")、flower.spin.when_pressed(\"1\", toggle: true)"
      },
      toggle_not_here: {
        en: "%{word} has no toggle:. To switch a motion on and off, use when_pressed or when_clicked, " \
            "like flower.spin.when_clicked(toggle: true).",
        ja: "%{word} には toggle: はありません。押して入・切にするときは when_pressed か when_clicked を使います。" \
            "例：flower.spin.when_clicked(toggle: true)"
      },
      svg_values: {
        en: "Sliders, switches (toggle: true), the bands of a sound (bands:), values from when_pressed and on_beat, " \
            "numbers and sums that follow a value (circle(10 + by(:mouse_x) * 40)), " \
            "beats from outside (bpm on_osc(\"/beat\")), " \
            "OSC (by(:osc, ...), on_osc) and MIDI (by(:midi, ...), on_midi) play only on the Canvas renderer. Leave out renderer: :svg, like show flower",
        ja: "つまみ・入切（toggle: true）・音の帯（bands:）・when_pressed と on_beat の値・" \
            "値に合わせて変わる数と計算（circle(10 + by(:mouse_x) * 40)）・外から来る拍（bpm on_osc(\"/beat\")）・" \
            "OSC（by(:osc, ...)・on_osc）・MIDI（by(:midi, ...)・on_midi）は Canvas でだけ動きます。renderer: :svg を外してください。例：show flower"
      },
      bands_on_motion: {
        en: "bands: makes a list of values, one for each band, so it can't move one motion. " \
            "Make the list and give each bar its band, like by(:music, bands: 32).map { |band| bar.by(band) }",
        ja: "bands: は帯ごとの値の並びを作るので、1つの動きには付けられません。" \
            "並びを作ってから棒ごとに帯を渡してください。例：by(:music, bands: 32).map { |band| bar.by(band) }"
      },
      bands_differ: {
        en: "This picture listens in %{a} bands and in %{b} bands; one picture uses one number of bands. " \
            "Make the bands once and use them again, like bands = by(:music, bands: 32)",
        ja: "この絵は %{a} 本の帯と %{b} 本の帯を使っています。1つの絵の帯の数は1つです。" \
            "帯を1回作って使い回してください。例：bands = by(:music, bands: 32)"
      },
      bands_need_sound: {
        en: "bands: splits a sound into bands, so it goes with :mic or :music alone, like by(:music, bands: 32). " \
            "You gave %{got}.",
        ja: "bands: は音を帯に分けるので、:mic か :music だけと一緒に書きます（いまは %{got}）。" \
            "例：by(:music, bands: 32)"
      },

      # OSC (0.4.1, DESIGN.md section 17: 書き方 and 教えるエラー). The
      # reel raises too_many_osc.
      osc_needs_address: {
        en: "%{word} needs the OSC address it listens to, in quotes and starting with / (the address the sender " \
            "sends to), like %{example}",
        ja: "%{word} には、聞く OSC のアドレスを / で始まる文字列で書いてください（送り手が送る先のアドレスです）。" \
            "例：%{example}"
      },
      bad_osc_address: {
        en: "An OSC address is text that starts with / and has only letters, digits, _, -, . and /, " \
            "up to 64 characters, like %{example}. You gave %{got}.",
        ja: "OSC のアドレスは、/ で始まり、英数字と _ - . / だけの 64 字までの文字列です（いまは %{got}）。" \
            "例：%{example}"
      },
      bad_osc_range: {
        en: "in: is the range the sender's numbers move in, from one number to another (both ends written, " \
            "neither infinite), like %{example}. You gave %{got} for in:.",
        ja: "in: には、送り手の数が動く範囲を「数..別の数」で書いてください。両端とも有限の数です（いまは in: %{got}）。" \
            "例：%{example}"
      },
      in_only_osc: {
        en: "in: goes inside by(:osc, ...), after the address: it says the range the numbers an OSC sender sends " \
            "move in, like by(:osc, \"/note\", in: 0..127). You gave %{got}.",
        ja: "in: は by(:osc, ...) の中、アドレスの後ろに書きます。OSC の送り手が送る数の範囲を書くものです" \
            "（いまは %{got}）。例：by(:osc, \"/note\", in: 0..127)"
      },
      too_many_osc: {
        en: "This picture listens to %{count} OSC addresses, more than the 16 asobi can follow. Use fewer, " \
            "or give one address to several motions, like bass = by(:osc, \"/bass\")",
        ja: "この絵が聞く OSC のアドレスは %{count} 個で、16 個を超えています。減らすか、1つのアドレスをいくつもの動きに" \
            "使ってください。例：bass = by(:osc, \"/bass\")"
      },

      # Screen effects (0.4.0, DESIGN.md section 16: 画面効果 and ④ の細部).
      screen_strength: {
        en: "%{name}: can be true, a number from 0 to 1, or a value (a slider, a key, a beat ...), " \
            "like show flower, %{name}: 0.5 or show flower, %{name}: by(:slider, :%{name}). You gave %{got}.",
        ja: "%{name}: には true、0 から 1 までの数、値（つまみ・キー・拍など）のどれかを渡してください（いまは %{got}）。" \
            "例：show flower, %{name}: 0.5、show flower, %{name}: by(:slider, :%{name})"
      },
      screen_bands: {
        en: "%{name}: follows one value, not the bands of a sound (%{got}). Give it one value, " \
            "like show flower, %{name}: by(:music, :low).",
        ja: "%{name}: は音の帯ではなく、値を1つ渡してください（いまは %{got}）。" \
            "例：show flower, %{name}: by(:music, :low)"
      },
      svg_screen: {
        en: "Screen effects (crt:, chromatic:, glitch:, pixelated:, feedback:) play only on the Canvas renderer, " \
            "never in an .svg file. Leave out renderer: :svg, or the effect, like show flower, crt: true",
        ja: "画面効果（crt:・chromatic:・glitch:・pixelated:・feedback:）は Canvas でだけ効き、.svg には入りません。" \
            "renderer: :svg か効果を外してください。例：show flower, crt: true"
      },
      svg_file_screen: {
        en: "Screen effects (crt:, chromatic:, glitch:, pixelated:, feedback:) never go into SVG. " \
            "Save an .html to keep them, or leave the effect out, like flower.save(\"flower.html\", crt: true)",
        ja: "画面効果（crt:・chromatic:・glitch:・pixelated:・feedback:）は SVG には入りません。" \
            "効果ごと残すなら .html で保存するか、効果を外してください。例：flower.save(\"flower.html\", crt: true)"
      }
    }

    LANGUAGES = %i[en ja].freeze

    module_function

    # The language chosen with Asobi.language=, or else the computer's.
    def language = @language || detect

    def language=(value)
      if value.nil?
        @language = nil
        return
      end
      lang = value.to_s.downcase[0, 2].to_sym if value.respond_to?(:to_s)
      raise ArgumentError, text(:bad_language, got: value.inspect) unless LANGUAGES.include?(lang)

      @language = lang
    end

    # LC_ALL wins over LC_MESSAGES, which wins over LANG; the first one that
    # is set decides.
    def detect(env = ENV)
      setting = %w[LC_ALL LC_MESSAGES LANG].map { env[_1] }.find { _1 && !_1.empty? }
      setting.to_s.downcase.start_with?("ja") ? :ja : :en
    end

    # Other files bring their own messages:
    #   Asobi::Messages.add(:need_motion, en: "...", ja: "...")
    def add(key, en:, ja:)
      TEXTS[key] = { en:, ja: }
    end

    def text(key, **vars)
      table = TEXTS.fetch(key)
      format(table.fetch(language), **vars)
    end

    # An exception carrying a message in the current language. It keeps its
    # key and what was put into it (about), for whoever says more about the
    # same mistake (a value's part: ValuePart::Step#explained).
    def error(klass, key, **vars) = klass.new(text(key, **vars)).tap { _1.instance_variable_set(:@asobi, [key, vars]) }

    # [key, vars] of an exception that error made, nil for any other.
    def about(exception) = exception.instance_variable_get(:@asobi)
  end

  def self.language = Messages.language
  def self.language=(value)
    Messages.language = value
  end

  # Checks for numbers given to the words. Each answers the value as a Float
  # (or Integer for whole) or raises a teaching error. A value
  # (by(:slider, :size) ...) is no such number: a word that can follow one
  # asks for it before it comes here. What it is told then depends on what
  # the number is +of+, how many (:count) or how long (:time); any other is
  # :value_as_number (DESIGN.md section 18).
  module Check
    # The most of each thing in one picture: far more than anybody draws. A
    # slip of the keyboard, or a sum that came out as 1e300, is told so at
    # once, before it fills the computer's memory (DESIGN.md section 18).
    MOST_PICTURES = 1_000_000 # repeat, a * n, the things in a range
    MOST_CORNERS = 100_000    # polygon, star
    MOST_PARTS = 10_000       # kaleidoscope, trail, wave
    MOST_DEGREES = 360_000    # arc: 1,000 times round

    # What a value is told where Ruby has to know the number.
    SETTLED = { count: :value_count, time: :value_time }.freeze

    module_function

    # An everyday number: a finite Integer or Float, nearly always what
    # comes. The words ask this first and then go straight on. Whatever else
    # comes (a Rational, a BigDecimal, a number class of your own, a value, a
    # mistake) goes through number, which reads it or teaches.
    def plain?(value) = value.is_a?(Float) ? value.finite? : value.is_a?(Integer)

    def number?(value) = plain?(value) || (value.is_a?(Numeric) && value.real? && value.finite?)

    def number(value, word:, name:, example:, min: nil, max: nil, of: nil)
      raise not_a_number(value, word, name, example, of) unless number?(value)

      if min && max && !(min <= value && value <= max)
        raise Messages.error(ArgumentError, :need_between, min:, max: commas(max), **talk(value, word, name, example))
      end
      if min && value < min
        raise Messages.error(ArgumentError, :need_at_least, min:, **talk(value, word, name, example))
      end

      value.to_f
    end

    def whole(value, word:, name:, example:, min: 0, max: nil, of: :count)
      ok = number?(value) && value == value.round && value >= min
      unless ok
        raise not_a_number(value, word, name, example, of) if Value.number?(value)

        raise Messages.error(ArgumentError, :need_whole, min:, **talk(value, word, name, example))
      end
      if max && value > max
        raise Messages.error(ArgumentError, :need_whole_between, min:, max: commas(max), **talk(value, word, name, example))
      end

      value.round
    end

    # A whole number as people write it: 1000000 is "1,000,000".
    def commas(number) = number.is_a?(Integer) ? number.to_s.gsub(/(?<=\d)(?=(\d{3})+\z)/, ",") : number

    def talk(value, word, name, example) = { word:, name:, example:, got: shown(value) }

    # +thing+ as a message shows it: as Ruby does, but a value, also one in an
    # Array, as the sketch has it (by(:music, :low) * 10), and a picture by
    # that name alone (Ruby writes out all that is in it). An Array inside
    # itself, or three deep (+around+: the ones it is in), is only [...].
    def shown(thing, around = [])
      return thing.code if thing.is_a?(Value)
      return a_picture if Art === thing
      return thing.inspect unless thing.is_a?(Array) && thing.any? { Value === _1 || Art === _1 || Array === _1 }
      return "[...]" if around.size > 2 || around.any? { _1.equal?(thing) }

      "[#{thing.first(8).map { shown(_1, [*around, thing]) }.join(", ")}#{", ..." if thing.size > 8}]"
    end

    def a_picture = Messages.language == :ja ? "絵" : "a picture"

    # The error for +value+, which is no number: :need_number, or for a value
    # that is one while the picture plays what SETTLED says (+of+: see above).
    def not_a_number(value, word, name, example, of = nil)
      return Messages.error(TypeError, :need_number, **talk(value, word, name, example)) unless Value.number?(value)

      Messages.error(TypeError, SETTLED.fetch(of, :value_as_number), word:, name:, got: value.code, value: value.bare.code,
                                                                     follow: value.bare.follow)
    end
  end
end
