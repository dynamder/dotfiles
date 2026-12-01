# dsh — DeepSeek Harness 配置（Windows + Linux 双机共享）

`~/.dsh` 里**只有配置**纳入本仓库；会话、附件、缓存、运行时和凭据全部留在本机。

## 共享什么、不共享什么

| 纳管 | 目标 | 类型 |
| --- | --- | --- |
| `cordis.patch.yml` | `~/.dsh/cordis.patch.yml` | 文件软链（DSH 从不写它） |
| `profiles/<name>/` | `~/.dsh/profiles/<name>/` | 目录 junction / symlink |
| `skills/` | `~/.dsh/skills/` | 目录 junction / symlink |
| `AGENTS.md` + `AGENTS.<平台>.md` | `~/.dsh/AGENTS.md` | 安装时**合成**生成 |
| `win32/dsh-brush-local/` | `~/.dsh/profiles/<每个 profile>/node_modules/dsh-brush-local/` | 仅 Windows，目录 junction；必须落在**每个活动 profile** 的 node_modules 里（dsh 0.2.2 的 router 只扫描活动 profile） |

| 永不纳管 | 原因 |
| --- | --- |
| `.credentials.yaml`、`.anonymous-user-id` | 凭据与机器标识 |
| `sessions/`、`attachments/`、`cache/`、`storages/`、`dsh-runtimes/` | 运行状态，合计 >1 GB |
| `profiles/*/node_modules/`、`profiles/node_modules/`、`.plugin-manager/` | 每台机器自己装 |
| `profiles/*/*.bak-*` | 安装/恢复备份 |
| `skills/impeccable/scripts/bin/` | 20 MB 平台二进制，首次运行自动下载 |

Windows 上的 profile 目录链接按**仓库与 live 两侧的 profile 目录**枚举：仓库里有的
profile（`desktop` / `web` / `acp` / `headless` / `tui` / `dsh-tui`）都会被链接；
live 有、仓库没有的（DSH 自建的 `rescue`、自定义名字）只告警并跳过，不会被自动
写进仓库。之后新建 profile 需要重跑一次
`.\scripts\ps\dsh.ps1 -RepoRoot . -DshHome "$HOME\.dsh"`，否则该 profile 的 brush
行会导入失败（`dsh-brush-local` 的链接会覆盖所有 live profile，包括 `rescue`）。
Linux 端所有 profile 都不建这个链接（`brush-local` 行在非 Windows 上被 `!!js` 门控禁用）。

## 两层补丁：谁能写、谁优先

DSH 的组合顺序是 **bundle 层 → profile 的 `cordis.patch.yml` → home 的 `cordis.patch.yml`**，
home 层优先级最高，但**设置页只写 profile 层**。

| 层 | 本仓库文件 | 内容 | 设置页能改吗 |
| --- | --- | --- | --- |
| home | `cordis.patch.yml` | 跨平台策略：预设整段覆盖、子代理深度、shell 车道（Windows brush，带平台门控） | 不能，改了会被 home 层覆盖 |
| Windows profile | `profiles/desktop/cordis.patch.yml` | 界面偏好、默认模型（`deepseek-account`）、`dsh-ops` 组件开关 | 能 |
| Linux profile | `profiles/web/cordis.patch.yml` | 界面偏好、默认模型（`deepseek-official` + API key） | 能 |

结论：**策略放 home，偏好放 profile**。界面偏好因此按平台各存一份，不跨机同步；
策略（预设、委托深度、shell 车道）两台机器完全一致。

> **dsh-TUI 的 preset 席位**：TUI 的 standard / ptc / cordis 不是 Loader 里的
> `preset-*` 行——它在进程内用 `registerBundledPresets()` 把
> `@deepseek-ai/dsh-web-app/presets/*.patch.yml` 读成数据注册。home 层
> `- id: preset-standard` 这种“按 id 整段覆盖”因此没有目标。所以
> `profiles/dsh-tui/cordis.patch.yml` 只做一件事：给 standard / ptc / cordis
> 各 `insert` 一个同 id 的空声明（“席位”）。TUI 看到该 id 已声明就跳过内建
> 定义，随后 home 层整段替换 config —— 工具/预设策略仍然只在 home 层写一份，
> dst 与 desktop/web 完全一致。席位是空壳：home 层缺失时 preset 会没有工具
> （刻意的失败可见，不会静默回退到随包默认值）。

## 两个平台怎么分工

| | Windows | Linux |
| --- | --- | --- |
| 启动方式 | Electron 桌面端 | `dsh web` |
| 使用的 profile | `desktop` | `web` |
| shell provider | brush（`dsh-brush-local`，`C:\...\.cargo\bin\brush.exe`） | 发行版自带 `bash-sandbox` |
| 模型接入 | DeepSeek 账号登录 | API key（`DEEPSEEK_API_KEY` 或 `~/.dsh/.credentials.yaml`，**不入仓**） |
| `dsh-ops` | 安装（win32-only 包） | **不装** |
| `dsh-brush-local` | 安装 | **不装** |

### Linux 上 Windows 配置是怎么被排除的

- `pwsh-sandbox` / `tool-pwsh` 的 `disabled: true` 在 Linux 上是**等价无操作**：
  发行版 `dsh-base` 本来就在非 Windows 上禁用它们。
- 只有 `brush-local` 需要显式门控：
  `disabled: !!js process.platform !== 'win32'`。它指向 Windows 可执行文件，
  且 `dsh-brush-local` 包在 Linux 上根本不安装。
- `dsh-ops` 是 `os: ["win32"]` 的包，只出现在 `profiles/desktop/` 的 bundles 与
  patch 里；Linux 的 `web` profile 没有这些行，不会出现“patch 未匹配”的告警。

## 安装

```powershell
# Windows
.\install.ps1 -DryRun            # 先看会做什么
.\install.ps1                    # -NoDeps -NoPlugins 可跳过 nvim/emacs 部分
```

```bash
# Linux
./install.sh --dry-run
./install.sh
```

参数（两侧一致）：

| PowerShell | bash | 作用 |
| --- | --- | --- |
| `-DshHome DIR` | `--dsh-home DIR` | 覆盖 dsh home（默认 `$DSH_HOME` 或 `~/.dsh`），测试用 |
| `-NoDsh` | `--no-dsh` | 跳过 dsh 段 |
| `-DshNoInstall` | `--dsh-no-install` | 只建链接，不跑 `dsh plugin ... install` |

安装后 `AGENTS.md` 是**生成文件**（共享段 + 平台段），不要直接改它。

## 为什么 profile 目录是整目录链接

DSH 的设置页用 `writeFileAtomic` 落盘（临时文件 + `rename`），而 rename 会
**替换掉符号链接本身**，不会写穿到仓库。所以不能只给
`profiles/<name>/cordis.patch.yml` 建文件软链，必须把整个 profile 目录
junction 进仓库——这样 patch 在仓库里本来就是普通文件，设置页怎么写都还在
git 里。

home 的 `cordis.patch.yml` 反过来可以文件软链：设置页从不写 home 层
（`dsh-config-editor`：「Home patches ... are not write targets」）。

## 安装第三方插件被兼容性审计拒绝

如果 `~/.dsh/profiles/node_modules` 是旧运行时（0.1.x / 0.2.0）留下的共享软链场，
Node 的解析会从活动 profile 一路回退到它。dsh 的安装后审计会据此读到旧版
`@deepseek-ai/dsh-*` 包（例如 `dsh-agent-presets@0.1.6-alpha.1`、
`dsh-code-runtime-worker-thread@0.1.5-rc.2`），并以「与当前 runtime 不兼容」拒绝整次
`dsh plugin ... add`，还会回滚 package.json / lock / node_modules。

处理：把该共享目录改名或删除后重试。当前 runtime 只用安装表 + 活动 profile 自己的
`node_modules` 解析插件，共享根是历史残留。

## Windows 上的 dsh-TUI（第三方 TUI）

> 两个目录不要混：`dsh/profiles/tui/` 是旧的 `dsh --profile tui` 试验 profile（只有
> `dsh-base`，没有 TUI bundle）；第三方 TUI 实际用的是 `dsh/profiles/dsh-tui/`。

桌面端自带的 `dsh` 是 Electron 可执行文件（`ELECTRON_RUN_AS_NODE=1`）。它的 Node 模式
在 Windows 上没有可交互 stdin：`process.stdin.isTTY` 为空、`setRawMode` 不存在，所以
`dsh --profile dsh-tui` 即使在 alacritty / Windows Terminal 里也会报 Ink 的
`Raw mode is not supported`；profile 里没装 TUI bundle 时则直接静默挂起（只启动 base）。

TUI 必须由**磁盘上的 Node 版 dsh** 当宿主（TUI 的 host-entry 会进程内挂载 DSH）：

1. `npm install -g @deepseek-ai/dsh@0.2.2-rc.5`（与 TUI 主验证线对齐）；
2. `dsh plugin --profile dsh-tui add @deepseek-harness-tui/dsh-tui@0.20.2`；
3. 用 `dsh-tui.cmd` 启动：把 `%APPDATA%\npm` 放到 PATH 最前，再运行
   `%USERPROFILE%\.dsh\profiles\dsh-tui\node_modules\@deepseek-harness-tui\dsh-tui\bin\dsh-tui.js`。
   本机这个 shim 在 `%APPDATA%\npm\dsh-tui.cmd`（`dst.cmd` 同）。它让 TUI 的
   `findHostDsh` 先看到全局 Node dsh，而不是桌面端的 `.cmd`。

`~/.dsh/profiles/dsh-tui/` 整目录链接到本仓库的 `dsh/profiles/dsh-tui/`：
`package.json`、`pnpm-lock.yaml`、`cordis.patch.yml` 等跟着仓库走，
`node_modules/` 与 `.plugin-manager/` 按 `.gitignore` 留在本机。安装器的
profile 步骤会枚举仓库与 live 两侧的所有 profile，所以 `dsh-tui` 不需要再
加进硬编码列表；live 有、仓库没有的 profile（例如 DSH 自建的 `rescue`）会
被点名跳过，不会被偷偷链接进仓库。

> 也可以直接用 TUI 官方的 Windows 单文件安装器。它自带 Node 运行时和一套 DSH，
> 不读 `~/.dsh/profiles/dsh-tui` 的这套链接，因此**不会跟随 dotfiles**；本机用的是
> 上面的 npm/profile 方式。若改用单文件安装器，需要另外迁移它的配置才能纳入仓库。

**Alacritty / zellij 里方向键变成 `[A` / `[B` 字面文本**：dsh-TUI 0.20.2 在原生 Windows 上无条件
发 `DECSET 9001`（win32-input-mode），而 Alacritty 的 Windows 控制台层、zellij 的终端模拟器和
Neovim `:terminal` 都不提供该输入记录契约；箭头仍是经典 `ESC[A`，被 9001 的拆分/挂起逻辑吃掉
了 ESC。这不是终端配置问题。上游只修了 Neovim（#1624 / PR #1630），Alacritty / zellij 还没进
检测名单。

9001 只有 Windows Terminal / conhost 真正支持，而本机基本不用它们，所以直接全局关掉：

- 本机的 `%APPDATA%\npm\dst.cmd` / `dsh-tui.cmd`（不在仓库里）无条件设置
  `DSH_TUI_DISABLE_WIN32_INPUT_MODE=1`；经 shim 启动的 dst（shell、nvim 右栏）在任何终端里
  都走经典 VT 输入；
- `zellij/config.kdl` 的 `env` 块也设同一个变量，给绕过 shim 直接跑 `node .../dsh-tui.js`
  的情况兜底。`env` 在 pane 创建时生效：改完要新开 pane 或重启 zellij。

代价是 Shift+Enter 不再区分（用 Ctrl+J 换行）。以后如果真要用 Windows Terminal 的
Shift+Enter，把两个 shim 里那两行 `set` 删掉，只保留 zellij 的 `env` 逃生门即可。

## 验证

```bash
# 组合结果（不会挂载插件）
DSH_HOME=/path/to/test-home dsh --profile web --dump-config
```

检查点：

1. `brush-local` 之前的行是否带 `disabled: !!js process.platform !== 'win32'`；
2. 没有 “patch 未匹配到条目” 的 stderr 告警（说明 Linux 上引用的都是存在的行）；
3. 启动后 shell 工具可用：Windows 走 brush，Linux 走 `bash-sandbox`；
4. dst：`dsh --profile dsh-tui --dump-config` 里 `preset-standard` 的
   `tool-bash` 应为启用、`tool-pwsh` 为 `disabled: true`，且没有
   `patch: entry "preset-*" not found`；
5. 在设置页改一个值，`git status` 里只应出现预期 entry 的改动，且 profile 目录
   仍然是 junction（Windows：`Get-Item <path> | Select LinkType,Target`）。

## 升级 DSH 时的注意事项

home 层的 `preset-standard` / `preset-ptc` / `preset-cordis` / `preset-godot`
是**整段重述**（补丁按行 id 替换整个 config，不做深合并）。当前对齐的是
`@deepseek-ai/dsh-* 0.2.2-rc.5`。升级 DSH 后：

1. 对比新版本 `@deepseek-ai/dsh-web-app/presets/*.patch.yml` 与这里的声明；
2. 差异按需搬回来（尤其是新增/改名的 tool 行）。刻意保留的差异：
   `tool-bash` 启用 / `tool-pwsh` 禁用、delegation 的 `maxDepth` /
   `agentOptions` / 关 `tool-workflow`、cordis 的 persona suffix、
   standard/ptc 关 `tool-plugin-manager`；
3. `profiles/dsh-tui` 的席位只认 id，升级时不用动；`dsh --profile dsh-tui
   --dump-config` 不应出现 `patch: entry "preset-*" not found`；
4. 两台机器一起升级，再各自跑一次 `--dump-config`。

## 已知取舍

- **界面偏好不跨机同步**：设置页只写各自 profile，模型/主题/chat 偏好在
  Windows 与 Linux 上各存一份。想同步就手动把两边 patch 对齐。
- **home 层的行在设置页里不可编辑**：预设与委托策略以仓库为准；要改就改
  `dsh/cordis.patch.yml` 并提交。
- **`profiles/*/node_modules` 落在仓库目录里**（已被 `.gitignore` 忽略）；
  `git clean -xdf` 之后需要重跑 `dsh plugin --profile ... install`。
