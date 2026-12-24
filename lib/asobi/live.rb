# frozen_string_literal: true

require "socket"
require "json"
require "rbconfig"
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

  # The live view: a tiny HTTP server (standard library only) that serves the
  # player page and streams Reels to every open browser tab (Server-Sent
  # Events). It also serves the song a sketch plays (play "song.mp3") at
  # /song/ID, in pieces when the browser asks for them (Range), as media
  # players do. Once a sketch uses OSC (values.osc), it listens for OSC
  # over UDP too (OSCIn) and passes on what the picture uses, as "osc"
  # events on the same stream. This is the only file that uses sockets and
  # threads.
  #
  #   GET /            the live view (lib/asobi/web/live.html, the player inside)
  #   GET /stage       the same page as a stage window for a projector: no
  #                    buttons, never a sound (the page tells the two apart)
  #   GET /events      the Reels, as Server-Sent Events (and "osc" events)
  #   GET /song/ID     the song a sketch named in play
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
    BEHIND = 4_096   # OSC events a tab may be behind; more are not queued for it (a picture always is)
    BATCH = 256      # events written to a tab at once
    HEARTBEAT = 15    # seconds between keep-alive comments
    POLL = 0.2        # seconds between looks at the sketch files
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
    WEB_FILES = %w[flat.js flat.css grain.js code.js subtitles.js side.js tint.js check.js paint.js screen.js].to_h do |name|
      type = name.end_with?(".css") ? "text/css; charset=utf-8" : "text/javascript; charset=utf-8"
      ["/web/#{name}", [File.join(__dir__, "web", name), type].freeze]
    end.freeze

    # Raised by Timeout inside Live so a sketch's own `rescue` cannot swallow it.
    class TimedOut < Exception; end # rubocop:disable Lint/InheritException
    # Raised only if a background slice stays stuck past STOP_GRACE on a newer save.
    class Cancelled < Exception; end # rubocop:disable Lint/InheritException

    module_function

    # Blocking. Evaluate the sketch, serve it, and follow the file (and any
    # local .rb files it required under its folder) until Ctrl-C (or until
    # the server is stopped). Yields the server once it is ready. +initial+
    # is a Reel already made from this run of the script (when it is a
    # pending preview, Sketch.finish_some has the rest). +timeout+: seconds
    # the sketch may run up to its preview; +finish_timeout+: seconds one
    # slice of the whole Reel may take. +osc_port+: where OSC is listened
    # for once the sketch uses it (0: any free port); +osc_lan+: from other
    # devices too. What the live view says goes to +out+.
    #
    # No Ruby Reel is kept once it is pushed (here, in watch, or by the
    # helper: see Builder#push_if_active): the server keeps its JSON.
    def run(path, port: DEFAULT_PORT, open: true, initial: nil, out: $stdout,
            timeout: EVAL_TIMEOUT, finish_timeout: FINISH_TIMEOUT, osc_port: DEFAULT_OSC_PORT, osc_lan: false)
      path = Sketch.expand_path(path)
      server = Server.new(port:, osc_port:, osc_lan:, out:)
      main_stamp = stamp(path)
      initial ||= evaluate(path, timeout:)
      # Said before the first push, so a line about OSC (said by the
      # push) comes after it.
      out.puts Say.text(:live_ready, file: File.basename(path), url: server.url)
      out.flush
      pending, code = server.push(initial).values_at("pending", "code")
      initial = nil # let it go: this method lasts as long as the live view
      deps = local_requires(path)
      seen = { path => main_stamp }.merge(stamps(deps))
      builder = pending ? finish_later(server, path:, code:, finish_timeout:) : nil
      open_browser(server.url) if open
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
              osc_port: DEFAULT_OSC_PORT, osc_lan: false)
      server = Server.new(port:, osc_port:, osc_lan:, out:)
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
        sleep POLL
        files = [path, *deps]
        now = stamps(files)
        next if now[path].nil? || now == seen

        now = settled(files, seen, now)
        next if now[path].nil?

        stop(builder) # a newer save: stop building the out-of-date whole Reel
        unload(deps)
        # (only what is needed of the Reel, which the next save would
        # otherwise keep alive while the sketch runs again)
        failed, pending, code = server.push(evaluate(path, timeout:)).values_at("error", "pending", "code")
        loaded = local_requires(path)
        deps = failed ? (deps | loaded) : loaded
        seen = now.slice(path, *deps).merge(stamps(deps - now.keys))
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
    # or require): the sketch's own parts. Never the sketch itself, asobi's
    # own library, or a file from where libraries live (the load path, gems,
    # Ruby's own library), unless that place is the sketch's folder or holds
    # it (ruby -I. play.rb).
    def local_requires(path)
      expanded = Sketch.expand_path(path)
      roots = folders(File.dirname(expanded))
      own = [expanded, File.expand_path("../asobi.rb", __dir__)].flat_map { spellings(_1) }
      libraries = library_dirs.map { folders(_1) }.reject { |lib| roots.any? { _1.start_with?(*lib) } }
      skip = [*folders(__dir__), *libraries.flatten]
      $LOADED_FEATURES.map { Sketch.utf8_path(_1) }.select do |file|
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
    def unload(paths)
      files = paths.flat_map { spellings(_1) }
      Object.constants(false).each do |name|
        file, = Object.const_source_location(name)
        Object.send(:remove_const, name) if file && files.include?(Sketch.utf8_path(file))
      end
      $LOADED_FEATURES.delete_if { paths.include?(Sketch.utf8_path(_1)) }
    end

    def stamps(paths)
      paths.to_h { [_1, stamp(_1)] }
    end

    def stamp(path)
      stat = File.stat(path)
      [stat.mtime, stat.size]
    rescue SystemCallError
      nil # briefly missing while an editor saves
    end

    # Builds the whole Reel of a motion in small slices (Sketch.finish_some) on
    # a helper thread, stopping cooperatively when a newer save arrives. It
    # gives up only when one slice takes more than +slice_timeout+ seconds
    # (a loop that never ends?); the whole build has no time limit.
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
          whole = Timeout.timeout(@slice_timeout, TimedOut) { Sketch.finish_some(@slice) }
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

    def open_browser(url)
      return if ENV["ASOBI_BROWSER"] == "0"

      command =
        case RbConfig::CONFIG["host_os"]
        when /darwin/ then ["open", url]
        when /mswin|mingw|cygwin/ then ["cmd", "/c", "start", "", url]
        else ["xdg-open", url]
        end
      pid = Process.spawn(*command, out: File::NULL, err: File::NULL)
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
    # the sketch words (show, play, send_osc) and to_art. Nothing internal: helpers are
    # not public in these modules.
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
    # to the block, from one of these threads. At most RATE messages a
    # second and WAITING held back, both sockets together; the rest are
    # dropped.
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
          OSC.read(buffer, now: Time.now.to_f).each do |message|
            break unless allowed?

            message.at ? wait(message) : @deliver.call(message)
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
            @deliver.call(message)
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

    class Server
      attr_reader :port

      # +osc_port+, +osc_lan+: where OSC is listened for, once a sketch
      # uses it. What the server says about OSC goes to +out+.
      def initialize(port: DEFAULT_PORT, osc_port: DEFAULT_OSC_PORT, osc_lan: false, out: $stdout)
        @mutex = Mutex.new
        @clients = []
        @reel = nil
        @good = nil
        @stopped = false
        @out = out
        @osc_want = osc_port
        @osc_lan = osc_lan
        @osc = nil           # the OSCIn, once open (open until stop)
        @osc_failed = false  # it could not be opened (said once)
        @osc_used = [].freeze # the addresses of the last good reel
        @osc_last = {}       # address => its last number (used addresses only)
        @osc_told = Set.new  # unused addresses already told about
        @listener = listen(port)
        @port = @listener.addr[1]
        @thread = Thread.new { accept_loop }
        @thread.report_on_exception = false
      end

      def url = "http://#{HOST}:#{port}/"
      def stopped? = @stopped

      # The OSC listener (an OSCIn), or nil when none is open.
      def osc = @mutex.synchronize { @osc }

      # Show this Reel (a Hash) in every open tab, now and for new tabs. The
      # first good reel that uses OSC opens the OSC listener; the last good
      # reel decides which addresses are passed on.
      def push(reel)
        begin
          json = Reel.json(reel)
        rescue JSON::GeneratorError
          code = reel["code"]&.encode("UTF-8", invalid: :replace, undef: :replace)
          reel = Reel.error(Messages.text(:live_invalid_reel), code:)
          json = JSON.generate(reel)
        end
        frame = "data: #{json}\n\n" # framed once here, not once for every tab
        said = @mutex.synchronize do
          @reel = frame
          @clients.each { _1.queue << frame }
          next if reel["error"]

          @good = frame
          use_osc(Live.osc_addresses(reel))
        end
        say(*said) if said
        reel
      end

      def stop
        return if @stopped

        @stopped = true
        @listener.close unless @listener.closed?
        @thread.kill
        osc = @mutex.synchronize do
          @clients.each { _1.queue << :stop }
          @osc
        end
        osc&.stop
      rescue IOError, SystemCallError
        nil
      end

      private

      Client = Struct.new(:socket, :queue)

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
      # not be opened). Answers what to say, if anything.
      def use_osc(used)
        unless used == @osc_used
          @osc_used = used
          @osc_last.select! { |address, _| used.include?(address) }
          @osc_told.clear
        end
        return nil if used.empty? || @osc || @stopped

        begin
          @osc = OSCIn.new(port: @osc_want, lan: @osc_lan) { arrived(_1) }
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
      # uses its address (its number kept for tabs to come), else told
      # about once.
      def arrived(message)
        address = message.address
        said = @mutex.synchronize do
          next if @stopped

          if @osc_used.include?(address)
            event = { "a" => address }
            unless message.number.nil?
              event["v"] = message.number
              @osc_last[address] = message.number
            end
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
        loop do
          socket = @listener.accept
          thread = Thread.new(socket) { |s| serve(s) }
          thread.report_on_exception = false
        end
      rescue IOError, SystemCallError
        nil
      end

      def serve(socket)
        request, headers = read_request(socket)
        return forbidden(socket) unless request.to_s.end_with?("\n") && local_host?(headers["host"])

        case request
        when %r{\AGET / }, %r{\AGET /\?\S* }, %r{\AGET /stage[ ?]}
          respond(socket, "200 OK", "text/html; charset=utf-8", Live.page)
        when %r{\AGET /events[ ?]} then stream(socket)
        when %r{\AGET /song/([0-9a-f]{12})[ ?]} then song(socket, Regexp.last_match(1), headers["range"])
        when %r{\AGET /words[ ?]} then respond(socket, "200 OK", "application/json; charset=utf-8", JSON.generate(Live.words))
        when %r{\AGET (/web/[^ ?]*)[ ?]} then web_file(socket, Regexp.last_match(1))
        else not_found(socket)
        end
      rescue IOError, SystemCallError
        nil
      ensure
        socket.close unless socket.closed?
      end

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

      # The request line, and the headers as { "range" => "bytes=0-" }
      # (names in small letters).
      def read_request(socket)
        return [nil, {}] unless IO.select([socket], nil, nil, 5)

        first = socket.gets("\n", 4096).to_s
        headers = {}
        32.times do
          break unless IO.select([socket], nil, nil, 2)

          line = socket.gets("\n", 8192)
          break if line.nil? || line.strip.empty?

          name, value = line.split(":", 2)
          next unless value

          name = name.strip.downcase
          # A second Host is a bad request; keep a value no one accepts.
          headers[name] = name == "host" && headers.key?(name) ? "twice" : value.strip
        end
        [first, headers]
      end

      def respond(socket, status, type, body)
        body = body.b
        socket.write "HTTP/1.1 #{status}\r\nContent-Type: #{type}\r\nContent-Length: #{body.bytesize}\r\n" \
                     "Cache-Control: no-store\r\nConnection: close\r\n\r\n"
        socket.write body
      end

      def forbidden(socket) = respond(socket, "403 Forbidden", "text/plain; charset=utf-8", "forbidden\n")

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
                                "Content-Length: 0\r\nAccept-Ranges: bytes\r\nConnection: close\r\n\r\n")
          end

          status = from ? "206 Partial Content" : "200 OK"
          from ||= 0
          to ||= size - 1
          head = +"HTTP/1.1 #{status}\r\nContent-Type: #{type}\r\nContent-Length: #{to - from + 1}\r\nAccept-Ranges: bytes\r\n"
          head << "Content-Range: bytes #{from}-#{to}/#{size}\r\n" if status.start_with?("206")
          socket.write head << "Cache-Control: no-store\r\nConnection: close\r\n\r\n"
          IO.copy_stream(file, socket, to - from + 1, from) if to >= from
        ensure
          file.close
        end
      end

      # The window is counted in before it hears the reply, so a reel pushed
      # once the window has the headers is never missed (the preview first,
      # then the whole reel, in that order). When OSC is open, the window
      # hears so after the reel, and then the last number of each address
      # the picture uses ("was": the page sets the value, but nothing hits).
      def stream(socket)
        socket.setsockopt(Socket::IPPROTO_TCP, Socket::TCP_NODELAY, 1)
        client = Client.new(socket, Queue.new)
        @mutex.synchronize do
          return if @stopped

          client.queue << @good if @good && @good != @reel
          client.queue << @reel if @reel
          if @osc
            client.queue << osc_event("on" => @osc.port)
            @osc_last.each { |address, number| client.queue << osc_event("a" => address, "v" => number, "was" => 1) }
          end
          @clients << client
        end
        socket.write "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream; charset=utf-8\r\n" \
                     "Cache-Control: no-store\r\nConnection: keep-alive\r\n\r\nretry: 1000\n\n"
        pump(client)
      ensure
        @mutex.synchronize { @clients.delete(client) } if client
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
          return if stop
        end
      end
    end
  end
end
