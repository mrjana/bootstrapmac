#!/usr/bin/env zsh
# Real age decryption and tar validation with disposable synthetic key fixtures.
set -euo pipefail
cd "${0:A:h}/.."
runner=$(mktemp -d)
trap 'rm -rf "$runner"' EXIT
export TEST_AGE_IDENTITY="$runner/identity"
export TEST_AGE_BIN="$(command -v age)"
age-keygen -o "$TEST_AGE_IDENTITY" 2>/dev/null
recipient=$(age-keygen -y "$TEST_AGE_IDENTITY")
backup="$runner/local backups"
fixture="$runner/fixture"
mkdir -p "$backup" "$fixture/.ssh"
print 'synthetic-personal-key' > "$fixture/.ssh/id_personal"
print 'synthetic-public-key' > "$fixture/.ssh/id_personal.pub"
print 'synthetic-amd-key' > "$fixture/.ssh/id_amd"
print 'synthetic-gpg-key' | age -r "$recipient" -o "$backup/gpg-key.age"
/usr/bin/tar -C "$fixture" -czf - .ssh | age -r "$recipient" -o "$backup/ssh-keys.age"

recovery=$(sed -n '/^restore_ssh_keys() (/,/^if \[\[ ! -s "\$HOME\/.ssh\/id_personal"/p' bootstrap.zsh | sed '$d')
export TEST_RECOVERY="$recovery"
export TEST_BACKUP="$backup"
export TEST_TMPDIR="$runner/staging"
mkdir -p "$TEST_TMPDIR"
run_recovery() {
  local home="$1" action="$2"
  mkdir -p "$home"
  HOME="$home" TMPDIR="$TEST_TMPDIR" TEST_ACTION="$action" zsh -c '
    set -euo pipefail
    # Use an ephemeral age identity in place of the interactive passphrase.
    age() { "$TEST_AGE_BIN" -i "$TEST_AGE_IDENTITY" "$@"; }
    # Never import anything into a real GPG keyring.
    gpg() { [[ "$1" == --import ]]; cp "$2" "$HOME/imported-gpg-key"; }
    eval "$TEST_RECOVERY"
    case "$TEST_ACTION" in
      ssh) restore_ssh_keys "$TEST_BACKUP/ssh-keys.age" ;;
      gpg) restore_gpg_key "$TEST_BACKUP/gpg-key.age" ;;
    esac
  '
}

home="$runner/restored"
mkdir -p "$home/.ssh"
print 'existing-amd-key' > "$home/.ssh/id_amd"
run_recovery "$home" ssh
run_recovery "$home" gpg
[[ "$(cat "$home/.ssh/id_personal")" == synthetic-personal-key ]]
[[ "$(cat "$home/.ssh/id_personal.pub")" == synthetic-public-key ]]
[[ "$(cat "$home/.ssh/id_amd")" == existing-amd-key ]]
[[ "$(cat "$home/imported-gpg-key")" == synthetic-gpg-key ]]
[[ "$(stat -f %Lp "$home/.ssh/id_personal")" == 600 ]]
[[ "$(stat -f %Lp "$home/.ssh")" == 700 ]]
[[ -z "$(ls -A "$TEST_TMPDIR")" ]]
print 'PASS: local encrypted backups restored, existing keys preserved, staging removed'

# A malformed archive must not install even its otherwise valid entries.
mv "$backup/ssh-keys.age" "$backup/valid.age"
print 'unrelated' > "$fixture/.ssh/config"
/usr/bin/tar -C "$fixture" -czf - .ssh | age -r "$recipient" -o "$backup/ssh-keys.age"
if run_recovery "$runner/bad-archive" ssh; then
  print -u2 'FAIL: rejected archive was accepted'; exit 1
fi
[[ ! -e "$runner/bad-archive/.ssh/id_personal" ]]
[[ -z "$(ls -A "$TEST_TMPDIR")" ]]
print 'PASS: unexpected archive entries rejected before installation'

# Symlink entries must not be restored, even when their names otherwise qualify.
rm "$fixture/.ssh/config" "$fixture/.ssh/id_amd" "$backup/ssh-keys.age"
ln -s /etc/passwd "$fixture/.ssh/id_amd"
/usr/bin/tar -C "$fixture" -czf - .ssh | age -r "$recipient" -o "$backup/ssh-keys.age"
if run_recovery "$runner/symlink-archive" ssh; then
  print -u2 'FAIL: symlink archive was accepted'; exit 1
fi
[[ ! -e "$runner/symlink-archive/.ssh/id_personal" ]]
[[ -z "$(ls -A "$TEST_TMPDIR")" ]]
print 'PASS: non-regular SSH key entries rejected before installation'

# Failed decryption must never install a partial key archive.
print 'invalid ciphertext' > "$backup/ssh-keys.age"
if run_recovery "$runner/bad-ciphertext" ssh; then
  print -u2 'FAIL: invalid ciphertext was accepted'; exit 1
fi
[[ ! -e "$runner/bad-ciphertext/.ssh/id_personal" ]]
[[ -z "$(ls -A "$TEST_TMPDIR")" ]]
print 'PASS: invalid encrypted backup fails without installing keys'
