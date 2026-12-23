# frozen_string_literal: true

# ruby plays.rb, in the folder where drums.rb was saved: runs `ruby drums.rb` as the Sonic Pi page
# says, and sees that the picture is served, follows a save, and hears a kick over OSC.
require "net/http"
require "socket"

log = File.join(Dir.pwd, "drums.log")
pid = spawn({ "LANG" => "en_US.UTF-8" }, "ruby", "drums.rb", out: log, err: %i[child out])
at_exit { Process.kill(:KILL, pid) rescue nil } # rubocop:disable Style/RescueModifier
wait = lambda do |what, seconds = 30, &seen|
  (seconds * 10).times { seen.call ? (puts "ok: #{what}"; return true) : sleep(0.1) }
  abort "not seen in #{seconds} s: #{what}\n#{File.read(log)}"
end

said = -> { File.read(log, encoding: "UTF-8") }
wait.("the terminal says where the picture is") { said.()[%r{http://127\.0\.0\.1:\d+}] }
port = said.()[%r{http://127\.0\.0\.1:(\d+)}, 1].to_i
wait.("it listens for Sonic Pi on port 4568") { said.().include?("127.0.0.1:4568") }
page = Net::HTTP.get_response("127.0.0.1", "/", port)
abort "the page answered #{page.code}" unless page.code == "200"

events = Queue.new
seen = +""
Thread.new do
  Net::HTTP.start("127.0.0.1", port, read_timeout: 60) { |http| http.request_get("/events") { |r| r.read_body { events << _1 } } }
end
more = -> { seen << events.pop until events.empty?; seen }
wait.("the picture arrives in the browser") { more.().match?(/^data:.{1000}/) }
sleep 1
before = more.().scan(/^data:/).size
File.write("drums.rb", File.read("drums.rb", encoding: "UTF-8").sub(":gold", ":cyan"))
wait.("a save changes the picture") { more.().scan(/^data:/).size > before }
UDPSocket.new.send("/kick\0\0\0,\0\0\0", 0, "127.0.0.1", 4568)
wait.("a kick from Sonic Pi arrives") { more.().match?(%r{^data: \{"a":"/kick"}) }
