-- CodeCompanion 只做前端：loop、工具、上下文全在 dsh --profile acp 里。
-- dst（dsh-TUI）由 lua/dsh_tui.lua 在右侧栏启动，<leader>ac 负责开/切回它。

local function dsh_command()
  if vim.fn.executable("dsh") == 1 then
    return { "dsh", "--profile", "acp" }
  end
  -- 兜底：直接跑 checkout 的 CLI 入口。注意不能 cd 进仓库，
  -- ACP 的 workspace 取的是 nvim 的 cwd。
  local bin = vim.fs.joinpath(vim.env.HOME or "", "deepseek-harness", "apps", "cli", "lib", "bin.js")
  if vim.uv.fs_stat(bin) then
    return { "node", bin, "--profile", "acp" }
  end
end

local command = dsh_command()
if not command then
  vim.notify("[codecompanion] 没找到 dsh，ACP adapter 未注册", vim.log.levels.WARN)
end

local function open_chat()
  require("lazy").load({ plugins = { "codecompanion.nvim" } })
  vim.cmd("CodeCompanionChat Toggle")
end

-- 旧的“原生 harness”入口保留成 dst 的别名；<leader>ac 现在由 dsh_tui 负责。
vim.api.nvim_create_user_command("DSHNativeHarness", function()
  require("dsh_tui").open()
end, { desc = "Open dsh-TUI (dst) in the right sidebar", force = true })

local function acp_adapter(name, label, permission_mode)
  return function()
    local helpers = require("codecompanion.adapters.acp.helpers")
    return {
      name = name,
      formatted_name = label,
      type = "acp",
      roles = { llm = "assistant", user = "user" },
      commands = { default = command },
      env = { DSH_PERMISSION_MODE = permission_mode }, -- 权限边界在 DSH sandbox
      defaults = { mcpServers = {}, timeout = 120000 },
      parameters = {
        protocolVersion = 1,
        clientCapabilities = { fs = { readTextFile = true, writeTextFile = true } },
        clientInfo = { name = "CodeCompanion.nvim", version = "1.0.0" },
      },
      handlers = {
        lifecycle = { setup = function() return true end, auth = function() return true end },
        request = { build_messages = helpers.build_messages },
      },
    }
  end
end

local opts = {}
if command then
  opts.interactions = { inline = { adapter = "dsh" }, chat = { adapter = "dsh" } }
  opts.adapters = {
    acp = {
      dsh = acp_adapter("dsh", "DSH", "workspace-write"),
      dsh_ro = acp_adapter("dsh_ro", "DSH (read-only)", "read-only"),
    },
  }
end

return {
  {
    "olimorris/codecompanion.nvim",
    dependencies = { "nvim-lua/plenary.nvim", "nvim-treesitter/nvim-treesitter" },
    cmd = { "CodeCompanion", "CodeCompanionChat", "CodeCompanionActions" },
    keys = {
      { "<leader>ai", "<cmd>CodeCompanion<cr>", mode = { "n", "x" }, desc = "Inline assist (DSH)" },
      {
        "<leader>aC",
        function()
          open_chat()
        end,
        mode = "n",
        desc = "Chat (CodeCompanion + DSH ACP)",
      },
      { "<leader>aa", "<cmd>CodeCompanionActions<cr>", mode = "n", desc = "DSH actions" },
    },
    opts = opts,
    config = function(_, o)
      require("codecompanion").setup(o)
      require("dsh.inline_reply").setup()
    end,
  },
}
