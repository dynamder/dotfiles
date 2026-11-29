-- In-buffer inline replies for CodeCompanion + DSH ACP.
--
-- Each inline request owns one virtual-lines block at the cursor/selection it
-- was started from. The buffer text is never changed. A request shows a status
-- block while DSH works, then swaps that block for the rendered reply. Blocks
-- rotate through the colorscheme's accent colors so concurrent requests stay
-- distinguishable, and the request's selected lines get the same background.
--
-- Markdown is rendered by leaf (`leaf --inline ansi:<width>`) and its ANSI SGR
-- is converted to Neovim highlight groups. pandoc and a builtin renderer are
-- fallbacks. Raw ANSI bytes are never put into virt_lines.

local M = {}

local api = vim.api
local uv = vim.uv
local fmt = string.format

local AUGROUP = "DSHInlineReply"
local ACCENTS = { "Function", "String", "Constant", "Keyword", "Type", "Special", "Title", "DiagnosticInfo" }
local EDIT_RULE = "Make changes by editing `%s`, which holds the buffer. Never edit any other file, nor run commands"

local state = {
  installed = false,
  ns = api.nvim_create_namespace("dsh_inline_reply"),
  entries = {},
  next_id = 1,
  next_color = 1,
  pending = nil,
  resize_timer = nil,
}

local XTERM_16 = {
  0x000000, 0xcd0000, 0x00cd00, 0xcdcd00,
  0x0000ee, 0xcd00cd, 0x00cdcd, 0xe5e5e5,
  0x7f7f7f, 0xff0000, 0x00ff00, 0xffff00,
  0x5c5cff, 0xff00ff, 0x00ffff, 0xffffff,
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

local function entry_groups(id)
  local prefix = "DSHInline" .. tostring(id)
  return {
    reply = prefix .. "Reply",
    border = prefix .. "Border",
    label = prefix .. "Label",
    heading = prefix .. "Heading",
    code = prefix .. "Code",
    hint = prefix .. "Hint",
    sel = prefix .. "Sel",
    ansi = prefix .. "Ansi",
  }
end

local function pick_accent()
  local custom = vim.g.dsh_inline_reply_accents
  if type(custom) == "table" and #custom > 0 then
    local index = (state.next_color - 1) % #custom + 1
    state.next_color = state.next_color % #custom + 1
    local color = to_color(custom[index])
    if color then
      return color
    end
  end
  local name = ACCENTS[(state.next_color - 1) % #ACCENTS + 1]
  state.next_color = state.next_color % #ACCENTS + 1
  return get_hl(name).fg or get_hl("Function").fg or 0x7aa2f7
end

local function apply_entry_highlights(entry)
  local dark = vim.o.background ~= "light"
  local normal = get_hl("Normal")
  local normal_bg = normal.bg or (dark and 0x1e1e2e or 0xf5f5f5)
  local normal_fg = normal.fg or (dark and 0xd8dee9 or 0x1f2328)
  local border = get_hl("Comment").fg or entry.accent
  local code = get_hl("String").fg or border
  local heading = get_hl("Function").fg or entry.accent

  entry.bg = to_color(vim.g.dsh_inline_reply_bg)
    or blend(normal_bg, entry.accent, dark and 0.18 or 0.12)
  entry.fg = normal_fg
  entry.ansi_groups = {}

  local g = entry.groups
  api.nvim_set_hl(0, g.reply, { bg = entry.bg, fg = normal_fg })
  api.nvim_set_hl(0, g.border, { bg = entry.bg, fg = border })
  api.nvim_set_hl(0, g.label, { bg = entry.bg, fg = heading, bold = true })
  api.nvim_set_hl(0, g.heading, { bg = entry.bg, fg = heading, bold = true })
  api.nvim_set_hl(0, g.code, { bg = entry.bg, fg = code })
  api.nvim_set_hl(0, g.hint, { bg = entry.bg, fg = border, italic = true })
  api.nvim_set_hl(0, g.sel, { bg = entry.bg })
  entry.ansi_count = 0
end

local function clear_extmark(entry)
  if entry.extmark and api.nvim_buf_is_valid(entry.bufnr) then
    pcall(api.nvim_buf_del_extmark, entry.bufnr, state.ns, entry.extmark)
  end
  entry.extmark = nil
end

local function clear_line_marks(entry)
  if api.nvim_buf_is_valid(entry.bufnr) then
    for _, id in ipairs(entry.line_marks) do
      pcall(api.nvim_buf_del_extmark, entry.bufnr, state.ns, id)
    end
  end
  entry.line_marks = {}
end

local function apply_line_marks(entry)
  clear_line_marks(entry)
  if not api.nvim_buf_is_valid(entry.bufnr) then
    return
  end
  local count = api.nvim_buf_line_count(entry.bufnr)
  local first = math.min(math.max(entry.selection.first, 1), count)
  local last = math.min(math.max(entry.selection.last, first), count)
  for line = first, last do
    local ok, id = pcall(api.nvim_buf_set_extmark, entry.bufnr, state.ns, line - 1, 0, {
      line_hl_group = entry.groups.sel,
    })
    if ok then
      table.insert(entry.line_marks, id)
    end
  end
end

local function status_key()
  local leader = vim.g.mapleader or "\\"
  return leader == " " and "space ax" or (leader .. "ax")
end

local function reply_chunks(entry, text, hl_group, content_width)
  local padding = math.max(0, content_width - vim.fn.strdisplaywidth(text))
  return {
    { "▏ ", entry.groups.border },
    { text, hl_group },
    { string.rep(" ", padding), entry.groups.reply },
  }
end

local function build_status_lines(entry, content_width)
  local elapsed = math.floor((uv.hrtime() - entry.started) / 1e9)
  local lines = {
    reply_chunks(entry, fmt("%s · 正在处理… %ds", entry.label, elapsed), entry.groups.label, content_width),
    reply_chunks(entry, "", entry.groups.reply, content_width),
    reply_chunks(
      entry,
      fmt("context lines %d-%d · edit lines %d-%d", entry.context.first, entry.context.last, entry.edit.first, entry.edit.last),
      entry.groups.hint,
      content_width
    ),
    reply_chunks(entry, status_key() .. " 清除 · :DSHInlineReplyClear", entry.groups.hint, content_width),
  }
  return lines
end

local function build_builtin_lines(entry, reply, content_width)
  local lines = {}
  local function push(text, hl_group)
    for _, wrapped in ipairs(split_by_width(text, content_width)) do
      table.insert(lines, reply_chunks(entry, wrapped, hl_group, content_width))
    end
  end

  push(entry.label, entry.groups.label)
  push("", entry.groups.reply)

  local in_code = false
  for _, raw in ipairs(vim.split(reply, "\n", { plain = true })) do
    local line = raw:gsub("\t", "  ")
    if line:match("^%s*```") then
      in_code = not in_code
    elseif in_code then
      push(line, entry.groups.code)
    else
      local heading = line:match("^%s*#+%s+(.*)$")
      push(heading or line, heading and entry.groups.heading or entry.groups.reply)
    end
  end

  push("", entry.groups.reply)
  push(status_key() .. " 清除 · :DSHInlineReplyClear", entry.groups.hint)
  return lines
end

local function ansi_style_group(entry, style)
  local key = table.concat({
    tostring(style.fg),
    style.bold and "1" or "0",
    style.italic and "1" or "0",
    style.underline and "1" or "0",
    style.strike and "1" or "0",
  }, ":")
  if key == "nil:0:0:0:0" then
    return entry.groups.reply
  end
  local cached = entry.ansi_groups[key]
  if cached then
    return cached
  end
  entry.ansi_count = (entry.ansi_count or 0) + 1
  local name = entry.groups.ansi .. tostring(entry.ansi_count)
  api.nvim_set_hl(0, name, {
    bg = entry.bg,
    fg = style.fg or entry.fg,
    bold = style.bold or nil,
    italic = style.italic or nil,
    underline = style.underline or nil,
    strikethrough = style.strike or nil,
  })
  entry.ansi_groups[key] = name
  return name
end

local function apply_sgr(style, params)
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
      style.fg, style.bold, style.italic, style.underline, style.strike = nil, false, false, false, false
    elseif code == 1 then
      style.bold = true
    elseif code == 3 then
      style.italic = true
    elseif code == 4 then
      style.underline = true
    elseif code == 9 then
      style.strike = true
    elseif code == 22 then
      style.bold = false
    elseif code == 23 then
      style.italic = false
    elseif code == 24 then
      style.underline = false
    elseif code == 29 then
      style.strike = false
    elseif code == 39 then
      style.fg = nil
    elseif code >= 30 and code <= 37 then
      style.fg = xterm_color(code - 30)
    elseif code >= 90 and code <= 97 then
      style.fg = xterm_color(code - 90 + 8)
    elseif code == 38 then
      local mode = codes[i + 1]
      if mode == 5 then
        style.fg = xterm_color(codes[i + 2])
        i = i + 2
      elseif mode == 2 then
        style.fg = (codes[i + 2] or 0) * 65536 + (codes[i + 3] or 0) * 256 + (codes[i + 4] or 0)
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

local function parse_ansi(entry, line, style)
  local chunks = {}
  local function add(text)
    if text == "" then
      return
    end
    local group = ansi_style_group(entry, style)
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
        apply_sgr(style, line:sub(esc + 2, j - 1))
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

local function ansi_line_chunks(entry, line, style, content_width)
  line = line:gsub("\r", ""):gsub("\t", "  ")
  local chunks = parse_ansi(entry, line, style)
  local width = 0
  for _, chunk in ipairs(chunks) do
    width = width + vim.fn.strdisplaywidth(chunk[1])
  end
  local out = { { "▏ ", entry.groups.border } }
  vim.list_extend(out, chunks)
  table.insert(out, { string.rep(" ", math.max(0, content_width - width)), entry.groups.reply })
  return out
end

local function build_ansi_lines(entry, ansi_lines, content_width)
  local lines = {
    reply_chunks(entry, entry.label, entry.groups.label, content_width),
    reply_chunks(entry, "", entry.groups.reply, content_width),
  }

  local style = { fg = nil, bold = false, italic = false, underline = false, strike = false }
  for _, line in ipairs(ansi_lines) do
    table.insert(lines, ansi_line_chunks(entry, line, style, content_width))
  end

  table.insert(lines, reply_chunks(entry, "", entry.groups.reply, content_width))
  table.insert(lines, reply_chunks(entry, status_key() .. " 清除 · :DSHInlineReplyClear", entry.groups.hint, content_width))
  return lines
end

local function render_cli(command, reply)
  local source = vim.fn.tempname() .. ".md"
  if not pcall(vim.fn.writefile, vim.split(reply, "\n", { plain = true }), source) then
    return nil
  end
  local output = vim.fn.system(vim.list_extend(vim.deepcopy(command), { source }))
  local status = vim.v.shell_error
  pcall(vim.fn.delete, source)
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

local function render_with_leaf(reply, width)
  local bin = vim.fn.executable("leaf") == 1 and "leaf" or nil
  if not bin then
    local home = vim.env.HOME or ""
    for _, path in ipairs({
      home .. "/.cargo/bin/leaf",
      home .. "/.local/bin/leaf",
      "/usr/local/bin/leaf",
    }) do
      if vim.uv.fs_stat(path) then
        bin = path
        break
      end
    end
  end
  if not bin then
    return nil
  end
  return render_cli({ bin, "--inline", "ansi:" .. tostring(math.max(20, width)) }, reply)
end

local function render_with_pandoc(reply, width)
  return render_cli({
    "pandoc",
    "-f",
    "markdown",
    "-t",
    "ansi",
    "--columns=" .. tostring(math.max(20, width)),
  }, reply)
end

local function select_renderer()
  local configured = vim.g.dsh_inline_reply_renderer or "auto"
  local leaf_bin = vim.fn.executable("leaf") == 1 and "leaf" or nil
  if not leaf_bin then
    local home = vim.env.HOME or ""
    for _, path in ipairs({
      home .. "/.cargo/bin/leaf",
      home .. "/.local/bin/leaf",
      "/usr/local/bin/leaf",
    }) do
      if vim.uv.fs_stat(path) then
        leaf_bin = path
        break
      end
    end
  end
  if configured == "builtin" then
    return nil, nil
  end
  if configured == "auto" then
    if leaf_bin then
      return "leaf", render_with_leaf
    end
    if vim.fn.executable("pandoc") == 1 then
      return "pandoc", render_with_pandoc
    end
    return nil, nil
  end
  if configured == "leaf" and leaf_bin then
    return "leaf", render_with_leaf
  end
  if configured == "pandoc" and vim.fn.executable("pandoc") == 1 then
    return "pandoc", render_with_pandoc
  end
  return nil, nil
end

local function build_rendered_lines(entry, reply, content_width)
  local name, renderer = select_renderer()
  if renderer then
    local background = vim.o.background
    local cached = entry.render
    if cached
      and cached.reply == reply
      and cached.width == content_width
      and cached.background == background
      and cached.renderer == name
    then
      return build_ansi_lines(entry, cached.lines, content_width)
    end
    local ok, ansi_lines = pcall(renderer, reply, content_width)
    if ok and ansi_lines then
      entry.render = {
        reply = reply,
        width = content_width,
        background = background,
        renderer = name,
        lines = ansi_lines,
      }
      return build_ansi_lines(entry, ansi_lines, content_width)
    end
  end
  return build_builtin_lines(entry, reply, content_width)
end

local function render_entry(entry)
  if not entry.alive or not api.nvim_buf_is_valid(entry.bufnr) or not api.nvim_buf_is_loaded(entry.bufnr) then
    return
  end
  clear_extmark(entry)
  local content_width = math.max(12, reply_text_width(entry.bufnr) - 2)
  local lines
  if entry.reply then
    lines = build_rendered_lines(entry, entry.reply, content_width)
  else
    lines = build_status_lines(entry, content_width)
  end

  local count = api.nvim_buf_line_count(entry.bufnr)
  local line = math.min(math.max(entry.anchor, 1), count)
  local ok, id = pcall(api.nvim_buf_set_extmark, entry.bufnr, state.ns, line - 1, 0, {
    virt_lines = lines,
    virt_lines_above = vim.g.dsh_inline_reply_side == "above",
  })
  if ok then
    entry.extmark = id
  end
end

local function stop_timer(entry)
  if entry.timer then
    pcall(vim.fn.timer_stop, entry.timer)
    entry.timer = nil
  end
end

local function start_timer(entry)
  entry.timer = vim.fn.timer_start(1000, function()
    vim.schedule(function()
      if entry.alive and not entry.reply and entry == state.pending then
        render_entry(entry)
      end
    end)
  end, { ["repeat"] = -1 })
end

local function remove_entry(entry)
  for index, item in ipairs(state.entries) do
    if item == entry then
      table.remove(state.entries, index)
      break
    end
  end
end

local function clear_entry(entry)
  if not entry then
    return
  end
  entry.alive = false
  stop_timer(entry)
  clear_extmark(entry)
  clear_line_marks(entry)
  remove_entry(entry)
  if state.pending == entry then
    state.pending = nil
  end
end

local function find_window_for(bufnr)
  for _, win in ipairs(api.nvim_list_wins()) do
    if api.nvim_win_get_buf(win) == bufnr then
      return win
    end
  end
  return nil
end

local function cursor_line(bufnr)
  local win = find_window_for(bufnr) or api.nvim_get_current_win()
  return api.nvim_win_get_cursor(win)[1]
end

local function entry_at_cursor()
  local bufnr = api.nvim_get_current_buf()
  local line = api.nvim_win_get_cursor(0)[1]
  local best, best_distance
  for _, entry in ipairs(state.entries) do
    if entry.alive and entry.bufnr == bufnr then
      local distance
      if line >= entry.selection.first and line <= entry.selection.last then
        distance = 0
      else
        distance = math.min(math.abs(line - entry.selection.first), math.abs(line - entry.selection.last), math.abs(line - entry.anchor))
      end
      if not best or distance < best_distance then
        best, best_distance = entry, distance
      end
    end
  end
  return best
end

local function install_entry_keys(bufnr)
  if vim.tbl_isempty(vim.fn.maparg("<leader>ax", "n", false, true)) then
    vim.keymap.set("n", "<leader>ax", function()
      local entry = entry_at_cursor()
      if entry then
        clear_entry(entry)
      else
        M.clear_all()
      end
    end, { buffer = bufnr, desc = "Clear inline reply" })
  end
  if vim.tbl_isempty(vim.fn.maparg("<leader>am", "n", false, true)) then
    vim.keymap.set("n", "<leader>am", function()
      local entry = entry_at_cursor()
      if not entry then
        return
      end
      entry.anchor = api.nvim_win_get_cursor(0)[1]
      render_entry(entry)
    end, { buffer = bufnr, desc = "Move inline reply here" })
  end
end

local function visual_range(sent, editable)
  if type(sent) ~= "table" or type(editable) ~= "table" then
    return false
  end
  if not (sent.first and sent.last and editable.first and editable.last) then
    return false
  end
  return sent.first ~= editable.first or sent.last ~= editable.last
end

local function new_entry(data)
  data = data or {}
  local bufnr = data.bufnr or api.nvim_get_current_buf()
  local count = api.nvim_buf_line_count(bufnr)
  local line = cursor_line(bufnr)
  local sent = data.range and data.range.sent or {}
  local editable = data.range and data.range.editable or {}
  local is_visual = visual_range(sent, editable)

  local context, selection, edit, anchor
  if is_visual then
    local first = math.min(editable.first, editable.last)
    local last = math.max(editable.first, editable.last)
    context = { first = math.min(math.max(first, 1), count), last = math.min(math.max(last, 1), count) }
    selection = context
    edit = context
    anchor = context.last
  else
    local first = math.max(1, line - 8)
    local last = math.min(count, line + 8)
    context = { first = first, last = last }
    selection = { first = math.min(line, count), last = math.min(line, count) }
    edit = { first = selection.first, last = selection.first }
    anchor = selection.first
  end

  local id = state.next_id
  state.next_id = state.next_id + 1
  local entry = {
    id = id,
    alive = true,
    bufnr = bufnr,
    anchor = anchor,
    context = context,
    selection = selection,
    edit = edit,
    label = (data.adapter and data.adapter.formatted_name) or "DSH",
    accent = pick_accent(),
    groups = entry_groups(id),
    started = uv.hrtime(),
    extmark = nil,
    line_marks = {},
    render = nil,
    reply = nil,
    timer = nil,
    ansi_count = 0,
  }
  apply_entry_highlights(entry)
  table.insert(state.entries, entry)
  install_entry_keys(bufnr)
  apply_line_marks(entry)
  render_entry(entry)
  start_timer(entry)
  return entry
end

local function on_start(data)
  if state.pending and state.pending.alive then
    clear_entry(state.pending)
  end
  state.pending = new_entry(data)
end

local function on_finished()
  local entry = state.pending
  vim.defer_fn(function()
    if entry and entry.alive and not entry.reply and state.pending == entry then
      clear_entry(entry)
      state.pending = nil
    end
  end, 500)
end

function M.show_reply(opts)
  local entry = state.pending
  if not entry or not entry.alive then
    entry = new_entry({ bufnr = api.nvim_get_current_buf() })
  end
  state.pending = nil
  stop_timer(entry)
  entry.reply = opts.reply
  entry.label = (opts.adapter and (opts.adapter.formatted_name or opts.adapter.name)) or entry.label
  render_entry(entry)
end

function M.clear_all()
  for _, entry in ipairs(vim.list_slice(state.entries)) do
    clear_entry(entry)
  end
  state.entries = {}
  state.pending = nil
end

function M.clear_here()
  local entry = entry_at_cursor()
  if entry then
    clear_entry(entry)
  else
    M.clear_all()
  end
end

function M.move_here()
  local entry = entry_at_cursor()
  if not entry then
    vim.notify("[DSH inline] 当前 buffer 没有可移动的回复", vim.log.levels.WARN)
    return
  end
  entry.anchor = api.nvim_win_get_cursor(0)[1]
  render_entry(entry)
end

local function refresh_entries()
  for _, entry in ipairs(state.entries) do
    if entry.alive then
      apply_entry_highlights(entry)
      render_entry(entry)
    end
  end
end

local function debounce_resize()
  if state.resize_timer then
    pcall(vim.fn.timer_stop, state.resize_timer)
  end
  state.resize_timer = vim.defer_fn(function()
    state.resize_timer = nil
    refresh_entries()
  end, 80)
end

local function install_autocmds()
  local group = api.nvim_create_augroup(AUGROUP, { clear = true })
  api.nvim_create_autocmd("User", {
    group = group,
    pattern = "CodeCompanionInlineStarted",
    callback = function(args)
      on_start(args.data)
    end,
  })
  api.nvim_create_autocmd("User", {
    group = group,
    pattern = "CodeCompanionInlineFinished",
    callback = function()
      on_finished()
    end,
  })
  api.nvim_create_autocmd("ColorScheme", {
    group = group,
    callback = function()
      refresh_entries()
    end,
  })
  api.nvim_create_autocmd({ "VimResized", "WinResized" }, {
    group = group,
    callback = function()
      debounce_resize()
    end,
  })
  api.nvim_create_autocmd("BufWinEnter", {
    group = group,
    callback = function(args)
      for _, entry in ipairs(state.entries) do
        if entry.alive and entry.bufnr == args.buf then
          render_entry(entry)
        end
      end
    end,
  })
  api.nvim_create_autocmd("BufWipeout", {
    group = group,
    callback = function(args)
      for _, entry in ipairs(vim.list_slice(state.entries)) do
        if entry.bufnr == args.buf then
          clear_entry(entry)
        end
      end
    end,
  })
end

local function install_prompt()
  local ok, acp = pcall(require, "codecompanion.interactions.inline.adapters.acp")
  if not ok or acp._dsh_patched then
    return
  end
  local inline_prompt = require("codecompanion.interactions.inline.prompt")
  local config = require("codecompanion.config")
  local original = acp.make_prompt

  acp.make_prompt = function(self, messages)
    local entry = state.pending
    if not entry or not entry.alive then
      return original(self, messages)
    end

    local context = entry.context
    local edit = entry.edit
    self.inline.target.editable = { first = edit.first, last = edit.last }

    local sections = {
      inline_prompt.build({
        filetype = self.inline.buffer_context.filetype,
        edit_rule = fmt(EDIT_RULE, self.copy_path),
      }),
      fmt(
        "The buffer is copied to `%s`; line numbers match the Neovim buffer. "
          .. "Read lines %d-%d for context. Edit only lines %d-%d, and do not edit anything else.",
        self.copy_path,
        context.first,
        context.last,
        edit.first,
        edit.last
      ),
    }

    for _, message in ipairs(messages) do
      local is_buffer = message._meta and message._meta.tag == "buffer"
      if
        not is_buffer
        and (message.role == config.constants.USER_ROLE or message.role == config.constants.SYSTEM_ROLE)
      then
        table.insert(sections, message.content)
      end
    end

    return table.concat(sections, "\n\n")
  end
  acp._dsh_patched = true
end

function M.setup()
  if state.installed then
    return
  end
  state.installed = true

  local ok, ui = pcall(require, "codecompanion.interactions.inline.ui")
  if ok then
    ui.show_reply = function(opts)
      M.show_reply(opts)
    end
  end

  install_prompt()
  install_autocmds()

  api.nvim_create_user_command("DSHInlineReplyClear", M.clear_all, {
    desc = "Clear all in-buffer DSH inline replies",
    force = true,
  })
  api.nvim_create_user_command("DSHInlineReplyClearHere", M.clear_here, {
    desc = "Clear the DSH inline reply nearest the cursor",
    force = true,
  })
  api.nvim_create_user_command("DSHInlineReplyMove", M.move_here, {
    desc = "Move the nearest DSH inline reply to the cursor line",
    force = true,
  })
end

return M
