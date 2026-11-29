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

-- inline 回复：默认在 buffer 内用 virtual lines 显示，不修改 buffer 文本。
-- 代码被虚拟行顶开，回复跟随 buffer 滚动。想换回分屏：
--   vim.g.dsh_inline_reply_layout = "above" / "below"
-- 背景色默认从 colorscheme 的 Normal + Function 混出来；要固定就设
--   vim.g.dsh_inline_reply_bg = "#2d333b"
-- markdown 渲染默认 auto：有 pandoc 就用 `pandoc -t ansi`，再把 ANSI SGR
-- 解析成 Neovim highlight；没有 pandoc 就回退到内置轻量渲染。
--   vim.g.dsh_inline_reply_renderer = "auto" | "pandoc" | "builtin"
-- 虚拟行不能进入、不能 yank，清除用 <leader>ax 或 :DSHInlineReplyClear。
local inline_reply = {
  ns = api.nvim_create_namespace("dsh_inline_reply"),
  anchor = nil, -- { bufnr, line }
  reply = nil,
  label = nil,
  extmark = nil,
  split_win = nil,
  split_buf = nil,
  palette = nil,
  render = nil,
}

local function get_hl(name)
  local h = api.nvim_get_hl(0, { name = name, link = false })
  if h.bg == nil and h.fg == nil then
    h = api.nvim_get_hl(0, { name = name })
  end
  return h
end

local function to_color(value)
  if type(value) == "number" then
    return value
  end
  if type(value) == "string" then
    local hex = value:match("^#(%x%x%x%x%x%x)$")
    if hex then
      return tonumber(hex, 16)
    end
  end
end

local function blend(a, b, ratio)
  local function channel(color, divisor)
    return math.floor(color / divisor) % 256
  end
  local r = math.floor(channel(a, 65536) * (1 - ratio) + channel(b, 65536) * ratio)
  local g = math.floor(channel(a, 256) * (1 - ratio) + channel(b, 256) * ratio)
  local b_ = math.floor(channel(a, 1) * (1 - ratio) + channel(b, 1) * ratio)
  return r * 65536 + g * 256 + b_
end

local function apply_reply_highlights()
  local dark = vim.o.background ~= "light"
  local normal = get_hl("Normal")
  local normal_bg = normal.bg or (dark and 0x1e1e2e or 0xf5f5f5)
  local normal_fg = normal.fg or (dark and 0xd8dee9 or 0x1f2328)
  local accent = get_hl("Function").fg or get_hl("Title").fg or (dark and 0x7aa2f7 or 0x2f5d8a)
  local border = get_hl("Comment").fg or accent
  local code = get_hl("String").fg or border
  local heading = get_hl("Function").fg or accent

  local bg = to_color(vim.g.dsh_inline_reply_bg) or blend(normal_bg, accent, dark and 0.16 or 0.12)

  api.nvim_set_hl(0, "DSHInlineReply", { bg = bg, fg = normal_fg })
  api.nvim_set_hl(0, "DSHInlineReplyBorder", { bg = bg, fg = border })
  api.nvim_set_hl(0, "DSHInlineReplyLabel", { bg = bg, fg = heading, bold = true })
  api.nvim_set_hl(0, "DSHInlineReplyHeading", { bg = bg, fg = heading, bold = true })
  api.nvim_set_hl(0, "DSHInlineReplyCode", { bg = bg, fg = code })
  api.nvim_set_hl(0, "DSHInlineReplyHint", { bg = bg, fg = border, italic = true })

  inline_reply.palette = { bg = bg, fg = normal_fg, groups = {} }
end

local XTERM_16 = {
  0x000000, 0xcd0000, 0x00cd00, 0xcdcd00,
  0x0000ee, 0xcd00cd, 0x00cdcd, 0xe5e5e5,
  0x7f7f7f, 0xff0000, 0x00ff00, 0xffff00,
  0x5c5cff, 0xff00ff, 0x00ffff, 0xffffff,
}

local function xterm_color(index)
  index = tonumber(index) or 0
  if index < 0 then
    index = 0
  elseif index > 255 then
    index = 255
  end
  if index < 16 then
    return XTERM_16[index + 1]
  end
  if index < 232 then
    local n = index - 16
    local steps = { 0, 95, 135, 175, 215, 255 }
    local r = steps[math.floor(n / 36) + 1]
    local g = steps[math.floor((n % 36) / 6) + 1]
    local b = steps[(n % 6) + 1]
    return r * 65536 + g * 256 + b
  end
  local v = 8 + (index - 232) * 10
  return v * 65536 + v * 256 + v
end

local function ansi_style_group(state)
  local palette = inline_reply.palette
  if not palette then
    return "DSHInlineReply"
  end
  local key = table.concat({
    tostring(state.fg),
    state.bold and "1" or "0",
    state.italic and "1" or "0",
    state.underline and "1" or "0",
    state.strike and "1" or "0",
  }, ":")
  if key == "nil:0:0:0:0" then
    return "DSHInlineReply"
  end
  local cached = palette.groups[key]
  if cached then
    return cached
  end
  local name = "DSHInlineAnsi" .. tostring(#palette.groups + 1)
  api.nvim_set_hl(0, name, {
    bg = palette.bg,
    fg = state.fg or palette.fg,
    bold = state.bold or nil,
    italic = state.italic or nil,
    underline = state.underline or nil,
    strikethrough = state.strike or nil,
  })
  palette.groups[key] = name
  return name
end

local function apply_sgr(state, params)
  local codes = {}
  for value in params:gmatch("[^;]+") do
    table.insert(codes, tonumber(value) or 0)
  end
  if #codes == 0 then
    codes = { 0 }
  end

  local i = 1
  while i <= #codes do
    local code = codes[i]
    if code == 0 then
      state.fg, state.bold, state.italic, state.underline, state.strike = nil, false, false, false, false
    elseif code == 1 then
      state.bold = true
    elseif code == 3 then
      state.italic = true
    elseif code == 4 then
      state.underline = true
    elseif code == 9 then
      state.strike = true
    elseif code == 22 then
      state.bold = false
    elseif code == 23 then
      state.italic = false
    elseif code == 24 then
      state.underline = false
    elseif code == 29 then
      state.strike = false
    elseif code == 39 then
      state.fg = nil
    elseif code >= 30 and code <= 37 then
      state.fg = xterm_color(code - 30)
    elseif code >= 90 and code <= 97 then
      state.fg = xterm_color(code - 90 + 8)
    elseif code == 38 then
      local mode = codes[i + 1]
      if mode == 5 then
        state.fg = xterm_color(codes[i + 2])
        i = i + 2
      elseif mode == 2 then
        state.fg = (codes[i + 2] or 0) * 65536 + (codes[i + 3] or 0) * 256 + (codes[i + 4] or 0)
        i = i + 4
      end
    elseif code == 48 then
      local mode = codes[i + 1]
      if mode == 5 then
        i = i + 2
      elseif mode == 2 then
        i = i + 4
      end
    end
    i = i + 1
  end
end

local function parse_ansi(line, state)
  local chunks = {}
  local function add(text)
    if text == "" then
      return
    end
    local group = ansi_style_group(state)
    local last = chunks[#chunks]
    if last and last[2] == group then
      last[1] = last[1] .. text
    else
      chunks[#chunks + 1] = { text, group }
    end
  end

  local i = 1
  while i <= #line do
    local esc = line:find("\27", i, true)
    if not esc then
      add(line:sub(i))
      break
    end
    add(line:sub(i, esc - 1))
    local kind = line:sub(esc + 1, esc + 1)
    if kind == "[" then
      local j = esc + 2
      while j <= #line do
        local byte = line:byte(j)
        if byte >= 0x40 and byte <= 0x7e then
          break
        end
        j = j + 1
      end
      if j > #line then
        break
      end
      if line:sub(j, j) == "m" then
        apply_sgr(state, line:sub(esc + 2, j - 1))
      end
      i = j + 1
    elseif kind == "]" then
      local st = line:find("\27\\", esc + 2, true)
      local bel = line:find("\7", esc + 2, true)
      local stop
      if st and (not bel or st < bel) then
        stop = st + 1
      else
        stop = bel
      end
      if not stop then
        break
      end
      i = stop + 1
    elseif kind == "\\" then
      i = esc + 2
    else
      i = esc + 1
    end
  end

  for index = #chunks, 1, -1 do
    chunks[index][1] = chunks[index][1]:gsub("%s+$", "")
    if chunks[index][1] ~= "" then
      break
    end
  end
  return vim.tbl_filter(function(chunk)
    return chunk[1] ~= ""
  end, chunks)
end

local function render_with_pandoc(reply, width)
  local path = vim.fn.tempname() .. ".md"
  if not pcall(vim.fn.writefile, vim.split(reply, "\n", { plain = true }), path) then
    return nil
  end
  local output = vim.fn.system({
    "pandoc",
    "-f",
    "markdown",
    "-t",
    "ansi",
    "--columns=" .. tostring(math.max(20, width)),
    path,
  })
  local status = vim.v.shell_error
  pcall(vim.fn.delete, path)
  if status ~= 0 or output == "" then
    return nil
  end

  local lines = vim.split(output, "\n", { plain = true })
  while #lines > 0 and lines[1]:match("^%s*$") do
    table.remove(lines, 1)
  end
  while #lines > 0 and lines[#lines]:match("^%s*$") do
    table.remove(lines)
  end
  if #lines == 0 then
    return nil
  end
  return lines
end

local function reply_text_width(bufnr)
  local target = api.nvim_get_current_win()
  for _, win in ipairs(api.nvim_list_wins()) do
    if api.nvim_win_get_buf(win) == bufnr then
      target = win
      break
    end
  end
  local info = vim.fn.getwininfo(target)[1]
  local width = info and info.width or vim.o.columns
  local textoff = info and info.textoff or 0
  return math.max(16, width - textoff)
end

local function split_by_width(text, width)
  local out = {}
  local current = {}
  local current_width = 0
  for _, char in ipairs(vim.fn.split(text, "\\zs")) do
    local char_width = vim.fn.strdisplaywidth(char)
    if current_width + char_width > width and #current > 0 then
      table.insert(out, table.concat(current))
      current = {}
      current_width = 0
    end
    table.insert(current, char)
    current_width = current_width + char_width
  end
  table.insert(out, table.concat(current))
  return out
end

local function reply_chunks(text, hl_group, content_width)
  local padding = math.max(0, content_width - vim.fn.strdisplaywidth(text))
  return {
    { "▏ ", "DSHInlineReplyBorder" },
    { text, hl_group },
    { string.rep(" ", padding), "DSHInlineReply" },
  }
end

local function build_builtin_lines(reply, label, content_width)
  local lines = {}
  local function push(text, hl_group)
    for _, wrapped in ipairs(split_by_width(text, content_width)) do
      table.insert(lines, reply_chunks(wrapped, hl_group, content_width))
    end
  end

  push(label, "DSHInlineReplyLabel")
  push("", "DSHInlineReply")

  local in_code = false
  for _, raw in ipairs(vim.split(reply, "\n", { plain = true })) do
    local line = raw:gsub("\t", "  ")
    if line:match("^%s*```") then
      in_code = not in_code
    elseif in_code then
      push(line, "DSHInlineReplyCode")
    else
      local heading = line:match("^%s*#+%s+(.*)$")
      push(heading or line, heading and "DSHInlineReplyHeading" or "DSHInlineReply")
    end
  end

  push("", "DSHInlineReply")
  local leader = vim.g.mapleader or "\\"
  local key = leader == " " and "space ax" or (leader .. "ax")
  push(key .. " 清除 · :DSHInlineReplyClear", "DSHInlineReplyHint")
  return lines
end

local function ansi_line_chunks(line, state, content_width)
  line = line:gsub("\r", ""):gsub("\t", "  ")
  local chunks = parse_ansi(line, state)
  local width = 0
  for _, chunk in ipairs(chunks) do
    width = width + vim.fn.strdisplaywidth(chunk[1])
  end
  local out = { { "▏ ", "DSHInlineReplyBorder" } }
  vim.list_extend(out, chunks)
  table.insert(out, { string.rep(" ", math.max(0, content_width - width)), "DSHInlineReply" })
  return out
end

local function build_ansi_lines(ansi_lines, label, content_width)
  local lines = {
    reply_chunks(label, "DSHInlineReplyLabel", content_width),
    reply_chunks("", "DSHInlineReply", content_width),
  }

  local state = { fg = nil, bold = false, italic = false, underline = false, strike = false }
  for _, line in ipairs(ansi_lines) do
    table.insert(lines, ansi_line_chunks(line, state, content_width))
  end

  local leader = vim.g.mapleader or "\\"
  local key = leader == " " and "space ax" or (leader .. "ax")
  table.insert(lines, reply_chunks("", "DSHInlineReply", content_width))
  table.insert(lines, reply_chunks(key .. " 清除 · :DSHInlineReplyClear", "DSHInlineReplyHint", content_width))
  return lines
end

local function build_rendered_lines(reply, label, content_width)
  local renderer = vim.g.dsh_inline_reply_renderer or "auto"
  if (renderer == "auto" or renderer == "pandoc") and vim.fn.executable("pandoc") == 1 then
    local background = vim.o.background
    local cached = inline_reply.render
    if cached and cached.reply == reply and cached.width == content_width and cached.background == background then
      return build_ansi_lines(cached.lines, label, content_width)
    end
    local ok, ansi_lines = pcall(render_with_pandoc, reply, content_width)
    if ok and ansi_lines then
      inline_reply.render = {
        reply = reply,
        width = content_width,
        background = background,
        lines = ansi_lines,
      }
      return build_ansi_lines(ansi_lines, label, content_width)
    end
  end
  return build_builtin_lines(reply, label, content_width)
end

local function render_virtual_reply()
  local anchor = inline_reply.anchor
  if not inline_reply.reply or not anchor then
    return
  end
  local bufnr = anchor.bufnr
  if not api.nvim_buf_is_valid(bufnr) or not api.nvim_buf_is_loaded(bufnr) then
    return
  end

  if inline_reply.extmark then
    pcall(api.nvim_buf_del_extmark, bufnr, inline_reply.ns, inline_reply.extmark)
    inline_reply.extmark = nil
  end

  apply_reply_highlights()
  local content_width = math.max(12, reply_text_width(bufnr) - 2)
  local lines = build_rendered_lines(inline_reply.reply, inline_reply.label or "DSH", content_width)
  local line_count = api.nvim_buf_line_count(bufnr)
  local anchor_line = math.min(math.max(anchor.line or 1, 1), line_count)

  local ok, id = pcall(api.nvim_buf_set_extmark, bufnr, inline_reply.ns, anchor_line - 1, 0, {
    virt_lines = lines,
    virt_lines_above = vim.g.dsh_inline_reply_side == "above",
  })
  if ok then
    inline_reply.extmark = id
  end
end

local function clear_inline_reply()
  local anchor = inline_reply.anchor
  if inline_reply.extmark and anchor and api.nvim_buf_is_valid(anchor.bufnr) then
    pcall(api.nvim_buf_del_extmark, anchor.bufnr, inline_reply.ns, inline_reply.extmark)
  end
  inline_reply.extmark = nil
  inline_reply.reply = nil
  inline_reply.label = nil
  inline_reply.render = nil

  if inline_reply.split_win and api.nvim_win_is_valid(inline_reply.split_win) then
    pcall(api.nvim_win_close, inline_reply.split_win, true)
  end
  inline_reply.split_win = nil
  inline_reply.split_buf = nil
end

local function install_clear_key(bufnr)
  if not vim.tbl_isempty(vim.fn.maparg("<leader>ax", "n", false, true)) then
    return
  end
  vim.keymap.set("n", "<leader>ax", clear_inline_reply, {
    buffer = bufnr,
    desc = "Clear inline reply",
  })
end

local function show_virtual_reply(opts)
  clear_inline_reply()
  local anchor = inline_reply.anchor
  if not anchor or not api.nvim_buf_is_valid(anchor.bufnr) then
    anchor = { bufnr = api.nvim_get_current_buf(), line = api.nvim_win_get_cursor(0)[1] }
  end
  inline_reply.anchor = anchor
  inline_reply.reply = opts.reply
  inline_reply.label = opts.adapter and (opts.adapter.formatted_name or opts.adapter.name) or "DSH"
  install_clear_key(anchor.bufnr)
  render_virtual_reply()
end

local function show_split_reply(opts, layout)
  local lines = vim.split(opts.reply, "\n", { plain = true })
  if #lines > 0 and lines[#lines] == "" then
    table.remove(lines)
  end
  if #lines == 0 then
    lines = { "" }
  end

  clear_inline_reply()
  local previous_win = api.nvim_get_current_win()
  local max_height = math.max(3, math.floor(vim.o.lines * 0.4))
  local height = math.max(3, math.min(#lines, max_height))

  vim.cmd(layout == "below" and "belowright split" or "aboveleft split")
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
    clear_inline_reply()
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
      if inline_reply.split_win == win then
        inline_reply.split_win = nil
        inline_reply.split_buf = nil
      end
    end,
  })

  inline_reply.split_win = win
  inline_reply.split_buf = buf
  api.nvim_set_current_win(win)
end

local function show_inline_reply(opts)
  local layout = vim.g.dsh_inline_reply_layout or "virtual"
  if layout == "above" or layout == "below" or layout == "split" then
    show_split_reply(opts, layout == "split" and "above" or layout)
  else
    show_virtual_reply(opts)
  end
end

local function install_inline_reply()
  local ok, ui = pcall(require, "codecompanion.interactions.inline.ui")
  if ok then
    ui.show_reply = function(opts)
      show_inline_reply(opts)
    end
  end
end

api.nvim_create_autocmd("User", {
  pattern = "CodeCompanionInlineStarted",
  callback = function(args)
    local data = args.data or {}
    local range = data.range or {}
    local sent = range.sent or {}
    inline_reply.anchor = {
      bufnr = data.bufnr or api.nvim_get_current_buf(),
      line = sent.last or (range.editable and range.editable.last) or api.nvim_win_get_cursor(0)[1],
    }
  end,
})

api.nvim_create_autocmd({ "VimResized", "WinResized" }, {
  callback = function()
    if inline_reply.reply then
      render_virtual_reply()
    end
  end,
})

api.nvim_create_autocmd("ColorScheme", {
  callback = function()
    if inline_reply.reply then
      render_virtual_reply()
    end
  end,
})

api.nvim_create_autocmd("BufWinEnter", {
  callback = function(args)
    if inline_reply.reply and inline_reply.anchor and args.buf == inline_reply.anchor.bufnr then
      render_virtual_reply()
    end
  end,
})

api.nvim_create_autocmd("BufWipeout", {
  callback = function(args)
    if inline_reply.anchor and args.buf == inline_reply.anchor.bufnr then
      clear_inline_reply()
    end
  end,
})

api.nvim_create_user_command("DSHInlineReplyClear", clear_inline_reply, {
  desc = "Clear the in-buffer inline reply",
  force = true,
})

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
