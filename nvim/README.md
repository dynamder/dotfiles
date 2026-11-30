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
- `lua/dsh/inline_reply.lua` + `lua/dsh/inline/` — CodeCompanion inline 回复的 buffer 内渲染。
  `inline_reply.lua` 只管条目/事件，`inline/card.lua`、`inline/ansi.lua`、`inline/render.lua`、
  `inline/mascot.lua` 分别负责卡片、ANSI、leaf/pandoc 渲染和鲸鱼娘。默认在可见且离光标最近的
  回复块左侧画鲸鱼娘（独立浮窗，长回复滚动时跟着可见区域走）：等待时只露出一截会摇的鲸鱼尾巴，
  完成后换成 15 行全身鲸鱼，播 `happy` → `idle`，不再做纵向压缩；卡片左侧预留固定栏位，所以
  切换鲸鱼或滚动时不会改变卡片高度。用 `:DSHInlineMascot` 开关；要默认关闭就设
  `vim.g.dsh_inline_reply_mascot = "none"`。
  卡片可折叠：`<leader>af`（或 `:DSHInlineReplyFold`）把光标最近的回复收成两行摘要，
  `<leader>aF`（`:DSHInlineReplyFoldAll`）一次折叠/展开全部。折叠后不预留鲸鱼栏、不显示任何动画，
  内容仍是同一份，展开即恢复（等待中的请求也可以先折叠）。
  等待中按 `<leader>ax`（或 `:DSHInlineReplyClear*`）清除时，会先通过 ACP 给 DSH 发
  `session/cancel` 真正停掉这一轮，而不是只把已经生成的内容丢掉。同一时刻开新请求也会先取消上一个。
  窗口窄于约 55 列时自动退回纯文字卡片。鲸鱼娘帧来自 dsh-tui 的 `assets/whaleGirl`（MIT），
  由 `whale_girl_frames.lua` 内嵌。
- `lazy-lock.json` — 插件版本锁定，请随提交一起更新
- `lazyvim.json` — 已启用的 LazyVim extras

## 已知问题

- 长 inline 回复/表格使用 `virt_lines`。Neovim 的滚动按 buffer line 走，虚拟块会整块跳走，无法像普通文本一样逐行滚动；`smoothscroll` 也无效。短内容不受影响，长表格目前只能一次性看当前可见部分。
