#!/usr/bin/env bash
# Bootstrap this dotfiles repository: Neovim, Emacs, DeepSeek Harness, leaf, zellij, Alacritty and WezTerm.
#
# Target platform: Linux / macOS / WSL. Windows users should run install.ps1.
#
# Thin orchestrator. Each step is its own script under scripts/sh/ and can be
# run on its own (all accept --dry-run):
#
#   deps.sh   install the external programs the config calls
#   nvim.sh   link nvim/ and restore plugins from lazy-lock.json
#   emacs.sh  link emacs/ into one or more config directories
#   dsh.sh    link dsh/ configuration into the DeepSeek Harness home
#   leaf.sh   link leaf/ (config.toml + themes/) into the leaf config dir
#   zellij.sh link zellij/ (config.kdl + themes/ + layouts/) into zellij's config dir
#   alacritty.sh link alacritty/ (alacritty.toml + themes/) into Alacritty's config dir
#   wezterm.sh link wezterm/ into WezTerm's config dir
#
# The config directories are resolved from the environment, never hard-coded:
#   nvim  -> ${XDG_CONFIG_HOME:-$HOME/.config}/nvim
#   emacs -> ${XDG_CONFIG_HOME:-$HOME/.config}/doom   (Doom's $DOOMDIR)
#   dsh   -> $DSH_HOME, else ~/.dsh
#   leaf  -> ${XDG_CONFIG_HOME:-$HOME/.config}/leaf
#   zellij -> ${XDG_CONFIG_HOME:-$HOME/.config}/zellij
#   alacritty -> ${XDG_CONFIG_HOME:-$HOME/.config}/alacritty
#   wezterm -> ${XDG_CONFIG_HOME:-$HOME/.config}/wezterm
#
# Usage: ./install.sh [options]
set -euo pipefail

DRY_RUN=0
NO_PLUGINS=0
NO_DEPS=0
UPDATE=0
TARGET_OVERRIDE=""
EMACS_TARGET_OVERRIDE=""
LEAF_TARGET_OVERRIDE=""
ZELLIJ_TARGET_OVERRIDE=""
ALACRITTY_TARGET_OVERRIDE=""
WEZTERM_TARGET_OVERRIDE=""
DSH_HOME_OVERRIDE=""
NO_LEAF=0
NO_ZELLIJ=0
NO_ALACRITTY=0
NO_WEZTERM=0
NO_DSH=0
DSH_NO_INSTALL=0

usage() {
  cat <<'EOF'
Bootstrap this dotfiles repository as the Neovim, Emacs, dsh, leaf, zellij, Alacritty and WezTerm configuration.

Usage: ./install.sh [options]

Options:
  -n, --dry-run      Show what would happen, change nothing
      --no-plugins   Skip the headless "Lazy restore" plugin installation
      --no-deps      Skip installing the external programs the config calls
  -u, --update       Run "git pull --ff-only" before linking
  -t, --target DIR   Override the Neovim config directory (for testing)
  -E, --emacs-target DIR
                     Override the Emacs config directory (default: <config>/doom)
      --leaf-target DIR
                     Override the leaf config directory (default: <config>/leaf)
      --no-leaf      Skip the leaf step entirely
      --zellij-target DIR
                     Override the zellij config directory (default: <config>/zellij)
      --no-zellij    Skip the zellij step entirely
      --alacritty-target DIR
                     Override the Alacritty config directory (default: <config>/alacritty)
      --no-alacritty Skip the Alacritty step entirely
      --wezterm-target DIR
                     Override the WezTerm config directory (default: <config>/wezterm)
      --no-wezterm   Skip the WezTerm step entirely
      --dsh-home DIR Override the DeepSeek Harness home (default: $DSH_HOME or ~/.dsh)
      --no-dsh       Skip the dsh step entirely
      --dsh-no-install
                     Link the dsh config but skip "dsh plugin ... install"
  -h, --help         Show this help

Environment:
  XDG_CONFIG_HOME    Config base directory (default: ~/.config)
  DSH_HOME           DeepSeek Harness home (default: ~/.dsh)

Links from this repository:
  nvim  -> ${XDG_CONFIG_HOME:-$HOME/.config}/nvim
  emacs -> ${XDG_CONFIG_HOME:-$HOME/.config}/doom
  leaf  -> ${XDG_CONFIG_HOME:-$HOME/.config}/leaf
  zellij -> ${XDG_CONFIG_HOME:-$HOME/.config}/zellij
  alacritty -> ${XDG_CONFIG_HOME:-$HOME/.config}/alacritty
  wezterm -> ${XDG_CONFIG_HOME:-$HOME/.config}/wezterm
  dsh   -> files, skills and profile directories under $DSH_HOME (Linux uses
           the web profile; credentials, sessions and caches are never linked)

Windows users: run install.ps1 instead.
EOF
}

ddie() { printf 'install.sh: %s\n' "$*" >&2; exit 1; }

while [ $# -gt 0 ]; do
  case "$1" in
    -n|--dry-run) DRY_RUN=1 ;;
    --no-plugins) NO_PLUGINS=1 ;;
    --no-deps)    NO_DEPS=1 ;;
    -u|--update)  UPDATE=1 ;;
    -t|--target)
      [ $# -ge 2 ] || ddie "--target needs a directory"
      TARGET_OVERRIDE="$2"
      shift
      ;;
    -E|--emacs-target)
      [ $# -ge 2 ] || ddie "--emacs-target needs a directory"
      EMACS_TARGET_OVERRIDE="$2"
      shift
      ;;
    --leaf-target)
      [ $# -ge 2 ] || ddie "--leaf-target needs a directory"
      LEAF_TARGET_OVERRIDE="$2"
      shift
      ;;
    --no-leaf)    NO_LEAF=1 ;;
    --zellij-target)
      [ $# -ge 2 ] || ddie "--zellij-target needs a directory"
      ZELLIJ_TARGET_OVERRIDE="$2"
      shift
      ;;
    --no-zellij)  NO_ZELLIJ=1 ;;
    --alacritty-target)
      [ $# -ge 2 ] || ddie "--alacritty-target needs a directory"
      ALACRITTY_TARGET_OVERRIDE="$2"
      shift
      ;;
    --no-alacritty) NO_ALACRITTY=1 ;;
    --wezterm-target)
      [ $# -ge 2 ] || ddie "--wezterm-target needs a directory"
      WEZTERM_TARGET_OVERRIDE="$2"
      shift
      ;;
    --no-wezterm) NO_WEZTERM=1 ;;
    --dsh-home)
      [ $# -ge 2 ] || ddie "--dsh-home needs a directory"
      DSH_HOME_OVERRIDE="$2"
      shift
      ;;
    --no-dsh)     NO_DSH=1 ;;
    --dsh-no-install) DSH_NO_INSTALL=1 ;;
    -h|--help) usage; exit 0 ;;
    --) shift; break ;;
    *) printf 'install.sh: unknown option: %s\n\n' "$1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done

# --- locate the repository and the step scripts ------------------------------

SELF="${BASH_SOURCE[0]:-$0}"
REPO_ROOT="$(cd -- "$(dirname -- "$SELF")" && pwd)" || ddie "cannot locate repository root"
STEPS_DIR="$REPO_ROOT/scripts/sh"
SOURCE_NVIM="$REPO_ROOT/nvim"
SOURCE_EMACS="$REPO_ROOT/emacs"
SOURCE_LEAF="$REPO_ROOT/leaf"
SOURCE_ZELLIJ="$REPO_ROOT/zellij"
SOURCE_ALACRITTY="$REPO_ROOT/alacritty"
SOURCE_WEZTERM="$REPO_ROOT/wezterm"

[ -f "$SOURCE_NVIM/init.lua" ] || ddie \
  "cannot find nvim/init.lua next to this script — run it from the dotfiles repository root"
[ -f "$SOURCE_EMACS/init.el" ] || ddie \
  "cannot find emacs/init.el next to this script — run it from the dotfiles repository root"
[ -f "$STEPS_DIR/common.sh" ] || ddie \
  "cannot find scripts/sh/ — is this a complete checkout of the dotfiles repository?"
if [ "$NO_LEAF" = 0 ] && [ ! -f "$SOURCE_LEAF/config.toml" ]; then
  ddie "cannot find leaf/config.toml — run the installer from the dotfiles repository root"
fi
if [ "$NO_ZELLIJ" = 0 ] && [ ! -f "$SOURCE_ZELLIJ/config.kdl" ]; then
  ddie "cannot find zellij/config.kdl — run the installer from the dotfiles repository root"
fi
if [ "$NO_ALACRITTY" = 0 ] && [ ! -f "$SOURCE_ALACRITTY/alacritty.toml" ]; then
  ddie "cannot find alacritty/alacritty.toml — run the installer from the dotfiles repository root"
fi
if [ "$NO_WEZTERM" = 0 ] && [ ! -f "$SOURCE_WEZTERM/wezterm.lua" ]; then
  ddie "cannot find wezterm/wezterm.lua — run the installer from the dotfiles repository root"
fi
if [ "$NO_DSH" = 0 ] && [ ! -f "$REPO_ROOT/dsh/cordis.patch.yml" ]; then
  ddie "cannot find dsh/cordis.patch.yml — run the installer from the dotfiles repository root"
fi

. "$STEPS_DIR/common.sh"

# --- resolve the target directories from the environment ---------------------

if [ -n "$TARGET_OVERRIDE" ]; then
  TARGET="$TARGET_OVERRIDE"
else
  TARGET="${XDG_CONFIG_HOME:-$HOME/.config}/nvim"
fi

if [ -n "$EMACS_TARGET_OVERRIDE" ]; then
  EMACS_TARGET="$EMACS_TARGET_OVERRIDE"
else
  EMACS_TARGET="${XDG_CONFIG_HOME:-$HOME/.config}/doom"
fi

[ -n "$TARGET" ] || ddie "resolved an empty target directory; pass --target DIR"
TARGET="${TARGET%/}"
case "$TARGET" in
  ""|/|"$HOME"|"${HOME:-/nonexistent}")
    ddie "refusing to use '/${TARGET#/}' as the config directory" ;;
esac

[ -n "$EMACS_TARGET" ] || ddie "resolved an empty emacs target; pass --emacs-target DIR"
EMACS_TARGET="${EMACS_TARGET%/}"
case "$EMACS_TARGET" in
  ""|/|"$HOME"|"${HOME:-/nonexistent}")
    ddie "refusing to use '/${EMACS_TARGET#/}' as the emacs config directory" ;;
esac

if [ -n "$LEAF_TARGET_OVERRIDE" ]; then
  LEAF_TARGET="$LEAF_TARGET_OVERRIDE"
else
  LEAF_TARGET="${XDG_CONFIG_HOME:-$HOME/.config}/leaf"
fi
LEAF_TARGET="${LEAF_TARGET%/}"
case "$LEAF_TARGET" in
  ""|/|"$HOME"|"${HOME:-/nonexistent}")
    ddie "refusing to use '$LEAF_TARGET' as the leaf config directory" ;;
esac

if [ -n "$ZELLIJ_TARGET_OVERRIDE" ]; then
  ZELLIJ_TARGET="$ZELLIJ_TARGET_OVERRIDE"
else
  ZELLIJ_TARGET="${XDG_CONFIG_HOME:-$HOME/.config}/zellij"
fi
ZELLIJ_TARGET="${ZELLIJ_TARGET%/}"
case "$ZELLIJ_TARGET" in
  ""|/|"$HOME"|"${HOME:-/nonexistent}")
    ddie "refusing to use '$ZELLIJ_TARGET' as the zellij config directory" ;;
esac

if [ -n "$ALACRITTY_TARGET_OVERRIDE" ]; then
  ALACRITTY_TARGET="$ALACRITTY_TARGET_OVERRIDE"
else
  ALACRITTY_TARGET="${XDG_CONFIG_HOME:-$HOME/.config}/alacritty"
fi
ALACRITTY_TARGET="${ALACRITTY_TARGET%/}"
case "$ALACRITTY_TARGET" in
  ""|/|"$HOME"|"${HOME:-/nonexistent}")
    ddie "refusing to use '$ALACRITTY_TARGET' as the Alacritty config directory" ;;
esac

if [ -n "$WEZTERM_TARGET_OVERRIDE" ]; then
  WEZTERM_TARGET="$WEZTERM_TARGET_OVERRIDE"
else
  WEZTERM_TARGET="${XDG_CONFIG_HOME:-$HOME/.config}/wezterm"
fi
WEZTERM_TARGET="${WEZTERM_TARGET%/}"
case "$WEZTERM_TARGET" in
  ""|/|"$HOME"|"${HOME:-/nonexistent}")
    ddie "refusing to use '$WEZTERM_TARGET' as the WezTerm config directory" ;;
esac

if [ -n "$DSH_HOME_OVERRIDE" ]; then
  DSH_HOME_DIR="$DSH_HOME_OVERRIDE"
elif [ -n "${DSH_HOME:-}" ]; then
  DSH_HOME_DIR="$DSH_HOME"
else
  DSH_HOME_DIR="$HOME/.dsh"
fi
DSH_HOME_DIR="${DSH_HOME_DIR%/}"
case "$DSH_HOME_DIR" in
  ""|/|"$HOME"|"${HOME:-/nonexistent}")
    ddie "refusing to use '$DSH_HOME_DIR' as the dsh home" ;;
esac

# --- banner ------------------------------------------------------------------

step "dotfiles : $REPO_ROOT"
step "nvim dir : $TARGET"
step "emacs dir: $EMACS_TARGET"
if [ "$NO_LEAF" = 1 ]; then
  info "leaf dir : skipped (--no-leaf)"
else
  step "leaf dir : $LEAF_TARGET"
fi
if [ "$NO_ZELLIJ" = 1 ]; then
  info "zellij   : skipped (--no-zellij)"
else
  step "zellij   : $ZELLIJ_TARGET"
fi
if [ "$NO_ALACRITTY" = 1 ]; then
  info "alacritty: skipped (--no-alacritty)"
else
  step "alacritty: $ALACRITTY_TARGET"
fi
if [ "$NO_WEZTERM" = 1 ]; then
  info "wezterm  : skipped (--no-wezterm)"
else
  step "wezterm  : $WEZTERM_TARGET"
fi
if [ "$NO_DSH" = 1 ]; then
  info "dsh      : skipped (--no-dsh)"
else
  step "dsh home : $DSH_HOME_DIR"
fi
if [ "$DRY_RUN" = 1 ]; then
  warn "dry run: nothing will be changed"
fi

if [ -d "$TARGET" ] && [ ! -L "$TARGET" ] && \
   [ "$(resolve "$TARGET")" = "$(resolve "$REPO_ROOT")" ]; then
  ddie "this repository is already sitting at $TARGET; clone it elsewhere and re-run"
fi

# --- optional git pull -------------------------------------------------------

if [ "$UPDATE" = 1 ]; then
  if [ -d "$REPO_ROOT/.git" ]; then
    step "git pull --ff-only"
    if [ "$DRY_RUN" = 1 ]; then
      info "skipped (dry run)"
    else
      # nvim 的配置目录就是仓库里的 nvim/，而 lazy.nvim 会就地重写
      # lazy-lock.json：本机插件版本一旦和仓库锁定有出入，工作树就是脏的，
      # git pull --ff-only 会直接拒绝。锁文件以仓库为准，拉取前丢弃本机漂移。
      git -C "$REPO_ROOT" checkout -- nvim/lazy-lock.json 2>/dev/null || true
      if ! git -C "$REPO_ROOT" pull --ff-only; then
        ddie "git pull failed — 运行 git -C \"$REPO_ROOT\" status 检查剩余脏文件后重跑"
      fi
      ok "repository up to date"
    fi
  else
    warn "not a git checkout; --update ignored"
  fi
fi

# --- steps -------------------------------------------------------------------

DRY_FLAG=""
[ "$DRY_RUN" = 1 ] && DRY_FLAG="--dry-run"
NO_PLUGINS_FLAG=""
[ "$NO_PLUGINS" = 1 ] && NO_PLUGINS_FLAG="--no-plugins"
NO_INSTALL_FLAG=""
[ "$DSH_NO_INSTALL" = 1 ] && NO_INSTALL_FLAG="--no-install"

if [ "$NO_DEPS" = 1 ]; then
  info "skipping external dependencies (--no-deps)"
else
  bash "$STEPS_DIR/deps.sh" $DRY_FLAG
fi

bash "$STEPS_DIR/nvim.sh" --source "$SOURCE_NVIM" --target "$TARGET" \
  --repo "$REPO_ROOT" $DRY_FLAG $NO_PLUGINS_FLAG

bash "$STEPS_DIR/emacs.sh" --source "$SOURCE_EMACS" --target "$EMACS_TARGET" $DRY_FLAG

if [ "$NO_LEAF" = 1 ]; then
  info "skipping leaf configuration (--no-leaf)"
else
  bash "$STEPS_DIR/leaf.sh" --source "$SOURCE_LEAF" --target "$LEAF_TARGET" $DRY_FLAG
fi

if [ "$NO_ZELLIJ" = 1 ]; then
  info "skipping zellij configuration (--no-zellij)"
else
  bash "$STEPS_DIR/zellij.sh" --source "$SOURCE_ZELLIJ" --target "$ZELLIJ_TARGET" $DRY_FLAG
fi

if [ "$NO_WEZTERM" = 1 ]; then
  info "skipping WezTerm configuration (--no-wezterm)"
else
  bash "$STEPS_DIR/wezterm.sh" --source "$SOURCE_WEZTERM" --target "$WEZTERM_TARGET" $DRY_FLAG
fi

if [ "$NO_ALACRITTY" = 1 ]; then
  info "skipping Alacritty configuration (--no-alacritty)"
else
  bash "$STEPS_DIR/alacritty.sh" --source "$SOURCE_ALACRITTY" --target "$ALACRITTY_TARGET" $DRY_FLAG
fi

if [ "$NO_DSH" = 1 ]; then
  info "skipping dsh configuration (--no-dsh)"
else
  bash "$STEPS_DIR/dsh.sh" --repo "$REPO_ROOT" --dsh-home "$DSH_HOME_DIR" \
    $DRY_FLAG $NO_INSTALL_FLAG
fi

# --- done --------------------------------------------------------------------

echo
if [ "$DRY_RUN" = 1 ]; then
  warn "dry run complete — re-run without --dry-run to apply"
else
  ok "done — start nvim and wait for the first-run setup to finish"
  info "nvim  : $TARGET"
  info "plugins: ${XDG_DATA_HOME:-$HOME/.local/share}/nvim (not versioned)"
  info "emacs : $EMACS_TARGET"
  if [ "$NO_LEAF" = 0 ]; then
    info "leaf  : $LEAF_TARGET"
  fi
  if [ "$NO_ZELLIJ" = 0 ]; then
    info "zellij: $ZELLIJ_TARGET"
  fi
  if [ "$NO_WEZTERM" = 0 ]; then
    info "wezterm: $WEZTERM_TARGET"
  fi
  if [ "$NO_ALACRITTY" = 0 ]; then
    info "alacritty: $ALACRITTY_TARGET"
  fi
  if [ "$NO_DSH" = 0 ]; then
    info "dsh   : $DSH_HOME_DIR (profile web; credentials and sessions stay local)"
  fi
  if have emacs; then
    info "Doom core 不在本仓库：clone 到 ~/.config/emacs，然后跑一次 doom sync（见 emacs/README.md）。"
  else
    warn "emacs 不在 PATH 上；装好之后 clone Doom 核心到 ~/.config/emacs，再跑一次 doom sync。"
  fi
fi
