#!/usr/bin/env bash
# Install dependencies, agy, and shell source hook for agy-profiles.
set -euo pipefail

REPO_URL="${AGY_PROFILES_REPO_URL:-https://github.com/EnRaiha/agy-profiles.git}"
CLONE_DIR="${AGY_PROFILES_SRC_DIR:-$HOME/.agy-profiles-src}"
SKIP_DEPS=0
SHELL_CHOICE=""

print_help() {
  cat <<'EOF'
Usage: install.sh [flags]

Flags:
  --bash       Write source hook to ~/.bashrc
  --zsh        Write source hook to ~/.zshrc
  --skip-deps  Skip dependency and agy install step
  -h, --help   Print this help message
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --zsh)       SHELL_CHOICE="zsh"; shift ;;
    --bash)      SHELL_CHOICE="bash"; shift ;;
    --skip-deps) SKIP_DEPS=1; shift ;;
    -h|--help)   print_help; exit 0 ;;
    *)
      echo "Flag parse failed for '$1': unknown flag. Run install.sh --help." >&2
      exit 1
      ;;
  esac
done

SCRIPT_DIR=""
if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
  SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fi

if [ -n "$SCRIPT_DIR" ] && [ -f "$SCRIPT_DIR/agy-profiles.sh" ]; then
  ROOT_DIR="$SCRIPT_DIR"
else
  if ! command -v git >/dev/null 2>&1; then
    echo "Binary lookup failed for 'git': executable missing. Install git and re-run install.sh." >&2
    exit 1
  fi
  if [ -d "$CLONE_DIR/.git" ]; then
    git -C "$CLONE_DIR" pull --ff-only
  else
    git clone "$REPO_URL" "$CLONE_DIR"
  fi
  ROOT_DIR="$CLONE_DIR"
fi

SRC="$ROOT_DIR/agy-profiles.sh"
if [ ! -f "$SRC" ]; then
  echo "Source lookup failed at $SRC: file missing. Check clone directory." >&2
  exit 1
fi

if [ "$SKIP_DEPS" -eq 0 ]; then
  "$ROOT_DIR/setup-deps.sh"
fi

if [ -z "$SHELL_CHOICE" ]; then
  case "${SHELL:-}" in
    */zsh) SHELL_CHOICE="zsh" ;;
    *)     SHELL_CHOICE="bash" ;;
  esac
fi

if [ "$SHELL_CHOICE" = "zsh" ]; then
  RC="${ZDOTDIR:-$HOME}/.zshrc"
else
  RC="$HOME/.bashrc"
fi

if grep -qF "$SRC" "$RC" 2>/dev/null; then
  echo "Already configured in $RC"
else
  {
    echo ""
    echo "# agy-profiles: one Antigravity CLI account per terminal"
    echo "source \"$SRC\""
  } >> "$RC"
  echo "Added source line to $RC"
fi

echo "Run 'exec $SHELL_CHOICE', then run: agy-profile-add <name>"
