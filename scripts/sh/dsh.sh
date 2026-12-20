#!/usr/bin/env bash
# Link the DeepSeek Harness configuration into its home.
#
# Called by install.sh; runnable on its own:
#   ./scripts/sh/dsh.sh --repo . --dsh-home "$HOME/.dsh" --dry-run
#
# 只把「配置」纳入版本库：$DSH_HOME 下的 sessions / attachments / cache /
# storages / dsh-runtimes / .credentials.yaml / profile node_modules 与
# .plugin-manager 全部留在本机。
# profile 目录整目录链接，因为设置页用原子 rename 重写 cordis.patch.yml，
# 文件级软链会被 rename 直接替换掉。
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPT_DIR/common.sh"

DRY_RUN=0
DSH_NO_INSTALL=0
REPO=""
DSH_HOME_DIR=""

while [ $# -gt 0 ]; do
  case "$1" in
    --repo) REPO="${2:?--repo needs a directory}"; shift ;;
    --dsh-home) DSH_HOME_DIR="${2:?--dsh-home needs a directory}"; shift ;;
    -n|--dry-run) DRY_RUN=1 ;;
    --no-install) DSH_NO_INSTALL=1 ;;
    -h|--help) printf 'usage: %s --repo DIR --dsh-home DIR [--dry-run] [--no-install]\n' "$0"; exit 0 ;;
    *) printf 'dsh.sh: unknown option: %s\n' "$1" >&2; exit 2 ;;
  esac
  shift
done

[ -n "$REPO" ] || { printf 'dsh.sh: --repo is required\n' >&2; exit 2; }
[ -n "$DSH_HOME_DIR" ] || { printf 'dsh.sh: --dsh-home is required\n' >&2; exit 2; }
DSH_HOME_DIR="${DSH_HOME_DIR%/}"
case "$DSH_HOME_DIR" in
  ""|/|"$HOME"|"${HOME:-/nonexistent}")
    printf 'dsh.sh: refusing to use %s as the dsh home\n' "$DSH_HOME_DIR" >&2
    exit 2 ;;
esac

SOURCE_DSH="$REPO/dsh"

# 文件级链接：DSH 从不写 home 层，所以软链是安全的；创建失败则退回复制。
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

step "dsh configuration"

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
# 仓库与 live 两侧的 profile 都枚举：仓库是 source of truth；live 有、仓库没有的
# （DSH 自建的 rescue、自定义名字）只告警跳过，不自动写进仓库。
collect_profiles() {
  local dir="$1" entry name
  [ -d "$dir" ] || return 0
  for entry in "$dir"/*/; do
    [ -d "$entry" ] || continue
    name="$(basename -- "$entry")"
    case "$name" in
      node_modules*|*.bak-*) continue ;;
    esac
    printf '%s\n' "$name"
  done
}

profiles="$( { collect_profiles "$SOURCE_DSH/profiles"; collect_profiles "$DSH_HOME_DIR/profiles"; } | sort -u )"
if [ -z "$profiles" ]; then
  warn "no dsh profile directories found"
fi

for profile in $profiles; do
  live_profile="$DSH_HOME_DIR/profiles/$profile"
  repo_profile="$SOURCE_DSH/profiles/$profile"
  if [ ! -d "$repo_profile" ]; then
    warn "live profile '$profile' has no dsh/profiles/$profile in the repo"
    warn "  leaving it unlinked; commit that directory to version it, then re-run"
    continue
  fi

  # profile 目录会变成仓库目录，已安装的 node_modules 与 .plugin-manager 必须
  # 先搬进去，否则链接后会“消失”，还得重新跑 dsh plugin install（离线时更麻烦）。
  #
  # 仓库里可能已有占位 node_modules（只含 dsh-brush-local 链接，来自更早的
  # 安装器或测试）。这种情况逐项合并，绝不递归删除占位目录：递归删除会跟随
  # 其中的 junction，把 dsh-brush-local 的源码一起删掉。
  rollback_whole=()
  rollback_merges=()
  if [ ! -L "$live_profile" ]; then
    for state in node_modules .plugin-manager; do
      live_state="$live_profile/$state"
      repo_state="$repo_profile/$state"
      [ -e "$live_state" ] || continue

      repo_has=0
      [ -e "$repo_state" ] && repo_has=1
      placeholder=0
      if [ "$repo_has" = 1 ]; then
        if [ -d "$repo_state" ]; then
          count="$(find "$repo_state" -mindepth 1 -maxdepth 1 -print 2>/dev/null | wc -l | tr -d ' ')"
          if [ "$count" = 0 ]; then
            placeholder=1
          elif [ "$state" = node_modules ]; then
            nonbrush="$(find "$repo_state" -mindepth 1 -maxdepth 1 ! -name dsh-brush-local -print 2>/dev/null)"
            [ -z "$nonbrush" ] && placeholder=1
          fi
        else
          placeholder=1
        fi
      fi
      [ "$repo_has" = 1 ] && [ "$placeholder" = 0 ] && continue

      if [ "$DRY_RUN" = 1 ]; then
        if [ "$placeholder" = 1 ]; then
          info "would merge installed $profile $state into the placeholder"
        else
          info "would move installed $profile $state into the repo profile"
        fi
        continue
      fi

      if [ "$repo_has" = 0 ]; then
        mv -- "$live_state" "$repo_state"
        rollback_whole+=("$state")
        ok "moved installed $profile $state into the repo profile"
        continue
      fi

      tmp_list="$(mktemp "${TMPDIR:-/tmp}/dsh-profile.XXXXXX")"
      find "$live_state" -mindepth 1 -maxdepth 1 -print0 > "$tmp_list"
      while IFS= read -r -d '' child; do
        dest="$repo_state/$(basename -- "$child")"
        [ -e "$dest" ] && continue
        mv -- "$child" "$dest"
      done < "$tmp_list"
      rm -f -- "$tmp_list"
      rollback_merges+=("$state")
      ok "merged installed $profile $state into the repo profile"
    done
  fi

  if ! link_config "$repo_profile" "$live_profile" "dsh profile $profile"; then
    # 运行中的 dsh 会持有 profile 目录（HMR watcher），改名会被拒绝。
    # 把搬走的状态放回去，保持本机可用，并提示关掉 dsh 后重跑。
    if [ "${#rollback_whole[@]}" -gt 0 ]; then
      for state in "${rollback_whole[@]}"; do
        if [ -e "$repo_profile/$state" ] && [ ! -e "$live_profile/$state" ]; then
          mv -- "$repo_profile/$state" "$live_profile/$state"
          warn "restored $profile $state"
        fi
      done
    fi
    if [ "${#rollback_merges[@]}" -gt 0 ]; then
      for state in "${rollback_merges[@]}"; do
        mkdir -p -- "$live_profile/$state"
        tmp_list="$(mktemp "${TMPDIR:-/tmp}/dsh-profile.XXXXXX")"
        find "$repo_profile/$state" -mindepth 1 -maxdepth 1 -print0 > "$tmp_list" 2>/dev/null || true
        while IFS= read -r -d '' child; do
          base="$(basename -- "$child")"
          if [ "$state" = node_modules ] && [ "$base" = dsh-brush-local ]; then
            continue
          fi
          [ -e "$live_profile/$state/$base" ] && continue
          mv -- "$child" "$live_profile/$state/$base"
        done < "$tmp_list"
        rm -f -- "$tmp_list"
        warn "restored $profile $state"
      done
    fi
    warn "could not replace $live_profile while it is in use - close dsh and re-run the installer"
  fi
done

info "Linux: dsh-brush-local and dsh-ops are Windows-only and stay uninstalled"

if [ "$DSH_NO_INSTALL" = 1 ]; then
  info "skipping dsh plugin installation (--dsh-no-install)"
elif [ "$DRY_RUN" = 1 ]; then
  info "would run: dsh plugin --profile web install (no dependencies today)"
elif ! have dsh; then
  warn "dsh is not on PATH; install it, then run: dsh plugin --profile web install"
else
  info "the web profile has no npm dependencies; nothing to install"
fi
