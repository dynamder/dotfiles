#!/usr/bin/env bash
# Install the external programs the nvim/emacs config shells out to.
#
# Called by install.sh; runnable on its own:
#   ./scripts/sh/deps.sh --dry-run
#
# 规则是「有就跳过、没有才装」，且不比对版本——命令在就当作能用，版本够不够
# 得自己看，所以这一行输出的是警告而不是 ok。
#
# 依赖表：命令|pacman|apt|dnf|zypper|brew|npm
#   - 某一列留空表示那条路走不通，不是漏写。
#   - fd 在 Debian/Ubuntu 上装出来的命令叫 fdfind，下面单独认。
#   - mermaid-cli 只有 Arch 打进了仓库，其它发行版走 npm -g（通常要 root）。
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPT_DIR/common.sh"

DRY_RUN=0
while [ $# -gt 0 ]; do
  case "$1" in
    -n|--dry-run) DRY_RUN=1 ;;
    -h|--help) printf 'usage: %s [--dry-run]\n' "$0"; exit 0 ;;
    *) printf 'deps.sh: unknown option: %s\n' "$1" >&2; exit 2 ;;
  esac
  shift
done

DEPS='
rg|ripgrep|ripgrep|ripgrep|ripgrep|ripgrep|
fd|fd|fd-find|fd-find|fd|fd|
pandoc|pandoc-cli|pandoc|pandoc|pandoc|pandoc|
lazygit|lazygit|lazygit|lazygit|lazygit|lazygit|
mmdc|mermaid-cli|||||@mermaid-js/mermaid-cli
'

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

install_deps
