# dotfiles

我的个人配置仓库：**Neovim（基于 [LazyVim](https://github.com/LazyVim/LazyVim)）写代码；Emacs 走 Doom，私有配置单独放在 `emacs/`**。此外还托管 **DeepSeek Harness（dsh）的配置**，Windows 与 Linux 两台机器共享同一套策略；终端里看 markdown 用 **leaf**，配色和 Emacs 侧同源；窗口用 **zellij**（`zellij terminal` 原生窗口，字体和配色对齐 Alacritty），终端本身用 **Alacritty**（Rosé Pine、Maple Mono NL、默认 shell 是 nushell）和 **WezTerm**（同一套字体/配色，换成了原生标签栏）。

七套配置都通过**软链接**（Windows 上是目录联接 junction）挂到各自的配置目录，所以仓库里的改动会立刻生效，多台设备之间用 git 同步。

## 目录结构

```
dotfiles/
├── install.ps1          # Windows 入口：解析参数、解析目录、按步调用 scripts/ps/*.ps1
├── install.sh           # Linux / macOS / WSL 入口：按步调用 scripts/sh/*.sh
├── scripts/
│   ├── ps/              # 每一步一个脚本，都可单独运行（-DryRun）
│   │   ├── common.ps1   # 日志、链接、备份等共享函数
│   │   ├── deps.ps1     # 外部依赖（ripgrep / fd / pandoc / lazygit / mermaid-cli）
│   │   ├── nvim.ps1     # 链接 nvim 并恢复 lazy 插件
│   │   ├── emacs.ps1    # 链接 emacs（Windows 上两个位置）
│   │   ├── dsh.ps1      # 链接 dsh 配置并合成 AGENTS.md
│   │   ├── leaf.ps1     # 链接 leaf 配置（config.toml + themes/）
│   │   ├── zellij.ps1   # 链接 zellij 配置（config.kdl + themes/ + layouts/）
│   │   ├── alacritty.ps1 # 链接 alacritty 配置（alacritty.toml + themes/）
│   │   └── wezterm.ps1  # 链接 wezterm 配置
│   └── sh/              # 与 ps/ 一一对应的 bash 实现
├── LICENSE
├── tests/
│   ├── install-idempotency.ps1   # 安装脚本的幂等性回归测试
│   └── dsh-link.ps1              # dsh 段的链接类型与幂等性测试
├── nvim/                # 真正的 nvim 配置，会被链接到 %LOCALAPPDATA%\nvim
│   ├── init.lua
│   ├── lazy-lock.json   # 插件版本锁定，跟着仓库走
│   ├── lazyvim.json     # 已启用的 LazyVim extras
│   ├── .neoconf.json
│   ├── stylua.toml
│   └── lua/
│       ├── config/      # options / keymaps / autocmds / lazy
│       └── plugins/     # 自定义插件与主题
├── dsh/                 # DeepSeek Harness 配置，会被链接到 ~/.dsh 的各个位置
│   ├── cordis.patch.yml # home 层：跨平台策略（预设、委托深度、shell 车道）
│   ├── AGENTS.md        # 指令共享段
│   ├── AGENTS.win32.md  # Windows 指令段（brush / RTK / sandbox）
│   ├── AGENTS.linux.md  # Linux 指令段
│   ├── profiles/        # 四个 profile 的 patch 与 package.json
│   ├── skills/          # 自写 skill
│   └── win32/           # Windows 专属的 dsh-brush-local 插件
├── emacs/               # Doom 的私有配置（$DOOMDIR），链到 ~/.config/doom
│   ├── init.el          # 启用哪些 Doom 模块
│   ├── config.el        # 个人配置（字体、主题、键位）
│   ├── packages.el      # 额外包、以及必需时的 recipe 覆盖
│   └── themes/          # rose-pine 三个变体（与 leaf/zellij 同一套色板）
├── leaf/                # leaf（终端 markdown 查看器）配置，链到 %APPDATA%\leaf
│   ├── config.toml      # 默认主题、编辑器、watch
│   └── themes/          # rose-pine 三个变体（与 emacs/themes 同一套色板）
├── zellij/              # zellij 配置，链到 %APPDATA%\Zellij\config
│   ├── config.kdl       # 键位、主题、默认 shell，以及 `zellij terminal` 的字体/窗口
│   ├── themes/          # rose-pine 三个变体（zellij 皮肤）
│   └── layouts/         # dev 布局（helix + 侧边栏）
├── alacritty/           # Alacritty 配置，链到 %APPDATA%\alacritty
│   ├── alacritty.toml   # 字体、窗口、shell，import 用相对路径
│   └── themes/          # alacritty-theme 的 *.toml（WezTerm 也读这一份）
└── wezterm/             # WezTerm 配置，链到 %USERPROFILE%\.config\wezterm
    ├── wezterm.lua      # 字体、窗口、标签栏、按键、默认 shell（nu）
    └── theme.lua        # 读 Alacritty 主题并转成 WezTerm 配色
```

## 安装

脚本会自己找配置目录，**不写死任何用户路径**：

| 系统 | nvim 配置目录 | emacs 配置目录 | leaf 配置目录 | zellij 配置目录 | alacritty 配置目录 | wezterm 配置目录 |
| --- | --- | --- | --- | --- | --- | --- |
| Windows | `%LOCALAPPDATA%\nvim` | `%APPDATA%\.doom.d`、`~\.doom.d` **和** `~/.config/doom`（三个都链） | `%APPDATA%\leaf` | `%APPDATA%\Zellij\config` | `%APPDATA%\alacritty` | `%USERPROFILE%\.config\wezterm` |
| Linux / macOS | `$XDG_CONFIG_HOME/nvim`（默认 `~/.config/nvim`） | `$XDG_CONFIG_HOME/doom`（默认 `~/.config/doom`） | `$XDG_CONFIG_HOME/leaf`（默认 `~/.config/leaf`） | `$XDG_CONFIG_HOME/zellij`（默认 `~/.config/zellij`） | `$XDG_CONFIG_HOME/alacritty`（默认 `~/.config/alacritty`） | `$XDG_CONFIG_HOME/wezterm`（默认 `~/.config/wezterm`） |

### 安装脚本结构

`install.ps1` / `install.sh` 只做参数解析、目录解析和总控；每一步是 `scripts/` 下的独立脚本，可以单独运行排查问题（都支持 dry-run）：

| 步骤 | PowerShell | bash |
| --- | --- | --- |
| 外部依赖 | `scripts\ps\deps.ps1 -DryRun` | `scripts/sh/deps.sh --dry-run` |
| nvim | `scripts\ps\nvim.ps1 -Source .\nvim -Target <dir> -RepoRoot . -DryRun` | `scripts/sh/nvim.sh --source ./nvim --target <dir> --repo . --dry-run` |
| emacs | `scripts\ps\emacs.ps1 -Source .\emacs -Targets <dir> -DryRun` | `scripts/sh/emacs.sh --source ./emacs --target <dir> --dry-run` |
| dsh | `scripts\ps\dsh.ps1 -RepoRoot . -DshHome <dir> -DryRun` | `scripts/sh/dsh.sh --repo . --dsh-home <dir> --dry-run` |
| leaf | `scripts\ps\leaf.ps1 -Source .\leaf -Target <dir> -DryRun` | `scripts/sh/leaf.sh --source ./leaf --target <dir> --dry-run` |
| zellij | `scripts\ps\zellij.ps1 -Source .\zellij -Target <dir> -DryRun` | `scripts/sh/zellij.sh --source ./zellij --target <dir> --dry-run` |
| alacritty | `scripts\ps\alacritty.ps1 -Source .\alacritty -Target <dir> -DryRun` | `scripts/sh/alacritty.sh --source ./alacritty --target <dir> --dry-run` |
| wezterm | `scripts\ps\wezterm.ps1 -Source .\wezterm -Target <dir> -DryRun` | `scripts/sh/wezterm.sh --source ./wezterm --target <dir> --dry-run` |

`install.ps1` 的 `-NoDeps` / `-NoPlugins` / `-NoDsh` / `-DshNoInstall` / `-NoLeaf` / `-NoZellij` / `-NoWezTerm` 会转发给对应步骤；两个入口的参数完全一致。

### Windows 上为什么链三个位置

Doom 的私有配置目录是 `$DOOMDIR`，默认按**启动时的环境**解析：

- 环境里有 `HOME` → 用 `$HOME/.config/doom`
- 没有 `HOME` → Emacs 自己把 `HOME` 设成 `%APPDATA%`，Doom 回落到 `%APPDATA%\.doom.d`

麻烦的是 `doom sync` 会把**当时解析到的路径**写进生成的启动文件
（`.local/etc/@/init.NN.el`），而且保留 `~/.doom.d` 这种相对写法。于是「在一种环境里
sync、在另一种环境里启动」就可能整个跳过 `config.el`（字体、键位全部不生效，而且
不报错）。安装脚本不猜，**三个位置都链到同一个仓库**，两种启动环境都能命中。

Linux / macOS 上 `HOME` 一定存在，只链 `$XDG_CONFIG_HOME/doom`。

Doom 的**核心**（`doomemacs/core`）不在本仓库：clone 到 `~/.config/emacs`（Emacs 29+ 也可以用 `~/.emacs.d`，但两者只能留一个，否则 Emacs 只加载先找到的那个）。核心启动时读 `$DOOMDIR/init.el`，也就是仓库里的 `emacs/init.el`。

### Windows（PowerShell）

```powershell
git clone https://github.com/dynamder/dotfiles.git "$HOME\dotfiles"
cd "$HOME\dotfiles"
powershell -ExecutionPolicy Bypass -File .\install.ps1
```

### Linux / macOS / WSL

```bash
git clone https://github.com/dynamder/dotfiles.git ~/dotfiles
cd ~/dotfiles
./install.sh
```

首次进入 nvim 会下载 LazyVim 和插件，等它跑完即可。

脚本还会顺带补上配置要调用的外部程序（`ripgrep`、`fd`、`pandoc`、`mermaid-cli`、`lazygit`）：

- **命令已经存在就跳过，且不比对版本**——跳过时打印一条警告，因为「装过」不等于「够新」；
- 缺哪个装哪个：Linux 上按 pacman / apt / dnf / zypper / brew 挑，`mermaid-cli` 在非 Arch 上走 `npm -g`；
- 装失败只警告，不中断，剩下的步骤照常；
- 不想让脚本动包管理器就加 `--no-deps`（PowerShell：`-NoDeps`）。

Doom 要先有核心、再装包：`git clone --depth 1 https://github.com/doomemacs/core ~/.config/emacs`，然后跑一次 `doom sync`。之后改了 `init.el`（增删模块）或 `packages.el` 也要再 `doom sync`。详见 [emacs/README.md](emacs/README.md)。

> `install.sh` 只面向 Linux / macOS / WSL（POSIX 环境）。Windows 请用 `install.ps1`，两者逻辑一致，只是链接方式不同。

### 先看看会做什么

```powershell
.\install.ps1 -DryRun        # PowerShell
./install.sh --dry-run       # bash
```

其他参数：

| PowerShell | bash | 作用 |
| --- | --- | --- |
| `-NoPlugins` | `--no-plugins` | 只建立链接，不装 nvim 插件 |
| `-NoDeps` | `--no-deps` | 不动包管理器，只链接和装插件 |
| `-Update` | `--update` | 先 `git pull --ff-only` 再链接（第二台机器用） |
| `-Target DIR` | `--target DIR` | 指定 nvim 配置目录（测试用） |
| `-EmacsTarget DIR` | `--emacs-target DIR` | 指定 emacs 配置目录（测试用） |
| `-LeafTarget DIR` | `--leaf-target DIR` | 指定 leaf 配置目录（测试用） |
| `-NoLeaf` | `--no-leaf` | 跳过 leaf 段 |
| `-ZellijTarget DIR` | `--zellij-target DIR` | 指定 zellij 配置目录（测试用） |
| `-NoZellij` | `--no-zellij` | 跳过 zellij 段 |
| `-WezTermTarget DIR` | `--wezterm-target DIR` | 指定 wezterm 配置目录（测试用） |
| `-NoWezTerm` | `--no-wezterm` | 跳过 wezterm 段 |
| `-AlacrittyTarget DIR` | `--alacritty-target DIR` | 指定 alacritty 配置目录（测试用） |
| `-NoAlacritty` | `--no-alacritty` | 跳过 alacritty 段 |

### 验证脚本的幂等性

```powershell
powershell -ExecutionPolicy Bypass -File .\tests\install-idempotency.ps1
```

在 `<repo>\.install-test` 里跑 6 个场景、37 项检查，全程用 `-Target` / `-EmacsTarget` / `-LeafTarget` / `-ZellijTarget` / `-AlacrittyTarget` / `-WezTermTarget` 指向临时目录，**不碰真实配置**：

| 场景 | 期望 |
| --- | --- |
| 全新安装，连跑两次 | 第二次只打印 already links，不产生任何备份 |
| 目标已是真实目录 | 备份一次、内容完好；再跑不多出备份 |
| 目标是指向别处的链接 | 直接改指仓库；链接不备份；原目标目录不被删 |
| 目标是坏链接 | 自动修复；再跑无动作 |
| dry-run | 不建链接、不备份、不改真实目录 |
| 同一秒内连跑两次 | 备份名不撞车 |

> `install.ps1` 和 `scripts/ps/*.ps1` **必须保持纯 ASCII**。Windows PowerShell 5.1 对没有 BOM 的脚本按 ANSI 代码页解码，中文可能吃掉收尾引号导致解析失败；加 UTF-8 BOM 也能解决，但任何重写文件的工具都可能把它丢掉，所以纯 ASCII 才是能长期维持的答案。`install.sh` / `scripts/sh/*.sh` 由 bash 解析，无此限制。

## DSH 配置

细节见 [dsh/README.md](dsh/README.md)。仓库只同步**配置**，不同步 `sessions/`、`attachments/`、`cache/`、`storages/`、运行时和凭据。

- **home 层** `~/.dsh/cordis.patch.yml`（文件软链）放跨平台策略：预设整段覆盖、子代理深度、shell 车道。设置页只写 profile 层，所以界面偏好按平台各存一份。
- **Windows** 用 `desktop` profile：brush bash 车道 + `dsh-ops`；**Linux** 用 `web` profile：发行版自带 bash + `deepseek-official` + API key。
- Windows 的 brush 配置在 Linux 上是空操作（`disabled: !!js process.platform !== 'win32'`）；`dsh-brush-local` 与 `dsh-ops` 在 Linux 上根本不安装。
- `~/.dsh/AGENTS.md` 由安装脚本**生成**（共享段 + 平台段），不要直接改它。
- 凭据永不入仓：`.credentials.yaml`、`.anonymous-user-id`、`DEEPSEEK_API_KEY` 都留在各机器上。

安装与验证：

```powershell
.\install.ps1 -DryRun
.\install.ps1
powershell -ExecutionPolicy Bypass -File .\tests\dsh-link.ps1
```

## Emacs 配置

Emacs 走 Doom：核心是上游 `doomemacs/core`，clone 在 `~/.config/emacs`；本仓库只放私有配置（`$DOOMDIR`），链到 `~/.config/doom`。

- 模块开关在 `init.el` 的 `(doom! ...)` 列表里，改完跑一次 `doom sync`
- 个人设置放 `config.el`；`packages.el` 只放额外包和必要的 recipe 覆盖
- 目前 `packages.el` 有一条 `shift-number` 的镜像覆盖：上游 recipe 在 Codeberg，这台机器出口 IP 被 Codeberg 限流（HTTP 429），改走 GitHub 的 `emacsmirror/shift-number`
- 主题是自写的 Rosé Pine 三个变体（`emacs/themes/`），默认 `rose-pine`，`C-c t` 在 main / moon / dawn 间切换；字体也在 `config.el` 里调
- 改 `config.el` 或主题文件重启 Emacs 即可；只有改 `init.el` / `packages.el` 才需要 `doom sync`
- 排错先跑 `doom doctor`；`doom sync` 会写 `.local/state/logs/` 下的日志

细节见 [emacs/README.md](emacs/README.md)。

## leaf 配置

终端里看 markdown 用 [leaf](https://leaf.rivolink.mg/)。`leaf/` 整目录链到 leaf 的配置目录，
主题和 Emacs 侧是同一套 Rosé Pine 色板：h1 iris、h2 foam、h3 rose、h4 gold，正文 text，
行内代码 foam 配 overlay 底色，加粗只加粗不改色。

- 默认主题写的是**配置文件相对路径** `theme = "themes/rose-pine.toml"`：leaf 1.28 还不会按裸名字
  去 `themes/` 里找主题（`theme = "rose-pine"` 会报 `Unknown theme`），相对路径在 1.28 与 1.29 上都成立
- `leaf/themes/` 里三套变体：`rose-pine`（默认）、`rose-pine-moon`、`rose-pine-dawn`，换变体改 `theme` 那一行；
  从 1.29 起也可以直接写主题名，并在 leaf 里按 `Shift+T` 预览切换
- 代码块颜色不受主题 TOML 控制：leaf 写死 `ThemeSet::load_defaults()`，`syntax` 只能从 7 个
  syntect 内置主题里挑，而它们都是「关键字紫、变量红」，跟 Rosé Pine 的「关键字青、变量淡紫白」
  语义不同。现取最接近的：暗色 `base16-mocha.dark`（低饱和、色差最小），Dawn 用
  `InspiredGitHub`（浅底可读性最好）。上游 [issue #284](https://github.com/RivoLink/leaf/issues/284)
  支持外部 `.tmTheme` 之后就能真正对齐，详见 [leaf/README.md](leaf/README.md)
- `[diff]` 段（diff 视图的增删底色）要 leaf ≥ 1.29 才生效，低版本会被静默忽略，markdown 部分不受影响
- 运行时的 `history.toml` 会落在配置目录里，已在 `.gitignore` 排除；改主题直接改仓库里的 toml 即可，无需重装

细节（每个键的取值、哪些颜色是手调混色）见 [leaf/README.md](leaf/README.md)。

## Alacritty 配置

`alacritty/` 整目录链到 `%APPDATA%\alacritty`。这份配置原来手写在 `%APPDATA%` 下，现在收进仓库统一管理：

- 字体 `Maple Mono NL NF CN` 12pt，`normal` / `bold` / `italic` 三处都写同一个家族名
- 窗口 138×35、位置 400,200、0.98 不透明度、5px padding，`shell = "nu"`
- 主题目录 `themes/` 收的是 [alacritty-theme](https://github.com/alacritty/alacritty-theme) 的
  `*.toml`（Apache-2.0，见 `themes/LICENSE`）；`import` 用相对路径 `themes/rose-pine.toml`，
  WezTerm 的 `theme.lua` 读的是同一份文件，换主题两边一起变

细节见 [alacritty/README.md](alacritty/README.md)。

## zellij 配置

`zellij terminal` 是 zellij 0.46 自带的原生终端窗口，不用再套一层 Alacritty。`zellij/` 整目录链到
zellij 的配置目录，`config.kdl` 的 `terminal` 段按 Alacritty 的观感配好：

- 字体 `Maple Mono NL NF CN`：Maple Mono 的 **NL**（构建时就去掉连字）+ Nerd Font
  **NF** + **CJK**（汉字 2:1 对齐，中日文都在同一个家族里），12pt
- 窗口 138×35 单元格、5px padding、0.98 背景不透明度；Alacritty 的窗口位置 `400,200` 没有对应项，
  交给系统摆放
- 前景/背景/光标和 16 色直接抄 Alacritty 的 rose-pine 主题；Zellij 自己的 UI 皮肤仍用
  `themes/rose-pine.kdl`
- `default_shell "nu"`、`default_mode "locked"` 和自定义键位保持原样
- `env` 块给每个 pane 设 `DSH_TUI_DISABLE_WIN32_INPUT_MODE=1`：dsh-TUI（`dst`）在原生 Windows
  默认开 DECSET 9001（win32-input-mode），zellij 不实现这套输入记录契约，方向键会变成
  `[A`/`[B` 字面文本。正常经 `dst.cmd` 启动时启动器已经无条件关了 9001，这里的 `env` 是给
  绕过启动器直接跑 node 兜底。代价是 Shift+Enter 不再可区分，换行用 Ctrl+J。`env` 在 pane
  创建时生效，改完要新开 pane（或重启 zellij），已在跑的 dst 也要重开。

注意：`terminal` 段只作用于 `zellij terminal` 这个原生窗口。在 Alacritty 里跑 `zellij` 时，字体仍由
Alacritty 的 `[font]` 决定；`alacritty/` 在同一个仓库里，两边用的是同一个家族名 `Maple Mono NL NF CN`。

字体名就是家族名 `Maple Mono NL NF CN`：NL 构建没有 typographic family（name ID 16）别名，
字体面板、Alacritty、WezTerm、Emacs 用的是同一个名字。scoop 的 `nerd-fonts` bucket 只提供带连字的
`Maple-Mono-NF-CN`，所以 NL 这套是从官方 v7.9 的 `MapleMonoNL-NF-CN.zip` 手动装到
`%LOCALAPPDATA%\Microsoft\Windows\Fonts` 的。zellij 不在自动安装列表里，没装时脚本只把
配置链好；`zellij -c <config> setup --check` 可以验证配置。

## WezTerm 配置

`wezterm/` 整目录链到 `~/.config/wezterm`（Windows 上是 junction）。配置沿用 Alacritty 的
Rosé Pine 主题、字体、窗口尺寸，再补上 WebGpu、Win11 亚克力背景、bar.wezterm 状态栏、
CJK/emoji 回退和 Windows Terminal 风格的键位。

- 默认 shell 是 **nushell**：stable 的 WezTerm 有 OSC 133 导致每敲一个键滚屏的 bug，之前
  临时用 brush 绕开；现在 nightly 修好了，换回 `nu` 并保留语义提示符区
- 主题直接读 Alacritty 的 `rose-pine` TOML，两边的调色板永远是同一套
- 外观：`front_end = 'WebGpu'` + `win32_system_backdrop = 'Acrylic'`（不透明度 0.95），
  标签栏交给 [bar.wezterm](https://github.com/adriankarlen/bar.wezterm)（顶部状态条、
  cwd/进程/时钟）；插件首次启动会 clone 到 `%APPDATA%\wezterm\plugins`，失败会自动退回原生标签栏
- 没有做「光标拖尾 / 发光」shader：WezTerm 至今没有自定义 shader 接口（相关 PR 还没合并），
  写出来的 shader 不会被加载。细节和替代方案见 [wezterm/README.md](wezterm/README.md)

细节见 [wezterm/README.md](wezterm/README.md)。

## 安全说明

- 原来的配置**不会丢**：会被重命名为 `nvim.bak-<时间戳>` / `emacs.bak-<时间戳>` / `leaf.bak-<时间戳>` / `zellij.bak-<时间戳>` / `wezterm.bak-<时间戳>`。
- Windows 用的是目录联接（junction），不需要开启开发者模式或管理员权限。
- 重复运行是幂等的：已经链接正确时会跳过。

## 多设备同步

改完配置在仓库里提交推送，另一台机器拉取：

```bash
cd ~/dotfiles
git pull --ff-only
nvim --headless "+Lazy! restore" +qa   # 按 lazy-lock.json 对齐插件版本
```

也可以一条命令：`./install.sh --update`（PowerShell 用 `.\install.ps1 -Update`）。

nvim 插件本体装在 Neovim 的 data 目录里（Windows：`%LOCALAPPDATA%\nvim-data`），**不进仓库**。仓库里只跟 `lazy-lock.json`，保证各设备版本一致。

Doom 的包由 straight 管，装在核心目录的 `.local/straight/`（`~/.config/emacs/.local/`），**不进仓库**。换机器时 clone 核心后跑一次 `doom sync` 重新下载。

dsh 的 profile 目录整目录链进仓库，`node_modules/`、`.plugin-manager/` 和备份文件都在 `dsh/.gitignore` 里；换机器后跑一次安装脚本即可（Windows 会执行 `dsh plugin --profile desktop install`，Linux 的 web profile 没有依赖）。

### 锁文件为什么会挡住 pull

`nvim/` 本身就是 git 工作树，而 lazy.nvim 会**就地重写** `nvim/lazy-lock.json`。只要本机装上的插件版本和仓库里锁定的不完全一致（`:Lazy update`、插件新增/移除、某台机器上首次安装），工作树就脏了，`git pull --ff-only` 会直接拒绝——这就是「拉不下来」的原因。

规则很简单：**以仓库里的 lock 为准**。

- `install.sh --update` / `install.ps1 -Update` 会在 pull 之前把这台机器的 lock 漂移丢掉，所以不会再被卡住；
- 要升级插件，在**一台**机器上 `:Lazy update` → `git add nvim/lazy-lock.json` → commit/push，另一台再 `--update` 即可（自动 `Lazy restore` 会对齐）；
- 想临时看本机装了什么，用 `:Lazy` 面板或 `git -C <repo> status`，别指望 lock 长期保持「本机最新」。

## 回滚

```powershell
# PowerShell
Remove-Item "$env:LOCALAPPDATA\nvim"          # 只删链接，不动仓库
Move-Item "$env:LOCALAPPDATA\nvim.bak-20250101-120000" "$env:LOCALAPPDATA\nvim"
Remove-Item "$HOME\.config\doom"
Move-Item "$HOME\.config\doom.bak-20250101-120000" "$HOME\.config\doom"
Remove-Item "$HOME\.doom.d"
Move-Item "$HOME\.doom.d.bak-20250101-120000" "$HOME\.doom.d"
Remove-Item "$env:APPDATA\.doom.d"
Move-Item "$env:APPDATA\.doom.d.bak-20250101-120000" "$env:APPDATA\.doom.d"
Remove-Item "$env:APPDATA\leaf"
Move-Item "$env:APPDATA\leaf.bak-20250101-120000" "$env:APPDATA\leaf"
Remove-Item "$env:APPDATA\Zellij\config"
Move-Item "$env:APPDATA\Zellij\config.bak-20250101-120000" "$env:APPDATA\Zellij\config"
Remove-Item "$HOME\.config\wezterm"
Move-Item "$HOME\.config\wezterm.bak-20250101-120000" "$HOME\.config\wezterm"
```

```bash
# bash
rm ~/.config/nvim
mv ~/.config/nvim.bak-20250101-120000 ~/.config/nvim
rm ~/.config/doom
mv ~/.config/doom.bak-20250101-120000 ~/.config/doom
rm ~/.config/leaf
mv ~/.config/leaf.bak-20250101-120000 ~/.config/leaf
rm ~/.config/zellij
mv ~/.config/zellij.bak-20250101-120000 ~/.config/zellij
rm ~/.config/wezterm
mv ~/.config/wezterm.bak-20250101-120000 ~/.config/wezterm
```

## 以后加别的配置

在仓库根目录新建同级目录（比如 `git/`、`ssh/`），在脚本里多加一次 `link_config`（bash）或 `Install-Link`（PowerShell）调用即可。

## 依赖

跑一遍安装脚本就会把这些补齐（已有的跳过）：`ripgrep`、`fd`、`pandoc`、`mermaid-cli`、`lazygit`。
下面列的是用途和手动安装方式。

- **git**
- **Neovim 0.11+**（LazyVim 的要求）
- **Emacs 29+**（配置用到 `keymap-set`；实际开发验证于 30.1）
- Windows 自带 PowerShell 5.1 即可
- `ripgrep`、`fd`：LazyVim 的搜索会用到
- [pandoc](https://pandoc.org/)（`winget install JohnMacFarlane.Pandoc`）：Markdown 预览/导出要用
- [mermaid-cli](https://github.com/mermaid-js/mermaid-cli)（Arch：`sudo pacman -S mermaid-cli`，
  其它平台 `npm install -g @mermaid-js/mermaid-cli`）：Mermaid 代码块渲染要用
- `lazygit`：Emacs 的 `C-c g` 调它当 git 界面
- [leaf](https://leaf.rivolink.mg/docs/installation/)（`cargo install leaf`）：终端 markdown 查看器。
  不在自动安装列表里——没装时安装脚本只把配置链好，并给一条提示

## License

Apache-2.0，见 [LICENSE](LICENSE)。
