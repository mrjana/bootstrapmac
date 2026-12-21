#!/bin/zsh -f
set -euo pipefail
cd "${0:A:h}/.."
source scripts/first-launch.zsh
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
export HOME="$root/home"
mkdir -p "$root/Ghostty.app" "$root/Zed.app" "$HOME/Applications/ChatGPT.app"

# No real applications, network, or security dialogs.
app_state() {
  if [[ -f "$root/ready" ]]; then print ready
  elif [[ -f "$root/opened" ]]; then print pending
  else print absent; fi
}
assess_image() { print image >> "$root/trace"; }
assess_app() { print assess >> "$root/trace"; [[ "$scenario" != rejected ]]; }
launch_app() {
  print "open:$1" >> "$root/trace"
  touch "$root/opened"
  if [[ "$scenario" == ready ]]; then touch "$root/ready"; fi
}
scenario=ready
first_launch "$root/Ghostty.app" ghostty 0
[[ "$(cat "$root/trace")" == $'image\nassess\n'"open:$root/Ghostty.app" ]]
first_launch "$root/Ghostty.app" ghostty 0
[[ $(grep -c '^open:' "$root/trace") == 1 ]]
rm "$root/ready" "$root/opened"
scenario=rejected
if first_launch "$root/Ghostty.app" ghostty 0; then exit 1; fi
[[ ! -e "$root/opened" ]]
scenario=blocked
if first_launch "$root/Ghostty.app" ghostty 0; then exit 1; fi
[[ -f "$root/opened" ]]
if first_launch "$root/Missing.app" missing 0; then exit 1; fi
# An unresolved first launch must not be buried under later prompts.
rm "$root/opened"
if launch_suite "$root" 0 </dev/null; then exit 1; fi
[[ "$(tail -1 "$root/trace")" == "open:$root/Ghostty.app" ]]
mkdir -p "$root"/{Warp,iTerm,"Alfred 6",Ollama}.app
first_launch() { [[ -d "$1" ]] || return 1; print "$1" >> "$root/order"; }
launch_suite "$root" 0 </dev/null
[[ $(wc -l < "$root/order") -eq 7 ]]
[[ "$(tail -1 "$root/order")" == "$HOME/Applications/ChatGPT.app" ]]
print 'PASS: first launch checks, ready rerun, rejected signature, pending process and missing app'
