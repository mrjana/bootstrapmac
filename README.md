# bootstrapmac

Reproducible macOS development bootstrap. This public repository prepares a new Mac
for the private [mrjana/dotfiles](https://github.com/mrjana/dotfiles) Chezmoi
configuration. **Review the script before executing it.**

## Recovery prerequisites

- A macOS account with access to iCloud key backups and the backup age passphrase.
- Your personal GitHub SSH private key and GPG private key, recovered from age-encrypted
  iCloud backups. See the private dotfiles README for the restore commands.
- Apple command-line developer tools: `xcode-select --install`.

The script installs minimal Homebrew tooling, then *stops with instructions* if keys
or private-repository access are unavailable. It does not request or print secrets.

## Usage

Clone the repository after installing the developer tools:

```zsh
git clone https://github.com/mrjana/bootstrapmac.git ~/bootstrapmac
cd ~/bootstrapmac
zsh bootstrap.zsh             # review plan, no modifications
zsh bootstrap.zsh --apply     # staged installation and an approval gate
```

The apply command (use `--dotfiles-branch <branch>` to test an unmerged review branch):
1. Installs Homebrew if necessary (asks for permission).
2. Installs and verifies Codex CLI before private credentials are needed. Open a separate terminal and run `codex` to sign in when desired.
3. Installs age, GPG, pass, git, gh and chezmoi.
4. Verifies restored SSH/GPG keys and private GitHub repository access.
5. Clones password-store using a direct GitHub SSH URL if absent.
6. Restores the Chezmoi age identity from pass with restrictive permissions.
7. Initializes Chezmoi via SSH, shows a path-only `chezmoi status`, and requests approval; review sensitive diffs locally.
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
- The script is resumable, but on-machine testing is required before declaring it
  fully idempotent. The GitHub Actions job covers syntax and planning mode only.
- For a personal machine, choose an account name other than `jradhakr`, or adjust
  the work-account conditional in dotfiles before applying; the legacy dotfiles
  currently use this username to distinguish corporate configuration.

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
age entry or run secret-bearing commands with shell tracing. Diagnose package
requirements with `brew bundle check --file="$(chezmoi source-path)/Brewfile" --verbose`
and repeat for `Brewfile.personal` on a personal account.
