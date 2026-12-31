# frozen_string_literal: true

require_relative "test_helper"
require_relative "osc_packets"
require "asobi/live"
require "tmpdir"
require "json"
require "socket"
require "stringio"
require "timeout"
require "digest"
require "open3"
require "rbconfig"
require_relative "photo_files"

class LiveTest < Minitest::Test
  include OscPackets
  include PhotoFiles

  # The live view's tests read the SVG of the frames it sends: every reel
  # here is an SVG reel, whatever the default renderer.
  def setup
    super
    @renderer = Asobi::Reel.default_renderer
    Asobi::Reel.default_renderer = :svg
    ENV["ASOBI_LIVE"] = "0"
    ENV["ASOBI_BROWSER"] = "0"
    @dir = Dir.mktmpdir
    @path = File.join(@dir, "live_sketch.rb")
    @server = nil
    @runner = nil
  end

  def teardown
    @server&.stop
    @runner&.join(3)
    @sockets&.each { _1.close unless _1.closed? }
    FileUtils.remove_entry(@dir)
    Asobi::Reel.default_renderer = @renderer
  end

  def write(source)
    File.write(@path, source, encoding: "UTF-8")
    # make sure the change is visible even on file systems with coarse mtimes
    t = Time.now + (@bump = (@bump || 0) + 1)
    File.utime(t, t, @path)
  end

  # Live.run in a thread, on a free port; answers the server.
  def start_run(**options)
    ready = Queue.new
    @runner = Thread.new do
      Asobi::Live.run(@path, port: 0, open: false, out: StringIO.new, **options) { |server| ready << server }
    end
    @runner.report_on_exception = false
    @server = Timeout.timeout(5) { ready.pop }
  end

  def write_file(rel, source)
    full = File.join(@dir, rel)
    again = File.exist?(full)
    FileUtils.mkdir_p(File.dirname(full))
    File.write(full, source, encoding: "UTF-8")
    t = Time.now + (@bump = (@bump || 0) + 1)
    File.utime(t, t, full) if again # (as in write; a new one from the future would look saved after it was read)
    full
  end

  def get(path)
    socket = TCPSocket.new("127.0.0.1", @server.port)
    socket.write "GET #{path} HTTP/1.1\r\nHost: 127.0.0.1:#{@server.port}\r\nConnection: close\r\n\r\n"
    Timeout.timeout(5) { socket.read }
  ensure
    socket&.close
  end

  # A raw socket on /events; answers an object with next_event.
  def events
    socket = TCPSocket.new("127.0.0.1", @server.port)
    socket.write "GET /events HTTP/1.1\r\nHost: 127.0.0.1:#{@server.port}\r\nAccept: text/event-stream\r\n\r\n"
    Timeout.timeout(5) { assert_match(%r{\AHTTP/1.1 200}, socket.gets) }
    Timeout.timeout(5) { loop { break if socket.gets.strip.empty? } } # headers
    stream = Object.new
    stream.define_singleton_method(:next_event) do |seconds = 3|
      Timeout.timeout(seconds) do
        loop do
          line = socket.gets
          raise EOFError, "stream closed" if line.nil?

          return JSON.parse(line.delete_prefix("data: ")) if line.start_with?("data: ")
        end
      end
    end
    stream.define_singleton_method(:close) { socket.close }
    @streams = (@streams || []) << stream
    stream
  end

  def test_page_has_the_player_and_no_placeholder
    write "show circle\n"
    start_run
    response = get("/")
    assert_match(%r{\AHTTP/1.1 200}, response)
    assert_includes response, "text/html"
    assert_includes response, "AsobiPlayer"
    assert_includes response, "EventSource"
    refute_includes response, "ASOBI_PLAYER_JS"
  end

  def test_other_paths_are_404
    write "show circle\n"
    start_run
    assert_match(%r{\AHTTP/1.1 404}, get("/nothing"))
    assert_match(%r{\AHTTP/1.1 404}, get("/events.json"))
  end

  def test_first_event_is_the_current_reel
    write "show circle(radius: 7)\n"
    start_run
    first = events.next_event
    assert_equal ['<circle r="7"/>'], first["frames"]
    assert_nil first["error"]
  end

  def test_save_during_the_first_render_is_seen_by_the_watcher
    write <<~'RUBY'
      File.write(__FILE__, "show circle(radius: 9)\n")
      show circle(radius: 7)
    RUBY
    start_run
    stream = events
    frames = stream.next_event["frames"]
    frames = stream.next_event["frames"] if frames == ['<circle r="7"/>']
    assert_equal ['<circle r="9"/>'], frames
  end

  def test_saving_the_file_pushes_a_new_reel_to_every_tab
    write "show circle(radius: 7)\n"
    start_run
    one = events
    two = events
    assert_equal 1, one.next_event["fps"]
    two.next_event
    write "show circle(radius: 9)\n"
    assert_equal ['<circle r="9"/>'], one.next_event["frames"]
    assert_equal ['<circle r="9"/>'], two.next_event["frames"]
  end

  def test_a_broken_sketch_is_an_error_event_and_fixing_it_recovers
    write "show circle(radius: 7)\n"
    start_run
    stream = events
    stream.next_event
    write "show circl(radius: 7)\n"
    broken = stream.next_event
    assert_match(/live_sketch\.rb:1 /, broken["error"])
    write "show circle(radius: 8)\n"
    fixed = stream.next_event
    assert_nil fixed["error"]
    assert_equal ['<circle r="8"/>'], fixed["frames"]
  end

  def test_a_new_tab_during_an_error_still_gets_the_last_good_picture_first
    write "show circle(radius: 7)\n"
    start_run
    first = events
    first.next_event
    write "show circl\n"
    first.next_event
    late = events
    assert_equal ['<circle r="7"/>'], late.next_event["frames"]
    assert late.next_event["error"]
  end

  def test_a_non_utf8_save_shows_an_error_and_the_next_save_recovers
    write "show circle(radius: 7)\n"
    start_run
    stream = events
    stream.next_event

    File.binwrite(@path, "# あそび\nshow circle(radius: 8)\n".encode("Windows-31J"))
    broken = stream.next_event
    assert_includes broken["error"], "UTF-8"
    assert_includes broken["code"], "show circle(radius: 8)"

    write "# あそび\nshow circle(radius: 8)\n"
    assert_equal ['<circle r="8"/>'], stream.next_event["frames"]
  end

  def test_a_file_missing_for_a_moment_is_tolerated
    write "show circle(radius: 7)\n"
    start_run
    stream = events
    stream.next_event
    File.delete(@path)
    sleep 0.5
    write "show circle(radius: 5)\n"
    assert_equal ['<circle r="5"/>'], stream.next_event["frames"]
  end

  # Many editors empty the file, then write it. Seen in between, it is half
  # saved, not a sketch without show: nothing is said until it is whole.
  def test_a_half_saved_file_is_waited_for
    write "show circle(radius: 7)\n"
    start_run
    stream = events
    stream.next_event
    File.open(@path, "w") do |file| # empty from here ...
      sleep 0.5
      file.write "show circle(radius: 5)\n" # ... to here
    end
    assert_equal ['<circle r="5"/>'], stream.next_event["frames"]
  end

  def test_a_file_really_left_empty_still_says_what_is_missing
    write "show circle(radius: 7)\n"
    start_run
    stream = events
    stream.next_event
    write ""
    assert_includes stream.next_event["error"], "never calls show"
    write "show circle(radius: 5)\n"
    assert_equal ['<circle r="5"/>'], stream.next_event["frames"]
  end

  # The same for a required file; one that has always been empty holds
  # nothing up.
  def test_a_half_saved_file_is_told_from_an_empty_one
    parts = [@path, File.join(@dir, "part.rb"), File.join(@dir, "empty.rb")]
    parts.first(2).each { File.write(_1, "1\n") }
    File.write(parts[2], "")
    seen = Asobi::Live.stamps(parts)
    took = lambda do
      from = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      Asobi::Live.settled(parts, seen, Asobi::Live.stamps(parts))
      Process.clock_gettime(Process::CLOCK_MONOTONIC) - from
    end
    File.write(parts[0], "12\n")
    assert_operator took.call, :<, 0.8
    File.write(parts[1], "")
    assert_operator took.call, :>=, 1.0
    File.delete(parts[1])
    assert_operator took.call, :>=, 1.0
  end

  def test_run_returns_when_the_server_stops
    write "show circle\n"
    start_run
    @server.stop
    assert @runner.join(3), "run should end after stop"
  end

  def test_run_says_one_friendly_line
    write "show circle\n"
    out = StringIO.new
    ready = Queue.new
    @runner = Thread.new { Asobi::Live.run(@path, port: 0, open: false, out:) { |s| ready << s } }
    @server = Timeout.timeout(5) { ready.pop }
    assert_equal 1, out.string.lines.size
    assert_includes out.string, @server.url
    assert_includes out.string, "Ctrl-C"
  end

  def test_start_gives_a_server_you_can_push_to
    server = Asobi::Live.start(port: 0, open: false)
    @server = server
    server.push(Asobi::Reel.of(Asobi.circle(radius: 2)))
    assert_equal ['<circle r="2"/>'], events.next_event["frames"]
    server.push(Asobi::Reel.of(Asobi.circle(radius: 3)))
    assert_equal ['<circle r="3"/>'], @streams.last.next_event["frames"]
    assert_match(%r{\Ahttp://127\.0\.0\.1:\d+/\z}, server.url)
  end

  def test_busy_port_moves_on_to_the_next
    holder = TCPServer.new("127.0.0.1", 0)
    busy = holder.addr[1]
    @server = Asobi::Live::Server.new(port: busy)
    refute_equal busy, @server.port
    assert_operator @server.port, :>, busy
  ensure
    holder&.close
  end

  # A port is taken when something answers there, asked of the socket
  # itself (DESIGN.md section 17, "空いているポートの見分け"): on macOS
  # 27.3, Socket.tcp(connect_timeout:) took a refused connect for an answer.
  def test_a_port_nothing_listens_on_is_free_and_a_listened_one_is_taken
    @server = Asobi::Live::Server.new(port: 0)
    holder = TCPServer.new("127.0.0.1", 0)
    spare = TCPServer.new("127.0.0.1", 0)
    free = spare.addr[1]
    spare.close
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    refute @server.send(:taken?, free), "nothing listens on #{free}"
    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 0.3, "a refusal is an answer at once"
    assert @server.send(:taken?, holder.addr[1]), "a TCPServer listens there"
    assert @server.send(:taken?, @server.port), "the live view itself"
  ensure
    holder&.close
  end

  # ---- a motion arrives in two pushes: a quick preview, then the whole reel ----

  def test_a_motion_is_pushed_as_a_preview_then_the_whole_reel
    write "show circle(radius: 7)\n"
    start_run
    stream = events
    stream.next_event
    write "show circle(radius: 3).move(right: 10).spin(every: 2)\n"
    preview = stream.next_event
    assert_equal true, preview["pending"]
    assert_equal 1, preview["frames"].size
    whole = stream.next_event
    refute whole.key?("pending")
    assert_equal 60, whole["frames"].size
    assert_equal preview["frames"].first, whole["frames"].first
  end

  def test_the_first_reel_of_a_moving_sketch_is_a_preview_too
    write "show circle.pulse(every: 1)\n"
    start_run
    stream = events
    first = stream.next_event
    first = stream.next_event if first["pending"] # a fast whole reel may already be there
    assert_equal 30, first["frames"].size
    assert_nil first["pending"]
  end

  def test_the_sketch_is_evaluated_once_per_save
    marks = File.join(@dir, "marks.txt")
    write "show circle(radius: 7)\n"
    start_run
    stream = events
    stream.next_event
    write %(File.write(#{marks.dump}, "x", mode: "a")\nshow circle.spin(every: 1)\n)
    assert stream.next_event["pending"]
    assert_equal 30, stream.next_event["frames"].size
    assert_equal "x", File.read(marks)
  end

  # Building the whole reel of the first save is slow. A second save during
  # that build stops it: the screen goes straight to the newest file and the
  # stale whole reel never arrives.
  def test_a_newer_save_wins_over_a_whole_reel_still_being_made
    write "show circle(radius: 7)\n"
    start_run
    stream = events
    stream.next_event
    slow = <<~RUBY
      show circle(radius: 4).animate(4) { |c, t| sleep 0.01 if t > 0; c.move(right: t * 10) }
    RUBY
    write slow # 8 moments for the preview, 120 frames (over 1 s) for the whole reel
    preview = stream.next_event(5)
    assert_equal true, preview["pending"]
    write "show circle(radius: 9)\n"
    newest = stream.next_event(5)
    assert_equal ['<circle r="9"/>'], newest["frames"]
    assert_raises(Timeout::Error) { stream.next_event(2) } # nothing stale comes after
  end

  def test_an_error_while_a_whole_reel_is_being_made_is_shown_at_once
    write "show circle(radius: 7)\n"
    start_run
    stream = events
    stream.next_event
    write "show circle(radius: 4).animate(4) { |c, t| sleep 0.03 if t > 0; c }\n"
    assert stream.next_event(5)["pending"]
    write "show circl\n"
    broken = stream.next_event(5)
    assert_match(/live_sketch\.rb:1 /, broken["error"])
    late = events # a new tab: the last good picture (the preview), then the error
    assert late.next_event["pending"]
    assert late.next_event["error"]
  end

  # The helper keeps nothing once it has pushed: what its thread answers
  # lasts as long as the helper does (until the next save), and the whole
  # Ruby reel of a big motion is a great many small objects that every
  # garbage collection of the next build would go through. The server
  # keeps the JSON.
  def test_the_whole_reel_helper_keeps_nothing_once_it_has_pushed
    server = Asobi::Live.start(port: 0, open: false)
    @server = server
    stream = events
    first = Asobi::Sketch.run("show circle(radius: 3).move(right: 10).spin(every: 1)\n", preview: true)
    assert first["pending"]
    helper = Asobi::Live.finish_later(server, code: first["code"])
    assert_nil Timeout.timeout(10) { helper.instance_variable_get(:@thread).value }
    assert_equal 30, stream.next_event(5)["frames"].size
  ensure
    Asobi::Sketch.forget
  end

  # A room that is needed first has every frame made in one slice (what goes
  # one by one). A newer save stops that at the next frame.
  FRAMES = Queue.new # one for each frame the block is asked for
  GATE = Queue.new # the block takes one before it answers

  def test_a_newer_save_stops_the_frames_of_one_long_slice
    server = Asobi::Live.start(port: 0, open: false)
    @server = server
    120.times { GATE << true } # (the preview's)
    first = Asobi::Sketch.run(<<~RUBY, preview: true)
      show circle(3).repeat(2).in_row.animate(2) { |c, t|
        LiveTest::GATE.pop
        LiveTest::FRAMES << t
        c.scale(1 + t)
      }.one_by_one, renderer: :canvas
    RUBY
    assert first["pending"], first["error"]
    GATE.clear
    FRAMES.clear
    helper = Asobi::Live.finish_later(server, code: first["code"])
    3.times { GATE << true }
    3.times { FRAMES.pop }
    stopping = Thread.new { helper.stop } # while the block waits at the gate for its fourth
    Thread.pass until helper.send(:cancelled?)
    200.times { GATE << true } # enough for all of them
    stopping.join
    assert_operator FRAMES.size, :<=, 1, "no frame after the one that was being made"
    refute Asobi::Sketch.waiting?
  ensure
    GATE.clear
    FRAMES.clear
    Asobi::Sketch.forget
  end

  def test_irb_show_pushes_a_preview_then_the_whole_reel
    server = Asobi::Live.start(port: 0, open: false)
    @server = server
    stream = events
    # What show does in irb, with this test's server in place of a new one.
    Asobi::Sketch.instance_variable_set(:@server, server)
    begin
      Asobi::Sketch.instance_variable_set(:@shown, Asobi::Sketch::Shown.new(Asobi.circle(radius: 2).spin))
      Asobi::Sketch.send(:push_to_server)
    ensure
      Asobi::Sketch.instance_variable_set(:@server, nil)
      Asobi::Sketch.forget
    end
    assert stream.next_event["pending"]
    assert_equal 120, stream.next_event["frames"].size
  end

  # --- other host names (DNS rebinding) ----------------------------------------

  # A raw request with this Host header (nil: none); answers the whole reply.
  def get_as(host, path = "/")
    socket = TCPSocket.new("127.0.0.1", @server.port)
    header = host ? "Host: #{host}\r\n" : ""
    socket.write "GET #{path} HTTP/1.1\r\n#{header}Connection: close\r\n\r\n"
    Timeout.timeout(5) { socket.read }
  ensure
    socket&.close
  end

  def test_another_host_name_is_forbidden
    write "show circle\n"
    start_run
    ["/", "/events", "/song/0123456789ab", "/image/0123456789ab"].each do |path|
      reply = get_as("evil.example:#{@server.port}", path)
      assert_match(%r{\AHTTP/1.1 403 Forbidden}, reply, path)
      assert_equal "forbidden\n", reply.split("\r\n\r\n", 2).last
    end
  end

  def test_our_own_host_names_are_answered
    write "show circle\n"
    start_run
    port = @server.port
    ["localhost:#{port}", "LOCALHOST:#{port}", "127.0.0.1", "[::1]:#{port}"].each do |host|
      assert_match(%r{\AHTTP/1.1 200}, get_as(host), host.inspect)
    end
  end

  def test_no_host_header_is_forbidden
    write "show circle\n"
    start_run
    assert_match(%r{\AHTTP/1.1 403}, get_as(nil))
  end

  # The address is longer than the request line we read, so the Host line
  # behind it is never reached: it must be refused, not served.
  def test_a_very_long_address_is_forbidden_whatever_the_host
    write "show circle\n"
    start_run
    ["evil.example:#{@server.port}", "127.0.0.1:#{@server.port}"].each do |host|
      socket = TCPSocket.new("127.0.0.1", @server.port)
      socket.write "GET /events?#{"a" * 400_000} HTTP/1.1\r\nHost: #{host}\r\nConnection: close\r\n\r\n"
      reply = Timeout.timeout(5) { socket.read }
      assert_match(%r{\AHTTP/1.1 403}, reply, host)
      refute_includes reply, "200 OK"
    rescue Errno::EPIPE, Errno::ECONNRESET
      nil # closed on us while we were still writing: nothing was served
    ensure
      socket&.close
    end
  end

  # A line longer than we read does not become two: what follows in it is no
  # Host line. One as long as the cookies of others on this computer is fine.
  def test_the_rest_of_a_long_line_is_no_line_of_its_own
    write "show circle\n"
    start_run
    host = "Host: 127.0.0.1:#{@server.port}"
    ask = lambda do |*lines|
      socket = TCPSocket.new("127.0.0.1", @server.port)
      socket.write "GET / HTTP/1.1\r\n#{lines.join("\r\n")}\r\n\r\n"
      Timeout.timeout(5) { socket.read(12) }
    ensure
      socket&.close
    end
    [8192, 65_536].each { |size| assert_equal "HTTP/1.1 403", ask.("Cookie: ".ljust(size, "a") + host), size }
    assert_equal "HTTP/1.1 200", ask.("Cookie: ".ljust(40_000, "a"), host)
    assert_equal "HTTP/1.1 403", ask.(host, "Cookie: ".ljust(70_000, "a")), "nobody has that many"
  end

  # Half a request holds a thread and a socket: not for longer than this.
  def test_half_a_request_is_not_waited_for_forever
    @server = Asobi::Live::Server.new(port: 0)
    ["", "GET / HTT", "GET / HTTP/1.1\r\nHost: 127"].each do |half|
      there, here = UNIXSocket.pair
      waits = []
      here.define_singleton_method(:timeout=) { |seconds| waits << seconds and super(seconds && 0.02) }
      there.write half
      Timeout.timeout(5) { assert_raises(IO::TimeoutError, half) { @server.send(:read_request, here) } }
      assert_equal [5], waits
    ensure
      [there, here].each(&:close)
    end
  end

  # When a caller cannot be let in (too many files are open), the next one can.
  def test_the_server_goes_on_after_a_caller_it_could_not_take
    @server = Asobi::Live::Server.new(port: 0)
    errors = [Errno::EMFILE, Errno::ECONNABORTED, Errno::ENFILE]
    @server.instance_variable_get(:@listener).define_singleton_method(:accept) { (e = errors.shift) ? raise(e) : super() }
    2.times { assert_match(%r{\AHTTP/1.1 200}, get("/")) } # (the first was waited for already)
    assert_empty errors
  end

  def test_two_host_lines_are_forbidden_in_either_order
    write "show circle\n"
    start_run
    local = "127.0.0.1:#{@server.port}"
    [["evil.example", local], [local, "evil.example"]].each do |first, second|
      socket = TCPSocket.new("127.0.0.1", @server.port)
      socket.write "GET /events HTTP/1.1\r\nHost: #{first}\r\nHost: #{second}\r\nConnection: close\r\n\r\n"
      assert_match(%r{\AHTTP/1.1 403}, Timeout.timeout(5) { socket.read }, [first, second].inspect)
    ensure
      socket&.close
    end
  end

  def test_a_look_alike_host_name_is_forbidden
    write "show circle\n"
    start_run
    ["127.0.0.1.evil.example", "localhost.evil.example:#{@server.port}"].each do |host|
      assert_match(%r{\AHTTP/1.1 403}, get_as(host), host)
    end
  end

  # --- the song (play "song.mp3") ----------------------------------------------

  SONG = ((0..255).map(&:chr).join * 40).b # 10240 bytes that stand for a song

  # A raw request with extra header lines; answers [status line, headers, body].
  def request(path, *headers)
    socket = TCPSocket.new("127.0.0.1", @server.port)
    socket.write "GET #{path} HTTP/1.1\r\nHost: 127.0.0.1:#{@server.port}\r\n#{headers.map { "#{_1}\r\n" }.join}Connection: close\r\n\r\n"
    raw = Timeout.timeout(5) { socket.read }.b
    head, body = raw.split("\r\n\r\n", 2)
    status, *lines = head.split("\r\n")
    [status, lines.to_h { _1.split(": ", 2) }, body]
  ensure
    socket&.close
  end

  def start_with_song(name = "song.mp3", volume: nil)
    File.binwrite(File.join(@dir, name), SONG)
    write "play #{name.dump}#{", volume: #{volume}" if volume}\nshow circle\n"
    start_run
    events.next_event["song"]
  end

  def test_the_pushed_reel_names_the_song_by_url_not_by_bytes
    song = start_with_song(volume: 0.5)
    id = Digest::SHA256.hexdigest(SONG)[0, 12]
    assert_equal({ "id" => id, "src" => "/song/#{id}", "volume" => 0.5 }, song)
  end

  def test_the_song_is_served_whole_with_its_type
    song = start_with_song
    status, headers, body = request(song["src"])
    assert_equal "HTTP/1.1 200 OK", status
    assert_equal "audio/mpeg", headers["Content-Type"]
    assert_equal SONG.bytesize.to_s, headers["Content-Length"]
    assert_equal "bytes", headers["Accept-Ranges"]
    assert_equal "same-origin", headers["Cross-Origin-Resource-Policy"], "not for a page of another site"
    refute headers.key?("Content-Range")
    assert_equal SONG, body
  end

  def test_a_range_is_answered_with_206_and_just_those_bytes
    song = start_with_song("loop.wav")
    size = SONG.bytesize
    {
      "bytes=0-99" => [0, 99],
      "bytes=100-199" => [100, 199],
      "bytes=10000-" => [10_000, size - 1],
      "bytes=-300" => [size - 300, size - 1],
      "bytes=-99999" => [0, size - 1],
      "bytes=10000-99999" => [10_000, size - 1],
      "bytes=0-0" => [0, 0],
      "bytes=0-" => [0, size - 1]
    }.each do |range, (from, to)|
      status, headers, body = request(song["src"], "Range: #{range}")
      assert_equal "HTTP/1.1 206 Partial Content", status, range
      assert_equal "audio/wav", headers["Content-Type"]
      assert_equal "bytes #{from}-#{to}/#{size}", headers["Content-Range"], range
      assert_equal (to - from + 1).to_s, headers["Content-Length"], range
      assert_equal "bytes", headers["Accept-Ranges"]
      assert_equal "same-origin", headers["Cross-Origin-Resource-Policy"], range
      assert_equal SONG.byteslice(from..to), body, range
    end
  end

  def test_a_range_outside_the_song_is_416
    song = start_with_song
    ["bytes=#{SONG.bytesize}-", "bytes=99999-100000", "bytes=-0"].each do |range|
      status, headers, body = request(song["src"], "range: #{range}")
      assert_equal "HTTP/1.1 416 Range Not Satisfiable", status, range
      assert_equal "bytes */#{SONG.bytesize}", headers["Content-Range"]
      assert_equal "same-origin", headers["Cross-Origin-Resource-Policy"], range
      assert_equal "", body.to_s
    end
  end

  def test_a_range_this_server_does_not_follow_gets_the_whole_song
    song = start_with_song
    ["bytes=0-1,5-6", "items=0-1", "bytes=9-3", "bytes=-"].each do |range|
      status, _, body = request(song["src"], "Range: #{range}")
      assert_equal "HTTP/1.1 200 OK", status, range
      assert_equal SONG, body
    end
  end

  def test_only_songs_a_sketch_named_are_served
    start_with_song
    other = File.join(@dir, "secret.mp3")
    File.binwrite(other, "not for the browser")
    assert_match(%r{\AHTTP/1.1 404}, get("/song/#{Digest::SHA256.file(other).hexdigest[0, 12]}"))
    assert_match(%r{\AHTTP/1.1 404}, get("/song/000000000000"))
    assert_match(%r{\AHTTP/1.1 404}, get("/song/../live_sketch.rb"))
    assert_match(%r{\AHTTP/1.1 404}, get("/song/#{@path}"))
    assert_match(%r{\AHTTP/1.1 404}, get("/song/"))
  end

  def test_a_new_song_after_a_save_is_served_and_taking_out_play_stops_it
    song = start_with_song
    stream = events
    stream.next_event
    File.binwrite(File.join(@dir, "two.ogg"), "another song")
    write "play \"two.ogg\"\nshow circle(radius: 2)\n"
    two = stream.next_event["song"]
    refute_equal song["id"], two["id"]
    status, headers, body = request(two["src"])
    assert_equal ["HTTP/1.1 200 OK", "audio/ogg", "another song"], [status, headers["Content-Type"], body]
    write "show circle(radius: 3)\n"
    refute stream.next_event.key?("song")
  end

  def test_a_mistake_in_play_keeps_the_music_going
    start_with_song
    stream = events
    stream.next_event
    write "play \"missing.mp3\"\nshow circle\n"
    broken = stream.next_event
    assert_match(/live_sketch\.rb:1 /, broken["error"])
    refute broken.key?("song"), "an error says nothing about the song: the player keeps it"
  end

  # --- photos and logos (image "cat.jpg") --------------------------------------

  # What a camera writes down about you.
  RECORD = "35.6586N 139.7454E taken by Mei"

  # Writes the picture file +name+ next to the sketch; answers the id asobi
  # gives it.
  def picture_file(name, bytes)
    File.binwrite(File.join(@dir, name), bytes)
    Digest::SHA256.hexdigest(bytes)[0, 12]
  end

  def with_record(jpg) = jpg.sub("\xFF\xDB".b) { jpg_segment(0xFE, RECORD) + _1 }

  def test_photos_are_served_as_copies_with_their_type
    photo = with_record(jpg(QUARTERS, turn: 6))
    logo = svg_file("<!-- #{RECORD} --><script>alert(1)</script><rect width=\"9\" height=\"9\"/>")
    ids = { "cat.jpg" => photo, "clear.png" => png([[RED, CLEAR]]), "logo.svg" => logo }.map { |name, bytes| picture_file(name, bytes) }
    write "show image(\"cat.jpg\") + image(\"clear.png\") + image(\"logo.svg\")\n"
    start_run
    refute events.next_event["error"]
    %w[image/jpeg image/png image/svg+xml].zip(ids).each do |type, id|
      status, headers, body = request("/image/#{id}")
      assert_equal "HTTP/1.1 200 OK", status
      assert_equal type, headers["Content-Type"]
      assert_equal body.bytesize.to_s, headers["Content-Length"]
      # An SVG opened by itself is a page: nothing in it may run or ask for anything.
      assert_equal "nosniff", headers["X-Content-Type-Options"]
      assert_equal "default-src 'none'; style-src 'unsafe-inline'; sandbox", headers["Content-Security-Policy"]
      assert_equal "same-origin", headers["Cross-Origin-Resource-Policy"], "not for a page of another site"
      # The same address is always the same picture.
      assert_equal "private, max-age=3600", headers["Cache-Control"]
      assert_equal Asobi::ImageFile.find(id).data, body
      [RECORD, "Exif", "script", @dir].each { refute_includes body, _1.b, "#{type}: #{_1}" }
    end
    assert_includes photo, "Exif".b, "it was there"
    assert_equal "no-store", request("/")[1]["Cache-Control"], "the page itself is asked for every time"
  end

  # A page of another site asks for an address without seeing the answer, but
  # its browser says whether it may: always the same, whatever is there.
  def test_no_answer_tells_another_site_what_is_here
    photo = picture_file("cat.png", png([[RED]]))
    write "show image(\"cat.png\")\n"
    start_run
    refute events.next_event["error"]
    { "/" => 200, "/stage" => 200, "/words" => 200, "/web/flat.js" => 200, "/image/#{photo}" => 200, "/image/#{"0" * 12}" => 404,
      "/song/#{"0" * 12}" => 404, "/web/none.js" => 404, "/none" => 404 }.each do |path, code|
      status, headers, = request(path)
      assert_equal [code, "same-origin"], [status[/ (\d+)/, 1].to_i, headers["Cross-Origin-Resource-Policy"]], path
      # Newer browsers also say who asks: such a page may open ours, and that is all.
      %w[cross-site same-site].each do |asker|
        assert_equal path.match?(%r{\A/(stage)?\z}) ? 200 : 403, request(path, "Sec-Fetch-Site: #{asker}").first[/ (\d+)/, 1].to_i, "#{path} #{asker}"
      end
      %w[same-origin none].each { |asker| assert_equal status, request(path, "sec-fetch-site: #{asker}").first, "#{path} #{asker}" }
    end
    refused = get_as("example.com")
    assert_match(%r{\AHTTP/1.1 403.*^Cross-Origin-Resource-Policy: same-origin\r$}m, refused)
    socket = TCPSocket.new("127.0.0.1", @server.port)
    socket.write "GET /events HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n"
    assert_includes Timeout.timeout(5) { Array.new(3) { socket.gets } }, "Cross-Origin-Resource-Policy: same-origin\r\n"
  ensure
    socket&.close
  end

  def test_only_photos_a_sketch_named_are_served
    song = picture_file("song.mp3", SONG)
    photo = picture_file("cat.png", png([[RED]]))
    secret = picture_file("secret.png", png([[[1, 2, 3]]])) # a colour no other test shows: asobi remembers those it showed
    write "play \"song.mp3\"\nshow image(\"cat.png\")\n"
    start_run
    events.next_event
    assert_match(%r{\AHTTP/1.1 200}, get("/image/#{photo}"))
    not_there = [secret, "0" * 12, song, photo.upcase, photo[0, 11], "#{photo}0", "#{photo}.png", "#{photo}/", "../cat.png", "cat.png", "", File.join(@dir, "cat.png")]
    not_there.each { |address| assert_match(%r{\AHTTP/1.1 404}, get("/image/#{address}"), address) }
    assert_match(%r{\AHTTP/1.1 404}, get("/song/#{photo}"))
  end

  def test_the_photos_of_the_last_good_picture_stay_after_a_mistake
    cat = picture_file("cat.png", png([[RED]]))
    dog = picture_file("dog.png", png([[BLUE]]))
    write "show image(\"cat.png\")\n"
    start_run
    stream = events
    stream.next_event
    write "show image(\"dgo.png\")\n"
    assert_includes stream.next_event["error"], "dgo.png"
    assert_match(%r{\AHTTP/1.1 200}, get("/image/#{cat}"))
    write "show image(\"dog.png\")\n"
    refute stream.next_event["error"]
    assert_match(%r{\AHTTP/1.1 200}, get("/image/#{dog}"))
  end

  # In headless Chrome (test/web/photos-pixels.mjs): the photo of a Canvas reel
  # in the live view, its side view and its stage window, turned the right way
  # up; nothing for a page of another address; and a saved page with the
  # network cut.
  def test_photos_show_in_our_own_windows_and_nowhere_else
    node = node_with_chrome
    Asobi::Reel.default_renderer = :canvas
    photo = picture_file("cat.jpg", jpg(QUARTERS, each: 4, turn: 6))
    song = picture_file("beat.wav", "RIFF#{[836].pack("V")}WAVEfmt #{[16, 1, 1, 8000, 8000, 1, 8].pack("VvvVVvv")}data#{[800].pack("V")}#{"\x80" * 800}")
    write "play \"beat.wav\"\nshow image(\"cat.jpg\", 60), on: \"#102030\", paper: [100, 100]\n"
    start_run
    saved = File.join(@dir, "saved.html")
    Asobi.image(File.join(@dir, "cat.jpg"), 60).save(saved, on: "#102030", paper: [100, 100])
    refute_includes File.binread(saved), "cat.jpg"
    out, err, status = capture3_utf8(node, File.expand_path("web/photos-pixels.mjs", __dir__), @server.url, photo, song, saved)
    skip "node cannot run the tool: #{err.lines.first}" if status.exitstatus == 2
    assert status.success?, err

    r = JSON.parse(out)
    turned = [BLUE, RED, WHITE, GREEN] # QUARTERS, a quarter turn to the right
    %w[flat side stage saved].each do |window|
      assert r[window], "#{window}: the photo shows"
      r[window].zip(turned) { |seen, color| seen.zip(color) { |a, b| assert_in_delta b, a, 6, "#{window}: #{r[window]}" } }
    end
    assert_empty r["asked"], "a saved page asks the network for nothing"
    assert_equal({ "photo" => "shown", "song" => "shown", "object" => "shown" }, r["own"])
    assert_equal({ "photo" => "refused", "song" => "refused", "object" => "refused" }, r["other"], "a page of another address")
  end

  def test_byte_range_reads_the_header
    assert_nil Asobi::Live.byte_range(nil, 10)
    assert_equal [2, 5], Asobi::Live.byte_range("bytes=2-5", 10)
    assert_equal [2, 9], Asobi::Live.byte_range(" bytes=2- ", 10)
    assert_equal [7, 9], Asobi::Live.byte_range("bytes=-3", 10)
    assert_equal [:unsatisfiable, nil], Asobi::Live.byte_range("bytes=0-", 0)
    assert_equal [:unsatisfiable, nil], Asobi::Live.byte_range("bytes=-5", 0)
    assert_equal [:unsatisfiable, nil], Asobi::Live.byte_range("bytes=10-12", 10)
  end

  # A tab its browser has put to sleep takes nothing in. The pictures saved
  # meanwhile are not all kept for it: it is let go, and asks for the newest.
  def test_a_tab_that_sleeps_does_not_pile_up_pictures
    @server = Asobi::Live::Server.new(port: 0)
    asleep = TCPSocket.new("127.0.0.1", @server.port)
    asleep.write "GET /events HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n"
    awake = events
    waiting = -> { @server.instance_variable_get(:@clients).map { _1.queue.size }.max }
    most = 0
    50.times do |n|
      @server.push({ "frames" => ["#{n} #{"a" * 500_000}"] })
      assert_equal n, awake.next_event["frames"][0].to_i
      most = [most, waiting.call].max
    end
    assert_operator most, :<=, Asobi::Live::LATE
    Timeout.timeout(10) { asleep.read } # it wakes up: what was on its way, and the end
    assert_equal 49, events.next_event["frames"][0].to_i
  ensure
    asleep&.close
  end

  def test_stop_closes_event_streams
    write "show circle\n"
    start_run
    stream = events
    stream.next_event
    @server.stop
    assert_raises(EOFError, Errno::ECONNRESET) { stream.next_event(1) }
  end

  # --- safety: cooperative cancel and endless-loop timeouts --------------------

  def test_endless_loop_times_out_and_saving_a_fix_recovers
    write "show circle(radius: 7)\n"
    start_run(timeout: 0.3, finish_timeout: 1.0)
    stream = events
    assert_equal ['<circle r="7"/>'], stream.next_event["frames"]

    # Even when the sketch rescues StandardError, the timeout stops it.
    write "begin\n  loop {}\nrescue StandardError\n  retry\nend\nshow circle(radius: 8)\n"
    broken = stream.next_event(3)
    assert_includes broken["error"], "live_sketch.rb"
    assert_includes broken["error"], "0.3 seconds"
    assert_includes broken["error"], "loop that never ends"
    assert_includes broken["code"], "loop {}"

    # A new tab still gets the last good picture first, then the timeout error.
    late = events
    assert_equal ['<circle r="7"/>'], late.next_event["frames"]
    assert_includes late.next_event["error"], "0.3 seconds"

    write "show circle(radius: 9)\n"
    fixed = stream.next_event(3)
    assert_nil fixed["error"]
    assert_equal ['<circle r="9"/>'], fixed["frames"]
  end

  def test_timeout_message_is_localized_in_japanese
    write "loop {}\n"
    in_language(:ja) do
      reel = Asobi::Live.evaluate(@path, timeout: 0.2)
      assert_includes reel["error"], "0.2 秒以上"
      assert_includes reel["error"], "例："
    end
  end

  def test_endless_loop_during_whole_reel_build_times_out_and_recovers
    write "show circle(radius: 7)\n"
    start_run(timeout: 2.0, finish_timeout: 0.4)
    stream = events
    stream.next_event

    # With paper:, preview only renders t == 0; frame 1 hangs inside finish_some.
    write "show circle(radius: 4).animate(2) { |c, t| loop {} if t > 0; c }, paper: [100, 100]\n"
    assert stream.next_event(3)["pending"]
    timed_out = stream.next_event(3)
    assert_includes timed_out["error"], "0.4 seconds" # one slice stuck for finish_timeout
    refute Asobi::Sketch.waiting?

    write "show circle(radius: 11)\n"
    assert_equal ['<circle r="11"/>'], stream.next_event(3)["frames"]
  end

  # As in the playground, only one slice stuck for finish_timeout stops the
  # build: a slow whole Reel that keeps going finishes, however long it takes.
  def test_slow_whole_reel_that_keeps_going_still_finishes
    write "show circle(radius: 7)\n"
    start_run(timeout: 5.0, finish_timeout: 0.3)
    stream = events
    stream.next_event

    # 59 frames of 0.02 s: about 1.2 s in all, each slice well under 0.3 s.
    write "show circle(radius: 4).animate(2) { |c, t| sleep 0.02 if t > 0; c }, paper: [100, 100]\n"
    assert stream.next_event(3)["pending"]
    whole = stream.next_event(5)
    assert_nil whole["error"]
    refute whole.key?("pending")
    assert_equal 60, whole["frames"].size
  end

  def test_saving_during_a_hung_whole_reel_recovers_promptly
    write "show circle(radius: 7)\n"
    start_run(timeout: 5.0, finish_timeout: 10.0)
    stream = events
    stream.next_event

    write "show circle(radius: 4).animate(2) { |c, t| loop {} if t > 0; c }, paper: [100, 100]\n"
    assert stream.next_event(3)["pending"]
    write "show circle(radius: 12)\n"
    newest = stream.next_event(3)
    assert_nil newest["error"]
    assert_equal ['<circle r="12"/>'], newest["frames"]
    refute Asobi::Sketch.waiting?
  end

  # --- watching local require_relative files -----------------------------------

  def test_editing_a_required_local_file_and_nested_file_hot_reloads
    write_file "parts/palette.rb", "module LiveReloadTestMod\n  def self.color = :red\nend\n"
    write_file "helper.rb", "require_relative 'parts/palette'\nmodule LiveReloadTestMod\n  def self.dot = Asobi.circle(5).colored(color)\nend\n"
    write "require_relative 'helper'\nshow LiveReloadTestMod.dot\n"
    start_run
    stream = events
    assert_includes stream.next_event["frames"].first, "red"

    # Editing the nested required file triggers a reload.
    write_file "parts/palette.rb", "module LiveReloadTestMod\n  def self.color = :gold\nend\n"
    assert_includes stream.next_event(3)["frames"].first, "gold"

    # A syntax error in a required file shows an error and fixing that file recovers.
    write_file "helper.rb", "def broken(\n"
    assert stream.next_event(3)["error"]
    write_file "helper.rb", "require_relative 'parts/palette'\nmodule LiveReloadTestMod\n  def self.dot = Asobi.circle(6).colored(color)\nend\n"
    recovered = stream.next_event(3)
    assert_nil recovered["error"]
    assert_includes recovered["frames"].first, 'r="6"'
    assert_includes recovered["frames"].first, "gold"

    # Unrelated files in the same folder do not trigger a reload.
    write_file "unrelated.rb", "1 + 1\n"
    assert_raises(Timeout::Error) { stream.next_event(0.8) }

    # Removing require_relative stops watching that file.
    write "show circle(radius: 3)\n"
    assert_equal ['<circle r="3"/>'], stream.next_event(3)["frames"]
    write_file "helper.rb", "raise 'should not reload'\n"
    assert_raises(Timeout::Error) { stream.next_event(0.8) }
  ensure
    Asobi::Live.unload(Asobi::Live.local_requires(@path))
  end

  # Every save loads the local files again. The top-level constants they
  # made go first, so a Struct subclass is no "superclass mismatch" and
  # nothing is "already initialized".
  def test_reloading_a_helper_makes_its_classes_and_constants_afresh
    helper = lambda do |color, step|
      <<~RUBY
        LIVE_RELOAD_COLOR = :#{color}
        LiveReloadStep = Data.define(:x)
        class LiveReloadPlanet < Struct.new(:size)
          def to_art = Asobi.circle(size).colored(LIVE_RELOAD_COLOR).move(right: LiveReloadStep.new(#{step}).x)
        end
      RUBY
    end
    stderr = $stderr
    $stderr = errors = StringIO.new
    write_file "helper.rb", helper.call(:red, 10)
    write "require_relative 'helper'\nshow LiveReloadPlanet.new(5)\n"
    start_run
    stream = events
    assert_includes stream.next_event["frames"].first, "red"

    write "require_relative 'helper'\nshow LiveReloadPlanet.new(6)\n"
    saved = stream.next_event(3)
    assert_nil saved["error"]
    assert_includes saved["frames"].first, 'r="6"'

    write_file "helper.rb", helper.call(:gold, 20)
    changed = stream.next_event(3)
    assert_nil changed["error"]
    assert_includes changed["frames"].first, "gold"
    assert_includes changed["frames"].first, "20"
    refute_match(/already initialized|previous definition/, errors.string)
  ensure
    $stderr = stderr if stderr
    @server&.stop
    @runner&.join(3)
    Asobi::Live.unload(Asobi::Live.local_requires(@path))
    %i[LIVE_RELOAD_COLOR LiveReloadStep LiveReloadPlanet].each do |name|
      Object.send(:remove_const, name) if Object.const_defined?(name, false)
    end
  end

  # Ruby lists only what it has loaded to the end: a helper that was broken
  # from the start, or was not there yet, was watched by nobody.
  def test_a_helper_broken_from_the_start_recovers
    write_file "helper.rb", "require_relative 'parts/dot'\n"
    write_file "parts/dot.rb", "def live_reload_dot = Asobi.circle(\n"
    write "require_relative 'helper'\nshow live_reload_dot\n"
    start_run
    stream = events
    assert_match(/\Adot\.rb:1: .*syntax error/m, stream.next_event["error"])
    write_file "parts/dot.rb", "def live_reload_dot = Asobi.circle(5)\nraise 'oops'\n"
    assert_equal "dot.rb:2  oops", stream.next_event["error"]
    write_file "parts/dot.rb", "def live_reload_dot = Asobi.circle(5)\n"
    assert_equal ['<circle r="5"/>'], stream.next_event["frames"]

    write "require_relative 'other'\nshow live_reload_dot\n"
    assert_match(/cannot load such file/, stream.next_event["error"])
    write_file "other.rb", "def live_reload_dot = Asobi.circle(7)\n"
    assert_equal ['<circle r="7"/>'], stream.next_event["frames"]
  ensure
    Asobi::Live.unload(Asobi::Live.local_requires(@path))
  end

  def test_a_helper_that_never_ends_recovers
    write_file "helper.rb", "loop {}\n"
    write "require_relative 'helper'\nshow circle\n"
    start_run(timeout: 0.3)
    stream = events
    assert_match(/took more than/, stream.next_event["error"])
    write_file "helper.rb", "\n"
    assert_equal ['<circle r="10"/>'], stream.next_event["frames"]
  ensure
    Asobi::Live.unload(Asobi::Live.local_requires(@path))
  end

  # What a helper has made on its way to a mistake goes too, and the methods
  # that are not in it any more: the old picture went on, until asobi was
  # started again. What others have defined stays.
  def test_what_a_helper_defined_goes_with_it
    evaluate = -> { Asobi::Live.evaluate(@path).values_at("frames", "error").compact }
    unload = -> { Asobi::Live.unload(Asobi::Live.local_requires(@path)) }
    planet = "class LiveReloadPlanet < Struct.new(:size)\n  def to_art = Asobi.circle(size)\nend\n"
    write "require_relative 'helper'\nshow LiveReloadPlanet.new(5)\n"
    write_file "helper.rb", "#{planet}raise 'oops'\n"
    assert_equal ["helper.rb:4  oops"], evaluate.call
    unload.call
    write_file "helper.rb", planet
    assert_equal [['<circle r="5"/>']], evaluate.call
    unload.call

    Object.define_method(:live_reload_kept) { 6 }
    own = "alias live_reload_square square\ndef square(n) = live_reload_square(n).rotate(45)\n"
    write_file "helper.rb", "#{own}def live_reload_dot = Asobi.circle(live_reload_kept)\npublic def live_reload_star = star\n"
    write "require_relative 'helper'\nshow live_reload_dot\n"
    2.times do
      assert_equal [['<circle r="6"/>']], evaluate.call
      square(3) # (the helper's; it called itself without an end the second time)
      unload.call
    end
    assert_equal square(3).to_svg, Asobi.square(3).to_svg, "asobi's own word again"
    assert_equal [6, false], [live_reload_kept, respond_to?(:live_reload_star)]
    write_file "helper.rb", "def live_reload_bead = star\n"
    assert_match(/\Alive_sketch\.rb:2 .*live_reload_dot/, evaluate.call.first)
  ensure
    unload.call
    %i[live_reload_kept live_reload_square].each { |name| Object.send(:remove_method, name) if Object.method_defined?(name) || Object.private_method_defined?(name) }
  end

  # Saved after it was read and before anybody watched it: the picture stayed
  # as it was.
  def test_a_helper_saved_during_the_first_render_is_read_again
    write_file "helper.rb", "def live_reload_dot = Asobi.circle(4)\n"
    write <<~'RUBY'
      require_relative "helper"
      sleep 0.05
      File.write(File.join(__dir__, "helper.rb"), "def live_reload_dot = Asobi.circle(19)\n") if live_reload_dot.to_svg.include?('r="4"')
      show live_reload_dot
    RUBY
    start_run
    stream = events
    frames = stream.next_event["frames"]
    frames = stream.next_event["frames"] if frames == ['<circle r="4"/>']
    assert_equal ['<circle r="19"/>'], frames

    # The same with one that comes in later.
    write_file "late.rb", "def live_reload_dot = Asobi.circle(5)\n"
    write File.read(@path).gsub('"helper', '"late').gsub('r="4"', 'r="5"').gsub("19", "21")
    frames = stream.next_event["frames"]
    frames = stream.next_event["frames"] if frames == ['<circle r="5"/>']
    assert_equal ['<circle r="21"/>'], frames
  ensure
    Asobi::Live.unload(Asobi::Live.local_requires(@path))
  end

  # ruby flower.rb: the picture is made by the time the live view begins.
  def test_a_save_while_ruby_ran_the_sketch_is_seen
    File.write(@path, "show circle(radius: 9)\n")
    saved = Time.now
    File.utime(saved, saved, @path)
    made = Asobi::Reel.of(circle(7))
    start_run(initial: made, began: saved - 0.5)
    stream = events
    frames = stream.next_event["frames"]
    frames = stream.next_event["frames"] if frames == ['<circle r="7"/>']
    assert_equal ['<circle r="9"/>'], frames
    @server.stop
    @runner.join(5)

    start_run(initial: made, began: saved + 0.5)
    stream = events
    assert_equal ['<circle r="7"/>'], stream.next_event["frames"]
    assert_raises(Timeout::Error, "nothing was saved since") { stream.next_event(0.5) }
  end

  # The same from end to end, in a process of its own.
  def test_a_plain_script_saved_while_it_runs
    write <<~'RUBY'
      require "asobi"
      require "asobi/live"
      class Asobi::Live::Server
        said = instance_method(:push)
        define_method(:push) do |reel|
          puts reel["shapes"].inspect
          stop if reel["shapes"] == [["circle", 9]]
          said.bind_call(self, reel)
        end
        def listen(_) = TCPServer.new("127.0.0.1", 0)
      end
      Thread.new { sleep 20; exit! } # (it goes in any case)
      show circle(7)
      sleep 0.05
      File.write(__FILE__, "show circle(9)\n")
    RUBY
    out, err, = capture3_utf8({ "ASOBI_LIVE" => nil, "ASOBI_BROWSER" => "0" }, RbConfig.ruby, "-I", File.expand_path("../lib", __dir__), @path)
    assert_equal ['[["circle", 7]]', '[["circle", 9]]'], out.lines(chomp: true).grep(/circle/), err
  end

  def test_local_requires_never_includes_asobi_library
    root_sketch = File.expand_path("../play.rb", __dir__)
    found = Asobi::Live.local_requires(root_sketch)
    assert(found.none? { _1.include?("/lib/asobi") }, found.inspect)
  end

  # A sketch saved where Ruby is installed (or beside gems) has no parts
  # from Ruby's own library.
  def test_local_requires_never_includes_ruby_itself
    sketch = File.join(RbConfig::CONFIG["prefix"], "play.rb")
    ruby = RbConfig::CONFIG.values_at("rubylibdir", "archdir").flat_map { [_1, File.realpath(_1)] }.map { File.join(_1, "") }
    assert($LOADED_FEATURES.any? { |file| file.start_with?(*ruby) }, "some of Ruby's own library is loaded")
    found = Asobi::Live.local_requires(sketch)
    assert(found.none? { |file| file.start_with?(*ruby) }, found.inspect)
  end

  # A lib/ folder on the load path holds a library even inside the sketch's
  # folder: what require finds there is no part, a require_relative file is.
  def test_local_requires_skips_a_library_folder_on_the_load_path
    lib = File.join(@dir, "lib")
    write_file "lib/live_lib_thing.rb", "# a library\n"
    write_file "parts/live_part.rb", "# a part of the sketch\n"
    write "require 'live_lib_thing'\nrequire_relative 'parts/live_part'\nshow circle\n"
    $LOAD_PATH.unshift(lib)
    assert_nil Asobi::Live.evaluate(@path)["error"]
    assert($LOADED_FEATURES.any? { _1.end_with?("/lib/live_lib_thing.rb") }, "required from lib")
    found = Asobi::Live.local_requires(@path)
    assert(found.any? { _1.end_with?("/parts/live_part.rb") }, found.inspect)
    assert(found.none? { _1.end_with?("/live_lib_thing.rb") }, found.inspect)
  ensure
    $LOAD_PATH.delete(lib)
    here = [@dir, File.realpath(@dir)].map { "#{_1}/" }
    $LOADED_FEATURES.reject! { _1.start_with?(*here) } # only what this test loaded
  end

  # --- the 2D views: modes, the stage window, the words --------------------------

  WEB = File.expand_path("../lib/asobi/web", __dir__)

  # D7 (DESIGN.md section 16, "大きさ"): what 0.4.0 adds to lib/asobi/web,
  # counted the way 0.3.0 counted its own (it added 48,831 bytes to 0.2.2):
  # a new file whole, and a file 0.3.0 had by how much it grew since. These
  # are their sizes in 0.3.0 (git show v0.3.0:lib/asobi/web/player.js | wc -c).
  # The everyday parts stay under 117,000 bytes (0.4.0 and 0.4.1: 85,000; 0.5.0: 98,000,
  # with numbers as tracks, images, sums of live values and sending OSC: section 18;
  # then 99,000, for a save to know the reacts it still has by what they move; 0.5.2: 103,000,
  # for windows, moving words and stretched effects to look as they should; 0.6.0: 110,000,
  # for the beat to come from outside, and for performing; then 115,000, for MIDI
  # controllers and their clock, and 117,000, for what the last looks found and the
  # weight and spacing of words: section 19); the screen effects, a file of their own that only the pages using them load, under
  # 20,000 apart; and writing over the picture, which only the live view loads,
  # 10,600 at most.
  SIZES_0_3_0 = { "player.js" => 64_788, "live.html" => 9_296, "side.js" => 8_757, "flat.css" => 7_146,
                  "grain.js" => 6_869, "code.js" => 4_583, "flat.js" => 4_125, "subtitles.js" => 3_929,
                  "tint.js" => 2_055 }.freeze
  SCREEN_EFFECTS = %w[screen.js].freeze
  WRITING = %w[write.js].freeze

  # What each browser file of lib/asobi/web adds to 0.3.0, in bytes: everyday
  # parts, screen effects and writing, each { name => bytes }.
  def added_since_0_3_0
    added = Dir.glob("*.{js,css,html}", base: WEB).sort.to_h { [_1, File.size(File.join(WEB, _1)) - SIZES_0_3_0.fetch(_1, 0)] }
    [added.except(*SCREEN_EFFECTS, *WRITING), added.slice(*SCREEN_EFFECTS), added.slice(*WRITING)]
  end

  def test_what_v040_to_v060_add_to_lib_web_stays_under_117_kb_screen_effects_under_20_kb_and_writing_under_10_6_kb
    everyday, screen, writing = added_since_0_3_0
    say = ->(sizes) { "#{sizes.values.sum} bytes (#{sizes.reject { _2.zero? }.map { |name, n| "#{name} #{n}" }.join(", ")})" }
    assert_operator everyday.values.sum, :<, 117_000, "D7: ふだんの部品は 117 KB 未満 / everyday parts under 117 KB: now #{say[everyday]}"
    assert_operator screen.values.sum, :<, 20_000, "D7: 画面効果は別枠 20 KB 未満 / screen effects under 20 KB: now #{say[screen]}"
    assert_operator writing.values.sum, :<=, 10_600, "D7: 本番のエディタは別枠 10.6 KB まで / writing 10.6 KB at most: now #{say[writing]}"
    assert_equal SIZES_0_3_0.keys.sort, (SIZES_0_3_0.keys & Dir.children(WEB)).sort, "every file 0.3.0 had is still there"
  end

  # The page: the flat and side views (flat.js, subtitles.js, side.js), the
  # keys 0 / 1 / 3 / C, and a bar in English and Japanese.
  def test_page_has_the_flat_and_side_views_and_the_bar_in_both_languages
    write "show circle\n"
    start_run
    page = get("/").force_encoding(Encoding::UTF_8)
    %w[/web/flat.css /web/tint.js /web/flat.js /web/subtitles.js /web/side.js].each { assert_includes page, _1 }
    ["Stage window", "別ウィンドウ", "Side", "並べる", "Perform", "本番"].each { assert_includes page, _1 }
    assert_includes page, 'new BroadcastChannel("asobi-live")'
  end

  # /stage is the same page (it tells itself apart by its address), behind
  # the same Host check; it plays without a sound (Flat's own player options).
  def test_the_stage_window_is_served_and_plays_without_sound
    write "show circle\n"
    start_run
    reply = get("/stage")
    assert_match(%r{\AHTTP/1.1 200}, reply)
    assert_includes reply, "text/html"
    assert_includes reply, "AsobiPlayer"
    assert_includes reply, 'location.pathname === "/stage"'
    assert_equal Asobi::Live.page, reply.split("\r\n\r\n", 2).last.force_encoding(Encoding::UTF_8)
    assert_match(%r{\AHTTP/1.1 200}, get("/stage?x=1"))
    assert_match(%r{\AHTTP/1.1 404}, get("/stagecraft"))
    assert_includes File.read(File.join(WEB, "flat.js")), "{ controls: false, keys: false, sound: false }"
  end

  # Only the page's own files, each with its type, the bytes as in lib/asobi/web.
  def test_the_pages_modules_are_served_from_a_fixed_list
    write "show circle\n"
    start_run
    assert_equal %w[check.js code.js flat.css flat.js grain.js paint.js screen.js side.js subtitles.js tint.js write.js],
                 Asobi::Live::WEB_FILES.keys.map { File.basename(_1) }.sort
    Asobi::Live::WEB_FILES.each do |address, (path, _)|
      status, headers, body = request(address)
      assert_equal "HTTP/1.1 200 OK", status, address
      assert_equal(address.end_with?(".css") ? "text/css; charset=utf-8" : "text/javascript; charset=utf-8", headers["Content-Type"])
      assert_equal File.binread(path), body, address
      assert_equal File.join(WEB, File.basename(address)), path
    end
    assert_equal "HTTP/1.1 200 OK", request("/web/flat.js?v=2").first
  end

  def test_no_other_file_is_served_from_the_web_folder
    write "show circle\n"
    start_run
    ["/web/player.js", "/web/live.html", "/web/", "/web", "/web/nothing.js", "/web/flat.js.bak", "/web/FLAT.JS",
     "/web/../live.rb", "/web/..%2flive.rb", "/web/%2e%2e/live.rb", "/web/%2e%2e%2f%2e%2e%2fversion.rb",
     "/web//etc/passwd", "/web/../../../../etc/passwd", "/web/.%2e/sketch.rb", "/live.rb", "/lib/asobi/web/flat.js"].each do |address|
      status, _, body = request(address)
      assert_equal "HTTP/1.1 404 Not Found", status, address
      assert_equal "not found\n", body, address
    end
  end

  # A Canvas reel needs its check and its painter: the page loads both as
  # classic scripts. With them, screen.js (the screen effects, which the page
  # loads only for a reel that has "screen") are the only addresses 0.4.0 adds;
  # 0.6.0 adds write.js, which the page asks for unless it is a stage or in a frame.
  def test_the_page_loads_the_check_and_the_painter_and_nothing_else_is_new
    write "show circle\n"
    start_run
    page = get("/").force_encoding(Encoding::UTF_8)
    assert_includes page, %(<script src="/web/check.js"></script>\n<script src="/web/paint.js"></script>\n<script type="module">)
    %w[check.js paint.js screen.js write.js].each do |name|
      status, headers, body = request("/web/#{name}")
      assert_equal "HTTP/1.1 200 OK", status, name
      assert_equal "text/javascript; charset=utf-8", headers["Content-Type"], name
      assert_equal File.binread(File.join(WEB, name)), body, name
    end
    v030 = %w[flat.js flat.css grain.js code.js subtitles.js side.js tint.js].map { "/web/#{_1}" }
    assert_equal %w[/web/check.js /web/paint.js /web/screen.js /web/write.js], Asobi::Live::WEB_FILES.keys - v030
    %w[/web/screen /web/Screen.js /web/screen.js/ /web/screen.js.map /screen.js /web/paint /web/Paint.js /web/check.js/ /web/paint.js.map /check.js /paint.js].each do |address|
      assert_equal "HTTP/1.1 404 Not Found", request(address).first, address
    end
  end

  # With the library's own default, every picture comes to the live view
  # (and its stage window: the same stream) as a Canvas reel: a still
  # picture, a motion of words only (whole at once), a motion with frames
  # (a first look with the first frame of each frames part, then the whole
  # reel); and back again.
  def test_the_live_view_gets_canvas_reels_by_default
    assert_equal :canvas, @renderer, "the library's default renderer"
    Asobi::Reel.default_renderer = @renderer
    write "show circle(radius: 7), on: :black, grain: true\n"
    start_run
    stream = events
    still = stream.next_event
    assert_equal %w[canvas 1], still.values_at("asobi", "v").map(&:to_s)
    assert_equal [[0, 0, 0, 1], 0.12, [["circle", 7]]], still.values_at("background", "grain", "shapes")
    assert_equal "show circle(radius: 7), on: :black, grain: true\n", still["code"]
    assert_nil still["error"]
    write "show circle(radius: 3).move(right: 10).spin(every: 2)\n"
    words = stream.next_event
    assert_equal "canvas", words["asobi"]
    refute words.key?("pending"), "words only: nothing more to make"
    assert_equal "word", words["scene"][0]
    write "show circle(radius: 3).animate(1) { |c, t| c.scale(1 + t) }\n"
    first = stream.next_event
    assert_equal ["canvas", true, [1]], [first["asobi"], first["pending"], frame_counts(first)]
    whole = stream.next_event
    assert_equal ["canvas", nil, [60]], [whole["asobi"], whole["pending"], frame_counts(whole)]
    write "show circle(radius: 9)\n"
    back = stream.next_event
    assert_equal ["canvas", [["circle", 9]]], back.values_at("asobi", "shapes")
    assert_equal back, events.next_event, "a new tab (or the stage window) gets the same"
  end

  def test_the_new_addresses_answer_only_our_own_host_names
    write "show circle\n"
    start_run
    ["/stage", "/words", "/web/flat.js", "/web/../live.rb"].each do |address|
      reply = get_as("evil.example:#{@server.port}", address)
      assert_match(%r{\AHTTP/1.1 403 Forbidden}, reply, address)
      assert_equal "forbidden\n", reply.split("\r\n\r\n", 2).last
      assert_match(%r{\AHTTP/1.1 403}, get_as(nil, address), address)
    end
    assert_match(%r{\AHTTP/1.1 200}, get_as("localhost:#{@server.port}", "/stage"))
  end

  # asobi's words, for tinting the code: read from the library, so the shape,
  # picture, motion and reaction words are there, show and play too, and no
  # helper or Ruby's own methods.
  def test_the_words_come_from_the_library
    write "show circle\n"
    start_run
    status, headers, body = request("/words")
    assert_equal "HTTP/1.1 200 OK", status
    assert_equal "application/json; charset=utf-8", headers["Content-Type"]
    words = JSON.parse(body)
    assert_equal Asobi::Live.words, words
    assert_equal words.sort, words
    %w[circle petal star ring repeat in_ring in_fan colored glowing spin pulse orbit trail animate when_clicked
       while_hovered when_hovered on_beat by sounding show play save to_art].each { assert_includes words, _1 }
    %w[box items style frames every peak flashes at_end inspect to_s object_id send fit points evaluate finish_some
       reel shown song language escape fmt].each { refute_includes words, _1 }
    assert(words.all? { _1.match?(/\A[a-z_][a-z0-9_]*[?!]?\z/) }, words.inspect)
  end

  # The tint list and the site's reference must not drift apart. The only
  # differences allowed: +beat+ is an alias of +beats+ (the reference lists
  # one).
  def test_the_live_words_match_the_sites_reference
    require "yaml"
    file = File.expand_path("../site/data/words.yml", __dir__)
    listed = YAML.safe_load_file(file).map { _1["word"] }.grep(/\A[a-z_][a-z0-9_]*[?!]?\z/).uniq.sort
    live = Asobi::Live.words
    assert_equal %w[beat], live - listed, "live words the site's reference does not list"
    assert_equal [], listed - live, "words the site lists but the live view does not tint"
    assert_includes live, "at" # motion.at(1)
  end

  # The page brings its own icon (an inline data: URL), so the browser does
  # not ask the server for /favicon.ico and log a 404.
  def test_the_page_has_an_inline_icon
    assert_match(/<link rel="icon" href="data:image\/svg\+xml,/, Asobi::Live.page)
  end

  # asobi's grain in the live view: the player gets the frames as they are
  # (grain and all); on screen flat.css hides exactly SVG.grain's rect and the
  # page lays the grain once over the whole window (grain.js); the recorder
  # copies the svg without the page's styles, so a recording keeps the grain.
  def test_the_grain_is_hidden_on_screen_but_kept_for_recordings
    css = File.read(File.join(WEB, "flat.css"), encoding: "UTF-8")
    rule = '.flat .live rect[filter][style="pointer-events:none"] { display: none; }'
    assert_includes css, rule
    assert_includes css, ".flat .grain {"
    page = Asobi::Live.page
    assert_includes page, '<div class="live"></div>'
    assert_includes page, '<div class="grain" hidden></div>'
    assert_includes page, '<link rel="stylesheet" href="/web/flat.css">'

    # The rule takes SVG.grain's rect, at the end of every frame...
    frame = Asobi::Reel.of(Asobi.circle(10).spin(every: 1), grain: true, on: :black)["frames"].last
    grain = frame[/<rect [^>]*\/>\z/]
    assert_match(/ filter="url\(#asobi-[a-z0-9]+\)"/, grain)
    assert_includes grain, ' style="pointer-events:none"'
    # ...and nothing else asobi draws, not even its other filters.
    effects = Asobi::Reel.of(Asobi.circle(10).glowing(4).blurred(2).shadowed + Asobi.rect.clipped_by(Asobi.circle(8)), on: :black)
    refute_match(/style="pointer-events:none"/, effects["frames"].join)

    # The player gets the Reel as it came, and records a copy of its own svg.
    flat = File.read(File.join(WEB, "flat.js"), encoding: "UTF-8")
    assert_includes flat, "this.player.update(reel) !== reel"
    refute_match(/WithoutGrain|stripGrain/, flat)
    player = File.read(File.join(WEB, "player.js"), encoding: "UTF-8")
    source = player[/function svgSource\(w, h\) \{.*?\n    \}/m]
    assert source, "the recorder's svgSource"
    assert_includes source, "svg.cloneNode(true)"
    assert_includes source, "new XMLSerializer().serializeToString(clone)"
    refute_includes player, "pointer-events:none\"]", "the player itself never hides the grain"
  end

  # A word added to the library shows up by itself (nothing is written down twice).
  def test_a_new_word_shows_up_in_the_words_by_itself
    script = <<~RUBY
      require "asobi"
      require "asobi/live"
      module Asobi::Shapes
        def sparkle_test_word(size = 10) = circle(size)
      end
      module Asobi::Art
        def wobble_test_word = self
        private def hidden_helper_test = self
      end
      puts JSON.generate(Asobi::Live.words)
    RUBY
    out, err, status = capture3_utf8({ "ASOBI_LIVE" => "0" }, RbConfig.ruby, "-I", File.expand_path("../lib", __dir__), "-e", script)
    assert status.success?, err
    words = JSON.parse(out)
    assert_includes words, "sparkle_test_word"
    assert_includes words, "wobble_test_word"
    refute_includes words, "hidden_helper_test"
  end

  # What the player did in a pretend page, in plain Node (test/web/pending-check.js).
  def pending_check
    node = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { File.join(_1, "node") }.find { File.executable?(_1) }
    skip "node is not installed" unless node
    out, err, status = capture3_utf8(node, File.expand_path("web/pending-check.js", __dir__), File.join(WEB, "player.js"))
    assert status.success?, err
    JSON.parse(out)
  end

  # The non-stop hot reload: a motion's first look shows at once over
  # nothing, but over a whole Reel it is held back (the motion, its parts and
  # its song go on; only the wait dot lights) until the whole Reel swaps in.
  def test_a_first_look_never_stops_the_motion_on_screen
    r = pending_check

    assert_equal({ "answer" => true, "shown" => "<a-0/>", "dot" => true, "error" => false }, r["first"], "over nothing: at once")
    assert_equal "<b-0/>", r["firstAgain"]["shown"], "a newer first look replaces a first look"
    held = r["held"]
    assert_equal %w[<w-0/> <w-1/> <w-2/> <w-3/> <w-0/>], held["during"], "the motion goes on while the first look waits"
    assert held["answer"], "update answers the Reel still on screen"
    assert_equal({ "dot" => true, "error" => false }, held["lit"])
    assert_equal "show x", held["codeWhileHeld"], "the code overlay shows the new code"
    assert held["swapped"]
    assert_equal %w[<n-0/> <n-1/>], held["after"], "the whole Reel swaps in at once"
    refute held["afterState"]["dot"]

    error = r["error"]
    assert error["lit"]
    assert_equal({ "dot" => false, "error" => true }, error["afterError"].slice("dot", "error"))
    assert_equal "show w", error["afterError"]["kept"]
    assert_operator error["afterError"]["moving"].size, :>=, 2, "the last good picture keeps moving under the error"
    assert_equal({ "dot" => true, "error" => false }, error["fixed"].slice("dot", "error"), "the code works again: the error goes")
    assert_operator error["fixed"]["moving"].size, :>=, 2
    assert(error["fixed"]["moving"].all? { _1.start_with?("<w-") })

    assert_includes r["parts"]["shown"], 'data-asobi-part="p1"', "reacting parts stay on screen"
    assert_equal({ "playing" => "aaaaaaaaaaaa", "whileHeld" => "aaaaaaaaaaaa", "whole" => "bbbbbbbbbbbb" }, r["song"],
                 "a new song comes with the whole Reel")
    assert_equal({ "song" => nil, "wanting" => 0, "making" => 0, "context" => nil, "hint" => false }, r["silent"], "sound: false")
    assert_equal [true, true, false, true, false], r["takes"]
    refute r["codeKey"], "code: false leaves c to the page"
    assert_equal "none", r["codeButton"].last
    assert_equal ["<mirrored/>"], r["hold"]["heldFrames"]
    assert_operator r["hold"]["ownAgain"].size, :>=, 2
    assert_equal [0, 0], r["clickEarly"], "a click just after the frame's clock still plays"
  end

  # Canvas reels in the same pretend page (test/web/pending-check.js, with a
  # pretend check and painter): checked, then drawn once, and again only when
  # a box or the pixel ratio (2 at most) changes; the view fits the svg's box
  # and is widened where the canvas reaches past it (the side view); swapped
  # with SVG reels both ways; refused, or with no check and painter on the
  # page, never drawn, and the error box says so (English and Japanese).
  def test_a_canvas_reel_is_checked_drawn_once_and_swaps_with_svg_reels
    r = pending_check
    lone = r["noPainter"]
    assert lone["kept"], "the picture on screen stays"
    assert_equal({ "dot" => false, "error" => true, "canvas" => "none" }, lone.slice("dot", "error", "canvas"))
    assert_equal "このページではこの絵を描けません。asobi の check.js と paint.js が要ります。", lone["text"]
    assert_operator lone["moving"].size, :>=, 2

    c = r["canvas"]
    first = c["first"]
    assert first["answer"]
    assert_equal [[800, 600, true, "-10 -10 20 20", true]], first["draws"], "drawn once, CSS size x 1, with grain"
    assert_equal({ "canvas" => "", "svg" => "hidden", "content" => "", "background" => "rgba(1,2,3,0.5)", "error" => false },
                 first.except("answer", "draws"))
    assert_equal 1, c["still"], "a still picture is not drawn again frame after frame"
    assert_equal [[400, 300, true, "-10 -10 20 20", true]], c["resized"], "a new box: drawn again, once"
    assert_equal [[800, 600, true, "-10 -10 20 20", true]], c["ratio"], "pixel ratio 2, then 3 (2 at most)"
    assert_equal 0, c["side"]["prepared"], "prepared once a reel: the view is given when drawn"
    assert_equal [1600, 1200, true, "-40 -20 160 120", true], c["side"]["drawn"], "the view widened to the canvas"
    assert_equal [1600, 1200, true, "-10 -10 20 20", true], c["flat"]

    assert_equal({ "answer" => true, "dot" => true, "error" => false, "canvas" => "", "content" => "", "draws" => 0 },
                 c["whileHeld"], "a motion's first look waits over the Canvas picture")
    assert_equal({ "answer" => true, "prepared" => 0, "refused" => true }, c["heldCanvas"], "a first look not shown is checked only")
    motion = c["motionOn"]
    assert_operator motion["moving"].size, :>=, 2
    assert(motion["moving"].all? { _1.start_with?("<m-") })
    assert_equal({ "svg" => "", "canvas" => "none", "width" => 0, "dot" => false, "error" => false }, motion.except("moving"))
    assert_equal({ "draws" => 1, "canvas" => "", "svg" => "hidden", "content" => "" }, c["back"], "back to a still picture")
    assert_equal "", c["hold"], "no mirrored frames over a Canvas picture"
    assert_equal({ "answer" => true, "text" => "This picture did not pass asobi's check, so it was not drawn.",
                   "dot" => false, "error" => true, "draws" => 0 }, c["check"])
    assert_equal ["not a Canvas reel"], c["warned"], "the check's reason goes to the console"
    assert_equal "oops", c["error"], "an error reel shows its own message"
    assert_equal({ "dot" => false, "error" => false, "draws" => 1 }, c["again"])
    assert_equal false, c["grainless"], "grain: false (the live view lays the grain over the window)"
  end

  # Moving and reacting Canvas reels in the same pretend page, with asobi's
  # own check and painter (DESIGN.md section 16, 再生画面 and 録画): drawn
  # every frame on the page's clock while something moves, once when nothing
  # does; each react driven by its click, hover, key, beat or value, at rest
  # after its length, kept across new reels and first looks by its number,
  # turn, key and from; a recording of its own at 60 frames a second.
  def test_a_moving_canvas_reel_plays_on_the_page_clock_and_reacts
    m = pending_check["moving"]
    assert_equal({ "draws" => 1, "drive" => [0] * 7, "sizes" => [1, 1, 1, 1], "reacts" => true, "later" => 0 }, m["atRest"],
                 "nothing moves: drawn once, every react in its first pose")

    click = m["click"]
    assert_in_delta 30, click["draws"], 1, "drawn every frame while it plays"
    assert_in_delta 0.5, click["drive"], 0.02
    assert_equal 2, click["size"], "half way: the pulse at twice the size"
    assert_equal [0, 4], click["moved"], "the circle pressed (and mouse_x, as the pointer is on the page)"
    assert_in_delta 0.1, click["again"], 0.02, "pressed again: from the start"
    assert_equal({ "drive" => 0, "size" => 1 }, click["over"], "past its length: at rest")
    assert_equal 0, click["overDraws"], "at rest: nothing more is drawn"
    assert_equal [4], click["elsewhere"], "a press on nothing or on a key's circle starts no click"

    hover = m["hover"]
    assert_equal 0, hover["first"], "found after drawing: it starts on the next frame"
    assert_in_delta 1.0 / 60, hover["second"], 0.002
    assert hover["on"], "it goes on while the pointer stays"
    assert_equal({ "drive" => 0, "size" => 1 }, hover["left"], "the pointer left: at rest")

    keys = m["keys"]
    assert_equal [true, true, false], keys["takes"], "a react's key is its own (the player's keys are off here)"
    assert_in_delta 0.2, keys["pressed"], 0.02
    assert_in_delta 0.3, keys["held"], 0.02, "a key held down does not start it again"
    assert_in_delta 0.1, keys["again"], 0.02
    assert_in_delta 0.15, keys["other"], 0.02, "another key leaves it be"

    sound = m["sound"]
    assert_in_delta 0.1, sound["beat"], 0.02, "a beat starts the beat react"
    assert_equal 0.75, sound["band"], "band 2 of 4"
    assert_equal 0.5, sound["volume"]
    assert_equal 0, sound["quiet"][1] + sound["quiet"][2], "the values go back to 0; the beat plays on"
    assert_equal [0.5, 0, 1, 0.25], m["mouse"], "mouse_x from edge to edge of the view as drawn (clamped)"

    update = m["update"]
    assert_equal [0.4, 0.4], update["kept"].map { _1.round(2) }, "the same reacts: they go on (#{update["before"]} before)"
    assert_equal 0, update["changed"][1], "a react with another key: at rest"
    assert_in_delta 0.5, update["changed"][0], 0.02
    assert_equal 2, update["fewer"], "one drive for each react"

    pending = m["pending"]
    assert_equal({ "shown" => 1, "dot" => true }, pending.slice("shown", "dot"), "a first look over nothing is shown")
    assert_equal [0.2, 0.3, 0.4, 0.5], [pending["pressed"], *pending.values_at("whole", "held", "swapped").map { _1["drive"] }].map { _1.round(2) },
                 "its click goes on into the whole reel, through a first look held back and the reel after it"
    assert_equal [false, true, false], pending.values_at("whole", "held", "swapped").map { _1["dot"] }

    clock = m["clock"]
    assert_in_delta 60, clock["perSecond"], 1, "a moving picture: every frame"
    assert clock["same"] && clock["t"] && clock["after"], "one clock for the page, from its first player, never restarted"
    assert clock["stage"], "the stage's player (no keys, no sound): its reacts rest"
    assert_equal 1, clock["still"], "a still picture: drawn once"
    assert_equal({ "draws" => 30, "views" => ["-160 -80 640 480"], "size" => ["800x600"] }, clock["side"],
                 "the side view: each frame with the view widened to the canvas")

    rec = m["recording"]
    assert_equal({ "fps" => 60, "state" => "inactive", "startedAt" => 1, "same" => true, "size" => ["1080x1080"], "grain" => true,
                   "clicked" => true, "prepared" => 1, "afterStop" => 0, "reacting" => 60 },
                 rec.except("frames", "fast", "renewed", "still"), "its own picture and canvas, the screen's t and drive, with grain")
    assert_in_delta 61, rec["frames"], 1, "a frame when it starts, then 60 a second"
    assert_in_delta 60, rec["fast"], 1, "60 a second at 120 Hz too"
    assert_equal({ "frames" => 30, "prepared" => 2 }, rec["renewed"], "a new reel while recording: its own picture again")
    # A still: drawn once, then copied over itself for the film's frames. It
    # was all the film had, whatever was saved while it ran.
    still = rec["still"]
    assert_equal [60, 1, 0], [still["fps"], still["first"], still["going"][0]]
    assert_in_delta 30, still["going"][1], 1
    assert_equal 1, still["saved"][0], "the new still, once"
    assert_in_delta 29, still["saved"][1], 1
    assert_in_delta 30, still["moves"][0], 1, "and one that moves, 60 times a second"
    assert_equal 0, still["moves"][1]
    assert_equal "copy", still["over"], "in place of what was there: a see-through picture stays as it is"
  end

  # Photos in the same pretend page, with pictures that come when told
  # (DESIGN.md section 18): read where the page's image: says, drawn once
  # more when they are there, also in a still or a paused picture and in a
  # recording. [how often the picture was drawn, how often its photo] each.
  def test_a_photo_is_drawn_when_it_comes
    r = pending_check["photos"]
    still = r["still"]
    assert_equal ["user/000000000001"], still["asked"], "the function is given the checked src"
    assert_equal "blob:user/000000000001", still["src"], "and what it answers is read"
    assert_equal [[1, 0], [1, 0], [2, 1]], still.values_at("before", "waiting", "after"), "a still picture: without it, then once with it"
    assert_equal({ "read" => 1, "after" => [3, 2] }, r["saved"], "the sketch saved again: not read again, and there at once")
    draws, = r["paused"]["before"]
    assert_equal({ "src" => "user/000000000002", "before" => [draws, 0], "after" => [draws + 1, 1] }, r["paused"], "paused, without a function, without sound")
    assert_equal({ "asked" => false, "seen" => [1, 0], "error" => false }, r["none"], "null: nothing is read, and the rest is drawn")
    shown = { "early" => true, "late" => true, "read" => 0 }
    assert_equal({ "still" => shown, "moving" => shown, "comes" => shown.merge("early" => false) }, r["films"],
                 "a recording shows the photo of the screen without reading it again, also one that comes while it runs")
  end

  # The bands of a Canvas reel's values (DESIGN.md section 16, 値) and its
  # reacts taken as parts, in plain Node (test/web/player-check.js; the rest
  # of its answers are test/site_test.rb's).
  def test_the_player_measures_bands_and_takes_a_canvas_reels_reacts_as_parts
    node = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { File.join(_1, "node") }.find { File.executable?(_1) }
    skip "node is not installed" unless node
    out, err, status = capture3_utf8(node, File.expand_path("web/player-check.js", __dir__), File.join(WEB, "player.js"))
    assert status.success?, err
    r = JSON.parse(out)
    b = r["bands"]
    assert_equal [-100, -100, -100, -100, -20, -100, -100, -100], b["spike"], "996 Hz: all in band 4 of 8 (800 to 1692 Hz)"
    shared = b["edge"].values_at(3, 4)
    assert_in_delta(-20, 10 * Math.log10(shared.sum { 10**(_1 / 10) }), 0.01, "a bin across an edge: its power split, none lost")
    assert_operator shared[0], :>, shared[1], "more of 791 to 803 Hz lies under 800 Hz"
    assert_operator b["pink8"].minmax.then { _2 - _1 }, :<, 0.05, "the same power in each octave: the same in each band"
    assert_in_delta(-20 - 10 * Math.log10(8), b["pink8"].first, 0.05)
    assert_operator b["pink64"].minmax.then { _2 - _1 }, :<, 1, "64 bands: even too, the narrowest a bin wide"
    assert(b["white"].each_cons(2).all? { |x, y| (y - x - 10 * Math.log10(400**(1.0 / 8))).abs < 0.05 }, "white noise: wider bands, more power")
    assert_equal [-20], b["one"]
    assert_equal [-100] * 4, b["silence"]
    assert_equal [-100] * 4, b["none"], "no spectrum yet"
    assert_equal({ "before" => [0] * 8, "after" => [0, 0, 0, 0, 1, 0, 0, 0] }, b["tone"], "a tone: its band only")
    assert_equal [1] * 8, b["even"]["after"]
    assert_equal [1] * 64, b["many"]["after"]
    assert_equal [0] * 8, b["hushed"]["after"], "silence: exactly 0"

    reacts = r["reacts"]
    assert_equal %w[0 1 2 3 4 5], reacts["ids"], "a react's number is its part id"
    assert_equal({ "click" => true, "hover" => true, "key" => true, "beat" => true, "mouse" => true, "mic" => true, "music" => true,
                   "sound" => true }, reacts["has"])
    assert reacts["same"], "the painter's list itself"
    assert_nil reacts["none"], "no reacts: nothing to drive"

    k = r["hand"]["knobsOnly"]
    assert_equal({ "knobs" => 1, "on" => true, "buttons" => false, "hidden" => true }, k["only"], "controls: false, knobs: true: the sliders, no buttons")
    assert_equal({ "knobs" => 0, "on" => false, "buttons" => false, "hidden" => true }, k["off"], "controls: false alone: nothing, as before")
    assert_equal({ "knobs" => 1, "on" => true, "buttons" => true, "hidden" => false }, k["on"], "controls: true ignores knobs")
    assert_equal k["on"], k["plain"]
    assert_in_delta 0.4, k["moved"], 0.01, "the knob sets the value the picture reads"
    assert_in_delta 0.9, k["again"], 0.01

    song = r["song"]
    beat = { "id" => "s1", "src" => "assets/beat.wav", "volume" => 0.5 }
    assert_equal beat, song["today"], "no option: the reel's own song, as before"
    assert_equal beat.merge("src" => "https://page.test/assets/beat.wav"), song["url"], "the URL the page's function returns plays"
    assert_equal ["assets/beat.wav"], song["urlCalls"], "the function is given the checked src"
    assert_nil song["null"], "null: no sound"
    assert_nil song["empty"]
    assert_nil song["noSong"]
    assert_equal 1, song["noSongCalls"], "a reel without a song never asks"
    assert_nil song["refused"], "a reel check.js refused plays nothing"
    assert_empty song["refusedCalls"], "and the function never sees it"
    assert_equal beat.merge("src" => "x.wav"), song["svg"], "an SVG reel's song goes through the function too (the playground's renderer: :svg)"
    assert_equal ["assets/beat.wav"], song["svgCalls"]
    assert_nil song["muted"], "sound: false stays silent"
    assert_empty song["mutedCalls"]
    assert_equal ["/p/assets/beat.wav", "/p/assets/other.wav"], song["switched"].map { _1["src"] }, "another song id switches to its URL"
  end

  # The live page itself in headless Chrome (test/web/stage-check.mjs --live)
  # with a moving Canvas reel: the flat view, the side view and the stage
  # window each draw every frame on their own page clock (DESIGN.md section 16,
  # 別ウィンドウと3D舞台). Skipped without node or Chrome. One run answers the
  # three tests below.
  def live_check
    path = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR)
    node = path.map { File.join(_1, "node") }.find { File.executable?(_1) }
    skip "node is not installed" unless node
    chrome = ENV["CHROME"] ? File.executable?(ENV["CHROME"]) : File.executable?("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome") ||
      %w[google-chrome google-chrome-stable chromium chromium-browser].any? { |n| path.any? { File.executable?(File.join(_1, n)) } }
    skip "Chrome is not installed (set CHROME=/path/to/chrome)" unless chrome
    self.class.live_answer ||= begin
      out, err, status = capture3_utf8(node, File.expand_path("web/stage-check.mjs", __dir__), "--live", WEB)
      skip "node cannot run the tool: #{err.lines.first}" if status.exitstatus == 2
      assert status.success?, err
      JSON.parse(out)
    end
  end

  class << self
    attr_accessor :live_answer
  end

  # node, when it and Chrome are installed; skips the test otherwise.
  def node_with_chrome
    path = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR)
    node = path.map { File.join(_1, "node") }.find { File.executable?(_1) }
    skip "node is not installed" unless node
    chrome = ENV["CHROME"] ? File.executable?(ENV["CHROME"]) : File.executable?("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome") ||
      %w[google-chrome google-chrome-stable chromium chromium-browser].any? { |n| path.any? { File.executable?(File.join(_1, n)) } }
    skip "Chrome is not installed (set CHROME=/path/to/chrome)" unless chrome
    node
  end

  # The windows' messages (DESIGN.md section 16, 窓どうしのメッセージ): every
  # type and its fields.
  MESSAGES = { "hello" => %w[type], "clock" => %w[type id origin paused hidden beat], "values" => %w[type id sliders mouse midi],
               "sound" => %w[type id mic music], "react" => %w[type id n plays hovers switches presses marks],
               "picture" => %w[type markup view], "bye" => %w[type id] }.freeze

  def test_the_live_view_side_view_and_stage_play_a_moving_canvas_reel
    r = live_check
    assert_nil r["failed"]
    assert_empty r["errors"]
    windows = r["flat"].merge(r["stage"].transform_keys { "stage #{_1}" }).merge("side" => r["side"], "alone" => r["alone"], "alone later" => r["alone"]["later"])
    windows.each do |name, w|
      next unless w.is_a?(Hash)
      assert_operator w["draws"], :>=, 10, "#{name}: drawn every frame"
      assert w["rising"], "#{name}: the clock rises"
      assert_in_delta 1, w["clock"], 0.1, "#{name}: one second a second"
    end
    %w[flat stage side alone].each { |w| assert r[w]["moves"], "#{w}: the pixels change" }
    flat = r["flat"]
    assert_equal [0, 0, 0, 0], flat["rest"]["max"], "at rest until something happens"
    assert_operator flat["click"]["last"][0], :>, 0.4, "a click on the click react starts it"
    assert_equal [0, 0], flat["key"]["last"].values_at(0, 1), "the click over after its 1 s"
    assert_operator flat["key"]["last"][2], :>, 0.4, "the key a"
    assert_operator flat["hover"]["last"][1], :>, 0.4, "the pointer over the hover react"
    assert_equal 0, flat["away"]["last"][1], "and away again"
    assert_in_delta 0.75, flat["away"]["last"][3], 0.01, "mouse_x across the view"
    again = flat["again"]
    assert_equal 1, again["prepared"], "the same reel again: checked and prepared again"
    assert_operator again["t"][0], :>, flat["away"]["t"][1], "its clock goes on"
    assert_operator again["first"][0], :>, 0.15, "the click goes on"
    assert_operator r["stage"]["again"]["t"][0], :>, r["stage"]["hover"]["t"][1]
    assert_operator r["side"]["view"][2], :>, 200, "the side view: drawn out to the window's edges"
    if r["wiring"]["native"]
      stage = r["stage"]
      assert_operator stage["click"]["last"][0], :>, 0.4, "the stage shows the click the live view got"
      assert_operator stage["key"]["last"][2], :>, 0.4, "and the key"
      assert_operator stage["hover"]["last"][1], :>, 0.4, "and the pointer over the hover react"
    else
      r["stage"].each { |k, w| assert_equal [0, 0, 0, 0], w["max"], "the stage: #{k}, nothing mirrored (no lead / follow yet)" if w.is_a?(Hash) }
    end
    assert_equal [0, 0, 0, 0], r["alone"]["max"], "the stage alone: its reacts rest under the pointer and keys"
    assert_equal [0, 0, 0, 0], r["alone"]["later"]["max"], "and its mouse_x is 0"
  end

  # The wiring of live.html: hello every 2 s, the live view leads for 5 s after
  # each, the stage hands everything to player.follow, bye when the live view
  # closes, the stage's player without controls, keys and sound, and a message
  # is one of the table's types, only a picture carrying long strings. It runs
  # on the player's own lead / follow once they are there (B1) and on a
  # stand-in kept in test/web/stage-check.mjs until then.
  def test_the_live_view_leads_and_the_stage_follows_over_the_channel
    w = live_check["wiring"]
    assert_operator w["hello"]["count"], :>=, 3, "hello when it opens, then every 2 s"
    assert_operator w["hello"]["first"], :<, 1500
    w["hello"]["gaps"].each { assert_includes 1500..2600, _1, "every 2 s" }
    assert_operator w["leads"]["flat"], :>=, w["hello"]["count"] - 1, "the live view leads at each hello"
    assert_equal 0, w["leads"]["stage"], "the stage never leads"
    assert_equal 0, w["follows"]["flat"], "the live view never follows"
    assert_operator w["follows"]["stage"], :>, 3, "the stage follows what it hears"
    assert_empty w["follows"]["stageTypes"] - %w[clock values sound react bye picture], "hello is not for the stage"
    assert_equal [{ "controls" => false, "keys" => false, "sound" => false }], w["mounts"]["stage"], "the stage's player: no buttons, keys or sound"
    assert_nil w["mounts"]["flat"][0]["controls"]
    assert_nil w["mounts"]["flat"][0]["keys"]
    assert_equal 0, w["stageInputs"], "no slider (no input at all) on the stage"
    w["seen"].each do |seen|
      seen.each do |type, s|
        assert MESSAGES.key?(type), "#{type.inspect} is a type of the table"
        assert_equal MESSAGES[type].sort, s["keys"].sort, "#{type}: its fields"
        assert s["ofObject"], "#{type}: a message is an object"
        assert_operator s["idLongest"], :<=, 32, "#{type}: an id of 32 characters or less"
        assert_empty s["long"], "#{type}: no long string" unless type == "picture"
      end
    end
    assert_equal %w[clock hello react values], (w["seen"][1].keys & %w[clock hello react values]).sort, "the stage heard the first answer of the live view"
    assert_operator w["within"]["sent"], :>=, 1, "1 s after a hello the live view still sends what changes (#{w["within"]["ms"]} ms)"
    assert_equal 0, w["after"]["sent"], "5 s after the last hello it sends nothing (#{w["after"]["ms"]} ms)"
    assert_equal 0, w["alone"]["sent"], "no stage window: nothing is sent"
    assert_operator w["aloneHello"], :>=, 1, "a stage with no live view says hello"
    assert_equal 0, w["aloneFollows"], "and hears nobody"

    c = w["closing"]
    assert_equal 1, c["ids"].size, "one live view: one id on every message"
    assert_equal c["ids"], c["bye"], "bye carries that id when the live view closes"
    assert_equal c["heard"], c["followed"], "every message but hello went to player.follow"
    [c["stage"], c["later"]].each do |s|
      assert_operator s["draws"], :>=, 40, "the stage goes on after the live view closed"
      assert s["rising"]
      assert_in_delta 1, s["clock"], 0.1
    end
  end

  # What needs the player's lead / follow (B1) and check.js's fields for values
  # (B2) both merged: the hand-written reel with a slider, a toggle, a click and
  # a hover, on the live view with its stage window. Until then stage-check.mjs
  # says ready: false and this test is skipped, not passed.
  def test_the_stage_follows_the_live_views_hands_and_pause
    b = live_check["b3"]
    skip "waiting for player.lead / follow (B1) and the stage-3 fields in check.js (B2)" unless b["ready"]
    %w[sliders slider arrows click\ and\ hover pause no\ controls recording pixels resume two\ controllers closing].each { assert_nil b[_1]["failed"], "#{_1}: #{b[_1]["failed"]}" }

    assert_equal 1, b["sliders"]["flat"].size, "one slider on the live view"
    assert_match(/size/, b["sliders"]["flat"][0].values_at("label", "text").join, "named size")
    assert_equal [], b["sliders"]["stage"], "none on the stage"
    assert_equal 0, b["sliders"]["stageInputs"]
    assert_in_delta 0.8, b["slider"]["flat"], 0.05
    assert_in_delta 0.8, b["slider"]["stage"], 0.05, "the slider reaches the stage"
    assert_operator b["arrows"]["moved"], :>, 0.5, "an arrow moves the slider"
    assert_operator b["arrows"]["toggleFlat"], :>, 0, "1 starts the toggle's react (the key goes to the player)"
    assert_operator b["arrows"]["toggleStage"], :>, 0, "and the stage shows it"
    assert_operator b["click and hover"]["click"].min, :>, 0.4, "a click on the live view reaches the stage"
    assert_operator b["click and hover"]["hover"].min, :>, 0.4, "and the pointer over the hover react"

    p = b["pause"]
    assert_operator p["flat"][0], :<=, 2, "P stops the live view's picture"
    # The stage stops when the paused clock reaches it (a frame or two later), then draws once as it is; going on, it would draw about 40.
    assert_operator p["stage"][0], :<=, 4, "and the stage's"
    assert p["badge"], "the live view says it is paused"
    refute p["stageBadge"], "the stage does not"
    assert_operator p["meterAdds"], :>, 0, "L brings the meter to the live view"
    assert_equal p["stageNodes"][0], p["stageNodes"][1], "and none of it to the stage's page"
    assert_operator p["resumed"].min, :>=, 20, "P again: both move"
    nc = b["no controls"]
    assert_operator nc["sliders"], :>=, 1, "controls: false: the mouse brings the slider"
    assert_equal 0, nc["buttons"], "and no button"
    assert_operator nc["buttonsWithControls"], :>=, 1, "(with controls the buttons do come)"
    assert_equal 0, nc["stageButtons"], "the stage shows neither"
    assert_operator b["recording"]["detached"], :>, 0, "the recording is drawn on a canvas that is not on the page, so no slider, meter or badge is in it"

    px = b["pixels"]
    assert_equal px["size"][0], px["size"][1], "the same size"
    assert px["same"], "paused: the canvases match in pixels"
    assert px["later"], "and 2 s later"
    # The stage's hello (every 2 s) is answered in three messages (clock, values, react), and the
    # stage draws the same picture again after them: once, or once each when a slow machine shows a
    # frame between two of them. Going on, it would draw about 30.
    assert_operator px["draws"][0], :<=, 3, "paused: the stage draws only at a hello"
    assert_operator px["draws"][1], :<=, 1, "paused: the live view draws nothing"
    rs = b["resume"]
    rs["from"].each { assert_includes 0..0.5, _1, "the clock goes on from where it stopped" }
    assert_equal [true, true], rs["rising"]
    rs["clock"].each { assert_in_delta 1, _1, 0.1 }
    rs["step"].each { assert_operator _1, :<, 0.1, "no jump" }
    assert_operator rs["together"], :<, 0.1, "the two windows show the same moment"
    assert_in_delta 0.9, b["two controllers"]["first"], 0.05, "with two live views the stage stays with the first"
    assert_in_delta 0.9, b["two controllers"]["later"], 0.05
    assert b["closing"]["stage"]["rising"]
    assert_in_delta 1, b["closing"]["stage"]["clock"], 0.1, "both closed: the stage goes on"
  end

  # P while the sound moves every frame (found in stage 5's rehearsal, row 7):
  # the live view goes on drawing with the sound of the frame on screen and its
  # stage gets that sound, so the two canvases match in pixels (DESIGN.md
  # section 16, D14 and ③ の細部); a slider still moves both, nothing else does.
  def test_paused_with_the_sound_moving_the_stage_matches_the_live_view
    b = live_check["b3"]
    skip "waiting for player.lead / follow (B1) and the stage-3 fields in check.js (B2)" unless b["ready"]
    s = b["paused sound"]
    assert_nil s["failed"]
    assert_operator s["volumes"], :>=, 3, "before P the music's volume moves from frame to frame"
    assert_equal s["size"][0], s["size"][1], "the same size"
    stage, live = s["drives"]
    assert_equal live, stage, "paused: the stage draws the values the live view drew"
    assert s["same"], "paused: the canvases match in pixels"
    stage, live = s["slid"]["drives"]
    assert_equal live, stage, "a slider while paused reaches the stage"
    assert_in_delta 0.6, live[3], 1e-9
    assert_equal s["drives"][1][0, 3], live[0, 3], "the sound's values stay as they were"
    assert s["slid"]["moved"], "the slider moves the picture"
    assert s["slid"]["same"], "and the canvases still match"
    assert s["later"], "1.5 s on, the sound still moving: nothing changes"
  end

  # Stage 4 (DESIGN.md section 16, ④ の細部): the live view and its stage
  # window load /web/screen.js with the first reel that has a screen, once,
  # and draw with its effects from then on, the picture painted on a canvas
  # off the page; before it, and for a reel without one after it, the picture
  # as it is, on the page's canvas. ([requests, typeof AsobiScreen] per window.)
  def test_the_live_view_loads_the_screen_effects_only_for_a_reel_with_a_screen
    r = live_check
    assert_nil r["failed"]
    s = r["screen"]
    assert_equal [[0, "undefined"]] * 2, s["without"].values_at("flat", "stage"), "no screen: no screen.js, on the live view nor the stage"
    assert_equal [[1, "object"]] * 2, s["with"].values_at("flat", "stage"), "a reel with a screen brings it to both"
    assert_equal [[1, "object"]] * 2, s["again"].values_at("flat", "stage"), "once: the next reel with a screen asks for nothing"
    # (draws in half a second: a few at least, also where WebGL is SwiftShader's, slow)
    s["with"]["draws"].each do |n, off|
      assert_operator n, :>=, 3, "it goes on drawing"
      assert_equal s["with"]["ok"] ? n : 0, off, s["with"]["ok"] ? "every draw on the canvas off the page" : "no WebGL: the picture as it is"
    end
    (s["without"]["draws"] + s["after"]["draws"]).each do |n, off|
      assert_operator n, :>=, 3
      assert_equal 0, off, "without a screen: on the page's canvas"
    end
  end

  # A saved page with screen effects (DESIGN.md section 16, ④ の細部), opened
  # from the disk in headless Chrome (test/web/stage-check.mjs --looks) on a
  # Retina-like screen (a canvas of 3024 x 1964): the same picture without
  # them has no screen.js and is painted at the canvas's size; with them, at
  # most at 1920 x 1080's pixel count, in the canvas's proportions, and drawn
  # up over the canvas with the effects, its colours otherwise. A click finds
  # the part under it either way. Without WebGL, the picture as it is and a
  # note. Skipped without node or Chrome.
  def test_a_saved_page_draws_its_screen_effects
    node = node_with_chrome
    picture = [Asobi.circle(60).colored(:deeppink),
               Asobi.square(30).colored(:gold).pulse(to: 2).when_clicked.move(right: 70, down: 40)].to_art
    plain = File.join(@dir, "plain.html")
    fx = File.join(@dir, "effects.html")
    picture.save(plain, on: :black, renderer: :canvas)
    picture.save(fx, on: :black, renderer: :canvas, crt: true, chromatic: 0.35)
    # each page at W x H CSS pixels and a scale, clicked where the first shows gold
    looks = lambda do |width, height, scale, *files|
      out, err, status = capture3_utf8(node, File.expand_path("web/stage-check.mjs", __dir__), "--looks", width, height, scale, "255,215,0", *files)
      skip "node cannot run the tool: #{err.lines.first}" if status.exitstatus == 2
      assert status.success?, err
      got = JSON.parse(out)
      assert_nil got["failed"]
      assert_empty got["errors"]
      got["looks"]
    end
    pink = [255, 20, 147]
    without, with = looks.call("1512", "982", "2", plain, fx)
    assert_equal [[3024, 1964]] * 2, [without["canvas"], with["canvas"]]
    assert_equal ["undefined", "", [3024, 1964], pink, 1], without.values_at("screen", "note", "painted", "mean", "colours"),
                 "no effects: no screen.js, the picture as it is at the canvas's size"
    assert_operator without["clicked"], :>, 0, "a click on the gold square starts it"
    nogl, = looks.call("800", "600", "1", "--no-webgl", fx)
    assert_equal ["object", false, [800, 600], pink], nogl.values_at("screen", "ok", "painted", "mean"), "no WebGL: the picture as it is"
    assert_match(/WebGL/, nogl["note"], "and a note")
    assert_operator nogl["clicked"], :>, 0
    assert_equal "object", with["screen"]
    skip "this Chrome has no WebGL" unless with["ok"]
    assert_equal "", with["note"]
    w, h = with["painted"]
    assert_operator w * h, :<=, 1920 * 1080, "painted at 1920 x 1080's pixel count at most"
    assert_operator w * h, :>, 1920 * 1080 * 0.99, "and no fewer"
    assert_in_delta 3024.0 / 1964, w.fdiv(h), 0.002, "in the canvas's proportions"
    assert_operator with["colours"], :>, 1, "the effects' lines in the pink"
    assert_operator with["mean"].zip(pink).sum { |a, b| (a - b).abs }, :>, 20, "its colours otherwise"
    assert_operator with["clicked"], :>, 0, "a click finds the gold square through the smaller picture"
  end

  # The rehearsal sketch of DESIGN.md section 16 (③), saved as .html and
  # opened from the disk in headless Chrome (test/web/stage-check.mjs
  # --saved): its slider shows, named as in the sketch, and moving it (set,
  # or clicked on its track) moves the hot pink circle it turns, and nothing
  # else. The circle's area follows pulse(to: 3): (2 - cos(pi v))^2 times its
  # area at rest. Skipped without node or Chrome.
  def test_a_saved_page_shows_its_slider_and_the_slider_moves_its_part
    path = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR)
    node = path.map { File.join(_1, "node") }.find { File.executable?(_1) }
    skip "node is not installed" unless node
    chrome = ENV["CHROME"] ? File.executable?(ENV["CHROME"]) : File.executable?("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome") ||
      %w[google-chrome google-chrome-stable chromium chromium-browser].any? { |n| path.any? { File.executable?(File.join(_1, n)) } }
    skip "Chrome is not installed (set CHROME=/path/to/chrome)" unless chrome
    size = Asobi.by(:slider, :size)
    picture = [Asobi.star(radius: 40).colored(:white).spin(every: 4).when_pressed("1", toggle: true),
               Asobi.circle(20).colored(:hotpink).pulse(to: 3).by(size),
               Asobi.circle(10).colored(:gold).pulse(to: 2).by(Asobi.on_beat),
               Asobi.star(radius: 30).colored(:cyan).fade(from: 0, to: 1).by(Asobi.when_pressed("2", toggle: true)),
               Asobi.square(20).colored(:white).spin.when_clicked(toggle: true)].to_art
    file = File.join(@dir, "rehearsal.html")
    picture.save(file, on: :black, renderer: :canvas)
    reacts = File.read(file, encoding: "UTF-8").scan(/\["react",(\{[^}]*\})/).map { JSON.parse(_1[0]) }
    knob = reacts.index { _1["slider"] == "size" }
    assert_equal 1, knob, "the second react, depth first"
    out, err, status = capture3_utf8(node, File.expand_path("web/stage-check.mjs", __dir__), "--saved", file, "255,105,180")
    skip "node cannot run the tool: #{err.lines.first}" if status.exitstatus == 2
    assert status.success?, err
    got = JSON.parse(out)
    assert_nil got["failed"]
    assert_empty got["errors"]
    assert_equal [{ "label" => "size", "text" => "size", "max" => "1", "step" => "any", "value" => "0" }],
                 got["sliders"].map { _1.except("min") }, "one slider, named as in the sketch, at 0"
    assert got["hidden"], "out of the way until the mouse moves"
    assert got["shown"], "the mouse brings it"
    rest = got["steps"][0]["area"]
    assert_operator rest, :>, 1000, "the circle at rest"
    (got["steps"] + [got["click"]]).each do |step|
      v = step["slider"]
      assert_in_delta step["value"], v, 1e-9 unless step["value"] == "click"
      assert_equal [0] * reacts.size, step["drive"].each_with_index.map { |d, i| i == knob ? 0 : d }, "only the slider's part is driven"
      assert_in_delta v, step["drive"][knob], 1e-9, "the painter gets the slider's place"
      assert_in_delta (2 - Math.cos(Math::PI * v))**2, step["area"].fdiv(rest), 0.05 * (2 - Math.cos(Math::PI * v))**2, "at #{v}"
    end
    assert_operator got["click"]["slider"], :>, 0.6, "a click on the track's three quarters moves it there"
  end

  # ---- OSC (DESIGN.md section 17): heard over UDP, passed on as "osc" events ----

  # A reel as the Ruby side makes it for a sketch that uses these OSC
  # addresses (by(:osc, "/bass"), on_osc("/kick")).
  def osc_reel(*addresses)
    { "asobi" => "canvas", "v" => 1, "values" => { "osc" => addresses }, "code" => "show it", "error" => nil }
  end

  # A server on free ports (OSC too); what it says is in @said.
  def osc_server(**options)
    @said = StringIO.new
    @server = Asobi::Live::Server.new(port: 0, osc_port: 0, out: @said, **options)
  end

  def send_osc(bytes, port = @server.osc.port, host: "127.0.0.1")
    udp = UDPSocket.new(host.include?(":") ? Socket::AF_INET6 : Socket::AF_INET)
    udp.send(bytes, 0, host, port)
  ensure
    udp&.close
  end

  # A UDP socket that holds this port (0: any free one). Fails when it is
  # taken, so it also tells that a port is free.
  def udp_on(host, port = 0)
    udp = UDPSocket.new(host.include?(":") ? Socket::AF_INET6 : Socket::AF_INET)
    udp.bind(host, port)
    udp
  rescue StandardError
    udp&.close
    raise
  end

  # For the tests that send over IPv6: some machines have no ::1.
  def needs_ipv6
    udp_on("::1").close
  rescue SocketError, SystemCallError
    skip "this machine has no ::1"
  end

  # An OSCIn on ::1 too. The port it gets over IPv4 may be somebody else's
  # there (another test at the same time), so it tries a few.
  def osc_on_both(**ways, &deliver)
    5.times do
      osc = Asobi::Live::OSCIn.new(port: 0, **ways, &deliver)
      return osc if osc_hosts(osc).size == 2

      osc.stop
    end
    flunk "no port that is free over IPv4 and on ::1"
  end

  # Where an OSCIn listens, IPv4 first.
  def osc_hosts(osc) = osc.instance_variable_get(:@sockets).map { _1.local_address.ip_address }

  # An OSCIn that fails with this error where it would open ::1.
  def osc_without_ipv6(error)
    Class.new(Asobi::Live::OSCIn) do
      define_method(:bound) do |family, host, port|
        raise error if host == "::1"

        super(family, host, port)
      end
      private :bound
    end
  end

  # A raw socket on /events that tells the events apart: next_event answers
  # [name, data] (the name is nil for a reel, "osc" for OSC); quiet? is
  # true when nothing comes for a while. A message that came just now, and
  # no other, says when ("t"): taken out of the data, for +at+ to answer.
  def named_events
    socket = TCPSocket.new("127.0.0.1", @server.port)
    socket.write "GET /events HTTP/1.1\r\nHost: 127.0.0.1:#{@server.port}\r\nAccept: text/event-stream\r\n\r\n"
    Timeout.timeout(5) { assert_match(%r{\AHTTP/1.1 200}, socket.gets) }
    Timeout.timeout(5) { loop { break if socket.gets.strip.empty? } } # headers
    (@sockets ||= []) << socket
    stream = Object.new
    stream.define_singleton_method(:next_event) do |seconds = 3|
      Timeout.timeout(seconds) do
        name = nil
        loop do
          line = socket.gets
          raise EOFError, "stream closed" if line.nil?

          name = line.chomp.delete_prefix("event: ") if line.start_with?("event: ")
          next unless line.start_with?("data: ")

          data = JSON.parse(line.chomp.delete_prefix("data: "))
          @at = data.delete("t")
          raise "a time at the wrong place: #{line}" if @at.nil? == (name == "osc" && data.key?("a") && !data.key?("was"))

          return [name, data]
        end
      end
    end
    stream.define_singleton_method(:at) { @at }
    stream.define_singleton_method(:quiet?) do |seconds = 0.4|
      next_event(seconds)
      false
    rescue Timeout::Error
      true
    end
    stream
  end

  def test_osc_reaches_every_tab_as_an_osc_event
    osc_server
    tab = named_events
    @server.push(osc_reel("/bass", "/kick"))
    name, reel = tab.next_event
    assert_nil name, "the picture still comes as plain data"
    assert_equal ["/bass", "/kick"], reel["values"]["osc"]
    port = @server.osc.port
    assert_equal ["osc", { "on" => port }], tab.next_event, "the tabs hear that OSC is open"
    before = Time.now.to_f
    send_osc(osc_message("/bass", "f", f32(0.62)))
    assert_equal ["osc", { "a" => "/bass", "v" => 0.62 }], tab.next_event
    assert_includes before.round(3)..Time.now.to_f.round(3), tab.at, "when it came, to the ms, for the beat"
    send_osc(osc_message("/kick"))
    assert_equal ["osc", { "a" => "/kick" }], tab.next_event
    send_osc(bundle(1, osc_message("/kick", "i", i32(3)), osc_message("/bass", "T")))
    assert_equal ["osc", { "a" => "/kick", "v" => 3.0 }], tab.next_event
    assert_equal ["osc", { "a" => "/bass", "v" => 1.0 }], tab.next_event
    assert_equal "127.0.0.1", @server.osc.host
    assert_equal [%(asobi: listening for OSC at 127.0.0.1:#{port} (/bass /kick). From Sonic Pi:  use_osc "127.0.0.1", #{port})],
                 @said.string.lines.map(&:chomp)
  end

  def test_osc_events_on_the_wire
    osc_server
    @server.push(osc_reel("/bass"))
    socket = TCPSocket.new("127.0.0.1", @server.port)
    @sockets = [socket]
    socket.write "GET /events HTTP/1.1\r\nHost: 127.0.0.1:#{@server.port}\r\n\r\n"
    port = @server.osc.port
    seen = +""
    Timeout.timeout(5) { seen << socket.readpartial(65_536) until seen.include?("{\"on\":#{port}}\n\n") }
    send_osc(osc_message("/bass", "f", f32(0.5)))
    Timeout.timeout(5) { seen << socket.readpartial(65_536) until seen.match?(%r{/bass.*\n\n}) }
    assert_includes seen, "\n\ndata: {\"asobi\":\"canvas\""
    assert_includes seen, "\n\nevent: osc\ndata: {\"on\":#{port}}\n\n"
    assert_match(/\n\nevent: osc\ndata: \{"a":"\/bass","v":0\.5,"t":\d{10}\.\d{1,3}\}\n\n/, seen)
  end

  def test_an_address_the_picture_does_not_use_is_not_passed_on_and_is_told_once
    osc_server
    @server.push(osc_reel("/bass"))
    tab = named_events
    2.times { tab.next_event } # the picture, OSC open
    2.times { send_osc(osc_message("/Bass", "f", f32(1))) }
    send_osc(osc_message("/bass", "f", f32(0.5)))
    assert_equal ["osc", { "a" => "/bass", "v" => 0.5 }], tab.next_event, "/Bass never comes"
    assert_equal 1, @said.string.scan("/Bass arrived").size
    assert_includes @said.string, "asobi: /Bass arrived, but this sketch doesn't use it (it uses /bass)"

    @server.push(osc_reel("/kick")) # the addresses change: told again
    tab.next_event
    send_osc(osc_message("/Bass"))
    send_osc(osc_message("/bass"))
    send_osc(osc_message("/kick"))
    assert_equal ["osc", { "a" => "/kick" }], tab.next_event, "/bass is no longer used either"
    assert_equal 2, @said.string.scan("/Bass arrived").size
    assert_includes @said.string, "asobi: /bass arrived, but this sketch doesn't use it (it uses /kick)"
  end

  def test_a_flood_of_unused_addresses_is_told_only_so_far
    osc_server
    @server.push(osc_reel("/bass"))
    tab = named_events
    2.times { tab.next_event }
    send_osc(bundle(1, *Array.new(100) { osc_message("/other#{_1}") }))
    send_osc(osc_message("/bass"))
    assert_equal ["osc", { "a" => "/bass" }], tab.next_event
    assert_equal Asobi::Live::TELL_UNUSED, @said.string.scan("arrived").size
  end

  def test_a_new_tab_hears_the_last_numbers_again
    osc_server
    @server.push(osc_reel("/bass", "/kick", "/x"))
    port = @server.osc.port
    one = named_events
    2.times { one.next_event }
    send_osc(osc_message("/bass", "f", f32(0.25)))
    send_osc(osc_message("/kick"))
    send_osc(osc_message("/x", "i", i32(7)))
    send_osc(osc_message("/bass", "f", f32(0.75)))
    4.times { one.next_event }

    two = named_events
    assert_nil two.next_event[0], "the picture first"
    assert_equal ["osc", { "on" => port }], two.next_event
    assert_equal ["osc", { "a" => "/bass", "v" => 0.75, "was" => 1 }], two.next_event
    assert_equal ["osc", { "a" => "/x", "v" => 7.0, "was" => 1 }], two.next_event
    assert two.quiet?, "nothing for /kick, which brought no number"

    @server.push(osc_reel("/x")) # a save that no longer uses /bass forgets its number
    @server.push(Asobi::Reel.error("broken", code: "show it")) # a mistake changes nothing
    three = named_events
    assert_nil three.next_event[0]
    assert_equal "broken", three.next_event[1]["error"]
    assert_equal ["osc", { "on" => port }], three.next_event
    assert_equal ["osc", { "a" => "/x", "v" => 7.0, "was" => 1 }], three.next_event
    assert three.quiet?
  end

  # A first look does not know the addresses of a motion's later frames, and the
  # tabs may not show it at all (player.js holds it back): it forgets no number.
  # Until 0.5.3 it did, so a tab opened after such a save showed 0, the others not.
  def test_a_first_look_forgets_no_number
    Asobi::Reel.default_renderer = :canvas
    first_look = Asobi::Sketch.run("show circle(5).animate(2) { |c, t| t < 0.5 ? c : c.pulse.by(:osc, \"/x\") }\n", preview: true)
    whole = Asobi::Sketch.finish
    assert_equal [true, [], ["/x"]], [first_look["pending"], *[first_look, whole].map { Asobi::Live.osc_addresses(_1) }]
    osc_server
    @server.push(whole)
    tab = named_events
    2.times { tab.next_event }
    send_osc(osc_message("/x", "f", f32(0.5)))
    tab.next_event
    @server.push(first_look) # saved again
    @server.push(whole)
    tab = named_events
    tab.next_event
    assert_equal ["osc", { "on" => @server.osc.port }], tab.next_event
    assert_equal ["osc", { "a" => "/x", "v" => 0.5, "was" => 1 }], tab.next_event

    [osc_reel("/y"), whole].each { @server.push(_1) } # gone and back: from 0
    tab = named_events
    2.times { tab.next_event }
    assert tab.quiet?
  end

  def test_a_mistake_keeps_the_addresses_of_the_last_picture
    osc_server
    @server.push(osc_reel("/bass"))
    @server.push(Asobi::Reel.error("broken", code: "show it"))
    tab = named_events
    assert_nil tab.next_event[1]["error"], "the last good picture"
    assert_equal "broken", tab.next_event[1]["error"]
    assert_equal "osc", tab.next_event[0]
    send_osc(osc_message("/bass", "f", f32(0.5)))
    assert_equal ["osc", { "a" => "/bass", "v" => 0.5 }], tab.next_event
  end

  def test_a_busy_osc_port_is_told_and_the_picture_still_plays
    holder = UDPSocket.new
    holder.bind("127.0.0.1", 0)
    busy = holder.addr[1]
    @said = StringIO.new
    @server = Asobi::Live::Server.new(port: 0, osc_port: busy, out: @said)
    tab = named_events
    @server.push(osc_reel("/bass"))
    assert_equal "show it", tab.next_event[1]["code"]
    assert tab.quiet?, "no OSC open"
    assert_nil @server.osc
    assert_equal ["asobi: couldn't listen for OSC on port #{busy} (another program may be using it). The picture plays on. " \
                  "Pick another number, and send to that number too, like:  asobi --osc #{busy + 1}"],
                 @said.string.lines.map(&:chomp)
    @server.push(osc_reel("/bass"))
    assert_equal 1, @said.string.lines.size, "said once"

    holder.close # the other program has gone: the next save opens it, at the same number
    @server.push(osc_reel("/bass"))
    assert_equal busy, @server.osc.port
    assert_includes @said.string.lines.last, "listening for OSC at 127.0.0.1:#{busy}"
  ensure
    holder&.close unless holder&.closed?
  end

  def test_what_osc_says_in_japanese
    in_language(:ja) do
      holder = UDPSocket.new
      holder.bind("127.0.0.1", 0)
      busy = holder.addr[1]
      said = StringIO.new
      server = Asobi::Live::Server.new(port: 0, osc_port: busy, out: said)
      server.push(osc_reel("/bass"))
      assert_includes said.string, "ポート #{busy} で OSC を待てませんでした"
      assert_includes said.string, "例：asobi --osc #{busy + 1}"
      server.stop

      osc_server
      @server.push(osc_reel("/bass", "/kick"))
      port = @server.osc.port
      send_osc(osc_message("/Bass"))
      Timeout.timeout(5) { sleep 0.01 until @said.string.lines.size == 2 }
      @server.push(Asobi::Reel.of(Asobi.circle(radius: 2)))
      send_osc(osc_message("/snare"))
      Timeout.timeout(5) { sleep 0.01 until @said.string.lines.size == 3 }
      assert_equal [%(asobi: OSC を 127.0.0.1:#{port} で待っています（/bass /kick）。Sonic Pi なら use_osc "127.0.0.1", #{port}),
                    "asobi: /Bass が届きましたが、このスケッチは使っていません（使っているのは /bass /kick）",
                    "asobi: /snare が届きましたが、いまのスケッチは OSC を使っていません"],
                   @said.string.lines.map(&:chomp)
    ensure
      server&.stop
      holder&.close
    end
  end

  def test_a_timed_bundle_waits_for_its_time
    osc_server
    @server.push(osc_reel("/kick", "/snare", "/bass"))
    tab = named_events
    2.times { tab.next_event }
    sent = Time.now.to_f
    send_osc(bundle(ntp(sent + 0.5), osc_message("/kick")))
    send_osc(bundle(ntp(sent + 0.3), osc_message("/snare")))
    send_osc(osc_message("/bass", "f", f32(0.5)))
    assert_equal ["osc", { "a" => "/bass", "v" => 0.5 }], tab.next_event, "at once, before the timed ones"
    assert_equal ["osc", { "a" => "/snare" }], tab.next_event
    assert_operator Time.now.to_f - sent, :>=, 0.28
    assert_in_delta sent + 0.3, tab.at, 0.002, "its time, as the bundle says"
    assert_equal ["osc", { "a" => "/kick" }], tab.next_event
    assert_in_delta sent + 0.5, tab.at, 0.002
    waited = Time.now.to_f - sent
    assert_operator waited, :>=, 0.48
    assert_operator waited, :<, 1.5
  end

  def test_a_sketch_that_uses_no_osc_never_opens_it
    osc_server
    tab = named_events
    @server.push(Asobi::Reel.of(Asobi.circle(radius: 2)))
    @server.push(Asobi::Reel.error("broken", code: "x"))
    @server.push(osc_reel("/bass").merge("error" => "broken")) # a mistake never opens it
    @server.push(osc_reel) # nor no addresses
    4.times { tab.next_event }
    assert tab.quiet?
    assert_nil @server.osc
    assert_empty @said.string
  end

  def test_osc_stays_open_until_the_server_stops
    osc_server
    @server.push(osc_reel("/bass"))
    osc = @server.osc
    port = osc.port
    @server.push(Asobi::Reel.of(Asobi.circle(radius: 2)))
    assert_same osc, @server.osc
    tab = named_events
    tab.next_event
    assert_equal ["osc", { "on" => port }], tab.next_event
    send_osc(osc_message("/bass", "f", f32(1)))
    assert tab.quiet?, "the picture uses no OSC now"
    assert_includes @said.string, "asobi: /bass arrived, but this sketch uses no OSC now"
    @server.stop
    assert osc.stopped?
    again = UDPSocket.new
    again.bind("127.0.0.1", port) # the port is free again
  ensure
    again&.close
  end

  def test_osc_lan_listens_on_every_address
    osc_server(osc_lan: true)
    @server.push(osc_reel("/bass"))
    port = @server.osc.port
    assert_equal "0.0.0.0", @server.osc.host
    tab = named_events
    2.times { tab.next_event }
    send_osc(osc_message("/bass", "f", f32(0.5))) # this computer is on every address too
    assert_equal ["osc", { "a" => "/bass", "v" => 0.5 }], tab.next_event
    found = Asobi::Live.lan_addresses
    found.each { assert_match(/\A(10\.|172\.(1[6-9]|2\d|3[01])\.|192\.168\.)/, _1) }
    where = found.empty? ? "port #{port} of this computer (its address was not found" : "#{found.first}:#{port}"
    assert_includes @said.string, "asobi: listening for OSC from other devices too (/bass). Send it to #{where}"
  end

  # "localhost" is ::1 to some senders (Sonic Pi 5.1 on macOS), and they
  # try nothing else.
  def test_osc_sent_to_the_ipv6_loopback_arrives_too
    needs_ipv6
    osc_server
    @server.push(osc_reel("/bass"))
    assert_equal "127.0.0.1", @server.osc.host
    assert_equal ["127.0.0.1", "::1"], osc_hosts(@server.osc)
    tab = named_events
    2.times { tab.next_event }
    send_osc(osc_message("/bass", "f", f32(0.25)), host: "::1")
    assert_equal ["osc", { "a" => "/bass", "v" => 0.25 }], tab.next_event
    send_osc(osc_message("/bass", "f", f32(0.75)))
    assert_equal ["osc", { "a" => "/bass", "v" => 0.75 }], tab.next_event
    send_osc(bundle(ntp(Time.now.to_f + 0.2), osc_message("/bass", "f", f32(0.5))), host: "::1")
    assert_equal ["osc", { "a" => "/bass", "v" => 0.5 }], tab.next_event, "a timed one too"
  end

  # --osc-lan opens IPv4 to the network, never IPv6 ("::").
  def test_osc_lan_keeps_ipv6_to_this_computer
    needs_ipv6
    got = Queue.new
    osc = osc_on_both(lan: true) { got << _1.address }
    assert_equal ["0.0.0.0", "::1"], osc_hosts(osc)
    ["::1", "127.0.0.1"].each do |host|
      send_osc(osc_message("/from#{host.delete(":")}"), osc.port, host:)
      assert_equal "/from#{host.delete(":")}", Timeout.timeout(5) { got.pop }
    end
  ensure
    osc&.stop
  end

  def test_a_taken_ipv6_port_leaves_osc_on_ipv4
    needs_ipv6
    holder = udp_on("::1")
    got = Queue.new
    osc = Asobi::Live::OSCIn.new(port: holder.addr[1]) { got << _1.address }
    assert_equal holder.addr[1], osc.port
    assert_equal ["127.0.0.1"], osc_hosts(osc)
    send_osc(osc_message("/kick"), osc.port)
    assert_equal "/kick", Timeout.timeout(5) { got.pop }
    osc.stop
    assert osc.stopped?
    udp_on("127.0.0.1", osc.port).close # free again
  ensure
    osc&.stop
    holder&.close
  end

  def test_osc_without_ipv6_on_the_machine
    [Errno::EAFNOSUPPORT, Errno::EADDRNOTAVAIL, SocketError].each do |error|
      got = Queue.new
      osc = osc_without_ipv6(error).new(port: 0) { got << _1.address }
      assert_equal ["127.0.0.1"], osc_hosts(osc), error.name
      send_osc(osc_message("/kick"), osc.port)
      assert_equal "/kick", Timeout.timeout(5) { got.pop }, error.name
      osc.stop
      udp_on("127.0.0.1", osc.port).close # free again
    ensure
      osc&.stop
    end
  end

  def test_osc_that_cannot_start_leaves_no_port_open
    holder = udp_on("127.0.0.1")
    port = holder.addr[1]
    assert_raises(Errno::EADDRINUSE) { Asobi::Live::OSCIn.new(port:) { flunk "never opened" } }
    holder.close

    # something else goes wrong once IPv4 is open
    assert_raises(ThreadError) { osc_without_ipv6(ThreadError).new(port:) { flunk "never opened" } }
    udp_on("127.0.0.1", port).close # free again
  ensure
    holder&.close
  end

  def test_both_osc_ports_are_free_after_stop
    needs_ipv6
    osc = osc_on_both { flunk "nothing is sent" }
    ["127.0.0.1", "::1"].each { |host| assert_raises(Errno::EADDRINUSE) { udp_on(host, osc.port) } }
    osc.stop
    osc.stop # twice is fine
    ["127.0.0.1", "::1"].each { |host| udp_on(host, osc.port).close }
    refute osc.instance_variable_get(:@threads).any?(&:alive?), "no thread stays"
  ensure
    osc&.stop
  end

  def test_osc_lan_says_when_this_computer_has_no_address
    live = Asobi::Live.singleton_class
    live.alias_method(:real_lan_addresses, :lan_addresses)
    live.define_method(:lan_addresses) { [] }
    osc_server(osc_lan: true)
    @server.push(osc_reel("/bass"))
    port = @server.osc.port
    assert_includes @said.string, "Send it to port #{port} of this computer (its address was not found: is it on a network?)"
    in_language(:ja) { assert_includes Asobi::Say.text(:osc_no_address, port:), "住所が見つかりません" }
  ensure
    live.alias_method(:lan_addresses, :real_lan_addresses)
    live.remove_method(:real_lan_addresses)
  end

  def test_run_and_start_take_the_osc_port_and_lan
    write "show circle\n"
    start_run(osc_port: 0, osc_lan: true)
    @server.push(osc_reel("/bass"))
    assert_equal "0.0.0.0", @server.osc.host
    refute_equal Asobi::Live::DEFAULT_OSC_PORT, @server.osc.port

    said = StringIO.new
    irb = Asobi::Live.start(port: 0, open: false, osc_port: 0, out: said)
    irb.push(osc_reel("/kick"))
    assert_equal "127.0.0.1", irb.osc.host
    assert_includes said.string, "listening for OSC at 127.0.0.1:#{irb.osc.port} (/kick)"
  ensure
    irb&.stop
  end

  def test_run_says_its_own_line_first_then_osc
    write "show circle\n"
    out = StringIO.new
    ready = Queue.new
    @runner = Thread.new do
      Asobi::Live.run(@path, port: 0, open: false, out:, osc_port: 0, initial: osc_reel("/bass")) { |s| ready << s }
    end
    @server = Timeout.timeout(5) { ready.pop }
    lines = out.string.lines
    assert_equal 2, lines.size
    assert_includes lines[0], "Ctrl-C"
    assert_includes lines[1], "listening for OSC at 127.0.0.1:#{@server.osc.port} (/bass)"
  end

  # The whole way, as a show plays it: a sketch that uses OSC, run as the
  # asobi command runs it; its reel names the addresses (the scene's, then
  # the screen effects'), and OSC sent over UDP comes out on /events.
  def test_a_sketch_that_uses_osc_hears_it_end_to_end
    Asobi::Reel.default_renderer = :canvas # OSC plays in Canvas reels only (svg: :svg_values)
    write <<~RUBY
      bass = by(:osc, "/bass")
      show circle(10).pulse(to: 2).by(bass) + ring(20, 2).flash.on_osc("/kick"),
           glitch: on_osc("/kick"), crt: by(:osc, "/note", in: 0..127)
    RUBY
    start_run(osc_port: 0)
    tab = named_events
    reels = []
    loop do
      name, data = tab.next_event(10)
      break assert_equal({ "on" => @server.osc.port }, data) if name == "osc"

      reels << data
    end
    reel = reels.last
    assert_nil reel["error"]
    assert_equal ["/bass", "/kick", "/note"], reel["values"]["osc"]
    assert_equal({ "turn" => "value", "osc" => "/kick", "hit" => true }, reel["screen"]["glitch"])
    assert_equal({ "turn" => "value", "osc" => "/note", "lo" => 0, "hi" => 127 }, reel["screen"]["crt"])
    send_osc(osc_message("/note", "i", i32(64)))
    assert_equal ["osc", { "a" => "/note", "v" => 64.0 }], tab.next_event
    send_osc(bundle(1, osc_message("/kick"), osc_message("/bass", "f", f32(0.5))))
    assert_equal ["osc", { "a" => "/kick" }], tab.next_event
    assert_equal ["osc", { "a" => "/bass", "v" => 0.5 }], tab.next_event
  end

  def test_the_default_osc_port_is_next_to_the_live_view
    assert_equal 4568, Asobi::Live::DEFAULT_OSC_PORT
    %i[run start].each do |name|
      keys = Asobi::Live.method(name).parameters.map(&:last)
      assert_includes keys, :osc_port
      assert_includes keys, :osc_lan
    end
  end

  def test_only_good_addresses_are_used
    reel = osc_reel("/bass", "bass", "/a b", :"/sym", 5, "/bass", "/#{"x" * 64}", *Array.new(20) { "/n#{_1}" })
    used = Asobi::Live.osc_addresses(reel)
    assert_equal ["/bass", *Array.new(15) { "/n#{_1}" }], used
    assert used.frozen?
    assert_equal [], Asobi::Live.osc_addresses({ "values" => { "sliders" => ["size"] } })
    assert_equal [], Asobi::Live.osc_addresses({ "error" => "x" })
    assert_equal [], Asobi::Live.osc_addresses({ "values" => { "osc" => "/bass" } })
  end

  def test_at_most_2000_messages_a_second
    got = Queue.new
    osc = Asobi::Live::OSCIn.new(port: 0) { got << _1 }
    packet = bundle(1, *Array.new(250) { osc_message("/m", "i", i32(_1)) })
    10.times { send_osc(packet, osc.port) }
    Timeout.timeout(5) { sleep 0.01 until got.size >= 2_000 }
    sleep 0.3
    assert_equal 2_000, got.size
    assert_equal 0.0, got.pop.number
  ensure
    osc&.stop
  end

  # Half of them to each address: neither half is over the limit alone.
  def test_the_limit_of_messages_a_second_is_shared_by_both_addresses
    needs_ipv6
    got = Queue.new
    osc = Asobi::Live::OSCIn.new(port: 0) { got << _1 }
    packet = bundle(1, *Array.new(250) { osc_message("/m", "i", i32(_1)) })
    5.times { ["127.0.0.1", "::1"].each { |host| send_osc(packet, osc.port, host:) } }
    Timeout.timeout(5) { sleep 0.01 until got.size >= 2_000 }
    sleep 0.3
    assert_equal 2_000, got.size
  ensure
    osc&.stop
  end

  def test_at_most_10000_messages_wait_for_their_time
    osc = Asobi::Live::OSCIn.new(port: 0) { flunk "nothing is due" }
    later = Time.now.to_f + 1.9
    10_001.times { osc.send(:wait, Asobi::OSC::Message.new(address: "/k", number: nil, at: later)) }
    assert_equal 10_000, osc.instance_variable_get(:@waiting).size
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    osc.stop
    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 1, "stopping never waits for the time"
  ensure
    osc&.stop
  end
end
