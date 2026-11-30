-- In-buffer inline replies for CodeCompanion + DSH ACP.
--
-- Each inline request owns one virtual-lines block at the cursor/selection it
-- was started from. The buffer text is never changed. A request shows a status
-- block while DSH works, then swaps that block for the rendered reply. Blocks
-- rotate through the colorscheme's accent colors so concurrent requests stay
-- distinguishable, and the request's selected lines get the same background.
--
-- Markdown/ANSI rendering lives in `dsh.inline.render`; card chrome in
-- `dsh.inline.card`; ANSI conversion in `dsh.inline.ansi`. This module keeps
-- entry state, extmarks and timers. The optional whale-girl mascot (rendering,
-- visibility and animation driver) lives in `dsh.inline.mascot`; it paints only
-- the visible block nearest the cursor, and `:DSHInlineMascot` or
-- `vim.g.dsh_inline_reply_mascot = "none"` turns it off.
--
-- Cards can be collapsed (`<leader>af`, `:DSHInlineReplyFold`) into a static
-- summary line; folded cards reserve no mascot rail and skip the animation.

local M = {}

local api = vim.api
local uv = vim.uv
local fmt = string.format
local util = require("dsh.inline.util")
local card = require("dsh.inline.card")
local render = require("dsh.inline.render")
local mascot = require("dsh.inline.mascot")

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
  inline = nil,
}

local function pick_accent()
  local custom = vim.g.dsh_inline_reply_accents
  if type(custom) == "table" and #custom > 0 then
    local index = (state.next_color - 1) % #custom + 1
    state.next_color = state.next_color % #custom + 1
    local color = util.to_color(custom[index])
    if color then
      return color
    end
  end
  local name = ACCENTS[(state.next_color - 1) % #ACCENTS + 1]
  state.next_color = state.next_color % #ACCENTS + 1
  return util.get_hl(name).fg or util.get_hl("Function").fg or 0x7aa2f7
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

local function now_ms()
  return uv.hrtime() / 1e6
end

---With `dsh_inline_reply_side = "above"` Neovim keeps the scroll offset inside
---the block in `topfill`. Shrinking the block leaves that offset dangling, so
---the collapsed card is scrolled out of view. Clamp it to the new height.
local function fix_above_view(entry, height)
  if vim.g.dsh_inline_reply_side ~= "above" then
    return
  end
  for _, win in ipairs(api.nvim_list_wins()) do
    if api.nvim_win_get_buf(win) == entry.bufnr then
      pcall(api.nvim_win_call, win, function()
        local view = vim.fn.winsaveview()
        if view.topline == entry.anchor and view.topfill > 0 then
          vim.fn.winrestview({ topline = entry.anchor, topfill = height })
        end
      end)
    end
  end
end

---Neovim's incremental redraw does not invalidate the rows of a virtual-lines
---block that filled (almost) the whole window: after the block shrinks, the
---old rows keep their pixels until some unrelated event repaints the window.
---Folding a long reply hits exactly that path, so ask for a full repaint of
---the window(s) showing the card whenever its height goes down.
local function force_window_redraw(bufnr)
  local found = false
  local forced = false
  for _, win in ipairs(api.nvim_list_wins()) do
    if api.nvim_win_get_buf(win) == bufnr then
      found = true
      if api.nvim__redraw then
        local ok = pcall(api.nvim__redraw, { win = win, valid = false, flush = true })
        forced = forced or ok
      end
    end
  end
  if found and not forced then
    pcall(vim.cmd, "redraw!")
  end
end

local function blank_card_line(entry, content_width)
  return card.reply_chunks(entry, "", entry.groups.reply, content_width)
end

---Stable card layout: when the mascot is enabled every card reserves the left
---rail and a fixed minimum height (8 rows while waiting, 15 rows for a reply)
---regardless of which card currently owns the animation. That keeps switching
---and scrolling from reflowing the block.
local function build_card_lines(entry, content, content_width, reserve)
  if not reserve then
    entry.mascot_kind = nil
    entry.mascot_rows = nil
    return content
  end

  local kind = entry.reply and "full" or "tail"
  local min_rows = kind == "full" and mascot.max_rows or mascot.min_rows
  local card_height = math.max(#content, min_rows)
  local offset = math.max(0, math.floor((card_height - #content) / 2))
  local rail = util.space_text(mascot.gutter)
  local lines = {}

  for row = 1, card_height do
    local line = { { rail, entry.groups.reply } }
    local index = row - offset
    if index >= 1 and index <= #content then
      vim.list_extend(line, content[index])
    else
      vim.list_extend(line, blank_card_line(entry, content_width))
    end
    lines[row] = line
  end

  entry.mascot_kind = kind
  entry.mascot_rows = kind == "full" and mascot.max_rows or mascot.tail_rows
  return lines
end

local function render_entry(entry)
  if not entry.alive or not api.nvim_buf_is_valid(entry.bufnr) or not api.nvim_buf_is_loaded(entry.bufnr) then
    return
  end

  local text_width = util.reply_text_width(entry.bufnr)
  local reserve = mascot.enabled() and not entry.folded
  local content_width = reserve and math.max(12, text_width - 2 - mascot.gutter) or math.max(12, text_width - 2)
  local content

  if entry.folded then
    content = card.build_fold_lines(entry, content_width)
    entry.layout = nil
  elseif entry.reply then
    if reserve then
      local layout = entry.layout
      local background = vim.o.background
      local cached = layout
        and layout.reply == entry.reply
        and layout.label == entry.label
        and layout.text_width == text_width
        and layout.background == background
        and layout.hl_generation == entry.hl_generation
        and layout.reserve == true
      if cached then
        content_width = layout.content_width
        content = layout.lines
      else
        content = render.content(entry, entry.reply, content_width)
        entry.layout = {
          reply = entry.reply,
          label = entry.label,
          text_width = text_width,
          background = background,
          hl_generation = entry.hl_generation,
          reserve = true,
          content_width = content_width,
          lines = content,
        }
      end
    else
      content = render.content(entry, entry.reply, content_width)
      entry.layout = nil
    end
  else
    content = card.build_status_lines(entry, content_width)
  end

  local lines = build_card_lines(entry, content, content_width, reserve)

  local count = api.nvim_buf_line_count(entry.bufnr)
  local line = math.min(math.max(entry.anchor, 1), count)
  local previous_height = entry.virt_height or 0
  local opts = {
    virt_lines = lines,
    virt_lines_above = vim.g.dsh_inline_reply_side == "above",
  }

  if entry.extmark then
    opts.id = entry.extmark
    local ok, id = pcall(api.nvim_buf_set_extmark, entry.bufnr, state.ns, line - 1, 0, opts)
    if ok then
      entry.extmark = id
    else
      clear_extmark(entry)
      opts.id = nil
      local ok2, id2 = pcall(api.nvim_buf_set_extmark, entry.bufnr, state.ns, line - 1, 0, opts)
      if ok2 then
        entry.extmark = id2
      end
    end
  else
    local ok, id = pcall(api.nvim_buf_set_extmark, entry.bufnr, state.ns, line - 1, 0, opts)
    if ok then
      entry.extmark = id
    end
  end
  entry.virt_height = #lines
  if #lines < previous_height then
    fix_above_view(entry, #lines)
    force_window_redraw(entry.bufnr)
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

---Clearing a card while DSH is still working used to just drop the streaming
---output; the agent kept generating. Cancel the turn through ACP
---(`session/cancel`) so the request actually stops.
local function stop_request(entry)
  local inline = entry.inline
  entry.inline = nil
  if not inline or entry.reply then
    return
  end
  local ok, err = pcall(function()
    if inline.requesting and inline.request then
      inline:stop()
    end
  end)
  if not ok then
    vim.notify("[DSH inline] 停止请求失败: " .. tostring(err), vim.log.levels.DEBUG)
  end
end

local function clear_entry(entry)
  if not entry then
    return
  end
  stop_request(entry)
  entry.alive = false
  stop_timer(entry)
  clear_extmark(entry)
  clear_line_marks(entry)
  remove_entry(entry)
  if state.pending == entry then
    state.pending = nil
  end
  mascot.on_clear(entry)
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
        distance = math.min(
          math.abs(line - entry.selection.first),
          math.abs(line - entry.selection.last),
          math.abs(line - entry.anchor)
        )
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
        mascot.refresh()
      else
        M.clear_all()
      end
    end, { buffer = bufnr, desc = "Clear inline reply" })
  end
  if vim.tbl_isempty(vim.fn.maparg("<leader>af", "n", false, true)) then
    vim.keymap.set("n", "<leader>af", function()
      M.toggle_fold()
    end, { buffer = bufnr, desc = "Fold/unfold inline reply" })
  end
  if vim.tbl_isempty(vim.fn.maparg("<leader>aF", "n", false, true)) then
    vim.keymap.set("n", "<leader>aF", function()
      M.toggle_fold_all()
    end, { buffer = bufnr, desc = "Fold/unfold all inline replies" })
  end
  if vim.tbl_isempty(vim.fn.maparg("<leader>am", "n", false, true)) then
    vim.keymap.set("n", "<leader>am", function()
      local entry = entry_at_cursor()
      if not entry then
        return
      end
      entry.anchor = api.nvim_win_get_cursor(0)[1]
      render_entry(entry)
      mascot.refresh()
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
    groups = card.entry_groups(id),
    started = uv.hrtime(),
    extmark = nil,
    line_marks = {},
    content_cache = nil,
    layout = nil,
    reply = nil,
    folded = false,
    inline = state.inline and state.inline.requesting and state.inline or nil,
    timer = nil,
    ansi_count = 0,
    hl_generation = 0,
    mascot = { anim = "thinking", started = now_ms() },
    mascot_frame_key = nil,
    mascot_kind = nil,
    mascot_rows = nil,
    virt_height = 0,
  }
  card.apply_entry_highlights(entry)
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
  mascot.refresh()
end

local function on_finished()
  local entry = state.pending
  vim.fn.timer_start(500, function()
    vim.schedule(function()
      if entry and entry.alive and not entry.reply and state.pending == entry then
        clear_entry(entry)
        state.pending = nil
        mascot.refresh()
      end
    end)
  end)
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
  entry.mascot = { anim = "happy", started = now_ms() }
  entry.mascot_frame_key = nil
  entry.layout = nil
  render_entry(entry)
  mascot.refresh()
end

function M.clear_all()
  for _, entry in ipairs(vim.list_slice(state.entries)) do
    clear_entry(entry)
  end
  state.entries = {}
  state.pending = nil
  mascot.stop()
  mascot.refresh()
end

function M.clear_here()
  local entry = entry_at_cursor()
  if entry then
    clear_entry(entry)
  else
    M.clear_all()
    return
  end
  mascot.refresh()
end

function M.move_here()
  local entry = entry_at_cursor()
  if not entry then
    vim.notify("[DSH inline] 当前 buffer 没有可移动的回复", vim.log.levels.WARN)
    return
  end
  entry.anchor = api.nvim_win_get_cursor(0)[1]
  render_entry(entry)
  mascot.refresh()
end

local function set_folded(entries, folded)
  local changed = false
  for _, entry in ipairs(entries) do
    if entry.alive and entry.folded ~= folded then
      entry.folded = folded
      entry.layout = nil
      render_entry(entry)
      changed = true
    end
  end
  if changed then
    mascot.refresh()
  end
end

---Collapse/expand the nearest inline card. A folded card renders a static
---summary, reserves no mascot rail and hides the floating animation.
function M.toggle_fold()
  local entry = entry_at_cursor()
  if not entry then
    vim.notify("[DSH inline] 当前 buffer 没有可折叠的回复", vim.log.levels.WARN)
    return
  end
  set_folded({ entry }, not entry.folded)
end

---Fold every live card, or expand all of them when nothing is left to fold.
function M.toggle_fold_all()
  local entries = {}
  local any_open = false
  for _, entry in ipairs(state.entries) do
    if entry.alive then
      entries[#entries + 1] = entry
      if not entry.folded then
        any_open = true
      end
    end
  end
  if #entries == 0 then
    vim.notify("[DSH inline] 当前 buffer 没有可折叠的回复", vim.log.levels.WARN)
    return
  end
  set_folded(entries, any_open)
end

local function refresh_entries()
  for _, entry in ipairs(state.entries) do
    if entry.alive then
      card.apply_entry_highlights(entry)
      render_entry(entry)
    end
  end
  mascot.refresh()
end

local function debounce_resize()
  if state.resize_timer then
    pcall(vim.fn.timer_stop, state.resize_timer)
  end
  state.resize_timer = vim.fn.timer_start(80, function()
    state.resize_timer = nil
    vim.schedule(refresh_entries)
  end)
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
      mascot.reset_highlights()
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
      mascot.refresh()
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
      mascot.refresh()
    end,
  })
  api.nvim_create_autocmd({ "CursorMoved", "CursorMovedI", "WinScrolled" }, {
    group = group,
    callback = function()
      mascot.on_scroll()
      mascot.debounce_refresh()
    end,
  })
  api.nvim_create_autocmd({ "WinEnter", "BufEnter" }, {
    group = group,
    callback = function()
      mascot.debounce_refresh()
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

    table.insert(
      sections,
      "Answer in the same natural language as the user's request. "
        .. "Keep code identifiers, paths, and command names as they are."
    )

    return table.concat(sections, "\n\n")
  end
  acp._dsh_patched = true
end

---CodeCompanion keeps the inline instance private; remember the one that is
---submitting so a cleared card can still cancel its ACP turn.
local function install_inline_hook()
  local ok, inline_cls = pcall(require, "codecompanion.interactions.inline")
  if not ok or type(inline_cls) ~= "table" or type(inline_cls.submit) ~= "function" then
    return
  end
  if inline_cls._dsh_hooked then
    return
  end
  local submit = inline_cls.submit
  inline_cls.submit = function(self, messages)
    state.inline = self
    return submit(self, messages)
  end
  inline_cls._dsh_hooked = true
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

  mascot.attach({
    entries = function()
      return state.entries
    end,
  })
  install_prompt()
  install_inline_hook()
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
  api.nvim_create_user_command("DSHInlineReplyFold", M.toggle_fold, {
    desc = "Fold/unfold the nearest DSH inline reply",
    force = true,
  })
  api.nvim_create_user_command("DSHInlineReplyFoldAll", M.toggle_fold_all, {
    desc = "Fold/unfold all DSH inline replies",
    force = true,
  })
  api.nvim_create_user_command("DSHInlineMascot", function()
    local on = mascot.toggle()
    mascot.stop()
    refresh_entries()
    vim.notify("[DSH inline] 鲸鱼娘特效已" .. (on and "开启" or "关闭"))
  end, {
    desc = "Toggle the inline reply whale-girl mascot",
    force = true,
  })
end

return M
