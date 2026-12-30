# frozen_string_literal: true

# The process that sends a sketch's loops over OSC (DESIGN.md section 18,
# "OSC を送る"). The live view (Asobi::Live::OSCOut) starts it, only for a
# sketch that sends in a loop:
#
#   ruby --disable-gems lib/asobi/osc_out.rb
#
# A process of its own, as Ruby runs one thread at a time: while the live
# view works out a picture, a thread there would send 70 to 230 ms late.
#
# It knows nothing of pictures. Each line on its standard input is one JSON
# object with what changed:
#
#   to     ["127.0.0.1", 4560], where to send
#   loops  [[every, [[at, bytes], ...]], ...]: how many seconds a loop takes,
#          and when in it which message goes (OSC.write's bytes, in base64);
#          [every, starts, true] for a loop in beats
#   zero   when the page's clock was at 0, in seconds of CLOCK_MONOTONIC
#          (the same in every process), or null: the clock stands
#   beat   [zero, speed] of the clock the loops in beats go by when the beat
#          comes from outside (section 19), speed 1 as fast as the page's; or
#          null: they go by the page's. It stands when the page's does
#
# It ends when its standard input closes, whatever happened to asobi.
require "json"
require "socket"

module Asobi
  module OSC
    # Which messages are due, by the page's clock and the beat's.
    class Timetable
      LATE = 0.1  # seconds: a message later than this is left out (a computer that slept)
      TINY = 1e-9 # the same moment, worked out another way

      # A clock: at 0 at +from+ of the page's seconds, +speed+ as fast.
      # Everything has gone up to its second +done+ (nil: none yet).
      Clock = Struct.new(:from, :speed, :done) do
        def at(page) = (page - from) * speed
        def page(at) = from + at / speed
        def late = LATE * speed # (a tenth of a second of the page's, at any tempo)
      end

      # A loop of +every+ seconds of +clock+: when in it (+ats+, from the
      # first) which of +messages+ goes. The next is number +i+, +round+ loops
      # in.
      Row = Struct.new(:clock, :every, :ats, :messages, :round, :i) do
        def at = round * every + ats[i]

        def step
          self.i += 1
          self.round, self.i = round + 1, 0 if i == ats.size
        end

        # On to the first one after +from+ (seconds of its clock; it began at 0).
        def go(from)
          self.round = [(from / every).floor, 0].max
          self.i = ats.bsearch_index { |at| round * every + at > from } || ats.size - 1
          step while at <= from
        end
      end

      def initialize
        @rows = []
        @zero = @beat = nil
        @page = Clock.new(0, 1)
        @beats = Clock.new(0, 1)
      end

      # The messages due at +now+, in their order. Each start goes once, and
      # the same message once at a time (loops of 1 and of 3 seconds that send
      # it meet every 3 seconds).
      def due(now)
        return [] unless @zero

        page = now - @zero
        found = []
        @rows.each do |row|
          at = row.clock.at(page)
          row.go(at - row.clock.late) if row.at < at - row.clock.late
          while row.at <= at + TINY
            found << [row.clock.page(row.at), found.size, row.messages[row.i]]
            row.step
          end
        end
        # (a clock just put back a little is before what has gone already)
        [@page, @beats].each { _1.done = [_1.done, _1.at(page)].max }
        found.sort.uniq { |at, _, bytes| [at.round(6), bytes] }.map(&:last)
      end

      # When the next one is due (nil: none).
      def next_at = @zero && @rows.map { _1.clock.page(_1.at) }.min&.+(@zero)

      # Takes what changed at +now+ (call due first: what the old times
      # still owe). A saved sketch and a clock put right by a few
      # milliseconds go on after what went out, so no start goes twice.
      def change(news, now)
        clocks_at(news, now) if news.key?("zero") || news.key?("beat")
        if news.key?("loops")
          @rows = news["loops"].map do |every, starts, beats|
            ats, bytes = starts.sort_by.with_index { |(at, _), i| [at, i] }.transpose
            Row.new(beats ? @beats : @page, every.to_f, ats, bytes.map { _1.unpack1("m0") }, 0, 0)
          end
        end
        @rows.each { _1.go(_1.clock.done + TINY) if _1.clock.done }
      end

      private

      # Another page's clock (one after a long sleep, a beat that jumped) goes
      # on from now. After standing still, with what started a moment ago: a
      # page is a few milliseconds old when it tells its time.
      def clocks_at(news, now)
        young = @zero.nil?
        @zero, @beat = { "zero" => @zero, "beat" => @beat }.merge(news).values_at("zero", "beat")
        return unless @zero

        @beats.from, @beats.speed = @beat ? [@beat[0] - @zero, @beat[1]] : [0, 1]
        [@page, @beats].each do |clock|
          at = clock.at(now - @zero)
          clock.done = young ? at - clock.late : at if clock.done.nil? || (at - clock.done).abs > clock.late
        end
      end
    end

    # Reads the lines of +input+ and sends what they say, until it closes.
    class Sender
      # A wait ends late by up to half its length, 10 ms at most (macOS lets
      # timers slip to save power): so half of what is left each time, down
      # to SHORT seconds. Then a message is a fraction of a millisecond late.
      SHORT = 0.0005

      def initialize(input)
        @news = Queue.new
        @table = Timetable.new
        @to = @socket = nil
        Thread.new do
          while (line = input.gets) do @news << JSON.parse(line) end
        ensure
          exit! # asobi is gone, or needs this no more
        end
      end

      def run
        loop do
          news = @news.pop(timeout: wait)
          now = clock
          @table.due(now).each { say(_1) }
          next unless news

          aim(*news["to"]) if news["to"]
          @table.change(news, now)
        end
      end

      private

      def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      # Seconds to wait for news before looking again (nil: until there are some).
      def wait
        at = @table.next_at or return
        left = [at - clock, 0].max
        left > SHORT ? left / 2 : left
      end

      def aim(host, port)
        @to = Addrinfo.udp(host, port)
        @socket = Socket.new(@to.pfamily, Socket::SOCK_DGRAM, 0)
      end

      # Nobody there, no network: the next one may arrive.
      def say(bytes)
        @socket&.send(bytes, 0, @to)
      rescue SystemCallError, IOError
        nil
      end
    end
  end
end

if $PROGRAM_NAME == __FILE__
  trap("INT", "IGNORE") # Ctrl-C is for asobi: it closes the input
  Asobi::OSC::Sender.new($stdin).run
end
