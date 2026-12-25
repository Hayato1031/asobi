---
title: "チュートリアル：Ruby で音楽ビジュアライザー"
description: "自分の曲に合わせて動く絵を、Ruby で作ります。低い音は大きな弦を、高い音は細かい弦をふるわせます。ブラウザだけで試せます。"
---

曲の音に合わせて動く絵（ビジュアライザー）を、Ruby の gem **asobi** で作ります。テーマは**「曲を、ふるえる弦の束として見せる」**こと。低い音には大きくゆっくりした動きを、高い音には細かく速い動きを付けて、最後に自分の曲を流します。

音や波の専門知識は要りません。コードはすべて、ブラウザの[遊び場](playground)に貼るだけでそのまま動きます。自分のパソコンで動かしたいときは、先に[インストール](guide#install)を済ませてください。

## 1. 弦を2本かく

まずは音を入れず、土台になる絵だけを描きます。ギターの弦をはじいたときの残像を思い浮かべてください。`string(1)` はふくらみが1つの大きな弦、`string(8)` はふくらみが8つの細かい弦です。

```ruby
require "asobi"

def string(humps)
  half = wave(470, 120 / Math.sqrt(humps), humps / 2.0)
  half = half.outlined(hsl(humps * 5, 100, 55), width: 0.3)
  pairs = (half + half.flip).repeat(16)
  pairs.change_each do |pair, t|
    pair.scale(height: Math.cos(Math::PI * t))
  end
end

low = string(1)
high = string(8)

art = low + high
show art.glowing(2), on: :black, paper: [480, 270]
```

![黒い横長の背景に、ふくらみ1つの赤い大きな弦と、ふくらみ8つの金色に光る細かい弦が重なっている](art)

`string(humps)` は「ふくらみが `humps` 個ある弦の束を描く道具」です。数式が並んで見えますが、**最初は「`string(数)` で弦が描ける」とだけ押さえて先に進んで大丈夫です**。中身が気になる方のために、3つのポイントを添えておきます。

- `wave(長さ, 高さ, 波の数)` で波の線を1本描きます。高い音の弦（`humps` が大きい弦）ほど高さを少し抑えるため `Math.sqrt(humps)` で割り、波1つに山と谷の2つのふくらみが入るので波の数を `humps / 2.0` にしています。
- `hsl(humps * 5, 100, 55)` は色を決める言葉です。数が小さい弦は赤く、大きい弦ほど金色に近づきます。
- `half + half.flip` で波と上下反転した波を1組にし、それを16組重ねて、`Math.cos(Math::PI * t)` で高さを少しずつ変えています。両端が1点に集まるので、ふるえる弦の残像のように見えます。
- `paper: [480, 270]` で横長（16:9）の紙の大きさを固定しています。これを入れておくと、次の段で弦がふくらんだときに大きさの変化がはっきり見えます。

**変えてみる：** `string(8)` の `8` を `3` や `12` に変えると、ふくらみの数と色が一緒に変わります。

## 2. 曲を流して、低い音でふくらませる

`play "beat.wav"` で曲を流し、大きな赤い弦に低い音を聞かせます。`beat.wav` は、遊び場に最初から入っている4秒のドラムのループです。

**絵を1回クリックすると、音が出ます。** ブラウザの決まりとして、クリックなどの操作があるまで音を出せないためです。クリックするまでは弦も止まったままです。

```ruby
require "asobi"

play "beat.wav"

def string(humps)
  half = wave(470, 120 / Math.sqrt(humps), humps / 2.0)
  half = half.outlined(hsl(humps * 5, 100, 55), width: 0.3)
  pairs = (half + half.flip).repeat(16)
  pairs.change_each do |pair, t|
    pair.scale(height: Math.cos(Math::PI * t))
  end
end

low = string(1).pulse(height: 2.1, width: 1).by(:music, :low)
high = string(8)

art = low + high
show art.glowing(2), on: :black, paper: [480, 270]
```

![赤い大きな弦が、バスドラムのたびに縦にふくらむ](art)
絵をクリックすると、このページでも音が出て弦が動きます

足したのは `play "beat.wav"` の行と、`low` の行の `.pulse(...)` から後ろです。

- `pulse(height: 2.1, width: 1)` は「横幅は変えず、縦だけ最大 2.1 倍までふくらむ」という動きです。
- `by(:music, :low)` は「曲の低い音の強さ（0〜1）についていく」という指定です。低い音が弱ければ元の大きさ、強いと 2.1 倍までふくらみます。

![左は鳴らす前、右はバスドラムが鳴って赤い大きな弦が縦に大きくふくらんだ瞬間](bass.webp)
左：鳴らす前 / 右：バスドラムが鳴った瞬間（絵の下の棒は、その瞬間に絵が聞いている音の強さを表す目印です）

**変えてみる：** 絵をクリックしてから `L` キーを押すと、右下に小さなメーターが出ます（コードの入力欄にカーソルがあると文字が入ってしまうので、先に絵をクリックします）。棒は左から低い音・中くらいの音・高い音、右端の丸は拍のランプです。もう一度 `L` キーを押すと消えます。

## 3. 高い音で、細かい弦をふるわせる

細かい金色の弦にも同じ動きを付けます。変えるのは聞く音の種類だけで、`:low` の代わりに `:high`（高い音）を渡します。

```ruby
require "asobi"

play "beat.wav"

def string(humps)
  half = wave(470, 120 / Math.sqrt(humps), humps / 2.0)
  half = half.outlined(hsl(humps * 5, 100, 55), width: 0.3)
  pairs = (half + half.flip).repeat(16)
  pairs.change_each do |pair, t|
    pair.scale(height: Math.cos(Math::PI * t))
  end
end

low = string(1).pulse(height: 2.1, width: 1).by(:music, :low)
high = string(8).pulse(height: 2.1, width: 1).by(:music, :high)

art = low + high
show art.glowing(2), on: :black, paper: [480, 270]
```

![赤い大きな弦と金色の細かい弦が、別々の音でふくらむ](art)

足したのは、`high` の行の `.pulse(height: 2.1, width: 1).by(:music, :high)` だけです。

これで、バスドラムで赤い大きな弦が、ハイハット（チッという高い音）で金の細かい弦がふくらみます。低い音と高い音に、別々の動きが付きました。

![左はバスドラムで赤い弦がふくらみ、右はハイハットで金色の細かい弦がふくらんでいる比較](treble.webp)
左：バスドラム / 右：ハイハット

**変えてみる：** `:high` を `:mid`（中くらいの音）に書き換えてみてください。`beat.wav` はバスドラムとハイハットだけでできているので、中くらいの音は、バスドラムが鳴り始めた一瞬だけ反応します。

## 4. 拍で、網を光らせる

次は、**拍（ドン、と急に鳴る低い音）が来たときだけ起きる動き**を足します。縦の輪を40個、弦の形に沿って並べて網を作り、`flash.on_beat(:music)` で拍のたびに光らせます。

```ruby
require "asobi"

play "beat.wav"

def string(humps)
  half = wave(470, 120 / Math.sqrt(humps), humps / 2.0)
  half = half.outlined(hsl(humps * 5, 100, 55), width: 0.3)
  pairs = (half + half.flip).repeat(16)
  pairs.change_each do |pair, t|
    pair.scale(height: Math.cos(Math::PI * t))
  end
end

low = string(1).pulse(height: 2.1, width: 1).by(:music, :low)
high = string(8).pulse(height: 2.1, width: 1).by(:music, :high)

hoops = ellipse(16, 250).outlined(:moccasin, width: 0.4).repeat(40)
net = hoops.change_each do |hoop, t|
  tall = Math.sin(Math::PI * t)
  hoop.scale(height: tall).move(right: 470 * t - 235)
end
beat = net.flash.on_beat(:music)

art = low + high + beat
show art.glowing(2), on: :black, paper: [480, 270]
```

![弦に沿った縦の網が、拍のたびに光る](art)

足したのは、`hoops` から `beat` までの6行と、`art` の `+ beat` です。

- 40個の細い縦の楕円（`hoops`）を、`470 * t - 235` で左端から右端へ並べつつ、`Math.sin(Math::PI * t)` で真ん中ほど背が高く両端ほど低くなるように縮めて、弦に沿った網（`net`）を作っています。
- `flash` は、ふだんは見えずに待機し、合図が来るとパッと光ってすっと消える動きです。
- **これまでの `by` と今回の `on_beat` の違い：** `by` は音の強さにずっとリアルタイムでついていきます。`on_beat` は、拍が来るたびに動きを1回だけ再生します。

![左は拍の瞬間に縦の網が明るく光り、右は拍のあとで網が消えている比較](beat.webp)
左：拍の瞬間（右下の `on_beat` の丸が光っているとき） / 右：拍のあと

**変えてみる：** `net.flash` を `net.flash(every: 1)` に変えると、光が1秒かけてゆっくり消えるようになります。

## 5. 音を8つに分けて、弦を8本にする

低い音と高い音の2本だけでなく、曲の音を8つの高さ（音域）に分け、それぞれに専用の弦を割り当てます。

```ruby
require "asobi"

play "beat.wav"

def string(humps)
  half = wave(470, 120 / Math.sqrt(humps), humps / 2.0)
  half = half.outlined(hsl(humps * 5, 100, 55), width: 0.3)
  pairs = (half + half.flip).repeat(16)
  pairs.change_each do |pair, t|
    pair.scale(height: Math.cos(Math::PI * t))
  end
end

strings = by(:music, bands: 8).map.with_index(1) do |band, humps|
  string(humps).pulse(height: 2.1, width: 1).by(band)
end

hoops = ellipse(16, 250).outlined(:moccasin, width: 0.4).repeat(40)
net = hoops.change_each do |hoop, t|
  tall = Math.sin(Math::PI * t)
  hoop.scale(height: tall).move(right: 470 * t - 235)
end
beat = net.flash.on_beat(:music)

art = strings.reduce(:+) + beat
show art.glowing(2), on: :black, paper: [480, 270]
```

![8本の弦が、それぞれの高さの音でふくらむ](art)

`low` と `high` の2行が、`strings` の3行に替わりました。`art` も `strings.reduce(:+) + beat` になっています。

- `by(:music, bands: 8)` は、いちばん低い音からいちばん高い音までを8つに分けた値のリストを返します。
- `.map.with_index(1)` で 0 からではなく 1 から 8 までの番号（`humps`）を振り、1番低い帯には `string(1)`、2番目には `string(2)` … いちばん高い帯には `string(8)` をつなぎます。
- `strings.reduce(:+)` は、配列に入っている8本の弦をすべて `+` で重ねて1枚の絵にまとめる書き方です。

ここから、曲の音のバランスがそのまま絵の形になります。`beat.wav` では、バスドラムで1〜4番目の弦が、ハイハットで6〜8番目の弦が大きくふくらみ、真ん中の5番目はあまり動きません。

![左はバスドラムで低い側の弦がふくらみ、右はハイハットで高い側の細かい弦がふくらんだ8本の弦](bands.webp)
左：バスドラム / 右：ハイハット

**変えてみる：** `bands: 8` を `bands: 12` に変えると、音を12等分した12本の弦になります。

## 6. 弦を回す

ここまでの弦は、ふくらむだけで線そのものは止まっていました。1段目で作った `string` の中を2か所だけ書き換えて、弦の束が軸のまわりにくるくる回るようにします。

```ruby top
require "asobi"

play "beat.wav"

def string(humps)
  half = wave(470, 120 / Math.sqrt(humps), humps / 2.0)
  half = half.outlined(hsl(humps * 5, 100, 55), width: 0.3)
  pairs = (half + half.flip).repeat(16)
  pairs.animate(8.0 / humps) do |pair, t|
    pair.scale(height: Math.cos(Math::PI * t))
  end.one_by_one
end

strings = by(:music, bands: 8).map.with_index(1) do |band, humps|
  string(humps).pulse(height: 2.1, width: 1).by(band)
end

hoops = ellipse(16, 250).outlined(:moccasin, width: 0.4).repeat(40)
net = hoops.change_each do |hoop, t|
  tall = Math.sin(Math::PI * t)
  hoop.scale(height: tall).move(right: 470 * t - 235)
end
beat = net.flash.on_beat(:music)

art = strings.reduce(:+) + beat
show art.glowing(2), on: :black, paper: [480, 270]
```

変わったのは、`string` の中の `pairs.change_each` を `pairs.animate(8.0 / humps)` にし、`end` の後ろに `.one_by_one` を付けたところだけです。

- `animate(秒)` は、指定した秒数ごとに `t` を 0 から 1 の手前まで進めてくり返す動きを作ります。さきほど静的に並べていた `Math.cos(Math::PI * t)` の高さを時間とともに動かし、`.one_by_one` で16組のタイミングを少しずつずらすことで、弦が立体的に回っているように見えます。
- 1周の秒数を `8.0 / humps` にしたので、ふくらみの多い高い音の弦ほど速く回ります。大きな1番目の弦は8秒で半回転、8番目の弦は1秒で半回転です。これで「低い音は大きくゆっくり、高い音は細かく速く」が完成しました。
- 遊び場では、動きを作り終えるまで数秒ほど待つことがあります。

![大きな弦と8番目の弦の線を1本ずつ白く塗って、0秒・0.25秒・0.75秒で回転の速さの違いを示した図](turns.webp)
回転の速さの違い（説明のため、1番目と8番目の弦から1本ずつ線を白くして 0 秒・0.25 秒・0.75 秒を並べています。白い線は上のコードには入っていません）

**変えてみる：** `8.0 / humps` の `8.0` を `3.0` にすると、全体の回転が速くなります。

## 7. 自分の曲に替える

仕上げに、自分の手元にある曲で動かしてみます。

遊び場では、画面の上にある「ファイルを選ぶ」ボタンから音声ファイルを選ぶか、ファイルを遊び場にドラッグ＆ドロップします。すると `play` の行が、選んだファイル名に自動で書き換わります。あとは絵をクリックすれば再生が始まります。

使う前に知っておくと安心なこと：

- **使えるファイル：** `.mp3` `.wav` `.m4a` `.aac` `.ogg` `.oga` `.opus` `.flac` `.webm`
- **プライバシー：** 選んだ曲はサーバーへアップロードされず、そのブラウザのタブの中だけで使われます。そのため、ページを再読み込みしたときはもう一度選び直します。
- **ファイルの大きさ：** 流すだけなら上限は決めていません。「HTML を保存」でページごと保存すると曲も中に入りますが、その場合は 20 MB までです。
- **共有リンク：** 「共有」のリンクに入るのはコードだけです。自分の曲は相手には届きません。
- **配信サービスや URL：** 音楽配信サービスの曲や `https://…` の URL は使えません。手元にあるファイルだけが使えます。

自分のパソコンで動かす場合は、曲のファイルをスケッチと同じフォルダに置き、`play` にそのファイル名を書きます。

```ruby sketch
require "asobi"

play "my-song.mp3"

def string(humps)
  half = wave(470, 120 / Math.sqrt(humps), humps / 2.0)
  half = half.outlined(hsl(humps * 5, 100, 55), width: 0.3)
  pairs = (half + half.flip).repeat(16)
  pairs.animate(8.0 / humps) do |pair, t|
    pair.scale(height: Math.cos(Math::PI * t))
  end.one_by_one
end

strings = by(:music, bands: 8).map.with_index(1) do |band, humps|
  string(humps).pulse(height: 2.1, width: 1).by(band)
end

hoops = ellipse(16, 250).outlined(:moccasin, width: 0.4).repeat(40)
net = hoops.change_each do |hoop, t|
  tall = Math.sin(Math::PI * t)
  hoop.scale(height: tall).move(right: 470 * t - 235)
end
beat = net.flash.on_beat(:music)

art = strings.reduce(:+) + beat
show art.glowing(2), on: :black, paper: [480, 270]
```

変わったのは `play` の行だけです。

![ドラムとメロディが入った別の曲で撮った4つの瞬間。左上は全部の音、右上はメロディ、左下はドラム、右下は静かな場面](song.webp)
ドラムとメロディが入った別の曲での4つの瞬間（左上：全部の音、右上：メロディ、左下：ドラム、右下：静かなところ）

**動画として保存するには：** 絵をクリックしてから `R` キーを押すと録画が始まります。もう一度 `R` キーを押すと止まり、曲の音も入った動画ファイルが保存されます。人に見せたり公開したりする場合は、使ってよい曲かどうかを確かめてください。

## おわり

低い音・高い音・拍にそれぞれ別の動きを付けた音楽ビジュアライザーが完成しました。曲を替えるだけで、同じコードからまったく違う表情が生まれます。

次に読むところ：

- 音やマウスに反応する動きをもっと知る：[はじめかた「反応させる」](guide#react)
- 演奏しながらコードを書き換える・プロジェクターに映す：[はじめかたのライブの章](guide#live)
- 言葉の詳しい仕様：[`play`](reference#play) / [`by`](reference#by) / [`on_beat`](reference#on_beat)
