# frozen_string_literal: true

require_relative "messages"

module Asobi
  # What a line that is written wrongly is told (0.6.0). A wrong value meets a
  # word of asobi, which teaches by itself; a wrong way of writing never gets
  # that far, and Ruby alone answers: "wrong number of arguments (given 3,
  # expected 0..1)", "unknown keyword: :speed", "undefined method 'in_row' for
  # an instance of Array". The hint here says it in the words of asobi, with a
  # line that works. It is asked for where the ones of Retired are (sketch.rb),
  # and only once there is an error, so a sketch that is right pays nothing.
  #
  # It keeps to what is surely about asobi: a word of asobi called from
  # outside asobi, and names on their own in a sketch (home?). The errors of
  # other libraries and of your own methods stay as they are.
  module Writing
    # ---- the words, each in a line that works -----------------------------

    # The words written on their own.
    ALONE = {
      circle: "circle(20)", ellipse: "ellipse(40, 20)", rect: "rect(40, 20)", square: "square(20)",
      triangle: "triangle(20)", polygon: "polygon(6, 20)", star: "star(5, 20)", line: "line(40)",
      text: 'text("hello")', path: "path([0, 0], [40, -30], [80, 0])", arc: "arc(20)", wave: "wave(100, 10, 3)",
      ring: "ring(20, 4)", heart: "heart(20)", petal: "petal(20, 10)", space: "space(10, 20)", nothing: "nothing",
      image: 'image("cat.jpg")', hsl: "circle.colored(hsl(200, 70, 50))", noise: "circle(noise(0.5) * 40)",
      bpm: "bpm 120", beats: "star.spin(every: beats(4))", beat: "star.spin(every: beat)",
      show: "show circle", play: 'play "song.mp3"', send_osc: 'send_osc "/size", by(:mouse_x)'
    }.freeze
    SHAPES = (ALONE.keys.take_while { _1 != :hsl } - [:nothing]).freeze

    # The words written after a picture, with a dot.
    AFTER = {
      on: "circle.on(square)", under: "circle.under(square)", beside: "circle.beside(square)", above: "circle.above(square)",
      repeat: "circle.repeat(5)", move: "circle.move(right: 10)", rotate: "star.rotate(45)", scale: "circle.scale(2)",
      mirror: "heart.mirror", flip: "heart.flip", colored: "circle.colored(:red)", outlined: "circle.outlined(:red)",
      stroke: "circle.stroke(:red)", opacity: "circle.opacity(0.5)", glowing: "circle.glowing(8)", blurred: "circle.blurred(3)",
      blended: "circle.blended(:screen)", shadowed: "circle.shadowed(4)", clipped_by: "square.clipped_by(circle(8))",
      kaleidoscope: "star.move(right: 10).kaleidoscope(6)",
      in_row: "circle.repeat(5).in_row(5)", in_column: "circle.repeat(5).in_column(5)", in_grid: "circle.repeat(6).in_grid(3)",
      in_ring: "circle.repeat(6).in_ring(40)", in_fan: "petal.repeat(8).in_fan", in_spiral: "circle.repeat(20).in_spiral(20)",
      scattered: "circle.repeat(20).scattered(200)",
      change_each: "circle.repeat(5).change_each { |picture, t| picture.scale(1 + t) }.in_row",
      spin: "star.spin(2)", pulse: "circle.pulse(2)", sway: "star.sway(2)", orbit: "circle.orbit(40)", fade: "circle.fade(2)",
      flash: "circle.flash(0.5)", bounce: "circle.bounce(20)", drift: "circle.drift(50)", shift_color: "circle.shift_color(:red, :blue)",
      animate: "circle.animate(2) { |picture, t| picture.move(right: t * 100) }",
      one_by_one: "circle.repeat(5).in_row.pulse.one_by_one(0.2)", trail: "circle.orbit(40).trail(5)", at: "star.spin.at(0.5)",
      when_clicked: "circle.pulse.when_clicked", when_hovered: "circle.pulse.when_hovered", while_hovered: "circle.pulse.while_hovered",
      when_pressed: 'circle.pulse.when_pressed("a")', on_beat: "circle.pulse.on_beat(:music)", on_osc: 'circle.pulse.on_osc("/kick")',
      on_midi: "circle.pulse.on_midi(note: 36)", by: "circle.pulse.by(:mouse_x)",
      sounding: "circle.pulse.when_clicked.sounding(:kick)", sending: 'circle.pulse.when_clicked.sending("/kick")',
      save: 'circle.save("circle.svg")', to_svg: "circle.to_svg", to_art: "[circle, square].to_art",
      width: "circle.width", height: "circle.height", bounds: "circle.bounds"
    }.freeze
    LINES = { **ALONE, **AFTER }.freeze
    ARRANGING = %i[in_row in_column in_grid in_ring in_fan in_spiral scattered].freeze

    # The ones that need nothing in their ( ).
    PLAIN = (ARRANGING + %i[repeat rotate scale mirror flip outlined stroke opacity glowing blurred blended shadowed kaleidoscope
                            spin pulse sway orbit fade flash bounce drift shift_color when_clicked when_hovered while_hovered]).freeze

    # What each named number is in an example.
    SAMPLES = {
      radius: "20", width: "40", height: "20", size: "20", length: "60", points: "6", inner: "8", sides: "6", waves: "3",
      thickness: "4", font: '"serif"', weight: ":bold", closed: "true", smooth: "true", from: "0", to: "1", seed: "7", loop: "0.5",
      right: "50", left: "50", up: "50", down: "50", around: ":bottom", times: "5", gap: "5", align: ":bottom", columns: "3",
      facing_out: "true", over: "180", spacing: "20", every: "2", beats: "2", ease: ":bounce", clockwise: "false", by: "30",
      all: "true", angle: "45", color: ":red", amount: "3", blur: "3", opacity: "0.5", slices: "6", mirror: "false", count: "5",
      toggle: "true", channel: "2", note: "36", cc: "21", start: "0.5", in: "0..127", as: "star", volume: "0.5",
      paper: "[800, 800]", grain: "true", controls: "false", feedback: "true", pixelated: "true", glitch: "true",
      chromatic: "true", crt: "true"
    }.freeze

    # The same where a word means something of its own by the name.
    OWN_SAMPLES = {
      scale: { width: "2", height: "2", from: ":bottom" }, pulse: { width: "1.5", height: "1.5", to: "1.5", from: ":bottom" },
      outlined: { width: "2" }, stroke: { width: "2" }, arc: { from: "90", to: "270" }, orbit: { radius: "40" },
      colored: { from: ":red", to: ":blue", around: "true" }, shift_color: { from: ":red", to: ":blue" }, in_ring: { radius: "40" },
      in_column: { align: ":left" }, text: { spacing: "4" }, above: { align: ":left" }, one_by_one: { gap: "0.2" }, trail: { gap: "0.1" },
      scattered: { over: "200" }, show: { on: ":black" }, save: { on: ":black" }, to_svg: { on: ":black" }
    }.freeze

    # Where a name makes a line of its own.
    NAMED_LINES = {
      bpm: { start: 'bpm on_osc("/beat"), start: 128' },
      by: { start: "circle.pulse.by(:slider, :size, start: 0.5)", in: 'circle.pulse.by(:osc, "/size", in: 0..127)',
            bands: "by(:music, bands: 8).map { |band| circle.pulse.by(band) }.to_art.in_row",
            cc: "circle.pulse.by(:midi, cc: 21)", note: "circle.pulse.by(:midi, note: 36)",
            channel: "circle.pulse.by(:midi, cc: 21, channel: 2)" },
      on_midi: { note: "circle.pulse.on_midi(note: 36)", cc: "circle.pulse.on_midi(cc: 21)",
                 channel: "circle.pulse.on_midi(note: 36, channel: 2)", toggle: "circle.pulse.on_midi(note: 36, toggle: true)" }
    }.freeze

    # The words whose line keeps what is in its ( ) when a name joins it.
    KEPT = %i[text image path beside above colored shift_color when_pressed on_midi show save play].freeze

    # Names that are there only to say that they do not go there, or that a
    # beginner has no use for.
    HIDDEN = { by: %i[toggle], when_hovered: %i[toggle], while_hovered: %i[toggle], on_beat: %i[toggle], on_osc: %i[toggle],
               show: %i[renderer], to_art: %i[as] }.freeze

    # ---- what to write instead ---------------------------------------------

    # The middle of a message: [English, Japanese]. An example follows.
    INSTEAD = {
      plain: ["Write it", ""],
      use: ["Use %{right}", "かわりに %{right} を使います。"],
      list: ["It takes %{right}", "使えるのは %{right} です。"],
      seconds: ["Use every: for how many seconds one round takes (beats: counts them in beats)",
                "かわりに every: に 1 回の秒数を書きます（拍で数えるなら beats:）。"],
      speed: ["Use every: for how many seconds one round takes, less is faster (beats: counts them in beats)",
              "かわりに every: に 1 回の秒数を書きます（小さいほど速い。拍で数えるなら beats:）。"],
      place: ["Where it goes comes after it, with move", "場所は後ろに move で書きます。"],
      moves: ["Say where a picture goes with move, from the middle", "場所は、真ん中からどれだけ動かすかを move で書きます。"],
      color: ["Its colour comes after it, with colored", "色は後ろに colored で付けます。"],
      bare_color: ["Write the colour without a name", "色は、名前を付けずにそのまま書きます。"],
      bare_times: ["Write how many times bigger without a name", "何倍かは、名前を付けずにそのまま書きます。"],
      bare_number: ["Write the number without a name", "数は、名前を付けずにそのまま書きます。"],
      on_show: ["It goes on the show line, after a comma", "これは show の行に、カンマ（,）のあとに書きます。"],
      ground: ["The colour behind the picture goes on the show line, with on:", "背景の色は show の行に on: で書きます。"],
      clear: ["To see through it, write opacity after it", "透け具合は後ろに opacity で付けます。"],
      outline: ["Its line comes after it, with outlined", "線は後ろに outlined で付けます。"],
      only_line: ["For a line with nothing inside, use outlined", "中を塗らずに線だけにするなら outlined です。"],
      no_line: ["Shapes have no line around them to begin with, so take that out and just show them",
                "形には、はじめから線がありません。その行は消して大丈夫です。"],
      turned: ["To turn it, write rotate after it", "向きは後ろに rotate で付けます。"],
      two_sizes: ["To stretch it, name the width and the height", "横と縦を別々に変えるなら、width: と height: を書きます。"],
      still: ["It makes a still picture. To keep it moving, use a motion word", "これは止まった絵の言葉です。動かし続けるなら、動きの言葉を使います。"],
      one_by_one: ["To start them one after another, write one_by_one after the motion",
                   "1 つずつずらすなら、動きの後ろに one_by_one を付けます。"],
      how_many: ["How many there are is said before it, with repeat", "いくつ並べるかは、前に repeat で書きます。"],
      rows: ["It takes how many go side by side. How many there are in all is said before it, with repeat",
             "決めるのは横に並べる数だけです。全部の数は、前に repeat で書きます。"],
      grid: ["To line them up in rows and columns, write in_grid after it", "縦横に並べるなら、後ろに in_grid を付けます。"],
      points: ["To join points, use path", "点と点を結ぶなら path を使います。"],
      stack: ["Put one on the other with +, or side by side with beside", "重ねるなら +、横に並べるなら beside でつなぎます。"],
      thickness: ["How thick the line is goes with width:", "線の太さは width: で書きます。"],
      thick_line: ["How thick it is comes after it, with stroke", "線の太さは後ろに stroke で付けます。"],
      text: ["Its size has a name, and where it goes comes after it, with move", "大きさは size: で、場所は後ろに move で書きます。"],
      named: ["The other numbers have names", "ほかの数には名前を付けます。"],
      fits: ["The picture fits the screen by itself. To set the size of the paper, write paper: on the show line",
             "絵は画面に合わせて出ます。紙の大きさを決めるなら、show の行に paper: で書きます。"],
      shows: ["Show a picture with show, and move it with words such as spin", "絵を見せるのは show、動かすのは spin などの動きの言葉です。"],
      frames: ["There are no frames to count. A motion word takes seconds", "コマ数は決めなくて大丈夫です。動きの言葉に秒数を書きます。"],
      time: ["The time comes into the block of animate, as t from 0 to 1", "時間は、animate のブロックに t として入ってきます（0 から 1）。"],
      middle: ["The middle is 0, so no sum with the size of the screen is needed", "真ん中が 0 なので、画面の大きさを使った計算は要りません。"],
      random: ["Ruby makes random numbers with rand", "でたらめな数は rand で作ります。"],
      each_own: ["Move and turn each picture with words after it", "動かしたり回したりする言葉は、絵ごとに後ろへ付けます。"],
      mouse: ["A motion follows the mouse with by", "マウスに合わせるなら、動きの後ろに by を付けます。"],
      click: ["For a click, write when_clicked after a motion word", "クリックで動かすなら、動きの言葉の後ろに when_clicked を付けます。"],
      hover: ["For the mouse over it, write when_hovered after a motion word", "マウスを重ねて動かすなら、動きの言葉の後ろに when_hovered を付けます。"],
      key: ["For a key, write when_pressed after a motion word", "キーで動かすなら、動きの言葉の後ろに when_pressed を付けます。"],
      sound: ["For a sound, write on_beat after a motion word", "音に合わせるなら、動きの言葉の後ろに on_beat を付けます。"],
      loops: ["Motion words go round and round by themselves", "動きの言葉は、書くだけでずっとくり返します。"],
      sonic_pi: ["Sonic Pi makes the sound, and asobi listens to it with on_osc", "音は Sonic Pi で鳴らし、asobi は on_osc でそれを聞きます。"],
      motion_speed: ["How fast it moves goes into the motion word, in seconds", "速さは、動きの言葉に秒数で書きます。"]
    }.freeze

    # How many a word takes, where more were given: [English, Japanese, what
    # to write instead, an example (else the word's line)].
    TAKES = {
      circle: ["one number, its radius", "半径 1 つ", :place, "circle(20).move(right: 100, down: 100)"],
      ellipse: ["two numbers, its width and its height", "横と縦の長さ 2 つ", :place, "ellipse(40, 20).move(right: 100, down: 100)"],
      rect: ["two numbers, its width and its height", "横と縦の長さ 2 つ", :place, "rect(40, 20).move(right: 100, down: 100)"],
      square: ["one number, how long a side is", "辺の長さ 1 つ", :place, "square(20).move(right: 100, down: 100)"],
      triangle: ["one number, its size", "大きさ 1 つ", :points, "path([0, 0], [40, 0], [20, -30], closed: true)"],
      polygon: ["two numbers, how many corners and its radius", "角の数と半径の 2 つ", :place, "polygon(6, 20).move(right: 100, down: 100)"],
      star: ["two numbers, how many points and its radius", "とがりの数と半径の 2 つ", :place, "star(5, 20).move(right: 100, down: 100)"],
      line: ["one number, its length", "長さ 1 つ", :points, "path([0, 0], [100, 100])"],
      text: ["one text", "文字 1 つ", :text, 'text("hello", size: 20).move(right: 100)'],
      arc: ["one number, its radius", "半径 1 つ", :named, "arc(20, from: 0, to: 180)"],
      wave: ["three numbers, its length, its height and how many waves", "長さ・高さ・波の数の 3 つ", :place, "wave(100, 10, 3).move(down: 50)"],
      ring: ["two numbers, its radius and how thick it is", "半径と太さの 2 つ", :place, "ring(20, 4).move(right: 100, down: 100)"],
      heart: ["one number, its size", "大きさ 1 つ", :place, "heart(20).move(right: 100, down: 100)"],
      petal: ["two numbers, its length and its width", "長さと幅の 2 つ", :place, "petal(20, 10).move(right: 100, down: 100)"],
      space: ["two numbers, its width and its height", "横と縦の長さ 2 つ"],
      image: ["the name of the file and one number, its size", "ファイルの名前と大きさの 2 つ", :place, 'image("cat.jpg", 100).move(right: 100, down: 100)'],
      hsl: ["three numbers, the hue, how strong and how light", "色合い・あざやかさ・明るさの 3 つ"],
      noise: ["three numbers", "数 3 つまで"],
      bpm: ["one number, the beats in a minute", "拍の数 1 つ（1 分あたり）"],
      beats: ["one number, how many beats", "拍の数 1 つ"], beat: ["one number, how many beats", "拍の数 1 つ"],
      show: ["one picture", "絵 1 つ", :stack, ["show circle + square", "show circle.beside(square)"]],
      play: ["the name of one song file", "曲のファイルの名前 1 つ"],
      on: ["one picture", "絵 1 つ"], under: ["one picture", "絵 1 つ"],
      beside: ["one picture", "絵 1 つ", :plain, "circle.beside(square).beside(star)"],
      above: ["one picture", "絵 1 つ", :plain, "circle.above(square).above(star)"],
      repeat: ["one number, how many times", "くり返す回数 1 つ", :grid, "circle.repeat(15).in_grid(5)"],
      move: ["", ""],
      rotate: ["one number, the angle", "角度 1 つ"],
      scale: ["one number, how many times bigger", "倍率 1 つ", :two_sizes, "circle.scale(width: 2, height: 3)"],
      opacity: ["one number from 0 to 1", "数 1 つ（0 から 1）"],
      outlined: ["one colour", "色 1 つ", :thickness, "circle.outlined(:red, width: 2)"],
      stroke: ["one colour", "色 1 つ", :thickness, "circle.stroke(:red, width: 2)"],
      glowing: ["one number, how far it glows", "光の広がり 1 つ", :named, "circle.glowing(8, color: :red)"],
      blurred: ["one number, how blurred it is", "ぼかす強さ 1 つ"],
      blended: ["one way of blending", "混ざり方 1 つ"],
      shadowed: ["one number, how far down the shadow falls", "影を下へずらす長さ 1 つ", :named, "circle.shadowed(4, right: 2)"],
      clipped_by: ["one shape to cut it out with", "切り抜く形 1 つ"],
      kaleidoscope: ["one number, how many slices", "分ける数 1 つ"],
      in_row: ["one number, the gap", "すき間 1 つ", :how_many], in_column: ["one number, the gap", "すき間 1 つ", :how_many],
      in_grid: ["one number, how many go side by side", "横に並べる数 1 つ", :how_many],
      in_ring: ["one number, the radius", "半径 1 つ", :how_many],
      in_fan: ["one number, how wide it opens in degrees", "開く角度 1 つ", :how_many, "petal.repeat(8).in_fan(180)"],
      in_spiral: ["one number, how far apart the turns are", "渦のすき間 1 つ", :how_many],
      scattered: ["one number, how wide to scatter them", "散らす広さ 1 つ", :how_many],
      spin: ["one number, the seconds of one round", "秒数 1 つ"],
      pulse: ["one number, the seconds of one beat", "秒数 1 つ", :named, "circle.pulse(2, to: 1.5)"],
      sway: ["one number, the seconds of one sway", "秒数 1 つ", :named, "star.sway(2, by: 30)"],
      orbit: ["one number, the radius", "半径 1 つ", :named, "circle.orbit(40, every: 2)"],
      fade: ["one number, the seconds of one fade", "秒数 1 つ", :named, "circle.fade(2, from: 0, to: 1)"],
      flash: ["one number, the seconds of one flash", "秒数 1 つ", :named, "circle.flash(0.5, from: 0, to: 1)"],
      bounce: ["one number, how high it jumps", "跳ねる高さ 1 つ", :named, "circle.bounce(20, every: 1)"],
      drift: ["one number, how far it goes to the right", "右へ流れる長さ 1 つ", :named, "circle.drift(right: 50, down: 20)"],
      animate: ["one number, the seconds of one round", "秒数 1 つ"],
      one_by_one: ["one number, the seconds between them", "ずらす秒数 1 つ"],
      trail: ["one number, how many it leaves behind", "残す数 1 つ", :named, "circle.orbit(40).trail(5, gap: 0.1)"],
      at: ["one number, the seconds", "秒数 1 つ"],
      when_pressed: ["one key", "キー 1 つ"], on_beat: ["one thing to listen to", "聞くもの 1 つ"],
      on_osc: ["one address", "アドレス 1 つ"], on_midi: ["one thing to listen to", "聞くもの 1 つ"],
      by: ["one thing to follow, and which part of it", "何に合わせるかと、その中のどれかの 2 つまで"],
      sounding: ["one sound", "音 1 つ"], save: ["the name of one file", "ファイルの名前 1 つ"],
      width: ["", "", :two_sizes, "circle.scale(width: 2, height: 3)"], height: ["", "", :two_sizes, "circle.scale(width: 2, height: 3)"],
      change_each: ["", ""], mirror: ["", ""], flip: ["", ""], nothing: ["", ""], bounds: ["", ""], to_svg: ["", ""], to_art: ["", ""],
      when_clicked: ["", ""], when_hovered: ["", ""], while_hovered: ["", ""]
    }.freeze

    # What a word cannot do without.
    NEEDS = {
      show: ["a picture to show", "見せる絵"], play: ["the name of a song file", "曲のファイルの名前"],
      save: ["the name of a file", "ファイルの名前"], by: ["what to follow", "何に合わせるか"],
      on: ["the other picture", "相手の絵"], under: ["the other picture", "相手の絵"],
      beside: ["the other picture", "相手の絵"], above: ["the other picture", "相手の絵"]
    }.freeze

    # Names from other libraries, and first guesses, for what a word calls
    # something else. The first line whose words are all there is the one.
    RENAMED = [
      [%i[every], %i[speed duration dur time seconds second secs sec period interval cycle]],
      [%i[right], %i[x dx]], [%i[down], %i[y dy]],
      [%i[weight], %i[font_weight fontWeight bold thickness], %i[text]], [%i[spacing], %i[letter_spacing letterSpacing tracking kerning], %i[text]],
      [%i[spacing], %i[gap space distance margin padding size]],
      [%i[thickness], %i[width w weight thick stroke stroke_width line_width]],
      [%i[radius], %i[size r rad diameter width length gap space spacing distance]],
      [%i[gap], %i[space spacing margin padding distance]],
      [%i[to], %i[size scale by amount max strength factor zoom], %i[pulse]], [%i[to], %i[max until]],
      [%i[width height], %i[size], %i[ellipse rect space image]], [%i[length width], %i[size]],
      [%i[width], %i[w]], [%i[length], %i[size width w l]],
      [%i[width], %i[x], %i[scale pulse]], [%i[height], %i[y], %i[scale pulse bounce]],
      [%i[width], %i[length], %i[ellipse rect space]], [%i[width], %i[weight thickness thick size stroke_width line_width border], %i[outlined stroke petal]],
      [%i[height], %i[h]], [%i[height], %i[size up amount distance by length to], %i[bounce]], [%i[height], %i[amplitude amount], %i[wave]],
      [%i[size], %i[width height length side radius r w h font_size fontsize amount strength blur scale]],
      [%i[by], %i[angle degrees degree deg amount size to range width]],
      [%i[over], %i[angle degrees degree deg to range width size area]],
      [%i[from to], %i[angle degrees], %i[arc]], [%i[from to], %i[start stop end in out start_angle end_angle begin finish]],
      [%i[angle], %i[degrees degree deg direction]],
      [%i[sides], %i[count n corners points number vertices]], [%i[points], %i[count n corners sides number spikes]],
      [%i[times], %i[count n number copies]], [%i[slices], %i[count n number sides times]], [%i[waves], %i[count n number times]],
      [%i[count], %i[n number length times size]], [%i[columns], %i[column cols col across count n number]],
      [%i[amount], %i[size radius strength by]], [%i[clockwise], %i[direction reverse reversed ccw counterclockwise anticlockwise]],
      [%i[ease], %i[easing curve timing]], [%i[beats], %i[beat bpm tempo]],
      [%i[around], %i[center centre from origin anchor pivot at]], [%i[from], %i[center centre around origin anchor pivot at], %i[scale]],
      [%i[on], %i[background bg background_color backgroundColor back backdrop]], [%i[paper], %i[size width height canvas]],
      [%i[font], %i[family font_family face]], [%i[volume], %i[vol loudness level gain]], [%i[closed], %i[close]]
    ].freeze

    COLOR_NAMES = %i[color colour fill tint paint].freeze
    PLACE_NAMES = %i[x y at pos position left right up down top cx cy].freeze
    TIME_NAMES = %i[every beats speed duration time seconds ease].freeze
    KNOWN = [*RENAMED.flat_map { _1[1] }, *COLOR_NAMES, *PLACE_NAMES, *TIME_NAMES].uniq.freeze
    STILL = { rotate: "star.spin(every: 2)", scale: "circle.pulse(every: 2)", move: "circle.drift(right: 50, every: 2)",
              colored: "circle.shift_color(:red, :blue, every: 2)", opacity: "circle.fade(every: 2)" }.freeze

    # Names on their own that come from p5.js, Processing and Sonic Pi, or
    # from everyday English: what to write instead, and an example.
    HABITS = {
      %i[background bg set_background] => [:ground, "show circle, on: :black"],
      %i[fill color colour paint tint] => [:color, "circle.colored(:red)"],
      %i[no_stroke noStroke] => [:no_line, "show circle"],
      %i[no_fill noFill] => [:only_line, "circle.outlined(:black)"],
      %i[stroke_weight strokeWeight line_width lineWidth] => [:thickness, "circle.outlined(:black, width: 3)"],
      %i[create_canvas createCanvas canvas size] => [:fits, "show circle, paper: [800, 800]"],
      %i[draw render display] => [:shows, "show star.spin"],
      %i[frame_rate frameRate fps] => [:frames, "star.spin(every: 2)"],
      %i[frame_count frameCount millis] => [:time, "circle.animate { |picture, t| picture.move(right: t * 100) }"],
      %i[width height] => [:middle, "circle.move(right: 100)"],
      %i[random] => [:random, "circle(rand(5..20))"],
      %i[translate push pop push_matrix pushMatrix pop_matrix popMatrix] => [:each_own, "star.rotate(45).move(right: 50)"],
      %i[mouse_x mouseX] => [:mouse, "star.spin.by(:mouse_x)"], %i[mouse_y mouseY mouse] => [:mouse, "star.spin.by(:mouse_y)"],
      %i[mouse_pressed mousePressed mouseIsPressed mouse_clicked mouseClicked on_click onclick click when_click] =>
        [:click, "circle.pulse.when_clicked"],
      %i[key keyCode key_code key_pressed keyPressed keyIsPressed on_key] => [:key, 'circle.pulse.when_pressed("a")'],
      %i[rectangle box] => [:use, "rect(40, 20)", "rect"], %i[oval] => [:use, "ellipse(40, 20)", "ellipse"],
      %i[point] => [:use, "circle(2)", "circle"], %i[label print_text draw_text] => [:use, 'text("hello")', "text"],
      %i[live_loop in_thread forever] => [:loops, "circle.pulse(beats: 1)"],
      %i[use_bpm set_bpm with_bpm] => [:use, "bpm 120", "bpm"],
      %i[sample synth use_synth with_synth use_sample_pack play_pattern play_pattern_timed play_chord with_fx sync cue] =>
        [:sonic_pi, 'circle.pulse.on_osc("/kick")'],
      **%i[sin cos tan sqrt].to_h { |name| [[name], [:use, "circle(20 + Math.#{name}(1) * 5)", "Math.#{name}"]] }
    }.flat_map { |names, said| names.map { [_1, said] } }.to_h.freeze

    # The same after a picture: circle.fill(:red).
    HABITS_AFTER = {
      %i[fill color colour paint tint set_color] => [:color, "circle.colored(:red)"],
      %i[background bg] => [:ground, "show circle, on: :black"],
      %i[on_click onclick click clicked when_click mouse_pressed] => [:click, "circle.pulse.when_clicked"],
      %i[on_hover hover hovered mouse_over when_hover] => [:hover, "circle.pulse.when_hovered"],
      %i[on_key key key_pressed on_key_press pressed when_key] => [:key, 'circle.pulse.when_pressed("a")'],
      %i[on_music on_sound on_mic] => [:sound, "circle.pulse.on_beat(:music)"],
      %i[shadow drop_shadow] => [:use, "circle.shadowed(4)", "shadowed"], %i[glow neon] => [:use, "circle.glowing(8)", "glowing"],
      %i[blur] => [:use, "circle.blurred(3)", "blurred"], %i[blend blend_mode] => [:use, "circle.blended(:screen)", "blended"],
      %i[outline border line_color] => [:use, "circle.outlined(:red)", "outlined"], %i[no_fill] => [:only_line, "circle.outlined(:black)"],
      %i[no_stroke] => [:no_line, "show circle"], %i[clip mask] => [:use, "square.clipped_by(circle(8))", "clipped_by"],
      %i[x y left right up down top translate position pos move_to move_by goto] => [:moves, "circle.move(right: 10, down: 20)"],
      %i[size resize bigger smaller larger zoom enlarge] => [:use, "circle.scale(2)", "scale"],
      %i[stretch] => [:two_sizes, "circle.scale(width: 2, height: 3)"],
      %i[turn tilt angle rotation] => [:use, "star.rotate(45)", "rotate"], %i[rotating spinning] => [:use, "star.spin(2)", "spin"],
      %i[alpha transparent transparency] => [:use, "circle.opacity(0.5)", "opacity"],
      %i[fade_in fade_out] => [:use, "circle.fade(from: 0, to: 1)", "fade"],
      %i[speed faster slower duration] => [:motion_speed, "star.spin(every: 2)"],
      %i[loop forever] => [:loops, "star.spin"], %i[copy copies duplicate] => [:use, "circle.repeat(5)", "repeat"],
      %i[in_circle in_a_circle] => [:use, "circle.repeat(6).in_ring(40)", "in_ring"],
      %i[in_line in_a_line] => [:use, "circle.repeat(5).in_row(5)", "in_row"], %i[with add] => [:stack, "circle + square"],
      %i[draw render display] => [:shows, "show star.spin"]
    }.flat_map { |names, said| names.map { [_1, said] } }.to_h.freeze

    # What a word of pictures was called on: [class, English, Japanese].
    LISTS = [
      [Array, "a list (from [ ] or map)", "[ ] や map でできた並び"], [Range, "a range like (1..5)", "(1..5) のような範囲"],
      [Integer, "a number", "数"], [Float, "a number", "数"], [String, "a text", "文字"], [Symbol, "a name like :hello", ":hello のような名前"],
      [Hash, "a table in { }", "{ } の表"]
    ].freeze

    # ---- full-width characters ---------------------------------------------

    # What a Japanese keyboard types for the signs of Ruby. The rest of
    # U+FF01..U+FF5E is the same as ASCII, further up.
    WIDE = { "　" => " ", "“" => '"', "”" => '"', "‘" => "'", "’" => "'", "、" => ",", "。" => ".", "「" => '"', "」" => '"',
             "【" => "[", "】" => "]", "×" => "*", "÷" => "/", "−" => "-", "〜" => "..", "～" => ".." }.freeze
    WIDE_SIGN = /[　“”‘’、。「」【】×÷−〜！-／：-＠［-｀｛-～]/
    WIDE_LETTER = /[０-９Ａ-Ｚａ-ｚ]/
    WIDE_QUOTE = "“”‘’「」"
    PAIR = /“[^“”"]*”|「[^「」"]*」/
    # A comment; a text as Ruby has it, or ended, or begun, with a full-width
    # quote (those in pairs belong to the text); or one that never ends.
    QUOTED = /\#(?!\{).*|"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|"(?:[^“”]|“[^“”]*”)*”|"[^“”]*“(?!.*[“”])|'[^‘’]*’(?!\p{L})|
              [“「](?:[^“”「」"]|#{PAIR})*[“”」"]?|”(?:[^“”「」"]|#{PAIR})*[”」"]|‘[^‘’']*[‘’']?|’[^‘’']*[’']|["'].*/x

    # ---- names Ruby suggests -----------------------------------------------

    # "Did you mean? redo" for red: the words of Ruby itself, near only in
    # their letters. The ones a sketch does use stay.
    RUBY = %i[BEGIN END alias and begin break case class def defined? do else elsif end ensure false for if in module next nil not or
              redo rescue retry return self super then true undef unless until when while yield
              __LINE__ __FILE__ __ENCODING__ __method__ __dir__ __callee__].freeze
    USEFUL = %i[puts print p pp rand srand sleep loop require require_relative format printf lambda proc
                Integer Float String Array].freeze
    # These a sketch uses as well: they stay for treu and nill, not for tree.
    TYPED = %i[true false nil self break next return].freeze

    ON_SHOW = (%i[on paper grain controls] + Screen::EFFECTS).freeze # what show takes by name

    # What may go wrong while a hint is made. A hint never stops the sketch, or
    # the live view, so these are not the StandardErrors alone.
    WRONG = [StandardError, ScriptError, SecurityError, SystemStackError, NoMemoryError].freeze

    HERE = [__FILE__, "#{__dir__}/"].freeze
    MAIN = TOPLEVEL_BINDING.receiver # what is self at the top of a script, and in irb

    Messages.add(:write_fewer,
                 en: "%{word} takes %{takes}, and you gave %{given}. %{instead} like %{example}",
                 ja: "%{word} に渡せるのは%{takes}です（いまは %{given} つ）。%{instead}例：%{example}")
    Messages.add(:write_none,
                 en: "%{word} needs nothing in its ( ), and you gave %{given}. %{instead} like %{example}",
                 ja: "%{word} には何も渡しません（いまは %{given} つ）。%{instead}例：%{example}")
    Messages.add(:write_direction,
                 en: "move needs the direction of each number by name (you gave %{given} without one), like %{example}",
                 ja: "move の数には、向きの名前を付けてください（いまは名前なしで %{given} つ）。例：%{example}")
    Messages.add(:write_more,
                 en: "%{word} needs %{needs}, like %{example}",
                 ja: "%{word} の後ろに、%{needs}を書いてください。例：%{example}")
    Messages.add(:write_name,
                 en: "%{word} has no %{wrong}:. %{instead} like %{example}",
                 ja: "%{word} に %{wrong}: はありません。%{instead}例：%{example}")
    Messages.add(:write_near,
                 en: "%{word} has no %{wrong}: (did you mean %{right}:?). Write it like %{example}",
                 ja: "%{word} に %{wrong}: はありません（%{right}: のことですか？）。例：%{example}")
    Messages.add(:write_to_art,
                 en: "%{word} is a word for pictures. Turn %{what} into a picture first, with .to_art, like %{example}",
                 ja: "%{word} は絵の言葉です。%{what}は、先に .to_art で絵にしてください。例：%{example}")
    Messages.add(:write_times,
                 en: "%{word} is a word for pictures, not for a number. To make %{count} of them use repeat, or map and .to_art, like %{example}",
                 ja: "%{word} は絵の言葉で、数には付けられません。%{count} 個並べるなら、repeat か、map と .to_art を使います。例：%{example}")
    Messages.add(:write_together,
                 en: "There is a space between %{word} and ( . Write them together, like %{example}",
                 ja: "%{word} と ( の間に空白があります。空けずに書いてください。例：%{example}")
    Messages.add(:write_color,
                 en: "%{word} is the name of a colour. Write it with : in front, like %{example}",
                 ja: "%{word} は色の名前です。前に : を付けて書いてください。例：%{example}")
    Messages.add(:write_after,
                 en: "%{word} goes after a picture, with a dot, like %{example}",
                 ja: "%{word} は、絵の後ろに . で付ける言葉です。例：%{example}")
    Messages.add(:write_before,
                 en: "%{word} is not written after a picture. It stands on its own, like %{example}",
                 ja: "%{word} は、絵の後ろに . で付ける言葉ではありません。例：%{example}")
    Messages.add(:write_habit,
                 en: "asobi has no %{word}. %{instead} like %{example}",
                 ja: "asobi に %{word} はありません。%{instead}例：%{example}")
    Messages.add(:write_typo,
                 en: "asobi has no %{word} (did you mean %{right}?). Write it like %{example}",
                 ja: "%{word} という言葉はありません（%{right} のことですか？）。例：%{example}")
    Messages.add(:write_unknown,
                 en: "Nothing is called %{word} yet. Put a text in quotes, and give a picture or a number its name first, like %{example}",
                 ja: "%{word} という名前はまだありません。文字なら \" \" で囲み、絵や数の名前なら先に = で決めてください。例：%{example}")
    Messages.add(:write_def,
                 en: "%{word} has its name outside the def, and a def does not see that. Let it take it in its ( ), like %{example}",
                 ja: "%{word} は def の外で付けた名前なので、def の中からは見えません。def の ( ) で受け取ってください。例：%{example}")
    Messages.add(:write_block,
                 en: "The block of %{word} gets the picture first and t (from 0 to 1) second, like %{example}",
                 ja: "%{word} のブロックに入ってくるのは、1 つ目が絵、2 つ目が t（0 から 1）です。例：%{example}")
    Messages.add(:wide_space,
                 en: "There is a full-width (Japanese) space %{where}. Type a normal one, or none, like %{example}",
                 ja: "%{where}に全角の空白があります。半角の空白にするか、消してください。例：%{example}")
    Messages.add(:wide_space_named,
                 en: "There is a full-width (Japanese) space after %{word} on the line that sets it. Type a normal one, like %{example}",
                 ja: "%{word} を決めた行で、%{word} の後ろに全角の空白があります。半角の空白にしてください。例：%{example}")
    Messages.add(:wide_sign,
                 en: "%{wrote} has full-width (Japanese) characters in it. Type %{right} instead, like %{example}",
                 ja: "「%{wrote}」に全角の文字があります。半角で「%{right}」と書いてください。例：%{example}")

    class << self
      # The teaching text for +error+, or nil when it is about anything else.
      # +code+ is the sketch, when it is known: a SyntaxError quotes only a
      # piece of the line.
      def hint(error, code = nil)
        case error
        when NameError then unknown_name(error, code)
        when SyntaxError then wide_in(quoted(error, code)) if wide_to_blame?(error, code)
        # (not the kinds of them that others make: their texts are their own)
        when ArgumentError, TypeError then (in_block(error, code) || call(error)) if [ArgumentError, TypeError].include?(error.class)
        end
      rescue *WRONG
        nil
      end

      # What "Did you mean" suggests for +error+, without the words of Ruby
      # that have nothing to do with a sketch (see RUBY).
      def suggestions(error)
        spelling # (in the playground this is what loads "Did you mean")
        words = error.respond_to?(:corrections) ? error.corrections.map(&:to_sym) : []
        return words unless about_asobi?(error)

        words.reject { |word| (RUBY.include?(word) && !mistyped?(error.name, word)) || (kernel?(word) && !USEFUL.include?(word)) }
      rescue *WRONG
        []
      end

      # Is there nothing left of what Ruby suggests for +error+?
      def misleading?(error)
        error.is_a?(NameError) && error.respond_to?(:corrections) && error.corrections.any? && suggestions(error).empty?
      rescue *WRONG
        false
      end

      # The line of a SyntaxError (it has no place of its own: it is in the text).
      def line(error) = error.message[/:(\d+):/, 1]&.to_i

      private

      # ---- a word called with too many, too few, or a name it has not ----

      def call(error)
        return if error.is_a?(TypeError) || Messages.about(error)

        text = error.message
        if (given, least, most = text.match(/\Awrong number of arguments \(given (\d+), expected (\d+)(?:\.\.(\d+))?/)&.captures)
          word = called(error)
          counted(word, given.to_i, least.to_i, (most || least).to_i) if word
        elsif (wrong = text[/\Aunknown keywords?: :"?([^\s,"]+)/, 1])
          word = called(error, deep: true)
          named(word, wrong.to_sym) if word
        end
      end

      # The word of asobi that was called from outside asobi with what it does
      # not take. The error comes from the first line of the word itself, so
      # above the first place outside there is nothing but that word: called
      # from inside asobi with something wrong, a word is no mistake of the
      # sketch. (The words of Many answer on every picture through a block.)
      # +deep+: show, save and to_svg hand their names on, further in.
      def called(error, deep: false)
        inside = (error.backtrace_locations || []).take_while { asobi?(_1) }
        return if inside.empty?

        first = inside.first.base_label.to_sym
        last = inside.last.base_label
        if last.start_with?("<")
          word = first if ARRANGING.include?(first) || first == :change_each
        elsif inside.all? { _1.base_label == last } || (deep && %w[show save to_svg].include?(last) && %i[read document].include?(first))
          word = last.to_sym
        end
        word if LINES.key?(word)
      end

      def asobi?(place)
        file = place.absolute_path || place.path
        file == HERE[0] || file.start_with?(HERE[1])
      end

      def counted(word, given, least, most)
        if given < least
          needs = pick(NEEDS.fetch(word))
          return Messages.text(:write_more, word:, needs:, example: LINES[word])
        end
        return unless given > most

        return Messages.text(:write_direction, given:, example: "circle.move(right: 10, down: 20)") if word == :move

        en, ja, instead, example = TAKES.fetch(word)
        key = most.zero? ? :write_none : :write_fewer
        Messages.text(key, word:, given:, takes: pick([en, ja]), instead: instead(instead || :plain), example: listed(example || LINES[word]))
      end

      def named(word, wrong)
        return wide_name(wrong.name, LINES[word]) if wide?(wrong.name)

        names = names(word)
        return if names.include?(wrong) || HIDDEN[word]&.include?(wrong)

        said, example, right = elsewhere(word, names, wrong) || renamed(word, names, wrong)
        if said.nil? && (right = slip(wrong, names))
          return Messages.text(:write_near, word:, wrong:, right:, example: with(word, right))
        end

        said, example, right = all(word, names) unless said
        Messages.text(:write_name, word:, wrong:, instead: instead(said, right:), example:)
      end

      # The name that was meant, unless +wrong+ is a word of its own that only
      # looks like it (gain is not grain).
      def slip(wrong, names)
        right = near(wrong, names) or return
        known = KNOWN.include?(wrong) && !right.start_with?(wrong.name) && !wrong.start_with?(right.name)
        right unless known
      end

      # The names a word takes, as Ruby knows them.
      def names(word)
        return ON_SHOW.first(4) + Screen::EFFECTS.reverse if word == :show
        return %i[on paper grain] if %i[save to_svg].include?(word)

        places = [CoreExt::ListToArt, Many, Motion, Art, Shapes, Values, Sketch.singleton_class]
        found = places.filter_map { _1.instance_method(word).parameters if _1.method_defined?(word) || _1.private_method_defined?(word) }
        found = found.find { |ways| ways.none? { |kind, _| kind == :keyrest } } || []
        found.filter_map { |kind, name| name if kind == :key } - HIDDEN.fetch(word, [])
      end

      # What is written somewhere else than in the word's ( ).
      def elsewhere(word, names, wrong)
        line = LINES[word]
        shape = SHAPES.include?(word)
        picture = shape || (AFTER.key?(word) && !%i[save to_svg to_art width height bounds].include?(word))
        if STILL.key?(word) && TIME_NAMES.include?(wrong) then [:still, STILL[word]]
        elsif word == :show && COLOR_NAMES.include?(wrong) then [:color, "show circle.colored(:red)"]
        elsif word == :show && TIME_NAMES.include?(wrong) then [:motion_speed, "show star.spin(every: 2)"]
        elsif !%i[show save to_svg].include?(word) && ON_SHOW.include?(wrong) then [:on_show, "show circle, #{wrong == :on ? "on: :black" : with(:show, wrong).split(", ", 2).last}"]
        elsif (word == :rotate && %i[angle degrees degree deg by amount].include?(wrong)) || (word == :bpm && %i[tempo bpm speed beats].include?(wrong))
          [:bare_number, line]
        elsif word == :scale && %i[size by amount factor zoom to ratio times max strength].include?(wrong) then [:bare_times, line]
        elsif !picture then nil
        elsif COLOR_NAMES.include?(wrong) && !names.include?(:color)
          %i[outlined stroke colored shift_color].include?(word) ? [:bare_color, line] : [:color, "#{line}.colored(:red)"]
        elsif PLACE_NAMES.include?(wrong) && (shape || %i[outlined stroke].include?(word) || (%i[right width height around] & names).empty?)
          [:place, "#{line}.move(right: 10)"]
        elsif %i[opacity alpha transparent transparency].include?(wrong) then [:clear, "#{line}.opacity(0.5)"]
        elsif shape && %i[stroke outline border line_color stroke_color].include?(wrong) then [:outline, "#{line}.outlined(:red)"]
        elsif shape && word != :arc && %i[rotation rotate angle degrees].include?(wrong) then [:turned, "#{line}.rotate(45)"]
        elsif %i[line arc path].include?(word) && %i[width weight thickness thick stroke_width line_width].include?(wrong)
          [:thick_line, "#{line}.stroke(width: 3)"]
        elsif word == :in_grid && %i[rows row].include?(wrong) then [:rows, "circle.repeat(6).in_grid(columns: 3)"]
        elsif ARRANGING.include?(word) && %i[start start_angle offset rotation rotate].include?(wrong) then [:turned, "#{line}.rotate(90)"]
        elsif ARRANGING.include?(word) && word != :in_grid && %i[count n number times copies].include?(wrong) then [:how_many, line]
        elsif names.include?(:every) && %i[delay offset stagger wait].include?(wrong)
          [:one_by_one, "circle.repeat(5).in_row.pulse.one_by_one(0.2)"]
        end
      end

      def renamed(word, names, wrong)
        right, = RENAMED.find { |real, said, words| said.include?(wrong) && (real - names).empty? && (words.nil? || words.include?(word)) }
        return [wrong == :speed ? :speed : :seconds, with(word, :every)] if right == [:every]

        [:use, with(word, *right), both(right)] if right
      end

      # What the word does take, when it is anybody's guess what was meant.
      def all(word, names)
        return [:plain, LINES[word]] if names.empty?

        few = names.first(5).map { "#{_1}:" }.join(", ")
        [:list, with(word, names.first), names.size > 5 ? "#{few}#{pick([" and more", " など"])}" : few]
      end

      def both(names) = names.map { "#{_1}:" }.join(pick([" and ", " と "]))

      # The word's line with +names+ in it: circle.spin(every: 2).
      def with(word, *names)
        special = NAMED_LINES.dig(word, names.first)
        return special if special

        ways = names.map { |name| "#{name}: #{OWN_SAMPLES.dig(word, name) || SAMPLES.fetch(name)}" }.join(", ")
        line = LINES[word]
        return line.sub(/\)?\z/) { ", #{ways}#{_1}" } if KEPT.include?(word)

        line.sub(/\b#{word}(\([^()]*\))?/, "#{word}(#{ways})")
      end

      # ---- a name nobody knows --------------------------------------------

      def unknown_name(error, code)
        name = error.name or return
        plain = name.name
        return wide_name(plain, "show circle(10).spin") if wide?(plain)

        receiver = error.receiver
        return if kept_to_itself?(receiver, name)

        given = error.is_a?(NoMethodError) ? error.args : []
        return in_block(error, code) || after_picture(error, name, given) if picture?(receiver) && !alone?(error)
        return on_its_own(error, name, given, code) if alone?(error) && home?(receiver)

        return unless AFTER.key?(name)

        (Numeric === receiver && in_block(error, code)) || apart(error, name, code) || on_a_list(name, receiver, given)
      end

      # treu, nxt and nill, for true, next and nil: the letters in another
      # order, or one of them left out or too many.
      def mistyped?(name, word)
        short, long = [name.name, word.name].sort_by(&:size)
        TYPED.include?(word) && (short.chars.sort == long.chars.sort || long.size.times.any? { |i| long[0...i] + long[(i + 1)..] == short })
      end

      # Without a receiver.
      def alone?(error) = !error.is_a?(NoMethodError) || error.private_call?

      # Ruby's own class: nothing here calls a method of the sketch.
      def class_of(thing) = Kernel.instance_method(:class).bind_call(thing)

      # +thing+ without the methods that the sketch gave to this one text or
      # table alone (def name.inspect).
      def plain(thing)
        case class_of(thing).name
        when "String" then String.new(thing)
        when "Hash" then {}.merge(thing)
        else thing
        end
      end

      def picture?(thing) = class_of(thing) <= Art

      # Does +thing+ have a method of the sketch's by that name, but private, or
      # one only to read it (fish.size = 5)? Ruby says so. (The words of asobi
      # and of Ruby are private in everything: circle.star.)
      def kept_to_itself?(thing, name)
        kind = class_of(thing)
        [name, name.name.chomp("=")].any? { |word| (kind.method_defined?(word) || kind.private_method_defined?(word)) && yours?(word, kind) }
      end

      # Is +word+ a name that the sketch gave, not one of asobi or Ruby? (What a
      # +kind+ of thing has no method for is a variable.)
      def yours?(word, kind)
        return true unless kind.method_defined?(word) || kind.private_method_defined?(word)

        owner = kind.instance_method(word).owner
        !owner.name.to_s.start_with?("Asobi::") && (owner == Object || !(Object <= owner))
      end

      # The top of a sketch, of a script or of irb.
      def top?(thing) = MAIN.equal?(thing) || Sketch.main?(thing)

      # There, or inside something that becomes a picture (it has a to_art).
      # Anywhere else a name is somebody else's.
      # (The to_art of every Array is not one.)
      def home?(thing) = top?(thing) || (class_of(thing).method_defined?(:to_art) && LISTS.none? { |kind, *| class_of(thing) <= kind })

      def about_asobi?(error)
        receiver = error.receiver
        alone?(error) ? home?(receiver) : picture?(receiver)
      rescue ArgumentError
        false
      end

      # circle.fill(:red), circle.colord(:red), circle.star
      def after_picture(error, name, given)
        plain = name.name.chomp("=").to_sym # circle.x = 10
        return if near_yours(error).any?
        return habit(plain, HABITS_AFTER[plain]) if HABITS_AFTER.key?(plain)
        return Messages.text(:write_before, word: name, example: beside(name, given)) if ALONE.key?(name)

        typo(error, name) { AFTER.key?(_1) }
      end

      # circle.star is circle + star, circle.show is show circle.
      def beside(name, given)
        return "circle + #{name}" if SHAPES.include?(name) && given.empty? && name != :image
        return "circle.pulse(beats: 1)" if %i[beat beats].include?(name)

        SHAPES.include?(name) ? "circle + #{LINES[name]}" : LINES[name]
      end

      def on_its_own(error, name, given, code)
        yours = near_yours(error)
        return if yours.include?(:"@#{name}") # (Ruby has it right)
        return in_block(error, code) if name == :t && in_block(error, code)

        case given.empty? && known_elsewhere(error, name, code)
        when :def then return Messages.text(:write_def, word: name, example: "def dot(size) = circle(size)")
        when :other then return
        end
        if yours.any? { |word| word.name.delete("　") == name.name }
          return Messages.text(:wide_space_named, word: name, example: named_first(name))
        end
        if (wide = yours.find { |word| wide?(word.name) && mended(word.name).join == name.name })
          return wide_name(wide.name, "show circle(10).spin")
        end

        color = Color::NAMES.key?(name.name) && (given.empty? || !HABITS.key?(name)) # (tan(5) is Math.tan)
        # (Any word is near to one or two letters, and rod is near to red.)
        return if yours.any? { |word| (name.size > 2 && !color) || word.start_with?(name.name) }
        if color
          return Messages.text(:write_color, word: name, example: listed(["circle.colored(:#{name})", "show circle, on: :#{name}"]))
        end
        # circle(size) wants a number of the sketch's own, and so does a width
        # in a class. size(400, 400) and width / 2 are the screen of p5.js.
        number = given.empty? && (name == :size || (%i[width height].include?(name) && !top?(error.receiver)))
        return unknown(error, name, [], code) if number
        return habit(name, HABITS[name]) if HABITS.key?(name)
        return Messages.text(:write_after, word: name, example: filled(name, given) || LINES[name]) if AFTER.key?(name)

        words = suggestions(error)
        # (ring = 5 and then rings: that ring is no word of asobi.)
        text = source(error, code).to_s.scrub
        return if name.size > 2 && words.any? { |word| text.match?(/#{naming(word)}|\bdef #{Regexp.escape(word.name)}(?![\w?!=])/) }

        typo(error, name, words) { LINES.key?(_1) } || unknown(error, name, words, code)
      end

      # The names of the sketch's own that Ruby suggests: colors for color,
      # @color for colour. One of those was meant, and no word of asobi.
      def near_yours(error)
        kind = class_of(error.receiver)
        suggestions(error).select { yours?(_1, kind) }
      end

      # Is +name+ one that the sketch gives to something elsewhere? :def when
      # that is outside the def it is used in, :other when it is not there yet
      # or was only in another block.
      def known_elsewhere(error, name, code)
        code = source(error, code) or return
        return unless code.scrub.match?(naming(name))

        method = error.backtrace_locations&.first&.base_label.to_s
        inside = code.scrub.match?(/\bdef\s+(?:self\.)?#{Regexp.escape(method)}(?![\w?!=])/)
        inside && code.scrub.match?(/^#{Regexp.escape(name.name)}\s*=(?![=~>])/) ? :def : :other
      end

      # Where a sketch calls something +name+: name = 5, |name|.
      def naming(name) = /(?:^|[;{|(,\s])#{Regexp.escape(name.name)}\s*(?:=(?![=~>])|,[^|\n]*\||\|(?!\|))/

      def habit(name, (said, example, right))
        Messages.text(:write_habit, word: name, instead: instead(said, right:), example:)
      end

      # A slip of the keyboard in a word of asobi. When a name of the sketch's
      # own is as near, Ruby's text and its suggestion are right.
      # (Of one or two letters any word is near.)
      def typo(error, name, words = suggestions(error).first(1), &ours)
        return if name.size < 3

        right = words.first || near(name, LINES.keys.select(&ours))
        Messages.text(:write_typo, word: name, right:, example: LINES[right]) if right && words.all?(&ours)
      end

      # (＃ and a comment in Japanese: Ruby stops at the first word of the comment.)
      def unknown(error, name, words, code)
        return if error.is_a?(NoMethodError) || (words.any? && name.size > 2) || !top?(error.receiver)

        return wide_name("＃", "show circle(10).spin") if bare(written(error, code).to_s.encode(Encoding::UTF_8)).match?(/＃.*#{Regexp.escape(name.name)}/)

        Messages.text(:write_unknown, word: name, example: listed(["text(\"#{name}\")", named_first(name)]))
      end

      # dot = circle(10), radius = 20
      def named_first(name) = "#{name} = #{SAMPLES[name]&.[](/\A[\d.]+\z/) || "circle(10)"}"

      # The line +error+ comes from: of its file, or of the sketch (+code+).
      def written(error, code)
        place = error.backtrace_locations&.first or return
        source(error, code)&.lines(chomp: true)&.at(place.lineno - 1)
      end

      # The whole of that file, or the sketch.
      def source(error, code, place = error.backtrace_locations&.first)
        file = place&.absolute_path
        file && File.file?(file) ? File.read(file, encoding: "UTF-8") : code
      end

      # circle (5).spin: for Ruby that is circle((5).spin).
      def apart(error, name, code)
        shape = written(error, code).to_s[/\b(#{SHAPES.join("|")})[ \t]+\([^()]*\)\.#{name}\b/, 1] or return
        Messages.text(:write_together, word: shape, example: LINES[shape.to_sym] + tail(name, []))
      end

      # [circle, square].in_row, 5.spin, "hello".spin
      def on_a_list(name, receiver, given)
        kind, *what = LISTS.find { |klass, *| klass == class_of(receiver) }
        return unless kind && kind.method_defined?(:to_art)

        receiver = plain(receiver)
        return if kind == Hash && (receiver.key?(name) || receiver.key?(name.name)) # (size.width for size[:width])

        if kind == Integer && ARRANGING.include?(name)
          count = receiver.between?(1, 100) ? receiver : 3
          tail = tail(name, given)
          return Messages.text(:write_times, word: name, count:,
                                             example: listed(["circle.repeat(#{count})#{tail}", "#{count}.times.map { circle }.to_art#{tail}"]))
        end
        Messages.text(:write_to_art, word: name, what: pick(what), example: "#{sample(receiver)}.to_art#{tail(name, given)}")
      end

      # The thing itself when it is short, else one like it.
      def sample(receiver)
        case receiver
        when Array then "[circle, square]"
        when Range then "(1..5)"
        when Hash then "{ a: 3, b: 5 }"
        when String then receiver.size <= 20 && receiver.valid_encoding? ? receiver.encode(Encoding::UTF_8).inspect : '"hello"'
        when Symbol then receiver.size <= 20 ? receiver.inspect : ":hello"
        when Integer then receiver.between?(1, 1000) ? receiver.to_s : "5"
        else receiver.between?(0.1, 1000) && receiver.to_s.size <= 6 ? receiver.to_s : "2.5"
        end
      end

      # What follows the picture in the line of +name+: ".in_ring(40)".
      def tail(name, given)
        line = filled(name, given) || LINES[name]
        line = line.sub(/\b#{name}\([^()]*\)\z/, name.name) if given.empty? && PLAIN.include?(name)
        line.sub(/\A[a-z]+(\.repeat\(\d+\)(?=\.))?/, "")
      end

      # The word's line with what was +given+, when that is short and the
      # word takes it: in_ring(40), but not spin(-1). (save writes a file, and
      # by makes a slider: those are not tried.)
      def filled(name, given)
        *given, ways = given if Hash === given.last
        given = given.map { plain(_1) }
        ways = plain(ways || {}).transform_values { plain(_1) }
        return if (given.empty? && ways.empty?) || LINES[name].end_with?("}") || !TAKES.key?(name) || %i[on under beside above save by].include?(name)
        return if given.size > most(name) || !(ways.keys - names(name)).empty? || ![*given, *ways.values].all? { short?(_1) }

        got = [*given.map(&:inspect), *ways.map { |key, value| "#{key}: #{value.inspect}" }].join(", ")
        line = LINES[name].sub(/\b#{name}(\([^()]*\))?\z/) { "#{name}(#{got})" }
        line if works?(line)
      end

      # Does +line+, a word of asobi with short numbers and names, run? What
      # was wrong with them (spin(-1), opacity(50)) is not repeated.
      def works?(line)
        Random.drawing_from(0) { Asobi.instance_eval(line) }
        true
      rescue *WRONG
        false
      end

      # How many the word takes without a name.
      def most(name)
        ways = [Many, Motion, Art].filter_map { _1.instance_method(name).parameters if _1.method_defined?(name) }
        ways = ways.find { |way| way.none? { |kind, _| kind == :keyrest } } || []
        ways.any? { |kind, _| kind == :rest } ? 5 : ways.count { |kind, _| %i[req opt].include?(kind) }
      end

      def short?(thing)
        case class_of(thing).name
        when "Integer", "Float" then thing.abs < 10_000
        when "Symbol", "String" then thing.size <= 20
        when "TrueClass", "FalseClass" then true
        end
      end

      # ---- a block that takes the time for the picture ----------------------

      # circle.animate { |t| circle.move(right: t * 100) }: the first thing the
      # block gets is the picture, so t is no number there.
      # So are t.move(...) and a t that the block does not take. A block that
      # takes the picture and then t has it right: something else is wrong.
      def in_block(error, code)
        places = error.backtrace_locations || []
        out, into = places.each_cons(2).first(20).find { |out, into| !asobi?(out) && asobi?(into) && %w[animate change_each].include?(into.base_label) }
        return unless into

        takes = source(error, code, out)&.lines&.first(out.lineno)&.join&.scrub&.scan(/\b#{into.base_label}\b[^|{\n]*(?:\{|\bdo\b)\s*\|([^|\n]*)\|/)&.last&.first
        two = takes&.include?(",")
        wrong = if error.is_a?(NameError) && !(error.is_a?(NoMethodError) && !alone?(error)) then error.name == :t && takes && !two
                elsif error.is_a?(NoMethodError) && Numeric === error.receiver then two && out.equal?(places.first)
                else !(two && !takes.match?(/\At\b/)) && picture_as_number?(error, places)
                end
        Messages.text(:write_block, word: into.base_label, example: LINES[into.base_label.to_sym]) if wrong
      end

      def picture_as_number?(error, places)
        case error
        when NoMethodError
          picture?(error.receiver) && (error.name.match?(/\A[^[:alpha:]_]/) || %i[to_f to_i round floor abs].include?(error.name))
        when TypeError, ArgumentError
          _, about = Messages.about(error)
          return about[:got] == Check.a_picture || places.take_while { asobi?(_1) }.last&.base_label == "*" if about

          error.message.match?(/\AAsobi::\w+ can't be coerced into|\Acomparison of \w+ with .*Asobi::/)
        end
      end

      # ---- full-width characters -------------------------------------------

      # Letters and digits only where nothing else is Japanese: 花２ is a name
      # like any other.
      def wide?(text)
        text = text.encode(Encoding::UTF_8)
        text.match?(WIDE_SIGN) || (text.match?(WIDE_LETTER) && narrow(text).ascii_only?)
      end

      def narrow(text)
        text.encode(Encoding::UTF_8).gsub(/#{WIDE_SIGN}|#{WIDE_LETTER}/o) { WIDE[_1] || (_1.ord - 0xFEE0).chr(Encoding::UTF_8) }
      end

      # +text+ with its full-width characters narrow, but not those that are
      # right: what is in quotes (“すごい！” too) or in a comment, and the ２
      # of a name in Japanese (花２). One character for one, in an Array.
      def mended(text)
        now = bare(text).scan(/[\p{L}\p{M}\p{N}_＿]+|[^\p{L}\p{M}\p{N}_＿]/).flat_map do |part|
          wrong = narrow(part).ascii_only?
          part.each_char.map { |sign| narrow(sign) if wrong && wide?(sign) }
        end
        text.each_char.zip(now).map { |sign, right| right || sign }
      end

      # (A long text is shown from a little before what is wrong in it.)
      def wide_name(text, example)
        text = text.encode(Encoding::UTF_8).strip
        return wide_space(text, example) unless wide?(bare(text).delete("　"))

        now = mended(text)
        first = text.each_char.zip(now).index { |was, is| was != is } or return
        from = first < 30 ? 0 : first - 15
        Messages.text(:wide_sign, wrote: text[from, 30], right: now[from, 30].join, example:)
      end

      def wide_space(text, example)
        at = bare(text).index("　") or return
        before, after = [text[0...at], text[at..].sub(/\A　+/, "")].map { _1.strip[0, 20] }
        where = if before.to_s.empty? && after.to_s.empty? then ["on this line", "この行"]
                elsif after.to_s.empty? then ["after #{before}", "#{before} の後ろ"]
                elsif before.empty? then ["before #{after}", "#{after} の前"]
                else ["between #{before} and #{after}", "#{before} と #{after} の間"]
                end
        Messages.text(:wide_space, where: pick(where), example:)
      end

      # What the first of +lines+ that has a full-width character outside its
      # texts and comments is told. (A letter or digit is wrong in 2０ alone.)
      def wide_in(lines)
        lines.each do |text|
          text = text.encode(Encoding::UTF_8)
          at = bare(text).index(/[^\s　]*#{WIDE_SIGN}[^\s　]*/o) || bare(text).index(/[^\s　]*\d#{WIDE_LETTER}[^\s　]*/o) or next
          return wide_name(text[at, $~.to_s.size], "show circle(10).spin")
        end
        nil
      end

      # Is another thing wrong with the sketch, or nothing, once those lines
      # have no full-width characters? A text of several lines may have them.
      def wide_to_blame?(error, code)
        path = error.respond_to?(:path) && error.path
        code ||= File.read(path, encoding: "UTF-8") if path && File.file?(path)
        at = line(error)
        lines = code&.lines
        return true unless lines && at&.between?(1, lines.size) && defined?(RubyVM::InstructionSequence)

        [at - 1, at - 2].uniq.reject(&:negative?).each { |i| lines[i] = mended(lines[i].encode(Encoding::UTF_8)).join }
        now = trouble(lines.join)
        now.nil? || now != trouble(code)
      end

      # The line and the words of what Ruby cannot read in +code+, if any.
      def trouble(code)
        said, $VERBOSE = $VERBOSE, nil
        RubyVM::InstructionSequence.compile(code)
        nil
      rescue SyntaxError => e
        e.message.lines.first(2).map { narrow(_1) }
      ensure
        $VERBOSE = said
      end

      # The line a SyntaxError is about, and the one before it.
      def quoted(error, code)
        at = line(error)
        lines = code&.lines(chomp: true)
        return [lines[at - 1], at > 1 ? lines[at - 2] : nil].compact if lines && at&.between?(1, lines.size)

        # "> 2 | show circle(10）" (Ruby 3.4 and later), or the line as it is
        error.message.lines(chomp: true).drop(1).filter_map { _1[/\A>\s*\d+ \| (.*)/, 1] || (_1 unless _1.match?(/\A[\s>\d]*\|/)) }
      end

      # +text+ with what is in quotes, and its comment, blotted out, but not a
      # full-width quote that begins or ends it.
      def bare(text)
        text.gsub(QUOTED) do |found|
          next " " * found.size if found.start_with?("#")

          ends = [0, found.size - 1]
          found.each_char.with_index.map { |sign, i| ends.include?(i) && WIDE_QUOTE.include?(sign) ? sign : "_" }.join
        end
      end

      # ---- the parts of a message ------------------------------------------

      def pick((en, ja)) = Messages.language == :ja ? ja : en

      # (", like circle(20)" follows in English, but "Write it like circle(20)")
      def instead(key, right: nil)
        text = format(pick(INSTEAD.fetch(key)), right:)
        key == :plain || Messages.language == :ja ? text : "#{text},"
      end

      # Two examples as a sentence has them.
      def listed(examples) = Array(examples).join(pick([" or ", "、"]))

      # The nearest of +words+, by the same measure as "Did you mean".
      def near(word, words)
        spelling&.new(dictionary: words)&.correct(word)&.first
      end

      # nil when Ruby runs without it (--disable-did_you_mean).
      def spelling = defined?(DidYouMean) ? DidYouMean::SpellChecker : nil

      def kernel?(word) = Kernel.method_defined?(word) || Kernel.private_method_defined?(word)
    end
  end
end
