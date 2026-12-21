# bootstrapmac

Reproducible macOS development bootstrap. This public repository prepares a new Mac
for the private [mrjana/dotfiles](https://github.com/mrjana/dotfiles) Chezmoi
configuration. **Review the script before executing it.**

## Recovery prerequisites

- Your age-encrypted key backups and their passphrase, or previously restored keys.
- Your personal GitHub SSH private key and GPG private key. Backups can come from
  a local directory, including files transferred through an approved work-device
  transfer method. iCloud Drive is optional.
- Apple command-line developer tools: `xcode-select --install`.

The script installs minimal Homebrew tooling, then *stops with instructions* if keys
or private-repository access are unavailable. Enter secrets only in local tool prompts. The script never prints them.

## Usage

Clone the repository after installing the developer tools:

```zsh
git clone https://github.com/mrjana/bootstrapmac.git ~/bootstrapmac
cd ~/bootstrapmac
zsh bootstrap.zsh             # review plan, no modifications
zsh bootstrap.zsh --apply     # staged installation and an approval gate
```

### AMD Mac with local encrypted backups

Use Terminal and the full checkout above. Put `ssh-keys.age` and `gpg-key.age`
in `~/Downloads/keys-backup` using an approved transfer method. For another
location, add `--backup-dir "/path/to/backups"`. Keep the files encrypted.

```zsh
cd ~/bootstrapmac
zsh bootstrap.zsh --profile amd
zsh bootstrap.zsh --apply --profile amd
zsh scripts/verify-mac.zsh
```

The SSH backup is an age-encrypted gzip tar archive of `.ssh/id_*` files.
Include `.ssh/id_personal`. Both GitHub hostnames use this key for the same
account, including AMD work. The GPG backup is an age-encrypted secret key
export. SSH can cache a newly unlocked key in the existing agent for one hour.

On a managed Mac, install the approved ChatGPT desktop app in
`~/Applications` first if available. Bootstrap and verification prefer its
bundled Codex CLI. Otherwise the existing CLI or Homebrew cask must start
successfully. If macOS blocks that cask, install the approved app with the
bundled CLI and rerun. Keep Gatekeeper enabled.

The AMD setup reuses existing Chrome, VS Code and Creator Studio editions
of Keynote, Numbers and Pages in `/Applications`. It checks each executable
separately. Missing apps stay in the installation plan. VS Code extensions
use the system certificate store. Browserpass is installed explicitly when
listed in the Brewfile. These Bundle exclusions apply only to the bootstrap
and verifier processes. Use the verifier above for the managed Mac.

Expect local installation approvals, key unlocks and a Chezmoi review.
If GitHub CLI needs authentication, the script offers browser sign-in without
uploading a key. Skipping it leaves the verifier's GitHub CLI check pending.
A final local comparison confirms that password-store decrypts the saved
Chezmoi identity. A mismatch stops setup without replacing that file.

### First launch on an AMD Mac

Interactive AMD setup offers to open the desktop apps in your Chezmoi
`Brewfile`. Press Return to start. The standalone script also includes
`Brewfile.personal` on the personal profile. Homebrew evaluates the manifests
so conditional entries are respected. Preview the paths without opening apps,
or run the guided launch directly.

```zsh
zsh -f ~/bootstrapmac/scripts/first-launch.zsh --list
zsh -f ~/bootstrapmac/scripts/first-launch.zsh
```

Discovery uses cask app targets, package receipts and bundle IDs, then
`mas list --json` to locate App Store apps by name. It prefers matching
per-user installations, skips duplicate paths and reports casks without a
discoverable GUI. Command-line tools and editor extensions have no desktop
launch step. Leave apps open during the check. Already-running apps that
have finished launching are skipped.

For each closed app the script asks Gatekeeper to assess the cached Homebrew
disk image when available, checks the app signature and Gatekeeper decision,
then requests a normal launch. A successful assessment or a process ID alone
can miss a blocked launch. The script waits up to 60 seconds for macOS to
report launch completion. It pauses for retry if the app is missing, blocked
or slow to start. This does not verify sign-in or app-specific setup.

macOS still controls approval. If you see a verification warning, choose
**Done** and consult [Apple’s guidance](https://support.apple.com/en-us/102445)
and company policy before deciding whether to approve that specific app in
**Privacy & Security**. For a failed signature, a malware alert, or unavailable
approval, stop and contact IT. The script never disables Gatekeeper, removes
quarantine or approves dialogs. If you stop, rerun the standalone command
above when ready. Run the main bootstrap again to finish any remaining checks.

### Key recovery and profile selection

The script prompts for the age passphrase locally when recovery is needed. It
restores missing keys without replacing existing SSH keys, then obtains the
Chezmoi age identity from password-store as usual. Already restored personal SSH
and GPG credentials are reused on subsequent runs. The AMD profile is saved in
Chezmoi's local configuration and remains active on later `env-sync` runs.

Available profiles are `amd`, `personal`, and `legacy-work`. With no explicit
profile, the existing configuration is preserved, or the legacy username
rule is used on first initialization.

The apply command (use `--dotfiles-branch <branch>` to test an unmerged review branch):
1. Installs Homebrew if necessary (asks for permission).
2. Finds or installs and verifies Codex CLI before private credentials are needed. Open a separate terminal and run `codex` to sign in when desired.
3. Installs age, GPG, pass, git, gh and chezmoi.
4. Restores missing SSH/GPG keys from `--backup-dir` if provided, then verifies private GitHub repository access.
5. Clones password-store using a direct GitHub SSH URL if absent.
6. Restores the Chezmoi age identity from pass with restrictive permissions.
7. Initializes Chezmoi via SSH, persists the selected profile, shows a path-only `chezmoi status`, and requests approval; review sensitive diffs locally.
8. Applies the approved dotfiles and hooks, then runs the installed `env-sync`
   to synchronize the environment repositories and reapply chezmoi.
9. Installs mise runtimes, runs `chezmoi doctor`, and runs `env-sync --check`
   to verify the repositories against their live remote branches before reporting success.

Both sync commands are required to succeed for a normal `main` bootstrap. If a
repository or configuration step fails, resolve the reported problem and rerun the
bootstrap. When testing with `--dotfiles-branch <branch>` other than `main`, both
sync commands are skipped so the selected review branch is preserved.

```zsh
zsh scripts/verify-mac.zsh
```

The verifier does not print secret values. It checks installed tools, authentication
and package/runtime state but cannot independently certify personal application setup.

## Safety and platform limitations

- macOS ARM64 and Intel are supported by the script's path detection.
- No system defaults or applications change in planning mode.
- Chezmoi's approved application phase installs programs and changes user preferences.
- GitHub authentication and GPG decryption require interactive owner involvement.
- Do not pass recovered keys or tokens into AI tools, logs or GitHub Actions.
- The script is resumable. Automated tests cover planning, injected failures,
  profile selection and local encrypted recovery. A fresh managed Mac still
  requires on-machine validation.
- Use `--profile amd` on an AMD device regardless of the macOS username. The
  profile selects work-oriented dotfiles and identity; it does not alter macOS
  management profiles.

### password-store GPG selection

`pass` prefers `gpg2` over `gpg`. A scoped compatibility link at
`~/.local/libexec/pass-gpg/gpg2` selects Homebrew GPG (verified with 2.5.24),
using `/opt/homebrew/bin/gpg` on Apple Silicon or `/usr/local/bin/gpg` on Intel.
Homebrew upgrades remain supported; the version is not pinned. GPG Suite can
remain installed. Chezmoi owns the link and zsh PATH initialization, including
noninteractive `zsh -c` and login shells. Bootstrap creates it before age-key
recovery. Other shell callers should explicitly prepend this directory to PATH.

After applying both review branches, run `zsh scripts/verify-mac.zsh` from
bootstrapmac. A failed noninteractive decrypt can also mean the agent needs
interactive unlocking; it does not alone prove a missing key. Never print the
age entry or run secret-bearing commands with shell tracing. On unmanaged machines, diagnose package
requirements with `brew bundle check --file="$(chezmoi source-path)/Brewfile" --verbose`
and repeat for `Brewfile.personal` on a personal account.
