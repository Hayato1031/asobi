---
title: "チュートリアル：Ruby で SVG アニメーション"
description: "Ruby で紋のような形を描いて動かし、SVG として保存します。止まった絵と瞬間は .svg、動きは .html。最後に CSS を4行足して、1つのファイルで動く .svg を作ります。"
---

Ruby の gem **asobi** を使って、紋のような形を描き、開いたり閉じたりさせて、ファイルに保存します。

先に、asobi 0.4.1 で何が保存できるかをはっきりさせておきます。

- **止まった絵、または動きのある瞬間：** `.svg` ファイルとして保存できます。
- **asobi で付けた動き（`spin` や `drift` など）：** `.svg` ではなく、ひとりでに動く **`.html` ページ** として保存します。動きのある絵を `.svg` に保存しようとするとエラーになります。
- **1つのファイルで動く `.svg` がほしいとき：** 7段目で、asobi が書き出した止まった `.svg` に**自分で CSS を 4 行足して**作ります（asobi の動きが自動で変換されるわけではありません）。

1〜6段目の絵を見るだけなら、ブラウザの[遊び場](playground)にコードを貼るだけで試せます。Ruby のコードからファイルへ書き出すところ（4〜7段目）は、自分のパソコンで動かします。入れ方は[はじめかた](guide#install)を見てください。

## 1. 弧を5本、束にする

まず、紋の部品になる「弧（こ）の束」を描きます。`arc(半径, from:, to:)` は円の一部を線で描く言葉で、角度は**真上が 0 度**、時計回りに進みます。ここでは `180` から `360`（真下から時計回りに真上まで＝左半分）の弧を、半径を変えながら 5 本重ねています。

```ruby
require "asobi"

def cord(color, from, to)
  lines = [30, 36, 42, 48, 54].map do |r|
    arc(r, from: from, to: to).outlined(color, width: 3.6)
  end
  lines.reduce(:+)
end

red = cord("#d9412b", 180, 360)
show red, on: "#f5efe2"
```

![クリーム色の紙のような背景に、朱色の5本の弧が束になって左半円を描いている](art)

- `cord` は、色と角度の範囲を受け取って 5 本の弧を 1 つにまとめる自作のメソッドです。このあとの段でもずっと使います。
- `lines.reduce(:+)` は、5 本の弧をすべて `+` で重ねて 1 つの絵にしています。
- `on: "#f5efe2"` は、紙のような明るい背景色です。

**変えてみる：** `cord("#d9412b", 180, 360)` の `180` を `120` にすると、弧が長くなります。

## 2. 6つ並べて、紋にする

弧の束を真ん中から上へ 70 ずらし、6 つに増やして中心のまわりに並べます。

```ruby
require "asobi"

def cord(color, from, to)
  lines = [30, 36, 42, 48, 54].map do |r|
    arc(r, from: from, to: to).outlined(color, width: 3.6)
  end
  lines.reduce(:+)
end

red = cord("#d9412b", 180, 360).move(up: 70).repeat(6).in_fan
show red, on: "#f5efe2"
```

![朱色の5本の弧の束が6つ、中心を囲んで風車のように並んでいる](art)

足したのは、`red` の行の `.move(up: 70).repeat(6).in_fan` だけです。`move` で中心から離してから `in_fan` で 6 回まわすことで、真ん中を囲む花のような紋になります。

**変えてみる：** `repeat(6)` を `repeat(5)` に変えると、5 方向の紋になります。

## 3. 裏に、もう1色

右半分の弧を紺色（`"#1f2a44"`）で作り、赤の下に重ねます。`ink + red` のように `+` で重ねると、あとに書いた赤が手前に来ます。

あわせて `cord` の中で、それぞれの線の真下に**紙と同じ色のもっと太い線**を 1 本敷きました。こうすると線が交差するところに細いすき間ができ、どちらの束が前にあるかがはっきり見えます。

```ruby
require "asobi"

def cord(color, from, to)
  lines = [30, 36, 42, 48, 54].map do |r|
    line = arc(r, from: from, to: to)
    line.outlined("#f5efe2", width: 7.5) + line.outlined(color, width: 3.6)
  end
  lines.reduce(:+)
end

red = cord("#d9412b", 180, 360).move(up: 70).repeat(6).in_fan
ink = cord("#1f2a44", 0, 170).move(up: 70).repeat(6).in_fan
show ink + red, on: "#f5efe2"
```

![朱色の弧の束の裏側に紺色の弧の束が重なり、交差部分に紙色のすき間が入って立体的に編まれた紋](art)

変わったのは、`cord` の中の紙色の線（`width: 7.5`）と、`ink` の行、`show ink + red` です。

- 紺の弧を `180` ではなく `170` で止めているのは、真ん中付近で赤の端からはみ出さないようにするためです。

**変えてみる：** `red` と `ink` の `repeat(6)` を、両方とも `repeat(8)` にしてみてください。

## 4. 丸で囲んで、.svg に保存する

外側に細い丸（`frame`）を 1 つ足して、紋のできあがりです。止まった絵は、`save` に `.svg` で終わるファイル名を渡すと SVG ファイルとして保存できます。

```ruby
require "asobi"

def cord(color, from, to)
  lines = [30, 36, 42, 48, 54].map do |r|
    line = arc(r, from: from, to: to)
    line.outlined("#f5efe2", width: 7.5) + line.outlined(color, width: 3.6)
  end
  lines.reduce(:+)
end

red = cord("#d9412b", 180, 360).move(up: 70).repeat(6).in_fan
ink = cord("#1f2a44", 0, 170).move(up: 70).repeat(6).in_fan
frame = circle(134).outlined("#1f2a44", width: 3.6)
crest = frame + ink + red
crest.save("crest.svg", on: "#f5efe2")
show crest, on: "#f5efe2"
```

![外側に紺色の丸い枠が加わって完成した紋](art)

足したのは `frame`・`crest`・`crest.save(...)` の 3 行です。

できあがった `crest.svg` をテキストエディタで開くと、次のような文字が並んでいます（読みやすいように改行と省略を入れています）。

```xml
<svg xmlns="http://www.w3.org/2000/svg" viewBox="..." width="512" height="512" ...>
  <rect ... fill="#f5efe2"/>
  <g fill="none" stroke="#1f2a44" stroke-width="3.6"><circle r="134"/></g>
  <g transform="translate(0 -70)">
    <g fill="none" stroke="#1f2a44" stroke-width="3.6"><path d="M 0 -30 C ..."/></g>
  </g>
  ...
</svg>
```

`rect` が背景の紙、`circle` が外枠の丸、`path` が 1 本ずつの弧です。ピクセルの集まりではなく**形のデータ**として保存されるため、どれだけ拡大しても線がぼけません。この紋には弧が 120 本（赤と紺で 60 本、下に敷いた紙の色が 60 本）入っていますが、ファイルサイズは約 25 KB、gzip で圧縮すると約 1.3 KB です。

**遊び場で試すとき：** 遊び場ではコードに `save` と書いても、パソコンにファイルは保存されません。代わりに画面の「SVG を保存」ボタンを押してください。

![同じ crest.svg の拡大図と、大中小の4サイズで並べても線がくっきりしている比較](sizes.webp)
同じ `crest.svg` を、拡大したものと複数のサイズで並べた比較

**変えてみる：** `crest.save("crest.svg", on: nil)` のように `on: nil` にすると、背景の紙の色が抜けて透明になります（線の下に敷いた紙色のふち取りは残ります）。

## 5. 動かす

紋に動きを付けます。`drift` は、指定した向きへなめらかに行って戻る動きです。

```ruby top
require "asobi"

def cord(color, from, to)
  lines = [30, 36, 42, 48, 54].map do |r|
    line = arc(r, from: from, to: to)
    line.outlined("#f5efe2", width: 7.5) + line.outlined(color, width: 3.6)
  end
  lines.reduce(:+)
end

red = cord("#d9412b", 180, 360).move(up: 14).drift(up: 56, every: 6).repeat(6).in_fan
ink = cord("#1f2a44", 0, 170).move(up: 14).drift(up: 56, every: 6).repeat(6).in_fan
frame = circle(134).outlined("#1f2a44", width: 3.6)
crest = frame + ink + red
show crest, on: "#f5efe2"
```

![中心に閉じていた紋が、外へ開いてまた戻る](art)

変わったのは、`red` と `ink` の `.move(up: 70)` を `.move(up: 14).drift(up: 56, every: 6)` にしたところです（あわせて `save` の行を外しています）。

- 閉じた位置（`up: 14`）から始めて、6 秒かけて `up: 56` だけ外へ開いて戻ります。いちばん開いたときに `14 + 56 = 70` となり、4 段目の形になります。
- `repeat(6).in_fan` で並べる前の 1 束に `drift` を付けたので、6 つがそれぞれ自分の外向きへ一斉に開きます。

**動きを保存するには：** 自分のパソコンで動かしている場合は、`show` の上に次の 1 行を足します。

```ruby
crest.save("crest.html", on: "#f5efe2")
```

`crest.html` は、ブラウザで開くとそのまま動き出す 1 枚のページです。asobi の再生のしくみも中に入るため、サイズは約 155 KB になります。遊び場ではこの行を書いてもファイルはできないので、画面の「HTML を保存」ボタンを押してください。

もし保存先に `.svg`（たとえば `crest.svg`）を指定すると、エラーが出てファイルは作られません。

```text
アニメーションの保存先には .html を指定してください（いまは "crest.svg"）。例：motion.save("flower.html")。静止画は motion.at(0).save("still.svg") で保存できます。
```

**変えてみる：** `red` の行の最後に `.spin(every: 18)` を足すと、赤の束だけがゆっくり回転します。

## 6. 瞬間を取り出して、.svg にする

動きのある絵でも、「ある瞬間の 1 コマ」は止まった絵なので、`.svg` として保存できます。`crest.at(秒)` で指定した時刻の絵を取り出せます。

ここでは 0 秒から 3 秒までの 9 つの瞬間を取り出し、3×3 の一覧にして 1 枚の `moments.svg` に保存します。

```ruby
require "asobi"

def cord(color, from, to)
  lines = [30, 36, 42, 48, 54].map do |r|
    line = arc(r, from: from, to: to)
    line.outlined("#f5efe2", width: 7.5) + line.outlined(color, width: 3.6)
  end
  lines.reduce(:+)
end

red = cord("#d9412b", 180, 360).move(up: 14).drift(up: 56, every: 6).repeat(6).in_fan
ink = cord("#1f2a44", 0, 170).move(up: 14).drift(up: 56, every: 6).repeat(6).in_fan
frame = circle(134).outlined("#1f2a44", width: 3.6)
crest = frame + ink + red

moments = [0, 0.7, 1, 1.25, 1.5, 1.75, 2, 2.3, 3].map { |second| crest.at(second) }
sheet = moments.to_art.in_grid(3, gap: 14)
sheet.save("moments.svg", on: "#f5efe2")
show sheet, on: "#f5efe2"
```

![0秒から3秒までの9つの瞬間が3×3の格子状に並んだ紋のシート](art)

足したのは `moments` から下の 4 行です。

- 1 コマだけ別ファイルにしたいときは、`crest.at(2).save("still.svg", on: "#f5efe2")` と書きます。
- 外枠の丸（`frame`）がいつも同じ大きさなので、どの瞬間を切り出しても紋の大きさがぴたりとそろいます。

**変えてみる：** `[0, 0.7, 1, ...]` の秒数を変えると、切り出される瞬間が変わります。

## 7. CSS を足して、1つの動く .svg にする

SVG ファイルの中には CSS を書けます。CSS の `animation` を使えば、asobi が書き出した止まった `.svg` を、1 つのファイルのまま動く `.svg` にできます。

`to_svg` は、`save` が書き出すのと同じ SVG を文字列で返す言葉です。その末尾の `</svg>` の直前に `<style>` を差し込んで、`moving.svg` として保存します（この段は手元のパソコンで動かします）。

```ruby local
require "asobi"

def cord(color, from, to)
  lines = [30, 36, 42, 48, 54].map do |r|
    line = arc(r, from: from, to: to)
    line.outlined("#f5efe2", width: 7.5) + line.outlined(color, width: 3.6)
  end
  lines.reduce(:+)
end

red = cord("#d9412b", 180, 360).move(up: 14).repeat(6).in_fan
ink = cord("#1f2a44", 0, 170).move(up: 14).repeat(6).in_fan
frame = circle(134).outlined("#1f2a44", width: 3.6)
crest = frame + ink + red

css = <<~CSS
  path { animation: open 3s ease-in-out infinite alternate }
  @keyframes open { to { transform: translateY(-56px) } }
  svg > g > g:last-child { animation: turn 18s linear infinite }
  @keyframes turn { to { transform: rotate(360deg) } }
CSS
svg = crest.to_svg(on: "#f5efe2")
File.write("moving.svg", svg.sub("</svg>", "<style>#{css}</style></svg>"))
show crest, on: "#f5efe2"
```

**動かして見るには：** `show` が開くのは止まった紋です。できあがった `moving.svg` のほうをブラウザで開いてください。

差し込んだ 4 行の CSS は、2 つの動きを付けています。

- **開いて閉じる（`open`）：** すべての `path` を 3 秒かけて外側へ 56 動かし、往復させます。asobi は弧を `<path>`、外枠の丸を `<circle>` として書き出すので、外枠の丸は止まったまま弧の束だけが開閉します。
- **赤だけを回す（`turn`）：** `frame + ink + red` の順に重ねたため、最後に並んだグループ（`g:last-child`）が赤になります。SVG の要素は初期状態で座標 `(0, 0)` を軸に回り、asobi は絵の中心を `(0, 0)` に置くため、赤だけが中心のまわりを 18 秒で 1 回転します。

これは CSS で自分で付けた動きであり、5 段目の `drift` とは別ものです。ファイルサイズは約 25 KB のままです。

![弧が開いて閉じながら、赤い束だけが回転して紺とずれていく](moving.svg)
できあがった `moving.svg` を、このページに `<img>` で置いたもの

**変えてみる：** `18s` を `9s` に書き換えると、赤い束が 2 倍の速さで回ります。

## Web ページに置く

できあがったファイルを Web ページに埋め込む方法は、ファイルの種類によって変わります。

| 置き方 | 止まった `.svg` | CSS を足した `.svg` | `.html` |
|---|---|---|---|
| `<img src="moving.svg" width="300">` | 出る | 動く | 置けない |
| CSS の `background-image` | 出る | 動く | 置けない |
| HTML に SVG を直接書く | 出る | 動く（注意あり） | 置けない |
| `<iframe src="crest.html">` | - | - | 動く（枠に合わせて縮む） |

- `.svg` は `<img>` で置くのがいちばん簡単で安全です。
- CSS を足した `.svg` を HTML に直接書き込むと、中の `path { ... }` が同じページ上のほかの SVG にも効いてしまい、関係のない図まで動きます。`<img>` ならファイルの中だけに閉じます。
- `<iframe>` に `.svg` を入れると枠に合わせて縮まず、一部しか見えないことがあります。`.svg` には `<img>` を使ってください。

## .svg に入らないもの

`.svg` で保存するときに、入らないもの・気をつけるものをまとめます。

- **asobi の動き**（`spin`・`drift`・`one_by_one` など）：`.html` に保存するか、`at` で 1 瞬を取り出します。
- **画面効果**（`crt:`・`glitch:` など）：`.svg` に付けて保存しようとするとエラーになります。`.html` ならそのまま入ります。
- **クリックなどの反応と音：** クリックに反応する絵を `.svg` にすると、エラーにはならず、休んでいる状態の止まった絵になります。
- **フォント：** `text` で描いた文字は文字データのまま入り、フォント名だけが書かれます。見る人のパソコンにそのフォントがなければ別の書体になります。この紋のように形だけの絵ならフォントに左右されません。

なお、`show` や `save` には `renderer: :svg` というオプションもありますが、これは動きをブラウザ上で描く方式を選ぶためのものです。付けても保存先は `.html` のままで、動く `.svg` にはなりません（この紋で試したところ、ファイルは約 5.6 MB に増えました）。

## おわり

弧の束から紋を作り、止まった `.svg`、動く `.html`、瞬間を並べた `.svg`、CSS で動く `.svg` の 4 通りの保存方法を試しました。用途に合わせて使い分けてみてください。

次に読むところ：

- 動きの言葉を 1 つずつ学ぶ：[はじめかた「動かす」](guide#move)
- `save` の詳しい説明：[リファレンスの save](reference#save)
