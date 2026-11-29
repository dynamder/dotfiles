# nvim

这是实际使用的 Neovim 配置，由仓库根目录的 `install.sh` / `install.ps1`
链接到 Neovim 的配置目录。安装与同步说明见 [仓库 README](../README.md)。

- `lua/config/` — 选项、快捷键、自动命令、lazy.nvim 启动配置
- `lua/plugins/` — 插件与主题（`colorscheme.lua` 是实际生效的配置，`example.lua` 是模板，不加载）
- `lua/plugins/dsh.lua` + `lua/dsh_tui.lua` — 在 nvim 右侧栏跑 dsh-TUI（`dst`），并把
  buffer 送进它的输入框：`<leader>ac` 打开/切回并连接 dst，`<leader>ab` 发送当前 buffer（只追加
  不提交）、`<leader>aB` 带 buffer 引用提问、`<leader>ap` 直接输入 prompt。没有匹配当前 cwd 的
  会话时会先自动打开 dst；自己开的 dst 会被记住 sessionId，发送始终命中右侧栏那个，不会因为
  外部还有同 cwd 的 dst 而弹选择器。CodeCompanion chat 改到 `<leader>aC`。
- `lazy-lock.json` — 插件版本锁定，请随提交一起更新
- `lazyvim.json` — 已启用的 LazyVim extras
