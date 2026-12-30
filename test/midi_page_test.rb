# frozen_string_literal: true

require_relative "test_helper"
require "asobi/live"
require "json"
require "stringio"
require "tmpdir"

# MIDI in a real Chrome (DESIGN.md section 19, Web MIDI): the live view, its
# stage window alone and a page saved to a file, each painted by the real
# painter, with a stand-in for the controller (there is none here). The rest,
# on pretend pages: midi_player_test.rb.
class MidiPageTest < Minitest::Test
  PICTURE = <<~RUBY
    require "asobi"

    bpm on_midi(:clock), start: 100
    knob = square(10 + by(:midi, cc: 21) * 60).colored(:red).move(left: 60)
    pad = square(20).colored(:blue).pulse(to: 3, every: 4).on_midi(note: 36).move(right: 60)
    show knob + pad, on: :black
  RUBY
  # The controller, and how much of the picture is red, or blue.
  CONTROLLER = <<~JS
    window.asked = [];
    window.pads = { id: "1", name: "Pads", state: "connected", onmidimessage: null };
    navigator.requestMIDIAccess = async (options) => { asked.push(options === undefined ? null : options); return { inputs: new Map([["1", pads]]), onstatechange: null }; };
    window.send = (data, ago = 0) => pads.onmidimessage({ data: Uint8Array.from(data), timeStamp: performance.now() - ago });
    window.share = (at) => {
      const c = document.querySelector("canvas.asobi-canvas"), d = c.getContext("2d").getImageData(0, 0, c.width, c.height).data;
      let n = 0;
      for (let i = 0; i < d.length; i += 4) if (d[i + at] > 200 && d[i + 2 - at] < 60) n++;
      return n / d.length;
    };
    0
  JS
  HINT = 'document.querySelector(".asobi-listen").textContent'
  ROWS = '[...document.querySelectorAll(".asobi-meter .asobi-note")].map((r) => r.textContent)'

  def setup
    super
    @dir = File.realpath(Dir.mktmpdir)
    @browser = ENV["ASOBI_BROWSER"]
    ENV["ASOBI_BROWSER"] = "0"
  end

  def teardown
    @server&.stop
    @run&.join(10)
    ENV["ASOBI_BROWSER"] = @browser
    FileUtils.remove_entry(@dir)
  end

  def test_a_controller_plays_the_live_view_the_stage_and_a_saved_page
    open_page do |page|
      play(page, "the live view") do
        assert page.("until", "#{HINT} === 'click to connect MIDI'"), "it says so: this browser was never asked"
        assert_equal [], page.("eval", "asked")
      end
      page.("key", "l")
      assert page.("until", "#{ROWS}[1] === 'MIDI: Pads'"), page.("eval", ROWS).inspect
      rows = page.("eval", ROWS)
      assert_match(/\A[●○] 150 BPM ← MIDI clock\z/, rows[0])
      assert_equal ["cc 21 1.00", "note 36 0.79"], rows.drop(2).map { _1[2..] }

      page.("go", "#{@server.own_url[/\A[^#]*/]}stage#{@server.own_url[/#.*/]}")
      play(page, "the stage window", -> { page.("allow", "midi", "midiSysex") }) { assert_equal "", page.("eval", HINT), "nothing over the picture" }

      saved = File.join(@dir, "pads.html")
      save(saved)
      page.("go", "file://#{saved}")
      play(page, "a saved page") { assert page.("until", "#{HINT} === 'click to connect MIDI'") }
      assert_empty page.("errors")
    end
  end

  # In full screen the keys of a performance are at the bottom left, for 4 s, and
  # why there is no MIDI at the top: neither covers the other, also on a small screen.
  def test_the_note_and_the_keys_do_not_cover_each_other
    open_page do |page|
      page.("eval", "navigator.requestMIDIAccess = async () => { throw new Error('no') }; 0")
      page.("key", "f")
      assert page.("until", "!!document.fullscreenElement && #{HINT}.startsWith('MIDI is blocked') && !!document.querySelector('.say').textContent")
      note, keys = page.("eval", "['.asobi-listen', '.say'].map((s) => (({ top, bottom }) => [top, bottom])(document.querySelector(s).getBoundingClientRect()))")
      assert_operator note[1], :<, keys[0]
      assert_operator note[0], :>=, 0
    end
  end

  # The display of L goes on in a second column: with 32 knobs (the
  # most there can be) the device and the first ones were above the window.
  def test_the_names_of_many_knobs_stay_in_the_window
    open_page(<<~RUBY) do |page|
      require "asobi"
      bpm on_midi(:clock)
      show (0...32).map { |i| circle(2 + by(:midi, cc: 20 + i) * 4) }.to_art.in_ring(80) + circle(9).pulse(beats: 1)
    RUBY
      assert page.("until", '!!document.querySelector("canvas.asobi-canvas") && document.querySelector("canvas.asobi-canvas").width > 0'), "drawn"
      page.("key", "l")
      assert page.("until", "#{ROWS}.length > 32"), page.("eval", ROWS).inspect
      left, top, right, bottom = page.("eval", <<~JS)
        (() => { const all = [...document.querySelectorAll(".asobi-meter .asobi-note")].map((r) => r.getBoundingClientRect());
          return [Math.min(...all.map((r) => r.left)), Math.min(...all.map((r) => r.top)), innerWidth - Math.max(...all.map((r) => r.right)), innerHeight - Math.max(...all.map((r) => r.bottom))]; })()
      JS
      assert_operator [left, top, right, bottom].min, :>=, 0, [left, top, right, bottom].inspect
      assert_in_delta 10, right, 1, "still at the right"
    end
  end

  private

  # Connected (at a click; the stage takes none, it connects when another window is
  # allowed to), a knob turned, a pad hit and a clock at 150: what is there moves.
  def play(page, where, connect = -> { page.("click", 300, 300) })
    assert page.("until", '!!document.querySelector("canvas.asobi-canvas") && document.querySelector("canvas.asobi-canvas").width > 0 && !!window.__player'), where
    page.("eval", CONTROLLER)
    assert page.("until", "share(0) > 0 && share(2) > 0"), "#{where}: drawn"
    red, blue = page.("eval", "[share(0), share(2)]")
    yield
    connect.call
    assert page.("until", "!!pads.onmidimessage"), "#{where}: connected"
    assert_equal [nil], page.("eval", "asked"), "#{where}: asked once, with no SysEx"
    assert_equal "", page.("eval", "(send([0xb0, 21, 127]), send([0x90, 36, 100]), '')")
    assert page.("until", "share(0) > #{red * 20}"), "#{where}: the knob"
    assert page.("until", "share(2) > #{blue * 2}"), "#{where}: the pad"
    page.("eval", "send([0xfa], 1010); for (let i = 60; i >= 0; i--) send([0xf8], i * 1000 / 60); 0")
    bpm, from = page.("eval", "(({ bpm, from }) => [bpm, from])(__player.state())")
    assert_in_delta 150, bpm, 0.5, where
    assert_equal "MIDI clock", from, where
  end

  def save(path)
    code = PICTURE.sub(/^show .*/) { "(knob + pad).save(#{path.inspect}, on: :black)" }
    out, err, status = capture3_utf8(RbConfig.ruby, "-I", File.expand_path("../lib", __dir__), "-e", code)
    assert status.success?, "#{out}#{err}"
  end

  # The live view of the picture in Chrome (web/write-check.mjs says what can be asked).
  def open_page(code = PICTURE)
    node = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { File.join(_1, "node") }.find { File.executable?(_1) }
    skip "node is not installed" unless node
    path = File.join(@dir, "pads.rb")
    File.write(path, code)
    ready = Queue.new
    @run = Thread.new { Asobi::Live.run(path, port: 0, open: false, out: StringIO.new) { ready << _1 } }
    @server = Timeout.timeout(20) { ready.pop }
    tool = IO.popen([node, File.expand_path("web/write-check.mjs", __dir__), @server.own_url], "r+", encoding: "UTF-8")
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
end
