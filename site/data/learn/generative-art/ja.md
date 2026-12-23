---
title: "チュートリアル：Ruby でジェネラティブアート"
description: "花びら1枚から始めて、増やす、鏡に映す、偶然をまぜる、動かす。6行の Ruby で、動く万華鏡を作ります。ブラウザだけで試せます。"
---

ジェネラティブアートは、絵そのものを手で描くのではなく、**決まり（ルール）を作り、その決まりに絵を作らせる**やり方です。よく知られる考え方では、決まりはプログラムでなくてもかまいません。織物のくり返し模様や、タイルの並べ方もその仲間とされます（出典：[Philip Galanter, 2003](https://www.philipgalanter.com/downloads/ga2003_paper.pdf)）。

このチュートリアルでは、Ruby で絵を描いて動かす gem **asobi** を使い、「くり返す」「鏡に映す」「偶然をまぜる」という3つの決まりを順番に足しながら、花びら1枚を動く万華鏡に仕上げます。絵や数学の知識は要りません。

コードはすべて、ブラウザの[遊び場](playground)に貼るだけでそのまま動きます。何もインストールしなくて大丈夫です。自分のパソコンで動かしたいときは、先に[インストール](guide#install)を見てください。

## 1. 花びらを1枚描く

まずは材料となる花びらを1枚だけ描きます。`petal(70, 22)` は、長さ 70・幅 22 の花びらの形です。`outlined` で塗りをやめて細いシアン色の線だけにし、`glowing(1)` で線の縁をにじませて光らせます。

```ruby
require "asobi"

leaf = petal(70, 22).outlined(:cyan, width: 0.5)
show leaf.glowing(1), on: :black
```

![黒い背景に、シアン色の細い線で描かれた光る花びら1枚](art)

- `petal` は、根元が中心にあり、真上に向かって伸びる形です。次の段でそのまま花にできます。
- 光る効果は暗い背景で映えるため、`show` に `on: :black`（黒い背景）を渡しています。

**変えてみる：** `petal(70, 22)` の `22` を `50` にすると、ふっくらした花びらになります。

## 2. 増やして、花にする

1つ目の決まり「**くり返す**」を足します。`repeat(24)` で花びらを24枚に増やし、`in_fan` で中心のまわりに少しずつ回しながら広げます。描いた形は花びら1枚のままで、増やして並べる決まりを足しただけです。

```ruby
require "asobi"

leaf = petal(70, 22).outlined(:cyan, width: 0.5)
flower = leaf.repeat(24).in_fan
show flower.colored(from: :cyan, to: :hotpink, around: true).glowing(1), on: :black
```

![24枚の花びらが中心から放射状に広がった、シアンからピンクへのグラデーションの花](art)

足したのは `flower = ...` の行と、`show` の中の `.colored(...)` です。`colored(from: :cyan, to: :hotpink, around: true)` は、中心のシアンから外側のピンクへ広がるグラデーションを付けます（`around: true` が「中心から外側へ」の指定です）。

**変えてみる：** `repeat(24)` の `24` を `8` や `60` に変えると、花びらの密度が変わります。

## 3. 鏡に映して、万華鏡にする

2つ目の決まり「**鏡に映す**」を足します。`kaleidoscope(6)` は、絵から細い扇形を1切れ切り取り、それを鏡写しにした形とペアにして、6組をぐるりと1周並べます。隣り合う切れ目が鏡写しでつながる点は、本物の万華鏡と同じ考え方です。

```ruby
require "asobi"

leaf = petal(70, 22).outlined(:cyan, width: 0.5)
flower = leaf.repeat(24).in_fan
lace = flower.move(up: 60, right: 14).kaleidoscope(6)
show lace.colored(from: :cyan, to: :hotpink, around: true).glowing(1), on: :black
```

![切り取った扇形と鏡像を6組並べてできた、シアンからピンクの万華鏡模様](art)

足したのは `lace = ...` の行で、`show` に渡す絵を `flower` から `lace` に変えています。

- `kaleidoscope(6)` が切り取るのは、**中心から真上のすぐ右**にある細い扇形（下の図のピンクの部分）です。
- そのまま切り取ると花の真ん中が扇形の先に重なるだけですが、`move(up: 60, right: 14)` で花を少し上と右へずらすことで、切り取る場所が変わり、鏡に映したときに複雑なレース模様が生まれます。

![ずらした花から、中心の真上すぐ右のピンク色の扇形を切り取る位置を示した図](slice.webp)
切り取る場所（ピンクの扇形）

## 4. 数字を変える

決まり（コードの形）はそのままで、数字を1つだけ変えてみます。3段目の `lace = ...` の行を、下の3パターンと**1行ずつ入れ替えて**、見た目が変わる様子を比べてみてください。

```ruby
lace = flower.move(up: 60, right: 14).kaleidoscope(3)
lace = flower.move(up: 20, right: 14).kaleidoscope(6)
lace = flower.move(up: 95, right: 14).kaleidoscope(6)
```

- `kaleidoscope(3)` にすると鏡の組が減り、3つの花が重なった形になります。
- `up: 20` のようにずらす量を小さくすると中心がつまり、`up: 95` のように大きくすると真ん中に穴があきます。

![左から kaleidoscope(3)、up: 20、up: 95 の3つの模様を横に並べた比較](numbers.webp)
左から順に `kaleidoscope(3)`、`up: 20`、`up: 95`

## 5. 偶然をまぜる

3つ目の決まり「**偶然をまぜる**」を足します。ここまでは24枚の花びらが全部同じ大きさでした。`change_each` で1枚ずつ大きさを変え、どれくらい拡大・縮小するかは自分で決めずに `noise` にまかせます。

```ruby
require "asobi"

leaf = petal(70, 22).outlined(:cyan, width: 0.5)
leaves = leaf.repeat(24).change_each { |one, _, i| one.scale(2 * noise(i, seed: 1)) }
flower = leaves.in_fan
lace = flower.move(up: 60, right: 14).kaleidoscope(6)
show lace.colored(from: :cyan, to: :hotpink, around: true).glowing(1), on: :black
```

変わったのは、`leaves = ...` の行を足して、`flower = leaves.in_fan` と2行に分けたところです。

- `{ |one, _, i| ... }` には、花びら1枚（`one`）、0 から 1 の手前まで進む割合（ここでは使わないので `_` で受け流しています）、何枚目かの番号（`i`、0 から 23）が順に渡されます。
- `noise` は、番号ごとに 0 から 1 の間の数を返す言葉です。となりの花びらでも、ばらばらの数になります。それに `2 *` を掛けて、0 倍から 2 倍の大きさ（`scale`）にしています。
- `seed` は「偶然の番号」です。`seed: 1` と書けば、いつ、どのパソコンで動かしても同じ絵になります。`seed: 2` に変えれば、同じ決まりから別の絵が生まれます。気に入った番号が見つかったら、それがあなたの絵です。

![seed: 1 から seed: 9 までの9通りの万華鏡模様を3×3に並べた図](seeds.webp)
左上から右へ `seed: 1` 〜 `seed: 9`

**変えてみる：** `seed: 1` を `2` や `7` など、好きな整数に変えてお気に入りの模様を探してみてください。

## 6. 動かす

花に `.spin(every: 24)` を足して、24秒で1周ゆっくり回します。花びらの長短がはっきり出ていた `seed: 7` に変えて試してみます。

```ruby
require "asobi"

leaf = petal(70, 22).outlined(:cyan, width: 0.5)
leaves = leaf.repeat(24).change_each { |one, _, i| one.scale(2 * noise(i, seed: 7)) }
flower = leaves.in_fan.spin(every: 24)
lace = flower.move(up: 60, right: 14).kaleidoscope(6)
show lace.colored(from: :cyan, to: :hotpink, around: true).glowing(1), on: :black
```

![回る花びらが鏡を横切り、開いたり閉じたりする万華鏡の模様](art)

変わったのは、`seed: 1` を `seed: 7` にしたところと、`flower` の行の最後に `.spin(every: 24)` を足したところです。

回しているのは、鏡の前にある花だけです。鏡（`kaleidoscope(6)`）のほうは止まったままなので、回転する花びらが次々と扇形を横切り、模様そのものが開いたり閉じたりして変化し続けます。

**変えてみる：** `.spin(every: 24)` を `flower` の後ろではなく、`kaleidoscope(6)` の後ろへ移してみてください。すると模様は変わらず、絵全体がそのまま回るだけになります。**言葉を並べる順番も、決まりのうち**です。

## 7. 数字だけで、別の作品にする

最後は、6段目のコードに1行も足さず、**数字だけ**を全部書き換えてみます。

```ruby top
require "asobi"

leaf = petal(90, 40).outlined(:cyan, width: 0.5)
leaves = leaf.repeat(18).change_each { |one, _, i| one.scale(2 * noise(i, seed: 2)) }
flower = leaves.in_fan.spin(every: 24)
lace = flower.move(up: 30, right: 40).kaleidoscope(8)
show lace.colored(from: :cyan, to: :hotpink, around: true).glowing(1), on: :black
```

数字の組み合わせを変えるだけで、ゆったりした花のような形から、細かいレース、鋭い星のような形まで、まったく別の作品になります。

![同じ6行のコードで数字だけを変えた4つの作品を2×2に並べた図](works.webp)
左上が上のコードの作品です。残り3つの数字は、次の表のとおりです。

| 作品 | `petal` | `repeat` | `seed` | `move` | `kaleidoscope` |
|---|---|---|---|---|---|
| 右上 | `60, 60` | `16` | `3` | `up: 70, right: 20` | `7` |
| 左下 | `90, 50` | `30` | `11` | `up: 60, right: 10` | `4` |
| 右下 | `120, 10` | `60` | `5` | `up: 80, right: 20` | `4` |

## おわり

6行の決まりから、絵がいくらでも生まれるようになりました。あなたが作ったのは1枚の絵ではなく、絵を生み出すしくみのほうです。

- **残す：** 遊び場の「HTML を保存」を押すと、動くままの1つのページとして保存できます。動きを付けていない止まった絵では「SVG を保存」が使えます。
- **渡す：** 「共有」で作ったリンクを送ると、相手の画面でもそのまま動きます。
- **自分のパソコンで動かす：** [インストール](guide#install)
- **次に見る作品：** [万華鏡のレース](examples/kaleidoscope-lace)
