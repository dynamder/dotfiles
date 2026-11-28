# dsh — DeepSeek Harness 配置（Windows + Linux 双机共享）

`~/.dsh` 里**只有配置**纳入本仓库；会话、附件、缓存、运行时和凭据全部留在本机。

## 共享什么、不共享什么

| 纳管 | 目标 | 类型 |
| --- | --- | --- |
| `cordis.patch.yml` | `~/.dsh/cordis.patch.yml` | 文件软链（DSH 从不写它） |
| `profiles/<name>/` | `~/.dsh/profiles/<name>/` | 目录 junction / symlink |
| `skills/` | `~/.dsh/skills/` | 目录 junction / symlink |
| `AGENTS.md` + `AGENTS.<平台>.md` | `~/.dsh/AGENTS.md` | 安装时**合成**生成 |
| `win32/dsh-brush-local/` | `~/.dsh/profiles/node_modules/dsh-brush-local/` | 仅 Windows，目录 junction |

| 永不纳管 | 原因 |
| --- | --- |
| `.credentials.yaml`、`.anonymous-user-id` | 凭据与机器标识 |
| `sessions/`、`attachments/`、`cache/`、`storages/`、`dsh-runtimes/` | 运行状态，合计 >1 GB |
| `profiles/*/node_modules/`、`profiles/node_modules/`、`.plugin-manager/` | 每台机器自己装 |
| `profiles/*/*.bak-*` | 安装/恢复备份 |
| `skills/impeccable/scripts/bin/` | 20 MB 平台二进制，首次运行自动下载 |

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

## 验证

```bash
# 组合结果（不会挂载插件）
DSH_HOME=/path/to/test-home dsh --profile web --dump-config
```

检查点：

1. `brush-local` 之前的行是否带 `disabled: !!js process.platform !== 'win32'`；
2. 没有 “patch 未匹配到条目” 的 stderr 告警（说明 Linux 上引用的都是存在的行）；
3. 启动后 shell 工具可用：Windows 走 brush，Linux 走 `bash-sandbox`；
4. 在设置页改一个值，`git status` 里只应出现预期 entry 的改动，且 profile 目录
   仍然是 junction（Windows：`Get-Item <path> | Select LinkType,Target`）。

## 升级 DSH 时的注意事项

home 层的 `preset-standard` / `preset-ptc` / `preset-cordis` / `preset-godot`
是**整段重述**（补丁按行 id 替换整个 config，不做深合并）。当前对齐的是
`@deepseek-ai/dsh-* 0.2.0-rc.2`。升级 DSH 后：

1. 对比新版本 `@deepseek-ai/dsh-web-app/presets/*.patch.yml` 与这里的声明；
2. 差异按需搬回来（尤其是新增/改名的 tool 行）；
3. 两台机器一起升级，再各自跑一次 `--dump-config`。

## 已知取舍

- **界面偏好不跨机同步**：设置页只写各自 profile，模型/主题/chat 偏好在
  Windows 与 Linux 上各存一份。想同步就手动把两边 patch 对齐。
- **home 层的行在设置页里不可编辑**：预设与委托策略以仓库为准；要改就改
  `dsh/cordis.patch.yml` 并提交。
- **`profiles/*/node_modules` 落在仓库目录里**（已被 `.gitignore` 忽略）；
  `git clean -xdf` 之后需要重跑 `dsh plugin --profile ... install`。
