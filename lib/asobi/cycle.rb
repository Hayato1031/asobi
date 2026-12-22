# frozen_string_literal: true

module Asobi
  # Things that hold themselves.
  #
  #   row = [6, 9, 12]
  #   row << row
  #   row.to_art      three discs, and an arrow that goes round and back
  #
  # Ruby writes such a list as [6, 9, 12, [...]]: it notes what it is
  # writing, and when it meets the same thing again inside it, it writes
  # [...] and goes no further. Here the same is done with pictures. While an
  # Array, a Hash or an object with a to_art of its own is becoming a
  # picture, it is on the trail; met again before it is done, its place is
  # taken by Cycle::MARK, one picture like any other.
  #
  # Only the way in counts, and only the very same object (equal?, not ==).
  # A list that is merely used twice, [a, a], is drawn twice.
  #
  # The trail is per thread (strictly, per fiber), as Memo's notes are, and
  # everything is taken off it again however its picture ends.
  module Cycle
    TRAIL = :asobi_trail # the Thread.current slot

    module_function

    # Is +thing+ becoming a picture right now?
    def inside?(thing) = Thread.current[TRAIL]&.key?(thing) || false

    # What the block makes of +thing+, which is on the trail meanwhile; the
    # mark when it is there already.
    def once(thing)
      return MARK if inside?(thing)

      enter(thing)
      begin
        yield
      ensure
        leave(thing)
      end
    end

    def enter(thing) = (Thread.current[TRAIL] ||= {}.compare_by_identity)[thing] = true

    def leave(thing) = Thread.current[TRAIL]&.delete(thing)

    # The arrow, one filled shape (so colored paints all of it): from a thin
    # tail clockwise round a circle of radius 7, wider and wider, to a head
    # that points back at the tail. About as tall as a letter. Points, and
    # curves as [c1x, c1y, c2x, c2y, x, y]: the outer edge, the head, and
    # the inner edge back.
    MARK = Path.build do |pen|
      pen.move(6.95, 2.81)
      [
        [5.89, 5.63, 2.96, 7.69, -0.13, 7.70], [-3.23, 7.71, -6.28, 5.66, -7.42, 2.70],
        [-8.57, -0.26, -7.72, -3.93, -5.31, -6.11], [-2.90, -8.30, 0.92, -8.83, 3.90, -7.33],
        [6.40, -8.36], [6.61, -1.43], [0.17, -4.00], [2.68, -5.03],
        [0.69, -6.17, -2.04, -5.96, -3.87, -4.45], [-5.70, -2.95, -6.51, -0.24, -5.73, 2.09],
        [-4.96, 4.41, -2.64, 6.19, -0.11, 6.30], [2.42, 6.41, 4.99, 4.83, 6.03, 2.43]
      ].each { _1.size == 2 ? pen.line(*_1) : pen.curve(*_1) }
      pen.close
    end
  end
end
