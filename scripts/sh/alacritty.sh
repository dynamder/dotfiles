#!/usr/bin/env bash
# Link the Alacritty configuration.
#
# Called by install.sh; runnable on its own:
#   ./scripts/sh/alacritty.sh --source ./alacritty --target "${XDG_CONFIG_HOME:-$HOME/.config}/alacritty" --dry-run
#
# Alacritty resolves its own config directory (${XDG_CONFIG_HOME:-~/.config}/
# alacritty on Linux/macOS, %APPDATA%\alacritty on Windows), so the whole
# directory is linked at once: alacritty.toml plus themes/, which keeps the
# relative `import = ["themes/rose-pine.toml"]` working.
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
    *) printf 'alacritty.sh: unknown option: %s\n' "$1" >&2; exit 2 ;;
  esac
  shift
done

[ -n "$SOURCE" ] || { printf 'alacritty.sh: --source is required\n' >&2; exit 2; }
[ -n "$TARGET" ] || { printf 'alacritty.sh: --target is required\n' >&2; exit 2; }
[ -f "$SOURCE/alacritty.toml" ] || {
  printf 'alacritty.sh: cannot find %s/alacritty.toml - run this from the dotfiles repository\n' "$SOURCE" >&2
  exit 2
}

link_config "$SOURCE" "$TARGET" "alacritty"

if ! have alacritty; then
  warn "alacritty is not on PATH - the config is linked but stays unread until alacritty is installed"
fi
