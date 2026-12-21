#!/bin/zsh
set -euo pipefail
cd "${0:A:h}/.."
runner=$(mktemp -d)
trap 'rm -rf "$runner"' EXIT
export HOME="$runner/home"
apps="$runner/Applications"
mkdir -p "$apps" "$HOME/bin"
export PATH="$HOME/bin:/usr/bin:/bin"
export HOMEBREW_BUNDLE_CASK_SKIP=existing HOMEBREW_BUNDLE_MAS_SKIP=42
unset NODE_USE_SYSTEM_CA
source scripts/mac-env.zsh
fake_binary() {
  mkdir -p "${1:h}"
  printf '#!/bin/sh\necho %s\n' "$2" > "$1"
  chmod +x "$1"
}
fake_binary "$HOME/bin/codex" fallback
configure_codex
[[ "$(codex --version)" == fallback ]]
fake_binary "$HOME/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex" bundled
configure_codex
[[ "$(codex --version)" == bundled ]]
configure_amd_apps "$apps"
[[ "$HOMEBREW_BUNDLE_CASK_SKIP" == existing && "$HOMEBREW_BUNDLE_MAS_SKIP" == 42 ]]
fake_binary "$apps/Google Chrome.app/Contents/MacOS/Google Chrome" chrome
fake_binary "$apps/Visual Studio Code.app/Contents/Resources/app/bin/code" vscode
for app in Keynote Numbers Pages; do
  fake_binary "$apps/$app Creator Studio.app/Contents/MacOS/$app" office
done
configure_amd_apps "$apps"
[[ "$(code --version)" == vscode && "$NODE_USE_SYSTEM_CA" == 1 ]]
[[ "$HOMEBREW_BUNDLE_CASK_SKIP" == "existing google-chrome visual-studio-code" ]]
[[ "$HOMEBREW_BUNDLE_MAS_SKIP" == "42 361285480 361304891 361309726" ]]
print 'PASS: bundled CLI, managed app detection, Apple replacements, and existing exclusions'
