# frozen_string_literal: true

require_relative "test_helper"
require "asobi/osc"
require "asobi/osc_out"
require "rbconfig"
require "socket"

# The process that sends a sketch's loops over OSC (DESIGN.md section 18):
# its timetable, by a clock of the test's own, and the process itself,
# heard on a port of 127.0.0.1 nobody else has.
class OscOutTest < Minitest::Test
  OSC = Asobi::OSC
  FILE = File.expand_path("../lib/asobi/osc_out.rb", __dir__)
  WAIT = 30 # seconds: how long anything may take before a test gives up

  # ---- the timetable ----

  # A loop as the live view writes it: [every, [[at, base64], ...]], and
  # true for one in beats.
  def row(every, starts, *beats) = [every, starts.map { |at, words| [at, [words].pack("m0")] }, *beats]

  # A timetable with +rows+, the page's clock at 0 when the test's is at +zero+.
  def table(*rows, zero: 100.0, now: 100.0)
    OSC::Timetable.new.tap { _1.change({ "loops" => rows, "zero" => zero }, now) }
  end

  # What goes from +from+ to +to+, looked at every +step+ seconds.
  def heard(table, from, to, step: 0.01)
    (0..((to - from) / step).round).flat_map { |i| table.due(from + i * step) }
  end

  def test_a_loop_goes_round
    times = table(row(1.0, [[0.0, "a"], [0.25, "b"], [0.5, "c"]]))
    assert_equal %w[a], times.due(100.0)
    assert_in_delta 100.25, times.next_at, 1e-9
    assert_empty times.due(100.2)
    assert_equal %w[b], times.due(100.26)
    assert_equal %w[c a b c a], heard(times, 100.27, 102.05)
    assert_in_delta 102.25, times.next_at, 1e-9
  end

  def test_loops_of_any_length_side_by_side_in_the_order_of_their_starts
    times = table(row(0.5, [[0.0, "a"]]), row(0.75, [[0.0, "x"], [0.7, "y"]]))
    assert_equal %w[a x], times.due(100.0)
    assert_equal %w[a y x a y a x a], heard(times, 100.01, 102.01) # 0.5, 0.7, 0.75, 1.0, 1.45, 1.5 (both), 2.0
  end

  def test_loops_that_start_together_send_the_same_message_once
    times = table(row(1.0, [[0.0, "a"]]), row(3.0, [[0.0, "a"], [0.5, "b"]]), row(0.1 * 3, [[0.0, "c"]]), row(0.3, [[0.0, "c"]]))
    assert_equal %w[a c], times.due(100.0)
    all = heard(times, 100.01, 106.05)
    assert_equal ["a"] * 6, all.grep("a") # 1 to 6: at 3 and 6 both start
    assert_equal ["b"] * 2, all.grep("b")
    assert_equal ["c"] * 20, all.grep("c") # 0.1 * 3 is not quite 0.3
  end

  def test_starts_written_in_any_order
    times = table(row(1.0, [[0.5, "c"], [0.0, "a"], [0.25, "b"]]))
    assert_equal %w[a b c a], heard(times, 100.0, 101.01)
  end

  def test_what_is_more_than_a_tenth_of_a_second_late_is_left_out
    times = table(row(0.05, [[0.0, "a"]]))
    times.due(100.0)
    assert_equal 2, times.due(107.02).size # 6.95 and 7.0, not the 140 before them
    slept = table(row(0.02, 20.times.map { [_1 * 0.001, "x"] }))
    assert_operator slept.due(100.0 + 8 * 3600).size, :<=, 101 # a night's sleep: a tenth of a second, no more
  end

  def test_a_changed_timetable_sends_no_start_twice
    beat = row(0.5, [[0.0, "a"]])
    times = table(beat)
    assert_equal %w[a], times.due(100.0)
    times.change({ "loops" => [beat] }, 100.0001)
    assert_equal %w[a], heard(times, 100.0, 100.51)
    times.change({ "loops" => [row(1.0, [[0.0, "a"], [0.5, "a"]])] }, 100.51) # the same starts, written another way
    assert_equal %w[a a], heard(times, 100.51, 101.51)
    times.change({ "loops" => [row(0.1, [[0.0, "a"]])] }, 101.51)
    assert_in_delta 101.6, times.next_at, 1e-9
  end

  def test_a_clock_put_right_neither_doubles_nor_drops_a_start
    [0.02, -0.02, 0.006, -0.006].each do |off|
      times = table(row(0.5, [[0.0, "a"], [0.25, "b"]]))
      assert_equal %w[a b a], heard(times, 100.0, 100.51)
      times.due(100.755) # b, just gone
      times.change({ "zero" => 100.0 + off }, 100.755)
      assert_equal %w[a b a b], heard(times, 100.755, 101.79), off
    end
  end

  # The clock goes back a little, then the sketch is saved.
  def test_a_timetable_changed_after_a_clock_put_back_sends_no_start_twice
    times = table(row(1.0, [[0.0, "a"]]), row(1.0, [[0.0, "b"]], true))
    times.due(100.0)
    assert_equal %w[a b], times.due(101.001)
    times.change({ "zero" => 100.02, "beat" => [100.02, 1.0] }, 101.001)
    assert_empty times.due(101.01)
    times.change({ "loops" => [row(1.0, [[0.0, "a"]]), row(1.0, [[0.0, "b"]], true), row(1.0, [[0.5, "c"]])] }, 101.01)
    assert_empty times.due(101.03)
    assert_equal %w[c a b], heard(times, 101.04, 102.05)
  end

  def test_another_pages_clock_goes_on_from_now
    [40.0, 160.0].each do |zero| # behind and ahead
      times = table(row(0.5, [[0.0, "a"]]))
      times.due(100.05)
      times.change({ "zero" => zero + 0.01 }, 100.05) # its start was 40 ms ago
      assert_empty times.due(100.1) if zero < 100
      times.change({ "zero" => 60.01 }, 100.1)
      assert_equal %w[a], heard(times, 100.1, 100.55)
    end
  end

  def test_a_clock_that_stands
    times = table(row(0.5, [[0.0, "a"], [0.25, "b"]]))
    assert_equal %w[a b], heard(times, 100.0, 100.3)
    times.change({ "zero" => nil }, 100.3)
    assert_nil times.next_at
    assert_empty heard(times, 100.3, 105.0)
    times.change({ "zero" => 104.71 }, 105.0) # on from 0.29, where the page stood
    assert_equal %w[a b], heard(times, 105.0, 105.5)
  end

  def test_the_first_start_goes_when_the_page_is_just_open
    young = OSC::Timetable.new
    young.change({ "loops" => [row(0.5, [[0.0, "a"], [0.45, "b"]])] }, 100.0)
    assert_nil young.next_at
    assert_empty young.due(100.0)
    young.change({ "zero" => 99.96 }, 100.0)
    assert_equal %w[a], young.due(100.0) # 40 ms ago; "b" of the loop before never was
    assert_equal %w[b], young.due(100.42)

    old = OSC::Timetable.new
    old.change({ "loops" => [row(0.5, [[0.0, "a"]])], "zero" => 99.7 }, 100.0)
    assert_empty old.due(100.0)
    assert_in_delta 100.2, old.next_at, 1e-9
  end

  def test_no_start_is_lost_or_doubled_in_an_hour_of_fractions
    [0.1, 0.3, 1 / 3.0, 60.0 / 174].each do |every|
      times = table(row(every, [[0.0, "a"]]))
      count = 0
      now = 100.0
      count += times.due(now += 0.0371).size while now < 700.0
      assert_equal ((now - 100.0) / every).floor + 1, count, every
      times.change({ "loops" => [row(every, [[0.0, "a"]])] }, now)
      assert_operator times.next_at, :>, now
      assert_operator times.next_at, :<=, now + every + 1e-6
    end
  end

  # ---- the beat from outside (section 19): [when its clock was at 0, its speed] ----

  def test_loops_in_beats_go_by_the_beats_clock
    times = table(row(0.5, [[0.0, "beat"]], true), row(0.5, [[0.0, "page"]]))
    assert_equal %w[beat page beat page], heard(times, 100.0, 100.505), "no beat from outside: together"
    times.change({ "beat" => [99.8, 1.25] }, 100.505) # 0.88125 s of the beat now, 1.25 s of it a second
    assert_in_delta 100.6, times.next_at, 1e-9
    seen = (1..200).flat_map { |i| times.due(100.505 + i * 0.01).map { [_1, (100.505 + i * 0.01).round(3)] } }
    assert_equal [100.605, 101.005, 101.405, 101.805, 102.205], seen.filter_map { |word, at| at if word == "beat" }
    assert_equal [101.005, 101.505, 102.005, 102.505], seen.filter_map { |word, at| at if word == "page" }
    times.change({ "beat" => nil }, 102.505) # another picture's: the page's clock again
    assert_equal %w[beat page], heard(times, 102.505, 103.01).sort
  end

  def test_the_same_message_in_beats_and_in_seconds_goes_once_while_they_meet
    times = table(row(0.5, [[0.0, "a"]], true), row(0.5, [[0.0, "a"]]))
    assert_equal %w[a a a], heard(times, 100.0, 101.01)
    times.change({ "beat" => [100.0, 2.0] }, 101.01)
    assert_equal %w[a a a a], heard(times, 101.01, 102.01), "1.25, 1.5, 1.75 and 2.0: at 1.5 and 2.0 both start"
  end

  # Each hit puts the line right by a little, and changes its speed.
  def test_a_line_put_right_with_every_hit_sends_each_start_once
    random = Random.new(6)
    times = table(row(0.5, [[0.0, "0"], [0.125, "1"], [0.25, "2"], [0.375, "3"]], true))
    seen = []
    now = 100.0
    300.times do |k|
      now += 0.4
      at = k * 0.5 + 0.5 + random.rand(-0.02..0.02) # the beat's seconds: 150 BPM at a tempo of 120
      speed = 1.25 * random.rand(0.95..1.05)
      seen.concat(heard(times, now - 0.4, now, step: 0.002))
      times.change({ "beat" => [now - at / speed, speed] }, now)
    end
    assert_in_delta 1200, seen.size, 4
    assert_empty seen.drop(8).each_cons(2).reject { |a, b| (b.to_i - a.to_i) % 4 == 1 }, "0 1 2 3 0 1: none twice, none lost"
  end

  # The tenth of a second is the page's, however fast the beat goes.
  def test_what_is_too_late_is_the_same_at_every_tempo
    [0.5, 1.0, 2.0, 4.0].each do |speed|
      times = OSC::Timetable.new
      times.change({ "loops" => [row(1.0, [[0.0, "a"]], true)], "zero" => 100.0, "beat" => [100.0, speed] }, 100.0)
      assert_equal %w[a], times.due(100.0)
      assert_equal %w[a], times.due(100.0 + 1 / speed + 0.09), "90 ms late at #{speed}"
      assert_empty times.due(100.0 + 2 / speed + 0.11), "110 ms late at #{speed}"
    end
  end

  def test_a_small_step_of_the_beat_is_the_pages_at_every_tempo
    [0.5, 1.0, 4.0].each do |speed|
      times = table(row(1.0, [[0.0, "a"]], true))
      times.due(100.0)
      times.change({ "beat" => [100.0, speed] }, 100.0)
      after = 1 / speed
      assert_equal %w[a], times.due(100.0 + after + 0.001)
      times.change({ "beat" => [100.09, speed] }, 100.0 + after + 0.001) # 90 ms back: not another place in the song
      assert_empty times.due(100.0 + after + 0.099), "at #{speed}"
      young = OSC::Timetable.new
      young.change({ "loops" => [row(1.0, [[0.0, "a"]], true)], "zero" => 99.91, "beat" => [99.91, speed] }, 100.0)
      assert_equal %w[a], young.due(100.0), "90 ms ago at #{speed}"
    end
  end

  def test_a_beat_that_jumps_goes_on_from_there
    times = table(row(0.5, [[0.0, "a"], [0.25, "b"]], true))
    times.change({ "beat" => [98.0, 1.0] }, 100.0)
    assert_equal %w[b a], heard(times, 100.01, 100.52), "2 s on: from now"
    times.change({ "beat" => [100.5, 1.0] }, 100.52) # back at the start (outside counts from 0 again)
    assert_equal %w[b a], heard(times, 100.53, 101.01)
  end

  def test_the_beat_stands_with_the_page
    times = table(row(0.5, [[0.0, "a"], [0.25, "b"]], true))
    times.change({ "beat" => [100.0, 1.0] }, 100.0)
    assert_equal %w[a b], heard(times, 100.0, 100.3)
    times.change({ "zero" => nil }, 100.3)
    assert_nil times.next_at
    assert_empty heard(times, 100.3, 103.0)
    times.change({ "beat" => [100.2, 1.0] }, 103.0) # hits still come
    assert_empty heard(times, 103.0, 104.0)
    times.change({ "zero" => 103.7, "beat" => [100.2, 1.0] }, 104.0) # on, where the outside is: 3.8
    assert_equal %w[b a b], heard(times, 104.0, 104.5), "3.75 (a moment ago), 4.0 and 4.25"
  end

  def test_nothing_to_send
    times = table
    assert_nil times.next_at
    assert_empty times.due(101.0)
  end

  # ---- the process ----

  def setup
    @ear = UDPSocket.new
    @ear.bind("127.0.0.1", 0)
    @children = []
  end

  def teardown
    @ear.close
    @children.each do |io|
      Process.kill(:KILL, io.pid)
      io.close
    rescue Errno::ESRCH, IOError
      nil
    end
  end

  def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)

  def child
    IO.popen([{ "RUBYOPT" => nil }, RbConfig.ruby, "--disable-gems", FILE], "r+").tap { @children << _1 }
  end

  def tell(io, **news)
    io.puts(JSON.generate(news))
    io.flush
  end

  def to_ear = ["127.0.0.1", @ear.addr[1]]

  # The next +count+ messages: [seconds, bytes] each.
  def hear(count)
    Array.new(count) do
      flunk "nothing came in #{WAIT} seconds" unless @ear.wait_readable(WAIT)
      [clock, @ear.recvfrom_nonblock(1024).first]
    end
  end

  def silent?(seconds) = !@ear.wait_readable(seconds)

  def steps(count) = Array.new(count) { [_1 * 0.05, [OSC.write("/step", [_1])].pack("m0")] }

  # Waits until process +pid+ is gone.
  def assert_gone(pid)
    limit = clock + WAIT
    loop do
      Process.kill(0, pid)
      flunk "process #{pid} is still there" if clock > limit
      sleep 0.02
    rescue Errno::ESRCH
      return pass
    end
  end

  def test_the_process_sends_by_the_timetable
    io = child
    tell(io, to: to_ear, loops: [[0.2, steps(4)]], zero: clock)
    heard = hear(24)
    numbers = heard.map { |_, bytes| OSC.read(bytes).first }
    assert_equal ["/step"], numbers.map(&:address).uniq
    first = numbers.first.number.to_i
    # (a busy computer may leave out what is over 0.1 s late: the order holds)
    turns = numbers.each_cons(2).map { |a, b| (b.number - a.number) % 4 }
    assert_equal 1.0, turns.sort[turns.size / 2], "from #{first}: #{numbers.map(&:number)}"
    gaps = heard.map(&:first).each_cons(2).map { |a, b| b - a }.sort
    assert_in_delta 0.05, gaps[gaps.size / 2], 0.02
  end

  def test_the_process_ends_when_its_input_closes
    io = child
    tell(io, to: to_ear, loops: [[0.05, steps(1)]], zero: clock)
    hear(2)
    pid = io.pid
    io.close # waits for it
    assert_predicate Process.last_status, :exited?
    assert_gone(pid)
  end

  def test_the_process_stands_still_and_goes_on
    io = child
    tell(io, to: to_ear, loops: [[0.05, steps(1)]], zero: clock)
    hear(2)
    tell(io, zero: nil)
    nil until silent?(0.5) || !@ear.recvfrom_nonblock(1024) # what was on its way
    assert silent?(0.3)
    tell(io, zero: clock)
    hear(3)
  end

  def test_nobody_there_and_ctrl_c_do_not_stop_it
    gone = UDPSocket.new.tap { _1.bind("127.0.0.1", 0) }
    port = gone.addr[1]
    gone.close
    io = child
    tell(io, to: ["127.0.0.1", port], loops: [[0.05, steps(1)]], zero: clock)
    tell(io, to: to_ear)
    hear(1)
    Process.kill(:INT, io.pid)
    hear(5)
  end

  # asobi killed without a word (kill -9): the process goes with it.
  def test_the_process_does_not_outlive_asobi
    script = <<~RUBY
      child = IO.popen([{ "RUBYOPT" => nil }, #{RbConfig.ruby.dump}, "--disable-gems", #{FILE.dump}], "r+")
      child.puts #{JSON.generate({ to: to_ear, loops: [[0.05, steps(1)]], zero: 0 }).dump}
      child.flush
      puts child.pid
      $stdout.flush
      sleep
    RUBY
    asobi = IO.popen([RbConfig.ruby, "-e", script])
    @children << asobi
    pid = Integer(asobi.gets)
    hear(2)
    Process.kill(0, pid)
    Process.kill(:KILL, asobi.pid)
    assert_gone(pid)
  end
end
