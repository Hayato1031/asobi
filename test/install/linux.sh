# bash linux.sh DIR, as root in a bare Ubuntu or Debian container: follows the Linux steps as a new
# user who may use sudo. (Sonic Pi is an AppImage from its own site: not installed here.)
set -eo pipefail
dir=$1
apt-get update -qq && apt-get install -y -qq sudo >/dev/null
echo 'APT::Get::Assume-Yes "true";' > /etc/apt/apt.conf.d/90yes
useradd -m -s /bin/bash newcomer && echo 'newcomer ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/newcomer
terminal() { sudo -u newcomer -i env LANG=C.UTF-8 bash -lc "$1"; }
step() { echo "== $1: $(cat "$dir/$1.txt")"; terminal "$(cat "$dir/$1.txt")" 2>&1 | tee "/tmp/$1.log"; }

step ruby
terminal 'ruby -e "exit RUBY_VERSION >= %q(3.2)" && ruby -v'
step asobi
grep -q "1 gem installed" /tmp/asobi.log
terminal 'asobi version'
terminal "mkdir -p ~/Desktop && cp $dir/drums.rb ~/Desktop/ && cd ~/Desktop && ruby $dir/plays.rb"
