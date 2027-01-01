# frozen_string_literal: true

require_relative "test_helper"
require "asobi/live"
require "json"
require "rbconfig"
require "socket"
require "stringio"
require "timeout"
require "tmpdir"

# Writing the sketch over the picture (0.6.0, DESIGN.md section 19): POST
# /code, the only thing in asobi that writes a file somebody else asked for,
# and what it writes runs as Ruby. Plain sockets here say what a browser
# would, or what it never would. The editor itself is in
# live_write_page_test.rb, in Chrome.
class LiveWriteTest < Minitest::Test
  WAS = "show circle(radius: 10)\n"
  CODE = "show star(5, 20) # 星\n"

  def setup
    super
    @browser = ENV["ASOBI_BROWSER"]
    ENV["ASOBI_BROWSER"] = "0"
    @dir = Dir.mktmpdir
    @path = File.join(@dir, "flower.rb")
    @out = StringIO.new
    File.binwrite(@path, WAS)
  end

  def teardown
    @server&.stop
    @runner&.join(5)
    @sockets&.each { _1.close unless _1.closed? }
    ENV["ASOBI_BROWSER"] = @browser
    FileUtils.remove_entry(@dir)
  end

  # A live view of @path that only answers: nothing watches the file.
  def server(sketch: @path) = @server = Asobi::Live::Server.new(port: 0, out: @out, sketch:)

  # Live.run, whole, in a thread.
  def start_run(**options)
    ready = Queue.new
    @runner = Thread.new { Asobi::Live.run(@path, port: 0, out: @out, **options) { ready << _1 } }
    @runner.report_on_exception = false
    @server = Timeout.timeout(10) { ready.pop }
  end

  def key(server = @server) = server.own_url[/#(\h{32})\z/, 1]
  def text = File.binread(@path).force_encoding(Encoding::UTF_8)

  # What our page posts, as its browser sends it. +headers+: others than
  # that (nil: left out); +body+: other bytes. Answers [status, body].
  def post(news = {}, headers = {}, to: @server, body: JSON.generate({ key: key(to), was: WAS, code: CODE }.merge(news)), path: "/code")
    here = "127.0.0.1:#{to.port}"
    lines = { "Host" => here, "Origin" => "http://#{here}", "Sec-Fetch-Site" => "same-origin",
              "Content-Type" => "application/json", "Content-Length" => body.bytesize }.merge(headers).compact
    socket = TCPSocket.new("127.0.0.1", to.port)
    socket.write "POST #{path} HTTP/1.1\r\n"
    lines.each { |name, value| [*value].each { socket.write "#{name}: #{_1}\r\n" } }
    socket.write "\r\n".b + body.b
    yield socket if block_given?
    read(socket)
  ensure
    socket&.close
  end

  def read(socket)
    head, rest = Timeout.timeout(10) { socket.read }.b.split("\r\n\r\n", 2)
    [head[%r{\AHTTP/1.1 (\d+)}, 1].to_i, rest.to_s.force_encoding(Encoding::UTF_8)]
  end

  def get(path)
    socket = TCPSocket.new("127.0.0.1", @server.port)
    socket.write "GET #{path} HTTP/1.1\r\nHost: 127.0.0.1:#{@server.port}\r\n\r\n"
    Timeout.timeout(10) { socket.read }.force_encoding(Encoding::UTF_8)
  ensure
    socket&.close
  end

  # The reels as they come to a window.
  def reels
    socket = TCPSocket.new("127.0.0.1", @server.port)
    (@sockets ||= []) << socket
    socket.write "GET /events HTTP/1.1\r\nHost: 127.0.0.1:#{@server.port}\r\n\r\n"
    lambda do
      Timeout.timeout(15) do
        line = socket.gets until line&.start_with?("data: ")
        JSON.parse(line.delete_prefix("data: ").force_encoding(Encoding::UTF_8))
      end
    end
  end

  # The first lines of what a window gets that asks for the reels as +name+.
  def window(name, id: nil, page: "", browser: "Chrome")
    here = "127.0.0.1:#{@server.port}"
    socket = TCPSocket.new("127.0.0.1", @server.port)
    (@sockets ||= []) << socket
    socket.write "GET /events?w=#{name} HTTP/1.1\r\nHost: #{here}\r\nUser-Agent: #{browser}\r\nReferer: http://#{here}/#{page}\r\n" \
                 "#{"Last-Event-ID: #{id}\r\n" if id}\r\n"
    lines = +""
    Timeout.timeout(10) { lines << socket.readpartial(4_096) until lines.match?(/^data: .*\n|\A.* 204 /) }
    lines.force_encoding(Encoding::UTF_8)
  end

  # ---- it writes ----

  def test_the_sketch_is_written_and_the_picture_follows
    start_run(open: false)
    nxt = reels
    assert_equal WAS, nxt.call["code"]
    assert_equal [204, ""], post
    assert_equal CODE, text
    reel = nxt.call
    assert_equal [CODE, nil], reel.values_at("code", "error")
    broken = "show petl\n"
    assert_equal 204, post({ was: CODE, code: broken }).first
    reel = nxt.call
    assert_equal broken, reel["code"]
    assert_match(/\Aflower\.rb:1  .*petl/, reel["error"])
  end

  # An editor may save right after the page did, or while the page's own
  # runs: the last one shows in the end.
  def test_a_save_from_outside_right_after_is_not_missed
    start_run(open: false)
    nxt = reels
    nxt.call
    10.times do |i|
      mine = "show circle(radius: #{i + 1})\n"
      theirs = "show square(#{i + 1}) # out\n"
      assert_equal 204, post({ was: text, code: mine }).first
      sleep 0.003 * i
      File.write(@path, theirs)
      Timeout.timeout(15) { nil until nxt.call["code"] == theirs }
    end
  end

  def test_what_the_page_wrote_is_told_to_the_watcher
    server
    assert_nil @server.written(0)
    post
    assert_equal Asobi::Live.stamp(@path), @server.written(0)
    post({ was: "something else" })
    assert_nil @server.written(0), "nothing written, nothing told"
  end

  # The file itself, not another one in its place: its rights, its links and
  # what it is (a link to somewhere else) stay.
  def test_the_file_stays_the_same_file
    real = File.join(@dir, "real.rb")
    File.rename(@path, real)
    File.symlink(real, @path)
    File.link(real, File.join(@dir, "twin.rb"))
    File.chmod(0o640, real)
    before = File.stat(real)
    server
    assert_equal 204, post.first
    after = File.stat(real)
    assert_equal [before.ino, before.mode, 2], [after.ino, after.mode, after.nlink]
    assert File.symlink?(@path)
    assert_equal CODE, File.read(File.join(@dir, "twin.rb"), encoding: "UTF-8")
    assert_equal %w[flower.rb real.rb twin.rb], Dir.children(@dir).sort, "nothing left over"
  end

  def test_line_ends_stay_as_the_file_has_them
    server
    { "a\r\nb\r\n" => ["a\nb\n", "a\r\nc\r\nd\r\n"],          # as Windows has them
      "a\nb\n" => ["a\r\nb\r\n", "a\nc\nd\n"],                # (whatever the page says)
      "a\r\nb\r\nc\n" => ["a\nb\nc\n", "a\r\nc\r\nd\r\n"],    # both: the ones it has more of
      "" => ["", "a\nc\nd\n"] }.each do |file, (was, written)|
      File.binwrite(@path, file)
      assert_equal 204, post({ was:, code: "a\nc\nd\n" }).first, file.inspect
      assert_equal written, text, file.inspect
    end
  end

  def test_shorter_longer_and_empty_code
    server
    ["", "x = 1\n" * 2_000, "\u{FEFF}show circle\n", "a", "タブ\tと\u0000 \u{1F338}"].each do |code|
      assert_equal 204, post({ was: text, code: }).first, code[0, 20].inspect
      assert_equal code, text
    end
  end

  # ---- it was changed outside ----

  def test_a_file_that_says_something_else_by_now_is_left_alone
    server
    File.write(@path, "show heart # 外で\n")
    status, body = post
    news = JSON.parse(body)
    assert_equal [409, "show heart # 外で\n", %w[code error]], [status, news["code"], news.keys.sort]
    assert_equal Asobi::Say.text(:code_changed), news["error"], "the page says so"
    assert_equal "show heart # 外で\n", text
    assert_equal 204, post({ was: "show heart # 外で\n" }).first, "having seen that, it may"
    assert_equal CODE, text
    File.binwrite(@path, "a\r\nb")
    assert_equal "a\nb", JSON.parse(post.last)["code"], "as a browser has it"
  end

  def test_two_windows_at_once_write_once
    server
    20.times do |i|
      File.write(@path, WAS)
      codes = %w[a b].map { "# #{_1} #{i}\n" }
      answers = codes.map { |code| Thread.new { post({ code: }).first } }.map(&:value)
      assert_equal [204, 409], answers.sort
      assert_equal codes[answers.index(204)], text
    end
  end

  # The same sketch, run twice: both had read the same file, and what one
  # wrote was gone without a word.
  def test_two_asobis_with_one_sketch_write_once
    server
    other = Asobi::Live::Server.new(port: 0, out: @out, sketch: @path)
    late = nil
    in_the_middle(-> { (late ||= Thread.new { post({ code: "show heart\n" }, to: other) }).join(0.2) }) do
      assert_equal 204, post.first
    end
    status, body = late.value
    assert_equal [409, CODE], [status, JSON.parse(body)["code"]]
    assert_equal CODE, text
  ensure
    other&.stop
  end

  # Another program may hold the file for long, or it may lie where none can be locked.
  def test_a_file_that_cannot_be_locked_is_written_all_the_same
    server
    slept = 0
    File.open(@path) do |held|
      held.flock(File::LOCK_EX)
      with_live(sleep: ->(seconds) { slept += seconds }) { assert_equal 204, post.first }
    end
    assert_equal [CODE, 2.0], [text, slept.round(3)]
    [Errno::ENOTSUP, Errno::ENOLCK, NotImplementedError].each do |error|
      file = Object.new
      file.define_singleton_method(:flock) { |_| raise error }
      assert_nil Asobi::Live.wait_for_others(file), error.name
    end
  end

  # Many editors save by putting a new file in the place of the old one. Just
  # as the page writes, that went into the old one, which nobody saw again.
  def test_an_editor_that_replaces_the_file_meanwhile
    server
    old = File.join(@dir, "flower.rb~")
    replace = lambda do |code|
      lambda do
        next if File.exist?(old)

        File.rename(@path, old)
        File.write(@path, code) if code
      end
    end
    in_the_middle(replace["show heart\n"]) do
      status, body = post
      assert_equal [409, "show heart\n"], [status, JSON.parse(body)["code"]]
    end
    assert_equal ["show heart\n", WAS], [text, File.read(old)], "and what the editor keeps of before is as it was"
    assert_nil @server.written(0)

    File.delete(old)
    in_the_middle(replace[CODE]) { assert_equal 204, post({ was: "show heart\n" }).first, "it says the same" }
    File.write(@path, WAS)
    File.delete(old)
    in_the_middle(replace[WAS]) { assert_equal 204, post.first, "nothing new in it" }
    assert_equal CODE, text
    File.write(@path, WAS)
    File.delete(old)
    in_the_middle(replace[nil]) { assert_match(/no such file/, why.last) }
    assert_equal [false, WAS], [File.exist?(@path), File.read(old)]
  end

  # Ctrl-C as the page writes: half of the new sketch with the end of the old
  # one was left.
  def test_stopping_waits_for_the_end_of_what_is_written
    begun = Queue.new
    go = Queue.new
    start_run(open: false)
    half = lambda do |file, bytes|
      file.rewind
      file.write(bytes)
      begun << true
      go.pop
      file.truncate(bytes.bytesize)
    end
    with_live(fill: half) do
      answer = Thread.new { post({ code: "show star\n" }) }
      Timeout.timeout(10) { begun.pop }
      @runner.raise(Interrupt)
      refute @runner.join(0.3), "it is not over yet"
      go << true
      assert @runner.join(10)
      assert_equal "show star\n", text
      answer.join(10)
    end
  end

  def test_nothing_is_written_after_the_stop
    server
    @server.stop
    assert_raises(IOError) { @server.send(:rewrite, WAS, CODE) }
    assert_equal WAS, text
  end

  # The block, with +happens+ called whenever a sketch was read and is about
  # to be written.
  def in_the_middle(happens, &)
    own = Asobi::Live.method(:fill)
    with_live(fill: ->(*file) { happens.call; own.call(*file) }, &)
  end

  # ---- it cannot be written ----

  def test_why_it_could_not_be_written
    server
    File.chmod(0o444, @path)
    skip "root may write everything" if File.writable?(@path)
    assert_equal [500, "Couldn't write to flower.rb: Permission denied. What you wrote is still here. The picture plays on."], why
    assert_equal WAS, text
    File.chmod(0o644, @path)
    File.binwrite(@path, "show text(\"\x82\xA0\")\n") # Shift_JIS
    assert_equal [500, "Couldn't write to flower.rb: it isn't written in UTF-8. Save it as UTF-8 in your editor first. " \
                       "What you wrote is still here. The picture plays on."], why
    assert_equal "show text(\"\x82\xA0\")\n".b, File.binread(@path)
    File.delete(@path)
    assert_equal [500, "Couldn't write to flower.rb: there is no such file now. What you wrote is still here. The picture plays on."], why
    refute File.exist?(@path), "not made again"
    Dir.mkdir(@path)
    assert_match(/no such file/, why.last)
    in_language(:ja) { assert_equal "flower.rb に書けませんでした（ファイルがありません）。書いたものはここに残っています。絵はそのまま動きます。", why.last }
  end

  def why = post.then { |status, body| [status, JSON.parse(body).fetch("error")] }

  # When the disk is full in the middle of it, the file is as it was. (A
  # limit on the size of a file stands in for the disk, in a process of its own.)
  def test_a_full_disk_leaves_the_file_as_it_was
    was = "# #{"a" * 2_000}\n"
    File.write(@path, was)
    script = <<~'RUBY'
      require "asobi"
      require "asobi/live"
      trap(:XFSZ, "IGNORE")
      Process.setrlimit(:FSIZE, 4096)
      begin
        Asobi::Live.rewrite(ARGV[0], File.read(ARGV[0]), "b" * 10_000)
      rescue SystemCallError => e
        print e.class
      end
    RUBY
    out, err, = capture3_utf8(RbConfig.ruby, "-I", File.expand_path("../lib", __dir__), "-e", script, @path)
    assert_equal "Errno::EFBIG", out, err
    assert_equal was, text
  end

  # ---- nobody else gets in ----

  # Everything a request of our own page has is needed: with one thing
  # different, it is refused and the file stays.
  def test_only_our_own_page_gets_in
    server
    port = @server.port
    ours = "http://127.0.0.1:#{port}"
    {
      "another name" => [{ "Host" => "evil.example:#{port}" }, 403],
      "another name and its page (DNS rebinding)" => [{ "Host" => "evil.example:#{port}", "Origin" => "http://evil.example:#{port}" }, 403],
      "no Host" => [{ "Host" => nil }, 403],
      "two Hosts" => [{ "Host" => ["127.0.0.1:#{port}", "127.0.0.1:#{port}"] }, 403],
      "another port in the Host" => [{ "Host" => "127.0.0.1:1" }, 403],
      "another site" => [{ "Origin" => "http://evil.example" }, 403],
      "no Origin" => [{ "Origin" => nil }, 403],
      "a null Origin (a sandboxed frame, a file)" => [{ "Origin" => "null" }, 403],
      "https" => [{ "Origin" => "https://127.0.0.1:#{port}" }, 403],
      "another server of this computer" => [{ "Origin" => "http://127.0.0.1:3000" }, 403],
      "our other name" => [{ "Origin" => "http://localhost:#{port}" }, 403],
      "a longer Origin" => [{ "Origin" => "#{ours}.evil.example" }, 403],
      "an Origin with a slash" => [{ "Origin" => "#{ours}/" }, 403],
      "two Origins" => [{ "Origin" => [ours, "http://evil.example"] }, 403],
      "two Origins, ours last" => [{ "Origin" => ["http://evil.example", ours] }, 403],
      "no Sec-Fetch-Site (an old browser, a program)" => [{ "Sec-Fetch-Site" => nil }, 403],
      "cross-site" => [{ "Sec-Fetch-Site" => "cross-site" }, 403],
      "same-site" => [{ "Sec-Fetch-Site" => "same-site" }, 403],
      "none" => [{ "Sec-Fetch-Site" => "none" }, 403],
      "two of them" => [{ "Sec-Fetch-Site" => %w[cross-site same-origin] }, 403],
      "a form" => [{ "Content-Type" => "text/plain" }, 415],
      "another form" => [{ "Content-Type" => "application/x-www-form-urlencoded" }, 415],
      "no type" => [{ "Content-Type" => nil }, 415],
      "a longer type" => [{ "Content-Type" => "application/jsonp" }, 415],
      "two types" => [{ "Content-Type" => %w[text/plain application/json] }, 415],
      "no length" => [{ "Content-Length" => nil }, 400],
      "no number" => [{ "Content-Length" => "-1" }, 400],
      "a hexadecimal one" => [{ "Content-Length" => "0x10" }, 400],
      "two lengths" => [{ "Content-Length" => [10, 200] }, 400],
      "in pieces" => [{ "Transfer-Encoding" => "chunked" }, 400],
      "in pieces, without a length" => [{ "Transfer-Encoding" => "chunked", "Content-Length" => nil }, 400],
      "in another way" => [{ "Transfer-Encoding" => "identity" }, 400],
      "a byte too much" => [{ "Content-Length" => Asobi::Live::WRITING + 1 }, 413],
      "a great deal" => [{ "Content-Length" => "999999999" }, 413]
    }.each do |name, (headers, status)|
      assert_equal status, post({}, headers) { _1.close_write }.first, name
      assert_equal WAS, text, name
    end
    assert_nil @server.written(0)
    assert_equal 204, post.first, "and as it should be, it gets in"
    here = "localhost:#{port}"
    assert_equal 204, post({ was: CODE }, { "Host" => here, "Origin" => "http://#{here}" }).first, "by our other name, too"
  end

  def test_the_key_is_needed
    server
    good = key
    ["", "0" * 32, good.reverse, good[0, 31], "#{good}0", "#{good}\n", "é" * 16, nil, 1, [good], { "a" => good }].each do |wrong|
      status = post({ key: wrong }).first
      assert_equal wrong.is_a?(String) ? 403 : 400, status, wrong.inspect
      assert_equal WAS, text
    end
    File.write(@path, "elsewhere\n")
    status, body = post({ key: "0" * 32 })
    assert_equal [403, { "error" => Asobi::Say.text(:code_no_key) }], [status, JSON.parse(body)], "nor is anything told of what the file says"
  end

  def test_what_is_not_such_a_json_is_refused
    server
    good = { "key" => key, "was" => WAS, "code" => CODE }
    bodies = [
      "", "{", "null", "[]", "1", "\"a\"", JSON.generate([good]), JSON.generate(good)[0..-2],
      JSON.generate(good.except("was")), JSON.generate(good.except("code")), JSON.generate(good.except("key")),
      JSON.generate(good.merge("code" => nil)), JSON.generate(good.merge("code" => ["a"])), JSON.generate(good.merge("was" => 1)),
      JSON.generate(good.merge("path" => "/etc/hosts")), JSON.generate(good.merge("file" => "other.rb")),
      JSON.generate(good).b.sub(CODE.chomp.b, "show \xFF".b), # not UTF-8
      *['\ud800', 'x\ud800\ud800y', '\ud83d\u0041', '\\\\\ud83d', '\udc00z'].map { |half| JSON.generate(good).sub("show star") { half } },
      "#{"[" * 100}#{"]" * 100}"
    ]
    bodies.each do |body|
      assert_equal 400, post(body:).first, body[0, 60].inspect
      assert_equal WAS, text
    end
    assert_nil @server.written(0)
  end

  # A body that stops halfway, or says less than it was to: nothing of it.
  def test_half_a_request_writes_nothing
    server
    body = JSON.generate({ key:, was: WAS, code: CODE })
    status, = post({}, { "Content-Length" => body.bytesize + 5 }, body:) { _1.close_write }
    assert_equal 400, status
    status, = post({}, { "Content-Length" => body.bytesize - 5 }, body:)
    assert_equal 400, status
    here = "127.0.0.1:#{@server.port}"
    socket = TCPSocket.new("127.0.0.1", @server.port)
    socket.write "POST /code HTTP/1.1\r\nHost: #{here}\r\nOrigin: http://#{here}\r\nSec-Fetch-Site: same-origin\r\n" \
                 "Content-Type: application/json\r\nContent-Length: #{body.bytesize}\r\n\r\n#{body[0, 40]}"
    socket.close
    assert_equal 204, post.first, "and it goes on answering"
  end

  def test_the_biggest_sketch_that_gets_in
    server
    empty = JSON.generate({ key:, was: WAS, code: "" }).bytesize
    code = "#" * (Asobi::Live::WRITING - empty)
    assert_equal 204, post({ code: }).first
    assert_equal code, text
    status, body = post({ code: "#{code}#" })
    assert_equal [413, { "error" => Asobi::Say.text(:code_too_big) }], [status, JSON.parse(body)]
    assert_equal code, text
  end

  # Only the sketch that was started, whatever the request says: not a file
  # it requires, not another address, not with GET.
  # A browser has 6 connections to one place, and each window keeps one: the
  # tabs of earlier runs come back by themselves, and with six of them there
  # nothing written would arrive.
  def test_old_windows_leave_a_connection_to_write_with
    server
    @server.push({ "svg" => "<svg/>", "code" => WAS })
    three = %w[old1 old2 old3].map { window(_1, id: 9) }
    three.each { assert_includes _1, "show circle", "a few go on" }
    rests = window("old4", id: 9)
    assert_includes rests, JSON.generate(error: Asobi::Say.text(:old_window))
    refute_includes rests, "show circle"
    assert_match(/\A.* 204 /, window("old4", id: 9), "and then it asks no more")
    assert_match(/\A.* 204 /, window("old4", id: 9))
    assert_includes window("new1"), "show circle", "the one just opened"
    assert_includes window("new1", id: 1), "show circle", "and when it was away for a moment"
    assert_includes window("old2", id: 1), "show circle"
    assert_includes window("old5", id: 9, page: "stage"), "show circle", "the stage window stays on the projector"
    assert_includes window("old6", id: 9, browser: "OBS"), "show circle", "another program has its own six"
  end

  def test_no_other_file_can_be_written
    part = File.join(@dir, "part.rb")
    File.write(part, "PART = 1\n")
    server
    ["/code/part.rb", "/code?file=part.rb", "/part.rb", "/"].each { |path| assert_equal 404, post(path:).first, path }
    assert_equal 204, post.first
    assert_equal CODE, text
    assert_equal ["PART = 1\n", %w[flower.rb part.rb]], [File.read(part), Dir.children(@dir).sort]
    assert_match(%r{\AHTTP/1.1 404}, get("/code"))
  end

  def test_irb_has_no_file_to_write
    server(sketch: nil)
    assert_equal @server.url, @server.own_url
    status, body = post({ key: "0" * 32 })
    assert_equal [404, { "error" => Asobi::Say.text(:code_no_sketch) }], [status, JSON.parse(body)]
    assert_equal 403, post({ key: "0" * 32 }, { "Sec-Fetch-Site" => nil }).first
  end

  # ---- the key ----

  def test_the_key_is_told_to_nobody
    start_run(open: false)
    secret = key
    assert_equal "#{@server.url}##{secret}", @server.own_url
    nxt = reels
    answers = [nxt.call.to_s]
    answers.concat(["/", "/stage", "/words", "/code", *Asobi::Live::WEB_FILES.keys].map { get(_1) })
    answers << post({ key: "0" * 32 }).last << post({ was: "x" }).last << post({}, { "Origin" => nil }).last
    post({ code: "show petl\n" })
    answers << nxt.call.to_s << @server.inspect << @server.url
    answers.each { refute_includes _1, secret }
    @server.stop
    @server = Asobi::Live::Server.new(port: 0, out: @out, sketch: @path)
    refute_equal secret, key, "another one each time"
  end

  # The terminal says the address with the key only when there is no browser
  # that asobi opens with it: a terminal is often seen by others.
  def test_the_terminal_says_the_key_only_when_it_must
    start_run(open: false)
    assert_equal [@server.own_url], @out.string.scan(%r{http://\S+})
    @server.stop
    opened = []
    seen = true
    with_live(opens_unseen?: -> { seen }, open_browser: ->(url) { opened << url }) do
      @out.truncate(@out.rewind)
      start_run(open: true)
      assert_equal [[@server.url], [@server.own_url]], [@out.string.scan(%r{http://\S+}), opened]
      @server.stop
      seen = false # what a browser is started with could be seen here
      @out.truncate(@out.rewind)
      opened.clear
      start_run(open: true)
      assert_equal [[@server.own_url], [@server.url]], [@out.string.scan(%r{http://\S+}), opened]
    end
  end

  # What a program is started with is shown to everybody on this computer
  # (ps): on a Mac, the address is not there.
  def test_the_browser_is_opened_without_showing_the_key
    ENV["ASOBI_BROWSER"] = nil
    started = []
    script = nil
    spawn = lambda do |*command, **options|
      started << command
      script = options[:in]&.read
      nil
    end
    with_singleton(Process, spawn:, detach: ->(_) {}) do
      on("darwin25") { Asobi::Live.open_browser("http://127.0.0.1:1/#secret") }
      assert_equal [["/usr/bin/osascript"], "open location \"http://127.0.0.1:1/#secret\"\n"], [started.pop, script]
      on("mswin64") { Asobi::Live.open_browser("http://127.0.0.1:1/#secret") }
      assert_equal ["cmd", "/c", "start", "", "http://127.0.0.1:1/#secret"], started.pop
      on("linux-gnu") do
        refute Asobi::Live.opens_unseen?
        Asobi::Live.open_browser("http://127.0.0.1:1/")
      end
      assert_equal ["xdg-open", "http://127.0.0.1:1/"], started.pop
    end
  end

  def on(system)
    before = RbConfig::CONFIG["host_os"]
    RbConfig::CONFIG["host_os"] = system
    yield
  ensure
    RbConfig::CONFIG["host_os"] = before
  end

  def with_live(**words, &) = with_singleton(Asobi::Live, **words, &)

  # The block with other methods on +thing+, then its own again.
  def with_singleton(thing, **words)
    own = words.keys.to_h { [_1, thing.method(_1).unbind] }
    quietly { words.each { |name, does| thing.define_singleton_method(name) { |*a, **o| does.call(*a, **o) } } }
    yield
  ensure
    quietly { own&.each { |name, method| thing.define_singleton_method(name, method) } }
  end

  def quietly
    before = $VERBOSE
    $VERBOSE = nil
    yield
  ensure
    $VERBOSE = before
  end
end
