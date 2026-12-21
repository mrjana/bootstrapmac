#!/bin/zsh -f
# A PID can belong to a process held at a Gatekeeper prompt.
app_state() {
  /usr/bin/osascript -l JavaScript - "$1" <<'JXA'
ObjC.import("AppKit")
function run(argv) {
    const apps = $.NSWorkspace.sharedWorkspace.runningApplications.js
    for (const app of apps) {
        if (app.bundleURL && ObjC.unwrap(app.bundleURL.path) === argv[0] && !app.isTerminated)
            return app.isFinishedLaunching ? "ready" : "pending"
    }
    return "absent"
}
JXA
}

assess_image() {
  # Give Gatekeeper a chance to read the original installer's stapled ticket.
  # The cache can be empty or refer to a newer version. Always check the app.
  local image
  image=$(brew --cache --cask "$1" 2>/dev/null) || return 0
  if [[ "$image" == *.dmg && -f "$image" ]]; then
    /usr/sbin/spctl --assess --type open --context context:primary-signature "$image" ||
      print -u2 "Installer assessment unavailable for $1. Checking the app independently."
  fi
}

assess_app() {
  /usr/bin/codesign --verify --deep --strict "$1" &&
    /usr/sbin/spctl --assess --type execute --verbose=2 "$1"
}

launch_app() { /usr/bin/open "$1"; }

first_launch() {
  local app="$1" cask="$2" timeout="$3" state
  local -i waited=0
  [[ -d "$app" ]] || { print -u2 "Missing: $app"; return 1; }
  state=$(app_state "$app") || return 1
  if [[ "$state" == ready ]]; then
    print "Already running: $app"
    return 0
  fi
  if [[ "$state" == absent ]]; then
    print "Checking $app"
    if [[ "$cask" != - ]]; then assess_image "$cask"; fi
    if ! assess_app "$app"; then
      print -u2 "macOS could not verify $app. Check the installer and contact IT."
      return 1
    fi
    print "Opening $app. Respond to the macOS first-launch prompt."
    launch_app "$app" || return 1
  fi
  while true; do
    state=$(app_state "$app") || return 1
    if [[ "$state" == ready ]]; then
      print "Finished launching: $app"
      return 0
    fi
    if (( waited >= timeout )); then
      print -u2 "Launch not confirmed for $app ($state). Check for a macOS dialog."
      return 1
    fi
    sleep 1
    (( waited += 1 ))
  done
}

launch_suite() {
  local entries="$1" timeout="$2" entry cask app reply
  for entry in "${(@f)entries}"; do
    cask="${entry%%$'\t'*}"
    app="${entry#*$'\t'}"
    until first_launch "$app" "$cask" "$timeout"; do
      [[ -t 0 ]] || return 1
      print -u2 "Paused at $app. Resolve any macOS prompt before continuing."
      read -r "reply?Retry this app now? [Y/n] " || return 1
      [[ -z "$reply" || "$reply" == [yY] ]] || return 1
    done
  done
}

if [[ "${ZSH_EVAL_CONTEXT}" == toplevel ]]; then
  set -euo pipefail
  if (( $# > 1 )) || [[ -n "${1:-}" && "$1" != --list ]]; then
    print -u2 "Usage: zsh -f scripts/first-launch.zsh [--list]"
    exit 2
  fi
  entries=$(/usr/bin/python3 "${0:A:h}/brewfile-apps.py")
  [[ -n "$entries" ]] || { print -u2 "No desktop apps found."; exit 0; }
  if [[ "${1:-}" == --list ]]; then
    print -r -- "$entries" | cut -f2
    exit 0
  fi
  print "Opening desktop apps from the active Brewfiles in order."
  print "Leave the apps open until the check finishes. macOS may ask you to confirm."
  print "If verification fails, choose Done and review Privacy & Security or contact IT."
  if ! launch_suite "$entries" 60; then
    print -u2 "Stopped before the next app. Resolve the prompt, then retry with:"
    print -u2 "zsh -f ${(q)0:A}"
    exit 1
  fi
  print "All discovered apps finished launching."
fi
