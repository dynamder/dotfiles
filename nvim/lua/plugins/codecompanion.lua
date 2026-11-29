-- CodeCompanion 只做前端：loop、工具、上下文全在 dsh --profile acp 里。

local api = vim.api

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

-- inline 回复改成只读分屏：在代码窗口上方开一个真实窗口，长回答可滚动，
-- 代码 buffer 本身不改。想要在下方就设 vim.g.dsh_inline_reply_layout = "below"。
local inline_reply = { win = nil, buf = nil }

local function close_inline_reply()
  local win = inline_reply.win
  inline_reply.win = nil
  inline_reply.buf = nil
  if win and api.nvim_win_is_valid(win) then
    pcall(api.nvim_win_close, win, true)
  end
end

local function show_inline_reply(opts)
  local lines = vim.split(opts.reply, "\n", { plain = true })
  if #lines > 0 and lines[#lines] == "" then
    table.remove(lines)
  end
  if #lines == 0 then
    lines = { "" }
  end

  close_inline_reply()
  local previous_win = api.nvim_get_current_win()
  local max_height = math.max(3, math.floor(vim.o.lines * 0.4))
  local height = math.max(3, math.min(#lines, max_height))

  local inline_reply_layout = vim.g.dsh_inline_reply_layout or "above"
  vim.cmd(inline_reply_layout == "below" and "belowright split" or "aboveleft split")
  local win = api.nvim_get_current_win()

  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].swapfile = false
  vim.bo[buf].buflisted = false
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].filetype = "markdown"
  vim.bo[buf].modifiable = false
  vim.bo[buf].readonly = true
  vim.bo[buf].modified = false

  api.nvim_win_set_buf(win, buf)
  api.nvim_win_set_height(win, height)
  vim.wo[win].winfixheight = true
  vim.wo[win].number = false
  vim.wo[win].relativenumber = false
  vim.wo[win].signcolumn = "no"
  vim.wo[win].foldcolumn = "0"
  vim.wo[win].wrap = true
  vim.wo[win].linebreak = true
  vim.wo[win].spell = false
  vim.wo[win].conceallevel = 2

  local label = opts.adapter and (opts.adapter.formatted_name or opts.adapter.name) or "DSH"
  vim.wo[win].winbar = " " .. label .. "  ·  q 关闭"

  local function close()
    close_inline_reply()
    if api.nvim_win_is_valid(previous_win) then
      api.nvim_set_current_win(previous_win)
    end
  end

  vim.keymap.set("n", "q", close, { buffer = buf, nowait = true, silent = true, desc = "Close inline reply" })
  vim.keymap.set("n", "<Esc>", close, { buffer = buf, nowait = true, silent = true, desc = "Close inline reply" })
  api.nvim_create_autocmd("WinClosed", {
    pattern = tostring(win),
    once = true,
    callback = function()
      if inline_reply.win == win then
        inline_reply.win = nil
        inline_reply.buf = nil
      end
    end,
  })

  inline_reply.win = win
  inline_reply.buf = buf
  api.nvim_set_current_win(win)
end

local function install_inline_reply()
  local ok, ui = pcall(require, "codecompanion.interactions.inline.ui")
  if ok then
    ui.show_reply = function(opts)
      show_inline_reply(opts)
    end
  end
end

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
      install_inline_reply()
    end,
  },
}
