# frozen_string_literal: true

require_relative "test_helper"
require "asobi/live"
require "json"
require "socket"
require "stringio"
require "timeout"
require "tmpdir"

# The live view sends OSC (0.5.0, DESIGN.md section 18, "OSC を送る"): what a
# window tells it (POST /send), which window decides, and what then arrives
# over UDP. The windows here are plain sockets that say what the page would;
# the last test opens the page itself in Chrome. What a reel sends is in
# sending_test.rb, the process that keeps the time in osc_out_test.rb, what
# the player tells its page in site_test.rb (player-check.js).
#
# Everything goes to a port of the test's own, never to 4560 (Sonic Pi).
class LiveSendTest < Minitest::Test
  STEPS = 'show circle(5).repeat(4).in_row.flash(every: 0.4).one_by_one.sending("/step")'
  NOTE = 'show circle(5).pulse.when_clicked.sending("/note", 60)'

  def setup
    super
    @renderer = Asobi::Reel.default_renderer
    Asobi::Reel.default_renderer = :canvas
    @said = StringIO.new
    @sockets = []
    @ear = listener # in Sonic Pi's place
  end

  def teardown
    @server&.stop
    @sockets.each { _1.close unless _1.closed? }
    Asobi::Reel.default_renderer = @renderer
  end

  def listener
    udp = UDPSocket.new
    udp.bind("127.0.0.1", 0)
    @sockets << udp
    udp
  end

  # A live view that sends to @ear; what it says is in @said.
  def server(**options)
    @server = Asobi::Live::Server.new(port: 0, osc_port: 0, osc_to: ["127.0.0.1", @ear.addr[1]], out: @said, **options)
  end

  def sending = @server.instance_variable_get(:@sending)
  def child = sending.instance_variable_get(:@child)

  def reel(code) = Asobi::Sketch.run("#{code}\n", name: "a.rb").tap { assert_nil _1["error"] }
  def show(code) = @server.push(reel(code))

  # A window of the live view opens its /events, as its page does.
  def window(name = "a", path: "/events?w=#{name}")
    socket = TCPSocket.new("127.0.0.1", @server.port)
    @sockets << socket
    socket.write "GET #{path} HTTP/1.1\r\nHost: 127.0.0.1:#{@server.port}\r\n\r\n"
    Timeout.timeout(5) do
      assert_match(%r{\AHTTP/1.1 200}, socket.gets)
      nil until socket.gets.strip.empty?
    end
    socket
  end

  # The next event of a window: { "id" => "1", "data" => ... }, and "event".
  def event(socket)
    Timeout.timeout(10) do
      fields = {}
      while (line = socket.gets.chomp) != "" || !fields.key?("data")
        name, value = line.split(": ", 2)
        fields[name] = value if value && name != ""
      end
      fields.merge("data" => JSON.parse(fields["data"]))
    end
  end

  # What a page tells (POST /send); answers the status. +headers+: others
  # than its browser would send (nil: left out).
  def tell(news, headers = {}, body: JSON.generate(news))
    here = "127.0.0.1:#{@server.port}"
    lines = { "Host" => here, "Origin" => "http://#{here}", "Content-Type" => "application/json",
              "Content-Length" => body.bytesize }.merge(headers).compact
    socket = TCPSocket.new("127.0.0.1", @server.port)
    socket.write "POST /send HTTP/1.1\r\n#{lines.map { |name, value| "#{name}: #{value}\r\n" }.join}\r\n#{body}"
    Timeout.timeout(5) { socket.read }[%r{\AHTTP/1.1 (\d+)}, 1].to_i
  ensure
    socket&.close
  end

  # What it tells when send +number+ of a reaction happens.
  def hit(name, number, *values, **more) = tell({ w: name, sends: [[number, *values]], hit: number, **more })

  # The clock of a page that is +seconds+ old.
  def clock(seconds = 0.0, stands: false) = [seconds, (Time.now.to_f * 1000).floor, stands]

  # A window that is open and has told its clock.
  def used_window(name = "a", seconds = 0.0)
    window(name).tap { assert_equal 204, tell({ w: name, clock: clock(seconds) }) }
  end

  def message(address, *args) = Asobi::OSC.write(address, args)

  # The next message that arrives.
  def hear = Timeout.timeout(10) { @ear.recv(4096) }

  # The next +count+ of them, as the first number of each and when it came.
  def heard(count)
    Array.new(count) do
      number = Asobi::OSC.read(hear).first.number
      [number, Process.clock_gettime(Process::CLOCK_MONOTONIC)]
    end.transpose
  end

  # Nothing arrives for a while, after what is on its way.
  def assert_hushed(seconds = 0.6)
    Timeout.timeout(15) { nil while @ear.wait_readable(seconds) && @ear.recv(4096) }
  end

  # STEPS as they should come: 0.1 s apart, 0 1 2 3 0 1 ... A computer that has
  # much else to do stumbles now and then: one good stretch of 16 is enough.
  def assert_in_step(gap = 0.1)
    seen = Array.new(5) do
      numbers, times = heard(16)
      gaps = times.each_cons(2).map { _2 - _1 }.sort
      in_turn = numbers.each_cons(2).count { (_2 - _1) % 4 == 1 }
      return pass if gaps[7].between?(gap * 0.7, gap * 1.3) && in_turn >= 12

      [numbers, gaps[7].round(3)]
    end
    flunk "never #{gap} s apart and in turn: #{seen}"
  end

  # ---- the loops ----

  def test_the_loops_go_by_the_clock_of_the_page
    server
    show STEPS
    window
    assert_hushed(0.3) # no clock, no start
    assert_equal 204, tell({ w: "a", clock: clock })
    assert_in_step
  end

  def test_they_stand_and_go_on_with_the_page
    server
    show STEPS
    used_window
    heard(2)
    assert_equal 204, tell({ w: "a", used: true, clock: clock(0.3, stands: true) })
    assert_hushed
    assert_equal 204, tell({ w: "a", used: true, clock: clock(0.3) })
    heard(4)
  end

  # A beat from outside, twice as fast as the picture's 120: loops in beats go
  # by it, those in seconds do not (DESIGN.md section 19).
  def test_loops_in_beats_go_by_the_beat_from_outside
    server
    show STEPS.sub("every: 0.4", "beats: 0.8").prepend("bpm on_osc(\"/beat\"); ")
    window
    assert_equal 204, tell({ w: "a", clock: clock, beat: nil })
    assert_in_step
    assert_equal 204, tell({ w: "a", clock: clock(9.0), beat: [18.0, 2] })
    assert_in_step(0.05)
    assert_equal [[2, true]], sending.instance_variable_get(:@loops).map { [_1.size - 1, _1[2]] }
    assert_equal 204, tell({ w: "a", clock: clock(12.0, stands: true), beat: [24.0, 2] })
    assert_hushed
    show STEPS # in seconds
    assert_equal 204, tell({ w: "a", clock: clock(12.0), beat: [24.0, 2] })
    assert_in_step
  end

  # Told each second, the beat goes on as it was: only another speed, or
  # another place, is news.
  def test_a_beat_told_again_is_no_news
    server
    show STEPS
    window
    place = -> { sending.instance_variable_get(:@windows)["a"].beat }
    start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    at = -> { 40 + (Process.clock_gettime(Process::CLOCK_MONOTONIC) - start) * 1.25 }
    exact = -> { (Time.now.to_f * 1000) }
    assert_equal 204, tell({ w: "a", clock: [1.0, exact.call, false], beat: [at.call, 1.25] })
    first = place.call
    assert_in_delta start - 40 / 1.25, first[0], 0.1
    assert_equal 1.25, first[1]
    5.times { assert_equal 204, tell({ w: "a", clock: [1.0, exact.call, false], beat: [at.call, 1.25] }) }
    assert_in_delta first[0], place.call[0], 0.02
    assert_equal 204, tell({ w: "a", clock: [1.0, exact.call, false], beat: [at.call, 1.3] })
    assert_equal 1.3, place.call[1]
    assert_equal 204, tell({ w: "a", clock: [1.0, exact.call, false], beat: [at.call + 1, 1.3] })
    assert_operator place.call[0], :<, first[0] + 3
    assert_equal 204, tell({ w: "a", clock: [1.0, exact.call, false] })
    assert_nil place.call, "no beat from outside any more"
  end

  def test_two_windows_send_each_start_once
    server
    show STEPS
    used_window("a", 10.0)
    used_window("b", 20.05) # half a step apart
    heard(3)
    assert_in_step
  end

  def test_saving_the_same_loops_sends_no_start_again
    server
    steps = STEPS.sub("repeat(4)", "repeat(40)").sub("0.4", "4") # (a round no busy computer sleeps through)
    show steps
    used_window
    numbers = []
    colors = %w[red gold teal navy pink]
    20.times do |i|
      show steps.sub(".flash", ".colored(:#{colors[i % 5]}).flash")
      numbers.concat(heard(1).first)
    end
    assert_empty numbers.each_cons(2).select { |a, b| a == b }, numbers.inspect
    assert_equal 1, @said.string.lines.size, "and it is said once: #{@said.string}"
  end

  def test_the_loops_stop_when_their_windows_have_gone
    server
    show STEPS
    first = used_window("a")
    heard(2)
    assert_equal 204, tell({ w: "a", bye: true }) # it closes, and says so
    assert_hushed
    first.close
    second = used_window("b")
    heard(2)
    second.close # it crashed
    assert_hushed
    used_window("c")
    heard(2)
  end

  def test_their_process_runs_only_while_a_sketch_has_loops
    server
    show NOTE
    assert_nil child
    show STEPS
    first = child.pid
    show "#{STEPS}; send_osc \"/x\", by(:mouse_x)"
    assert_equal first, child.pid, "one process, whatever is saved"
    show NOTE
    assert_nil child
    assert_gone first
    show STEPS
    second = child.pid
    @server.stop
    assert_gone second
  end

  def assert_gone(pid)
    Timeout.timeout(10) { sleep 0.02 while Process.kill(0, pid) }
  rescue Errno::ESRCH
    pass
  end

  def test_their_process_is_started_again_when_it_ended
    server
    show STEPS
    used_window
    heard(2)
    Process.kill(:KILL, child.pid)
    assert_hushed
    assert_equal 204, tell({ w: "a", used: true, clock: clock(5.0) })
    heard(4)
    refute_includes @said.string, "couldn't"
  end

  def test_when_their_process_cannot_be_had_the_rest_goes_on
    server
    tries = 0
    sending.define_singleton_method(:start) { (tries += 1) && raise(Errno::EAGAIN) }
    show "#{STEPS}; send_osc \"/x\", by(:mouse_x)"
    window
    assert_equal 204, tell({ w: "a", clock: clock, sends: [[1, 0.5]] })
    assert_equal message("/x", 0.5), hear
    assert_equal 204, tell({ w: "a", sends: [[1, 0.25]] })
    assert_equal message("/x", 0.25), hear
    assert_equal 1, @said.string.scan("couldn't start the small program that sends OSC").size, @said.string
    assert_equal 1, tries, "not again and again"
    show STEPS
    assert_equal 2, @said.string.scan("couldn't start").size, "a save tries again"
  end

  def test_the_whole_picture_gives_way_to_what_is_sent
    server
    builder = Asobi::Live.finish_later(@server)
    assert_equal(-3, builder.instance_variable_get(:@thread).priority)
  ensure
    builder&.stop
  end

  # ---- reactions and send_osc ----

  def test_a_reaction_is_sent_each_time
    server
    show 'show circle(5).pulse.when_clicked.sending("/note", 60, by(:mouse_x), "x", by(:mouse_y))'
    used_window
    2.times { assert_equal 204, hit("a", 0, 0.5, 1) }
    2.times { assert_equal message("/note", 60, 0.5, "x", 1.0), hear }
    assert_equal 204, tell({ w: "a", sends: [[0, 0.1, 0.2]] }) # how it stands: nothing happened
    assert_equal 204, hit("a", 0, 0, 0.25)
    assert_equal message("/note", 60, 0.0, "x", 0.25), hear
  end

  # (1 and 1.0 are one number for Ruby's ==, and two kinds of number for OSC)
  def test_a_whole_number_made_a_float_is_sent_as_one_from_then_on
    server
    [["60", 60], ["60.0", 60.0], ["60", 60]].each do |written, number|
      show NOTE.sub("60", written)
      used_window
      assert_equal 204, hit("a", 0)
      assert_equal message("/note", number), hear
    end
  end

  def test_a_send_osc_goes_when_it_changes
    server
    show 'send_osc "/x", by(:mouse_x), "and", by(:mouse_y); show circle(5).pulse.when_clicked.sending("/click")'
    window
    assert_equal 204, tell({ w: "a", sends: [[0], [1, 0.5, 0.5]] })
    assert_hushed(0.1) # which window decides?
    assert_equal 204, tell({ w: "a", clock: clock })
    assert_equal message("/x", 0.5, "and", 0.5), hear
    assert_equal 204, tell({ w: "a", used: true, clock: clock, sends: [[0], [1, 0.5, 0.5]] }) # the same
    assert_equal 204, tell({ w: "a", clock: clock, sends: [[0], [1, 0.5, 0.75]], hit: 0 })
    assert_equal message("/click"), hear, "its numbers come 30 times a second at most: not with each click"
    assert_equal 204, tell({ w: "a", clock: clock, sends: [[0], [1, 0.5, 0.75]] })
    assert_equal message("/x", 0.5, "and", 0.75), hear
  end

  def test_a_telling_that_was_overtaken_counts_no_more
    server
    show 'send_osc "/x", by(:mouse_x); show circle(5).pulse.when_clicked.sending("/click")'
    window
    seconds, now, = clock
    tell({ w: "a", clock: [seconds + 0.04, now + 40, false], sends: [[0], [1, 0.75]] })
    tell({ w: "a", clock: [seconds, now, false], sends: [[0], [1, 0.5]] })
    tell({ w: "a", clock: [seconds, now, false], sends: [[0], [1, 0.5]], hit: 0 })
    assert_equal message("/x", 0.75), hear
    assert_equal message("/click"), hear, "but what happened, happened"
    tell({ w: "a", clock: [seconds, now - 5000, false], sends: [[0], [1, 0.5]] }) # the computer's clock was put back
    assert_equal message("/x", 0.5), hear
  end

  def test_the_values_of_the_window_that_decides_go
    server
    show 'send_osc "/x", by(:mouse_x); show circle(5)'
    used_window("a")
    used_window("b")
    assert_equal 204, tell({ w: "a", sends: [[0, 0.1]] })
    assert_equal 204, tell({ w: "b", sends: [[0, 0.2]] })
    assert_equal message("/x", 0.2), hear
    assert_equal 204, tell({ w: "a", sends: [[0, 0.3]] })
    assert_equal 204, tell({ w: "a", used: true })
    assert_equal message("/x", 0.3), hear, "as soon as it decides"
    assert_equal 204, tell({ w: "a", bye: true })
    assert_equal message("/x", 0.2), hear, "and the other one again"
  end

  def test_a_changed_list_starts_anew
    server
    show 'send_osc "/x", by(:mouse_x); show circle(5)'
    used_window
    tell({ w: "a", sends: [[0, 0.5]] })
    assert_equal message("/x", 0.5), hear
    show 'send_osc "/x", by(:mouse_x); show circle(6)'
    tell({ w: "a", sends: [[0, 0.5]] })
    show 'send_osc "/x", by(:mouse_y); show circle(6)'
    tell({ w: "a", sends: [[0, 0.5]] })
    assert_equal message("/x", 0.5), hear, "once for the new list, not for the new picture"
    tell({ w: "a", sends: [[0, 0.25]] })
    assert_equal message("/x", 0.25), hear
  end

  # ---- the windows ----

  def test_the_window_used_last_decides
    server
    show NOTE
    a = window("a")
    used_window("b")
    decides = ->(name) { assert_equal name, sending.instance_variable_get(:@windows).key(sending.send(:current)) }
    window("s")
    decides.("b")
    tell({ w: "a", clock: clock(3.0) })
    decides.("a")
    tell({ w: "b", used: false, clock: clock(4.0) }) # only its clock moved
    decides.("a")
    tell({ w: "b", used: true })
    decides.("b")
    tell({ w: "s", stage: true, used: true, clock: clock })
    decides.("b") # a stage window only when it is alone
    tell({ w: "b", bye: true })
    decides.("a")
    a.close
    Timeout.timeout(10) { sleep 0.05 while sending.instance_variable_get(:@windows).key?("a") }
    decides.("s")
  end

  def test_only_the_window_that_decides_is_heard
    server
    show 'show circle(5).pulse.when_clicked.sending("/note", by(:mouse_x))'
    used_window("a")
    used_window("b")
    assert_equal 204, hit("a", 0, 0.1)
    assert_equal 204, hit("b", 0, 0.2)
    assert_equal message("/note", 0.2), hear
    tell({ w: "a", used: true })
    hit("b", 0, 0.3)
    hit("a", 0, 0.4)
    assert_equal message("/note", 0.4), hear
    hit("b", 0, 0.5, used: true)
    assert_equal message("/note", 0.5), hear, "the click that brings a window to the front"
  end

  def test_a_window_that_connects_again_keeps_its_place
    server
    show NOTE
    first = used_window("a")
    window("a") # its browser is back before the end of the old one shows
    first.close
    windows = sending.instance_variable_get(:@windows)
    Timeout.timeout(10) { sleep 0.05 until windows["a"].streams == 1 }
    hit("a", 0)
    assert_equal message("/note", 60), hear
  end

  def test_what_is_told_of_the_picture_before_is_left_out
    server
    page = window
    show NOTE
    before = event(page)
    show 'show circle(5).pulse.when_clicked.sending("/other")'
    after = event(page).then { _1["event"] ? event(page) : _1 } # ("event: osc" says where to)
    refute_equal before["id"], after["id"]
    tell({ w: "a", clock: clock })
    assert_equal 204, hit("a", 0, reel: before["id"])
    assert_equal 204, hit("a", 7, 0.5, reel: before["id"])
    assert_equal 204, hit("a", 0, reel: after["id"])
    assert_equal message("/other"), hear
  end

  def test_a_first_look_and_a_mistake_change_nothing
    server
    page = window
    show 'send_osc "/x", by(:mouse_x); show circle(5)'
    whole = event(page)["id"]
    assert_equal "osc", event(page)["event"]
    tell({ w: "a", reel: whole, clock: clock, sends: [[0, 0.5]] })
    assert_equal message("/x", 0.5), hear
    first_look = Asobi::Sketch.run("send_osc \"/y\", by(:mouse_y); show circle(5).animate(2) { |c, t| c.scale(1 + t) }\n", preview: true)
    assert first_look["pending"]
    @server.push(first_look)
    tell({ w: "a", reel: event(page)["id"], sends: [[0, 0.1]] })
    @server.push(Asobi::Sketch.run("show circl\n"))
    assert event(page)["data"]["error"]
    tell({ w: "a", reel: whole, sends: [[0, 0.75]] })
    assert_equal message("/x", 0.75), hear
    @server.push(Asobi::Sketch.run("show circle(5)\n")) # nothing to send
    assert_equal 204, tell({ w: "a", reel: whole, sends: [[0, 0.1]] })
    assert_equal 400, tell({ w: "a", sends: [[0, 0.1]] })
    assert_hushed(0.1)
  end

  def test_the_windows_hear_where_it_goes
    server
    early = window
    show "show circle(5)"
    assert_nil event(early)["event"]
    show NOTE
    assert_nil event(early)["event"], "the picture first"
    where = { "event" => "osc", "data" => { "to" => "127.0.0.1:#{@ear.addr[1]}" } }
    assert_equal where, event(early).except("id")
    show STEPS
    assert_nil event(early)["event"], "once"
    late = window("b")
    assert_nil event(late)["event"]
    assert_equal where, event(late)
  end

  # ---- who may ask ----

  def test_only_our_own_page_may_ask
    server
    show NOTE
    used_window
    port = @server.port
    click = { w: "a", sends: [[0]], hit: 0 }
    assert_equal 204, tell(click, { "Origin" => "http://localhost:#{port}", "Host" => "localhost:#{port}" })
    assert_equal message("/note", 60), hear
    refused = {
      "another site" => { "Origin" => "http://example.com" },
      "another port" => { "Origin" => "http://127.0.0.1:#{port + 1}" },
      "no port" => { "Origin" => "http://127.0.0.1" },
      "https" => { "Origin" => "https://127.0.0.1:#{port}" },
      "a file" => { "Origin" => "null" },
      "no origin" => { "Origin" => nil },
      "a name like ours" => { "Origin" => "http://127.0.0.1:#{port}.example.com" },
      "two origins" => { "origin" => "http://example.com" },
      "another host" => { "Host" => "example.com:#{port}" },
      "no host" => { "Host" => nil }
    }
    refused.each { |name, headers| assert_equal 403, tell(click, headers), name }
    ["text/plain", "text/plain; application/json", "application/x-www-form-urlencoded", "application/jsonp", "", nil].each do |type|
      assert_equal 415, tell(click, { "Content-Type" => type }), type.inspect
    end
    assert_equal 415, tell(click, { "content-type" => "text/plain" }), "two types"
    assert_equal 204, tell(click, { "Content-Type" => "Application/JSON; charset=utf-8" })
    assert_equal message("/note", 60), hear, "one, and nothing of the others"
    assert_hushed(0.1)
  end

  def test_a_body_that_is_too_long_or_not_whole_is_refused
    server
    show NOTE
    used_window
    click = JSON.generate({ w: "a", sends: [[0]], hit: 0 })
    assert_equal 413, tell(nil, body: click.ljust(4097))
    assert_equal 413, tell(nil, body: click.ljust(100_000))
    assert_equal 413, tell(nil, { "Content-Length" => 999_999_999 }, body: click)
    [nil, "", "-1", "1e2", "0x20", "9999999999"].each do |length|
      assert_equal 400, tell(nil, { "Content-Length" => length }, body: click), length.inspect
    end
    assert_equal 400, tell(nil, { "content-length" => click.bytesize }, body: click), "two lengths"
    assert_equal 400, tell(nil, { "Transfer-Encoding" => "chunked" }, body: click)
    assert_equal 400, tell(nil, { "Content-Length" => click.bytesize - 1 }, body: click), "cut short"
    assert_equal 204, tell(nil, body: click.ljust(4096))
    assert_equal message("/note", 60), hear, "4096 bytes are fine"
    assert_hushed(0.1)
  end

  def test_the_rest_of_a_body_is_not_waited_for_long
    server
    show NOTE
    socket = TCPSocket.new("127.0.0.1", @server.port)
    @sockets << socket
    here = "127.0.0.1:#{@server.port}"
    socket.write "POST /send HTTP/1.1\r\nHost: #{here}\r\nOrigin: http://#{here}\r\nContent-Type: application/json\r\n" \
                 "Content-Length: 40\r\n\r\n{"
    Timeout.timeout(10) { assert_equal "", socket.read }
  end

  def test_what_is_not_like_that_is_refused_and_nothing_is_sent
    server
    show "#{STEPS.sub("0.4", "400")}; send_osc \"/x\", by(:mouse_x)"
    used_window
    assert_equal message("/step", 0), hear
    used = [0.0, (Time.now.to_f * 1000).floor]
    assert_equal 409, tell({ w: "b", clock: clock, sends: [[1, 0.5]] }), "no such window"
    assert_equal 409, tell({ w: "toolong" * 4, clock: clock })
    wrong = {
      "no name" => { sends: [[1, 0.5]] }, "a name of nothing" => { w: "" }, "capitals" => { w: "A" }, "33 letters" => { w: "a" * 33 },
      "a list as a name" => { w: ["a"] }, "a list" => [], "a text" => "a", "nothing" => nil, "another field" => { w: "a", to: "x" },
      "stage" => { w: "a", stage: 1 }, "used" => { w: "a", used: "yes" }, "bye" => { w: "a", bye: [] }, "reel" => { w: "a", reel: 1 },
      "clock" => { w: "a", clock: 5 }, "a short clock" => { w: "a", clock: used }, "a long clock" => { w: "a", clock: [*used, false, 1] },
      "a clock of texts" => { w: "a", clock: ["0", used[1], false] }, "a clock of nothing" => { w: "a", clock: [nil, nil, nil] },
      "a clock that may stand" => { w: "a", clock: [*used, 0] }, "a far clock" => { w: "a", clock: [1e15, used[1], false] },
      "a beat" => { w: "a", beat: 5 }, "a short beat" => { w: "a", beat: [1] }, "a long beat" => { w: "a", beat: [1, 1, 1] },
      "a beat of texts" => { w: "a", beat: ["1", 1] }, "a beat of nothing" => { w: "a", beat: [nil, 1] }, "a beat that stands" => { w: "a", beat: [1, 0] },
      "a beat backwards" => { w: "a", beat: [1, -1] }, "a far beat" => { w: "a", beat: [1e15, 1] }, "a beat too fast" => { w: "a", beat: [1, 1e10] },
      "a beat in a clock" => { w: "a", clock: [*used, false], beat: { "0" => 1 } },
      "no list" => { w: "a", sends: { "1" => 0.5 } }, "not lists" => { w: "a", sends: [1, 0.5] }, "an empty one" => { w: "a", sends: [[]] },
      "no number" => { w: "a", sends: [["1", 0.5]] }, "half a number" => { w: "a", sends: [[1.0, 0.5]] },
      "below 0" => { w: "a", sends: [[-1, 0.5]] }, "past the end" => { w: "a", sends: [[2, 0.5]] }, "far past it" => { w: "a", sends: [[10**32, 0.5]] },
      "a loop's" => { w: "a", sends: [[0, 0.5]] }, "no value" => { w: "a", sends: [[1]] }, "two values" => { w: "a", sends: [[1, 0.5, 0.5]] },
      "over 1" => { w: "a", sends: [[1, 1.5]] }, "under 0" => { w: "a", sends: [[1, -0.1]] }, "a text for a value" => { w: "a", sends: [[1, "1"]] },
      "nothing for a value" => { w: "a", sends: [[1, nil]] }, "one of two" => { w: "a", sends: [[1, 0.5], [1, 2]] },
      "a wrong one with a clock" => { w: "a", clock: [*used, false], sends: [[1, 7]] },
      "a hit of a loop" => { w: "a", sends: [[0], [1, 0.5]], hit: 0 }, "a hit of a send_osc" => { w: "a", sends: [[0], [1, 0.5]], hit: 1 },
      "a hit of nothing" => { w: "a", sends: [[0], [1, 0.5]], hit: 2 }, "a hit below 0" => { w: "a", sends: [[1, 0.5]], hit: -1 },
      "a hit alone" => { w: "a", hit: 1 }, "a hit in words" => { w: "a", sends: [[1, 0.5]], hit: "1" }, "a hit, true" => { w: "a", hit: true }
    }
    wrong.each { |name, news| assert_equal 400, tell(news), name }
    ["", "{", "{\"w\":\"a\"", "{\"w\":\"a\",\"sends\":[[1,1e999]]}", "{\"w\":\"a\",\"sends\":[[1,NaN]]}", "[" * 1000, "\xFF\xFE",
     "{\"w\":\"a\",\"clock\":[1e999,0,false]}"].each { |body| assert_equal 400, tell(nil, body:), body.inspect[0, 40] }
    assert_equal 204, tell({ w: "a", clock: clock(1.0), sends: [[0], [1, 0.5]] })
    assert_equal message("/x", 0.5), hear, "and nothing of all that"
    assert_hushed(0.1)
  end

  # A window that has no name (its page is in a frame of another one: see
  # live.html) sees the picture. It hears of no place, and nothing it says counts.
  def test_a_window_without_a_name_only_looks
    server
    show NOTE
    nameless = window(path: "/events?w=")
    assert_nil event(nameless)["event"], "the picture"
    assert_equal 400, tell({ w: "", clock: clock, sends: [[0]], hit: 0 })
    show STEPS
    assert_nil event(nameless)["event"], "the next picture, and nothing between"
    assert_hushed(0.2)
  end

  def test_only_post_is_answered_there
    server
    %w[GET PUT OPTIONS].each do |word|
      socket = TCPSocket.new("127.0.0.1", @server.port)
      @sockets << socket
      socket.write "#{word} /send HTTP/1.1\r\nHost: 127.0.0.1:#{@server.port}\r\nOrigin: http://example.com\r\n\r\n"
      answer = Timeout.timeout(5) { socket.read }
      assert_match(%r{\AHTTP/1.1 404}, answer, word)
      refute_match(/access-control/i, answer, "no other site may")
    end
  end

  # ---- where to, and what it says ----

  def test_it_says_where_it_sends_and_again_when_the_addresses_change
    server
    to = "127.0.0.1:#{@ear.addr[1]}"
    show "show circle(5)"
    assert_empty @said.string
    show "#{STEPS}; send_osc \"/x\", by(:mouse_x)"
    assert_equal "asobi: sending OSC to #{to} (/step /x). In Sonic Pi:  sync \"/osc*/step\"\n", @said.string
    show "#{STEPS}; send_osc \"/x\", by(:mouse_y)"
    assert_equal 1, @said.string.lines.size, "the same addresses"
    in_language(:ja) { show NOTE }
    assert_equal "asobi: OSC を #{to} へ送ります（/note）。Sonic Pi なら sync \"/osc*/note\"\n", @said.string.lines.last
    show "show circle(5)"
    show NOTE
    assert_equal 3, @said.string.lines.size, "after a while without"
  end

  def test_it_never_sends_to_asobi_itself
    server(osc_port: @ear.addr[1]) # (taken, as another asobi would)
    show STEPS
    show "#{STEPS}; send_osc \"/x\", by(:mouse_x)"
    used_window
    tell({ w: "a", sends: [[1, 0.5]] })
    assert_nil child
    assert_hushed(0.3)
    assert_equal ["asobi: this sketch sends OSC to 127.0.0.1:#{@ear.addr[1]}, but that is where asobi itself listens, so nothing " \
                  "is sent. Pick another number, like:  asobi sketch.rb --osc-to 9000\n"], @said.string.lines
  end

  def test_a_name_is_looked_up_once
    server(osc_to: ["localhost", @ear.addr[1]])
    looked = 0
    sending.define_singleton_method(:look_up) { (looked += 1) && super() }
    window
    show 'send_osc "/x", by(:mouse_x); show circle(5)'
    tell({ w: "a", clock: clock, sends: [[0, 0.5]] })
    assert_equal message("/x", 0.5), hear, "also what came before it was found"
    assert_includes @said.string, "sending OSC to localhost:#{@ear.addr[1]} (/x)"
    show NOTE
    hit("a", 0)
    assert_equal message("/note", 60), hear
    assert_equal 1, looked
  end

  def test_a_name_nobody_has_is_told_and_looked_for_again
    server(osc_to: ["ipad.local", 9000])
    found = Queue.new
    sending.define_singleton_method(:look_up) { found.pop }
    show NOTE
    found << nil
    Timeout.timeout(5) { sleep 0.01 until @said.string.include?("\n") }
    assert_equal "asobi: couldn't find ipad.local, so no OSC is sent. The picture plays on. Is it on the same network? Save the " \
                 "file to look again, or write its number, like:  asobi sketch.rb --osc-to 192.168.1.5:9000\n", @said.string
    used_window
    assert_equal 204, hit("a", 0) # goes nowhere
    show NOTE
    found << Addrinfo.udp("127.0.0.1", @ear.addr[1])
    Timeout.timeout(5) { sleep 0.01 until @said.string.lines.size == 2 }
    hit("a", 0)
    assert_equal message("/note", 60), hear
  end

  def test_what_goes_wrong_is_said_in_japanese_too
    { osc_send_failed: {}, osc_to_missing: { host: "ipad.local", port: 9000 },
      osc_to_itself: { to: "127.0.0.1:4560", other: 9000 } }.each do |key, vars|
      said = in_language(:ja) { Asobi::Say.text(key, **vars) }
      assert_match(/\Aasobi: .*OSC/, said)
      assert_match(/[ぁ-ん]/, said)
      refute_match(/%\{/, said)
    end
  end

  def test_sonic_pi_is_the_place_unless_told
    assert_equal ["127.0.0.1", 4560], Asobi::Live::OSCOut::TO
    assert_equal "127.0.0.1:4560", Asobi::Live::OSCOut.new.to
    %i[run start].each { |name| assert_includes Asobi::Live.method(name).parameters, %i[key osc_to] }
  end

  def test_a_server_that_stopped_sends_nothing_more
    server
    show "#{STEPS}; send_osc \"/x\", by(:mouse_x)"
    used_window
    heard(2)
    @server.stop
    assert_hushed
    assert_equal :ok, sending.hear({ "w" => "a", "clock" => clock, "sends" => [[1, 0.5]] })
    assert_nil child
    assert_hushed(0.2)
  end

  # ---- the page itself ----

  PAGE = <<~RUBY
    send_osc "/level", by(:slider, :level)
    show circle(60).pulse.when_clicked.sending("/note", by(:mouse_x)) +
         star(20).move(right: 150).flash.when_pressed("a").sending("/key") +
         circle(5).repeat(4).in_row.move(down: 100).flash(every: 0.8).one_by_one.sending("/step")
  RUBY

  # The live view's page in headless Chrome (test/web/send-check.mjs), which
  # is clicked, pressed, stopped with P and left. Skipped without node or Chrome.
  def test_the_page_sends_what_happens_in_it
    server
    show PAGE
    open_page do |page|
      assert_equal [0.0], await("/level")[:numbers]
      # 0 as the page's loop starts, 1 a quarter of it later ... (as assert_in_step: one good stretch)
      seconds, milliseconds, = page.("eval", "__told[0].clock")
      seen = []
      in_step = 5.times.any? do
        steps = Array.new(12) { await("/step") }
        late = steps.map { |s| ((s[:at] - milliseconds / 1000.0 + seconds) - s[:numbers].first * 0.2 + 0.4) % 0.8 - 0.4 }.sort[6]
        in_turn = steps.map { _1[:numbers].first }.each_cons(2).count { (_2 - _1) % 4 == 1 }
        seen << [late.round(3), in_turn]
        late.abs < 0.06 && in_turn >= 9
      end
      assert in_step, "how late, and how many of 11 in turn: #{seen}"

      page.("click", 0.5, 0.45)
      assert_in_delta 0.5, await("/note")[:numbers].first, 0.02, "where the finger is, though nothing moved there"
      page.("key", "a")
      assert_equal [], await("/key")[:numbers]
      page.("eval", 'const s = document.querySelector(".asobi-knobs input"); s.value = 0.5; s.oninput()')
      assert_equal [0.5], await("/level")[:numbers]

      page.("key", "p")
      assert_hushed
      page.("key", "p")
      await("/step")
      page.("key", "l")
      rows = 'document.querySelectorAll(".asobi-meter > *")'
      Timeout.timeout(20) { sleep 0.05 until page.("eval", "#{rows}.length") == 5 }
      assert_equal ["OSC → 127.0.0.1:#{@ear.addr[1]}", "/note", "/key", "/step", "/level"], page.("eval", "[...#{rows}].map((r) => r.textContent)")
      assert_empty page.("errors")
      page.("go", "about:blank")
      assert_hushed

      # In a frame of another page, which nobody asked to start the sounds here.
      page.("go", around(@server.url))
      Timeout.timeout(20) { sleep 0.05 until @server.instance_variable_get(:@clients).any? }
      assert_hushed(1)
      assert_equal 1, @server.instance_variable_get(:@clients).size, "it is there, and shows the picture"
      page.("go", "about:blank")

      # The same picture, saved as a page of its own: it plays, and that is all.
      Dir.mktmpdir do |dir|
        file = File.join(dir, "saved.html")
        reel(PAGE.sub("show circle", "circles = circle").sub(/^send_osc.*\n/, "") + "circles.save(#{file.dump}); show circles")
        page.("go", "file://#{file}")
        page.("click", 0.5, 0.45)
        page.("key", "a")
        page.("key", "l")
        Timeout.timeout(20) { sleep 0.05 until page.("eval", "#{rows}.length") == 4 }
        head, *addresses = page.("eval", "[...#{rows}].map((r) => r.textContent)")
        assert_includes ["OSC goes out from the live view: asobi FILE.rb", "OSC はライブ表示(asobi ファイル.rb)から送ります"], head # (Chrome's language)
        assert_equal %w[/note /key /step], addresses
        assert_equal [[], []], [page.("eval", "__told"), page.("errors")]
        assert_hushed(0.3)
      end
    end
  end

  # Another program counts the beats at 200 BPM: from its messages to the
  # page, and from the page's beat to the loops it sends (DESIGN.md section 19).
  def test_a_beat_from_outside_goes_all_the_way_round
    server
    show "bpm on_osc(\"/beat\")\nshow circle(5).repeat(4).in_row.flash(beats: 2).one_by_one.sending(\"/step\")"
    open_page do |page|
      await("/step")
      out = UDPSocket.new.tap { @sockets << _1 }
      start = Time.now.to_f + 0.1
      drummer = Thread.new do
        (0..).each do |k|
          sleep [start + k * 0.3 - Time.now.to_f, 0].max
          out.send(message("/beat", k), 0, "127.0.0.1", @server.osc.port)
        end
      end
      sleep 2
      nil while @ear.wait_readable(0) && @ear.recv(4096) # (read late, they would seem late)
      seen = []
      in_step = 5.times.any? do
        steps = Array.new(12) { await("/step") } # one each half beat
        late = steps.map { |s| ((s[:at] - start) / 0.3 - s[:numbers].first * 0.5 + 1) % 2 - 1 }.sort[6] * 0.3
        in_turn = steps.map { _1[:numbers].first }.each_cons(2).count { (_2 - _1) % 4 == 1 }
        seen << [late.round(3), in_turn]
        late.abs < 0.06 && in_turn >= 9
      end
      assert in_step, "how late, and how many of 11 in turn: #{seen}"
      page.("key", "l")
      row = 'document.querySelector(".asobi-meter > *")?.textContent'
      Timeout.timeout(20) { sleep 0.05 until page.("eval", row).to_s.match?(/\A[●○] (19\d|20\d) BPM ← \/beat\z/) }
      assert_empty page.("errors")
    ensure
      drummer&.kill&.join
    end
  end

  # Runs send-check.mjs, which opens the live view; yields what asks it to do
  # something and gives its answer.
  def open_page
    path = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR)
    node = path.map { File.join(_1, "node") }.find { File.executable?(_1) }
    skip "node is not installed" unless node
    tool = IO.popen([node, File.expand_path("web/send-check.mjs", __dir__), @server.url], "r+", encoding: "UTF-8")
    answer = -> { Timeout.timeout(120) { tool.gets } }
    unless answer.call
      tool.close
      skip "Chrome or this node cannot run the page" if $?.exitstatus == 2
      flunk "the page did not open"
    end
    yield ->(*what) { tool.puts(JSON.generate(what)) || JSON.parse(answer.call) }
  ensure
    tool&.close unless tool&.closed?
  end

  # A page of another address with +url+ in a frame.
  def around(url)
    other = TCPServer.new("127.0.0.1", 0)
    @sockets << other
    Thread.new do
      loop do
        socket = other.accept
        nil until socket.gets.to_s.strip.empty?
        socket.write "HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nConnection: close\r\n\r\n<iframe src=\"#{url}\" width=700 height=500></iframe>"
        socket.close
      end
    rescue IOError, SystemCallError
      nil # the test is over
    end
    "http://127.0.0.1:#{other.addr[1]}/"
  end

  # The next message to +address+; those to others are left out.
  def await(address)
    Timeout.timeout(20) do
      loop do
        bytes = @ear.recv(4096)
        at = Time.now.to_f
        next unless bytes.start_with?("#{address}\0")

        return { at:, numbers: numbers_in(bytes) }
      end
    end
  end

  # All the numbers of a message (OSC.read keeps the first).
  def numbers_in(bytes)
    padded = ->(from) { from + (bytes.index("\0", from) - from) / 4 * 4 + 4 }
    types = padded.(0)
    at = padded.(types) - 4
    bytes[types + 1..].b[/\A[if]*/].chars.map { |type| bytes.byteslice(at += 4, 4).unpack1(type == "i" ? "l>" : "g") }
  end
end
