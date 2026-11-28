#!/usr/bin/env bash
# Link the Emacs config into one or more target directories.
#
# On Windows Emacs picks its config directory from the environment that starts
# it, so install.ps1 passes both %APPDATA%\.emacs.d and ~\.emacs.d; on
# Linux/macOS install.sh passes ~/.emacs.d only.
#
# Runnable on its own:
#   ./scripts/sh/emacs.sh --source ./emacs --target "$HOME/.emacs.d" --dry-run
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPT_DIR/common.sh"

DRY_RUN=0
SOURCE=""
TARGETS=()

while [ $# -gt 0 ]; do
  case "$1" in
    --source) SOURCE="${2:?--source needs a directory}"; shift ;;
    --target) TARGETS+=("${2:?--target needs a directory}"); shift ;;
    -n|--dry-run) DRY_RUN=1 ;;
    -h|--help) printf 'usage: %s --source DIR --target DIR [--target DIR ...] [--dry-run]\n' "$0"; exit 0 ;;
    *) printf 'emacs.sh: unknown option: %s\n' "$1" >&2; exit 2 ;;
  esac
  shift
done

[ -n "$SOURCE" ] || { printf 'emacs.sh: --source is required\n' >&2; exit 2; }
[ "${#TARGETS[@]}" -gt 0 ] || { printf 'emacs.sh: at least one --target is required\n' >&2; exit 2; }

for target in ${TARGETS[@]+"${TARGETS[@]}"}; do
  link_config "$SOURCE" "$target" "emacs"
done
