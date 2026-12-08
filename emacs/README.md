# Emacs（Doom）

这里只放 **Doom 的私有配置**（`$DOOMDIR`）：

| 文件 | 作用 |
| --- | --- |
| `init.el` | 启用哪些 Doom 模块（`(doom! ...)`） |
| `config.el` | 个人设置、字体、主题、键位 |
| `packages.el` | 额外包，以及必要的 recipe 覆盖 |
| `themes/` | 自写的 rose-pine 三个变体（main / moon / dawn） |
| `lisp/` | 自己写的小包：`virtline`（虚拟行卡片）、`dsh-inline` + `dsh-acp`（buffer 内 inline assistant），`config.el` 把它加进 `load-path` |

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

## virtline（虚拟行卡片）

`lisp/virtline.el` 是 nvim 那边 `virt_lines` 的 Emacs 版：用 overlay 的
`after-string` / `before-string` 在锚点行下方（或上方）画一块 display-only 的
多行内容，不进 buffer，所以 undo、保存、LSP、git diff 都看不见它。

为什么自己写：查了一圈没有现成的通用实现，最接近的 `sideline` 只能把一行信息放
在侧边，`flycheck-inline` 也只是行尾一行提示；多行 + 分页 + 折叠这层没人抽过。

```elisp
(setq blk (virtline-create (point) '("第一行" "第二行") :title "dsh inline"))
(virtline-update blk '("新内容"))
(virtline-delete blk)
```

- **必须分页**：`window-start` 只能是 buffer position，窗口没法从 overlay 字符串
  中间开始显示。比窗口高的块，下面的行永远滚不出来（实测 `scroll-up-command`
  会在锚点行上反复卡住，`window-vscroll` 会被 clamp 回 0）。所以每页高度会被
  `virtline-max-rows` 和窗口高度共同夹住，超出用 `n` / `p` 翻页。
- `virtline-ansi-text`：把 `leaf --inline ansi:W` 的输出转成字符串 face。
  `ansi-color-apply` 用的是 `font-lock-face`，在 overlay string 里不可靠，这里
  复制成 `face`。
- 块里的文字光标进不去，`C-n` 会整块跳过去，`isearch` 也搜不到——和 nvim 一样。
- 块在 buffer 里所有窗口共享（overlay 是 buffer 级的）；窗口尺寸变化、分屏都会
  自动重排，宽度取显示这个 buffer 的**最窄**窗口，高度取最矮窗口。

### 一个 buffer 里有多块

- **翻页不会跳**：每页高度固定成 `min(行数, 每页行数)`，最后一页用空行补齐
  （`virtline-pad-pages`，默认开）。不然翻到短页时卡片缩水，下面所有内容和别的
  卡片都会往上跳。
- **同锚点多块**按创建顺序叠，新的在上（overlay 的 `priority`），可以用
  `:priority` 显式指定；不同锚点的块互不影响。
- **命令作用于哪个块**：光标正好在锚点行 → 就是它；否则按 buffer 行距离取最近，
  距离相同取**上方**（你更可能在对刚读完的那张卡操作）。还有显式的块间跳转，
  不依赖距离猜。

### 演示

`M-x virtline-demo` 打开一个假代码 buffer：第 2 行是一张说明卡，光标停在第 12 行。

- `C-c v i`：在光标处唤起 inline assistant，`read-string` 收 prompt，`RET` 发送后
  卡片流式更新；选中几行再按，选区会作为上下文一起发过去。
- `C-u C-c v i`：先 `completing-read` 选预设（explain / refactor / tests / fix）。
- `C-g`：取消，不建卡、不发请求（`read-string` 抛 `quit`，调用链直接断掉）。
- prompt 历史走 `read-string` 的 history，接进了 `savehist`，跨会话 `M-p` 能翻。

prompt 用 minibuffer 是故意的：`read-string` 是 recursive edit，**打字期间**键盘
命令被它接管（切 buffer、翻卡片都不行），提交或 `C-g` 之后立刻恢复；请求本身在
返回之后才发，timer/进程照跑，所以**生成期间不阻塞**。真正会卡住整个编辑器的是
同步进程调用，不是 minibuffer。

`virtline-mode` 的键位（演示 buffer 里开；`C-c v i` 是 demo 的 buffer-local 键）：

| 键 | 作用 |
| --- | --- |
| `C-c v i` | 唤起 inline assistant（demo 的假后端） |
| `C-c v n` / `C-c v p` | 下一页 / 上一页 |
| `C-c v f` | 折叠 / 展开（只留两行） |
| `C-c v ]` / `C-c v [` | 跳到下一个 / 上一个块的锚点 |
| `C-c v l` | 列出本 buffer 的块（行号 + 标题 + 行数），选一个跳过去 |
| `C-c v d` | 清掉光标处（或最近）的块 |
| `C-c v D` | 清掉本 buffer 所有块 |

回归测试（7 个用例：分页定高、同锚点叠放、目标选择、块间跳转、分屏宽度、
文件末尾无换行、ANSI 与 CJK 截断）：

```bash
emacs -Q --batch -L emacs/lisp -l emacs/lisp/virtline-tests.el \
      -f ert-run-tests-batch-and-exit
```

## dsh-inline（buffer 内 inline assistant）

`lisp/dsh-inline.el` + `lisp/dsh-acp.el`：`M-x dsh-inline` 在光标/选区处提问，
回复用 virtline 卡片流式显示；agent 改了代码就写回 buffer（`C-u` 先选
explain / refactor / tests / fix 预设）。

- 依赖 `dsh`（`dsh --profile acp`）。Windows 上通过 `cmd.exe /c dsh ...` 启动，
  子进程带 `DSH_PERMISSION_MODE=workspace-write`（`dsh-inline-permission-mode` 可改）。
  默认没绑键，想用 `SPC a i` 就在 `config.el` 里打开那行 `map!`。
- **上下文与 nvim 版一致**：有选区 → 选区就是 context 和可编辑范围，卡片挂在选区
  最后一行；没选区 → context = 当前行 ±8（`dsh-inline-context-lines`），可编辑范围
  = 当前行。
- 整个 buffer 复制到临时文件（行号与 buffer 一致），prompt 让 agent 读它、只改指定
  行；回合结束后按行 diff，只保留可编辑范围内的 hunk，越界的改动丢掉。
- 写回前检查 buffer 在回合期间没被改过（`buffer-chars-modified-tick`）；改过就不写回，
  只显示回复，避免覆盖你刚打的字。
- 流式期间卡片标题显示正在进行的工具；`d` 删卡会发 `session/cancel`。`C-g` 只在
  输入阶段有效（提交后取消就是删卡）。
- 权限请求按"允许一次"处理：DSH 的权限请求只带 toolCallId、不带路径，
  没法像 nvim 那样按路径判断；客户端侧的 `fs/write_text_file` 只允许写到那张
  临时副本，读文件放开。

已知取舍：每个请求开一个 ACP session（不复用对话历史）；连接是全局常驻的，进程
挂了下次请求会自动重连。

## 字体

`config.el` 里设了三样：

- `doom-font` = `Maple Mono NL NF CN` 12pt（Maple Mono 的 NL 构建：构建时就去掉连字，
  同一个家族里带 Nerd Font 图标和汉字）
- 中文：`set-fontset-font` 的 `han` 指到 `Noto Sans SC` 13pt（字体自带的汉字是 2:1 等宽、
  字距偏宽，正文仍按原来的偏好用 Noto）
- Nerd 图标：Doom 和 `nerd-icons` 都默认找 `Symbols Nerd Font Mono`（本机没装），
  这里改成同一个字体，并覆盖 Doom 写死的 PUA 区段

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
