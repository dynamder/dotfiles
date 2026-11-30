#!/usr/bin/env bash
# Link the leaf markdown viewer configuration.
#
# Called by install.sh; runnable on its own:
#   ./scripts/sh/leaf.sh --source ./leaf --target "${XDG_CONFIG_HOME:-$HOME/.config}/leaf" --dry-run
#
# leaf resolves its own config directory (XDG on Linux, APPDATA on Windows), so
# the whole directory is linked at once: config.toml plus themes/*.toml.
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
    *) printf 'leaf.sh: unknown option: %s\n' "$1" >&2; exit 2 ;;
  esac
  shift
done

[ -n "$SOURCE" ] || { printf 'leaf.sh: --source is required\n' >&2; exit 2; }
[ -n "$TARGET" ] || { printf 'leaf.sh: --target is required\n' >&2; exit 2; }
[ -f "$SOURCE/config.toml" ] || {
  printf 'leaf.sh: cannot find %s/config.toml - run this from the dotfiles repository\n' "$SOURCE" >&2
  exit 2
}

link_config "$SOURCE" "$TARGET" "leaf"

if ! have leaf; then
  warn "leaf is not on PATH — the config is linked but stays unread until leaf is installed"
  info "cargo install leaf (see https://leaf.rivolink.mg/docs/installation/)"
fi
