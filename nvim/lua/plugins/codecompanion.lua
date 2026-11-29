-- CodeCompanion 只做前端：loop、工具、上下文全在 dsh --profile acp 里。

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

-- 原生 harness 接口 ---------------------------------------------------------
-- dsh-tui 目前与 alpha 版不兼容，所以默认不启用。等兼容后，二选一：
--   1. 设置 vim.g.dsh_native_harness = { "dsh", "--profile", "tui" }
--   2. 直接改下面的 native_harness_command()，让它返回 argv
-- `dsh` 不在 PATH 时用 checkout 的入口：
--   vim.g.dsh_native_harness = {
--     "node",
--     vim.fs.joinpath(vim.env.HOME, "deepseek-harness", "apps", "cli", "lib", "bin.js"),
--     "--profile", "tui",
--   }
-- 设置后 <leader>ac / :DSHNativeHarness 会开一个 terminal split；
-- 没设置就回退到 CodeCompanion chat。
local native_harness_warned = false

local function native_harness_command()
  local configured = vim.g.dsh_native_harness
  if type(configured) == "table" and #configured > 0 then
    return configured
  end
  if type(configured) == "string" and configured ~= "" then
    return vim.split(configured, "%s+", { trimempty = true })
  end
  return nil
end

local function open_native_harness()
  local native = native_harness_command()
  if not native then
    if not native_harness_warned then
      native_harness_warned = true
      vim.notify(
        "[codecompanion] dsh-tui 当前 alpha 版不兼容，先用 CodeCompanion chat；"
          .. "设置 vim.g.dsh_native_harness 后切到原生 harness",
        vim.log.levels.WARN
      )
    end
    return false
  end
  local ok, err = pcall(function()
    vim.cmd("botright split")
    vim.fn.termopen(native, { cwd = vim.fn.getcwd() })
    vim.cmd("startinsert")
  end)
  if not ok then
    vim.notify("[codecompanion] 启动原生 harness 失败: " .. tostring(err), vim.log.levels.ERROR)
    return false
  end
  return true
end

local function open_chat()
  require("lazy").load({ plugins = { "codecompanion.nvim" } })
  vim.cmd("CodeCompanionChat Toggle")
end

vim.api.nvim_create_user_command("DSHNativeHarness", function()
  if not open_native_harness() then
    open_chat()
  end
end, { desc = "Open the native DSH harness, or CodeCompanion chat when unavailable", force = true })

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
        "<leader>ac",
        function()
          if not open_native_harness() then
            open_chat()
          end
        end,
        mode = "n",
        desc = "Chat (native DSH harness if configured)",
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
