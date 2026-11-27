#!/usr/bin/env bash
# Check and install Linux keyring packages and Antigravity CLI (agy).
set -euo pipefail

AGY_INSTALL_URL="${AGY_INSTALL_URL:-https://antigravity.google/cli/install.sh}"

CHECK_ONLY=0
SKIP_AGY=0
SKIP_KEYRING=0
UPGRADE_AGY=0

print_help() {
  cat <<'EOF'
Usage: setup-deps.sh [flags]

Flags:
  --check        Check dependencies without installing
  --skip-agy     Skip Antigravity CLI install
  --skip-keyring Skip Linux dbus and gnome-keyring install
  --upgrade-agy  Reinstall Antigravity CLI even when present
  -h, --help     Print this help message
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --check)        CHECK_ONLY=1; shift ;;
    --skip-agy)     SKIP_AGY=1; shift ;;
    --skip-keyring) SKIP_KEYRING=1; shift ;;
    --upgrade-agy)  UPGRADE_AGY=1; shift ;;
    -h|--help)      print_help; exit 0 ;;
    *)
      echo "Flag parse failed for '$1': unknown flag. Run setup-deps.sh --help." >&2
      exit 1
      ;;
  esac
done

run_root() {
  if [ "$(id -u)" -eq 0 ]; then
    "$@"
  elif command -v sudo >/dev/null 2>&1; then
    sudo "$@"
  else
    echo "Privilege check failed for '$*': root or sudo missing. Re-run setup-deps.sh as root." >&2
    exit 1
  fi
}

install_linux_packages() {
  if command -v apt-get >/dev/null 2>&1; then
    run_root env DEBIAN_FRONTEND=noninteractive apt-get update
    run_root env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      curl ca-certificates git dbus gnome-keyring libsecret-tools
  elif command -v dnf >/dev/null 2>&1; then
    run_root dnf install -y curl ca-certificates git dbus-daemon dbus-tools gnome-keyring libsecret
  elif command -v pacman >/dev/null 2>&1; then
    run_root pacman -Sy --needed --noconfirm curl ca-certificates git dbus gnome-keyring libsecret
  elif command -v zypper >/dev/null 2>&1; then
    run_root zypper --non-interactive install curl ca-certificates git dbus-1 gnome-keyring libsecret-tools
  elif command -v apk >/dev/null 2>&1; then
    run_root apk add --no-cache curl ca-certificates git dbus gnome-keyring libsecret-tools
  else
    echo "Package manager lookup failed on Linux: no supported manager found. Install curl, dbus, gnome-keyring, and libsecret manually." >&2
    exit 1
  fi
}

find_agy() {
  if [ -n "${AGY_BIN:-}" ] && [ -f "$AGY_BIN" ] && [ -x "$AGY_BIN" ]; then
    printf '%s\n' "$AGY_BIN"
    return 0
  fi
  if [ -f "$HOME/.local/bin/agy" ] && [ -x "$HOME/.local/bin/agy" ]; then
    printf '%s\n' "$HOME/.local/bin/agy"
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

missing=0
os_name="$(uname -s)"

if [ "$os_name" = "Linux" ] && [ "$SKIP_KEYRING" -eq 0 ]; then
  need_pkg=0
  for bin in curl dbus-daemon dbus-send gnome-keyring-daemon secret-tool; do
    if command -v "$bin" >/dev/null 2>&1; then
      echo "[OK] $bin ($(command -v "$bin"))"
    else
      echo "[MISSING] $bin"
      need_pkg=1
    fi
  done

  if [ "$need_pkg" -eq 1 ]; then
    if [ "$CHECK_ONLY" -eq 1 ]; then
      missing=1
    else
      echo "Installing Linux keyring and curl packages..."
      install_linux_packages
      for bin in curl dbus-daemon dbus-send gnome-keyring-daemon secret-tool; do
        if ! command -v "$bin" >/dev/null 2>&1; then
          echo "Binary check failed for '$bin': missing after package install. Check OS repositories." >&2
          exit 1
        fi
      done
    fi
  fi
fi

if [ "$SKIP_AGY" -eq 0 ]; then
  agy_path="$(find_agy || true)"
  if [ -n "$agy_path" ] && [ "$UPGRADE_AGY" -eq 0 ]; then
    echo "[OK] agy ($agy_path)"
  elif [ "$CHECK_ONLY" -eq 1 ]; then
    echo "[MISSING] agy"
    missing=1
  else
    if ! command -v curl >/dev/null 2>&1; then
      if [ "$os_name" = "Linux" ]; then
        install_linux_packages
      else
        echo "Binary lookup failed for 'curl': executable missing. Install curl and re-run setup-deps.sh." >&2
        exit 1
      fi
    fi
    echo "Installing Antigravity CLI from $AGY_INSTALL_URL..."
    curl -fsSL "$AGY_INSTALL_URL" | bash
    agy_path="$(find_agy || true)"
    if [ -z "$agy_path" ]; then
      echo "Antigravity CLI check failed at ~/.local/bin/agy: binary missing after install. Check installer output and PATH." >&2
      exit 1
    fi
    echo "[OK] agy ($agy_path)"
  fi
fi

if [ "$missing" -ne 0 ]; then
  echo "Dependency check failed: one or more binaries missing. Run setup-deps.sh without --check." >&2
  exit 1
fi
