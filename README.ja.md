<div align="center">

<img src="docs/readme/header.png" alt="asobi" width="100%">

[English](README.md) · **日本語**

# Object to Art. Art to Object.

**asobi（遊び）は、外部依存ゼロで Ruby の図形から絵とループアニメーションを作るクリエイティブコーディング gem です。**<br>
Ruby の値や自作クラスを `to_art` で絵に変える（**Object to Art**）。描かれた絵を不変の Ruby オブジェクトとして持ち運び、組み合わせ、動かす（**Art to Object**）。

[![Gem Version](https://img.shields.io/gem/v/asobi?color=ff4d6d&label=gem)](https://rubygems.org/gems/asobi)
[![Downloads](https://img.shields.io/gem/dt/asobi?color=f6c177&label=downloads)](https://rubygems.org/gems/asobi)
[![Ruby 3.2 以上](https://img.shields.io/badge/Ruby-%E2%89%A5%203.2-cc342d?logo=ruby&logoColor=white)](https://www.ruby-lang.org/ja/)
[![MIT License](https://img.shields.io/badge/license-MIT-8b9cf7)](LICENSE)
[![PRs welcome](https://img.shields.io/badge/PRs-welcome-3fb950)](#不具合報告改善の提案issuepr)
[![Ruby Weekly #827 に掲載](https://img.shields.io/badge/featured%20in-Ruby%20Weekly%20%23827-e0475b)](https://rubyweekly.com/issues/827)

<a href="https://asobi.myura.me/ja/playground"><img src="https://img.shields.io/badge/%E2%96%B6%20%E3%83%96%E3%83%A9%E3%82%A6%E3%82%B6%E3%81%A7%E8%A9%A6%E3%81%99-ff4d6d?style=for-the-badge" alt="ブラウザで試す" height="36"></a>
<a href="https://asobi.myura.me/ja/guide"><img src="https://img.shields.io/badge/%E5%85%A5%E9%96%80%E3%82%AC%E3%82%A4%E3%83%89-20232e?style=for-the-badge" alt="入門ガイド" height="36"></a>
<a href="https://asobi.myura.me/ja/reference"><img src="https://img.shields.io/badge/%E3%83%AA%E3%83%95%E3%82%A1%E3%83%AC%E3%83%B3%E3%82%B9-20232e?style=for-the-badge" alt="リファレンス" height="36"></a>
<a href="https://asobi.myura.me/ja/examples"><img src="https://img.shields.io/badge/%E4%BD%9C%E4%BE%8B-20232e?style=for-the-badge" alt="作例" height="36"></a>
<a href="https://asobi.myura.me/ja/#film"><img src="https://img.shields.io/badge/32%E7%A7%92%E3%81%AE%E7%B4%B9%E4%BB%8B%E6%98%A0%E5%83%8F-20232e?style=for-the-badge" alt="32秒の紹介映像" height="36"></a>

<br>

<a href="examples/showcase/silk.rb"><img src="docs/readme/media/silk.gif" alt="Silk。黒い背景に、赤とアイボリーの細い線が絹のひだのように波打ち、中央の空間が広がったり狭まったりする。" width="100%"></a>

</div>

**Silk** のもとは、ひとつの楕円です。210個を輪に並べ、少しずつ時間をずらして揺らすと、絹のひだのように波打ちます。GIF では `fold` と `open` のつまみを自動で動かしています。[遊び場で自分でも動かしてみてください][silk]。

[silk]: https://asobi.myura.me/ja/playground#code=cmVxdWlyZSAiYXNvYmkiCmxlYWYgPSBlbGxpcHNlKDY0LCAyNDApLm91dGxpbmVkCiAgLmNvbG9yZWQoOmNvcm5zaWxrLCAiI2ZmMWM0NiIsIGFuZ2xlOiAwLCBhbGw6IHRydWUpCiAgLnN3YXkoYnk6IDEzOSkuYnkoOnNsaWRlciwgOmZvbGQpCnNpbGsgPSAobGVhZiAqIDIxMCkuY2hhbmdlX2VhY2ggZG8gfGxpbmUsIHR8CiAgcmlzZSA9IDM5ICsgNTQgKiBNYXRoLnNpbig0ICogTWF0aDo6UEkgKiB0KQogIGxpbmUubW92ZSh1cDogMTYxIC0gcmlzZSkuZHJpZnQodXA6IHJpc2UpLmJ5KDpzbGlkZXIsIDpvcGVuKQplbmQuaW5fZmFuLnN3YXkoNi40LCBieTogMzkpLm9uZV9ieV9vbmUoNi40IC8gNzApCnNob3cgc2lsay5nbG93aW5nLCBvbjogOmJsYWNrLCBwYXBlcjogWzgzMiwgNjI0XQo

```ruby
require "asobi"
leaf = ellipse(64, 240).outlined
  .colored(:cornsilk, "#ff1c46", angle: 0, all: true)
  .sway(by: 139).by(:slider, :fold)
silk = (leaf * 210).change_each do |line, t|
  rise = 39 + 54 * Math.sin(4 * Math::PI * t)
  line.move(up: 161 - rise).drift(up: rise).by(:slider, :open)
end.in_fan.sway(6.4, by: 39).one_by_one(6.4 / 70)
show silk.glowing, on: :black, paper: [832, 624]
```

## asobi で作ったもの

下の作品はどれも、そのまま動く Ruby ファイル1つです。絵を選ぶとコードを読めます。

<table>
<tr>
<td align="center" width="50%"><a href="examples/showcase/tunnel.rb"><img src="docs/readme/media/tunnel.gif" alt="暗い中心から、水色・マゼンタ・金の細い六角形がねじれながら次々に飛び出し、すみれ色の放射線の上を光が回る。" width="100%"></a></td>
<td align="center" width="50%"><a href="examples/showcase/lace.rb"><img src="docs/readme/media/lace.gif" alt="水色・すみれ色・ピンクの細い楕円が何百本も重なってリボンのように寄り集まり、中心のまわりで波打つ。" width="100%"></a></td>
</tr>
<tr>
<td align="center"><b><a href="examples/showcase/tunnel.rb">ネオンのトンネル</a></b><br>六角形24枚を <code>one_by_one</code> で次々に飛ばす · 7行</td>
<td align="center"><b><a href="examples/showcase/lace.rb">レース</a></b><br>髪の毛ほど細い楕円132本が波打つ · 6行</td>
</tr>
<tr>
<td align="center" width="50%"><a href="examples/reactions/bloom.rb"><img src="docs/readme/media/bloom.gif" alt="細い輪郭130枚が、芯のオレンジからピンク・すみれ色・青へ移りながら重なり、奥行きのある6枚花びらの花になる。動くマウスのほうへ曲がり、音楽に合わせてねじれる。" width="100%"></a></td>
<td align="center" width="50%"><a href="examples/reactions/marbles.rb"><img src="docs/readme/media/marbles.gif" alt="ガラス玉の写真が8方向に映り、赤と青の花のような模様になる。写真がすべるにつれて形が変わる。" width="100%"></a></td>
</tr>
<tr>
<td align="center"><b><a href="examples/reactions/bloom.rb">花の奥へ</a></b><br>平らな輪郭130枚を、<code>by(:mouse_x)</code> の計算で動かす · 22行</td>
<td align="center"><b><a href="examples/reactions/marbles.rb">ビー玉の万華鏡</a></b><br>写真を <code>image("marbles.jpg")</code> で読み、8枚の鏡で折りたたむ · 8行</td>
</tr>
<tr>
<td align="center" width="50%"><a href="examples/showcase/poster.rb"><img src="docs/readme/media/poster.gif" alt="RUBY IS PLAY・ASOBI・あそび と読める水色とピンクの文字の輪が8重に、光る「あそび」を囲み、明るさの波が輪を回る。" width="100%"></a></td>
<td align="center" width="50%"><a href="examples/showcase/led_wall.rb"><img src="docs/readme/media/led_wall.gif" alt="ピンクから金へ移る小さな丸い灯り2,040個の壁に、3本腕の光の渦が回る。" width="100%"></a></td>
</tr>
<tr>
<td align="center"><b><a href="examples/showcase/poster.rb">文字のポスター</a></b><br>840文字を8つの輪に並べ、光の波を走らせる · 14行</td>
<td align="center"><b><a href="examples/showcase/led_wall.rb">LED の壁</a></b><br>2,040個の灯りを少しずつずらして光らせる · 8行</td>
</tr>
<tr>
<td align="center" colspan="2"><a href="examples/reactions/self_portrait.rb"><img src="docs/readme/media/self_portrait.gif" alt="左にスケッチの Ruby コード、右にそのコードを文字の輪にした絵。ピンクのハートを囲む光る輪の上を、曲に合わせて光の帯が回る。" width="100%"></a></td>
</tr>
<tr>
<td align="center" colspan="2"><b><a href="examples/reactions/self_portrait.rb">自画像</a></b><br>自分のコードを読み、1行ずつ文字の輪にして、曲に合わせて光を回す · 18行</td>
</tr>
</table>

<p align="center">♡ asobi で遊ぶのが楽しかったら、<a href="https://github.com/sponsors/Hayato1031">開発を応援する</a></p>

## 目次

- [asobi で作ったもの](#asobi-で作ったもの)
- [asobi の考え方](#asobi-の考え方)
- [最初のスケッチを動かす](#最初のスケッチを動かす)
- [asobi を選ぶ理由](#asobi-を選ぶ理由)
- [主な機能](#主な機能)
- [作品ギャラリー](#作品ギャラリー)
- [使える言葉の一覧](#使える言葉の一覧)
- [作品の保存と録画](#作品の保存と録画)
- [既存の Ruby プログラムに組み込む](#既存の-ruby-プログラムに組み込む)
- [よくある質問](#よくある質問) · [ドキュメント](#ドキュメント) · [開発](#開発) · [Issue・PR](#不具合報告改善の提案issuepr)

## asobi の考え方

<table>
<tr>
<td width="50%" valign="top"><b>Object to Art</b><br>数値は円に、文字列はタイポグラフィに、配列や Range は横並びの図形に、自作クラスも <code>to_art</code> で絵になります。一度絵になれば、色も動きも自在につけられます。</td>
<td width="50%" valign="top"><b>Art to Object</b><br>すべての絵は不変の Ruby オブジェクトです。変数に入れ、メソッドに渡し、別の作品へ再利用できます。<code>flower.scale(0.6)</code> は元の花を変えずに新しい花を返し、<code>setup</code> や <code>draw</code> を書く必要はありません。</td>
</tr>
<tr>
<td width="50%" valign="top"><b>英語として読める</b><br><code>petal.repeat(8).in_fan.colored(:crimson, :navy)</code> は「花びらを8回繰り返し、扇状に並べ、深紅と紺で塗る」と左から順に読めます。</td>
<td width="50%" valign="top"><b>外部依存ゼロ・Ruby だけで書ける</b><br>外部ソフトは不要です。<code>gem install asobi</code> のあと <code>asobi</code> と打つとブラウザでホットリロードしながら遊べ、同じコードが<a href="https://asobi.myura.me/ja/playground">ブラウザの遊び場</a>でもそのまま動きます。</td>
</tr>
</table>

## 最初のスケッチを動かす

自分のパソコンで動かすには、**Ruby 3.2 以上**とブラウザを用意します。スケッチを置きたいフォルダで次の2行を実行してください。Ruby もターミナルも初めてなら、[何も入っていないところからの手順](https://asobi.myura.me/ja/guide#install)（Mac・Windows・Linux）があります。

```sh
gem install asobi
asobi
```

初回は次のコードが入った `play.rb` が作られ、ブラウザで花が回り始めます。すでに同名のファイルがある場合は、そのスケッチが開きます。

<table>
<tr>
<td>

```ruby
require "asobi"

flower = petal.repeat(8).in_fan.colored(:crimson, :navy)
show flower.spin(every: 8)
```

</td>
<td align="center" width="230"><img src="docs/readme/media/play.gif" alt="深紅と紺の花びら8枚の花が、ゆっくり回る。" width="200"></td>
</tr>
</table>

**花びらを増やしてみましょう。** `play.rb` の `repeat(8)` を `repeat(12)` に変えて保存すると、ブラウザの花に4枚の花びらが加わります。`every: 8` を `every: 2` にすると、今度は2秒で1回転します。終了するにはターミナルで Ctrl+C を押します。

<details>
<summary>ほかのスケッチを開く・ポートを指定する</summary>

ほかの作品を開くには、`asobi sketch.rb` のようにファイルを指定します。`require "asobi"` と `show` を書いたスケッチは `ruby sketch.rb` でも開けます。ブラウザを自分で開く場合は `asobi` コマンドに `--no-open` を付けて、ターミナルに表示された URL にアクセスしてください。`--port 5000` を付けると、5000 番から空いているポートを探します（既定は 4567 番）。OSC を受けるスケッチは 4568 番を使います。`--osc 9000` で番号を変えられ、`--osc-lan` を付けると、同じネットワークのほかの機器からの OSC も受けます。OSC を送るスケッチは 4560 番へ送ります。`--osc-to 9000` で番号を変えられます。

</details>

## asobi を選ぶ理由

例として、1枚の絵を取り上げます。回りながら小さくなる 6×6 の正方形のタイルを、2色で描きます。asobi では、これだけで書けます。

```ruby
require "asobi"
tiles = square(18).repeat(36).change_each { |s, t| s.rotate(t * 90).scale(1 - t * 0.5) }
show tiles.in_grid(6, gap: 4).colored(:tomato, :navy)
```

同じ絵を p5.js で省略せずに書くと、次のようになります。

```javascript
function setup() {
  createCanvas(400, 400);
  angleMode(DEGREES);
  rectMode(CENTER);
  noStroke();
  noLoop();
}

function draw() {
  background(255);
  translate(width / 2, height / 2);
  const n = 6, size = 18, step = size + 4;
  const origin = ((n - 1) * step) / 2;
  for (let i = 0; i < 36; i++) {
    const t = i / 36;
    push();
    translate((i % n) * step - origin, Math.floor(i / n) * step - origin);
    rotate(t * 90);
    fill(i % 2 === 0 ? "tomato" : "navy");
    square(0, 0, size * (1 - t * 0.5));
    pop();
  }
}
```

asobi では、`in_grid` が並べ方を、`change_each` が少しずつの変化を、`colored(:tomato, :navy)` が2色の交互の塗り分けを受け持ちます。[遊び場で asobi 版を開き](https://asobi.myura.me/ja/playground#code=cmVxdWlyZSAiYXNvYmkiCnRpbGVzID0gc3F1YXJlKDE4KS5yZXBlYXQoMzYpLmNoYW5nZV9lYWNoIHsgfHMsIHR8IHMucm90YXRlKHQgKiA5MCkuc2NhbGUoMSAtIHQgKiAwLjUpIH0Kc2hvdyB0aWxlcy5pbl9ncmlkKDYsIGdhcDogNCkuY29sb3JlZCg6dG9tYXRvLCA6bmF2eSkK)、数字を書き換えて何が動くか試してみてください。

## 主な機能

この節の例を試すときは、`play.rb` の先頭にある `require "asobi"` を残し、その下を例のコードに置き換えてください。

### 図形を重ねる、並べる

`petal(40, 16)` は長さ40、幅16の花びらです。`in_fan` で根元を中心に放射状に並べ、`+` で金色の円を手前に重ねます。`scale(0.6)` は元の60%の大きさの花を返します。`beside` で元の花と並べると、大きな花と小さな花がひとつの絵になります。

<table>
<tr>
<td>

```ruby
petals = petal(40, 16).repeat(8).in_fan.colored(:crimson, :navy)
flower = petals + circle(5).colored(:gold)
show flower.beside(flower.scale(0.6), gap: 12)
```

</td>
<td align="center" width="270"><img src="docs/readme/media/compose.png" alt="金色の中心を持つ深紅と紺の花が、大小ふたつ並んでいる。" width="240"></td>
</tr>
</table>

長さは絵の中での大きさを表します。表示するときは絵全体が画面に収まるように拡大・縮小されます。回転角は度で指定し、`rotate(90)` なら時計回りに4分の1回転します。

### 辺でそろえる、集まりから選ぶ

横や縦に並べると、絵の真ん中がそろいます。`align: :bottom` にすると全部が1本の線の上に立つので、数の配列がそのまま棒グラフになります。絵の集まりはリストでもあるので、一部を選び出せます。`chart.last(3)` は最後の3本の棒で、元の場所に立ったまま、色を塗れる絵のままです。

<table>
<tr>
<td>

```ruby
bars = [3, 7, 4, 9, 6, 2, 8].map { |n| rect(10, n * 8) }.to_art
chart = bars.in_row(gap: 4, align: :bottom).colored(:teal)
show chart + chart.last(3).colored(:gold)
```

</td>
<td align="center" width="270"><img src="docs/readme/media/align.png" alt="高さの違う7本の棒が、棒グラフのように1本の線の上に立つ。最初の4本は青緑、最後の3本は金色。" width="240"></td>
</tr>
</table>

`in_column` は `align: :left` と `:right` を受け取り、`beside` と `above` にも `align:` を書けます。`take`、`drop`、`first(3)`、`[2..4]`、`select { }` も `last(3)` と同じように選べます。中心以外の点を基準に回したり伸ばしたりするときは、その点を名前で書きます。`needle.rotate(30, around: :bottom)` は針を根元のまわりで回し、`bar.scale(height: 2, from: :bottom)` は棒を上へ伸ばします。

### Object to Art：Ruby の値が絵になる

`to_art` は Ruby のあらゆる値を絵に変換します。数値は円、文字列やシンボルはタイポグラフィ、配列や Range は要素順の横並び、配列の配列とハッシュは列のそろった表として表現されます。`as:` を渡すと各項を指定した図形の大きさにでき、この例ではフィボナッチ数列が成長する星の列になります。絵になったあとは、ほかの絵と同じように色を塗り、動かせます。

<table>
<tr>
<td>

```ruby
fib = [1, 1, 2, 3, 5, 8, 13, 21]
stars = fib.to_art(as: star).colored(:gold, :orange)
show stars.spin(every: 4).one_by_one, on: :black
```

</td>
<td align="center" width="270"><img src="docs/readme/media/to_art.gif" alt="黒い背景に、金色と橙色の星が小さい順に8つ並び、ひとつずつ遅れて回る。" width="240"></td>
</tr>
</table>

### Art to Object：自分のクラスが絵になる

自作クラスに絵を返す `to_art` を定義すると、そのままインスタンスを `show` に渡せます。さらに `Asobi::Art` をインクルードすると、インスタンスに対して直接 `spin` や `beside` のような合成・アニメーションメソッドを呼べます。

<table>
<tr>
<td>

```ruby
class Flower
  include Asobi::Art

  def initialize(count, color)
    @count = count
    @color = color
  end

  def to_art
    petal.repeat(@count).in_fan.colored(@color)
  end
end

show Flower.new(7, :coral).spin(every: 4)
```

</td>
<td align="center" width="230"><img src="docs/readme/media/own_class.gif" alt="珊瑚色の花びら7枚の花が回る。" width="200"></td>
</tr>
</table>

### 動きは言葉で頼む

動きも `spin`、`pulse`、`sway`、`orbit` のような言葉で付けます。この例では、輪に並べた点を `pulse` で2倍まで膨らませ、元の大きさに戻します。直後に `one_by_one` を付けると、それぞれの点が少しずつ遅れて膨らみ、波が輪を一周します。自分だけの動きは `animate` のブロックに書けます。曲に合わせるときは、先頭に `bpm 128` と書きます。どの動きの言葉も拍で数えられるようになり、`pulse(beats: 1)` なら1拍ごとに1回膨らみます。拍は、[Sonic Pi や DAW、自分の指](#曲の拍に合わせる)からも受け取れます。

<table>
<tr>
<td>

```ruby
dots = circle(5).repeat(24).in_ring.colored(:gold, :orange)
show dots.pulse(every: 2, to: 2).one_by_one, on: :black
```

</td>
<td align="center" width="230"><img src="docs/readme/media/one_by_one.gif" alt="黒い背景に輪になった金色と橙色の点。膨らむ波が輪を一周する。" width="200"></td>
</tr>
</table>

### 光、残像、色の重ね合わせ

効果もメソッドをつなぐだけです。`trail(4)` は少し前の姿を4つ、薄く残します。`glowing` はふちを光らせ、`blended(:screen)` は重なったところを明るくします。`show` に `grain: true` を付けると、絵全体にフィルムのようなざらつきが乗ります。

<table>
<tr>
<td>

```ruby
petals = petal(50, 18).repeat(8).in_fan.colored(:deeppink, :cyan)
glow = petals.spin(every: 4).trail(4).glowing.blended(:screen)
show glow, on: :black, grain: true
```

</td>
<td align="center" width="230"><img src="docs/readme/media/effects.gif" alt="黒い背景で、ピンクと水色に光る花が残像を引きながら回る。" width="200"></td>
</tr>
</table>

### 写真とロゴを使う

`image("marbles.jpg")` は、ほかの絵と同じ「絵」です。動かす、並べる、回す、万華鏡にする、どれもできます。PNG・JPG・SVG のファイル（10 MB まで）を、スケッチのあるフォルダから探します。大きさは、長い辺が 100 です。`image("marbles.jpg", 200)` や `width:`、`height:` で変えられます。`image("logo.png").colored(:hotpink)` は、ロゴの見えている所を全部塗ります。

```ruby
marbles = image("marbles.jpg", 200).rotate(by(:mouse_x) * 90).move(right: 40, up: 50)
show marbles.kaleidoscope(8).spin(every: 30), on: :black
```

`marbles.jpg` は [examples/reactions](examples/reactions/) にあります。スケッチの隣にコピーするか、自分の写真を使ってください。保存した `.html` や `.svg` には、写真も一緒に入ります。写真には、撮った場所や時刻が記録されていることがあります。asobi が表示や保存に使う写しには、その記録を入れません。遊び場では、**ファイルを選ぶ**で自分の写真を選ぶか、画面にドロップします。写真の名前はコードに自動で入ります。写真はそのタブの中だけにあり、共有リンクには入りません。

### 画面全体に効果をかける

`show` に1語足すだけで、背景も含めた画面全体に効果がかかります。`crt:` は古いテレビ、`chromatic:` は赤・緑・青のずれ、`glitch:` は画面の乱れ、`pixelated:` は大きな四角い画素、`feedback:` は前の画面を少し大きく回して重ねる残像です。`true` はその効果にちょうどよい強さ、0 から 1 の数は自分で決めた強さです。値を渡すと、再生しながら強さが動きます。この例では、曲の低い音で花がふくらみ、拍ごとに色がずれます。

```ruby
play "beat.wav"
petals = petal(50, 18).repeat(12).in_fan.colored(:hotpink, :cyan)
flower = petals.spin(every: 8).pulse(to: 1.3).by(:music, :low)
show flower.glowing, on: :black, crt: true, chromatic: on_beat(:music), feedback: 0.3
```

効果がかかるのは絵だけで、その上のつまみやメーターにはかかりません。効果は WebGL で描きます。録画にも、`save("x.html", crt: true)` で保存したページにも効果が入りますが、止まった絵の `.svg` には入りません。

### 拍に合わせ、さまよい、映し合う

VJ 用のスケッチです。`bpm 128` でテンポを決め、`animate(beats: 8)` で2小節ごとにループさせ、`pulse(beats: 1)` で拍ごとに脈打たせます。その中で `noise` が、波の糸1本ずつに、なめらかに移ろう高さと角度を与えます。`loop: t` を渡しているので、ループの終わりにはぴったり最初の値に戻り、継ぎ目ができません。`kaleidoscope(6)` は真上のすぐ右の1切れを切り取り、鏡で映し合う6組にして一周に並べます。3本の糸が、形を変え続けるレースになります。

```ruby
bpm 128
lace = wave.repeat(3).animate(beats: 8) do |threads, t|
  threads.change_each do |_, _, i|
    height = 6 + 24 * noise(i, loop: t, radius: 0.35, seed: 2)
    angle = -6 + 42 * noise(i, 4, loop: t, radius: 0.35, seed: 2)
    wave(80, height, 3).outlined(:white, width: 0.4).rotate(90).move(up: 40 + i * 10).rotate(angle)
  end
end
show lace.kaleidoscope(6).colored(from: :cyan, to: :hotpink, around: true).glowing(2).pulse(beats: 1, to: 1.04), on: :black
```

<p align="center"><img src="docs/readme/media/kaleidoscope.gif" alt="黒い背景で、3本の波の糸が6方向に映し合い、中心のシアンから薄紫、外側のホットピンクへ色の移る細いレースになる。レースは形を変え続け、拍ごとに少しふくらむ。" width="320"></p>

シアンからホットピンクへのグラデーションは Oklab という色空間で混ぜるので、真ん中は灰色ではなく澄んだ薄紫になります。`shift_color` も同じ混ぜ方です。動かしたまま `bpm` や `noise` の中の数、`kaleidoscope` の `6` を書き換えてみてください。新しいレースができるまで、ライブ表示は前のレースを動かし続けます。このスケッチは [examples/kaleidoscope_lace.rb](examples/kaleidoscope_lace.rb) にあり、[サイトの作例ページ](https://asobi.myura.me/ja/examples/kaleidoscope-lace)で動きを見られます。

### クリック、マウス、音に反応する

動きのあとに「だれが動かすか」を書くと、時計の代わりに、クリックやマウスや音がその動きを進めます。`when_clicked` はクリックで1回、`when_pressed("a")` はキーを押すと1回動きます。`when_hovered` はマウスが上に来るたびに1回動き、離れても最後まで動きます。`while_hovered` はマウスが乗っている間だけ動き、離れると止まります。タッチの画面では、なぞる指がマウスの代わりになります。`by` は値に合わせて動きの途中を選びます。`by(:mouse_x)` ならマウスの左右です。

```ruby
dot = circle(8).colored(:deeppink)
dots = dot.pulse(to: 2).when_clicked.repeat(8).in_ring(60)
needle = star(radius: 30).colored(:gold).spin.by(:mouse_x)
show dots + needle, on: :black
```

押した点だけが膨らみ、星はマウスの左右に合わせて回ります。反応を付けた答えも絵なので、並べることも、さらに動かすこともできます。ブラウザの中で Ruby は動いていないので、保存した HTML でも同じように反応します。

音にも反応します。次の例は、マイクが聞いた音で動く VJ 用のスケッチです。

```ruby
burst = star(points: 8, radius: 60, inner: 24).colored(:deeppink)
bass = burst.pulse(to: 1.6).by(:mic, :low).spin(every: 8)
kick = ring(radius: 90, thickness: 3).colored(:cyan).pulse(every: 0.4, to: 1.3).on_beat
show bass.on(kick).glowing, on: :black, controls: false
```

`by(:mic, :low)` は低音の強さで星を膨らませます。`:mid` と `:high` は中音と高音、`:pitch` は音の高さ、何も付けなければ音量です。`on_beat` は拍が聞こえるたびに1回動きます。ブラウザの決まりで、マイクは画面を1回クリックしてから開きます。`controls: false` を付けると録画とコードのボタンが出なくなります。**F** キーで、絵が画面いっぱいに広がります。

### 値で計算する

動きの後ろではなく単独で書いた `by` は「値」です。0 から 1 の数で、再生しながら変わります。単独で書いた `on_beat`、`on_osc("/kick")`、`on_midi(note: 36)`、`when_pressed("1")` も値です。値は計算でき、絵の言葉が数を取る所なら、どこにでも書けます。たとえば `circle(10 + low * 40)` です。使える計算は `+ - * / **` と `abs`、`clamp(0, 30)` です。ブラウザが再生しながら計算するので、Ruby は動き直しません。

```ruby
x = by(:mouse_x) - 0.5
y = by(:mouse_y) - 0.5
rings = (1..20).map do |i|
  color = hsl(180 + i * 8, 80, 65)
  circle(104 - i * 5).outlined(color, width: 0.6).move(right: x * i * 6, down: y * i * 6)
end
show rings.reduce(:+), on: :black
```

マウスを動かすと、20本の細い輪がずれて、トンネルになります。値は画面効果の強さ（`glitch: by(:music, :low) * 0.5`）にも、動きの `by`（`flower.pulse.by(low * 2)`）にも渡せます。この2つでは、値は 0 から 1 の間におさまります。値は変数に入れておくと、いくつものものを一緒に動かせます。

値を書けない所もあります。個数（`repeat(low * 10)`）、時間（`spin(every: low)`）、動きの言葉の数（`pulse(to: low)`）、背景の色です。1つの数が追える値は1つだけですが、`move` は横と縦で別の値を書けます。`Math.sin(low)`、`low.round`、`low > 0.5` のような Ruby の書き方にも、値は使えません。どの場合も、エラーが代わりの書き方を教えます。黙って通るのは `if low`（いつも真）と `"#{low}"`（コードの文字になる）だけです。

### 曲を帯に分ける

`by` の値に `bands:` を付けると、音を低い音から高い音までの帯に分けて、帯ごとに1つずつ値をくれるので、スペクトラムが4行で書けます。`map` で棒ごとに帯を渡し、`pulse(height: 4, from: :bottom)` で棒を足もとから伸ばし、`to_art(align: :bottom, gap: 2)` で棒を1本の線の上に立てます。

```ruby
play "beat.wav"
bar = rect(6, 40).pulse(height: 4, from: :bottom)
bars = by(:music, bands: 32).map { |band| bar.by(band) }
show bars.to_art(align: :bottom, gap: 2).colored(from: :cyan, to: :hotpink), on: :black, crt: true
```

`:mic` にすれば部屋の音のスペクトラムになり、帯は64本まで分けられます。帯の1つ1つもふつうの値なので、動きの `by` にも画面効果にも渡せます。たとえば `glitch: by(:music, bands: 32).first`。

### 音を鳴らす

`play` は曲のファイルをくり返し流し、`sounding` は反応が始まるたびに音を鳴らします。

```ruby
play "beat.wav"
notes = [:c4, :e4, :g4, :c5]
keys = notes.map { |note| circle(18).colored(:gold).pulse(to: 1.4).when_clicked.sounding(note) }
beat = ring(radius: 90, thickness: 3).colored(:cyan).pulse(every: 0.4, to: 1.2).on_beat(:music)
show keys.to_art.in_row(gap: 16).on(beat), on: :black
```

金色の丸を押すと、ド・ミ・ソ・ドが鳴ります。音階は `:c4` や `"C#4"` のように書き、ほかに `:pop` `:kick` `:snare` `:hat` `:clap` `:bell` の6つの音があります。どれも asobi がブラウザの中で作る音なので、音のファイルは要りません。

`by(:music)` と `on_beat(:music)` は、asobi 自身が鳴らしている音を聞きます。この例の輪は、流している曲の拍で広がります。マイクがなくても、曲に合わせて絵を動かせます。

`beat.wav` は [examples/reactions](examples/reactions/) にある4秒のループです。自分の曲を使うときは、スケッチと同じフォルダに置いて、ファイル名を書き換えてください。スケッチを書き換えて保存しても、同じ曲なら途切れずに流れ続けます。音は画面を1回クリックすると出て、**M** キーで消せます。

### 手元で操る：つまみ、スイッチ、メーター

`by(:slider, :size)` と書くと、絵の右下に size という名前のつまみ（0 から 1）が出ます。つまみは 0 から始まります。`by(:slider, :size, start: 0.5)` なら真ん中から始まります。`when_pressed("1", toggle: true)` は、押すたびに動きを入れたり切ったりします。切ったときは、いまの1回転を終えてから休みます。単独で書いたスイッチは値になるので、画面効果も入れたり切ったりできます。

```ruby
size = by(:slider, :size)
flower = petal(40, 16).repeat(8).in_fan.colored(:hotpink, :gold).pulse(to: 2.5).by(size)
show flower.spin(every: 2).when_pressed("1", toggle: true), on: :black,
     glitch: when_pressed("g", toggle: true)
```

つまみを動かすと花がふくらみ、**1** キーで回る・止まる、**G** キーで画面が乱れます。つまみは、ライブ表示・遊び場・保存した HTML・サイトのページに出て、`controls: false` でも消えません。**P** キーは曲ごと絵を一時停止し（つまみは効いたまま）、**L** キーは絵が聞いている音のメーターを出します。本番の前に、マイクを確かめるのに使います。別ウィンドウにはつまみは出ませんが、手元のつまみに合わせて動きます。

### ほかの音の道具とつなぐ：OSC

OSC は、音の道具どうしが短いメッセージを送り合う決まりです。メッセージは、`/kick` のようなアドレス（宛名）と、数や文字でできています。Sonic Pi、TidalCycles、Strudel、TouchOSC、Ableton（Max for Live か TouchOSC を通して）が送れます。`by(:osc, "/bass")` は、アドレス `/bass` に届いた最初の数（0 から 1）の値です。`on_osc("/kick")` は、`/kick` にメッセージが届くたびに 1 になり、半秒で 0 に戻ります。どちらも画面効果に渡せます。`ring.flash.on_osc("/kick")` は、メッセージが届くたびに動きを1回再生します。

```ruby
bass = by(:osc, "/bass")
flower = petal(40, 16).repeat(8).in_fan.colored(:hotpink, :gold).pulse(to: 2.5).by(bass)
show flower.spin(every: 6), on: :black, glitch: on_osc("/kick")
```

Sonic Pi からは、ライブ表示が待っている 4568 番に送ります（ほかの設定は要りません）。ブラウザで試せるデモと手順は [Sonic Pi のページ](https://asobi.myura.me/ja/integrations/sonic-pi) にあります。

```ruby
use_bpm 120
use_osc "127.0.0.1", 4568
live_loop :beat do
  osc "/kick"
  osc "/bass", rand
  sleep 1
end
```

`by(:osc, "/note", in: 0..127)` は、ノート番号を 0 から 1 にします。**L** キーで、どのアドレスにどんな数が届いているか見えます。スケッチが使っていないアドレスが届くと、ターミナルが教えます。同じネットワークのスマホやタブレットから受けたいときは `--osc-lan` を付けます（信頼できるネットワークでだけ）。遊び場と保存した HTML は OSC を受けないので、値は 0 のままです。大きめの作例は [examples/reactions/sonic_pi.rb](examples/reactions/sonic_pi.rb) にあります。

asobi から OSC を送ることもできます。動きのあとに `.sending("/step")` を書くと、くり返しが始まるたびに `/step` を送ります。`one_by_one` があれば、写しがそれぞれ自分の番で、何番目か（0 から）を付けて送ります。`when_clicked` や `when_hovered` などの反応のあとに書くと、反応した瞬間に送ります（`.when_clicked.sending("/note", 60)`）。`send_osc "/cutoff", by(:slider, :cutoff) * 70 + 60` は、値が変わるたびに送ります。

送り先は、同じパソコンの Sonic Pi（127.0.0.1 の 4560 番）です。変えるときは `asobi sketch.rb --osc-to 9000`、ほかの機器なら `--osc-to 192.168.1.5:9000` と打ちます。送り先を決められるのはコマンドだけで、スケッチには書けません。もらったスケッチが、知らないうちに家の中の機器へ送らないようにするためです。遊び場と保存した HTML は何も送りませんが、絵はふつうに動きます。**L** キーで、送り先と、送っているアドレスが見えます。

行って帰る例です。輪の点が1つ光るたびに Sonic Pi で音が鳴り、Sonic Pi のキックで外側の輪がふくらみます。スケッチを `asobi` で動かしてから、2つめのコードを Sonic Pi に貼って Run を押してください。

```ruby
dots = circle(5).colored(:hotpink).repeat(16).in_ring(70)
kick = ring(radius: 90, thickness: 3).colored(:cyan)
show dots.flash(beats: 4).one_by_one.sending("/step") + kick.scale(1 + on_osc("/kick") * 0.4), on: :black
```

```ruby
use_bpm 120
use_osc "127.0.0.1", 4568
live_loop :steps do
  use_real_time
  i, = sync "/osc*/step"
  synth :pluck, note: scale(:e3, :minor_pentatonic, num_octaves: 3)[i]
  osc "/kick" if i % 4 == 0
end
```

<p align="center"><a href="examples/reactions/harp.rb"><img src="docs/readme/media/harp.gif" alt="黒の上に、琥珀色から水色へ移る光の弦が15本並ぶ。ポインタが通ると、弦が1本ずつ大きく揺れ、ゆっくり静まる。" width="480"></a></p>

この[光のハープ](examples/reactions/harp.rb)は、`when_hovered` と `sending` を合わせたものです。マウスで弦をなぞると、Sonic Pi が1本ずつ鳴らします。

### 曲の拍に合わせる

`bpm`（1分あたりの拍の数）は、再生しながら外の拍を受け取れます。`beats:` や `beats(4)` で書いた動きは、`one_by_one` や `trail` の間隔もいっしょに、全部その拍についていきます。秒で書いた動きは、間隔も秒のままです。

```ruby
bpm on_osc("/beat"), start: 128
dots = circle(5).colored(:hotpink).repeat(16).in_ring(70)
middle = star(radius: 24).colored(:gold).pulse(beats: 1, to: 1.5)
show dots.flash(beats: 4).one_by_one + middle, on: :black
```

Sonic Pi からは、1拍ごとにメッセージを1つ送ります。`tick` が拍を数えるので、何拍目かも絵に伝わります。

```ruby
use_osc "127.0.0.1", 4568
live_loop :beat do
  use_bpm 128
  osc "/beat", tick
  sleep 1
end
```

128 を 140 に変えて Run を押すと、絵は4拍ほどで追いつきます。Sonic Pi を止めても、絵は最後の速さで動き続けます。

| 書き方 | 拍の出どころ |
| --- | --- |
| `bpm on_osc("/beat")` | Sonic Pi など、1拍ごとに OSC を1つ送れるもの |
| `bpm on_midi(:clock)` | MIDI クロックを送る DAW（作曲ソフト）、ドラムマシン、DJ ソフト |
| `bpm when_pressed("t")` | 自分の指。曲に合わせてキーをたたく |

`start:` は、最初の拍が届くまでのテンポです。書かなければ 120 です。**L** キーで、いまのテンポと拍の出どころが見えます。

### MIDI の機材で動かす

MIDI は、つまみ・パッド・鍵盤がコンピューターと話すためのしくみです。`by(:midi, cc: 21)` は、つまみやフェーダーについていく 0 から 1 の値です。`on_midi(note: 36)` は、パッドや鍵をたたくたびに動きを1回再生します。

```ruby
size = by(:midi, cc: 21)
flower = petal(40, 16).repeat(8).in_fan.colored(:hotpink, :gold).spin(every: 8)
halo = ring(radius: 90, thickness: 3).colored(:cyan).flash.on_midi(note: 36)
show flower.scale(0.5 + size) + halo, on: :black
```

機材をつないで絵を1回クリックし、ブラウザがたずねたら MIDI を許可します。番号は機材ごとに違います。**L** キーを押してつまみやパッドに触ると、`cc 21 0.50` のように番号が出るので、それをコードに書きます。`on_midi(note: 36, toggle: true)` なら、パッドがスイッチになります。1つの絵で使えるつまみ・パッド・鍵は、合わせて32個までです。

使えるブラウザは Chrome・Edge・Firefox で、ライブ表示でも遊び場でも動きます。保存した HTML で使えるのは、Chrome と Edge です。Safari に MIDI はありませんが、絵はそのまま動きます。くわしくは [MIDI のページ](https://asobi.myura.me/ja/integrations/midi)にあります。

### 保存するたびに、絵が変わる

スケッチを実行している間、asobi はファイルを見張っています。エディタで保存すると、ページを読み込み直さなくても絵が差し替わります。アニメーションの時計は止まらないので、動きを見ながら数字を調整できます。新しい動きを作っている間は前の動きが流れ続け、隅に小さな点が灯ります。できあがった瞬間に、曲ごと新しい動きに入れ替わります。

| ライブ表示中の操作 | 結果 |
| --- | --- |
| **0** キーを押す | 絵だけをウィンドウいっぱいに出します。ライブ表示はこの状態で始まります。 |
| **1** か **3** キーを押す | コードを絵の隣に並べます。左にコード、右に絵です（縦長のウィンドウでは上に絵）。 |
| **C** キーを押す | コードを出したり消したりします。絵だけのときは絵の上に重なり、いま書き換えた行が光ります。 |
| **F** キーを押す | [本番モード](#絵の上で書く本番モード)。絵が画面いっぱいに広がり、ほかには何も出ません。もう一度押すと終わります。 |
| **Enter** キーを押す、コードをクリックする | その場でコードを書き始めます。 |
| **⌘+Enter**（Windows と Linux は **Ctrl+Enter**）を押す | 書いたものをファイルに保存して、絵に反映します。 |
| **Esc** キーを押す、絵をクリックする | 書くのをやめます。コードは残り、キーの操作に戻ります。 |
| **Ctrl+Shift+H** を押す | コードをすぐに隠したり、戻したりします。書いている途中でも効きます。 |
| **Tab** キーを押す | 手元の操作を出したり、しまったりします。テンポ、つまみ、絵が使うキーが並びます。書いている間は字下げです。 |
| **R** キーを押し、もう一度押す | 録画を開始し、2回目で動画をダウンロードします。対応ブラウザに応じて MP4 または WebM になります。asobi が鳴らした音も入ります。 |
| **M** キーを押す | asobi が鳴らす音を消します。もう一度押すと戻ります。 |
| **P** キーを押す | 曲や音の値も含めて、絵ごと一時停止します。つまみは効いたままです。もう一度押すと、止めたところから続きます。 |
| **L** キーを押す | 絵が聞いているものの小さなメーターを出したり消したりします。音（低い音・中くらいの音・高い音と、拍のランプ）、テンポ、OSC の受けるアドレスと送るアドレス、MIDI の機材から届いたものが並びます。 |
| マウスを動かす | 数秒だけ上に小さなバーが出て、同じ操作と「別ウィンドウ」のボタンが並びます。 |
| 「別ウィンドウ」を選ぶ | プロジェクター用のきれいな2つ目のウィンドウが開きます。同じ絵とコードを映し、ボタンも音も出さないので、曲は自分のウィンドウから1回だけ流れます。反応する絵は別ウィンドウでもそのまま動きます。つまみは出ませんが、手元のつまみに合わせて動きます。 |
| エラーのあるスケッチを保存する | 直前に描けた絵が残り、その下にエラーメッセージが表示されます。メッセージには、直し方の例も書かれています。 |

### 絵の上で書く本番モード

本番は1画面でできます。**F** キーで、絵が画面いっぱいに広がります。使うキーが画面の下に数秒だけ出て、そのあとはマウスを動かしても何も出ません。**Enter** キーで、絵の上に重なったコードを書き始めます。**⌘+Enter**（または **Ctrl+Enter**）で反映します。間違えても止まりません。前の絵が動き続け、エラーは画面の下に1〜2行だけ出ます。書いている間も、MIDI と OSC は効きます。

反映したものは、手元のファイルに保存されます。その間にエディタでファイルが変わっていたら、上書きする前に知らせます。**F** を押さず、ウィンドウのままでも書けます。全画面の **Esc** は、Chrome と Edge では asobi が受け取ります。ほかのブラウザでは全画面が終わるので、書くのをやめるときは絵をクリックします。

書けるのは、asobi が開いたウィンドウだけです。書く先も、起動したスケッチだけです。このウィンドウは、`asobi` を実行するたびに変わる合言葉を持っています。Linux と `--no-open` のときは、ターミナルに出る、最後に `#` と合言葉の付いた住所を開きます。この住所は人に見せないでください。遊び場・保存した HTML・別ウィンドウからファイルに書くことはありません。

## 作品ギャラリー

どの作品も、1つの Ruby ファイルです。画像を選ぶとコードを読めます。リポジトリをクローンして `asobi examples/showcase/phyllotaxis.rb` のように実行すると、手元で動きます。

<table>
<tr>
<td align="center" width="33%"><a href="examples/showcase/phyllotaxis.rb"><img src="docs/readme/media/phyllotaxis.gif" alt="金色からピンクへ色が移る400個の種が、ひまわりのようならせんに並び、中心から外へ波打つ。" width="100%"></a></td>
<td align="center" width="33%"><a href="examples/showcase/type_rings.rb"><img src="docs/readme/media/type_rings.gif" alt="生成りの紙の上で、英語とひらがなの文字が3重の輪になり、互い違いに回る。中央で赤いハートが脈打つ。" width="100%"></a></td>
<td align="center" width="33%"><a href="examples/showcase/orbits.rb"><img src="docs/readme/media/orbits.gif" alt="光る太陽のまわりを、4つの惑星が尾を引きながら回る。" width="100%"></a></td>
</tr>
<tr>
<td align="center"><b><a href="examples/showcase/phyllotaxis.rb">ひまわりの種</a></b><br>400個の円を <code>in_spiral</code> で並べる · 3行</td>
<td align="center"><b><a href="examples/showcase/type_rings.rb">文字の輪</a></b><br>1文字ずつ <code>in_ring</code> に並べて回す · 12行</td>
<td align="center"><b><a href="examples/showcase/orbits.rb">惑星</a></b><br>自作の <code>Planet</code> が <code>to_art</code> で絵になる · 10行</td>
</tr>
</table>

<table>
<tr>
<td align="center" width="33%"><a href="examples/showcase/moire.rb"><img src="docs/readme/media/moire.gif" alt="水色からピンクへ移る細い同心円が2組重なり、片方が回って息づくと、曲がったモアレの縞が画面いっぱいにうねる。" width="100%"></a></td>
<td align="center" width="33%"><a href="examples/showcase/seigaiha.rb"><img src="docs/readme/media/seigaiha.gif" alt="藍色の線で描いた青海波の模様。水色の波が、段から段へ流れていく。" width="100%"></a></td>
<td align="center" width="33%"><a href="examples/showcase/bubble_sort.rb"><img src="docs/readme/media/bubble_sort.gif" alt="ばらばらに並んだ色とりどりの棒が、隣どうしの入れ替えを繰り返して、短い順に整っていく。" width="100%"></a></td>
</tr>
<tr>
<td align="center"><b><a href="examples/showcase/moire.rb">モアレ</a></b><br>同心円を2組重ね、片方を <code>orbit</code> で回す · 4行</td>
<td align="center"><b><a href="examples/showcase/seigaiha.rb">青海波</a></b><br>輪を半分ずつずらして重ね、<code>shift_color</code> で波を流す · 7行</td>
<td align="center"><b><a href="examples/showcase/bubble_sort.rb">バブルソート</a></b><br>配列の入れ替え1回ごとに <code>to_art</code> で絵にする · 12行</td>
</tr>
</table>

ほかに、1,100粒の種が腕に巻く[銀河](examples/showcase/galaxy.rb)と、240本の棒が1本ずつ別の拍で跳ねる[曲のないスペクトラム](examples/showcase/spectrum.rb)があります。

公式サイトの作例は、ブラウザの中でそのまま書き換えられます。画像を選び、「遊び場で開く」を押してください。

| 花 | ハートの窓 |
| :---: | :---: |
| [![金色の中心のまわりを、深紅と紺の花びらが回る。](docs/readme/flower.gif)](https://asobi.myura.me/ja/examples/flower) | [![ハート形の窓の向こうで、赤から金色へ変わるしま模様が回る。](docs/readme/through_a_heart.gif)](https://asobi.myura.me/ja/examples/through-a-heart) |
| [`in_fan`](examples/flower.rb) | [`clipped_by`](examples/through_a_heart.rb) |
| **夜空** | **ワームホール** |
| [![光る満月のそばで、金色の星がまたたく。](docs/readme/night_sky.gif)](https://asobi.myura.me/ja/examples/night-sky) | [![細いネオンの輪がトンネルになってあちこちへ曲がり、その中をシアンとピンクの色の波が流れる。](docs/readme/wormhole.gif)](https://asobi.myura.me/ja/examples/wormhole) |
| [`fade`](examples/night_sky.rb) | [`noise`](examples/wormhole.rb) |

ほかの作例は [examples フォルダ](examples/README.md)と[サイトの作例ページ](https://asobi.myura.me/ja/examples)にあります。

## 使える言葉の一覧

引数と既定値は[リファレンス](https://asobi.myura.me/ja/reference)で調べられます。数字を省くと、ちょうどよい値が使われます。

| やりたいこと | 言葉 |
| --- | --- |
| **形を作る** | `circle` `ellipse` `rect` `square` `triangle` `polygon` `star` `line` `text` |
| **遊びの形** | `heart` `petal` |
| **写真とロゴ** | `image("cat.jpg")`（PNG・JPG・SVG）。大きさは数か `width:` `height:` |
| **線を描く** | `arc` `wave` `ring` `path` |
| **重ねる・並べる** | `+` `on` `under` `beside` `above` `repeat`（`*`）、辺でそろえる `align:` |
| **配置する** | `in_row` `in_column` `in_grid` `in_ring` `in_fan` `in_spiral` `scattered` `change_each`、棒グラフは `in_row(align: :bottom)` か `to_art(align: :bottom, gap: 2)` |
| **集まりから選ぶ** | `take` `drop` `first(n)` `last(n)` `[1..3]` `select` `reject`（元の場所のまま、絵のまま。動いていても選べる） |
| **形を変える** | `move` `rotate` `scale` `mirror` `flip`、基準の点を選ぶ `rotate(30, around: :bottom)` `scale(2, from: :bottom)` |
| **色を付ける** | `colored` `outlined` `stroke` `opacity` `hsl`、グラデーションは `colored(from: :gold, to: :crimson)`（Oklab で混ぜるので途中も鮮やか） |
| **効果をかける** | `glowing` `blurred` `blended` `shadowed` `clipped_by` `kaleidoscope` `trail`、ざらつきは `show` の `grain: true` |
| **動かす** | `spin` `pulse` `sway` `orbit` `fade` `flash` `bounce` `drift` `shift_color` `animate` `one_by_one`、拍で数える `bpm` と `beats:`（`beats(4)`） |
| **外の拍に合わせる** | `bpm on_osc("/beat")` `bpm on_midi(:clock)` `bpm when_pressed("t")`、届くまでのテンポは `start:` |
| **動き方を整える** | 速さの付け方 `ease:`（`:smooth` `:linear` `:snap` `:bounce`）、3色以上を巡る `shift_color(:magenta, :cyan, :gold)`、点から一方向に伸ばす `pulse(height: 4, from: :bottom)` |
| **なめらかに変える** | 0 から 1 のなめらかな乱数 `noise(x, y)`、`animate` の中で継ぎ目なくループする `noise(x, loop: t)` |
| **反応させる** | `when_clicked` `while_hovered` `when_hovered` `when_pressed` `on_beat`、値に合わせる `by`（`:mouse_x` `:mouse_y` `:mic` `:music`）、帯ごとの値 `by(:music, bands: 32)` |
| **MIDI で動かす** | つまみとフェーダーは `by(:midi, cc: 21)`、パッドを押す強さは `by(:midi, note: 36)`、たたくたびに動かすのは `on_midi(note: 36)`（`toggle: true` でスイッチ）。**L** で番号が見える |
| **OSC を受ける** | 値は `by(:osc, "/bass")` と `by(:osc, "/note", in: 0..127)`、跳ねる値は `on_osc("/kick")`（動きの後ろに書くと、届くたびに1回再生）。`asobi --osc N` と `--osc-lan`。**L** で届いたものが見える |
| **値で計算する** | `by(...)` `on_beat` `on_osc` `on_midi` `when_pressed` の値に `+ - * / **` `abs` `clamp`。数を書く所にそのまま書ける |
| **手元で操る** | つまみ `by(:slider, :size)`（始まりは `start:`）、スイッチは `when_pressed` と `when_clicked` の `toggle: true`、使い回す値は単独で書いた `by(...)` `on_beat` `when_pressed("1")`。**P** で一時停止、**L** で音のメーター |
| **OSC を送る** | 動きや反応のあとに `sending("/step")`、値は `send_osc`。`asobi --osc-to N`。**L** で送り先とアドレスが見える |
| **音を鳴らす** | `play` で曲、`sounding` で効果音と音階 |
| **値を絵にする** | 数値・配列・範囲・ハッシュ・文字列・シンボルの `to_art`、自作クラスに定義する `to_art` |
| **画面に効果をかける** | `show` の `crt:` `chromatic:` `glitch:` `pixelated:` `feedback:`。強さは `true`、0 から 1 の数、値 |
| **表示する・保存する** | `show`（`on:` で背景色、`paper:` で用紙の寸法、`controls: false` でボタンなし）、`save` で SVG または HTML、`at` で途中の1コマ、0.3 と同じ描き方の `renderer: :svg` |

## 作品の保存と録画

静止画は SVG、アニメーションはブラウザでそのまま再生できる HTML に保存できます。次の例は、スケッチを実行したディレクトリに2つのファイルを書き出し、同じアニメーションをライブ表示します。

```ruby
flower = petal.repeat(8).in_fan.colored(:crimson, :navy)
motion = flower.spin(every: 4)

flower.save("flower.svg")
motion.save("flower.html")
show motion
```

アニメーションの途中を静止画にするには、`motion.at(1).save("frame.svg")` のように秒数を指定します。動画にするには、ライブ表示で **R** キーを押して録画します。

反応する絵は、保存した HTML でも反応します。`play` で流す曲も HTML の中に入るので（20MB まで）、ファイル1つで音ごと渡せます。つまみも使え、画面効果も入ります（`motion.save("flower.html", crt: true)`）。SVG には、反応する前の止まった絵が、効果なしで入ります。

## 既存の Ruby プログラムに組み込む

`require "asobi"` を使うと、`circle` などをトップレベルで呼べるようになり、数値や配列に `to_art` が加わります。既存のプログラムで Ruby の標準クラスを拡張せずに使うには、`asobi/pure` を読み込みます。次のコードを `export.rb` として保存し、同じフォルダで `ruby export.rb` を実行すると、紺色の星を3つ並べた `stars.svg` ができます。

```ruby
require "asobi/pure"

stars = Asobi.art([3, 1, 4], as: Asobi.star)
stars.colored(:navy).save("stars.svg")
```

## ドキュメント

| 読みたいもの | 場所 |
| --- | --- |
| **Object to Art / Art to Object** を順番に学ぶ | [入門ガイド](https://asobi.myura.me/ja/guide) ([Markdown](https://asobi.myura.me/ja/guide.md)) |
| 図形・配置・動きと既定値を調べる | [リファレンス](https://asobi.myura.me/ja/reference) ([Markdown](https://asobi.myura.me/ja/reference.md)) |
| インストールせずにブラウザで試す | [遊び場](https://asobi.myura.me/ja/playground) |
| 1ファイルで動くスケッチを読む | [作例一覧](examples/README.md) |
| AI エージェントに完全な API コンテキストを渡す | [llms.txt](https://asobi.myura.me/llms.txt) · [llms-full.txt](https://asobi.myura.me/llms-full.txt) · [SKILL.md](https://asobi.myura.me/.well-known/agent-skills/asobi/SKILL.md) |
| Ruby 以外の言語から asobi の再生画面で描く | [Canvas Reel v1（JSON の仕様書、英語）](docs/canvas-reel-v1.md) |
| 設計の理由を知る | [設計書](DESIGN.md) · [設計思想の解説記事（Qiita）](https://qiita.com/Myura/items/2b672011114817439ac5) · [英語の解説記事（DEV）](https://dev.to/myura1031/what-if-every-ruby-object-answered-toart-designing-an-easy-fast-fun-creative-coding-gem-3apk) |
| 変更の履歴を見る | [CHANGELOG](CHANGELOG.md) |

## よくある質問

**Q: asobi とは何ですか？**

asobi（遊び）は、Ruby 3.2 以上だけで動くクリエイティブコーディング用 gem です。SVG の静止画やループアニメーションを生成でき、クリック・マウス・キー・マイク・曲に反応させることもできます。ローカルでのライブコーディングにも、ruby.wasm によるブラウザ上の遊び場にも対応しています。

**Q: 「Object to Art. Art to Object.」とはどういう意味ですか？**

Object to Art は、数値・文字列・配列・ハッシュや `to_art` を定義した自作クラスなど、あらゆる Ruby オブジェクトがそのまま絵になることを表します。Art to Object は、返ってきた絵もキャンバスに消えず不変の Ruby オブジェクト（`Asobi::Art`）として扱えることを意味し、変数への代入、再合成、配列化、アニメーションを状態事故なしに行えます。

**Q: p5.js や Processing、Ruby 2D との違いは何ですか？**

p5.js や Processing は `setup` / `draw` の中でミュータブルなキャンバス状態（`fill`、`translate`、`push`/`pop`）を命令的に更新し、Ruby 2D は SDL ウィンドウ上の可変オブジェクトを書き換えます。asobi はキャンバス状態やネイティブ依存を持たず、すべての図形と動きを英語のように読める不変の Ruby オブジェクトとして組み立てます。

**Q: クリックや音楽、マイクに反応させたり、音を鳴らしたりできますか？**

できます。動きのあとに1語足すと、時計の代わりに何がコマを進めるかを決められます。`when_clicked`、`while_hovered`、`when_pressed("a")`、`on_beat`、そして `by(:mouse_x)`、`by(:mic, :low)`、`by(:music)` です。`play "song.mp3"` は曲をくり返し流し、反応のあとに `sounding(:kick)` や `sounding(:c4)` と書くと、太鼓の音や音階がブラウザの中で作られて鳴ります（音のファイルは不要）。コードを書き換えても曲は途切れないので、ライブコーディングや VJ に向いています。保存した HTML でも反応し、曲も一緒に入ります。

**Q: asobi はブラウザでどう描いていますか？ 0.3 の描き方に戻せますか？**

0.4.0 から、ブラウザは asobi の絵を Canvas 2D で、画面効果を WebGL で描きます。スケッチがキャンバスに触ることはなく、絵は不変の Ruby の値のままです。Ruby は動きを言葉と数にしてブラウザへ送るので、どの部品も自分の周期でくり返し、1分で切れることもありません。`save("x.svg")` と `to_svg` は、これまでと同じ SVG を書きます。0.3 の描き方が要るスケッチは、`show art, renderer: :svg` か `save("x.html", renderer: :svg)` と書くと、0.3.0 と1バイトも違わないものを作ります。ただし、つまみ・スイッチ・値・帯・画面効果は使えません。

**Q: ImageMagick や SDL、Node.js などの外部ソフトは必要ですか？**

不要です。実行時の依存は Ruby 3.2 以上の標準ライブラリのみです。`gem install asobi` のあと `asobi` と打つだけでブラウザが開き、オンラインの遊び場ならインストールすら不要です。

**Q: 自作のクラスを絵にする方法と、保存できる形式を教えてください。**

クラスに絵を返す `to_art` メソッドを定義するだけです（`include Asobi::Art` を足すとインスタンスに直接 `spin` や `colored` を呼べます）。静止画は `save` で SVG（`art.svg`）に、動きは単体再生できる HTML（`art.html`）に書き出せ、ライブ画面の `r` キーで動画録画も可能です。

## 開発

リポジトリのルートで `ruby exe/asobi examples/flower.rb` を実行すると、ライブラリ本体への変更を試せます。テストの実行とドキュメントの生成には次のコマンドを使います。

```sh
bundle install
bundle exec rake test
bundle exec rake site:local
```

`rake site` は Web サーバー向けに `.html` なしのリンク（`/docs` など）で作ります。`rake site:local` はリンクに `.html` を残すので、ディスクから直接開いてもページ間を移動できます。生成された `_site/ja/index.html` をブラウザで開くと日本語版、`_site/index.html` を開くと英語版を読めます。「遊び場」でコードを編集して実行するには、CDN から ruby.wasm を読み込むためのインターネット接続が必要です。

テストでは、ライブラリと CLI の動作、テスト用データからのサイト生成、ギャラリーと両言語の README に載せたスケッチを検証します。README の GIF は [docs/readme/tools](docs/readme/tools) のスクリプトで作り直せます。

## 不具合報告・改善の提案（Issue・PR）

日本語・英語どちらでも歓迎です。不具合の場合は、問題が起きる短いスケッチがあると再現しやすくなります。機能のアイデアは「こんな絵を描きたい」「こんな動きを作りたい」から気軽にどうぞ。[Issue を作成する](https://github.com/Hayato1031/asobi/issues/new/choose)

バグの修正、ドキュメントの改善、作例の追加などのプルリクエスト（PR）も歓迎です。[asobi をフォーク](https://github.com/Hayato1031/asobi/fork)して、自分のフォークにブランチを作り、変更を `Hayato1031/asobi` の `main` 宛てに送ってください。大きな変更は、先に Issue で相談できます。

asobiで何か作ったら、ぜひ見せてください！ 特にライブや展示、イベント、お仕事で使っていただけたら、どんな場所でどんなふうに遊んでもらえたのか、ひとことでも[教えてもらえると](https://myura.me/contact/)とても嬉しいです。商用利用も歓迎です。事前の許可は不要で、ご連絡は任意です。

公開の Issue には書きにくい登壇・取材・イベントのご依頼や個人的なご連絡は、[お問い合わせフォーム](https://myura.me/contact/)からお送りください。

## ライセンス

[MIT ライセンス](LICENSE) · [RubyGems](https://rubygems.org/gems/asobi) · [公式サイト](https://asobi.myura.me/ja/) · [お問い合わせ](https://myura.me/contact/) · [llms.txt](https://asobi.myura.me/llms.txt)
