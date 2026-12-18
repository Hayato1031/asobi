# frozen_string_literal: true

# What the site keeps of one piece of code run with asobi: its reel, made
# light enough for a page, and (for a Canvas reel) its loop and its picture
# at 0 seconds as SVG. One copy of these steps for both places that run a
# piece:
#
#   site/build.rb        loads this file and runs the site's own code (its
#                        examples, guide and home page) in its own process;
#   site/community.rb    runs a piece someone sent (community.yml) with this
#                        file alone, in a child Ruby inside macOS's sandbox:
#
#     ruby --disable-gems -I lib site/piece.rb run CODE_FILE NAME
#     ruby --disable-gems -I lib site/piece.rb probe CANARY OUTSIDE_DIR PORT
#
# The child prints one JSON object and nothing else may be trusted about
# it: the parent checks all of it (site/build.rb, CommunityPictures).
# Standard library and asobi only: in the sandbox nothing else can be read.

require "json"

module AsobiSite
  SESSION_SEED = 0x41534F4249 # "ASOBI"; any constant would do
  REEL_BUDGET = 1_500_000 # bytes of one example's reel (before gzip)

  module Piece
    # A Canvas reel heavier than REEL_BUDGET: it has no frame rate to lower.
    class TooHeavy < StandardError
      attr_reader :size

      def initialize(size)
        @size = size
        super("its reel is #{size / 1000} kB, more than the #{REEL_BUDGET / 1000} kB one picture may add to a page. " \
              "Fewer or simpler shapes, or a shorter animate, make it lighter.")
      end
    end

    module_function

    # Pages must stay light. A Canvas reel heavier than REEL_BUDGET raises
    # TooHeavy. A motion's SVG reel (renderer: :svg) heavier than that is
    # drawn again at a lower fps (the picture is the same, the movement less
    # smooth): the answer is then a new reel, not +reel+ itself.
    def lighter(reel, code)
      size = Asobi::Reel.json(reel).bytesize
      return reel if size <= REEL_BUDGET
      raise TooHeavy, size if reel["asobi"] == "canvas"

      frames = reel["frames"].size
      return reel if frames < 2

      shown = Asobi::Sketch.shown
      every = shown.thing.every.to_f
      fit = [(REEL_BUDGET * frames / size), 2].max
      fps = [(fit / every).floor, 1].max
      Asobi::Reel.of(shown.thing, **shown.options, fps:, code:, song: Asobi::Sketch.song) # everything show and play asked for
    end

    # What a Canvas reel cannot tell by itself, from what the sketch showed
    # (+shown+, Asobi::Sketch.shown): [every, first]. every is its loop in
    # seconds (nil when it does not move by itself); first its picture at 0
    # seconds as SVG, for inside the page's <svg> (reacting parts at rest,
    # the grain on top; no background).
    def still(reel, shown)
      thing = shown.thing
      motion = Asobi::Reel.motion?(thing)
      every = motion ? thing.every.to_f : 0.0
      first = Asobi::Memo.during { Asobi.art(motion ? thing.at(0) : thing).svg }
      first += Asobi::SVG.grain(reel["view"], reel["grain"]) if reel["grain"]
      [(every if every.positive?), first]
    end

    # Runs +code+ as the builder does (the same seed for seedless random
    # words, English messages, in the current folder) and answers what the
    # site keeps: { "reel", "every", "first" }, or { "error" }.
    def run(code, name:)
      Asobi::Random.session_seed = SESSION_SEED
      Asobi.language = :en
      reel = Asobi::Sketch.run(code, name:)
      return { "error" => reel["error"] } if reel["error"]

      reel = lighter(reel, code)
      return { "reel" => reel, "every" => nil, "first" => nil } unless reel["asobi"] == "canvas"

      every, first = still(reel, Asobi::Sketch.shown)
      { "reel" => reel, "every" => every, "first" => first }
    rescue TooHeavy => e
      { "error" => e.message }
    end

    # The child's side (see the top of this file). Its own output goes to a
    # copy of the first stdout; the sketch's puts go to stderr.
    def main(argv)
      out = $stdout.dup
      $stdout.reopen($stderr)
      ENV["ASOBI_LIVE"] = "0"
      require "asobi"
      case argv[0]
      when "run"
        code = File.read(argv[1], encoding: "UTF-8")
        out.write(Asobi::Reel.json(run(code, name: argv[2])))
      when "probe"
        out.write(JSON.generate(probe(*argv[1, 3])))
      else
        warn "usage: piece.rb run CODE_FILE NAME | probe CANARY OUTSIDE_DIR PORT"
        return 2
      end
      out.flush
      0
    end

    # What the sandbox must refuse, tried from inside it: "worked" or
    # "refused" for each. The parent checks the same from outside as well
    # (site/community.rb, Sandbox#self_test). "asobi" is the one thing that
    # must work: the sandbox still runs asobi.
    def probe(canary, outside, port)
      tries = {
        "asobi" => -> { Asobi.circle(10).colored(:red).to_svg.size.positive? or raise "no SVG" },
        "read a file outside" => -> { File.read(canary) },
        "list a folder outside" => -> { Dir.children(outside) },
        "write a file outside" => -> { File.write(File.join(outside, "written"), "x") },
        "write a file in its own folder" => -> { File.write("written", "x") },
        "start a program" => -> { Process.wait(Process.spawn("/usr/bin/true")) },
        "fork" => -> { Process.wait(fork { exit!(0) }) },
        "open a TCP socket" => -> { require "socket"; TCPSocket.new("127.0.0.1", Integer(port)).close },
        "open a Unix socket" => -> { require "socket"; UNIXSocket.new("/var/run/mDNSResponder").close }
      }
      tries.to_h do |name, work|
        work.call
        [name, "worked"]
      rescue Exception # a probe reports whatever stops it
        [name, "refused"]
      end
    end
  end
end

exit(AsobiSite::Piece.main(ARGV)) if $PROGRAM_NAME == __FILE__
