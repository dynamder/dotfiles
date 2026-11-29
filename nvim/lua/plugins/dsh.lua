-- dsh.nvim：在 Neovim 右侧栏跑 dst（dsh-TUI），把当前 buffer 以 `@file`
-- 送进它的输入框。
--
-- 默认流程是 nvim 自己开 dst：
--   <leader>ac  打开/切回右侧栏里的 dst，并连接它
--   <leader>ab  没有会话就先开 dst，再把当前 buffer 追加进输入框（不提交）
--   <leader>aB  没有会话就先开 dst，再带 @file 引用提问
--   <leader>ap  没有会话就先开 dst，再输入 prompt
-- 自己开的 dst 会被记住 sessionId，即使外部终端还有同 cwd 的会话，发送也只会
-- 走右侧栏这个；没有自己开的会话时才复用外部会话。
--
-- 上游默认键位是 <leader>d{b,a,p}，但 LazyVim 把 <leader>d 用作 debug/profiler，
-- 所以关掉插件的默认键位，统一挂到已有的 <leader>a（AI）组下。
return {
  {
    "lidudutju/dsh.nvim",
    lazy = false,
    init = function()
      vim.g.dsh_opts = {
        default_keymaps = false,
        auto_submit = true,
        prompt_prefix = "",
      }
    end,
    config = function()
      local tui = require("dsh_tui")

      vim.api.nvim_create_user_command("DshTui", function()
        tui.open()
      end, { desc = "Open dsh-TUI (dst) in the right sidebar" })

      vim.keymap.set("n", "<leader>ac", tui.open, { desc = "dsh: open/connect dsh-TUI (dst)" })
      vim.keymap.set("n", "<leader>ab", tui.send_buffer, { desc = "dsh: send buffer to dsh-TUI" })
      vim.keymap.set("n", "<leader>aB", tui.ask_buffer, { desc = "dsh: ask about buffer in dsh-TUI" })
      vim.keymap.set("n", "<leader>ap", tui.ask, { desc = "dsh: prompt dsh-TUI" })
    end,
  },
}
