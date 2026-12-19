# frozen_string_literal: true

require "socket"
require "json"
require "rbconfig"
require "timeout"
require_relative "sketch"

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

  # The live view: a tiny HTTP server (standard library only) that serves the
  # player page and streams Reels to every open browser tab (Server-Sent
  # Events). It also serves the song a sketch plays (play "song.mp3") at
  # /song/ID, in pieces when the browser asks for them (Range), as media
  # players do. This is the only file that uses sockets and threads.
  #
  #   GET /            the live view (lib/asobi/web/live.html, the player inside)
  #   GET /stage       the same page as a stage window for a projector: no
  #                    buttons, never a sound (the page tells the two apart)
  #   GET /events      the Reels, as Server-Sent Events
  #   GET /song/ID     the song a sketch named in play
  #   GET /words       asobi's words (JSON), for tinting the code
  #   GET /web/NAME    the page's own modules: only the files in WEB_FILES
  module Live
    HOST = "127.0.0.1"
    DEFAULT_PORT = 4567
    PORT_TRIES = 20
    HEARTBEAT = 15    # seconds between keep-alive comments
    POLL = 0.2        # seconds between looks at the sketch files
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
    # slice of the whole Reel may take.
    #
    # No Ruby Reel is kept once it is pushed (here, in watch, or by the
    # helper: see Builder#push_if_active): the server keeps its JSON.
    def run(path, port: DEFAULT_PORT, open: true, initial: nil, out: $stdout,
            timeout: EVAL_TIMEOUT, finish_timeout: FINISH_TIMEOUT)
      path = Sketch.expand_path(path)
      server = Server.new(port:)
      main_stamp = stamp(path)
      pending, code = server.push(initial || evaluate(path, timeout:)).values_at("pending", "code")
      initial = nil # let it go: this method lasts as long as the live view
      deps = local_requires(path)
      seen = { path => main_stamp }.merge(stamps(deps))
      builder = pending ? finish_later(server, path:, code:, finish_timeout:) : nil
      out.puts Say.text(:live_ready, file: File.basename(path), url: server.url)
      out.flush
      open_browser(server.url) if open
      yield server if block_given?
      watch(path, server, seen, builder, deps:, timeout:, finish_timeout:)
    rescue Interrupt
      out.puts
      out.puts Say.text(:live_bye)
    ensure
      server&.stop
    end

    # Non-blocking, for irb: the server object (push, stop, url).
    def start(port: DEFAULT_PORT, open: true, announce: false, out: $stdout)
      server = Server.new(port:)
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

        loop do # wait until the editor has finished writing
          sleep 0.05
          later = stamps(files)
          break if later == now || later[path].nil?

          now = later
        end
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
    # the sketch words (show, play) and to_art. Nothing internal: helpers are
    # not public in these modules.
    def words
      sketch = [ShowWord, PlayWord].flat_map { _1.private_instance_methods(false) }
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

    class Server
      attr_reader :port

      def initialize(port: DEFAULT_PORT)
        @mutex = Mutex.new
        @clients = []
        @reel = nil
        @good = nil
        @stopped = false
        @listener = listen(port)
        @port = @listener.addr[1]
        @thread = Thread.new { accept_loop }
        @thread.report_on_exception = false
      end

      def url = "http://#{HOST}:#{port}/"
      def stopped? = @stopped

      # Show this Reel (a Hash) in every open tab, now and for new tabs.
      def push(reel)
        begin
          json = Reel.json(reel)
        rescue JSON::GeneratorError
          code = reel["code"]&.encode("UTF-8", invalid: :replace, undef: :replace)
          reel = Reel.error(Messages.text(:live_invalid_reel), code:)
          json = JSON.generate(reel)
        end
        @mutex.synchronize do
          @reel = json
          @good = json unless reel["error"]
          @clients.each { _1.queue << json }
        end
        reel
      end

      def stop
        return if @stopped

        @stopped = true
        @listener.close unless @listener.closed?
        @thread.kill
        @mutex.synchronize { @clients.each { _1.queue << :stop } }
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
      # then the whole reel, in that order).
      def stream(socket)
        socket.setsockopt(Socket::IPPROTO_TCP, Socket::TCP_NODELAY, 1)
        client = Client.new(socket, Queue.new)
        @mutex.synchronize do
          return if @stopped

          client.queue << @good if @good && @good != @reel
          client.queue << @reel if @reel
          @clients << client
        end
        socket.write "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream; charset=utf-8\r\n" \
                     "Cache-Control: no-store\r\nConnection: keep-alive\r\n\r\nretry: 1000\n\n"
        pump(client)
      ensure
        @mutex.synchronize { @clients.delete(client) } if client
      end

      def pump(client)
        loop do
          item = client.queue.pop(timeout: HEARTBEAT)
          return if item == :stop

          client.socket.write(item ? "data: #{item}\n\n" : ": keep-alive\n\n")
        end
      end
    end
  end
end
