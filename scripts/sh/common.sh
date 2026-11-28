# Shared helpers for the dotfiles installer (Linux / macOS / WSL).
#
# Source this file from install.sh and from scripts/sh/*.sh:
#   SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
#   . "$SCRIPT_DIR/common.sh"
#
# Conventions:
#   * helpers read $DRY_RUN (0 or 1), so each caller sets it before use;
#   * output helpers use the ANSI colors chosen here for the current tty.

if [ -t 1 ]; then
  C_CYAN=$'\033[36m'; C_GREEN=$'\033[32m'; C_YELLOW=$'\033[33m'; C_RESET=$'\033[0m'
else
  C_CYAN=""; C_GREEN=""; C_YELLOW=""; C_RESET=""
fi

DRY_RUN="${DRY_RUN:-0}"

step() { printf '%s==> %s%s\n' "$C_CYAN" "$*" "$C_RESET"; }
info() { printf '    %s\n' "$*"; }
ok()   { printf '%s  ok  %s%s\n' "$C_GREEN" "$*" "$C_RESET"; }
warn() { printf '%s  !   %s%s\n' "$C_YELLOW" "$*" "$C_RESET"; }

have() { command -v "$1" >/dev/null 2>&1; }

# Resolve a path to its physical location; falls back to the input.
resolve() {
  local p="$1"
  if [ -r "$p" ] || [ -d "$p" ]; then
    if command -v realpath >/dev/null 2>&1; then
      realpath -- "$p" 2>/dev/null && return 0
    fi
    ( cd -- "$p" 2>/dev/null && pwd -P ) && return 0
  fi
  printf '%s\n' "$p"
}

# Link one directory into place. Existing real directories are backed up;
# existing links are dropped without a backup because they hold no content.
link_config() {
  local source="$1" target="$2" label="$3"

  if [ -L "$target" ] && [ "$(resolve "$target")" = "$(resolve "$source")" ]; then
    ok "$label already links to $source"
    return 0
  fi

  if [ -L "$target" ]; then
    if [ "$DRY_RUN" = 1 ]; then
      info "would remove stale link $target"
    else
      rm -f -- "$target"
      ok "stale link removed: $target"
    fi
  elif [ -e "$target" ]; then
    local backup="$target.bak-$(date +%Y%m%d-%H%M%S)"
    while [ -e "$backup" ] || [ -L "$backup" ]; do
      backup="$backup-$$"
    done
    if [ "$DRY_RUN" = 1 ]; then
      info "would move existing $label $target -> $backup"
    else
      mv -- "$target" "$backup"
      ok "existing $label backed up to $backup"
    fi
  fi

  local parent
  parent="$(dirname -- "$target")"
  if [ ! -d "$parent" ]; then
    if [ "$DRY_RUN" = 1 ]; then
      info "would create $parent"
    else
      mkdir -p -- "$parent"
      ok "created $parent"
    fi
  fi

  if [ "$DRY_RUN" = 1 ]; then
    info "would create symlink $target -> $source"
  else
    ln -s -- "$source" "$target"
    ok "symlink created: $target -> $source"
  fi
}
