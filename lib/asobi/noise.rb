# frozen_string_literal: true

module Asobi
  # Smooth noise: a number from 0.0 to 1.0 that wanders as its coordinates
  # change, with no jumps. Near coordinates give near numbers, far ones
  # unrelated numbers (about 1 apart is already quite different).
  #
  #   noise(0.5)                     one number
  #   noise(x * 0.05, y * 0.05)      a landscape over x and y
  #   noise(i * 0.1, loop: t)        follows t round a loop and comes back
  #
  # noise is a word (see Asobi::Shapes); this module does the work. It is
  # simplex noise (Ken Perlin's design, as written out by Stefan Gustavson)
  # in 3 and 4 dimensions, from a shuffled table of 0..255 for each seed.
  #
  # loop: t walks a circle of +radius+ in two more directions, so t = 0.0
  # and t = 1.0 are the same point and give exactly the same number: an
  # animate block that follows noise(..., loop: t) loops without a seam.
  # A bigger radius walks a longer way round, so it changes more in one loop.
  #
  # Without seed:, the run's seed (Asobi::Random.session_seed): the same
  # all through one run of the program, so the live view keeps its look
  # while you edit, and new on every start, as scattered is. noise never
  # takes a seed from the call counter that scattered uses, so it never
  # changes what a scattered after it does.
  #
  # Speed matters (animate can ask a thousand times a frame, and the web
  # playground runs Ruby several times slower), so the inside works with
  # plain numbers and makes no Arrays or Hashes per call.
  module Noise
    # Skewing the grid into simplices (triangles, tetrahedra ...) and back.
    F3 = 1.0 / 3
    G3 = 1.0 / 6
    F4 = (Math.sqrt(5.0) - 1) / 4
    G4 = (5 - Math.sqrt(5.0)) / 20
    # Offsets of the other corners, worked out once.
    G3_ONE = G3 - 1
    G3_TWO = 2 * G3
    G3_TWO_ONE = 2 * G3 - 1
    G3_LAST = 3 * G3 - 1
    G4_ONE = G4 - 1
    G4_TWO = 2 * G4
    G4_TWO_ONE = 2 * G4 - 1
    G4_THREE = 3 * G4
    G4_THREE_ONE = 3 * G4 - 1
    G4_LAST = 4 * G4 - 1

    # How far a corner reaches (squared). 0.5 keeps the noise continuous:
    # 0.6, seen in some versions, makes tiny jumps between simplices.
    REACH = 0.5

    # From the raw sum to 0..1. The largest raw values measured over
    # 2,000,000 random points (five seeds) were 0.013006 in 3-D and
    # 0.015909 in 4-D: those map to 0 and 1, and the rare value beyond is
    # clamped.
    #
    # 3-D, scaled straight: half the values fall within 0.37..0.63 and
    # nine in ten within 0.16..0.84.
    #
    # 4-D (loop:) is more peaked: scaled straight, half would huddle within
    # 0.44..0.56. So it goes through a smooth S-curve, tanh(1.8 u) / tanh(1.8),
    # which spreads it like the 3-D noise (half within 0.40..0.60, nine in
    # ten within 0.15..0.85). The curve always rises and has no corner, so
    # the noise stays as smooth and keeps its order; 0 and 1 stay the ends.
    SCALE3 = 0.5 / 0.0130
    SPREAD4 = 1.8 / 0.0159
    HALF4 = 0.5 / Math.tanh(1.8)

    TURN = 2 * Math::PI
    KEPT = 64 # patterns kept, one per seed; more seeds start the cache afresh
    EXAMPLE = "noise(i * 0.1, loop: t)"

    # What a seed decides: the shuffled table (0..255, written twice so a
    # corner's index never needs wrapping), and where in the noise
    # coordinate 0 lies. Raw simplex noise is 0 at the corners of its grid,
    # and (0, 0, 0), (3, 0, 0), (6, 0, 0) ... are corners: without the
    # shift, noise(0) and noise(3) would be 0.5 for every seed.
    Pattern = Data.define(:perm, :x, :y, :z, :w)

    @patterns = {}

    module_function

    # The number for noise(x, y, z, loop:, radius:, seed:), checked.
    def value(x, y, z, loop, radius, seed)
      x = number(x, :x)
      y = 0.equal?(y) ? 0.0 : number(y, :y) # nearly always left out, as z and radius: are
      z = 0.equal?(z) ? 0.0 : number(z, :z)
      r = 1.equal?(radius) ? 1.0 : number(radius, :radius)
      raise Messages.error(ArgumentError, :noise_radius, got: radius.inspect) unless r > 0.0

      seed = Asobi::Random.session_seed if seed.nil?
      raise Messages.error(ArgumentError, :bad_seed, got: seed.inspect) unless seed.is_a?(Integer)

      found = @patterns[seed] || pattern(seed)
      x += found.x
      y += found.y
      z += found.z
      return clamp(noise3(found.perm, x, y, z) * SCALE3 + 0.5) if loop.nil?

      phase = number(loop, :loop)
      phase -= phase.floor # 0.0 up to 1.0: loop 1.0 is loop 0.0 exactly
      angle = phase * TURN
      raw = noise4(found.perm, x, y, z + r * Math.cos(angle), found.w + r * Math.sin(angle))
      clamp(Math.tanh(raw * SPREAD4) * HALF4 + 0.5)
    end

    # A coordinate as a Float, or a teaching error. (Floats and Integers,
    # nearly always what comes, take the short way.)
    def number(value, name)
      if value.is_a?(Float)
        return value if value.finite?
      elsif value.is_a?(Integer)
        value = value.to_f # too big for a Float: Infinity, refused below
        return value if value.finite?
      end
      Check.number(value, word: :noise, name:, example: EXAMPLE)
    end

    def clamp(v) = v < 0.0 ? 0.0 : (v > 1.0 ? 1.0 : v)

    # The Pattern of +seed+, made once and kept. (From Ruby's own generator,
    # seeded as scattered seeds it.)
    def pattern(seed)
      random = ::Random.new(seed)
      order = (0..255).to_a
      255.downto(1) do |i|
        j = random.rand(i + 1)
        order[i], order[j] = order[j], order[i]
      end
      found = Pattern.new((order + order).freeze, *Array.new(4) { random.rand * 256 })
      @patterns.clear if @patterns.size >= KEPT
      @patterns[seed] = found
    end

    # The 12 gradients of 3-D: the middles of a cube's edges, such as
    # (1, -1, 0). +h+ (0...12) picks one; the result is its dot product
    # with (x, y, z), without multiplying by the 0. (The order of each sum
    # decides its last digit: another would be another noise.)
    def grad3(h, x, y, z)
      case h
      when 0 then x + y
      when 1 then y - x
      when 2 then x - y
      when 3 then -x - y
      when 4 then x + z
      when 5 then z - x
      when 6 then x - z
      when 7 then -x - z
      when 8 then y + z
      when 9 then z - y
      when 10 then y - z
      else -y - z
      end
    end

    # The 32 gradients of 4-D: one coordinate 0, the other three 1 or -1.
    def grad4(h, x, y, z, w)
      case h
      when 0 then y + z + w
      when 1 then z - y + w
      when 2 then y - z + w
      when 3 then w - (y + z)
      when 4 then y + z - w
      when 5 then z - y - w
      when 6 then y - z - w
      when 7 then -y - z - w
      when 8 then x + z + w
      when 9 then z - x + w
      when 10 then x - z + w
      when 11 then w - (x + z)
      when 12 then x + z - w
      when 13 then z - x - w
      when 14 then x - z - w
      when 15 then -x - z - w
      when 16 then x + y + w
      when 17 then y - x + w
      when 18 then x - y + w
      when 19 then w - (x + y)
      when 20 then x + y - w
      when 21 then y - x - w
      when 22 then x - y - w
      when 23 then -x - y - w
      when 24 then x + y + z
      when 25 then y - x + z
      when 26 then x - y + z
      when 27 then z - (x + y)
      when 28 then x + y - z
      when 29 then y - x - z
      when 30 then x - y - z
      else -x - y - z
      end
    end

    # The raw noise in 3-D (about -0.013..0.013). The point falls in one
    # tetrahedron of the skewed grid; each of its 4 corners adds its
    # gradient, fading out with distance.
    def noise3(perm, x, y, z)
      s = (x + y + z) * F3
      i = (x + s).floor
      j = (y + s).floor
      k = (z + s).floor
      t = (i + j + k) * G3
      x0 = x - i + t
      y0 = y - j + t
      z0 = z - k + t
      # Which tetrahedron: the corners in between step up along the
      # largest coordinate first, then the next.
      if x0 >= y0
        if y0 >= z0 then i1 = 1; j1 = 0; k1 = 0; i2 = 1; j2 = 1; k2 = 0
        elsif x0 >= z0 then i1 = 1; j1 = 0; k1 = 0; i2 = 1; j2 = 0; k2 = 1
        else i1 = 0; j1 = 0; k1 = 1; i2 = 1; j2 = 0; k2 = 1
        end
      elsif y0 < z0 then i1 = 0; j1 = 0; k1 = 1; i2 = 0; j2 = 1; k2 = 1
      elsif x0 < z0 then i1 = 0; j1 = 1; k1 = 0; i2 = 0; j2 = 1; k2 = 1
      else i1 = 0; j1 = 1; k1 = 0; i2 = 1; j2 = 1; k2 = 0
      end
      ii = i & 255
      jj = j & 255
      kk = k & 255
      n = 0.0

      d = REACH - x0 * x0 - y0 * y0 - z0 * z0
      if d > 0.0
        d *= d
        n += d * d * grad3(perm[ii + perm[jj + perm[kk]]] % 12, x0, y0, z0)
      end

      x1 = i1 == 0 ? x0 + G3 : x0 + G3_ONE
      y1 = j1 == 0 ? y0 + G3 : y0 + G3_ONE
      z1 = k1 == 0 ? z0 + G3 : z0 + G3_ONE
      d = REACH - x1 * x1 - y1 * y1 - z1 * z1
      if d > 0.0
        d *= d
        n += d * d * grad3(perm[ii + i1 + perm[jj + j1 + perm[kk + k1]]] % 12, x1, y1, z1)
      end

      x2 = i2 == 0 ? x0 + G3_TWO : x0 + G3_TWO_ONE
      y2 = j2 == 0 ? y0 + G3_TWO : y0 + G3_TWO_ONE
      z2 = k2 == 0 ? z0 + G3_TWO : z0 + G3_TWO_ONE
      d = REACH - x2 * x2 - y2 * y2 - z2 * z2
      if d > 0.0
        d *= d
        n += d * d * grad3(perm[ii + i2 + perm[jj + j2 + perm[kk + k2]]] % 12, x2, y2, z2)
      end

      x3 = x0 + G3_LAST
      y3 = y0 + G3_LAST
      z3 = z0 + G3_LAST
      d = REACH - x3 * x3 - y3 * y3 - z3 * z3
      if d > 0.0
        d *= d
        n += d * d * grad3(perm[ii + 1 + perm[jj + 1 + perm[kk + 1]]] % 12, x3, y3, z3)
      end
      n
    end

    # The raw noise in 4-D (about -0.016..0.016), the same way with the 5
    # corners of a 4-D simplex. Which corners: each coordinate's rank
    # (how many of the others it is larger than) says when it steps up: one
    # of rank 3 at the first corner, of 2 or 3 at the second, of 1, 2 or 3
    # at the third (rx / 3, rx / 2 and (rx + 2) / 3 are 1 for those, else 0).
    def noise4(perm, x, y, z, w)
      s = (x + y + z + w) * F4
      i = (x + s).floor
      j = (y + s).floor
      k = (z + s).floor
      l = (w + s).floor
      t = (i + j + k + l) * G4
      x0 = x - i + t
      y0 = y - j + t
      z0 = z - k + t
      w0 = w - l + t
      rx = ry = rz = rw = 0
      x0 > y0 ? rx += 1 : ry += 1
      x0 > z0 ? rx += 1 : rz += 1
      x0 > w0 ? rx += 1 : rw += 1
      y0 > z0 ? ry += 1 : rz += 1
      y0 > w0 ? ry += 1 : rw += 1
      z0 > w0 ? rz += 1 : rw += 1
      ii = i & 255
      jj = j & 255
      kk = k & 255
      ll = l & 255
      n = 0.0

      d = REACH - x0 * x0 - y0 * y0 - z0 * z0 - w0 * w0
      if d > 0.0
        d *= d
        h = perm[ii + perm[jj + perm[kk + perm[ll]]]] & 31
        n += d * d * grad4(h, x0, y0, z0, w0)
      end

      x1 = rx > 2 ? x0 + G4_ONE : x0 + G4
      y1 = ry > 2 ? y0 + G4_ONE : y0 + G4
      z1 = rz > 2 ? z0 + G4_ONE : z0 + G4
      w1 = rw > 2 ? w0 + G4_ONE : w0 + G4
      d = REACH - x1 * x1 - y1 * y1 - z1 * z1 - w1 * w1
      if d > 0.0
        d *= d
        h = perm[ii + rx / 3 + perm[jj + ry / 3 + perm[kk + rz / 3 + perm[ll + rw / 3]]]] & 31
        n += d * d * grad4(h, x1, y1, z1, w1)
      end

      x2 = rx > 1 ? x0 + G4_TWO_ONE : x0 + G4_TWO
      y2 = ry > 1 ? y0 + G4_TWO_ONE : y0 + G4_TWO
      z2 = rz > 1 ? z0 + G4_TWO_ONE : z0 + G4_TWO
      w2 = rw > 1 ? w0 + G4_TWO_ONE : w0 + G4_TWO
      d = REACH - x2 * x2 - y2 * y2 - z2 * z2 - w2 * w2
      if d > 0.0
        d *= d
        h = perm[ii + rx / 2 + perm[jj + ry / 2 + perm[kk + rz / 2 + perm[ll + rw / 2]]]] & 31
        n += d * d * grad4(h, x2, y2, z2, w2)
      end

      x3 = rx > 0 ? x0 + G4_THREE_ONE : x0 + G4_THREE
      y3 = ry > 0 ? y0 + G4_THREE_ONE : y0 + G4_THREE
      z3 = rz > 0 ? z0 + G4_THREE_ONE : z0 + G4_THREE
      w3 = rw > 0 ? w0 + G4_THREE_ONE : w0 + G4_THREE
      d = REACH - x3 * x3 - y3 * y3 - z3 * z3 - w3 * w3
      if d > 0.0
        d *= d
        h = perm[ii + (rx + 2) / 3 + perm[jj + (ry + 2) / 3 + perm[kk + (rz + 2) / 3 + perm[ll + (rw + 2) / 3]]]] & 31
        n += d * d * grad4(h, x3, y3, z3, w3)
      end

      x4 = x0 + G4_LAST
      y4 = y0 + G4_LAST
      z4 = z0 + G4_LAST
      w4 = w0 + G4_LAST
      d = REACH - x4 * x4 - y4 * y4 - z4 * z4 - w4 * w4
      if d > 0.0
        d *= d
        h = perm[ii + 1 + perm[jj + 1 + perm[kk + 1 + perm[ll + 1]]]] & 31
        n += d * d * grad4(h, x4, y4, z4, w4)
      end
      n
    end
  end

  Messages.add(:noise_radius,
               en: "noise needs radius: to be more than 0, like noise(i * 0.1, loop: t, radius: 2). You gave %{got}.",
               ja: "noise の radius: には 0 より大きい数を渡してください（いまは %{got}）。例：noise(i * 0.1, loop: t, radius: 2)")
end
