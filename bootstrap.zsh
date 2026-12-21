#!/usr/bin/env zsh
# Safe, resumable macOS bootstrap. Run with --apply after reviewing the plan.
set -euo pipefail

usage() {
  print "Usage: ./bootstrap.zsh [--apply] [--profile personal|amd|legacy-work] [--backup-dir DIR] [--dotfiles-branch BRANCH]"
  print "Use --backup-dir for local gpg-key.age and ssh-keys.age files (AMD default: ~/Downloads/keys-backup)."
  print "Without --apply, print the recovery sequence and exit."
}
bootstrap_dir="${${(%):-%x}:A:h}"
source "$bootstrap_dir/scripts/mac-env.zsh"
apply=false
dotfiles_branch=main
profile=""
backup_dir=""
while (( $# > 0 )); do
  case "$1" in
    --apply) apply=true; shift ;;
    --profile)
      (( $# >= 2 )) || { usage >&2; exit 2; }
      profile="$2"
      case "$profile" in personal|amd|legacy-work) ;; *) usage >&2; exit 2 ;; esac
      shift 2 ;;
    --backup-dir)
      (( $# >= 2 )) && [[ -n "$2" ]] || { usage >&2; exit 2; }
      backup_dir="$2"
      shift 2 ;;
    --dotfiles-branch)
      (( $# >= 2 )) || { usage >&2; exit 2; }
      dotfiles_branch="$2"
      shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
done
# Only accept a normal branch name, not flags/refspecs or shell expressions.
if [[ ! "$dotfiles_branch" =~ '^[a-zA-Z0-9][a-zA-Z0-9._/-]*$' ]] ||
   [[ "$dotfiles_branch" == *..* ]]; then
  print -u2 "Invalid dotfiles branch: $dotfiles_branch"
  exit 2
fi

[[ "$(uname -s)" == Darwin ]] || { print -u2 "ERROR: macOS is required"; exit 1; }
arch="$(uname -m)"
[[ "$arch" == arm64 || "$arch" == x86_64 ]] || { print -u2 "ERROR: unsupported architecture: $arch"; exit 1; }

if [[ "$profile" == amd && -z "$backup_dir" && -d "$HOME/Downloads/keys-backup" ]]; then
  backup_dir="$HOME/Downloads/keys-backup"
fi
print "Bootstrap steps: developer tools, Homebrew, Codex CLI, recovery keys, private GitHub repos,"
print "password-store/age identity, chezmoi review, then Homebrew and mise packages."
print "On main, synchronize environment repositories and verify their remote branch heads."
print "Selected dotfiles branch: $dotfiles_branch"
print "Profile: ${profile:-existing selection or legacy username default}"
if [[ -n "$backup_dir" ]]; then
  print "Local encrypted backups: $backup_dir"
fi
if [[ "$profile" == amd ]]; then
  print "Interactive AMD setup also offers a guided first launch of desktop apps."
fi
print "Review the recovery instructions in the selected dotfiles branch README."
if [[ "$apply" != true ]]; then
  print "Planning only. Re-run with --apply to make changes."
  exit 0
fi

read -r "answer?Approve prerequisite installations, credential permissions, and source initialization? [y/N] "
[[ "$answer" == [yY] ]] || exit 0

if ! xcode-select -p >/dev/null 2>&1; then
  print -u2 "Apple command line developer tools are required."
  xcode-select --install || true
  print -u2 "Complete Apple's installer, then rerun this script."
  exit 1
fi

brew_prefix=/usr/local
[[ "$arch" == arm64 ]] && brew_prefix=/opt/homebrew
if [[ ! -x "$brew_prefix/bin/brew" ]]; then
  print "Homebrew is missing. Review the official installer before proceeding."
  read -r "answer?Install Homebrew from brew.sh now? [y/N] "
  [[ "$answer" == [yY] ]] || exit 1
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
fi
[[ -x "$brew_prefix/bin/brew" ]] || { print -u2 "ERROR: Homebrew not found"; exit 1; }
eval "$("$brew_prefix/bin/brew" shellenv)"

configure_codex
if [[ -t 0 ]]; then
  export GPG_TTY="$(tty)"
fi

# Stage 0: get the local AI troubleshooting agent available before private
# credentials or dotfiles are required. Never launch it automatically.
if ! command -v codex >/dev/null 2>&1; then
  print "Installing Codex CLI for interactive bootstrap troubleshooting..."
  brew install --cask codex
fi
if ! command -v codex >/dev/null 2>&1 || ! codex --version >/dev/null 2>&1; then
  print -u2 "ERROR: Codex CLI did not start. Check macOS approval or install ChatGPT with its bundled CLI and retry."
  exit 1
fi
print "Codex CLI is ready. Run 'codex' in a separate terminal to sign in and diagnose setup failures."

# Essentials needed BEFORE chezmoi can render templates or run hooks.
brew install age gnupg pass chezmoi git gh

# pass selects gpg2 if present. Install the same link Chezmoi will manage,
# before recovering the age identity (Chezmoi cannot manage it yet).
[[ -x "$brew_prefix/bin/gpg" ]] || { print -u2 "ERROR: Homebrew GPG is missing"; exit 1; }
mkdir -p "$HOME/.local/libexec/pass-gpg"
ln -sfn "$brew_prefix/bin/gpg" "$HOME/.local/libexec/pass-gpg/gpg2"
export PATH="$HOME/.local/libexec/pass-gpg:$PATH"
rehash

# Recover missing credentials from local encrypted files. Decrypted data stays
# in an owner-only temporary directory and is removed on success or failure.
restore_ssh_keys() (
  umask 077
  local encrypted="$1" stage listing metadata entry member key
  local -a members=()
  stage=$(mktemp -d) || exit 1
  trap 'rm -rf "$stage"' EXIT
  trap 'exit 1' HUP INT TERM
  age --decrypt "$encrypted" > "$stage/ssh-keys.tar.gz" || exit 1
  listing=$(/usr/bin/tar -tzf "$stage/ssh-keys.tar.gz") || exit 1
  metadata=$(/usr/bin/tar -tvzf "$stage/ssh-keys.tar.gz") || exit 1
  for entry in "${(@f)metadata}"; do
    [[ "$entry" == -* || "$entry" == d* ]] || {
      print -u2 "ERROR: SSH backup contains a non-regular key entry."
      exit 1
    }
  done
  for member in "${(@f)listing}"; do
    if [[ "$member" == .ssh/ || "$member" == .ssh ]]; then
      continue
    fi
    # The supported archive contains only SSH private/public key filenames.
    if [[ ! "$member" =~ '^\.ssh/id_[a-zA-Z0-9_-]+(\.pub)?$' ]]; then
      print -u2 "ERROR: unexpected entry in SSH backup; use an archive of .ssh/id_* keys."
      exit 1
    fi
    members+=("$member")
  done
  (( ${#members} > 0 )) || { print -u2 "ERROR: SSH backup contains no keys."; exit 1; }
  /usr/bin/tar -xkzf "$stage/ssh-keys.tar.gz" -C "$stage" -- "${members[@]}" || exit 1
  [[ -d "$stage/.ssh" && ! -L "$stage/.ssh" ]] || exit 1
  for member in "${members[@]}"; do
    key="$stage/$member"
    [[ -f "$key" && ! -L "$key" ]] || { print -u2 "ERROR: SSH backup contains a non-regular key entry."; exit 1; }
  done
  [[ -s "$stage/.ssh/id_personal" ]] || { print -u2 "ERROR: SSH backup lacks id_personal."; exit 1; }
  mkdir -p "$HOME/.ssh" || exit 1
  chmod 700 "$HOME/.ssh" || exit 1
  for member in "${members[@]}"; do
    key="$HOME/$member"
    if [[ ! -e "$key" && ! -L "$key" ]]; then
      # Stage files are private; no existing key is replaced.
      install -m 600 "$stage/$member" "$key" || exit 1
    fi
  done
)

restore_gpg_key() (
  umask 077
  local encrypted="$1" stage
  stage=$(mktemp -d) || exit 1
  trap 'rm -rf "$stage"' EXIT
  trap 'exit 1' HUP INT TERM
  age --decrypt "$encrypted" > "$stage/gpg-key" || exit 1
  [[ -s "$stage/gpg-key" ]] || exit 1
  gpg --import "$stage/gpg-key" || exit 1
)

if [[ ! -s "$HOME/.ssh/id_personal" ]]; then
  if [[ -n "$backup_dir" && -f "$backup_dir/ssh-keys.age" ]]; then
    print "Restoring missing SSH keys from local encrypted backup..."
    restore_ssh_keys "$backup_dir/ssh-keys.age"
  fi
  [[ -s "$HOME/.ssh/id_personal" ]] || { print -u2 "ERROR: restore ~/.ssh/id_personal or provide --backup-dir containing ssh-keys.age."; exit 1; }
fi
chmod 700 "$HOME/.ssh"
chmod 600 "$HOME/.ssh/id_personal"
if ! gpg --list-secret-keys --with-colons 2>/dev/null | grep -q '^sec:'; then
  if [[ -n "$backup_dir" && -f "$backup_dir/gpg-key.age" ]]; then
    print "Restoring GPG key from local encrypted backup..."
    restore_gpg_key "$backup_dir/gpg-key.age"
  fi
  gpg --list-secret-keys --with-colons 2>/dev/null | grep -q '^sec:' || {
    print -u2 "ERROR: restore your GPG private key or provide --backup-dir containing gpg-key.age."
    exit 1
  }
fi

bootstrap_ssh="ssh -i ${(q)HOME}/.ssh/id_personal -o IdentitiesOnly=yes"
# Reuse the same identity for the private clones and subsequent env-sync.
# Cache an unlocked SSH key in the existing agent for at most one hour.
if [[ "$profile" == amd ]]; then
  bootstrap_ssh+=" -o AddKeysToAgent=1h"
fi
# Avoid depending on the chezmoi-managed ~/.ssh/config before chezmoi is applied.
if ! GIT_SSH_COMMAND="$bootstrap_ssh" \
    git ls-remote git@github.com:mrjana/dotfiles.git HEAD >/dev/null; then
  print -u2 "ERROR: GitHub SSH authentication for mrjana/dotfiles failed."
  exit 1
fi

if [[ ! -d "$HOME/.password-store/.git" ]]; then
  GIT_SSH_COMMAND="$bootstrap_ssh" \
    git clone git@github.com:mrjana/password-store.git "$HOME/.password-store"
fi

# No decrypted secret should be passed to the terminal, logs, or the AI agent.
age_key="$HOME/.config/chezmoi/key.txt"
if [[ ! -s "$age_key" ]]; then
  (umask 077
   mkdir -p "$HOME/.config/chezmoi"
   temp_key="$(mktemp "$HOME/.config/chezmoi/.key.XXXXXX")"
   trap 'rm -f "$temp_key"' EXIT
   pass show chezmoi/age-key > "$temp_key"
   [[ -s "$temp_key" ]] || exit 1
   mv "$temp_key" "$age_key"
  ) || { print -u2 "ERROR: unable to retrieve chezmoi age identity"; exit 1; }
fi
chmod 600 "$age_key"

typeset -a profile_args
profile_args=(--promptDefaults)
if [[ -n "$profile" ]]; then
  profile_args=(--prompt --promptChoice "Machine profile=$profile")
fi
GIT_SSH_COMMAND="$bootstrap_ssh" chezmoi init --ssh --branch "$dotfiles_branch" "${profile_args[@]}" mrjana
effective_profile=$(chezmoi execute-template '{{ get . "machine_profile" }}')
if [[ -n "$profile" && "$effective_profile" != "$profile" ]]; then
  print -u2 "ERROR: chezmoi did not persist the selected profile '$profile'."
  exit 1
fi
source_dir="$(chezmoi source-path)"
actual_branch="$(git -C "$source_dir" branch --show-current)"
if [[ "$actual_branch" != "$dotfiles_branch" ]]; then
  print -u2 "ERROR: Chezmoi source is on '$actual_branch', not '$dotfiles_branch'."
  print -u2 "Inspect the repository at $source_dir and switch to the intended branch before proceeding."
  exit 1
fi
print "Review the proposed changes; hooks may install software or change macOS settings."
# Status lists paths without exposing existing secrets through a raw diff.
# Inspect diffs only in an owner-controlled terminal, never in agent logs.
chezmoi status
read -r "answer?Have you reviewed the proposed files and hooks locally and approve overwrites, installations and preference changes? [y/N] "
[[ "$answer" == [yY] ]] || { print "Changes not applied."; exit 0; }
if [[ "$effective_profile" == amd ]]; then
  configure_amd_apps /Applications
  # Install the explicit third-party formula before Bundle processes the tap.
  if grep -q '^brew "amar1729/formulae/browserpass"' "$source_dir/Brewfile" && ! brew list --formula browserpass >/dev/null 2>&1; then
    brew tap amar1729/formulae
    brew install amar1729/formulae/browserpass
  fi
fi
chezmoi apply

# env-sync is managed by dotfiles and may not be on this shell's PATH yet.
# Review branches intentionally remain on the selected branch instead of main.
if [[ "$dotfiles_branch" == main ]]; then
  env_sync="$HOME/.local/bin/env-sync"
  [[ -x "$env_sync" ]] || { print -u2 "ERROR: env-sync is missing. Update dotfiles and rerun bootstrap."; exit 1; }
  "$env_sync"
else
  print "Skipping env-sync for review branch '$dotfiles_branch' (env-sync requires main)."
fi

# Runtime installation is separate from installing the mise executable.
mise install
chezmoi doctor
if [[ "$dotfiles_branch" == main ]]; then
  "$env_sync" --check
fi
if [[ "$effective_profile" == amd ]] && ! gh auth status --hostname github.com >/dev/null 2>&1; then
  read -r "answer?Sign in to GitHub CLI in your browser now, without uploading an SSH key? [Y/n] "
  if [[ -z "$answer" || "$answer" == [yY] ]]; then
    gh auth login --hostname github.com --git-protocol ssh --skip-ssh-key --web
    gh auth status --hostname github.com >/dev/null 2>&1
  else
    print "GitHub CLI sign-in skipped. SSH access is independent."
  fi
fi
if [[ "$effective_profile" == amd ]]; then
  if [[ -t 0 ]]; then
    print "First launch opens desktop apps from Brewfile casks and Mac App Store entries."
    read -r "answer?Run the guided launch now? [Y/n] "
    if [[ -z "$answer" || "$answer" == [yY] ]]; then
      zsh -f "$bootstrap_dir/scripts/first-launch.zsh"
    else
      print "Skipped. Run later with zsh -f ${(q)bootstrap_dir}/scripts/first-launch.zsh"
    fi
  else
    print "Noninteractive setup skipped desktop launches."
  fi
  # Long installs can outlive the agent cache. Compare without displaying key data.
  if ! pass show chezmoi/age-key | cmp -s - "$age_key"; then
    print -u2 "ERROR: could not confirm the local Chezmoi identity against password-store."
    exit 1
  fi
fi
print "Bootstrap completed. Verify with zsh ~/bootstrapmac/scripts/verify-mac.zsh"
