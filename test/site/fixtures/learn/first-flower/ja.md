---
title: "チュートリアル：はじめての花"
description: "花びら1枚から、回る花へ。"
---

**asobi** で描きます。 It is a [gem](https://rubygems.org/gems/asobi).

- *First* point
- Second point, with [`circle`](reference#circle)
  1. one
  2. two

  More about the second.
- Third point

## 1. 花びら1枚

A line & another
line of the same paragraph.

```ruby
require "asobi"

leaf = petal(40, 16)
show leaf
```

![One petal](art)

**変えてみる：** `40` を変えます。

## 2. 花

```ruby top
require "asobi"

leaf = petal(40, 16)
flower = leaf.repeat(8).in_fan
show flower.spin
```

![Eight petals](art)
They turn, `spin`.

```ruby
flower = leaf.repeat(9).in_fan
```

### On your own computer

See [how to install](guide#install) and [the flower](examples/flower).

```ruby local
require "asobi"

leaf = petal(40, 16)
File.write("leaf.svg", leaf.to_svg)
show leaf
```

```ruby sketch
require "asobi"

play "my-song.mp3"
show circle.pulse.on_beat(:music)
```

```text
No <song> here
```

![A dot](dot.webp)
Just a dot.

| Way | `code` |
|---|---|
| One | `a` |
| Two | **b** |

## The end

おわりです。
