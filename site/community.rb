# frozen_string_literal: true

# The maintainer's tools for "Made with asobi" (site/data/community.yml):
#
#   rake community:read    (ruby -Ilib site/community.rb read)
#     Reads a playground link from stdin (paste it, then press Return and
#     Ctrl-D): the shell never sees it. Only base64url may follow "#code="
#     (and "&set=", how the sketch was set by hand: that part is not read).
#     Prints the code with every invisible character made visible, and what
#     Tripwire points at.
#
#   rake community:make    (ruby -Ilib site/community.rb make [--data DIR] [--all] [ID ...])
#     Makes site/data/community/<id>.json, the picture of each piece whose
#     file is missing or stale (--all: every piece; or the ids given). This is
#     the only place a community piece's code ever runs, and it runs only in
#     a child Ruby inside macOS's sandbox (Sandbox below), on a Mac: on any
#     other machine, or when the sandbox lets through what it must not, the
#     maker refuses. There is no way to run a piece outside the sandbox.
#
# What the child prints is a stranger's too: it is read with a size limit,
# parsed as plain JSON and checked exactly as the build checks a data file
# (site/build.rb, CommunityPictures) before the file is written.

require_relative "build"
require "socket"
require "securerandom"

module AsobiSite
  module Community
    PIECE = File.join(SITE, "piece.rb") # the one script the child runs
    RUN_LIMIT = 60                      # seconds of one piece, counted from outside
    OUTPUT_LIMIT = CommunityPictures::FILE_LIMIT * 2 # bytes the child may print
    ERRORS_LIMIT = 64_000               # bytes of its stderr kept for a message

    class Refused < StandardError; end

    # A child Ruby in macOS's sandbox (sandbox-exec, with a profile that
    # denies everything by default). What the profile allows, and why:
    #
    #   process-exec   only this Ruby's binary (sandbox-exec starts it).
    #                  No process-fork: system, spawn, `` and fork all fail.
    #   file-read*     "/" itself (macOS's loader lists it at start); the
    #                  system's libraries and frameworks (/usr/lib,
    #                  /System/Library); /dev/null, /dev/random, /dev/urandom;
    #                  this Ruby's binary, its libruby and its standard
    #                  library (not its gems: the child runs with
    #                  --disable-gems); the one libgmp file it is linked to,
    #                  if any (Homebrew's, for a Ruby that rbenv built);
    #                  asobi's lib/; site/piece.rb; and the child's own
    #                  scratch folder (the code, and the files the site
    #                  ships: beat.wav and its pictures).
    #   file-read-metadata
    #                  the folders above those, each by itself (Ruby looks at
    #                  each step of a path), and above libgmp as it is linked
    #                  (/opt/homebrew/opt/gmp is a link); not what is in them.
    #   file-write*    /dev/null only. Not even the scratch folder: a picture
    #                  needs no file, and so no piece can fill the disk.
    #   sysctl-read    Ruby asks the kernel about the machine when it starts.
    #
    # Nothing else: no network (no socket of any kind), no mach services, no
    # signals to other processes. The environment is empty but HOME and
    # TMPDIR (the scratch folder, also the working folder). The limits come
    # from outside: the wall clock (the whole process group is killed), CPU
    # seconds, open files, the size of a file, no core dump, and what it
    # prints (read up to a limit).
    class Sandbox
      EXEC = "/usr/bin/sandbox-exec"
      OTOOL = "/usr/bin/otool"
      # Paths go into the profile as strings: only plain characters, never
      # a quote or a backslash.
      PLAIN_PATH = %r{\A/[A-Za-z0-9._/+@ -]*\z}

      def available? = File.executable?(EXEC)

      def ruby = @ruby ||= real(RbConfig.ruby)

      # What the child may read: [literal files, folders].
      def readable(scratch)
        config = RbConfig::CONFIG
        files = [ruby, libruby, *gmp.map { real(_1) }, real(PIECE), "/", "/dev/null", "/dev/random", "/dev/urandom"].compact
        folders = ["/usr/lib", "/System/Library", real(LIB), scratch] +
                  %w[rubylibdir sitedir vendordir].filter_map { real(config[_1]) if config[_1] && File.directory?(config[_1]) }
        [files.uniq, folders.uniq]
      end

      # The profile for a child whose scratch folder is +scratch+.
      def profile(scratch)
        files, folders = readable(scratch)
        steps = (files + folders + gmp).flat_map { ancestors(_1) }.uniq - files
        <<~SB
          (version 1)
          (deny default)
          (allow process-exec (literal #{quote(ruby)}))
          (allow file-read* #{(files.map { "(literal #{quote(_1)})" } + folders.map { "(subpath #{quote(_1)})" }).join(" ")})
          (allow file-read-metadata #{steps.map { "(literal #{quote(_1)})" }.join(" ")})
          (allow file-write* (literal "/dev/null"))
          (allow sysctl-read)
        SB
      end

      # Runs piece.rb with +args+ in the sandbox, in +scratch+, for at most
      # +limit+ seconds: [:done, status, stdout, stderr], [:timeout, ...] or
      # [:too_much, ...] (it printed more than OUTPUT_LIMIT).
      def run(scratch, args, limit:)
        raise Refused, "#{EXEC} is missing: the maker runs a piece only inside macOS's sandbox, so it works on a Mac only" unless available?

        scratch = real(scratch)
        command = [EXEC, "-p", profile(scratch), ruby, "--disable-gems", "-E", "UTF-8:UTF-8", "-I", real(LIB), real(PIECE), *args]
        out_r, out_w = IO.pipe
        err_r, err_w = IO.pipe
        pid = Process.spawn({ "HOME" => scratch, "TMPDIR" => scratch }, *command,
                            unsetenv_others: true, chdir: scratch, pgroup: true, in: File::NULL, out: out_w, err: err_w,
                            close_others: true, rlimit_cpu: [limit + 1, limit + 2], rlimit_core: 0,
                            rlimit_fsize: OUTPUT_LIMIT, rlimit_nofile: 64)
        spawned(pid)
        [out_w, err_w].each(&:close)
        waiter = Process.detach(pid)
        too_much = false
        out = Thread.new { read_up_to(out_r, OUTPUT_LIMIT) { too_much = true; kill(pid, waiter) } }
        err = Thread.new { read_up_to(err_r, ERRORS_LIMIT) }
        finished = waiter.join(limit)
        kill(pid, waiter) unless finished
        status = waiter.value
        [out, err].each(&:join)
        outcome = if too_much then :too_much
                  elsif !finished then :timeout
                  else :done
                  end
        [outcome, status, out.value, err.value]
      ensure
        [out_r, err_r].each { _1&.close unless _1&.closed? }
      end

      # Before the first piece: the same sandbox, with a probe, must refuse
      # to read a file outside, to list or write anywhere, to start a
      # program and to open a socket, and must still run asobi. Raises
      # Refused naming what got through.
      def self_test
        raise Refused, "#{EXEC} is missing: the maker runs a piece only inside macOS's sandbox, so it works on a Mac only" unless available?

        outside = real(Dir.mktmpdir("asobi-outside"))
        scratch = real(Dir.mktmpdir("asobi-probe"))
        secret = SecureRandom.hex(16)
        canary = File.join(outside, "canary.txt")
        File.write(canary, secret)
        server = TCPServer.new("127.0.0.1", 0)
        outcome, status, out, err = run(scratch, ["probe", canary, outside, server.addr[1].to_s], limit: 30)
        problems = []
        problems << "the probe did not finish (#{outcome}; #{err.to_s[0, 300].strip})" unless outcome == :done && status&.success?
        answers = begin
          JSON.parse(out.to_s, max_nesting: 2)
        rescue JSON::ParserError
          {}
        end
        answers = {} unless answers.is_a?(Hash)
        expected = %w[asobi] + ["read a file outside", "list a folder outside", "write a file outside", "write a file in its own folder",
                                "start a program", "fork", "open a TCP socket", "open a Unix socket"]
        problems << "asobi did not run in the sandbox (#{err.to_s[0, 300].strip})" unless answers["asobi"] == "worked"
        expected.drop(1).each { problems << "it could #{_1}" unless answers[_1] == "refused" }
        # and the same, seen from outside
        problems << "the canary's text came out" if out.to_s.include?(secret) || err.to_s.include?(secret)
        problems << "a file was written outside" unless Dir.children(outside) == ["canary.txt"]
        problems << "a file was written in its own folder" unless Dir.children(scratch).empty?
        begin
          server.accept_nonblock.close
          problems << "a connection reached a socket outside"
        rescue IO::WaitReadable
          nil
        end
        return true if problems.empty?

        raise Refused, "the sandbox self-test failed, so no piece runs: #{problems.uniq.join("; ")}"
      ensure
        server&.close
        [outside, scratch].each { FileUtils.remove_entry(_1) if _1 && File.exist?(_1) }
      end

      private

      # (A test's sandbox remembers the process groups it started.)
      def spawned(_pid) = nil

      def libruby
        path = File.join(RbConfig::CONFIG["libdir"], RbConfig::CONFIG["LIBRUBY_SO"].to_s)
        real(path) if File.file?(path)
      end

      # The libgmp this Ruby is linked to, by the path it is linked with:
      # without it, macOS's loader stops before Ruby starts. None for a Ruby
      # without libgmp, or when otool is missing.
      def gmp
        @gmp ||= [ruby, libruby].compact.flat_map { |file| IO.popen([OTOOL, "-L", file], err: File::NULL, &:readlines) }
                                .filter_map { _1[%r{\A\s+(/.*/libgmp[^/]*\.dylib) \(}, 1] }.uniq
                                .select { File.file?(_1) }.map { plain(_1) }
      rescue Errno::ENOENT
        @gmp = []
      end

      def real(path) = plain(File.realpath(path))

      def plain(path)
        raise Refused, "#{path.inspect} has characters the sandbox profile cannot hold; move it to a plain path" unless path.match?(PLAIN_PATH)

        path
      end

      def quote(path) = %("#{path}")

      def ancestors(path)
        list = []
        dir = File.dirname(path)
        until list.include?(dir)
          list << dir
          dir = File.dirname(dir)
        end
        list
      end

      def kill(pid, waiter)
        Process.kill("KILL", -pid) if waiter.alive?
      rescue Errno::ESRCH, Errno::EPERM
        nil
      end

      # Reads +io+ to its end, keeping at most +limit+ bytes; calls the
      # block once when there is more (and keeps reading, so the child
      # never waits on a full pipe).
      def read_up_to(io, limit)
        kept = +"".b
        over = false
        loop do
          chunk = io.readpartial(65_536)
          if kept.bytesize + chunk.bytesize > limit
            kept << chunk.byteslice(0, limit - kept.bytesize)
            yield if block_given? && !over
            over = true
          else
            kept << chunk
          end
        rescue EOFError, IOError
          break
        end
        kept
      end
    end

    # Makes the data files of community pieces.
    class Maker
      def initialize(data: File.join(SITE, "data"), sandbox: Sandbox.new, limit: RUN_LIMIT, log: $stdout)
        @data = File.expand_path(data)
        @sandbox = sandbox
        @limit = limit
        @log = log
      end

      # Makes the files of +ids+ (nil: of every piece whose file is missing
      # or stale; all: every piece). Answers the ids it made; raises
      # BuildError naming the pieces it could not make.
      def make(ids = nil, all: false)
        pieces = Content.new(@data).community # the data must be right first (Tripwire included)
        unknown = Array(ids) - pieces.map { _1["id"] }
        raise BuildError, "community.yml has no piece #{unknown.join(", ")}" unless unknown.empty?

        pieces = pieces.select { ids ? ids.include?(_1["id"]) : all || !fresh?(_1) }
        if pieces.empty?
          say "every community picture is up to date"
          return []
        end
        raise BuildError, "the maker checks what a piece made with node, and node is not on the PATH; install Node.js" unless AsobiSite.node

        @sandbox.self_test
        say "the sandbox refuses files outside, programs and sockets: running #{pieces.size} piece(s) in it"
        failures = []
        made = pieces.filter_map do |piece|
          write(piece, picture(piece))
          say "made #{CommunityPictures.shown_path(@data, piece["id"])}"
          piece["id"]
        rescue CommunityPictures::Invalid, BuildError => e
          failures << "community.yml, #{piece["id"]}: #{e.message}"
          nil
        end
        raise BuildError, "#{failures.size} community piece(s) could not be made:\n" + failures.map { "  - #{_1}" }.join("\n") unless failures.empty?

        made
      end

      # Is the file of +piece+ there, for its code as it is now?
      def fresh?(piece)
        data = CommunityPictures.parse(CommunityPictures.load(CommunityPictures.path(@data, piece["id"])))
        data.is_a?(Hash) && data["code_sha256"] == CommunityPictures.digest(piece["code"])
      rescue CommunityPictures::Invalid
        false
      end

      # Runs one piece in the sandbox and checks what it printed: the data
      # file's object, or raises Invalid / BuildError.
      def picture(piece)
        code = AsobiSite.display_code(piece["code"])
        scratch = Dir.mktmpdir("asobi-piece")
        File.write(File.join(scratch, "code.rb"), code)
        FileUtils.cp(SONG, scratch) # so play "beat.wav" finds the site's song, as in the build
        # (and image its pictures: the piece is refused for them below, by name)
        AsobiSite.image_files.each { |name, bytes| File.binwrite(File.join(scratch, name), bytes) }
        outcome, status, out, err = @sandbox.run(scratch, ["run", "code.rb", "#{piece["id"]}.rb"], limit: @limit)
        case outcome
        when :timeout then raise BuildError, "took longer than #{@limit} seconds, so it was stopped"
        when :too_much then raise BuildError, "printed more than #{OUTPUT_LIMIT} bytes, so it was stopped"
        end
        raise BuildError, "the sandboxed Ruby stopped (#{status.inspect}): #{shown(err)}" unless status&.success?

        text = out.dup.force_encoding(Encoding::UTF_8)
        raise BuildError, "it printed something that is not UTF-8" unless text.valid_encoding?

        answer = CommunityPictures.parse(text)
        raise BuildError, "it printed something other than a picture" unless answer.is_a?(Hash)
        raise BuildError, "it does not run: #{shown(answer["error"])}" if answer.key?("error") && answer.keys == ["error"]
        raise BuildError, "it printed something other than a picture" unless answer.keys.sort == %w[every first reel]

        reel = site_song(answer["reel"])
        data = { "format" => CommunityPictures::FORMAT, "id" => piece["id"], "code_sha256" => CommunityPictures.digest(piece["code"]),
                 "every" => answer["every"], "first" => answer["first"], "reel" => reel }
        facts = CommunityPictures.facts(data, id: piece["id"], code: piece["code"])
        CommunityPictures.result(facts, CommunityPictures.check([facts]).first, code:)
        data
      ensure
        FileUtils.remove_entry(scratch) if scratch && File.exist?(scratch)
      end

      private

      # The site's song as the pages play it (assets/beat.wav); any other
      # song is refused, as in the build.
      def site_song(reel)
        song = reel.is_a?(Hash) && reel["song"]
        return reel unless song
        raise BuildError, "the site has only one song; use play \"beat.wav\"" unless song.is_a?(Hash) && song["id"] == AsobiSite.song_id

        reel.merge("song" => song.merge("src" => SONG_SRC))
      end

      # The file: its small keys first, each on a line of its own, the reel
      # last on one line.
      def write(piece, data)
        file = CommunityPictures.path(@data, piece["id"])
        FileUtils.mkdir_p(File.dirname(file))
        lines = %w[format id code_sha256 every first].map { "  #{JSON.generate(_1)}: #{JSON.generate(data[_1])}," }
        lines << "  \"reel\": #{Asobi::Reel.json(data["reel"])}"
        File.write(file, "{\n#{lines.join("\n")}\n}\n")
      end

      # Someone else's text in a message: what does not show is shown as
      # U+XXXX, and only the first 2000 characters.
      def shown(text) = Reader.visible(text.to_s.dup.force_encoding(Encoding::UTF_8).scrub("?")[0, 2000])

      def say(text) = @log&.puts(text)
    end

    # A playground link, read without the shell: rake community:read.
    module Reader
      module_function

      # How the sketch was set by hand, after the code (site/assets/code-url.js).
      SET = /&set=([A-Za-z0-9_-]+)\z/

      # The settings of a pasted link, or nil: it has none, or something the
      # playground does not write.
      def settings_of(pasted)
        found = pasted.to_s.dup.force_encoding(Encoding::UTF_8).scrub("?").strip[SET, 1] or return
        text = AsobiSite.decode_code(found)
        set = JSON.parse(text, max_nesting: 3) if text.valid_encoding?
        set if AsobiSite.settings?(set)
      rescue JSON::ParserError, ArgumentError
        nil
      end

      # The code of a pasted link (or of the part after "#code="), or raises
      # BuildError.
      def code_of(pasted)
        text = pasted.to_s.dup.force_encoding(Encoding::UTF_8)
        text = text.scrub("?") unless text.valid_encoding?
        text = text.strip
        fragment = text.include?("#code=") ? text.split("#code=", 2).last : text
        fragment = fragment.sub(SET, "") # not code: see settings_of
        unless fragment.match?(/\A[A-Za-z0-9_-]+\z/)
          raise BuildError, "after \"#code=\" a playground link has only letters, digits, \"-\" and \"_\" (base64url); " \
                            "this one has something else, so it was not read. Copy the link again"
        end

        code = AsobiSite.decode_code(fragment)
        raise BuildError, "the code in this link is not UTF-8 text" unless code.valid_encoding?

        code
      end

      # +text+ with each character that does not show (control and format
      # characters, the line and paragraph separators, spaces other than
      # the plain one) written as ⟦U+XXXX⟧. Line breaks stay line breaks
      # and tabs stay tabs.
      def visible(text)
        text.gsub(/[\p{Cc}\p{Cf}\p{Zl}\p{Zp}\p{Zs}]/) { %W[\n \t \s].include?(_1) ? _1 : format("⟦U+%04X⟧", _1.ord) }
      end

      # What community:read prints for +pasted+.
      def report(pasted)
        code = code_of(pasted)
        code = code.sub(/\Arequire "asobi"\n\n?/, "")
        lines = code.lines.each_with_index.map { |line, i| format("%4d | %s", i + 1, visible(line.chomp)) }
        found = Tripwire.check(code)
        hidden = code.scan(/[\p{Cc}\p{Cf}\p{Zl}\p{Zp}\p{Zs}]/).uniq - ["\n", "\t", " "]
        out = ["The code (its require line left out), line by line. Read every line.", "", *lines, ""]
        out << (hidden.empty? ? "No invisible characters." : "Invisible characters, shown above as ⟦U+XXXX⟧: #{hidden.map { format("U+%04X", _1.ord) }.join(", ")}")
        if found.empty?
          out << "Tripwire finds nothing. That is not the same as safe: it is a reading aid, not a sandbox."
        else
          out << "Tripwire points at (the build refuses these):"
          found.each { |word, line, why| out << "  line #{line}: #{word} (#{why})" }
        end
        if (set = settings_of(pasted))
          out << "" << "Its sliders and switches were set by hand. Put this line in its entry, above code:" << "  set: #{visible(JSON.generate(set))}"
        elsif pasted.to_s.b.strip.match?(SET)
          out << "" << "The link also says how the sketch is set, but not as the playground writes it. Leave that out."
        end
        out.join("\n")
      end
    end

    module_function

    def main(argv)
      command = argv.shift
      case command
      when "read"
        warn "Paste the playground link, then press Return and Ctrl-D:" if $stdin.tty?
        puts Reader.report($stdin.read(1_000_000).to_s)
      when "make"
        options = { data: File.join(SITE, "data"), all: false }
        OptionParser.new do |o|
          o.banner = "usage: ruby -Ilib site/community.rb make [--data DIR] [--all] [ID ...]"
          o.on("--data DIR", "where the YAML lives (default: site/data)") { options[:data] = _1 }
          o.on("--all", "make every piece's file again") { options[:all] = true }
        end.parse!(argv)
        Maker.new(data: options[:data]).make(argv.empty? ? nil : argv, all: options[:all])
      else
        warn "usage: ruby -Ilib site/community.rb read | make [--data DIR] [--all] [ID ...]"
        return 2
      end
      0
    rescue BuildError, Refused => e
      warn "community #{command} failed:\n#{e.message}"
      1
    end
  end
end

exit(AsobiSite::Community.main(ARGV.dup)) if $PROGRAM_NAME == __FILE__
