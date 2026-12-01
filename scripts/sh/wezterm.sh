#!/usr/bin/env bash
# Link the WezTerm configuration.
#
# Called by install.sh; runnable on its own:
#   ./scripts/sh/wezterm.sh --source ./wezterm --target "${XDG_CONFIG_HOME:-$HOME/.config}/wezterm" --dry-run
#
# WezTerm resolves its own config directory (XDG on Linux/macOS,
# %USERPROFILE%\.config on Windows), so the whole directory is linked at once:
# wezterm.lua plus theme.lua.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPT_DIR/common.sh"

SOURCE=""
TARGET=""

while [ $# -gt 0 ]; do
  case "$1" in
    --source) SOURCE="${2:?--source needs a directory}"; shift ;;
    --target) TARGET="${2:?--target needs a directory}"; shift ;;
    -n|--dry-run) DRY_RUN=1 ;;
    -h|--help) printf 'usage: %s --source DIR --target DIR [--dry-run]\n' "$0"; exit 0 ;;
    *) printf 'wezterm.sh: unknown option: %s\n' "$1" >&2; exit 2 ;;
  esac
  shift
done

[ -n "$SOURCE" ] || { printf 'wezterm.sh: --source is required\n' >&2; exit 2; }
[ -n "$TARGET" ] || { printf 'wezterm.sh: --target is required\n' >&2; exit 2; }
[ -f "$SOURCE/wezterm.lua" ] || {
  printf 'wezterm.sh: cannot find %s/wezterm.lua - run this from the dotfiles repository\n' "$SOURCE" >&2
  exit 2
}

link_config "$SOURCE" "$TARGET" "wezterm"

if ! have wezterm; then
  warn "wezterm is not on PATH — the config is linked but stays unread until wezterm is installed"
  info "https://wezterm.org/installation.html (nightly recommended; see wezterm/README.md)"
fi
