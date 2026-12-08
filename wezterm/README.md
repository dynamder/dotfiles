# WezTerm 配置（现代化，参照 Alacritty）

这是 WezTerm 的配置源。安装脚本把它链接到 WezTerm 默认的配置目录：

```
%USERPROFILE%\.config\wezterm   ──(junction)──▶   <dotfiles>\wezterm
```

（Linux / macOS 上是 `${XDG_CONFIG_HOME:-~/.config}/wezterm` 的软链接。）

| 文件 | 作用 |
| --- | --- |
| `wezterm.lua` | 主配置：字体、窗口、标签栏、按键、默认 shell |
| `theme.lua` | 读取 Alacritty 的 `.toml` 主题并转换成 WezTerm 配色（Rosé Pine 是默认值和回退值，任何主题名都能用） |

`bar.wezterm` 是外部插件，不在这个目录里；它由 WezTerm 的插件管理器首次运行时 clone 到
`%APPDATA%\wezterm\plugins`（Linux / macOS 是 `$XDG_DATA_HOME/wezterm/plugins`）。

改完任意文件后按 **Ctrl+Shift+R** 即可重载，不必重启。

## 与 Alacritty 的对应关系

| Alacritty | WezTerm | 值 |
| --- | --- | --- |
| `font.normal.family` = Maple Mono NL NF CN | `config.font` | 同款，另加 emoji/罕见 CJK 回退 |
| `font.size` = 12 | `config.font_size` | `12.0` |
| `window.dimensions` 138×35 | `initial_cols` / `initial_rows` | 138 × 35 |
| `window.opacity` = 0.98 | `window_background_opacity` | `0.95`（Acrylic 背景需要 < 1.0，故意偏离 Alacritty） |
| `window.padding` 5×5 | `window_padding` | 12 × 10（更透气） |
| `terminal.shell` = nu | `default_prog` | `C:\Program Files\nu\bin\nu.exe` |
| `import = ...rose-pine.toml` | `THEME = 'rose-pine'` | 直接读同一个 toml 文件 |

**换主题**：把 `wezterm.lua` 里的 `local THEME = 'rose-pine'` 改成
`C:\Users\atomt\AppData\Roaming\alacritty\themes\themes\` 下任意文件名即可，
例如 `catppuccin_mocha`、`tokyo_night`、`gruvbox_dark`。找不到文件时自动回退到 Rosé Pine。

## 默认 shell：nushell

```lua
config.default_prog = { [[C:\Program Files\nu\bin\nu.exe]] }
```

只影响**新开的**窗口/pane，已经跑着的 shell 不变。nu 自己读
`%APPDATA%\nushell\config.nu`，没有 bash 那种 `-l` 登录 shell 的说法。

> **为什么中间换过 brush？** 旧版 stable WezTerm（20240203）在用 nushell 时，
> 每敲一个字符整屏就往上滚一行（提示符不断往下漂）。那是 WezTerm 处理
> OSC 133 语义提示符区的 bug（nushell [issue #5585](https://github.com/nushell/nushell/issues/5585)），
> 不是配置问题。当时临时把默认 shell 换成 brush 绕开；现在 nightly
> `20261129` 已修复，于是换回 nu，并保留 OSC 133（语义区、Ctrl+Shift+↑/↓
> 跳命令等）。如果哪天又退回 stable，要么别用 nu，要么在 nushell 里
> `$env.config.shell_integration.osc133 = false`。

## 外观（2026-12 的"嘉豪"版）

- **WebGpu 前端**：`front_end = 'WebGpu'`，nightly 上标签栏、光标动画更顺。驱动出问题时
  把这一行删掉（或改成 `'OpenGl'`）即可回退；改完要**完全退出** WezTerm 再启动，重载配置不生效。
- **Win11 亚克力**：`win32_system_backdrop = 'Acrylic'` + `window_background_opacity = 0.95`。
  窗口会模糊背后的内容（Mica 只取壁纸、Tabbed 跟标签色，换个字符串就能试）；不透明度必须
  小于 1.0 才看得出来，所以从 Alacritty 的 0.98 降到了 0.95。
- **顶部状态栏**：`bar.wezterm` 插件接管标签栏 —— 复古条 + 左边 workspace/前台进程、
  右边 cwd/用户名/主机/时钟；活动标签不铺底色（LazyVim 那种），只把文字提到前景色，
  非活动标签压到 bright-black，不再是一大块高饱和色。
  代价是**放弃原生 fancy 标签栏**（插件会强制 `use_fancy_tab_bar = false` 并把栏放到顶部）；
  想换回原生样式，把 `wezterm.lua` 末尾那段 `bar.wezterm` 删掉即可。
- **状态栏背景**：bar.wezterm 把 `tab_bar.background` 写死成 `transparent`，在 Acrylic 窗口上会直接
  透出模糊后的桌面（浅色壁纸看起来就是一条白条）。`wezterm.lua` 末尾把它改回主题背景色
  `pal.bg`（`#191724`），并用 `window-config-reloaded` + `update-status` 双保险，防止插件的
  重载逻辑又把它盖回去。
- **不要用 `transparent`**：在这个标签栏里，transparent 的单元格不会透出 bar 背景，而是
  露出窗口表面（实测 `#D5CFD7`/`#DCD8DD` 的浅紫白），所以 active / inactive / hover /
  new_tab 四种状态全部显式写实色（`background` 关键字或 `pal.*`）。
- **窗口按钮**：retro 标签栏里的集成按钮（最小化/最大化/关闭）**继承 `new_tab` 的颜色**，
  所以 `new_tab_bg`/`new_tab_fg` 必须显式给成主题色；留 `transparent` 就会露出窗口底色，
  看起来就是右侧一块发白的方块。
- **松紧度**：`window_frame.font_size = 13.0` 把整条 bar 拔高一点，bar 的 `padding` 给每个
  标签左右各留 1/3 格，`max_width` 放到 40，标题不会被切得太早。
- **行距**：`line_height = 1.05`，比默认松一点。

> `bar.wezterm` 不在仓库里：第一次启动时插件管理器会把它 clone 到
> `%APPDATA%\wezterm\plugins\...`，需要联网；之后离线可用。
> 更新用 `wezterm.plugin.update_all()`。配置里包了 `pcall`，拉取失败只会退回原生标签栏，不会让终端起不来。

## 其他现代化

- **窗口按钮内置**：`INTEGRATED_BUTTONS|RESIZE`，没有老式标题栏，按钮画在标签栏右侧；
  按住 Ctrl+Shift 拖动窗口即可移动（默认绑定）。
- **配色**：整套 Rosé Pine 来自 Alacritty 主题文件；标签栏、窗框、pane 分隔线、
  scrollbar 等都从该调色板推导（`blend()` 混色），换主题后整体仍然协调。
- **字体回退**：Maple Mono NL NF CN（自带 Nerd 图标和汉字） → Symbols Nerd Font Mono
  → Microsoft YaHei → Noto Sans SC → Segoe UI Emoji（emoji 和罕见的 CJK 字符都不会变方框）。
- **细光标**：`BlinkingBar` + `cursor_thickness = '2px'`；无滚动条；非活动 pane 变暗。
- **图片**：`enable_kitty_graphics = true`，配合 `wezterm imgcat 图片.png`、
  yazi/viu 等可直接看图（这正是换掉 Alacritty 的原因）。
- 关闭窗口不再弹确认、关闭更新检查、`max_fps = 120`。

## 高亮（highlight）相关

| 功能 | WezTerm | 配色来源 |
| --- | --- | --- |
| Quick Select（Alacritty 的 hints） | Ctrl+Shift+Space | 标签用主题强调色 `#ebbcba` 药丸，匹配文本用主题 `hints.start` |
| 搜索高亮 / 复制模式 | Ctrl+Shift+F、Ctrl+Shift+X | 主题的 `search.focused_match` / `search.matches` |
| 鼠标选中 | 拖动选择 | 主题的 `selection` |
| URL 悬停 | 默认行为 | `hyperlink_rules`（可点、可 Ctrl+点击打开） |

`quick_select_patterns` 里额外加了「Windows/相对路径」和「git 短 hash」两条规则，
所以 `C:\Users\...\wezterm.lua`、`./src/main.rs`、`a1b2c3d` 都能一键选中复制。

## 关于"光标拖尾 / 发光"shader

结论：**现在的 WezTerm 我无法用 shader 做这个效果**，不是配置写法问题。

- WezTerm 没有对外暴露的自定义 shader 接口。运行中的 nightly
  （`20261129`）里 GPU 着色器是编译进二进制的，配置项列表
  （[官方 Config Options](https://wezterm.org/config/lua/config/index.html)）
  里也没有 `custom_shaders` / `shader_path` 之类。
- 社区两个相关 PR 都还**没合并**：
  - [#7649](https://github.com/wezterm/wezterm/pull/7649) 加 WebGPU 后处理
    shader 管线（`custom_shaders`），state: open；
  - [#7420](https://github.com/wezterm/wezterm/pull/7420) 内置光标拖尾
    （kitty 风格 `cursor_trail`），draft。
- 而且 #7649 的后处理 uniform 只有 `resolution / time / time_delta / frame`，
  **不带光标位置**，所以就算用上它，一个后处理 shader 也拿不到光标坐标，
  做不出"跟着光标走的拖尾"。

想要这个效果，现实路径只有：

1. **等官方合并**（订阅上面两个 PR），之后在 `wezterm.lua` 里加几行即可；
2. **自己编译带补丁的 WezTerm**（在 draft PR 分支上构建）——要完整
   Rust/MSVC 工具链和 crates.io 网络，属于非官方构建；
3. **换支持该效果的终端**：Ghostty 有自定义 GLSL/WGSL shader（uniform 里带
   光标位置，社区有现成光标特效），kitty 有原生 `cursor_trail`。

如果以后 WezTerm 真支持了，把 shader 放进本目录（例如 `shaders/cursor-trail.wgsl`），
再用 `custom_shaders = { 'shaders/cursor-trail.wgsl' }` 挂上即可——现在写这个文件
只会是一个不会被任何人加载的死文件，所以没有放进来。

## 常用快捷键（默认 + 本配置新增）

- Ctrl+Shift+T 新标签，Ctrl+Shift+W 关标签，Ctrl+Tab 切换标签
- **Ctrl+Shift+D 上下分屏，Ctrl+Shift+E 左右分屏**（新增）
- Ctrl+Shift+方向键 切换 pane，Ctrl+Shift+Alt+方向键 调整 pane 大小
- **Ctrl+Shift+Z 当前 pane 最大化**（新增）
- Ctrl+Shift+P 命令面板，Ctrl+Shift+Space Quick Select，Ctrl+Shift+F 搜索
- Ctrl+Shift+C / V 复制 / 粘贴，Ctrl+Shift+X 复制模式，Ctrl+Shift+R 重载配置
- Ctrl+= / Ctrl+- / Ctrl+0 字号，F11 全屏
