# Alacritty 配置

`alacritty/` 整目录链到 `%APPDATA%\alacritty`（安装脚本 `install.ps1` 负责建 junction；
Linux/macOS 上链到 `${XDG_CONFIG_HOME:-~/.config}/alacritty`）。Alacritty 只读这几份文件，
目录链接对它是安全的。

## 里有什么

| 文件 | 作用 |
| --- | --- |
| `alacritty.toml` | 窗口 138×35、位置 400,200、0.98 不透明度、5px padding、`shell = "nu"`、12pt 字体 |
| `themes/*.toml` | 从 [alacritty/alacritty-theme](https://github.com/alacritty/alacritty-theme) 收进来的主题（Apache-2.0，见 `themes/LICENSE`） |

## 字体

`Maple Mono NL NF CN` 12pt：

- **NL** 是 Maple Mono 的无连字构建（连字在构建时就删掉，不靠编辑器开关）
- **NF CN** 带 Nerd Font 图标和 2:1 对齐的 CJK 字形，拉丁、图标、中文一套字体搞定

和 `../wezterm/wezterm.lua`、`../zellij/config.kdl` 用的是同一个家族名。注意 scoop 的
`nerd-fonts` bucket 只有带连字的 `Maple-Mono-NF-CN`；这套 NL 版是从官方 v7.9 的
`MapleMonoNL-NF-CN.zip` 装到 `%LOCALAPPDATA%\Microsoft\Windows\Fonts` 的。

## 主题

`alacritty.toml` 里的 `import` 用**相对路径** `themes/rose-pine.toml`（Alacritty 相对当前
配置文件解析），所以仓库/链接放在哪都不用改路径。换主题把这一行改成 `themes/<名字>.toml`；
`../wezterm/theme.lua` 读的是同一批文件，WezTerm 那边 `THEME` 改成同一个名字即可。

## 之前在哪

这套配置原本手写在 `%APPDATA%\alacritty\`，`themes/` 是上游仓库的完整 clone（含 55MB 的
预览图）。收进仓库时只保留 `themes/*.toml` 与 LICENSE，上游的 README/images 没有跟进来。
