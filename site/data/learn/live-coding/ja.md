---
title: "チュートリアル：Ruby で映像ライブコーディング"
description: "Ruby のコードを書き換えながら、動いている映像を止めずに変えていくチュートリアル。1つの数字の変更から、テンポ、つまみ、キー、プロジェクターへの表示、録画まで、ブラウザだけで試せます。"
---

ライブコーディングは、動いている映像や音を止めずに、その場でコードを書き換えながら演奏するスタイルです。このチュートリアルでは、Ruby で絵を描いて動かす gem **asobi** を使い、動き続ける線のトンネルを一度も止めずに少しずつ変化させていきます。

ライブコーディングが初めてでも大丈夫です。コードの書き換えから、テンポ合わせ、つまみ・キーの操作、プロジェクター向けの別画面表示、録画まで、すべてブラウザの[遊び場](playground)だけで試せます。

自分のパソコンのエディタで書きたい場合は、[インストール](guide#install)のあとターミナルで `asobi sketch.rb` を実行してください。ファイルを保存するたびに、同じように映像が切り替わります。

## 1. 動いている絵を出す

まずは遊び場を開き、最初に入っているコードを全部消して、下のコードを貼ってください。三角形を40枚、奥へ行くほど小さく重ねて左右に揺らすトンネルが動き始めます。

```ruby
require "asobi"

gate = polygon(3, 640).outlined(:springgreen, width: 1.6)
gates = gate.repeat(40).change_each { |one, t| one.scale(0.02**t) }
tunnel = gates.sway(every: 12, by: 60).one_by_one(gap: 0.02)

show tunnel.glowing(2), on: :black, paper: [480, 270]
```

![緑色の三角形のトンネルが、ゆっくり左右に揺れている](art)

- `polygon(3, 640)` は半径 640 の正三角形です。紙の大きさ `paper: [480, 270]` より大きいので、手前の三角形が画面の枠から迫ってくるトンネルの入口になります。
- `one.scale(0.02**t)` で、手前（`t = 0` で 1 倍）から奥（`t` が 1 に近づくにつれ 0.02 倍）へ急激に縮め、奥行きを出しています。
- `sway(every: 12, by: 60)` は 12 秒かけて左右に 60 度ずつ揺れる動きです。そこに `one_by_one(gap: 0.02)` を付けることで、奥の三角形ほど 0.02 秒ずつ遅れて動きます。

**変えてみる：** `polygon(3, 640)` を `polygon(4, 640)` にすると、四角いトンネルになります。

## 2. 数字を1つ書き換える

絵が動いているそのままの状態で、`gap: 0.02` を `gap: 0.12` に書き換えてみてください。

```ruby
require "asobi"

gate = polygon(3, 640).outlined(:springgreen, width: 1.6)
gates = gate.repeat(40).change_each { |one, t| one.scale(0.02**t) }
tunnel = gates.sway(every: 12, by: 60).one_by_one(gap: 0.12)

show tunnel.glowing(2), on: :black, paper: [480, 270]
```

![奥ほど大きく遅れて揺れ、ねじれた緑のトンネル](art)

打ち終わってから約 0.5 秒後に新しい絵へ切り替わり、奥の三角形の遅れが大きくなったぶん、トンネルがぐっとねじれます。

ここで注目してほしいのは、**動きが最初に戻らない**ことです。遊び場の上に出ている秒数も 0 に戻らず、そのまま進み続けます。

![書き換える直前（7.6秒）、直後（8.0秒）、その後（10.0秒）の比較。緑の縦線が書き換えたタイミングで、トンネルが大きくねじれている](edit.webp)
左から書き換える直前・直後・その後（緑の縦線が、書き換えたタイミングです）

**変えてみる：** `gap: 0.12` を `gap: 0.3` にすると、さらに強くねじれます。

## 3. 1行足す

今度は、いま動いているトンネルを丸ごとコピーして上下反転し、青緑に塗って重ねます。書いている途中でエラー表示が出ても、気にせず最後まで打ち続けてください。絵は止まらずに動き続けます。

```ruby
require "asobi"

gate = polygon(3, 640).outlined(:springgreen, width: 1.6)
gates = gate.repeat(40).change_each { |one, t| one.scale(0.02**t) }
tunnel = gates.sway(every: 12, by: 60).one_by_one(gap: 0.12)
twin = tunnel.flip.colored(:teal, all: true)

show (tunnel + twin).glowing(2), on: :black, paper: [480, 270]
```

![緑のトンネルに、上下反転した青緑のトンネルが重なっている](art)

足したのは `twin = ...` の 1 行と、`show` の中の `+ twin` です。

- `flip` で上下を反転させ、`colored(:teal, all: true)` で青緑に塗り替えています。すでに緑色が付いている40枚の線すべてを塗り直すため、`all: true` を付けています。

**変えてみる：** `:teal` を `:dodgerblue` にすると、鮮やかな青のトンネルが重なります。

## 4. テンポに合わせる

音楽と一緒に演奏しやすいように、秒ではなく「拍」で動きを数えるようにします。いちばん上に `bpm 120`（1 分に 120 拍、つまり 1 拍 0.5 秒）と書き、1 拍ごとに奥へ走る白い光も足します。

```ruby
require "asobi"

bpm 120
gate = polygon(3, 640).outlined(:springgreen, width: 1.6)
gates = gate.repeat(40).change_each { |one, t| one.scale(0.02**t) }
tunnel = gates.sway(beats: 24, by: 60).one_by_one(gap: 0.12)
twin = tunnel.flip.colored(:teal, all: true)
light = gates.colored(:white, all: true).flash(beats: 1, ease: :snap)
  .one_by_one(gap: beats(0.025))

show (tunnel + twin + light).glowing(2), on: :black, paper: [480, 270]
```

![白い三角形の光が、1拍ごとに手前から奥へ走り抜ける](art)

変わったのは 4 か所です。

- 先頭に `bpm 120` を足しました。
- `tunnel` の揺れを `every: 12`（12 秒）から `beats: 24`（24 拍）に書き換えました。120 BPM の 24 拍は同じ 12 秒なので、切り替えても動きが自然につながります。
- `light` を足し、`show` に `+ light` を加えました。`flash(beats: 1, ease: :snap)` は 1 拍ごとにパッと光って素早く消える動きで、そこに `one_by_one(gap: beats(0.025))` を付けることで、白い三角形の光が手前から奥へ走ります。

**変えてみる：** `bpm 120` を `bpm 90` に変えると、揺れも光もゆっくりになります。なお、途中で `bpm` を変えると揺れの 1 周の秒数が変わるため、その瞬間だけ絵の形が跳びます。本番中に跳ばせたくないときは、最初にテンポを決めておきます。

## 5. つまみを用意する

本番中、いつもコードを書く余裕があるとは限りません。手でサッと動かせるつまみ（スライダー）を 1 つ用意しておきます。

```ruby top
require "asobi"

bpm 120
turn = by(:slider, :turn)
gate = polygon(3, 640).outlined(:springgreen, width: 1.6)
gates = gate.repeat(40).change_each { |one, t| one.scale(0.02**t) }
tunnel = gates.sway(beats: 24, by: 60).one_by_one(gap: 0.12)
twin = tunnel.flip.colored(:teal, all: true).spin.by(turn)
light = gates.colored(:white, all: true).flash(beats: 1, ease: :snap)
  .one_by_one(gap: beats(0.025))

show (tunnel + twin + light).glowing(2), on: :black, paper: [480, 270]
```

![右下の turn のつまみを動かすと、青緑のトンネルだけが回転する](art)
右下の `turn` のつまみは、このページの上でも動かせます

足したのは `turn = by(:slider, :turn)` の行と、`twin` の末尾の `.spin.by(turn)` です。

- `by(:slider, :turn)` を書くと、絵の右下に `turn` というつまみが現れます（隠れているときは、絵の上でマウスを動かすと出てきます）。
- つまみをドラッグすると、青緑のトンネル（`twin`）だけが回転します。
- このあとコードを書き換えても、**つまみの位置は元に戻らず、そのまま残ります**。

**変えてみる：** `show` の行の最後に `, chromatic: turn` を足してみてください（`paper: [480, 270], chromatic: turn`）。同じつまみで、回転と一緒に色ずれの効果もかけられます。

## 6. まちがえても、絵は止まらない

ライブコーディングでいちばん気になるのは「本番中にタイプミスをしたらどうなるか」です。わざと間違えて確かめてみましょう。

白い光が自動で点滅する代わりに、`a` キーを押したときだけ走るようにします。`light` の末尾に `.when_pressed("a")` を足すところを、わざと `s` を 1 つ落として `.when_presed("a")` と書いてみてください。

画面の下に赤い帯が出て、次のように表示されます。

```text
play.rb:10  when_presed という言葉はありません（when_pressed のことですか？）。例：circle.pulse.when_pressed("a")
```

エラーの行番号と正しい言葉の候補が出ますが、**その間も、最後にうまく動いていた絵が止まらずに動き続けます**。つづりを `.when_pressed("a")` に直すと赤い帯が消え、新しい絵へ切り替わります。

```ruby
require "asobi"

bpm 120
turn = by(:slider, :turn)
gate = polygon(3, 640).outlined(:springgreen, width: 1.6)
gates = gate.repeat(40).change_each { |one, t| one.scale(0.02**t) }
tunnel = gates.sway(beats: 24, by: 60).one_by_one(gap: 0.12)
twin = tunnel.flip.colored(:teal, all: true).spin.by(turn)
light = gates.colored(:white, all: true).flash(beats: 1, ease: :snap)
  .one_by_one(gap: beats(0.025)).when_pressed("a")

show (tunnel + twin + light).glowing(2), on: :black, paper: [480, 270]
```

**キーを押すときの注意：** まず**絵を 1 回クリックしてから** `a` キーを押してください。クリックせずに押すと、コードのエディタに `a` と入力されてしまいます。

![左と中央は when_presed で赤いエラー帯が出ている間も絵が動き続けている様子、右は直して a キーを押して光が走った瞬間](mistake-ja.webp)
左：まちがえた直後（43.2 秒） / 中央：エラーのまま動き続けている（44.6 秒） / 右：直して `a` キーを押した瞬間（49.5 秒）

**変えてみる：** `.when_pressed("a")` を `.when_pressed("a", toggle: true)` にすると、`a` キーを押すたびに光の点滅がオン・オフで切り替わります。

## 7. 絵だけを見せて、録画する

コードは 6 段目のままで、見せ方だけを切り替えます。

- **全画面にする：** 絵をクリックしてから `f` キーを押します。
- **プロジェクターに映す：** 遊び場の上にある「別ウィンドウ」を押し、開いたウィンドウを 2 つ目の画面（プロジェクターなど）へ動かします。最初は 3D の夕景の中に絵とコードが出るので、そのウィンドウで次のようにキーを押します。
  1. `0` キー：平らな絵だけの表示に切り替える
  2. `C` キー：コードを隠す
  3. `F` キー：全画面にする

  自分の画面で変えたコード・つまみ・キー操作がそのまま別ウィンドウに反映され、つまみやボタンは映りません。
- **録画する：** 絵をクリックしてから `r` キーを押すと録画が始まり、もう一度押すと動画ファイルが保存されます。つまみやボタンは録画に入りません。

![手前にコードとつまみのある遊び場、奥に絵だけを大きく映した別ウィンドウ](windows-ja.webp)
手前が操作用の遊び場、奥が観客に見せる別ウィンドウ

### 知っておくこと

- **自分のパソコンで動かすとき：** `asobi sketch.rb` では、`F` キーが 1 画面で本番をするためのキーになります。絵が画面いっぱいに広がり、その上でコードを書けます。`Enter` で書き始め、`⌘+Enter`（Windows と Linux は `Ctrl+Enter`）で反映してファイルに保存、`Esc` で書くのをやめます。そのあと、`C` でコードを隠し、`F` で終わります。
- **スマホやタブレット：** 「別ウィンドウ」ボタンは、マウスのないスマホやタブレットには表示されません。
- **別ウィンドウの音：** 別ウィンドウからは音が出ません。音は自分の操作画面から鳴ります。
- **OSC と MIDI：** 遊び場は、Sonic Pi などの音楽ソフトが送る合図（OSC）を受け取れません。連携させるときは、自分のパソコンで asobi を動かします。MIDI の機材のつまみやパッドは、Chrome・Edge・Firefox なら遊び場でも使えます（[使い方](guide#controls)）。
- **キーの選び方：** `f`・`r`・`c`・`m`・`P`・`L` は asobi 自身の操作に使うキーです。`when_pressed` にはそれ以外のキーを選んでください。スペースキーは、遊び場ではページが下へスクロールすることがあるため避けています。

## おわり

数字を 1 つ変えるところから始めて、テンポ、つまみ、キー、そして見せ方まで、映像を一度も止めずに組み立てました。10 行の Ruby で、その場で弾ける映像ができあがっています。

次に読むところ：

- [はじめかた：ライブで見る、録画する](guide#live)
- [はじめかた：手元で操る](guide#controls)（つまみとキーの応用）
- [チュートリアル：asobi × Sonic Pi 連携](integrations/sonic-pi)（音楽と一緒に演奏する）
- [チュートリアル：asobi × MIDI コントローラ・DAW](integrations/midi)（つまみとパッドで絵を動かす）
