#!/usr/bin/env bash
# Link the Neovim config and restore plugins from lazy-lock.json.
#
# Called by install.sh; runnable on its own:
#   ./scripts/sh/nvim.sh --source ./nvim --target "${XDG_CONFIG_HOME:-$HOME/.config}/nvim" --repo . --dry-run
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPT_DIR/common.sh"

DRY_RUN=0
NO_PLUGINS=0
SOURCE=""
TARGET=""
REPO=""

while [ $# -gt 0 ]; do
  case "$1" in
    --source) SOURCE="${2:?--source needs a directory}"; shift ;;
    --target) TARGET="${2:?--target needs a directory}"; shift ;;
    --repo)   REPO="${2:?--repo needs a directory}"; shift ;;
    -n|--dry-run) DRY_RUN=1 ;;
    --no-plugins) NO_PLUGINS=1 ;;
    -h|--help) printf 'usage: %s --source DIR --target DIR --repo DIR [--dry-run] [--no-plugins]\n' "$0"; exit 0 ;;
    *) printf 'nvim.sh: unknown option: %s\n' "$1" >&2; exit 2 ;;
  esac
  shift
done

[ -n "$SOURCE" ] || { printf 'nvim.sh: --source is required\n' >&2; exit 2; }
[ -n "$TARGET" ] || { printf 'nvim.sh: --target is required\n' >&2; exit 2; }
[ -n "$REPO" ]   || { printf 'nvim.sh: --repo is required\n' >&2; exit 2; }

link_config "$SOURCE" "$TARGET" "nvim"

if [ "$NO_PLUGINS" = 1 ]; then
  info "skipping plugin installation (--no-plugins)"
  exit 0
fi
if ! have nvim; then
  warn "nvim is not on PATH — skipping plugin installation"
  exit 0
fi
if [ "$DRY_RUN" = 1 ]; then
  info 'would run: nvim --headless "+Lazy! restore" +qa'
  exit 0
fi

step "installing plugins from lazy-lock.json"
if ! nvim --headless '+Lazy! restore' +qa; then
  warn "Lazy restore failed — trying Lazy sync instead"
  if ! nvim --headless '+Lazy! sync' +qa; then
    warn "plugin installation failed; open nvim and run :Lazy"
  fi
else
  ok "plugins restored"
fi

# lazy.nvim 会就地重写 lazy-lock.json；restore 成功也可能留下工作树漂移。
if [ -d "$REPO/.git" ] && ! git -C "$REPO" diff --quiet -- nvim/lazy-lock.json; then
  warn "lazy-lock.json 与本机实际插件版本仍不一致（restore 没能完全对齐）"
  info "以仓库为准：git -C \"$REPO\" checkout -- nvim/lazy-lock.json"
  info "要固定本机版本：commit 后 push；否则下次 --update 会丢弃这里的漂移"
fi
