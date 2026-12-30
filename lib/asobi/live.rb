# frozen_string_literal: true

require "socket"
require "json"
require "rbconfig"
require "securerandom"
require "timeout"
require_relative "sketch"
require_relative "osc"

module Asobi
  Say.add(:live_ready,
               en: "asobi: %{file} is playing at %{url}  -  save the file to change the picture, Ctrl-C to stop",
               ja: "asobi: %{file} を %{url} に表示しています。ファイルを保存すると絵が変わります。止めるには Ctrl-C")
  Say.add(:live_ready_irb,
               en: "asobi: playing at %{url}  -  every show changes the picture",
               ja: "asobi: %{url} に表示しています。show するたびに絵が変わります")
  Say.add(:live_bye, en: "asobi: bye!", ja: "asobi: またね")
  Messages.add(:live_no_port,
               en: "asobi couldn't find a free port from %{from} to %{to}. Close the other asobi, or pick one, like:  asobi --port 5000",
               ja: "%{from} から %{to} までの空いているポートが見つかりません。ほかの asobi を閉じるか、ポートを選んでください。例：asobi --port 5000")
  Messages.add(:live_invalid_reel,
               en: 'asobi could not send this sketch to the browser. Use UTF-8 for the file and its text, and finite numbers for drawing, like:  show text("hello", size: 24)',
               ja: 'このスケッチをブラウザに送れませんでした。ファイルと文字列には UTF-8 を使い、描画には有限の数を指定してください。例：show text("こんにちは", size: 24)')
  Messages.add(:live_timeout,
               en: "%{file} took more than %{seconds} seconds, so it was stopped. Check for a loop that never ends, or use fewer shapes or a shorter every:, like:  show circle.spin(every: 4)",
               ja: "%{file} の実行に %{seconds} 秒以上かかったので止めました。終わらないくり返しがないか、図形の数や every: を見直してください。例：show circle.spin(every: 4)")
  # Writing over the picture (POST /code, DESIGN.md section 19): why the
  # sketch could not be written. The page says it under the picture.
  Say.add(:code_unwritten,
               en: "Couldn't write to %{file}: %{why}. What you wrote is still here. The picture plays on.",
               ja: "%{file} に書けませんでした（%{why}）。書いたものはここに残っています。絵はそのまま動きます。")
  Say.add(:code_no_file, en: "there is no such file now", ja: "ファイルがありません")
  Say.add(:code_not_utf8,
               en: "it isn't written in UTF-8. Save it as UTF-8 in your editor first",
               ja: "UTF-8 のファイルではありません。先にエディタで UTF-8 にして保存してください")
  Say.add(:code_changed,
               en: "The file was changed outside. Run this once more, and it takes its place.",
               ja: "ファイルが外で変わっています。もう一度反映すると、こちらの内容になります。")
  Say.add(:code_no_key,
               en: "This window can't write. The one asobi opened last can, or one at the address with a # in the terminal (asobi --no-open says it).",
               ja: "この窓からは書けません。asobi が最後に開いた窓なら書けます（asobi --no-open で始めるとターミナルに出る、# つきの住所を開いた窓でも）。")
  Say.add(:old_window,
               en: "This window is from an earlier run of asobi. Reload it to see the picture of now, or close it.",
               ja: "前に asobi を動かしたときの窓です。再読み込みすると、いまの絵が出ます。使わないなら閉じてください。")
  Say.add(:code_no_sketch, en: "This picture comes from irb: there is no file to write.", ja: "irb の絵なので、書けるファイルがありません。")
  Say.add(:code_too_big, en: "This is too big to be written here. Your editor can.", ja: "大きすぎて、ここからは書けません。エディタで書いてください。")
  # OSC (DESIGN.md section 17): said once the sketch uses it.
  Say.add(:osc_ready,
               en: 'asobi: listening for OSC at 127.0.0.1:%{port} (%{used}). From Sonic Pi:  use_osc "127.0.0.1", %{port}',
               ja: 'asobi: OSC を 127.0.0.1:%{port} で待っています（%{used}）。Sonic Pi なら use_osc "127.0.0.1", %{port}')
  Say.add(:osc_ready_lan,
               en: "asobi: listening for OSC from other devices too (%{used}). Send it to %{where}",
               ja: "asobi: ほかの機器からの OSC も待っています（%{used}）。送る先は %{where}")
  Say.add(:osc_no_address,
               en: "port %{port} of this computer (its address was not found: is it on a network?)",
               ja: "この Mac のポート %{port}（住所が見つかりません。ネットワークにつながっていますか）")
  Say.add(:osc_busy,
               en: "asobi: couldn't listen for OSC on port %{port} (another program may be using it). The picture plays on. " \
                   "Pick another number, and send to that number too, like:  asobi --osc %{other}",
               ja: "asobi: ポート %{port} で OSC を待てませんでした（ほかのプログラムが使っているかもしれません）。絵はそのまま動きます。" \
                   "別の番号にして、送る側も同じ番号にしてください。例：asobi --osc %{other}")
  Say.add(:osc_unused,
               en: "asobi: %{address} arrived, but this sketch doesn't use it (it uses %{used})",
               ja: "asobi: %{address} が届きましたが、このスケッチは使っていません（使っているのは %{used}）")
  Say.add(:osc_unused_none,
               en: "asobi: %{address} arrived, but this sketch uses no OSC now",
               ja: "asobi: %{address} が届きましたが、いまのスケッチは OSC を使っていません")
  # Sending OSC (DESIGN.md section 18): said once the sketch does.
  Say.add(:osc_sending,
               en: 'asobi: sending OSC to %{to} (%{used}). In Sonic Pi:  sync "/osc*%{first}"',
               ja: 'asobi: OSC を %{to} へ送ります（%{used}）。Sonic Pi なら sync "/osc*%{first}"')
  Say.add(:osc_send_failed,
               en: "asobi: couldn't start the small program that sends OSC in time with the loops, so the loops send nothing. " \
                   "The picture plays on. Save the file to try again",
               ja: "asobi: くり返しに合わせて OSC を送る小さなプログラムを起こせなかったので、くり返しからは何も送りません。" \
                   "絵はそのまま動きます。ファイルを保存すると、もう一度試します")
  Say.add(:osc_to_missing,
               en: "asobi: couldn't find %{host}, so no OSC is sent. The picture plays on. Is it on the same network? " \
                   "Save the file to look again, or write its number, like:  asobi sketch.rb --osc-to 192.168.1.5:%{port}",
               ja: "asobi: %{host} が見つからないので、OSC は送りません。絵はそのまま動きます。同じネットワークにつながっていますか。" \
                   "ファイルを保存するともう一度探します。番号で書くこともできます。例：asobi sketch.rb --osc-to 192.168.1.5:%{port}")
  Say.add(:osc_to_itself,
               en: "asobi: this sketch sends OSC to %{to}, but that is where asobi itself listens, so nothing is sent. " \
                   "Pick another number, like:  asobi sketch.rb --osc-to %{other}",
               ja: "asobi: このスケッチは OSC を %{to} へ送りますが、そこは asobi 自身が待っているところなので、何も送りません。" \
                   "別の番号にしてください。例：asobi sketch.rb --osc-to %{other}")

  # The live view: a tiny HTTP server (standard library only) that serves the
  # player page and streams Reels to every open browser tab (Server-Sent
  # Events). It also serves the song a sketch plays (play "song.mp3") at
  # /song/ID, in pieces when the browser asks for them (Range), as media
  # players do, and the photos it shows (image "cat.jpg") at /image/ID: not
  # the files but asobi's copies, without what a camera wrote down about you.
  # Once a sketch uses OSC (values.osc), it listens for OSC over UDP too
  # (OSCIn) and passes on what the picture uses, as "osc" events on the same
  # stream. When a sketch sends OSC (its reel has sends), the page tells
  # when, and Ruby sends it (OSCOut). This is the only file that uses sockets
  # and threads, but for the process that sends the loops (osc_out.rb).
  #
  #   GET /            the live view (lib/asobi/web/live.html, the player inside)
  #   GET /stage       the same page as a stage window for a projector: no
  #                    buttons, never a sound (the page tells the two apart)
  #   GET /events      the Reels, as Server-Sent Events (and "osc" events);
  #                    ?w=NAME: the window's name, for what it sends
  #   POST /send       from the page: its clock, and what there is to send
  #                    over OSC (JSON; see OSCOut)
  #   POST /code       from the page: the sketch as it was written there. The
  #                    only thing that ever writes a file, and what it writes
  #                    runs as Ruby: see Server#write_back
  #   GET /song/ID     the song a sketch named in play
  #   GET /image/ID    a photo or a logo a sketch named in image
  #   GET /words       asobi's words (JSON), for tinting the code
  #   GET /web/NAME    the page's own modules: only the files in WEB_FILES
  module Live
    HOST = "127.0.0.1"
    HOST6 = "::1"        # this computer over IPv6: what "localhost" is to some OSC senders
    ANYWHERE = "0.0.0.0" # OSC from other devices too (--osc-lan)
    DEFAULT_PORT = 4567
    DEFAULT_OSC_PORT = 4568 # next to the live view; clear of Sonic Pi (4560), Tidal and Strudel (57120)
    PORT_TRIES = 20
    # The OSC addresses a reel may name (as the Ruby side and check.js
    # allow), and how many.
    OSC_ADDRESS = %r{\A/[A-Za-z0-9_.\/-]{1,63}\z}
    OSC_MAX = 16
    TELL_UNUSED = 32 # unused addresses told about while the sketch uses the same ones (a flood says no more)
    LATE = 32        # pictures a tab may be behind; after that it is let go, and asks for the newest
    BEHIND = 4_096   # OSC events a tab may be behind; more are not queued for it (a picture always is)
    BATCH = 256      # events written to a tab at once
    OLD = 3          # windows of earlier runs that may go on in a browser: with the new one, a stage and what is sent, 6 connections
    TELLING = 4_096  # bytes of JSON in one POST /send, at most
    WRITING = 524_288 # and in one POST /code: the sketch, as it was and as it is now
    # The first half of a character in JSON ("\ud83d") without the second: a
    # json from before 2.10 makes another character of it and what follows.
    HALF = /(?<!\\)(?:\\\\)*\\u[dD][89abAB]\h\h(?!\\u[dD][c-fC-F]\h\h)/
    LINE = 65_536    # bytes in one header of a request, at most (cookies of others on this computer come too)
    HEARTBEAT = 15    # seconds between keep-alive comments
    POLL = 0.05       # seconds between looks at the sketch files
    SETTLE = 0.05     # seconds a saved file has to stay as it is before it is read
    HALF_SAVED = 1.0  # seconds a file that has just become empty or gone may take to come back (see settled)
    SLICE = 0.05      # seconds per piece when building a whole Reel in the background
    STOP_GRACE = 0.5  # seconds to wait for a cooperative stop before interrupting a stuck frame
    EVAL_TIMEOUT = 15   # seconds the sketch may run up to its first picture (the preview), as in the playground
    FINISH_TIMEOUT = 60 # seconds one slice of a whole-Reel build may take (no limit for the whole), as in the playground
    PAGE = File.join(__dir__, "web", "live.html")
    PLACEHOLDER = "/*ASOBI_PLAYER_JS*/"
    # The browser files the page loads (the flat and side views, shared with
    # the site's stage window, the check and painter of Canvas reels, and the
    # screen effects), by the address it asks for. Only these are ever served:
    # the address is a key here, never part of a path.
    WEB_FILES = %w[flat.js flat.css grain.js code.js subtitles.js side.js tint.js check.js paint.js screen.js write.js].to_h do |name|
      type = name.end_with?(".css") ? "text/css; charset=utf-8" : "text/javascript; charset=utf-8"
      ["/web/#{name}", [File.join(__dir__, "web", name), type].freeze]
    end.freeze

    # A header of every answer: a page of another site cannot show or play what
    # is here. Nor can it find out what is in a sketch on this computer: its
    # browser says the same of a photo that is not there.
    OURS = "Cross-Origin-Resource-Policy: same-origin\r\n"
    # The headers of a photo (GET /image/ID). The address is made of what is
    # in the file, so a browser may keep it for an hour. An SVG that somebody
    # opens by itself is a page: one that runs nothing and asks for nothing.
    IMAGE_HEADERS = "Cache-Control: private, max-age=3600\r\nX-Content-Type-Options: nosniff\r\n" \
                    "Content-Security-Policy: default-src 'none'; style-src 'unsafe-inline'; sandbox\r\n"

    # Raised by Timeout inside Live so a sketch's own `rescue` cannot swallow it.
    class TimedOut < Exception; end # rubocop:disable Lint/InheritException
    # Raised only if a background slice stays stuck past STOP_GRACE on a newer save.
    class Cancelled < Exception; end # rubocop:disable Lint/InheritException

    module_function

    # Blocking. Evaluate the sketch, serve it, and follow the file (and any
    # local .rb files it required under its folder) until Ctrl-C (or until
    # the server is stopped). Yields the server once it is ready. +initial+
    # is a Reel already made from this run of the script, which began at
    # +began+ (when it is a pending preview, Sketch.finish_some has the
    # rest). +timeout+: seconds
    # the sketch may run up to its preview; +finish_timeout+: seconds one
    # slice of the whole Reel may take. +osc_port+: where OSC is listened
    # for once the sketch uses it (0: any free port); +osc_lan+: from other
    # devices too; +osc_to+: where the sketch's own OSC goes, as [host, port]
    # (nil: Sonic Pi on this computer). What the live view says goes to +out+.
    #
    # No Ruby Reel is kept once it is pushed (here, in watch, or by the
    # helper: see Builder#push_if_active): the server keeps its JSON.
    def run(path, port: DEFAULT_PORT, open: true, initial: nil, began: Time.now, out: $stdout,
            timeout: EVAL_TIMEOUT, finish_timeout: FINISH_TIMEOUT, osc_port: DEFAULT_OSC_PORT, osc_lan: false, osc_to: nil)
      path = Sketch.expand_path(path)
      Sketch.live = true
      server = Server.new(port:, osc_port:, osc_lan:, osc_to:, out:, sketch: path)
      main_stamp = initial ? stamps([path], read_after: began)[path] : stamp(path)
      initial ||= evaluate(path, timeout:)
      # Said before the first push, so a line about OSC (said by the
      # push) comes after it.
      out.puts Say.text(:live_ready, file: File.basename(path), url: open && opens_unseen? ? server.url : server.own_url)
      out.flush
      pending, code = server.push(initial).values_at("pending", "code")
      initial = nil # let it go: this method lasts as long as the live view
      deps = local_requires(path)
      seen = { path => main_stamp }.merge(stamps(deps, read_after: began))
      builder = pending ? finish_later(server, path:, code:, finish_timeout:) : nil
      open_browser(opens_unseen? ? server.own_url : server.url) if open
      yield server if block_given?
      watch(path, server, seen, builder, deps:, timeout:, finish_timeout:)
    rescue Interrupt
      out.puts
      out.puts Say.text(:live_bye)
    ensure
      server&.stop
    end

    # Non-blocking, for irb: the server object (push, stop, url). OSC as in run.
    def start(port: DEFAULT_PORT, open: true, announce: false, out: $stdout,
              osc_port: DEFAULT_OSC_PORT, osc_lan: false, osc_to: nil)
      server = Server.new(port:, osc_port:, osc_lan:, osc_to:, out:)
      if announce
        out.puts Say.text(:live_ready_irb, url: server.url)
        out.flush
      end
      open_browser(server.url) if open
      server
    end

    # Poll the sketch and its local required .rb files; when any changes (and
    # has settled), reload the local files, evaluate and push.
    #
    # A motion arrives in two pushes: first a quick preview (one frame,
    # "pending"), then the whole Reel, made in small slices (Sketch.finish_some)
    # by a helper thread while this loop keeps watching. If a file is saved
    # again before the whole Reel is ready, the helper is asked to stop
    # cooperatively and never pushes, and the newest files are evaluated instead.
    def watch(path, server, seen = stamps([path]), builder = nil, deps: [],
              timeout: EVAL_TIMEOUT, finish_timeout: FINISH_TIMEOUT)
      seen = { path => seen } unless seen.is_a?(Hash)
      until server.stopped?
        wrote = server.written(POLL)
        files = [path, *deps]
        now = stamps(files)
        next if now[path].nil? || now == seen

        # (What the page has written is there as a whole: nothing to wait for.
        # Anything else that changed may be an editor in the middle of it.)
        now = settled(files, seen, now) unless wrote && now == seen.merge(path => wrote)
        next if now[path].nil?

        stop(builder) # a newer save: stop building the out-of-date whole Reel
        unload(deps)
        began = Time.now
        # (only what is needed of the Reel, which the next save would
        # otherwise keep alive while the sketch runs again)
        failed, pending, code = server.push(evaluate(path, timeout:)).values_at("error", "pending", "code")
        loaded = local_requires(path)
        deps = failed ? (deps | loaded) : loaded
        seen = now.slice(path, *deps).merge(stamps(deps - now.keys, read_after: began))
        builder = pending ? finish_later(server, path:, code:, finish_timeout:) : nil
      end
    ensure
      stop(builder)
    end

    # The stamps of +files+ once the editor has finished writing: when they
    # stay the same for a moment. Many editors save by emptying the file (or
    # taking it away) and then writing it, so a file that had something in it
    # (+seen+) and is now empty or gone is most likely half saved: it gets
    # HALF_SAVED seconds to come back before it is taken as it is.
    def settled(files, seen, now)
      patience = (HALF_SAVED / SETTLE).round
      loop do
        sleep SETTLE
        later = stamps(files)
        half = files.any? { |file| written?(seen[file]) && !written?(later[file]) }
        return later if half ? (patience -= 1).zero? : later == now

        now = later
      end
    end

    # Does this stamp say there is something in the file?
    def written?(stamp) = !stamp.nil? && stamp.last.positive?

    # Evaluate a sketch file with a timeout so an endless loop never locks up
    # the live view; the browser keeps the last good picture and shows the error.
    def evaluate(path, timeout: EVAL_TIMEOUT)
      code = begin
        File.read(path, encoding: "UTF-8")
      rescue SystemCallError, EncodingError
        nil
      end
      Timeout.timeout(timeout, TimedOut) { Sketch.evaluate(path, preview: true) }
    rescue TimedOut
      Sketch.forget
      Reel.error(Messages.text(:live_timeout, file: File.basename(path), seconds: Asobi.fmt(timeout)), code:)
    end

    # A helper that builds the whole Reel in slices (Sketch.finish_some) and
    # pushes it unless stopped first. As in the playground, it gives up only
    # when one slice takes more than +finish_timeout+ seconds, so a long
    # build that keeps going always finishes.
    def finish_later(server, path: "sketch.rb", code: nil, finish_timeout: FINISH_TIMEOUT)
      Builder.new(server, path:, code:, slice_timeout: finish_timeout)
    end

    # Ask a finish_later helper to stop and wait until it has stopped, so it
    # can never push after what comes next.
    def stop(builder)
      builder&.stop
    end

    # Local .rb files loaded under the sketch's folder (via require_relative
    # or require), and those the last run stopped in: the sketch's own parts.
    # Never the sketch itself, asobi's
    # own library, or a file from where libraries live (the load path, gems,
    # Ruby's own library), unless that place is the sketch's folder or holds
    # it (ruby -I. play.rb).
    def local_requires(path)
      expanded = Sketch.expand_path(path)
      roots = folders(File.dirname(expanded))
      own = [expanded, File.expand_path("../asobi.rb", __dir__)].flat_map { spellings(_1) }
      libraries = library_dirs.map { folders(_1) }.reject { |lib| roots.any? { _1.start_with?(*lib) } }
      skip = [*folders(__dir__), *libraries.flatten]
      ($LOADED_FEATURES | Sketch.stopped_in).map { Sketch.utf8_path(_1) }.select do |file|
        file.end_with?(".rb") && file.start_with?(*roots) && !file.start_with?(*skip) && !own.include?(file)
      end
    end

    # Where libraries are loaded from: the load path, gems, Ruby's own library.
    def library_dirs
      gems = defined?(Gem) ? Gem.path : []
      ruby = RbConfig::CONFIG.values_at("rubylibdir", "archdir", "sitedir", "vendordir")
      [*$LOAD_PATH, *gems, *ruby].compact.map(&:to_s).reject(&:empty?)
    end

    # A path as written and with its links followed (on macOS /tmp is /private/tmp).
    def spellings(path)
      path = Sketch.expand_path(path)
      [path, (File.realpath(path) rescue path)].uniq
    end

    # The same for a folder, ending in "/" so that /a/b never takes in /a/bc.
    def folders(dir) = spellings(dir).map { File.join(_1, "") }

    # Drop local required files from $LOADED_FEATURES so require_relative reads
    # them again on the next evaluation. The top-level constants they made
    # first (class Planet, PALETTE = ...) go too, so the next evaluation makes
    # them afresh: no "superclass mismatch", no "already initialized constant".
    # So do their top-level methods (def petal ...): one that is no longer
    # there is missed, as it would be the next time asobi starts.
    def unload(paths)
      files = paths.flat_map { spellings(_1) }
      theirs = ->((file)) { file && files.include?(Sketch.utf8_path(file)) }
      Object.constants(false).each do |name|
        Object.send(:remove_const, name) if theirs.(Object.const_source_location(name))
      end
      [*Object.private_instance_methods(false), *Object.instance_methods(false)].each do |name|
        Object.send(:remove_method, name) if theirs.(Object.instance_method(name).source_location)
      end
      $LOADED_FEATURES.delete_if { paths.include?(Sketch.utf8_path(_1)) }
    end

    # What tells whether each file was saved again. +read_after+: they were
    # read some time after it, so one saved since then may not be what was
    # read. It has no stamp: the next look finds it changed.
    def stamps(paths, read_after: nil)
      paths.to_h { [_1, stamp(_1)] }.transform_values { |stamp| stamp unless read_after && stamp && stamp.first > read_after }
    end

    def stamp(path)
      stat = File.stat(path)
      [stat.mtime, stat.size]
    rescue SystemCallError
      nil # briefly missing while an editor saves
    end

    # Puts +code+ into the file at +path+ when that still says +was+, and
    # answers nil; else answers what it says, and leaves it. The file itself is
    # written, never another one put in its place: its rights and its links
    # stay. So do its line ends (between the page and here they are "\n").
    # Raises a SystemCallError when it cannot be written, and an EncodingError
    # when it isn't UTF-8: nobody has seen then what is in it.
    def rewrite(path, was, code, again: true)
      raise Errno::ENOENT unless File.file?(path)

      File.open(path, "r+b") do |file|
        file.sync = true
        wait_for_others(file)
        before = file.read
        text = before.dup.force_encoding(Encoding::UTF_8)
        raise EncodingError unless text.valid_encoding?

        now = lines(text)
        return now unless now == lines(was)

        code = lines(code)
        code = code.gsub("\n", "\r\n") if text.scan("\r\n").size * 2 > now.count("\n")
        begin
          fill(file, code.b)
          raise Errno::ESTALE unless File.identical?(file, path) || File.binread(path) == code.b
        rescue SystemCallError
          fill(file, before) rescue nil # the disk is full, or this is not the sketch any more: as it was
          raise
        end
      end
      nil
    rescue Errno::ESTALE # an editor has put its own file there meanwhile: what does that one say?
      again ? rewrite(path, was, code, again: false) : raise
    end

    # Until no other asobi with the same sketch is writing it: from here on
    # they wait for this one. Two seconds at most, and where a file cannot be
    # locked, not at all.
    def wait_for_others(file)
      40.times { file.flock(File::LOCK_EX | File::LOCK_NB) ? break : sleep(0.05) }
    rescue SystemCallError, NotImplementedError
      nil
    end

    # +text+ with "\n" at the end of every line, as a browser has it.
    def lines(text) = text.gsub(/\r\n?/, "\n")

    # The new bytes first, then the end: the file is never empty on the way.
    def fill(file, bytes)
      file.rewind
      file.write(bytes)
      file.truncate(bytes.bytesize)
    end

    # Builds the whole Reel of a motion in small slices (Sketch.finish_some) on
    # a helper thread, stopping cooperatively when a newer save arrives. It
    # gives up only when one slice takes more than +slice_timeout+ seconds
    # (a loop that never ends?); the whole build has no time limit. The
    # thread gives way to the others (its priority): Ruby runs one at a time,
    # and OSC on its way should not wait for the picture.
    class Builder
      def initialize(server, path:, code:, slice: SLICE, slice_timeout: FINISH_TIMEOUT)
        @mutex = Mutex.new
        @cancelled = false
        @server = server
        @path = path
        @code = code
        @slice = slice
        @slice_timeout = slice_timeout
        @thread = Thread.new { work }
        @thread.priority = -3
        @thread.report_on_exception = false
      end

      def stop
        @mutex.synchronize { @cancelled = true }
        unless @thread.join(STOP_GRACE)
          @thread.raise(Cancelled)
          @thread.join
        end
        Sketch.forget
      end

      private

      def cancelled? = @mutex.synchronize { @cancelled }

      # Push +reel+ unless stopped, and answer nil: what the helper's thread
      # answers is kept as long as the helper is (until the next save), and
      # the whole Ruby reel of a big motion is a great many small objects
      # (galaxy's: about 530,000) that every garbage collection of the next
      # build would go through. The server keeps only the JSON.
      def push_if_active(reel)
        @mutex.synchronize { @server.push(reel) unless @cancelled }
        nil
      end

      def work
        until cancelled?
          whole = Timeout.timeout(@slice_timeout, TimedOut) { Sketch.finish_some(@slice) { cancelled? } }
          return push_if_active(whole) if whole
          return unless Sketch.waiting?
        end
      rescue Cancelled
        nil
      rescue TimedOut
        Sketch.forget
        message = Messages.text(:live_timeout, file: File.basename(@path), seconds: Asobi.fmt(@slice_timeout))
        push_if_active(Reel.error(message, code: @code))
      end
    end

    # Can a browser be opened here without anybody else on this computer
    # seeing where? The address may have the key in it that lets a window
    # write the sketch (Server#own_url), and what a program is started with is
    # shown to everybody (ps), but on Windows. On a Mac, osascript reads it
    # instead (see open_browser). Elsewhere the address with the key is only
    # said in the terminal, as when no browser is opened at all.
    def opens_unseen? = ENV["ASOBI_BROWSER"] != "0" && RbConfig::CONFIG["host_os"].match?(/darwin|mswin|mingw|cygwin/)

    def open_browser(url)
      return if ENV["ASOBI_BROWSER"] == "0"

      quiet = { out: File::NULL, err: File::NULL }
      pid =
        case RbConfig::CONFIG["host_os"]
        when /darwin/
          IO.pipe do |script, writer|
            writer.puts %(open location "#{url}")
            writer.close
            Process.spawn("/usr/bin/osascript", in: script, **quiet)
          end
        when /mswin|mingw|cygwin/ then Process.spawn("cmd", "/c", "start", "", url, **quiet)
        else Process.spawn("xdg-open", url, **quiet)
        end
      Process.detach(pid)
    rescue SystemCallError
      nil # no browser to open; the URL was printed
    end

    def page
      @page ||= File.read(PAGE, encoding: "UTF-8").sub(PLACEHOLDER) { Reel.player_js }
    end

    # asobi's words, for tinting the code in the page (tint.js marks them as
    # the site's reference does). Read from the library as it is loaded, so a
    # new word shows up by itself: the shape words, every word a picture
    # answers (changing, colouring, arranging, moving, reacting, saving: Art),
    # the sketch words (show, play, send_osc) and to_art. Nothing internal:
    # helpers are not public in these modules.
    def words
      sketch = [ShowWord, PlayWord, SendOscWord].flat_map { _1.private_instance_methods(false) }
      to_art = defined?(CoreExt::ToArt) ? CoreExt::ToArt.public_instance_methods(false) : []
      motion = MOTION_WORDS.select { Motion.method_defined?(_1) }
      names = Shapes.public_instance_methods(false) + Art.public_instance_methods(false) + sketch + to_art + motion
      names -= NOT_WORDS
      names.map(&:to_s).grep(/\A[a-z_][a-z0-9_]*[?!]?\z/).uniq.sort
    end

    # Words a sketch writes on a motion (the site lists them with the motion
    # words); the rest of Motion's methods are the library's own.
    MOTION_WORDS = %i[at].freeze

    # Public on a picture, but not words to play with: Ruby's own picking names
    # (Array and Many have them too) and measuring/saving helpers the site's
    # reference leaves out.
    NOT_WORDS = (Node::PICKING + %i[width height svg]).freeze

    # The piece of a file of +size+ bytes that a Range header asks for:
    #
    #   nil                     no header, or one this server does not follow
    #                           (several ranges, another unit): send it all
    #   [from, to]              those bytes, both ends in ("bytes=0-99",
    #                           "bytes=100-" to the end, "bytes=-100" the last 100)
    #   [:unsatisfiable, nil]   nothing of the file is in it (416)
    def byte_range(header, size)
      found = /\Abytes=(\d*)-(\d*)\z/.match(header.to_s.strip)
      return nil unless found

      first, last = found.captures
      return nil if first.empty? && last.empty?

      if first.empty? # the last +last+ bytes
        count = last.to_i
        return [:unsatisfiable, nil] if count.zero? || size.zero?

        return [[size - count, 0].max, size - 1]
      end

      from = first.to_i
      to = last.empty? ? size - 1 : [last.to_i, size - 1].min
      return nil if !last.empty? && last.to_i < from # not a range at all: ignored, as HTTP says
      return [:unsatisfiable, nil] if from >= size

      [from, to]
    end

    # The OSC addresses a good reel uses (its "values" => { "osc" => [...] }),
    # in its order; none when it uses no OSC.
    def osc_addresses(reel)
      values = reel["values"] if reel.is_a?(Hash)
      list = values["osc"] if values.is_a?(Hash)
      return [] unless list.is_a?(Array)

      list.select { _1.is_a?(String) && _1.match?(OSC_ADDRESS) }.uniq.first(OSC_MAX).map(&:-@).freeze
    end

    # What a reel sends (its "sends": Asobi::Sendings); none when that is
    # anything else.
    def sends(reel)
      list = reel["sends"]
      list.is_a?(Array) && list.all?(Sending) ? list : []
    end

    # Is this address (a number) this computer's own?
    def here?(address)
      address.start_with?("127.") || [ANYWHERE, *Socket.ip_address_list.map(&:ip_address)].include?(address)
    end

    # This computer's addresses on a home or office network (private IPv4,
    # not the loopback), for the senders on other devices.
    def lan_addresses
      Socket.ip_address_list.select { _1.ipv4? && !_1.ipv4_loopback? && _1.ipv4_private? }.map(&:ip_address).uniq
    rescue SocketError, SystemCallError
      []
    end

    # Listens for OSC on one UDP port, over IPv4 and over IPv6: a sender
    # told "localhost" may try ::1 only (Sonic Pi 5.1 on macOS does), and
    # UDP never says that nobody was there. A thread for each socket
    # receives (OSC.read reads each packet), and one more holds back the
    # messages a bundle times for later, until their time. Each message goes
    # to the block, from one of these threads, with its time (Unix seconds:
    # as its bundle says, else as it came in). At most RATE messages a second
    # and WAITING held back, both sockets together; the rest are dropped.
    class OSCIn
      RATE = 2_000
      WAITING = 10_000

      attr_reader :host, :port

      # Raises a SystemCallError (Errno::EADDRINUSE, Errno::EACCES ...)
      # when the port cannot be had over IPv4. +port+ 0: any free port.
      # +lan+ opens IPv4 to other devices; IPv6 is this computer only,
      # always.
      def initialize(port: DEFAULT_OSC_PORT, lan: false, &deliver)
        @host = lan ? ANYWHERE : HOST
        @deliver = deliver
        @mutex = Mutex.new
        @due = ConditionVariable.new
        @waiting = [] # in the order of their time
        @stopped = false
        @second = nil
        @count = 0
        @sockets = []
        @threads = []
        @sockets << bound(Socket::AF_INET, @host, port)
        @port = @sockets.first.addr[1]
        begin
          @sockets << bound(Socket::AF_INET6, HOST6, @port)
        rescue SocketError, SystemCallError
          nil # no IPv6 here, or the port is taken there: IPv4 is enough
        end
        @sockets.each { |socket| @threads << Thread.new { receive(socket) } }
        @threads << Thread.new { hold_back }
        @threads.each { _1.report_on_exception = false }
      rescue Exception # whatever it was (Ctrl-C too), no socket stays open
        stop
        raise
      end

      def stop
        @mutex.synchronize do
          return if @stopped

          @stopped = true
          @due.signal
        end
        @sockets.each do |socket|
          socket.close
        rescue IOError, SystemCallError
          next # the other one still has to close
        end
        @threads.each { _1.join(1) || _1.kill }
        nil
      end

      def stopped? = @stopped

      private

      # A UDP socket on this address and port; none stays open when the
      # port cannot be had.
      def bound(family, host, port)
        socket = UDPSocket.new(family)
        socket.bind(host, port)
        socket
      rescue StandardError
        socket&.close
        raise
      end

      def receive(socket)
        buffer = String.new(capacity: OSC::MAX_PACKET) # one buffer for every packet
        loop do
          socket.recv(OSC::MAX_PACKET, 0, buffer)
          now = Time.now.to_f
          OSC.read(buffer, now:).each do |message|
            break unless allowed?

            message.at ? wait(message) : @deliver.call(message, now)
          end
        rescue IOError, SystemCallError
          break # closed
        rescue StandardError
          next # whatever a packet trips, the listening goes on: it is a show
        end
      end

      # Counts one more message in this second, from either socket (so
      # under the lock): false past RATE.
      def allowed?
        @mutex.synchronize do
          now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          if @second.nil? || now - @second >= 1
            @second = now
            @count = 0
          end
          (@count += 1) <= RATE
        end
      end

      def wait(message)
        @mutex.synchronize do
          return if @waiting.size >= WAITING

          index = @waiting.bsearch_index { _1.at > message.at } || @waiting.size
          @waiting.insert(index, message)
          @due.signal if index.zero?
        end
      end

      def hold_back
        while (due = @mutex.synchronize { take_due })
          due.each do |message|
            @deliver.call(message, message.at)
          rescue StandardError
            next
          end
        end
      end

      # Under the lock: the messages whose time has come, once there are
      # some; nil once stopped.
      def take_due
        until @stopped
          now = Time.now.to_f
          count = @waiting.bsearch_index { _1.at > now } || @waiting.size
          return @waiting.shift(count) if count.positive?

          @due.wait(@mutex, @waiting.empty? ? nil : @waiting.first.at - now)
        end
        nil
      end
    end

    # Sends what the picture sends (the "sends" of the last good whole reel:
    # Asobi::Sendings, DESIGN.md section 18) over OSC, to one place.
    #
    # However many windows are open, one decides: the one used last (a stage
    # window only while there is no other). Its page's clock says when the
    # loops start; they are sent by a process of their own (osc_out.rb),
    # which runs only while the picture has such loops. A reaction is sent as
    # its page says that it happened, a send_osc when it is another number
    # there than the last one sent.
    #
    # What there is to say goes to the block, as Say has it (a key, its words).
    class OSCOut
      TO = [HOST, 4560].freeze # Sonic Pi, on this computer
      LOOPS = File.join(__dir__, "osc_out.rb")
      NAME = /\A[a-z0-9]{1,32}\z/ # a window's name
      FIELDS = %w[w stage used clock beat reel sends hit bye].freeze # of what a window tells
      DRIFT = 0.005 # seconds: a clock told again within this is as it was
      SAME = 1.0    # seconds between the times of one computer; more: another computer's window
      SPEEDS = (1e-9..1e9) # how fast the beat's clock goes, 1 as fast as the page's

      # +streams+: how many /events it has open. +told+: when it told how it
      # stands (its Date.now()). +zero+: when its page's clock was at 0, by this
      # computer's (nil: it stands). +beat+: [when the beat's clock was at 0,
      # how fast it goes], nil when the beat does not come from outside.
      # +used+: larger, later; nil until it has told its clock. +follows+:
      # number => the bytes of that send_osc there.
      Window = Struct.new(:streams, :stage, :told, :zero, :beat, :used, :follows)

      # +to+: [host, port], or nil for TO. +own+: the port asobi listens on
      # for OSC here, which it never sends to.
      def initialize(to: nil, own: nil, &say)
        @host, @port = to || TO
        @own = own
        @say = say
        @mutex = Mutex.new
        @windows = {}    # name => Window, while its /events is open
        @uses = 0
        @sends = []
        @reel = nil      # the number of the reel they are from
        @loops = []      # the loops among them, as osc_out.rb reads them
        @last = {}       # number => the bytes last sent for it (a send_osc)
        @announced = []  # the addresses told about
        @address = nil   # where to, once found; false: nowhere (asobi itself)
        @socket = nil
        @looking = false # for +host+, in a thread
        @child = nil     # the loops' process
        @told = {}       # what it knows
        @failed = false  # it cannot be had (until the next picture)
        @stopped = false
      end

      # Where to, as it was asked for: "ipad.local:9000".
      def to = "#{@host}:#{@port}"

      # The picture sends +sends+ from now on, in the reel of this number.
      # The same again (a save that changed something else) goes on as it was.
      def use(sends, reel)
        loops = loops_of(sends)
        update do
          @reel = reel
          @failed = false
          unless sends.eql?(@sends) # (not ==: 1 and 1.0 are two messages)
            @sends = sends
            @loops = loops
            [@last, *@windows.each_value.map(&:follows)].each(&:clear)
          end
          aim unless sends.empty? || @looking || !@address.nil?
        end
      end

      # A window's /events opened, or closed. (Its browser may open it again
      # before the end of the old one shows.)
      def open(name) = update { (@windows[name] ||= Window.new(0, false, nil, nil, nil, nil, {})).streams += 1 }

      def close(name)
        update do
          window = @windows[name] or next
          @windows.delete(name) unless (window.streams -= 1).positive?
        end
      end

      # What a window tells (the JSON of POST /send): how it stands, as it
      # changes and once a second, or a reaction as it happens.
      #
      #   w      its name
      #   stage  is it a stage window?
      #   used   is it the one in use (it has the focus)?
      #   clock  [seconds on its page's clock, Date.now() then, does it stand?]
      #   beat   [seconds on the beat's clock then, how fast it goes (1: as the
      #          page's)], null: no beat from outside
      #   reel   the number of the reel it shows (the SSE id)
      #   sends  [[number, value ...], ...]: what the reel sends and its values
      #          (0 to 1) as they are now
      #   hit    the number of the reaction that happened, one of sends
      #   bye    it closes
      #
      # Answers :ok, :unknown (no such window is open) or :bad (not like
      # that: then nothing at all is sent).
      def hear(news)
        return :bad unless readable?(news)

        answer = :ok
        update do
          window = @windows[news["w"]] or next answer = :unknown
          fresh = [nil, @reel.to_s].include?(news["reel"]) # (else of the picture before)
          sends = fresh ? bytes_of(news) || (next answer = :bad) : {}
          window.stage ||= news["stage"]
          window.used = (@uses += 1) if news["used"] || (news["clock"] && !window.used)
          if (hit = news["hit"]) # (the click that brings its window to the front too)
            transmit(sends[hit]) if fresh && window.equal?(current)
          else
            stand(window, news, sends)
          end
        end
        answer
      end

      def stop
        @mutex.synchronize do
          @stopped = true
          rest
          @socket&.close
          @socket = nil
        end
        nil
      end

      private

      # Changes something under the lock; then what follows from it is sent,
      # the loops' process hears of it, and what there is to say is said.
      def update
        said = @mutex.synchronize do
          next [] if @stopped

          yield
          follow
          [*announce, *tell]
        end
        said.each { |key, vars| @say.call(key, vars) }
      end

      # ---- the windows ----

      # The window that decides, or nil.
      def current = @windows.each_value.select(&:used).max_by { [_1.stage ? 0 : 1, _1.used] }

      # Takes how +window+ stands. (Each telling comes on its own connection,
      # so one may overtake another: an older one counts no more.)
      def stand(window, news, sends)
        if (clock = news["clock"])
          return if window.told && (window.told - clock[1]).between?(1, SAME * 1000)

          window.told = clock[1]
          now = seen(clock[1])
          zero = now - clock[0] unless clock[2]
          window.zero = zero unless near?(zero, window.zero)
          beat = news["beat"]&.then { |seconds, speed| [now - seconds / speed.to_f, speed] }
          window.beat = beat unless beat && beat[1] == window.beat&.last && near?(beat[0], window.beat[0])
        end
        window.zero = window.used = nil if news["bye"]
        window.follows.update(sends.select { |number, _| @sends[number].on == :change })
      end

      # When a page's Date.now() was +milliseconds+, by this computer's clock.
      def seen(milliseconds)
        late = Time.now.to_f - milliseconds / 1000.0
        late = 0 if late.abs > SAME
        Process.clock_gettime(Process::CLOCK_MONOTONIC) - late
      end

      def near?(zero, other) = zero && other && (zero - other).abs <= DRIFT

      def readable?(news)
        return false unless news.is_a?(Hash) && (news.keys - FIELDS).empty? && NAME.match?(news["w"].to_s)
        return false unless news.values_at("stage", "used", "bye").all? { [nil, true, false].include?(_1) }
        return false unless [NilClass, String].include?(news["reel"].class) && [NilClass, Integer].include?(news["hit"].class)

        clock, beat, sends = news.values_at("clock", "beat", "sends")
        (clock.nil? || clock?(clock)) && (beat.nil? || beat?(beat)) && (sends.nil? || (sends.is_a?(Array) && sends.all? { send?(_1) }))
      end

      def clock?(clock)
        clock.is_a?(Array) && clock.size == 3 && clock.first(2).all? { _1.is_a?(Numeric) && _1.abs < 1e15 } &&
          [true, false].include?(clock.last)
      end

      def beat?(beat)
        beat.is_a?(Array) && beat.size == 2 && beat.all?(Numeric) && beat[0].abs < 1e15 && SPEEDS.cover?(beat[1])
      end

      def send?(list)
        return false unless list.is_a?(Array)

        number, *values = list
        number.is_a?(Integer) && number.between?(0, Canvas::MAX_SENDS - 1) && values.all? { _1.is_a?(Numeric) && _1.between?(0, 1) }
      end

      # ---- what is sent ----

      # What a window tells of the picture's sends: number => its bytes with
      # those values (a loop's are not from there: none). Nil when the picture
      # has no such send, or no such reaction to have happened.
      def bytes_of(news)
        told = (news["sends"] || []).to_h do |number, *values|
          sending = @sends[number]
          return unless sending && sending.values.size == values.size

          [number, (OSC.write(sending.address, sending.filled(values)) unless sending.on == :loop)]
        end
        hit = news["hit"]
        told unless hit && !(told[hit] && @sends[hit].on == :reaction)
      end

      # The send_oscs go as the window that decides has them, each when it is
      # another than the last one.
      def follow
        return unless @address && (follows = current&.follows)

        follows.each { |number, bytes| transmit(@last[number] = bytes) unless @last[number] == bytes }
      end

      # Nobody there, no network: the next one may arrive.
      def transmit(bytes)
        @socket&.send(bytes, 0, @address)
      rescue SystemCallError, IOError
        nil
      end

      # ---- where to ----

      # Finds the address, once: a number at once, a name (ipad.local) in a
      # thread, as that may take seconds. Until then nothing is sent.
      def aim
        return found(look_up) if @host.match?(/\A[\d.]+\z/)

        @looking = true
        Thread.new do
          place = look_up
          update do
            @looking = false
            found(place)
          end
        end
      end

      def look_up
        %i[INET INET6].lazy.filter_map { |family| Addrinfo.getaddrinfo(@host, @port, family, :DGRAM).first rescue nil }.first
      end

      def found(place)
        return @news = [:osc_to_missing, { host: @host, port: @port }] unless place

        if @port == @own && Live.here?(place.ip_address)
          @address = false
          return @news = [:osc_to_itself, { to:, other: @own == 9000 ? 9001 : 9000 }]
        end
        @socket = Socket.new(place.pfamily, Socket::SOCK_DGRAM, 0)
        @address = place
      end

      # What to say about where it goes, when that is new.
      def announce
        news, @news = @news, nil
        return [news] if news

        used = @sends.map(&:address).uniq
        return if !@address || used == @announced

        @announced = used
        [[:osc_sending, { to:, used: used.join(" "), first: used.first }]] unless used.empty?
      end

      # ---- the loops ----

      # The loops among +sends+, as osc_out.rb reads them.
      def loops_of(sends)
        sends.select { _1.on == :loop }.flat_map do |sending|
          sending.loops.map do |every, starts, *beats|
            [every, starts.map { |at, number| [at, [OSC.write(sending.address, [*sending.args, *number])].pack("m0")] }, *beats]
          end
        end
      end

      # Tells the loops' process what it does not know yet. It is started for
      # the first loops (and once more should it have ended by itself), and
      # goes with the last.
      def tell
        return rest if @loops.empty? || @address == false
        return if @failed

        news = { "loops" => @loops, "zero" => current&.zero, "beat" => current&.beat,
                 "to" => @address && [@address.ip_address, @address.ip_port] }
        begin
          again = @child
          @child ||= start
          fresh = news.reject { |key, value| @told[key] == value }
          @child.puts(JSON.generate(fresh)) unless fresh.empty?
          @told = news
          nil
        rescue IOError, SystemCallError
          rest
          retry if again
          @failed = true
          [[:osc_send_failed, {}]]
        end
      end

      def start
        child = IO.popen([{ "RUBYOPT" => nil }, RbConfig.ruby, "--disable-gems", LOOPS], "r+", err: File::NULL)
        child.timeout = 2
        child
      end

      # The loops' process ends as its input closes.
      def rest
        child, @child = @child, nil
        @told = {}
        Thread.new { child.close rescue nil } if child
        nil
      end
    end

    class Server
      attr_reader :port

      # +osc_port+, +osc_lan+: where OSC is listened for, once a sketch
      # uses it; +osc_to+: where it is sent (see Live.run). What the server
      # says about OSC goes to +out+. +sketch+: the one file its page may
      # write (nil: none, as in irb).
      def initialize(port: DEFAULT_PORT, osc_port: DEFAULT_OSC_PORT, osc_lan: false, osc_to: nil, out: $stdout, sketch: nil)
        @sketch = sketch
        @key = SecureRandom.hex(16) if sketch
        @writing = Mutex.new
        @written = Queue.new
        @mutex = Mutex.new
        @clients = []
        @windows = {}        # the name of each window that came: :here, :told or :ended (see too_many?)
        @reel = nil
        @good = nil
        @stopped = false
        @out = out
        @osc_want = osc_port
        @osc_lan = osc_lan
        @osc = nil           # the OSCIn, once open (open until stop)
        @osc_failed = false  # it could not be opened (said once)
        @osc_used = [].freeze # the addresses of the last good reel
        @osc_last = {}       # address => its last number (see use_osc)
        @osc_told = Set.new  # unused addresses already told about
        @sending = OSCOut.new(to: osc_to, own: osc_port) { |key, vars| say(key, vars) }
        @sent_to = nil       # the event that tells the windows where, once a reel sends
        @count = 0           # reels pushed: each has its number (the SSE id)
        @listener = listen(port)
        @port = @listener.addr[1]
        @thread = Thread.new { accept_loop }
        @thread.report_on_exception = false
      end

      def url = "http://#{HOST}:#{port}/"
      def stopped? = @stopped

      # The address of a window that may write the sketch: the key of this run
      # is behind the #, which a browser sends to nobody, not to this server
      # either. It is in no answer, no log and no error.
      def own_url = @key ? "#{url}##{@key}" : url
      def inspect = "#<#{self.class} #{url}>"

      # Waits until the page has written the sketch, +seconds+ at most: the
      # stamp of the file then (Live.stamp), or nil.
      def written(seconds) = @written.pop(timeout: seconds)

      # The OSC listener (an OSCIn), or nil when none is open.
      def osc = @mutex.synchronize { @osc }

      # Show this Reel (a Hash) in every open tab, now and for new tabs. The
      # first good reel that uses OSC opens the OSC listener; the last good
      # reel decides which addresses are passed on, and the last good whole
      # one what is sent (before the tabs show it: they may answer at once).
      def push(reel)
        begin
          json = Reel.json(reel)
        rescue JSON::GeneratorError
          code = reel["code"]&.encode("UTF-8", invalid: :replace, undef: :replace)
          reel = Reel.error(Messages.text(:live_invalid_reel), code:)
          json = JSON.generate(reel)
        end
        number = @mutex.synchronize { @count += 1 }
        frame = "data: #{json}\nid: #{number}\n\n" # framed once here, not once for every tab
        sends = Live.sends(reel)
        @sending.use(sends, number) unless reel["error"] || reel["pending"]
        said = @mutex.synchronize do
          @reel = frame
          @clients.each { picture(_1, frame) }
          next if reel["error"]

          @good = frame
          unless sends.empty? || @sent_to
            @sent_to = osc_event("to" => @sending.to)
            @clients.each { _1.queue << @sent_to if _1.window }
          end
          use_osc(Live.osc_addresses(reel), reel["pending"])
        end
        say(*said) if said
        reel
      end

      def stop
        return if @stopped

        @stopped = true
        @writing.synchronize {} # half a sketch would be left: this waits for its end, and rewrite begins no other
        @listener.close unless @listener.closed?
        @thread.kill
        osc = @mutex.synchronize do
          @clients.each { _1.queue << :stop }
          @osc
        end
        @sending.stop
        osc&.stop
      rescue IOError, SystemCallError
        nil
      end

      private

      # +window+: its name, when it may send (nil: it only looks). +late+: the
      # pictures queued since something was last written to it.
      Client = Struct.new(:socket, :queue, :window, :late, :browser)

      # Under the lock: a picture for a tab. One that takes nothing in (its
      # browser has put it to sleep) would have all of them kept for it: it is
      # let go, and as it wakes up its browser asks again, for the newest.
      def picture(client, frame)
        return client.queue << frame if (client.late += 1) <= LATE

        client.queue.clear
        client.queue << :stop
      end

      def listen(port)
        return TCPServer.new(HOST, port) if port.zero?

        port.upto(port + PORT_TRIES) do |candidate|
          next if taken?(candidate)

          begin
            return TCPServer.new(HOST, candidate)
          rescue Errno::EADDRINUSE, Errno::EACCES
            next
          end
        end
        raise Messages.error(IOError, :live_no_port, from: port, to: port + PORT_TRIES)
      end

      # Something already answers there (even when binding would not fail).
      # Asks the socket itself (SO_ERROR, then the peer) whether the connect
      # went through: on macOS 27.3, Socket.tcp(connect_timeout:) answers
      # a refused connect with a socket, as if something were there. No
      # answer within 0.3 s counts as free.
      def taken?(port)
        socket = Socket.new(Socket::AF_INET, Socket::SOCK_STREAM, 0)
        begin
          socket.connect_nonblock(Socket.sockaddr_in(port, HOST))
          return true
        rescue IO::WaitWritable
          return false unless IO.select(nil, [socket], nil, 0.3)
        end
        return false unless socket.getsockopt(Socket::SOL_SOCKET, Socket::SO_ERROR).int.zero?

        socket.getpeername
        true
      rescue SystemCallError, IOError
        false
      ensure
        socket&.close
      end

      # ---- OSC ----

      # Under the lock: the addresses a new good reel uses. Opens the
      # listener the first time a reel uses any (or again after it could
      # not be opened). An address a whole one no longer uses loses its last
      # number, as in the tabs (player.js); a +first_look+ may be held back
      # there, and knows only its first frame: it forgets none. Answers what
      # to say, if anything.
      def use_osc(used, first_look)
        unless used == @osc_used
          @osc_used = used
          @osc_told.clear
        end
        @osc_last.select! { |address, _| used.include?(address) } unless first_look
        return nil if used.empty? || @osc || @stopped

        begin
          @osc = OSCIn.new(port: @osc_want, lan: @osc_lan) { |message, time| arrived(message, time) }
        rescue SystemCallError
          return nil if @osc_failed

          @osc_failed = true
          return [:osc_busy, { port: @osc_want, other: @osc_want < 65_535 ? @osc_want + 1 : @osc_want - 1 }]
        end
        to_all(osc_event("on" => @osc.port))
        uses = used.join(" ")
        return [:osc_ready, { port: @osc.port, used: uses }] unless @osc_lan

        found = Live.lan_addresses
        where = found.empty? ? Say.text(:osc_no_address, port: @osc.port) : found.map { "#{_1}:#{@osc.port}" }.join(", ")
        [:osc_ready_lan, { where:, used: uses }]
      end

      # A message from the OSC listener: on to every tab when the picture
      # uses its address (its number kept for tabs to come), with its +time+
      # (a beat is counted by it), else told about once.
      def arrived(message, time)
        address = message.address
        said = @mutex.synchronize do
          next if @stopped

          if @osc_used.include?(address)
            event = { "a" => address }
            unless message.number.nil?
              event["v"] = message.number
              @osc_last[address] = message.number
            end
            event["t"] = time.round(3)
            to_all(osc_event(event))
            nil
          elsif @osc_told.size < TELL_UNUSED && @osc_told.add?(address)
            next [:osc_unused_none, { address: }] if @osc_used.empty?

            [:osc_unused, { address:, used: @osc_used.join(" ") }]
          end
        end
        say(*said) if said
      end

      # Under the lock: an OSC event for every tab, but not for a tab far
      # behind (its queue stays bounded; pictures are always queued).
      def to_all(frame)
        @clients.each { _1.queue << frame if _1.queue.size < BEHIND }
      end

      def osc_event(data) = "event: osc\ndata: #{JSON.generate(data)}\n\n"

      def say(key, vars)
        @out.puts Say.text(key, **vars)
        @out.flush
      rescue IOError, SystemCallError
        nil
      end

      def accept_loop
        until @stopped
          begin
            socket = nil
            socket = @listener.accept
            thread = Thread.new(socket) { |s| serve(s) }
            thread.report_on_exception = false
          rescue SystemCallError, ThreadError # too many are open, or it has gone again: the next one may get in
            socket&.close
            sleep 0.05
          end
        end
      rescue IOError
        nil # closed
      end

      def serve(socket)
        request, headers = read_request(socket)
        return forbidden(socket) unless request.to_s.end_with?("\n") && local_host?(headers["host"])
        return forbidden(socket) unless request.match?(PAGES) || ASKERS.include?(headers["sec-fetch-site"])

        case request
        when PAGES then respond(socket, "200 OK", "text/html; charset=utf-8", Live.page)
        when %r{\AGET /events[ ?]} then stream(socket, request[/[?&]w=([a-z0-9]{1,32})[& ]/, 1], headers)
        when %r{\APOST /send } then told(socket, headers)
        when %r{\APOST /code } then write_back(socket, headers)
        when %r{\AGET /song/([0-9a-f]{12})[ ?]} then song(socket, Regexp.last_match(1), headers["range"])
        when %r{\AGET /image/([0-9a-f]{12})[ ?]} then image(socket, Regexp.last_match(1))
        when %r{\AGET /words[ ?]} then respond(socket, "200 OK", "application/json; charset=utf-8", JSON.generate(Live.words))
        when %r{\AGET (/web/[^ ?]*)[ ?]} then web_file(socket, Regexp.last_match(1))
        else not_found(socket)
        end
      rescue IOError, SystemCallError
        nil
      ensure
        socket.close unless socket.closed?
      end

      # What a page of another site may open, or show in a frame. The rest is
      # for these pages only: from an <object> of its own, another page would
      # learn whether a photo is there. Browsers say who asks (nil: an old
      # browser, or a program; none: somebody typed the address).
      PAGES = %r{\AGET /(?:stage)?[ ?]}
      ASKERS = [nil, "none", "same-origin"].freeze

      # A web page on another site can point its own name at this computer
      # (DNS rebinding) and then read the sketch. Browsers always send the
      # name they were asked for, so only answer to our own names. A request
      # whose Host line was never read (none sent, or pushed out of reach by a
      # very long address) must not get in either.
      def local_host?(host)
        return false if host.nil?

        name = host.start_with?("[") ? host[/\A\[[^\]]*\]/] : host.split(":", 2).first
        %w[127.0.0.1 localhost [::1]].include?(name.to_s.downcase)
      end

      # What a window tells of its clock, and of what there is to send
      # (OSCOut#hear). Only our own page may: a page of another site can send
      # a POST here as well, but its browser says so (Origin), and never sends
      # JSON there without asking first.
      def told(socket, headers)
        posted(socket, headers, TELLING) do |news|
          case @sending.hear(news)
          when :ok then done(socket)
          when :unknown then refuse(socket, "409 Conflict")
          else refuse(socket, "400 Bad Request")
          end
        end
      end

      # Writes the sketch as somebody wrote it over the picture ({ key, was,
      # code }: the key of own_url, the file as the page had it, and as it is
      # to be). It runs as Ruby as soon as it is there, so nothing is let
      # through that is not surely from our own window: more than for /send,
      # its browser has to say that the page is of this very address
      # (Sec-Fetch-Site; no older browser, no other program), and it has to know
      # the key. Which file it is was settled at the start: nothing in the
      # request names one. 409 when the file says something else by now, with
      # what it says. From there it goes as any save does (Live.watch).
      def write_back(socket, headers)
        ours = headers["sec-fetch-site"] == "same-origin" && headers["origin"] == "http://#{headers["host"]}"
        return forbidden(socket) unless ours
        return unwritten(socket, "404 Not Found", :code_no_sketch) unless @sketch
        return unwritten(socket, "413 Content Too Large", :code_too_big) if headers["content-length"].to_i > WRITING

        posted(socket, headers, WRITING) do |news|
          key, was, code = news.values_at("key", "was", "code") if news.is_a?(Hash) && news.size == 3
          next refuse(socket, "400 Bad Request") unless [key, was, code].all? { _1.is_a?(String) && _1.valid_encoding? }
          next unwritten(socket, "403 Forbidden", :code_no_key) unless same?(key, @key)

          now, why = rewrite(was, code)
          if why then unwritten(socket, "500 Internal Server Error", :code_unwritten, file: File.basename(@sketch), why:)
          elsif now then unwritten(socket, "409 Conflict", :code_changed, code: now)
          else done(socket)
          end
        end
      end

      # Nil once the sketch is written; else what the file says instead, or
      # nil and why it could not be written.
      def rewrite(was, code)
        @writing.synchronize do
          raise IOError if @stopped

          now = Live.rewrite(@sketch, was, code)
          @written << Live.stamp(@sketch) unless now
          now
        end
      rescue SystemCallError, EncodingError => e
        [nil, case e
              when Errno::ENOENT then Say.text(:code_no_file)
              when EncodingError then Say.text(:code_not_utf8)
              else e.class.new.message
              end]
      end

      # Says why not, for the page to show (+code+: what the file says).
      def unwritten(socket, status, why, code: nil, **more)
        refuse(socket, status, "application/json; charset=utf-8", JSON.generate({ error: Say.text(why, **more), code: }.compact))
      end

      # Compared in the same time wherever they differ.
      def same?(key, ours) = key.bytesize == ours.bytesize && key.bytes.zip(ours.bytes).sum { _1 ^ _2 }.zero?

      # Yields what a page of ours has posted: JSON of +most+ bytes at most
      # (nil: it isn't JSON). The rest is refused.
      def posted(socket, headers, most)
        return forbidden(socket) unless %w[127.0.0.1 localhost].any? { headers["origin"] == "http://#{_1}:#{port}" }
        return refuse(socket, "415 Unsupported Media Type") unless headers["content-type"].to_s.match?(%r{\Aapplication/json(\s*;|\z)}i)

        length = headers["content-length"].to_s
        return refuse(socket, "400 Bad Request") unless length.match?(/\A\d{1,9}\z/) && !headers.key?("transfer-encoding")
        return refuse(socket, "413 Content Too Large") if (length = length.to_i) > most

        socket.timeout = 2
        yield json(socket.read(length), length)
      end

      # What a body of +length+ bytes says, or nil.
      def json(body, length)
        return unless body && body.bytesize == length && body.force_encoding(Encoding::UTF_8).valid_encoding?
        return if body.match?(HALF)

        JSON.parse(body, max_nesting: 4)
      rescue JSON::ParserError, EncodingError
        nil
      end

      def done(socket) = socket.write("HTTP/1.1 204 No Content\r\n#{OURS}Cache-Control: no-store\r\nConnection: close\r\n\r\n")

      # The request line, and the headers as { "range" => "bytes=0-" }
      # (names in small letters). Nobody stays with half a request: after five
      # silent seconds it is closed (IO::TimeoutError, an IOError: serve).
      def read_request(socket)
        socket.timeout = 5
        first = socket.gets("\n", 4096)
        headers = {}
        32.times do
          line = socket.gets("\n", LINE)
          break if line.nil? || line.strip.empty?
          return [nil, {}] unless line.end_with?("\n") # too long: its rest must not pass for the next header

          name, value = line.split(":", 2)
          next unless value

          name = name.strip.downcase
          # A second Host is a bad request; keep a value no one accepts.
          headers[name] = ONCE.include?(name) && headers.key?(name) ? "twice" : value.strip
        end
        socket.timeout = nil
        [first, headers]
      end

      # The headers that decide who gets in: one of each.
      ONCE = %w[host origin sec-fetch-site content-type content-length].freeze

      def respond(socket, status, type, body, headers = "Cache-Control: no-store\r\n")
        body = body.b
        socket.write "HTTP/1.1 #{status}\r\nContent-Type: #{type}\r\nContent-Length: #{body.bytesize}\r\n" \
                     "#{OURS}#{headers}Connection: close\r\n\r\n"
        socket.write body
      end

      def forbidden(socket) = refuse(socket, "403 Forbidden")

      # Says no. What is still coming from there is taken in (a megabyte of it
      # at most): closed with that unread, the answer could get lost.
      def refuse(socket, status, type = "text/plain; charset=utf-8", body = "#{status[4..].downcase}\n")
        respond(socket, status, type, body)
        socket.close_write
        socket.timeout = 1
        256.times { socket.readpartial(4096) }
      end

      def not_found(socket) = respond(socket, "404 Not Found", "text/plain; charset=utf-8", "not found\n")

      # One of the page's own files (WEB_FILES), or 404: the address only
      # picks an entry there, never a path.
      def web_file(socket, address)
        path, type = WEB_FILES[address]
        return not_found(socket) unless path

        respond(socket, "200 OK", type, File.binread(path))
      rescue SystemCallError
        not_found(socket)
      end

      # The song with this id, if a sketch named it in play (Song.find);
      # never a path taken from the URL. All of it, or the piece a Range
      # header asks for (206), as browsers need for media.
      def song(socket, id, range)
        path = Song.find(id)
        return not_found(socket) unless path

        file = File.open(path, "rb")
      rescue SystemCallError
        not_found(socket) # the file went away
      else
        begin
          size = file.size
          type = Song::KINDS.fetch(File.extname(path).downcase, "application/octet-stream")
          from, to = Live.byte_range(range, size)
          if from == :unsatisfiable
            return socket.write("HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */#{size}\r\n" \
                                "Content-Length: 0\r\nAccept-Ranges: bytes\r\n#{OURS}Connection: close\r\n\r\n")
          end

          status = from ? "206 Partial Content" : "200 OK"
          from ||= 0
          to ||= size - 1
          head = +"HTTP/1.1 #{status}\r\nContent-Type: #{type}\r\nContent-Length: #{to - from + 1}\r\nAccept-Ranges: bytes\r\n"
          head << "Content-Range: bytes #{from}-#{to}/#{size}\r\n" if status.start_with?("206")
          socket.write head << "#{OURS}Cache-Control: no-store\r\nConnection: close\r\n\r\n"
          IO.copy_stream(file, socket, to - from + 1, from) if to >= from
        ensure
          file.close
        end
      end

      # The photo with this id, if a sketch named it in image
      # (ImageFile.find); never a path taken from the URL. What goes out is
      # asobi's copy, not the file.
      def image(socket, id)
        file = ImageFile.find(id)
        return not_found(socket) unless file

        respond(socket, "200 OK", file.type, file.data, IMAGE_HEADERS)
      end

      # The window is counted in before it hears the reply, so a reel pushed
      # once the window has the headers is never missed (the preview first,
      # then the whole reel, in that order). When OSC is open, the window
      # hears so after the reel, and then the last number of each address
      # the picture uses ("was": the page sets the value, but nothing hits).
      def stream(socket, window = nil, headers = {})
        return if window && too_many?(socket, window, headers)

        socket.setsockopt(Socket::IPPROTO_TCP, Socket::TCP_NODELAY, 1)
        client = Client.new(socket, Queue.new, window, 0, headers["user-agent"])
        @sending.open(window) if window
        @mutex.synchronize do
          return if @stopped

          client.queue << @good if @good && @good != @reel
          client.queue << @reel if @reel
          client.queue << @sent_to if @sent_to && window
          if @osc
            client.queue << osc_event("on" => @osc.port)
            @osc_last.each { |address, number| client.queue << osc_event("a" => address, "v" => number, "was" => 1) }
          end
          @clients << client
        end
        socket.write "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream; charset=utf-8\r\n" \
                     "#{OURS}Cache-Control: no-store\r\nConnection: keep-alive\r\n\r\nretry: 1000\n\n"
        watch(client) if window
        pump(client)
      ensure
        @mutex.synchronize { @clients.delete(client) } if client
        @sending.close(window) if window
      end

      # A browser has 6 connections to one place, and each window keeps one:
      # with six windows open, what is written in one of them never arrives.
      # On a Mac each start opens one more, and those of earlier runs come
      # back by themselves (they have the id of what they heard last, and a
      # name unknown here). With OLD of the same browser there, such a window
      # is told to rest: why, and when it asks again 204, which ends it. Not
      # the stage window, which has its place on a projector.
      def too_many?(socket, window, headers)
        now = @mutex.synchronize do
          back = headers["last-event-id"] && !headers["referer"].to_s.end_with?("/stage")
          @windows[window] = case @windows[window]
                             when nil then back && @clients.count { _1.browser == headers["user-agent"] } >= OLD ? :told : :here
                             when :here then :here
                             else :ended
                             end
        end
        case now
        when :told
          respond(socket, "200 OK", "text/event-stream; charset=utf-8", "data: #{JSON.generate(error: Say.text(:old_window))}\n\n")
        when :ended then done(socket)
        end
        now != :here
      end

      # Every item in a queue is a whole event, ready to write ("data: ...",
      # or "event: osc" and its data). What has piled up goes out in one
      # write, so a burst of OSC is not a write (a packet) for each message.
      def pump(client)
        loop do
          item = client.queue.pop(timeout: HEARTBEAT)
          return if item == :stop

          unless item
            client.socket.write(": keep-alive\n\n")
            next
          end
          batch = [item]
          batch << client.queue.pop while batch.size < BATCH && !client.queue.empty?
          stop = batch.delete(:stop)
          client.socket.write(*batch) unless batch.empty?
          client.late = 0
          return if stop
        end
      end

      # Ends the stream of a window as soon as it closes, and with it what it
      # sends; the next write that fails may be a while away. (After its
      # request a browser says nothing more there: what comes is the end.)
      def watch(client)
        Thread.new do
          client.socket.wait_readable
          client.queue << :stop
        rescue IOError, SystemCallError
          nil # closed here first
        end
      end
    end
  end
end
