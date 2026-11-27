# shellcheck shell=bash
# agy-profiles.sh: run multiple Antigravity CLI (agy) accounts in parallel terminals.
# Inspired by habibtalib/claude-profiles (ccp). Works in bash and zsh.
#
# Each profile gets its own HOME, XDG directories, private dbus-daemon, and
# unlocked gnome-keyring-daemon on Linux so logins never collide.

export AGY_PRIMARY_HOME="${AGY_PRIMARY_HOME:-$HOME}"
export AGY_PROFILES_DIR="${AGY_PROFILES_DIR:-$AGY_PRIMARY_HOME/.agy-profiles}"
export AGY_RUNTIME_DIR="${AGY_RUNTIME_DIR:-${XDG_RUNTIME_DIR:-/tmp/agy-runtime-$(id -u)}/agy-profiles}"

if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
  AGY_PROFILES_SRC_DIR="${AGY_PROFILES_SRC_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}"
else
  AGY_PROFILES_SRC_DIR="${AGY_PROFILES_SRC_DIR:-$AGY_PRIMARY_HOME/.agy-profiles-src}"
fi
export AGY_PROFILES_SRC_DIR

_AGY_SHARED_GEMINI=(GEMINI.md skills workflows config mcp_config.json)
_AGY_SHARED_CLI=(settings.json mcp_config.json hooks.json)
_AGY_BASE_HOME=(.gitconfig .ssh)
_AGY_SHARED_HOME=(.agents)
_AGY_SESSION_ITEMS=(conversations brain conversation_summaries.db)

_agy_valid_name() {
  case "$1" in
    ""|*[!a-zA-Z0-9_-]*) return 1 ;;
    *) return 0 ;;
  esac
}

_agy_list_subdirs() {
  [ -d "$1" ] || return 0
  OGT_ENABLED=0 find "$1" -mindepth 1 -maxdepth 1 -type d | LC_ALL=C sort
}

_agy_mkdir_private() {
  (umask 077 && mkdir -p "$@")
}

_agy_find_bin() {
  if [ -n "${AGY_BIN:-}" ] && [ -f "$AGY_BIN" ] && [ -x "$AGY_BIN" ]; then
    printf '%s\n' "$AGY_BIN"
    return 0
  fi
  if [ -f "$AGY_PRIMARY_HOME/.local/bin/agy" ] && [ -x "$AGY_PRIMARY_HOME/.local/bin/agy" ]; then
    printf '%s\n' "$AGY_PRIMARY_HOME/.local/bin/agy"
    return 0
  fi
  local d
  while IFS= read -r d; do
    [ -n "$d" ] || continue
    if [ -f "$d/agy" ] && [ -x "$d/agy" ]; then
      printf '%s\n' "$d/agy"
      return 0
    fi
  done <<EOF
$(printf '%s\n' "${PATH:-}" | tr ':' '\n')
EOF
  return 1
}

# Resolve "shared" or "isolated" mode for a profile directory.
# Prompts once on interactive first run when $AGY_PROFILES_DIR/.share-mode is absent.
_agy_resolve_share_mode() {
  local pdir="${1:-}" mode="" ans=""
  _agy_mkdir_private "$AGY_PROFILES_DIR"

  if [ -n "$pdir" ] && [ -f "$pdir/.share-mode" ]; then
    IFS= read -r mode < "$pdir/.share-mode" || true
    case "$mode" in shared|isolated) printf '%s\n' "$mode"; return 0 ;; esac
  fi

  if [ -f "$AGY_PROFILES_DIR/.share-mode" ]; then
    IFS= read -r mode < "$AGY_PROFILES_DIR/.share-mode" || true
    case "$mode" in shared|isolated) printf '%s\n' "$mode"; return 0 ;; esac
  fi

  if [ -t 0 ]; then
    printf '%s\n' "First-time agp setup: share primary ~/.gemini config, skills, plugins, MCP, and settings.json across profiles?" >&2
    printf '%s' "  (Logins and conversations stay separate by default) [Y/n]: " >&2
    IFS= read -r ans || true
    case "$ans" in
      [nN]|[nN][oO]) mode="isolated" ;;
      *) mode="shared" ;;
    esac
    printf '%s\n' "$mode" > "$AGY_PROFILES_DIR/.share-mode"
    printf 'Saved default mode (%s) in %s/.share-mode\n' "$mode" "$AGY_PROFILES_DIR" >&2
  else
    mode="shared"
  fi
  printf '%s\n' "$mode"
}

_agy_item_relpath() {
  local item="$1"
  case "$item" in
    settings.json|mcp_config.json|hooks.json)
      if [ -e "$AGY_PRIMARY_HOME/.gemini/antigravity-cli/$item" ]; then
        printf '.gemini/antigravity-cli/%s\n' "$item"
      elif [ -e "$AGY_PRIMARY_HOME/.gemini/$item" ]; then
        printf '.gemini/%s\n' "$item"
      else
        printf '.gemini/antigravity-cli/%s\n' "$item"
      fi
      ;;
    conversations|brain|conversation_summaries.db)
      printf '.gemini/antigravity-cli/%s\n' "$item"
      ;;
    .gemini/*) printf '%s\n' "$item" ;;
    *)
      if [ -e "$AGY_PRIMARY_HOME/.gemini/$item" ]; then
        printf '.gemini/%s\n' "$item"
      else
        printf '%s\n' "$item"
      fi
      ;;
  esac
}

_agy_link_sessions() {
  local pdir="$1" item src dst
  _agy_mkdir_private "$pdir/.gemini/antigravity-cli"
  for item in "${_AGY_SESSION_ITEMS[@]}"; do
    src="$AGY_PRIMARY_HOME/.gemini/antigravity-cli/$item"
    dst="$pdir/.gemini/antigravity-cli/$item"
    { [ -e "$src" ] || [ -L "$src" ]; } || continue
    [ -L "$dst" ] && continue
    [ -e "$dst" ] && mv "$dst" "$dst.preshare.bak"
    ln -s "$src" "$dst"
  done
}

_agy_link_shared() {
  local pdir="$1" mode item dst src size
  mode="$(_agy_resolve_share_mode "$pdir")"

  _agy_mkdir_private "$pdir" \
    "$pdir/.gemini" \
    "$pdir/.gemini/antigravity-cli" \
    "$pdir/.config" \
    "$pdir/.local/share/keyrings" \
    "$pdir/.cache"

  if [ -d "$AGY_PRIMARY_HOME/.local/bin" ] && [ ! -e "$pdir/.local/bin" ] && [ ! -L "$pdir/.local/bin" ]; then
    ln -s "$AGY_PRIMARY_HOME/.local/bin" "$pdir/.local/bin"
  fi
  if [ -d "$AGY_PRIMARY_HOME/.local/lib" ] && [ ! -e "$pdir/.local/lib" ] && [ ! -L "$pdir/.local/lib" ]; then
    ln -s "$AGY_PRIMARY_HOME/.local/lib" "$pdir/.local/lib"
  fi

  for item in "${_AGY_BASE_HOME[@]}"; do
    if [ -e "$AGY_PRIMARY_HOME/$item" ] && [ ! -e "$pdir/$item" ] && [ ! -L "$pdir/$item" ]; then
      ln -s "$AGY_PRIMARY_HOME/$item" "$pdir/$item"
    fi
  done

  if [ -n "${AGY_PROFILE_SHARE_SESSIONS:-}" ]; then
    _agy_link_sessions "$pdir"
  fi

  [ "$mode" = "shared" ] || return 0

  for item in "${_AGY_SHARED_HOME[@]}"; do
    if [ -e "$AGY_PRIMARY_HOME/$item" ] && [ ! -e "$pdir/$item" ] && [ ! -L "$pdir/$item" ]; then
      ln -s "$AGY_PRIMARY_HOME/$item" "$pdir/$item"
    fi
  done

  if [ -n "${AGY_PROFILE_SHARE_HOME_EXTRA:-}" ]; then
    while IFS= read -r item; do
      [ -n "$item" ] || continue
      if [ -e "$AGY_PRIMARY_HOME/$item" ] && [ ! -e "$pdir/$item" ] && [ ! -L "$pdir/$item" ]; then
        ln -s "$AGY_PRIMARY_HOME/$item" "$pdir/$item"
      fi
    done <<EOF
$(printf '%s\n' "$AGY_PROFILE_SHARE_HOME_EXTRA" | tr -s ' \t' '\n')
EOF
  fi

  for item in "${_AGY_SHARED_GEMINI[@]}"; do
    if [ -e "$AGY_PRIMARY_HOME/.gemini/$item" ] && [ ! -e "$pdir/.gemini/$item" ] && [ ! -L "$pdir/.gemini/$item" ]; then
      ln -s "$AGY_PRIMARY_HOME/.gemini/$item" "$pdir/.gemini/$item"
    fi
  done

  if [ -n "${AGY_PROFILE_SHARE_EXTRA:-}" ]; then
    while IFS= read -r item; do
      [ -n "$item" ] || continue
      if [ -e "$AGY_PRIMARY_HOME/.gemini/$item" ] && [ ! -e "$pdir/.gemini/$item" ] && [ ! -L "$pdir/.gemini/$item" ]; then
        ln -s "$AGY_PRIMARY_HOME/.gemini/$item" "$pdir/.gemini/$item"
      fi
    done <<EOF
$(printf '%s\n' "$AGY_PROFILE_SHARE_EXTRA" | tr -s ' \t' '\n')
EOF
  fi

  for item in "${_AGY_SHARED_CLI[@]}"; do
    src="$AGY_PRIMARY_HOME/.gemini/antigravity-cli/$item"
    dst="$pdir/.gemini/antigravity-cli/$item"
    [ -e "$src" ] || continue
    if [ ! -e "$dst" ] && [ ! -L "$dst" ]; then
      ln -s "$src" "$dst"
    elif [ "$item" = "settings.json" ] && [ -f "$dst" ] && [ ! -L "$dst" ]; then
      # Replace auto-created empty `{}` stub (<= 5 bytes) with symlink to primary.
      size="$(wc -c < "$dst" 2>/dev/null || echo 99)"
      if [ "${size:-99}" -le 5 ]; then
        ln -sf "$src" "$dst"
      fi
    fi
  done
}

_agy_print_help() {
  cat <<'EOF'
Usage: agp <profile> [agy-args...]

Commands:
  agp <name> [args...]                  Run agy on profile <name>
  agy-profile-add [--share|--isolated] <name>  Create profile <name>
  agy-profile-ls                        List profiles and auth state
  agy-profile-sync [<name>|--all]       Link shared config (--all)
  agy-profile-detach <name> [--empty] <item>...  Copy item locally
  agy-profile-attach <name> <item>...   Re-link item to primary
  agy-profile-share-sessions [<name>|--all]  Link session history
  agy-profile-stop <name|--all>         Stop profile D-Bus daemons
  agy-profile-setup-deps [flags]        Install agy and keyring deps
  agy-profile-doctor                    Check binaries and profiles
EOF
}

agy-profile-setup-deps() {
  local script="$AGY_PROFILES_SRC_DIR/setup-deps.sh"
  if [ ! -x "$script" ]; then
    echo "Script lookup failed at $script: executable missing. Check AGY_PROFILES_SRC_DIR." >&2
    return 1
  fi
  "$script" "$@"
}

agy-profile-add() {
  local override="" name=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --share|--shared) override="shared"; shift ;;
      --isolated|--no-share) override="isolated"; shift ;;
      -h|--help)
        echo "Usage: agy-profile-add [--share|--isolated] <name>"
        return 0
        ;;
      -*)
        echo "Flag parse failed for '$1': unknown flag. Pass --share or --isolated." >&2
        return 1
        ;;
      *) name="$1"; shift; break ;;
    esac
  done

  if [ -z "$name" ] || [ $# -gt 0 ]; then
    echo "Usage: agy-profile-add [--share|--isolated] <name>" >&2
    return 1
  fi
  if ! _agy_valid_name "$name"; then
    echo "Profile name check failed for '$name': invalid characters. Use a-z, A-Z, 0-9, _, -." >&2
    return 1
  fi

  local pdir="$AGY_PROFILES_DIR/$name"
  _agy_mkdir_private "$AGY_PROFILES_DIR"
  if [ -e "$pdir" ]; then
    echo "Profile create failed at $pdir: directory exists. Run agy-profile-sync $name." >&2
    return 1
  fi

  _agy_mkdir_private "$pdir"
  if [ -n "$override" ]; then
    printf '%s\n' "$override" > "$pdir/.share-mode"
  else
    _agy_resolve_share_mode "$pdir" >/dev/null
  fi

  _agy_link_shared "$pdir"
  echo "Profile '$name' ready at $pdir (mode: $(_agy_resolve_share_mode "$pdir"))"
  echo "Next: run 'agp $name' and sign in once."
}

_agy_start_bus() {
  local name="$1"
  [ "$(uname -s)" = "Linux" ] || return 0

  if ! command -v dbus-daemon >/dev/null 2>&1 || ! command -v gnome-keyring-daemon >/dev/null 2>&1; then
    echo "Keyring bus start failed for '$name': dbus-daemon or gnome-keyring-daemon missing. Run agy-profile-setup-deps." >&2
    return 1
  fi

  local pdir="$AGY_PROFILES_DIR/$name"
  local rdir="$AGY_RUNTIME_DIR/$name"
  local sock="$rdir/bus.sock"
  local pidfile="$rdir/dbus.pid"

  _agy_mkdir_private "$AGY_RUNTIME_DIR" "$rdir" "$pdir/.local/share/keyrings"

  if [ ! -S "$sock" ] || ! kill -0 "$(cat "$pidfile" 2>/dev/null || echo 0)" 2>/dev/null; then
    rm -f "$sock" "$pidfile"
    dbus-daemon --session \
      --address="unix:path=$sock" \
      --fork \
      --print-pid > "$pidfile"
  fi

  # Query NameHasOwner on org.freedesktop.DBus so D-Bus does not auto-activate
  # org.freedesktop.secrets without --unlock before gnome-keyring-daemon starts.
  if ! DBUS_SESSION_BUS_ADDRESS="unix:path=$sock" \
       dbus-send --session --dest=org.freedesktop.DBus --type=method_call --print-reply \
         /org/freedesktop/DBus org.freedesktop.DBus.NameHasOwner \
         string:"org.freedesktop.secrets" 2>/dev/null | grep -q "boolean true" \
     || [ ! -f "$pdir/.local/share/keyrings/login.keyring" ]; then
    HOME="$pdir" \
    XDG_CONFIG_HOME="$pdir/.config" \
    XDG_DATA_HOME="$pdir/.local/share" \
    XDG_CACHE_HOME="$pdir/.cache" \
    XDG_RUNTIME_DIR="$rdir" \
    DBUS_SESSION_BUS_ADDRESS="unix:path=$sock" \
      sh -c 'printf "\n" | gnome-keyring-daemon --daemonize --replace --unlock --components=secrets >/dev/null 2>&1 || gnome-keyring-daemon --daemonize --replace --start --components=secrets >/dev/null 2>&1'
  fi
}

agy-profile() {
  local name="${1:-}"
  case "$name" in
    -h|--help)
      _agy_print_help
      return 0
      ;;
    "")
      _agy_print_help
      echo ""
      agy-profile-ls
      return 1
      ;;
  esac
  shift

  if ! _agy_valid_name "$name"; then
    echo "Profile name check failed for '$name': invalid characters. Use a-z, A-Z, 0-9, _, -." >&2
    return 1
  fi

  local pdir="$AGY_PROFILES_DIR/$name"
  if [ ! -d "$pdir" ]; then
    echo "Profile lookup failed at $pdir: directory missing. Run agy-profile-add $name." >&2
    return 1
  fi

  local agy_bin=""
  agy_bin="$(_agy_find_bin || true)"
  if [ -z "$agy_bin" ]; then
    echo "Binary lookup failed for '${AGY_BIN:-agy}': executable missing. Run agy-profile-setup-deps." >&2
    return 1
  fi

  _agy_link_shared "$pdir"
  _agy_start_bus "$name" || return 1

  local rdir="$AGY_RUNTIME_DIR/$name"
  local sock="$rdir/bus.sock"
  local rc=0

  printf '\033]0;agy:%s\007' "$name"
  if [ "$(uname -s)" = "Linux" ]; then
    HOME="$pdir" \
    XDG_CONFIG_HOME="$pdir/.config" \
    XDG_DATA_HOME="$pdir/.local/share" \
    XDG_CACHE_HOME="$pdir/.cache" \
    XDG_RUNTIME_DIR="$rdir" \
    CARGO_HOME="${CARGO_HOME:-$AGY_PRIMARY_HOME/.cargo}" \
    RUSTUP_HOME="${RUSTUP_HOME:-$AGY_PRIMARY_HOME/.rustup}" \
    PYTHONUSERBASE="${PYTHONUSERBASE:-$AGY_PRIMARY_HOME/.local}" \
    BUN_INSTALL="${BUN_INSTALL:-$AGY_PRIMARY_HOME/.bun}" \
    GOPATH="${GOPATH:-$AGY_PRIMARY_HOME/go}" \
    PATH="$AGY_PRIMARY_HOME/.local/bin:$AGY_PRIMARY_HOME/.cargo/bin:$AGY_PRIMARY_HOME/.bun/bin:$PATH" \
    DBUS_SESSION_BUS_ADDRESS="unix:path=$sock" \
      "$agy_bin" "$@" || rc=$?
  else
    HOME="$pdir" \
    XDG_CONFIG_HOME="$pdir/.config" \
    XDG_DATA_HOME="$pdir/.local/share" \
    XDG_CACHE_HOME="$pdir/.cache" \
    CARGO_HOME="${CARGO_HOME:-$AGY_PRIMARY_HOME/.cargo}" \
    RUSTUP_HOME="${RUSTUP_HOME:-$AGY_PRIMARY_HOME/.rustup}" \
    PYTHONUSERBASE="${PYTHONUSERBASE:-$AGY_PRIMARY_HOME/.local}" \
    BUN_INSTALL="${BUN_INSTALL:-$AGY_PRIMARY_HOME/.bun}" \
    GOPATH="${GOPATH:-$AGY_PRIMARY_HOME/go}" \
    PATH="$AGY_PRIMARY_HOME/.local/bin:$AGY_PRIMARY_HOME/.cargo/bin:$AGY_PRIMARY_HOME/.bun/bin:$PATH" \
      "$agy_bin" "$@" || rc=$?
  fi
  printf '\033]0;%s\007' "${SHELL##*/}"
  return "$rc"
}

agy-profile-sync() {
  local target="${1:---all}" d dir
  if [ "$target" = "--all" ]; then
    while IFS= read -r d; do
      [ -n "$d" ] || continue
      _agy_link_shared "$d"
      echo "Synced -> $d ($(_agy_resolve_share_mode "$d"))"
    done <<EOF
$(_agy_list_subdirs "$AGY_PROFILES_DIR")
EOF
  else
    dir="$AGY_PROFILES_DIR/$target"
    if [ ! -d "$dir" ]; then
      echo "Profile lookup failed at $dir: directory missing. Run agy-profile-add $target." >&2
      return 1
    fi
    _agy_link_shared "$dir"
    echo "Synced -> $dir ($(_agy_resolve_share_mode "$dir"))"
  fi
}

agy-profile-share-sessions() {
  local target="${1:---all}" d dir
  if [ "$target" = "--all" ]; then
    while IFS= read -r d; do
      [ -n "$d" ] || continue
      _agy_link_sessions "$d"
      echo "Shared history -> $(basename "$d")"
    done <<EOF
$(_agy_list_subdirs "$AGY_PROFILES_DIR")
EOF
  else
    dir="$AGY_PROFILES_DIR/$target"
    if [ ! -d "$dir" ]; then
      echo "Profile lookup failed at $dir: directory missing. Run agy-profile-add $target." >&2
      return 1
    fi
    _agy_link_sessions "$dir"
    echo "Shared history -> $target"
  fi
}

agy-profile-detach() {
  local name="${1:-}"
  shift || true
  local empty=0
  if [ "${1:-}" = "--empty" ]; then empty=1; shift; fi
  local pdir="$AGY_PROFILES_DIR/$name"
  if [ -z "$name" ] || [ ! -d "$pdir" ]; then
    echo "Profile lookup failed at $pdir: directory missing. Run agy-profile-add ${name:-<name>}." >&2
    return 1
  fi
  if [ $# -eq 0 ]; then
    echo "Usage: agy-profile-detach <name> [--empty] <settings.json|.gemini/item|item>..." >&2
    return 1
  fi
  local item rel t src
  for item in "$@"; do
    rel="$(_agy_item_relpath "$item")"
    t="$pdir/$rel"
    src="$AGY_PRIMARY_HOME/$rel"
    if [ -e "$t" ] && [ ! -L "$t" ]; then
      echo "Already bespoke: $rel"
      continue
    fi
    rm -rf "$t"
    mkdir -p "$(dirname "$t")"
    if [ "$empty" -eq 1 ]; then
      if [ -d "$src" ] || [ "$item" = "conversations" ] || [ "$item" = "brain" ]; then
        mkdir -p "$t"
      else
        printf '{}\n' > "$t"
      fi
      echo "Detached (empty): $rel"
    elif [ -e "$src" ]; then
      cp -RL "$src" "$t" && echo "Detached (copied): $rel"
    else
      echo "Source lookup failed at $src: path missing in primary. Check item name." >&2
    fi
  done
}

agy-profile-attach() {
  local name="${1:-}"
  shift || true
  local pdir="$AGY_PROFILES_DIR/$name"
  if [ -z "$name" ] || [ ! -d "$pdir" ]; then
    echo "Profile lookup failed at $pdir: directory missing. Run agy-profile-add ${name:-<name>}." >&2
    return 1
  fi
  if [ $# -eq 0 ]; then
    echo "Usage: agy-profile-attach <name> <settings.json|.gemini/item|item>..." >&2
    return 1
  fi
  local item rel t src
  for item in "$@"; do
    rel="$(_agy_item_relpath "$item")"
    t="$pdir/$rel"
    src="$AGY_PRIMARY_HOME/$rel"
    if [ -L "$t" ]; then
      echo "Already shared: $rel"
      continue
    fi
    if [ ! -e "$src" ]; then
      echo "Source lookup failed at $src: path missing in primary. Check item name." >&2
      continue
    fi
    [ -e "$t" ] && mv "$t" "$t.bespoke.bak"
    mkdir -p "$(dirname "$t")"
    ln -s "$src" "$t"
    echo "Re-shared: $rel"
  done
}

agy-profile-ls() {
  local def_mode="unset (prompts on first add)"
  if [ -f "$AGY_PROFILES_DIR/.share-mode" ]; then
    IFS= read -r def_mode < "$AGY_PROFILES_DIR/.share-mode" || true
  fi
  printf '%-22s | %-10s | %s\n' "primary (~/.gemini)" "primary" "desktop D-Bus (default: $def_mode)"
  [ -d "$AGY_PROFILES_DIR" ] || return 0
  local d name pidfile sock bus_state auth_state mode
  while IFS= read -r d; do
    [ -n "$d" ] || continue
    name="$(basename "$d")"
    mode="$(_agy_resolve_share_mode "$d")"
    pidfile="$AGY_RUNTIME_DIR/$name/dbus.pid"
    sock="$AGY_RUNTIME_DIR/$name/bus.sock"
    bus_state="dbus:stopped"
    if [ -S "$sock" ] && [ -f "$pidfile" ] && kill -0 "$(cat "$pidfile" 2>/dev/null || echo 0)" 2>/dev/null; then
      bus_state="dbus:PID $(cat "$pidfile")"
    fi
    if [ -f "$d/.gemini/antigravity-cli/antigravity-oauth-token" ]; then
      auth_state="oauth:logged-in"
    else
      auth_state="oauth:not-logged-in"
    fi
    printf 'profile %-14s | %-10s | %-16s | %s\n' "$name" "$mode" "$bus_state" "$auth_state"
  done <<EOF
$(_agy_list_subdirs "$AGY_PROFILES_DIR")
EOF
}

agy-profile-stop() {
  local target="${1:-}" pidfile rdir
  if [ "$target" = "--all" ]; then
    while IFS= read -r rdir; do
      [ -n "$rdir" ] || continue
      pidfile="$rdir/dbus.pid"
      if [ -f "$pidfile" ]; then
        kill "$(cat "$pidfile")" 2>/dev/null || true
      fi
      rm -rf "$rdir"
    done <<EOF
$(_agy_list_subdirs "$AGY_RUNTIME_DIR")
EOF
    echo "Stopped all agy profile D-Bus sessions."
  elif [ -n "$target" ]; then
    rdir="$AGY_RUNTIME_DIR/$target"
    pidfile="$rdir/dbus.pid"
    if [ -f "$pidfile" ]; then
      kill "$(cat "$pidfile")" 2>/dev/null || true
    fi
    rm -rf "$rdir"
    echo "Stopped D-Bus session for profile '$target'."
  else
    echo "Usage: agy-profile-stop <name|--all>" >&2
    return 1
  fi
}

agy-profile-doctor() {
  local missing=0 agy_bin=""
  echo "Primary HOME : $AGY_PRIMARY_HOME"
  echo "Profiles DIR : $AGY_PROFILES_DIR"
  echo "Runtime DIR  : $AGY_RUNTIME_DIR"
  echo "---"
  agy_bin="$(_agy_find_bin || true)"
  if [ -n "$agy_bin" ]; then
    echo "[OK] agy ($agy_bin)"
  else
    echo "[MISSING] agy"
    missing=1
  fi
  if [ "$(uname -s)" = "Linux" ]; then
    for bin in dbus-daemon dbus-send gnome-keyring-daemon secret-tool; do
      if command -v "$bin" >/dev/null 2>&1; then
        if [ "$bin" = "gnome-keyring-daemon" ]; then
          echo "[OK] $bin ($($bin --version | head -n1))"
        else
          echo "[OK] $bin"
        fi
      else
        echo "[MISSING] $bin"
        missing=1
      fi
    done
  fi
  if [ "$missing" -eq 1 ]; then
    echo "Run 'agy-profile-setup-deps' to install missing binaries."
  fi
  echo "---"
  agy-profile-ls
}

unalias agp 2>/dev/null || true
agp() {
  agy-profile "$@"
}
