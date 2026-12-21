#!/usr/bin/env zsh
# Isolated failure-injection tests. Mock EVERY command that could modify a real
# checkout, account, credentials or machine; never invoke actual bootstrap apply.
set -euo pipefail
cd "${0:A:h}/.."
runner="$(mktemp -d)"
trap 'rm -rf "$runner"' EXIT
failures=0

create_sync_mock() {
  local home="$1"
  cat > "$home/mockbin/env-sync-mock" <<'MOCK'
#!/bin/sh
printf 'env-sync:%s\n' "$*" >> "$BOOTSTRAP_TEST_TRACE"
case "${BOOTSTRAP_TEST_SCENARIO:-}:$*" in
  sync-failure:|check-failure:--check) exit 1 ;;
esac
MOCK
  chmod +x "$home/mockbin/env-sync-mock"
}

run_case() {
  local scenario="$1" expected="$2"
  local home="$runner/$scenario"
  mkdir -p "$home/.ssh" "$home/mockbin"
  create_sync_mock "$home"
  print '#!/bin/sh' > "$home/mockbin/codex"
  chmod +x "$home/mockbin/codex"
  print 'brew "amar1729/formulae/browserpass"' > "$home/Brewfile"
  print 'synthetic-key-do-not-use' > "$home/.ssh/id_personal"
  if [[ "$scenario" == amd-recovery || "$scenario" == backup-failure ]]; then
    mkdir -p "$home/local backups"
    /usr/bin/tar -C "$home" -czf "$home/local backups/ssh-keys.age" .ssh/id_personal
    print 'synthetic-gpg-key' > "$home/local backups/gpg-key.age"
    rm "$home/.ssh/id_personal"
    if [[ "$scenario" == amd-recovery ]]; then
      mkdir -p "$home/Downloads"
      mv "$home/local backups" "$home/Downloads/keys-backup"
    fi
  fi
  local trace="$home/trace"
  : > "$trace"
  local result=0
  local reply=n
  case "$scenario" in
    apply-failure|missing-sync|sync-failure|mise-failure|doctor-failure|check-failure|review-branch|amd-recovery|backup-failure|profile-failure) reply=y ;;
  esac
  printf 'y\n%s\ny\n' "$reply" | HOME="$home" PATH="$home/mockbin:$PATH" BOOTSTRAP_TEST_SCENARIO="$scenario" BOOTSTRAP_TEST_TRACE="$trace" \
    zsh -c '
      # All functions run within this test subshell. Actual brew shellenv is
      # invoked by bootstrap using an absolute path; it is read-only.
      function command() {
        if [[ "$BOOTSTRAP_TEST_SCENARIO" == "codex-install-failure" && "$*" == "-v codex" ]]; then
          return 1
        fi
        builtin command "$@"
      }
      function xcode-select() { return 0; }
      function brew() {
        print "brew:$*" >> "$BOOTSTRAP_TEST_TRACE"
        [[ "$BOOTSTRAP_TEST_SCENARIO" == "brew-failure" || "$*" == "list --formula browserpass" ]] && return 1
        if [[ "$*" == "install --cask codex" ]]; then
          [[ "$BOOTSTRAP_TEST_SCENARIO" == "codex-install-failure" ]] && return 1
          printf "#!/bin/sh\necho codex-test-version\n" > "$HOME/mockbin/codex"
          chmod +x "$HOME/mockbin/codex"
        fi
        return 0
      }
      function gh() {
        print "gh:$*" >> "$BOOTSTRAP_TEST_TRACE"
        if [[ "$2" == login ]]; then touch "$HOME/gh-login"; fi
        [[ -f "$HOME/gh-login" ]]
      }
      function age() {
        print "age:$*" >> "$BOOTSTRAP_TEST_TRACE"
        [[ "$BOOTSTRAP_TEST_SCENARIO" == backup-failure ]] && return 1
        [[ "$1" == --decrypt ]] && cat "$2"
      }
      function gpg() {
        print "gpg:$1" >> "$BOOTSTRAP_TEST_TRACE"
        [[ "$BOOTSTRAP_TEST_SCENARIO" == "gpg-failure" ]] && return 1
        if [[ "$BOOTSTRAP_TEST_SCENARIO" == amd-recovery ]]; then
          if [[ "$1" == --import ]]; then
            touch "$HOME/gpg-imported"
            return 0
          fi
          [[ -f "$HOME/gpg-imported" ]] || return 1
        fi
        print "sec:synthetic"
      }
      function git() {
        print "git:$*" >> "$BOOTSTRAP_TEST_TRACE"
        if [[ "$*" == *"branch --show-current"* ]]; then
          if [[ "$BOOTSTRAP_TEST_SCENARIO" == review-branch ]]; then print review; else print main; fi
          return 0
        fi
        [[ "$BOOTSTRAP_TEST_SCENARIO" == "git-failure" ]] && return 1
        if [[ "$1" == clone ]]; then
          mkdir -p "$HOME/.password-store/.git"
        fi
        return 0
      }
      function pass() {
        [[ "$(readlink "$HOME/.local/libexec/pass-gpg/gpg2")" == /opt/homebrew/bin/gpg || "$(readlink "$HOME/.local/libexec/pass-gpg/gpg2")" == /usr/local/bin/gpg ]] || return 91
        [[ "$(builtin command -v gpg2)" == "$HOME/.local/libexec/pass-gpg/gpg2" ]] || return 92
        print "pass:$*" >> "$BOOTSTRAP_TEST_TRACE"
        [[ "$BOOTSTRAP_TEST_SCENARIO" == "pass-failure" ]] && return 1
        print "AGE-SECRET-KEY-SYNTHETIC-TEST-NOT-VALID"
      }
      function chezmoi() {
        print "chezmoi:$*" >> "$BOOTSTRAP_TEST_TRACE"
        if [[ "$BOOTSTRAP_TEST_SCENARIO" == "diff-failure" && "$1" == "status" ]]; then return 1; fi
        if [[ "$1" == source-path ]]; then print "$HOME"; return 0; fi
        if [[ "$1" == execute-template ]]; then
          if [[ "$BOOTSTRAP_TEST_SCENARIO" == amd-recovery ]]; then print amd; else print personal; fi
          return 0
        fi
        if [[ "$1" == apply ]]; then
          [[ "$BOOTSTRAP_TEST_SCENARIO" == apply-failure ]] && return 1
          if [[ "$BOOTSTRAP_TEST_SCENARIO" != missing-sync ]]; then
            mkdir -p "$HOME/.local/bin"
            cp "$HOME/mockbin/env-sync-mock" "$HOME/.local/bin/env-sync"
          fi
        fi
        if [[ "$BOOTSTRAP_TEST_SCENARIO" == doctor-failure && "$1" == doctor ]]; then return 1; fi
        return 0
      }
      function mise() {
        print "mise:$*" >> "$BOOTSTRAP_TEST_TRACE"
        [[ "$BOOTSTRAP_TEST_SCENARIO" != "mise-failure" ]]
      }
      if [[ "$BOOTSTRAP_TEST_SCENARIO" == review-branch ]]; then
        source ./bootstrap.zsh --apply --dotfiles-branch review
      elif [[ "$BOOTSTRAP_TEST_SCENARIO" == backup-failure ]]; then
        source ./bootstrap.zsh --apply --profile amd --backup-dir "$HOME/local backups"
      elif [[ "$BOOTSTRAP_TEST_SCENARIO" == profile-failure || "$BOOTSTRAP_TEST_SCENARIO" == amd-recovery ]]; then
        source ./bootstrap.zsh --apply --profile amd
      else
        source ./bootstrap.zsh --apply
      fi
    ' > "$home/output" 2>&1 || result=$?
  if [[ "$expected" == failure && "$result" == 0 ]] ||
     [[ "$expected" == success && "$result" != 0 ]]; then
    print -u2 "FAIL: $scenario expected $expected, rc=$result"
    sed -E "s/AGE-SECRET-KEY-[A-Z0-9-]+/[REDACTED]/g" "$home/output" | tail -n 12 >&2
    (( failures += 1 ))
  else
    print "PASS: $scenario (rc=$result)"
  fi
  case "$scenario" in
    mise-failure|doctor-failure|check-failure|review-branch|amd-recovery)
      if ! grep -qx 'mise:install' "$trace"; then
        print -u2 "FAIL: $scenario did not attempt runtime installation"
        (( failures += 1 ))
      fi ;;
    *)
      if grep -q '^mise:' "$trace"; then
        print -u2 "FAIL: $scenario unexpectedly installed runtimes"
        (( failures += 1 ))
      fi ;;
  esac
  case "$scenario" in
    sync-failure|mise-failure|doctor-failure|check-failure|amd-recovery)
      if ! grep -qx 'env-sync:' "$trace"; then
        print -u2 "FAIL: $scenario did not attempt env-sync"
        (( failures += 1 ))
      fi ;;
    *)
      if grep -q '^env-sync:' "$trace"; then
        print -u2 "FAIL: $scenario unexpectedly ran env-sync"
        (( failures += 1 ))
      fi ;;
  esac
  if [[ "$scenario" == check-failure || "$scenario" == amd-recovery ]]; then
    if ! grep -qx 'env-sync:--check' "$trace"; then
      print -u2 "FAIL: check-failure did not attempt verification"
      (( failures += 1 ))
    fi
  elif grep -qx 'env-sync:--check' "$trace"; then
    print -u2 "FAIL: $scenario unexpectedly attempted verification"
    (( failures += 1 ))
  fi
  if [[ "$scenario" == "diff-failure" ]] && grep -q '^chezmoi:apply' "$trace"; then
    print -u2 "FAIL: failed diff continued to apply"
    (( failures += 1 ))
  fi
  if [[ "$scenario" == "brew-failure" ]] && grep -q '^chezmoi:' "$trace"; then
    print -u2 "FAIL: failed brew continued to chezmoi"
    (( failures += 1 ))
  fi
  if [[ "$expected" == failure ]] && grep -q 'Bootstrap completed' "$home/output"; then
    print -u2 "FAIL: $scenario reported success despite an injected failure"
    (( failures += 1 ))
  fi
  if [[ "$scenario" == amd-recovery ]]; then
    grep -qx "brew:install amar1729/formulae/browserpass" "$trace" || (( failures += 1 ))
    grep -qx "gh:auth login --hostname github.com --git-protocol ssh --skip-ssh-key --web" "$trace" || (( failures += 1 ))
    [[ "$(grep -c "^pass:show chezmoi/age-key" "$trace")" == 2 ]] || (( failures += 1 ))
    if ! grep -q '^chezmoi:init .*--promptChoice Machine profile=amd' "$trace" ||
       [[ ! -s "$home/.ssh/id_personal" || ! -f "$home/gpg-imported" ]]; then
      print -u2 "FAIL: AMD selection or local key recovery did not complete"
      (( failures += 1 ))
    fi
  fi
  if [[ "$scenario" == profile-failure || "$scenario" == backup-failure ]] && grep -q '^chezmoi:apply' "$trace"; then
    print -u2 "FAIL: $scenario continued to apply"
    (( failures += 1 ))
  fi
  # No secret or the synthetic token should appear in output.
  if grep -q 'AGE-SECRET-KEY-SYNTHETIC' "$home/output"; then
    print -u2 "FAIL: token leaked to stdout/stderr"
    (( failures += 1 ))
  fi
}
run_case brew-failure failure
run_case codex-install-failure failure
run_case gpg-failure failure
run_case git-failure failure
run_case pass-failure failure
run_case diff-failure failure
run_case apply-failure failure
run_case missing-sync failure
run_case sync-failure failure
run_case mise-failure failure
run_case doctor-failure failure
run_case check-failure failure
run_case user-declines success
run_case review-branch success
run_case amd-recovery success
run_case backup-failure failure
run_case profile-failure failure


# Happy path, then repeat against the same isolated home. The second execution
# must not re-clone the password store or re-decrypt/write the age key.
test_home="$runner/repeat"
mkdir -p "$test_home/.ssh" "$test_home/mockbin"
create_sync_mock "$test_home"
print 'synthetic-key-do-not-use' > "$test_home/.ssh/id_personal"
: > "$test_home/trace"
mock_driver() {
  local home="$1"
  HOME="$home" PATH="$home/mockbin:$PATH" BOOTSTRAP_TEST_TRACE="$home/trace" zsh -c '
    function xcode-select() { return 0; }
    function brew() {
      print "brew:$*" >> "$BOOTSTRAP_TEST_TRACE"
      if [[ "$*" == "install --cask codex" ]]; then
        printf "#!/bin/sh\necho codex-test-version\n" > "$HOME/mockbin/codex"
        chmod +x "$HOME/mockbin/codex"
      fi
      return 0
    }
    function gpg() { print "sec:synthetic"; }
    function git() {
      print "git:$*" >> "$BOOTSTRAP_TEST_TRACE"
      if [[ "$*" == *"branch --show-current"* ]]; then print main; return 0; fi
      if [[ "$1" == clone ]]; then mkdir -p "$HOME/.password-store/.git"; fi
    }
    function pass() {
        [[ "$(readlink "$HOME/.local/libexec/pass-gpg/gpg2")" == /opt/homebrew/bin/gpg || "$(readlink "$HOME/.local/libexec/pass-gpg/gpg2")" == /usr/local/bin/gpg ]] || return 91
        [[ "$(builtin command -v gpg2)" == "$HOME/.local/libexec/pass-gpg/gpg2" ]] || return 92
      print "pass:$*" >> "$BOOTSTRAP_TEST_TRACE"
      print "AGE-SECRET-KEY-SYNTHETIC-TEST-NOT-VALID"
    }
    function chezmoi() {
      print "chezmoi:$*" >> "$BOOTSTRAP_TEST_TRACE"
      if [[ "$1" == apply ]]; then
        mkdir -p "$HOME/.local/bin"
        cp "$HOME/mockbin/env-sync-mock" "$HOME/.local/bin/env-sync"
      fi
      return 0
    }
    function mise() { print "mise:$*" >> "$BOOTSTRAP_TEST_TRACE"; }
    source ./bootstrap.zsh --apply
  ' <<< $'y\ny'
}
assert_sync_order() {
  local actual expected
  actual=$(grep -E '^(chezmoi:apply|env-sync:|mise:install|chezmoi:doctor)' "$test_home/trace")
  expected=$'chezmoi:apply\nenv-sync:\nmise:install\nchezmoi:doctor\nenv-sync:--check'
  if [[ "$actual" != "$expected" ]]; then
    print -u2 "FAIL: unexpected bootstrap sync sequence: $actual"
    (( failures += 1 ))
  fi
}
mock_driver "$test_home" > "$test_home/first.out" 2>&1 || {
  print -u2 "FAIL: mocked successful bootstrap"; tail -n 12 "$test_home/first.out" >&2; (( failures += 1 ))
}
assert_sync_order
if [[ ! -s "$test_home/.config/chezmoi/key.txt" ]]; then
  print -u2 "FAIL: missing recovered age key"; (( failures += 1 ))
fi
: > "$test_home/trace"
mock_driver "$test_home" > "$test_home/second.out" 2>&1 || {
  print -u2 "FAIL: mocked second bootstrap"; (( failures += 1 ))
}
assert_sync_order
if grep -Eq '^(pass:|git:clone|brew:install --cask codex)' "$test_home/trace"; then
  print -u2 "FAIL: repeated recovery or clone on rerun"; (( failures += 1 ))
else
  print "PASS: mocked safe rerun skips recovered credentials"
fi
if grep -q 'AGE-SECRET-KEY-SYNTHETIC' "$test_home/first.out" "$test_home/second.out"; then
  print -u2 "FAIL: secret exposed to stdout"; (( failures += 1 ))
fi

if (( failures )); then
  print -u2 "$failures cases failed"
  exit 1
fi
print 'All mocked failure-injection cases passed.'
