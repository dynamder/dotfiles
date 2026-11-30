# leaf

[leaf](https://leaf.rivolink.mg/) 是终端里的 markdown 查看器（Rust TUI）。这个目录
只放它的配置，安装脚本会把整个目录链到 leaf 自己解析的配置目录：

| 系统 | leaf 配置目录 |
| --- | --- |
| Windows | `%APPDATA%\leaf` |
| Linux / macOS | `${XDG_CONFIG_HOME:-~/.config}/leaf` |

## 主题

`themes/` 里的三套主题逐键按 [Rosé Pine 调色板](https://rosepinetheme.com/palette/)
手写，结构见 [leaf 主题文档](https://leaf.rivolink.mg/docs/features/themes/)：

| 文件 | 变体 | 语法高亮（代码块） |
| --- | --- | --- |
| `themes/rose-pine.toml` | 主变体（暗） | `base16-mocha.dark` |
| `themes/rose-pine-moon.toml` | Moon（暗，偏蓝紫） | `base16-mocha.dark` |
| `themes/rose-pine-dawn.toml` | Dawn（亮） | `InspiredGitHub` |

- `config.toml` 里默认写的是**配置文件相对路径**：
  `theme = "themes/rose-pine.toml"`。leaf 1.28 还不支持按裸名字去 `themes/` 目录里
  找主题（`theme = "rose-pine"` 会报 `Unknown theme`），相对路径在 1.28 和 1.29 上
  都成立。
- 换变体就改这一行：`themes/rose-pine-moon.toml` 或 `themes/rose-pine-dawn.toml`。
  从 leaf 1.29 起还可以直接写 `theme = "rose-pine-moon"`，并在 leaf 里按 `Shift+T`
  预览、切换。
- 三套主题都覆盖了 `[ui]` / `[markdown]` / `[diff]` 的全部键，不依赖 `base` 的兜底值。
  `[diff]` 段（diff 视图的增删底色）只在 leaf ≥ 1.29 生效；1.28 的结构里还没有 diff，
  会被静默忽略，markdown 部分不受影响。
- 色彩分配和 `emacs/themes/rose-pine-common.el` 里的 markdown 脸面保持一致：h1 iris /
  h2 foam / h3 rose / h4 gold、bold 只加粗不改色、行内代码 foam 配 overlay 底色、
  链接 iris、引用 subtle，所以同一份文档在 Emacs 和 leaf 里观感一致。
- 调色板里没有的颜色（搜索高亮、diff 行底色、Dawn 的深色强调色）是手调混色，在文件里
  以 `# derived` 标注；其余都是调色板原值。
- 正文和强调色按 WCAG AA（≥ 4.5:1）筛过；`muted` 只用在 gutter、分隔线这类装饰位置。

## 代码块颜色：改不了，只能挑

代码块里的 token 颜色**不由主题 TOML 决定**。leaf 在 `src/main.rs` 里写死
`let ts = ThemeSet::load_defaults();`，`syntax` 只是一个查表用的名字，只能从 syntect 自带的
7 个主题里选：

```
base16-ocean.dark   base16-ocean.light   base16-eighties.dark
base16-mocha.dark   InspiredGitHub       Solarized (dark)   Solarized (light)
```

这 7 个没有一个按 Rosé Pine 的语义分色。Rosé Pine 的官方 TextMate 映射
（[VS Code 移植](https://github.com/rose-pine/vscode)）是：关键字 **pine 青**、类型名
**foam/rose**、变量 **text 淡紫白**、字符串 **gold**；而 base16 系一律是「关键字紫、变量红」——
所以不管选哪个，代码块都不会和页面的 Rosé Pine 配色完全同调。

实测（把同一段 Rust 渲染出来，逐色算它与 Rosé Pine 调色板的最小 ΔE）之后的取舍：

- **主 / Moon 用 `base16-mocha.dark`**：三个暗色内置主题里它的平均色差最小
  （mocha 17.1 / ocean 18.0 / eighties 20.9），饱和度也最低——关键字是灰紫（靠近 iris）、
  变量是脏粉（靠近 love/rose）、字符串是橄榄金（靠近 gold）。它只是「错得最接近」，
  不是对，代价是注释偏棕、正文偏暖。
- **Dawn 用 `InspiredGitHub`**：浅色底上必须优先保可读性。原来的 `base16-ocean.light` 在
  `#faf4ed` 上字符串只有 1.9:1、注释 2.1:1，基本看不见；`InspiredGitHub` 是正文 11.7:1、
  字符串 9.7:1、关键字 6.5:1。

想真正对齐，只有等上游 [issue #284](https://github.com/RivoLink/leaf/issues/284)（支持外部
`.tmTheme`，作者已 assign 但还没实现）。落地后把 `syntax` 换成一份 Rosé Pine
`.tmTheme` 即可，三套主题文件都只改这一行。

## 运行时文件

leaf 会把**文件历史**写到 `config.toml` 旁边的 `history.toml`。因为配置目录是指向本仓库
的链接，这个文件会落在 `leaf/history.toml`，已经在 `.gitignore` 里排除。
