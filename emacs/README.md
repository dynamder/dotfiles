# Emacs（Doom）

这里只放 **Doom 的私有配置**（`$DOOMDIR`）：

| 文件 | 作用 |
| --- | --- |
| `init.el` | 启用哪些 Doom 模块（`(doom! ...)`） |
| `config.el` | 个人设置、字体、主题、键位 |
| `packages.el` | 额外包，以及必要的 recipe 覆盖 |
| `themes/` | 自写的 rose-pine 三个变体（main / moon / dawn） |

Doom 核心不在这里，见下面的布局。

## 目录布局

| 路径 | 内容 |
| --- | --- |
| `~/.config/emacs` | Doom 核心（upstream `doomemacs/core` 的 clone，不进仓库） |
| `~/.config/doom` | 本目录，junction 到仓库的 `emacs/` |
| `%APPDATA%\.doom.d` | 第二个入口（启动环境里没有 `HOME` 时的回落） |
| `~\.doom.d` | 第三个入口：`doom sync` 生成的启动文件会写成 `~/.doom.d/config` |
| `%APPDATA%\.emacs.d` | 指向核心，给「没有 `HOME`」的启动路径兜底 |

`~/.emacs.d` 不要再存在：Emacs 会优先加载它，而现在它不该指向任何 Doom 目录。

## 首次安装

```powershell
git clone --depth 1 https://github.com/doomemacs/core "$HOME\.config\emacs"
```

配置和核心的链接（仓库路径按实际位置替换）：

```powershell
cmd /c mklink /J "$HOME\.config\doom"   "<repo>\emacs"
cmd /c mklink /J "$HOME\.doom.d"        "<repo>\emacs"
cmd /c mklink /J "$env:APPDATA\.doom.d" "<repo>\emacs"
cmd /c mklink /J "$env:APPDATA\.emacs.d" "$HOME\.config\emacs"
```

然后安装依赖：

```powershell
& "$HOME\.config\emacs\bin\doom.ps1" sync
```

`doom sync` 会 clone straight.el 和所有包到 `~/.config/emacs/.local/`，第一次要几分钟。

## 日常

- 改了 `init.el`（模块）或 `packages.el` → 跑一次 `doom sync`
- 只改 `config.el` → 重启 Emacs 即可，不用 sync
- 排错 → `doom doctor`；日志在 `~/.config/emacs/.local/state/logs/`

## 主题

主题是 `themes/` 里自己写的 Rosé Pine，色值直接取自[官方色板](https://rosepinetheme.com/palette/)：
`base` 背景、`surface` 面板、`text` 正文、`muted` 注释、`subtle` 标点，强调色
love / gold / rose / pine / foam / iris。三个变体和 nvim / leaf / zellij 是同一套：

| 变体 | 底色 | 适合 |
| --- | --- | --- |
| `rose-pine` | `#191724` | 默认，深色 |
| `rose-pine-moon` | `#232136` | 更偏紫的深色 |
| `rose-pine-dawn` | `#faf4ed` | 白天、长文 |

`config.el` 里只写了 `(setq doom-theme 'rose-pine)`。Doom 会把
`custom-theme-directory` 指到 `$DOOMDIR/themes/`，所以主题文件放进来就能被
`load-theme` 直接找到，不需要改 `custom-theme-load-path`。

- `themes/rose-pine-common.el`：三个变体共用的调色板、脸面表，以及延迟应用逻辑
- `themes/rose-pine{,-moon,-dawn}-theme.el`：各自只负责把变体注册成主题
- 会话内切换：`C-c t`（`my/switch-rose-pine`），选 main / moon / dawn
- 跟随系统深浅色：把 `doom-theme` 改成 `'(rose-pine . rose-pine-dawn)`；默认没开，
  因为终端和 zellij 固定用主变体，自动切会让两边底色对不上

Doom 的脸面和 vanilla 不一样，所以 `rose-pine-common.el` 里按包分了组：
doom-modeline、dashboard、solaire、corfu、vertico/consult/marginalia、magit、
org、diredfl、diff-hl、flycheck、vundo 等。这些脸面要等对应包加载后才存在，
用 `with-eval-after-load` 延迟注册，没加载的包不会报 `Invalid face`。

**为什么自己写而不是用现成的移植**：Doom 不自带 rose-pine；社区移植要么只有
main 一个变体、要么基于 doom-themes 重新取色，和 nvim/leaf/zellij 的色板对不齐；
`thongpv87/rose-pine-emacs` 还把 `outline-1..8` 和 bold 全设成 `#555169`，
标题和加粗会灰成一片。自己写没有额外依赖，标题按层级用 iris / foam / rose，
写文档时看得清。

改主题文件或 `config.el` 后**重启 Emacs 即可**，不用 `doom sync`——sync 只在
改 `init.el`（模块）或 `packages.el` 时需要。

## 字体

`config.el` 里设了三样：

- `doom-font` = `JetBrainsMonoNL NF` 12pt（Nerd Fonts 的 no-ligature 版）
- 中文：`set-fontset-font` 的 `han` 指到 `Noto Serif SC` 13pt（等宽字体没有汉字）
- Nerd 图标：Doom 和 `nerd-icons` 都默认找 `Symbols Nerd Font Mono`（本机没装），
  这里改成同一个补丁字体，并覆盖 Doom 写死的 PUA 区段

**坑：`font-spec` 的 `:size` 传整数会被当成像素。** `(:size 12)` 实际是 12 像素，
在 150% 缩放的屏幕上只有 6pt，看起来小一半；写 `(:size 12.0)` 或 `(float 12)` 才是磅值。
配置里已经统一用 `(float my/latin-size)`。

## Windows 上的两个坑

**1. `HOME` 必须是绝对路径。**

如果某个 shell 里 `HOME=~/`（相对路径），Emacs 会把 `~` 解析成「当前目录下的 `~`」，
路径就变成 `c:/Users/atomt/~/.config/doom` 这种，直接找不到。nushell 里写
`$env.HOME = "~/"` 正是这个错误——`"~/"` 是普通字符串，nushell 不会展开它；要用
`$env.HOME = $env.USERPROFILE`。

**2. 符号链接。**

Doom 的部分功能依赖 symlink。Windows 上要么打开「开发者模式」，要么在管理员终端里
运行 `doom` 脚本（`doom install`/`sync` 的提示也是这个意思）。

## shift-number 的镜像覆盖

`evil-numbers` 固定在 `616aff9`，这个 commit 依赖 `shift-number`，而 `shift-number`
的 MELPA recipe 指向 Codeberg。本机出口 IP 被 Codeberg 限流（HTTP 429），所以
`packages.el` 把它改到 GitHub 的 `emacsmirror/shift-number` 镜像。

## 旧配置

2026-12-03 之前这里是一套手写的 vanilla Emacs 配置（`init.el` + `lisp/my-*.el` +
自绘 rose-pine 主题）。迁移到 Doom 时 `lisp/` 被 Doom core 的 clone 覆盖过，原文件
都在 git 历史里：

```bash
git show d30edd2:emacs/init.el
```

`themes/` 是那套自绘主题的延续：调色板和脸面表从 `d30edd2` 恢复，并补上了
Doom 模块（doom-modeline、dashboard、corfu、magit、org 等）的脸面。要整体回滚
就看 `git checkout d30edd2 -- emacs`，但注意那会把 Doom 的私有配置也换回 vanilla。
