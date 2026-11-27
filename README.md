# agy-profiles

`agy-profiles` runs multiple Antigravity CLI (`agy`) accounts in parallel terminals from `bash` or `zsh`.

```sh
agp work        # run agy on the "work" account
agp personal    # run another account at the same time
agy             # run the primary ~/.gemini account
```

## Why

Antigravity CLI stores OAuth state in `~/.gemini/antigravity-cli/antigravity-oauth-token` and the session Secret Service keyring. Changing `HOME` alone leaves every terminal on the same desktop D-Bus keyring. Signing in on a second terminal overwrites the first account.

`agy-profiles` gives each profile its own `HOME`, XDG directories, private `dbus-daemon`, and unlocked `gnome-keyring-daemon`. On first run, `agy-profiles` asks whether profiles share primary `~/.gemini` config or stay isolated.

## Shared vs. isolated

| Mode | Linked from primary | Kept per profile |
| --- | --- | --- |
| `shared` | `GEMINI.md`, `skills`, `workflows`, `config`, `mcp_config.json`, `hooks.json`, `settings.json`, `~/.agents`, `~/.gitconfig`, `~/.ssh` | `antigravity-oauth-token`, `login.keyring`, `conversations`, `brain`, `conversation_summaries.db` |
| `isolated` | `~/.gitconfig`, `~/.ssh`, `~/.local/bin`, `~/.local/lib` | All of `.gemini/`, keyring, and conversation history |

## Install

Run the one-line installer to install keyring packages, `agy`, and the shell hook:

```sh
curl -fsSL https://raw.githubusercontent.com/EnRaiha/agy-profiles/main/install.sh | bash
exec "$SHELL"
```

Or clone the repository and run `install.sh`:

```sh
git clone https://github.com/EnRaiha/agy-profiles.git ~/.agy-profiles-src
~/.agy-profiles-src/install.sh
exec "$SHELL"
```

`install.sh` runs `setup-deps.sh` first. `setup-deps.sh` installs `dbus`, `gnome-keyring`, and `libsecret-tools` on Linux, then installs `agy` via `https://antigravity.google/cli/install.sh` when missing.

Pass `--skip-deps` to `install.sh` when you only want the shell source line.

```sh
~/.agy-profiles-src/setup-deps.sh --check       # check agy and keyring binaries
~/.agy-profiles-src/setup-deps.sh               # install missing keyring packages and agy
~/.agy-profiles-src/setup-deps.sh --upgrade-agy # reinstall the latest agy binary
```

## Supported package managers

`setup-deps.sh` installs Linux keyring dependencies automatically on:

- `apt-get` (Debian, Ubuntu): `curl`, `ca-certificates`, `git`, `dbus`, `gnome-keyring`, `libsecret-tools`
- `dnf` (Fedora, RHEL): `curl`, `ca-certificates`, `git`, `dbus-daemon`, `dbus-tools`, `gnome-keyring`, `libsecret`
- `pacman` (Arch, Manjaro): `curl`, `ca-certificates`, `git`, `dbus`, `gnome-keyring`, `libsecret`
- `zypper` (openSUSE): `curl`, `ca-certificates`, `git`, `dbus-1`, `gnome-keyring`, `libsecret-tools`
- `apk` (Alpine): `curl`, `ca-certificates`, `git`, `dbus`, `gnome-keyring`, `libsecret-tools`

## Usage

```sh
agy-profile-add work                  # ask share mode on first run, then scaffold "work"
agy-profile-add --isolated client     # force isolated mode for one profile
agy-profile-add --share team          # force shared mode for one profile

agp work                              # start agy and sign in once
agp work --resume                     # pass any agy flag after the profile name

agy-profile-ls                        # list primary and profiles with mode, D-Bus, and auth state
agy-profile-sync --all                # refresh shared symlinks across profiles
agy-profile-share-sessions --all      # share conversation history across profiles
agy-profile-stop --all                # stop background profile D-Bus and keyring daemons
agy-profile-setup-deps                # check or install agy and keyring binaries
agy-profile-doctor                    # check required binaries and profile state
```

Pass the profile name first: `agp work --resume`, never `agp --resume work`.

Plain `agy` stays on your primary `~/.gemini` account and desktop D-Bus.

## Bespoke profiles

In `shared` mode, `detach` replaces any shared symlink with a local copy that the profile owns.

```sh
agy-profile-detach work GEMINI.md
agy-profile-detach work settings.json
agy-profile-detach work --empty conversations brain
```

Run `agy-profile-attach` to restore the symlink to primary. The local copy moves to `<item>.bespoke.bak`.

```sh
agy-profile-attach work settings.json
```

## Shared history

Each profile keeps separate conversations by default. Link `conversations`, `brain`, and `conversation_summaries.db` to primary when you want shared history across accounts.

```sh
agy-profile-share-sessions --all
```

Existing profile history moves to `<item>.preshare.bak` before linking.

## Config

Set environment variables in `~/.bashrc` or `~/.zshrc` before sourcing `agy-profiles.sh`.

| Variable | Default | Purpose |
| --- | --- | --- |
| `AGY_PROFILES_DIR` | `~/.agy-profiles` | Directory that stores all profiles |
| `AGY_PRIMARY_HOME` | `$HOME` | Primary home directory used as the link source |
| `AGY_RUNTIME_DIR` | `${XDG_RUNTIME_DIR:-/tmp/agy-runtime-$UID}/agy-profiles` | Runtime directory for profile D-Bus sockets and PIDs |
| `AGY_BIN` | `agy` on `PATH` | Path to the `agy` binary |
| `AGY_INSTALL_URL` | `https://antigravity.google/cli/install.sh` | Installer URL used by `setup-deps.sh` |
| `AGY_PROFILE_SHARE_EXTRA` | *(empty)* | Extra `~/.gemini` items to link in `shared` mode |
| `AGY_PROFILE_SHARE_HOME_EXTRA` | *(empty)* | Extra `$HOME` items to link in `shared` mode |
| `AGY_PROFILE_SHARE_SESSIONS` | *(empty)* | Non-empty links conversation history on new profiles |

Example with extra directories:

```sh
export AGY_PROFILE_SHARE_EXTRA="notes.md custom-prompts"
export AGY_PROFILE_SHARE_HOME_EXTRA="scripts projects"
source "$HOME/.agy-profiles-src/agy-profiles.sh"
```

## How it works

1. `setup-deps.sh` checks `dbus-daemon`, `gnome-keyring-daemon`, `secret-tool`, and `agy`, installing any missing item.
2. `agy-profile-add <name>` creates `~/.agy-profiles/<name>` with mode `0700`.
3. On first run, `_agy_resolve_share_mode` asks `[Y/n]` and writes `shared` or `isolated` to `~/.agy-profiles/.share-mode`.
4. In `shared` mode, `_agy_link_shared` symlinks `~/.gemini` items and `antigravity-cli/settings.json`, replacing empty `{}` stubs up to 5 bytes.
5. On Linux, `_agy_start_bus` starts a private `dbus-daemon` and unlocks `gnome-keyring-daemon` inside the profile `XDG_DATA_HOME`.
6. `agp <name>` runs `agy` with `HOME`, `XDG_*`, and `DBUS_SESSION_BUS_ADDRESS` scoped to that process.

## Platform notes

- `Linux`: isolates both `antigravity-oauth-token` and `org.freedesktop.secrets` across concurrent sessions, including headless servers without a desktop session.
- `macOS`: `setup-deps.sh` installs `agy` and `agp` isolates `HOME` and `XDG_*` directories. Keychain isolation on macOS is unconfirmed.

## Prior art

Inspired by [habibtalib/claude-profiles](https://github.com/habibtalib/claude-profiles) (`ccp`).

## License

MIT © EnRaiha
