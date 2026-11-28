#!/usr/bin/env bash
# Bootstrap this dotfiles repository as the Neovim and Emacs configuration.
#
# Target platform: Linux / macOS / WSL. Windows users should run install.ps1.
#
# The config directories are resolved from the environment, never hard-coded:
#   nvim  -> ${XDG_CONFIG_HOME:-$HOME/.config}/nvim
#   emacs -> ~/.emacs.d          (Emacs' own fallback when XDG is absent)
#
# Usage: ./install.sh [options]
set -euo pipefail

DRY_RUN=0
NO_PLUGINS=0
NO_DEPS=0
UPDATE=0
TARGET_OVERRIDE=""
EMACS_TARGET_OVERRIDE=""
DSH_HOME_OVERRIDE=""
NO_DSH=0
DSH_NO_INSTALL=0

usage() {
  cat <<'EOF'
Bootstrap this dotfiles repository as the Neovim and Emacs configuration.

Usage: ./install.sh [options]

Options:
  -n, --dry-run      Show what would happen, change nothing
      --no-plugins   Skip the headless "Lazy restore" plugin installation
      --no-deps      Skip installing the external programs the config calls
  -u, --update       Run "git pull --ff-only" before linking
  -t, --target DIR   Override the Neovim config directory (for testing)
  -E, --emacs-target DIR
                     Override the Emacs config directory (default: ~/.emacs.d)
      --dsh-home DIR Override the DeepSeek Harness home (default: $DSH_HOME or ~/.dsh)
      --no-dsh       Skip the dsh section entirely
      --dsh-no-install
                     Link the dsh config but skip "dsh plugin ... install"
  -h, --help         Show this help

Environment:
  XDG_CONFIG_HOME    Config base directory (default: ~/.config)
  DSH_HOME           DeepSeek Harness home (default: ~/.dsh)

Links from this repository:
  nvim  -> ${XDG_CONFIG_HOME:-$HOME/.config}/nvim
  emacs -> ~/.emacs.d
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

# --- pretty output -----------------------------------------------------------

if [ -t 1 ]; then
  C_CYAN=$'\033[36m'; C_GREEN=$'\033[32m'; C_YELLOW=$'\033[33m'; C_RESET=$'\033[0m'
else
  C_CYAN=""; C_GREEN=""; C_YELLOW=""; C_RESET=""
fi
step() { printf '%s==> %s%s\n' "$C_CYAN" "$*" "$C_RESET"; }
info() { printf '    %s\n' "$*"; }
ok()   { printf '%s  ok  %s%s\n' "$C_GREEN" "$*" "$C_RESET"; }
warn() { printf '%s  !   %s%s\n' "$C_YELLOW" "$*" "$C_RESET"; }

# --- locate the repository ---------------------------------------------------

SELF="${BASH_SOURCE[0]:-$0}"
REPO_ROOT="$(cd -- "$(dirname -- "$SELF")" && pwd -P)" || ddie "cannot locate repository root"
SOURCE_NVIM="$REPO_ROOT/nvim"
SOURCE_EMACS="$REPO_ROOT/emacs"

[ -f "$SOURCE_NVIM/init.lua" ] || ddie \
  "cannot find nvim/init.lua next to this script — run it from the dotfiles repository root"
[ -f "$SOURCE_EMACS/init.el" ] || ddie \
  "cannot find emacs/init.el next to this script — run it from the dotfiles repository root"

# --- resolve the config directories from the environment ---------------------

if [ -n "$TARGET_OVERRIDE" ]; then
  TARGET="$TARGET_OVERRIDE"
else
  TARGET="${XDG_CONFIG_HOME:-$HOME/.config}/nvim"
fi

if [ -n "$EMACS_TARGET_OVERRIDE" ]; then
  EMACS_TARGET="$EMACS_TARGET_OVERRIDE"
else
  EMACS_TARGET="$HOME/.emacs.d"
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

SOURCE_DSH="$REPO_ROOT/dsh"
if [ "$NO_DSH" = 0 ] && [ ! -f "$SOURCE_DSH/cordis.patch.yml" ]; then
  ddie "cannot find dsh/cordis.patch.yml next to this script — run it from the dotfiles repository root"
fi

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

# --- banner ------------------------------------------------------------------

step "dotfiles : $REPO_ROOT"
step "nvim dir : $TARGET"
step "emacs dir: $EMACS_TARGET"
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

# --- external dependencies ---------------------------------------------------
#
# 配置会调用这些外部程序：缺了它们，nvim 的搜索和 Emacs 的预览/导出会报错。
# 规则是「有就跳过、没有才装」，**且不比对版本**——命令在就当作能用，版本够不够
# 得自己看，所以这一行输出的是警告而不是 ok。整步跳过用 --no-deps。
#
# 依赖表：命令|pacman|apt|dnf|zypper|brew|npm
#   - 某一列留空表示那条路走不通，不是漏写。
#   - fd 在 Debian/Ubuntu 上装出来的命令叫 fdfind，下面单独认。
#   - mermaid-cli 只有 Arch 打进了仓库，其它发行版走 npm -g（通常要 root）。

DEPS='
rg|ripgrep|ripgrep|ripgrep|ripgrep|ripgrep|
fd|fd|fd-find|fd-find|fd|fd|
pandoc|pandoc-cli|pandoc|pandoc|pandoc|pandoc|
lazygit|lazygit|lazygit|lazygit|lazygit|lazygit|
mmdc|mermaid-cli|||||@mermaid-js/mermaid-cli
'

have() { command -v "$1" >/dev/null 2>&1; }

tool_version() {
  case "$1" in
    rg)        rg --version 2>/dev/null | head -n 1 ;;
    fd|fdfind) "$1" --version 2>/dev/null | head -n 1 ;;
    pandoc)    pandoc --version 2>/dev/null | head -n 1 ;;
    mmdc)      mmdc --version 2>/dev/null | head -n 1 ;;
    lazygit)   lazygit --version 2>/dev/null | tr ',' '\n' | sed -n 's/^[[:space:]]*version=//p' | head -n 1 ;;
  esac
}

as_root() {
  if [ "$(id -u)" = 0 ]; then
    "$@"
  elif have sudo; then
    sudo "$@"
  else
    return 1
  fi
}

pkg_install() {
  case "$1" in
    pacman)  as_root pacman -S --needed --noconfirm "$2" ;;
    apt-get) as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y "$2" ;;
    dnf)     as_root dnf install -y "$2" ;;
    zypper)  as_root zypper --non-interactive install "$2" ;;
    brew)    brew install "$2" ;;
  esac
}

install_deps() {
  local mgr=""
  if have pacman; then mgr=pacman
  elif have apt-get; then mgr=apt-get
  elif have dnf; then mgr=dnf
  elif have zypper; then mgr=zypper
  elif have brew; then mgr=brew
  fi

  step "external dependencies${mgr:+ (via $mgr)}"
  if [ -z "$mgr" ]; then
    warn "no supported package manager found (pacman/apt-get/dnf/zypper/brew)"
    info "install these manually: ripgrep fd pandoc mermaid-cli lazygit"
    return 0
  fi

  local cmd pac apt dnf zyp brew npm found pkg ver
  while IFS='|' read -r cmd pac apt dnf zyp brew npm; do
    [ -n "$cmd" ] || continue

    if have "$cmd"; then
      found="$cmd"
    elif [ "$cmd" = fd ] && have fdfind; then
      found=fdfind
    else
      found=""
    fi

    if [ -n "$found" ]; then
      ver="$(tool_version "$found" | head -n 1)"
      warn "$cmd present${ver:+ ($ver)} — skipped, version is not checked"
      continue
    fi

    case "$mgr" in
      pacman)  pkg="$pac" ;;
      apt-get) pkg="$apt" ;;
      dnf)     pkg="$dnf" ;;
      zypper)  pkg="$zyp" ;;
      brew)    pkg="$brew" ;;
    esac

    if [ -n "$pkg" ]; then
      if [ "$DRY_RUN" = 1 ]; then
        info "would install $cmd via $mgr ($pkg)"
      elif pkg_install "$mgr" "$pkg"; then
        ok "$cmd installed ($pkg)"
      else
        warn "$cmd installation failed — install it manually"
      fi
    elif [ -n "$npm" ]; then
      if ! have npm; then
        warn "$cmd not found and npm is unavailable — install $npm manually"
      elif [ "$DRY_RUN" = 1 ]; then
        info "would install $cmd via npm ($npm)"
      elif as_root npm install -g "$npm"; then
        ok "$cmd installed (npm: $npm)"
      else
        warn "$cmd installation failed — install $npm manually"
      fi
    else
      warn "$cmd not found and no $mgr package is known — install it manually"
    fi
  done <<< "$DEPS"
}

if [ "$NO_DEPS" = 1 ]; then
  info "skipping external dependencies (--no-deps)"
else
  install_deps
fi

# --- link each config directory into place -----------------------------------

link_config() {
  local source="$1" target="$2" label="$3"

  if [ -L "$target" ] && [ "$(resolve "$target")" = "$(resolve "$source")" ]; then
    ok "$label already links to $source"
    return 0
  fi

  if [ -L "$target" ]; then
    # 链接本身没有内容，备份没有意义；rm 只删链接，不碰它指向的目录。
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

link_config "$SOURCE_NVIM"  "$TARGET"       "nvim"
link_config "$SOURCE_EMACS" "$EMACS_TARGET" "emacs"

# --- dsh ---------------------------------------------------------------------
#
# 只把「配置」纳入版本库：$DSH_HOME 下的 sessions / attachments / cache /
# storages / dsh-runtimes / .credentials.yaml / profile node_modules 全部留在本机。
# profile 目录整目录链接，因为设置页用原子 rename 重写 cordis.patch.yml，
# 文件级软链会被 rename 直接替换掉。
if [ "$NO_DSH" = 1 ]; then
  info "skipping dsh configuration (--no-dsh)"
else
  step "dsh configuration"

  link_file() {
    local source="$1" target="$2" label="$3"

    if [ -L "$target" ] && [ "$(resolve "$target")" = "$(resolve "$source")" ]; then
      ok "$label already links to $source"
      return 0
    fi

    # Copy mode: an identical regular file gets one upgrade attempt to a real
    # symlink, but it is not backed up again (the bytes are identical).
    local same=0
    if [ -f "$target" ] && [ ! -L "$target" ] && cmp -s -- "$source" "$target"; then
      same=1
    fi

    if [ -L "$target" ]; then
      if [ "$DRY_RUN" = 1 ]; then
        info "would remove stale link $target"
      else
        rm -f -- "$target"
        ok "stale link removed: $target"
      fi
    elif [ -e "$target" ] && [ "$same" = 0 ]; then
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
    elif [ "$same" = 1 ] && [ "$DRY_RUN" = 0 ]; then
      rm -f -- "$target"
    fi

    local parent
    parent="$(dirname -- "$target")"
    if [ ! -d "$parent" ] && [ "$DRY_RUN" = 0 ]; then
      mkdir -p -- "$parent"
    fi

    if [ "$DRY_RUN" = 1 ]; then
      info "would create symlink $target -> $source"
      return 0
    fi

    if ln -s -- "$source" "$target" 2>/dev/null; then
      ok "symlink created: $target -> $source"
    else
      cp -- "$source" "$target"
      warn "could not create a symlink here; copied $source instead"
      warn "  the copy is NOT tracked — re-run the installer after editing it"
    fi
  }

  # AGENTS.md 由「共享段 + 平台段」合成：brush/RTK/sandbox 这些事实是按平台写的，
  # 把 Windows 的规则喂给 Linux 的 agent 会误导它。
  write_generated_agents() {
    local fragment="AGENTS.linux.md"
    local target="$DSH_HOME_DIR/AGENTS.md"
    local tmp="$target.tmp.$$"

    if [ "$DRY_RUN" = 1 ]; then
      info "would generate $target from dsh/AGENTS.md + dsh/$fragment"
      return 0
    fi

    {
      printf '# Generated by the dotfiles installer - do not edit this file.\n'
      printf '# Sources: dsh/AGENTS.md + dsh/%s\n' "$fragment"
      printf '# Edit those files in the dotfiles repo and re-run the installer.\n\n'
      cat -- "$SOURCE_DSH/AGENTS.md"
      printf '\n\n'
      cat -- "$SOURCE_DSH/$fragment"
      printf '\n'
    } > "$tmp"

    if [ -f "$target" ] && [ ! -L "$target" ] && cmp -s -- "$tmp" "$target"; then
      rm -f -- "$tmp"
      ok "AGENTS.md already up to date"
      return 0
    fi

    if [ -L "$target" ]; then
      rm -f -- "$target"
      info "replaced the old AGENTS.md link at $target"
    fi
    mv -- "$tmp" "$target"
    ok "AGENTS.md generated from dsh/AGENTS.md + dsh/$fragment"
  }

  if [ ! -d "$DSH_HOME_DIR" ]; then
    if [ "$DRY_RUN" = 1 ]; then
      info "would create $DSH_HOME_DIR"
    else
      mkdir -p -- "$DSH_HOME_DIR"
      ok "created $DSH_HOME_DIR"
    fi
  fi

  link_file "$SOURCE_DSH/cordis.patch.yml" "$DSH_HOME_DIR/cordis.patch.yml" "dsh home patch"
  write_generated_agents

  # 保住已下载的 impeccable 平台二进制（20 MB，已 gitignore），避免链接后重新下载。
  if [ ! -L "$DSH_HOME_DIR/skills" ] && \
     [ -d "$DSH_HOME_DIR/skills/impeccable/scripts/bin" ] && \
     [ ! -e "$SOURCE_DSH/skills/impeccable/scripts/bin" ]; then
    if [ "$DRY_RUN" = 1 ]; then
      info "would keep the downloaded impeccable launcher binary"
    else
      mv -- "$DSH_HOME_DIR/skills/impeccable/scripts/bin" \
            "$SOURCE_DSH/skills/impeccable/scripts/bin"
      ok "kept the downloaded impeccable launcher binary"
    fi
  fi
  link_config "$SOURCE_DSH/skills" "$DSH_HOME_DIR/skills" "dsh skills"

  if [ ! -d "$DSH_HOME_DIR/profiles" ] && [ "$DRY_RUN" = 0 ]; then
    mkdir -p -- "$DSH_HOME_DIR/profiles"
  fi
  for profile in desktop web acp headless; do
    # profile 目录会变成仓库目录，已安装的 node_modules 必须先搬进去，
    # 否则链接后会“消失”，还得重新跑 dsh plugin install（离线时更麻烦）。
    live_profile="$DSH_HOME_DIR/profiles/$profile"
    repo_profile="$SOURCE_DSH/profiles/$profile"
    if [ ! -L "$live_profile" ] && [ -d "$live_profile/node_modules" ] && \
       [ ! -e "$repo_profile/node_modules" ]; then
      if [ "$DRY_RUN" = 1 ]; then
        info "would move installed $profile node_modules into the repo profile"
      else
        mv -- "$live_profile/node_modules" "$repo_profile/node_modules"
        ok "moved installed $profile node_modules into the repo profile"
      fi
    fi
    if ! link_config "$repo_profile" "$live_profile" "dsh profile $profile"; then
      # 运行中的 dsh 会持有 profile 目录（HMR watcher），改名会被拒绝。
      # 把 node_modules 放回去，保持本机可用，并提示关掉 dsh 后重跑。
      if [ -d "$repo_profile/node_modules" ] && [ ! -e "$live_profile/node_modules" ]; then
        mv -- "$repo_profile/node_modules" "$live_profile/node_modules"
        warn "restored $profile node_modules"
      fi
      warn "could not replace $live_profile while it is in use - close dsh and re-run the installer"
    fi
  done

  info "Linux: dsh-brush-local and dsh-ops are Windows-only and stay uninstalled"

  if [ "$DSH_NO_INSTALL" = 1 ]; then
    info "skipping dsh plugin installation (--dsh-no-install)"
  elif [ "$DRY_RUN" = 1 ]; then
    info "would run: dsh plugin --profile web install (no dependencies today)"
  elif ! command -v dsh >/dev/null 2>&1; then
    warn "dsh is not on PATH; install it, then run: dsh plugin --profile web install"
  else
    info "the web profile has no npm dependencies; nothing to install"
  fi
fi

# --- plugins -----------------------------------------------------------------

if [ "$NO_PLUGINS" = 1 ]; then
  info "skipping plugin installation (--no-plugins)"
elif ! command -v nvim >/dev/null 2>&1; then
  warn "nvim is not on PATH — skipping plugin installation"
elif [ "$DRY_RUN" = 1 ]; then
  info 'would run: nvim --headless "+Lazy! restore" +qa'
else
  step "installing plugins from lazy-lock.json"
  if ! nvim --headless '+Lazy! restore' +qa; then
    warn "Lazy restore failed — trying Lazy sync instead"
    if ! nvim --headless '+Lazy! sync' +qa; then
      warn "plugin installation failed; open nvim and run :Lazy"
    fi
  else
    ok "plugins restored"
  fi
fi

# --- lock drift --------------------------------------------------------------

if [ "$DRY_RUN" = 0 ] && [ "$NO_PLUGINS" = 0 ] && [ -d "$REPO_ROOT/.git" ]; then
  if ! git -C "$REPO_ROOT" diff --quiet -- nvim/lazy-lock.json; then
    warn "lazy-lock.json 与本机实际插件版本仍不一致（restore 没能完全对齐）"
    info "以仓库为准：git -C \"$REPO_ROOT\" checkout -- nvim/lazy-lock.json"
    info "要固定本机版本：commit 后 push；否则下次 --update 会丢弃这里的漂移"
  fi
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
  if [ "$NO_DSH" = 0 ]; then
    info "dsh   : $DSH_HOME_DIR (profile web; credentials and sessions stay local)"
  fi
  if command -v emacs >/dev/null 2>&1; then
    info "Emacs 不自动联网：进 Emacs 后跑一次 M-x my/bootstrap-packages 装依赖（见 emacs/README.md）。"
  else
    warn "emacs 不在 PATH 上；装好之后进 Emacs 跑一次 M-x my/bootstrap-packages 装依赖。"
  fi
fi
