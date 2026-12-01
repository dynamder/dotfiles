#!/usr/bin/env bash
# Link the zellij configuration.
#
# Called by install.sh; runnable on its own:
#   ./scripts/sh/zellij.sh --source ./zellij --target "${XDG_CONFIG_HOME:-$HOME/.config}/zellij" --dry-run
#
# zellij resolves its own config directory (XDG on Linux/macOS, APPDATA on
# Windows), so the whole directory is linked at once: config.kdl plus themes/
# and layouts/.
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
    *) printf 'zellij.sh: unknown option: %s\n' "$1" >&2; exit 2 ;;
  esac
  shift
done

[ -n "$SOURCE" ] || { printf 'zellij.sh: --source is required\n' >&2; exit 2; }
[ -n "$TARGET" ] || { printf 'zellij.sh: --target is required\n' >&2; exit 2; }
[ -f "$SOURCE/config.kdl" ] || {
  printf 'zellij.sh: cannot find %s/config.kdl - run this from the dotfiles repository\n' "$SOURCE" >&2
  exit 2
}

link_config "$SOURCE" "$TARGET" "zellij"

if ! have zellij; then
  warn "zellij is not on PATH — the config is linked but stays unread until zellij is installed"
  info "cargo install --locked zellij (see https://zellij.dev/documentation/installation)"
fi
