# zsh test/install/mac.zsh DIR: follows the Mac steps as a newcomer does, on a GitHub machine only
# (it removes that machine's own Ruby). A new home, and a new terminal (a login zsh with nothing
# taken over) after each step that says so.
set -e
[[ -n $GITHUB_ACTIONS ]] || { echo "only for GitHub's machines: this installs things"; exit 1 }
dir=${1:A}
brew uninstall --ignore-dependencies ruby 2>/dev/null || true
export NEW_HOME=$(mktemp -d); mkdir $NEW_HOME/Desktop
terminal() { env -i HOME=$NEW_HOME USER=$USER TERM=xterm LANG=en_US.UTF-8 NONINTERACTIVE=1 /bin/zsh -lic "$1" }
step() { echo "::group::$1"; cat $dir/$1.txt; terminal "$(<$dir/$1.txt)" 2>&1 | tee $dir/$1.log; echo "::endgroup::" }
setopt pipefail

step check
grep -q "^ruby 2\.6" $dir/check.log || echo "::warning::this Mac's own Ruby is $(<$dir/check.log), the page says 2.6"
step homebrew
grep -q "Installation successful!" $dir/homebrew.log
step ruby
step again
grep -q "^ruby 4" $dir/again.log
terminal 'ruby -e "exit RUBY_VERSION >= %q(3.2)"'
step asobi
grep -q "1 gem installed" $dir/asobi.log
terminal 'asobi version' # the command is found, too
step sonic_pi
grep -q "successfully installed" $dir/sonic_pi.log
[[ -d "/Applications/Sonic Pi.app" ]]
cp $dir/drums.rb $NEW_HOME/Desktop/
terminal "cd ~/Desktop && ruby $dir/plays.rb"
