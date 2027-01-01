# frozen_string_literal: true

require_relative "test_helper"
require "open3"
require "tmpdir"
require "rbconfig"
require "json"
require "socket"

class CliTest < Minitest::Test
  EXE = File.expand_path("../exe/asobi", __dir__)
  LIB = File.expand_path("../lib", __dir__)

  # Run exe/asobi in +dir+ with English messages; the live view never starts
  # (ASOBI_CREATE_ONLY=1 stops it right after play.rb is made or found).
  def asobi(*args, dir:, lang: "C.UTF-8")
    env = { "ASOBI_CREATE_ONLY" => "1", "ASOBI_BROWSER" => "0", "LC_ALL" => lang, "LANG" => lang }
    capture3_utf8(env, RbConfig.ruby, EXE, *args, chdir: dir)
  end

  def test_executable_bit
    assert File.executable?(EXE)
  end

  def test_version
    Dir.mktmpdir do |dir|
      out, _err, status = asobi("version", dir:)
      assert status.success?
      assert_equal Asobi::VERSION, out.strip
    end
  end

  def test_help_in_both_languages
    Dir.mktmpdir do |dir|
      out, _err, status = asobi("help", dir:)
      assert status.success?
      assert_includes out, "--no-open"
      assert_includes out, "--port"
      out, = asobi("--help", dir:)
      assert_includes out, "asobi FILE.rb"
      out, = asobi("help", dir:, lang: "ja_JP.UTF-8")
      assert_includes out, "ライブ表示"
    end
  end

  def test_missing_file_is_one_friendly_line_and_status_1
    Dir.mktmpdir do |dir|
      out, err, status = asobi("nope.rb", dir:)
      assert_equal 1, status.exitstatus
      assert_equal "", out
      assert_equal 1, err.lines.size
      assert_includes err, "nope.rb"
    end
  end

  def test_unknown_option_is_friendly
    Dir.mktmpdir do |dir|
      _out, err, status = asobi("--bogus", dir:)
      assert_equal 1, status.exitstatus
      assert_includes err, "--help"
    end
  end

  def test_no_arguments_makes_the_starter_play_rb
    Dir.mktmpdir do |dir|
      out, _err, status = asobi(dir:)
      assert status.success?
      assert_includes out, "play.rb"
      code = File.read(File.join(dir, "play.rb"), encoding: "UTF-8")
      assert_includes code, 'require "asobi"'
      assert_includes code, "# Change anything and save. The picture follows."
      expected = <<~RUBY
        require "asobi"

        # Change anything and save. The picture follows.
        flower = petal.repeat(8).in_fan.colored(:crimson, :navy)

        show flower.spin(every: 8)
      RUBY
      assert_equal expected, code
    end
  end

  def test_the_starter_plays
    Dir.mktmpdir do |dir|
      asobi(dir:)
      reel = Asobi::Sketch.evaluate(File.join(dir, "play.rb"))
      assert_nil reel["error"]
      assert_equal "canvas", reel["asobi"]
      assert_includes Asobi::Reel.json(reel), '["word",{"is":"spin","every":8' # one turn in 8 s, drawn at the page's speed
    end
  end

  def test_starter_comment_follows_the_language
    Dir.mktmpdir do |dir|
      asobi(dir:, lang: "ja_JP.UTF-8")
      code = File.read(File.join(dir, "play.rb"), encoding: "UTF-8")
      assert_includes code, "# どこでも書き換えて保存してください"
      assert_includes code, "show flower.spin(every: 8)"
    end
  end

  def test_existing_play_rb_is_never_overwritten
    Dir.mktmpdir do |dir|
      path = File.join(dir, "play.rb")
      File.write(path, "show circle # mine\n")
      _out, _err, status = asobi(dir:)
      assert status.success?
      assert_equal "show circle # mine\n", File.read(path)
    end
  end

  def test_a_given_file_that_exists_is_accepted
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "f.rb"), "show circle\n")
      _out, err, status = asobi("f.rb", dir:)
      assert status.success?, err
      refute File.exist?(File.join(dir, "play.rb"))
    end
  end

  def test_port_without_a_number_says_it_needs_one
    Dir.mktmpdir do |dir|
      ["--port", "--port abc"].each do |args|
        _out, err, status = asobi(*args.split, dir:)
        assert_equal 1, status.exitstatus
        assert_includes err, "--port needs a number"
        assert_includes err, "asobi --port 4600"
        refute_includes err, "doesn't know"
      end
      _out, err, = asobi("--port", dir:, lang: "ja_JP.UTF-8")
      assert_includes err, "数字"
      assert_includes err, "asobi --port 4600"
    end
  end

  # exe/asobi as it is, with Live.run stood in for: it prints what it was
  # given, as JSON, and nothing starts.
  def options_given(*args, dir:)
    stand_in = File.join(dir, "stand_in.rb")
    File.write(stand_in, <<~RUBY)
      require "asobi"
      require "asobi/live"
      require "json"
      Asobi::Live.define_singleton_method(:run) { |file, **options| puts JSON.generate(options.merge(file:)) }
    RUBY
    env = { "ASOBI_BROWSER" => "0", "LC_ALL" => "C.UTF-8", "LANG" => "C.UTF-8" }
    out, err, status = capture3_utf8(env, RbConfig.ruby, "-I", LIB, "-r", stand_in, EXE, *args, chdir: dir)
    assert status.success?, err
    JSON.parse(out.lines.last)
  end

  # gets reads the files named in ARGV, when there are any: it read the sketch.
  def test_a_sketch_asks_the_keyboard
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "f.rb"), "show circle\n")
      File.write(File.join(dir, "ask.rb"), <<~RUBY)
        require "asobi"
        require "asobi/live"
        Asobi::Live.define_singleton_method(:run) { |file, **| puts [file, gets].inspect }
      RUBY
      out, err, = capture3_utf8({}, RbConfig.ruby, "-I", LIB, "-r", File.join(dir, "ask.rb"), EXE, "--no-open", "f.rb", chdir: dir, stdin_data: "Hana\n")
      assert_equal ["f.rb", "Hana\n"].inspect, out.lines.last&.chomp, err
    end
  end

  def test_osc_options_reach_the_live_view
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "f.rb"), "show circle\n")
      assert_equal({ "port" => 4567, "open" => true, "osc_port" => 4568, "osc_lan" => false, "osc_to" => nil, "file" => "f.rb" },
                   options_given("f.rb", dir:))
      assert_equal({ "port" => 4567, "open" => false, "osc_port" => 9000, "osc_lan" => true, "osc_to" => nil, "file" => "f.rb" },
                   options_given("--osc", "9000", "--osc-lan", "f.rb", "--no-open", dir:))
      assert_equal 65_535, options_given("--osc=65535", "f.rb", dir:)["osc_port"]
      assert_equal 1, options_given("f.rb", "--osc", "1", dir:)["osc_port"]
      assert options_given("--osc-lan", "f.rb", dir:)["osc_lan"]
    end
  end

  def test_osc_without_a_good_port_number_says_it_needs_one
    Dir.mktmpdir do |dir|
      [%w[--osc], %w[--osc abc], %w[--osc 0], %w[--osc 65536], %w[--osc=-1], %w[--osc 4.5], %w[--os x]].each do |args|
        out, err, status = asobi(*args, dir:)
        assert_equal 1, status.exitstatus, args.inspect
        assert_equal "", out
        assert_equal "--osc needs a port number from 1 to 65535, like:  asobi --osc 9000\n", err, args.inspect
      end
      _out, err, = asobi("--osc", "x", dir:, lang: "ja_JP.UTF-8")
      assert_equal "--osc には 1 から 65535 までのポート番号が必要です。例：asobi --osc 9000\n", err
      _out, err, = asobi("--port", "x", dir:)
      assert_includes err, "--port needs a number", "--port still speaks of --port"
      _out, err, = asobi("--osc-lan=yes", dir:)
      assert_includes err, "doesn't know --osc-lan=yes"
    end
  end

  # What exe/asobi makes of each of +lists+ (before f.rb), all in one process:
  # where the sketch's OSC would go (osc_to), or what it says instead.
  def osc_to_given(lists, dir:, lang: "C.UTF-8")
    File.write(File.join(dir, "f.rb"), "show circle\n")
    script = <<~RUBY
      require "json"
      require "stringio"
      begin
        ARGV.replace(["version"])
        load #{EXE.dump}
      rescue SystemExit
        nil
      end
      Asobi::Live.define_singleton_method(:run) { |_file, osc_to:, **| $given = osc_to }
      answers = JSON.parse($stdin.read).map do |args|
        $given, $stderr = "nothing", StringIO.new
        status = Asobi::CLI.main([*args, "f.rb"])
        status.zero? ? $given : [status, $given, $stderr.string]
      end
      puts JSON.generate(answers)
    RUBY
    env = { "ASOBI_BROWSER" => "0", "LC_ALL" => lang, "LANG" => lang }
    out, err, status = capture3_utf8(env, RbConfig.ruby, "-I", LIB, "-e", script, stdin_data: JSON.generate(lists), chdir: dir)
    assert status.success?, err
    JSON.parse(out.lines.last)
  end

  def test_osc_to_says_where_the_sketch_sends
    good = {
      %w[--osc-to 9000] => ["127.0.0.1", 9000], %w[--osc-to=9000] => ["127.0.0.1", 9000], %w[--osc-t 9000] => ["127.0.0.1", 9000],
      %w[--osc-to 1] => ["127.0.0.1", 1], %w[--osc-to 65535] => ["127.0.0.1", 65_535],
      %w[--osc-to 192.168.1.5:9000] => ["192.168.1.5", 9000], %w[--osc-to=192.168.1.5:9000] => ["192.168.1.5", 9000],
      %w[--osc-to 255.0.10.199:9000] => ["255.0.10.199", 9000], %w[--osc-to ipad.local:9000] => ["ipad.local", 9000],
      %w[--osc-to My-iPad-2.local:9000] => ["My-iPad-2.local", 9000], %w[--osc-to pi:4560] => ["pi", 4560],
      %w[--osc-to 0xcafe.local:9000] => ["0xcafe.local", 9000], %w[--osc-to 7.local:9000] => ["7.local", 9000],
      %w[--osc-to localhost:9000] => ["127.0.0.1", 9000], %w[--osc-to LocalHost:9000] => ["127.0.0.1", 9000],
      %w[--osc 9000 --osc-to 9001] => ["127.0.0.1", 9001], %w[--osc 9000 --osc-to 192.0.2.7:9000] => ["192.0.2.7", 9000],
      %w[--osc-to 9000 --osc-to 9001] => ["127.0.0.1", 9001]
    }
    Dir.mktmpdir { |dir| assert_equal good, good.keys.zip(osc_to_given(good.keys, dir:)).to_h }
  end

  def test_osc_to_a_place_that_cannot_be_says_what_it_needs
    bad = ["", "x", "0", "65536", "99999", "123456", "-1", "4.5", "1e3", " 9000", "9000 ", "9000\n", "０９", ":9000", "192.168.1.5", "ipad.local",
           "ipad.local:", "ipad.local:x", "ipad.local:0", "1.5:9000", "5:9000", "192.168.1:9000", "192.168.1.5.6:9000", "192.168.1.256:9000",
           "192.168.1.05:9000", "192.168..5:9000", ".local:9000", "ipad.:9000", "ipad .local:9000", "アイパッド:9000", "[::1]:9000", "::1:9000",
           "udp://192.168.1.5:9000", "192.168.1.5/9000", "192.168.1.5:9000:1", "a@b:9000",
           "0x7f.1:9000", "0x7f000001:9000", "1.0X5:9000", "0x7f.0.0.1:9000"]
    en = "--osc-to needs a port number from 1 to 65535, with the other device in front if it isn't this computer " \
         "(192.168.1.5:9000), like:  asobi --osc-to 9000\n"
    ja = "--osc-to には 1 から 65535 までのポート番号が必要です。ほかの機器へ送るときは、その前に宛先を付けます" \
         "（192.168.1.5:9000）。例：asobi --osc-to 9000\n"
    Dir.mktmpdir do |dir|
      lists = bad.flat_map { [["--osc-to", _1], ["--osc-to=#{_1}"]] }
      assert_equal lists.to_h { [_1, [1, "nothing", en]] }, lists.zip(osc_to_given(lists, dir:)).to_h
      assert_equal [[1, "nothing", ja]] * 2, osc_to_given([%w[--osc-to x], %w[--osc-t x]], dir:, lang: "ja_JP.UTF-8")
      _out, err, status = asobi("--osc-to", dir:) # nothing after it
      assert_equal [1, en], [status.exitstatus, err]
      _out, err, = asobi("--osc-to", "x", dir:, lang: "C") # no locale
      assert_equal en, err
      _out, err, = asobi("--osc-tox", dir:)
      assert_includes err, "doesn't know --osc-tox"
    end
  end

  # It would only hear itself.
  def test_osc_to_asobi_itself_is_told_at_once
    here = Socket.ip_address_list.find(&:ipv4_private?)&.ip_address
    lists = [%w[--osc-to 4568], %w[--osc-to localhost:4568], %w[--osc-to 127.0.0.1:4568], %w[--osc-to 0.0.0.0:4568],
             %w[--osc-lan --osc-to 4568], *([["--osc-to", "#{here}:4568"]] if here)]
    Dir.mktmpdir do |dir|
      en = "asobi itself listens for OSC on port 4568, so it can't send there too. Pick another number, like:  asobi --osc-to 9000\n"
      assert_equal lists.to_h { [_1, [1, "nothing", en]] }, lists.zip(osc_to_given(lists, dir:)).to_h
      lists = [%w[--osc 9000 --osc-to 9000], %w[--osc-to 9000 --osc 9000]]
      ja = "ポート 9000 は asobi 自身が OSC を受けるところなので、そこへは送れません。別の番号にしてください。例：asobi --osc-to 9001\n"
      assert_equal [[1, "nothing", ja]] * 2, osc_to_given(lists, dir:, lang: "ja_JP.UTF-8")
      out, _err, status = asobi("--help", "--osc-to", "4568", dir:)
      assert status.success?
      assert_includes out, "--osc-to"
    end
  end

  def test_help_tells_of_osc_in_both_languages
    Dir.mktmpdir do |dir|
      out, = asobi("--help", dir:)
      assert_includes out, "--osc N            listen for OSC on port N, when the sketch uses it (default 4568)"
      assert_includes out, "--osc-lan          take OSC from other devices on the network too"
      assert_includes out, "--osc-to N         send the sketch's OSC to port N (default 4560: Sonic Pi), or to another device: 192.168.1.5:N"
      out, = asobi("help", dir:, lang: "ja_JP.UTF-8")
      assert_includes out, "--osc N            スケッチが OSC を使うとき、ポート N で受ける（初期値 4568）"
      assert_includes out, "--osc-lan          ネットワークのほかの機器からの OSC も受ける"
      assert_includes out, "--osc-to N         スケッチの OSC をポート N へ送る（初期値 4560：Sonic Pi）。ほかの機器へは 192.168.1.5:N"
    end
  end

  # With no locale at all Ruby tags file names as US-ASCII/binary, and a
  # non-ASCII name used to crash File.expand_path (Encoding::CompatibilityError).
  def test_a_non_ascii_path_works_with_no_locale
    Dir.mktmpdir do |dir|
      folder = File.join(dir, "日本語 フォルダ")
      Dir.mkdir(folder)
      File.write(File.join(folder, "部品.rb"), "PART = 1\n")
      File.write(File.join(folder, "花火 テスト.rb"), "require_relative \"部品\"\nshow circle\n")
      script = <<~RUBY
        require "asobi"
        require "asobi/live"
        Asobi::Live.run(ARGV[0], port: 5090, open: false, out: $stdout) { |server| server.stop }
        puts "ok"
      RUBY
      env = { "LANG" => nil, "LC_ALL" => nil, "LC_CTYPE" => nil, "ASOBI_BROWSER" => "0" }
      out, err, status = capture3_utf8(env, RbConfig.ruby, "-I", File.expand_path("../lib", __dir__), "-e", script,
                                        "花火 テスト.rb".b, chdir: folder)
      assert status.success?, err
      assert_includes out.b, "ok"
      refute_includes err, "CompatibilityError"
    end
  end
end
