# Shared by bootstrap and the read-only verifier. Changes only this process tree.
configure_codex() {
  local cli="$HOME/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS"
  if [[ -x "$cli/codex" ]]; then
    export PATH="$cli:$PATH"
  fi
}

configure_amd_apps() {
  local apps="$1" editor="$1/Visual Studio Code.app/Contents/Resources/app/bin"
  local name id
  # Use the system trust store in the VS Code CLI. Keep TLS validation enabled.
  export NODE_USE_SYSTEM_CA=1
  if [[ -x "$apps/Google Chrome.app/Contents/MacOS/Google Chrome" ]]; then
    export HOMEBREW_BUNDLE_CASK_SKIP="${HOMEBREW_BUNDLE_CASK_SKIP:+$HOMEBREW_BUNDLE_CASK_SKIP }google-chrome"
  fi
  if [[ -x "$editor/code" ]]; then
    export PATH="$editor:$PATH"
    export HOMEBREW_BUNDLE_CASK_SKIP="${HOMEBREW_BUNDLE_CASK_SKIP:+$HOMEBREW_BUNDLE_CASK_SKIP }visual-studio-code"
  fi
  for name id in Keynote 361285480 Numbers 361304891 Pages 361309726; do
    if [[ -x "$apps/$name Creator Studio.app/Contents/MacOS/$name" ]]; then
      export HOMEBREW_BUNDLE_MAS_SKIP="${HOMEBREW_BUNDLE_MAS_SKIP:+$HOMEBREW_BUNDLE_MAS_SKIP }$id"
    fi
  done
}
