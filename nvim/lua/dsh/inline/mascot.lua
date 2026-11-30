-- Pixel-art whale-girl mascot for the inline reply card.
--
-- The generated frame data is a 28x30 letter grid. Each text cell packs two
-- sprite rows into one half-block glyph (`▀`/`▄`), so the full portrait is
-- 28 columns x 15 rows. Short cards crop a vertical window around the face
-- instead of shrinking the whole body, keeping the eyes readable.
--
-- This module also owns the tiny animation driver: it picks the visible card
-- nearest the cursor, schedules frame changes and asks the inline entry layer
-- to repaint that one card. Entry lifecycle and extmarks stay in
-- `dsh.inline_reply`.
local M = {}

local api = vim.api
local util = require("dsh.inline.util")
local data = require("dsh.whale_girl_frames")

local NATIVE_WIDTH = data.width
local NATIVE_ROWS = math.floor(data.height / 2)
local MIN_ROWS = math.min(8, NATIVE_ROWS)
local CONTENT_MIN = 24

M.native_rows = NATIVE_ROWS
M.min_rows = MIN_ROWS
M.max_rows = NATIVE_ROWS
M.gutter = NATIVE_WIDTH + 1

function M.enabled()
  local value = vim.g.dsh_inline_reply_mascot
  if value == nil then
    return true
  end
  if value == false or value == 0 then
    return false
  end
  local text = tostring(value):lower()
  return text ~= "none" and text ~= "off" and text ~= "0" and text ~= "false"
end

function M.toggle()
  local on = not M.enabled()
  vim.g.dsh_inline_reply_mascot = on and "whale" or "none"
  return on
end

---Whether a card of this text width has room for the native-width mascot.
function M.fits(text_width)
  return text_width - 2 - M.gutter >= CONTENT_MIN
end

function M.rows_for(content_height, text_width)
  if not M.fits(text_width) then
    return nil
  end
  return math.min(M.max_rows, math.max(M.min_rows, content_height))
end

---Source window for a `rows`-tall portrait. Below 10 text rows the head
---window (rows 4..23) is squeezed vertically so the hat and face stay in
---frame; larger portraits expand the window natively.
local function frame_window(rows)
  local window_rows = math.min(data.height, math.max(rows * 2, 20))
  local start = math.max(0, 14 - math.floor(window_rows / 2))
  start = start - start % 2
  return start, window_rows
end

local parsed_frames = {}

local function frame_rows(anim, index)
  local frames = data.animations[anim]
  if not frames then
    return nil
  end
  local frame = frames[index]
  if not frame then
    return nil
  end
  local cached = parsed_frames[anim]
  if cached and cached[index] then
    return cached[index]
  end
  cached = cached or {}
  local rows = {}
  for i, row_id in ipairs(frame.rows) do
    rows[i] = data.rows[row_id] or ""
  end
  cached[index] = rows
  parsed_frames[anim] = cached
  return rows
end

local specs_cache = {}

---Half-block runs for one cropped frame row: `{ char, fg, bg, n }`.
local function specs_for(anim, index, rows)
  local key = anim .. ":" .. index .. ":" .. rows
  local cached = specs_cache[key]
  if cached then
    return cached
  end

  local source = frame_rows(anim, index) or frame_rows("idle", 1) or {}
  local start, window_rows = frame_window(rows)
  local target_height = rows * 2
  local out = {}

  local function sample(ty)
    if window_rows == target_height then
      return source[start + ty + 1] or ""
    end
    local offset = math.min(window_rows - 1, math.floor(ty * window_rows / target_height))
    return source[start + offset + 1] or ""
  end

  for r = 0, rows - 1 do
    local top = sample(r * 2)
    local bottom = sample(r * 2 + 1)
    local runs = {}

    local function push(char, fg, bg)
      local last = runs[#runs]
      if last and last.char == char and last.fg == fg and last.bg == bg then
        last.n = last.n + 1
      else
        runs[#runs + 1] = { char = char, fg = fg, bg = bg, n = 1 }
      end
    end

    for x = 1, NATIVE_WIDTH do
      local top_color = data.palette[top:sub(x, x)]
      local bottom_color = data.palette[bottom:sub(x, x)]
      if top_color and bottom_color then
        push("▀", top_color, bottom_color)
      elseif top_color then
        push("▀", top_color, nil)
      elseif bottom_color then
        push("▄", bottom_color, nil)
      else
        push(" ", nil, nil)
      end
    end
    out[r + 1] = runs
  end

  specs_cache[key] = out
  return out
end

local hl_cache = {}
local hl_count = 0
local hl_generation = 0

local function whale_hl(entry, fg, bg)
  local bg_value = bg or entry.bg
  local key = tostring(fg) .. ":" .. tostring(bg_value)
  local name = hl_cache[key]
  if name then
    return name
  end
  hl_count = hl_count + 1
  name = "DSHInlineMascotHL" .. hl_count
  api.nvim_set_hl(0, name, { fg = fg, bg = bg_value })
  hl_cache[key] = name
  return name
end

function M.reset_highlights()
  hl_cache = {}
  hl_count = 0
  hl_generation = hl_generation + 1
end

---Plain text rows and highlight runs for the floating mascot window.
---Transparent cells are spaces and rely on the float's Normal background.
---@return string[] lines
---@return table[] highlights { group, row0, start_byte, end_byte }
function M.float_frame(entry, anim, index, rows)
  local specs = specs_for(anim, index, rows)
  local lines, highlights = {}, {}

  for r, runs in ipairs(specs) do
    local parts = {}
    local byte_col = 0
    for _, run in ipairs(runs) do
      local text = string.rep(run.char, run.n)
      if run.fg ~= nil then
        local group = whale_hl(entry, run.fg, run.bg)
        highlights[#highlights + 1] = { group, r - 1, byte_col, byte_col + #text }
      end
      parts[#parts + 1] = text
      byte_col = byte_col + #text
    end
    lines[r] = table.concat(parts)
  end

  return lines, highlights
end

local timing_cache = {}

local function timing(anim)
  local cached = timing_cache[anim]
  if cached then
    return cached
  end
  local frames = data.animations[anim] or data.animations.idle
  local ends, total = {}, 0
  for i, frame in ipairs(frames) do
    total = total + frame.dur
    ends[i] = total
  end
  cached = { ends = ends, total = total, count = #frames }
  timing_cache[anim] = cached
  return cached
end

---Frame index and delay until the next frame. `finished` is only meaningful
---for the one-shot `happy` animation.
function M.frame(anim, elapsed)
  local t = timing(anim)
  if t.total <= 0 then
    return 1, 1000, false
  end
  elapsed = math.max(0, elapsed)
  if elapsed >= t.total then
    if anim == "happy" then
      return t.count, 0, true
    end
    elapsed = elapsed % t.total
  end
  for i = 1, t.count do
    local stop = t.ends[i]
    if elapsed < stop then
      return i, math.max(16, stop - elapsed), false
    end
  end
  return t.count, math.max(16, t.total - elapsed), false
end

local function now_ms()
  return vim.uv.hrtime() / 1e6
end

---Current animation name, frame index and delay for one entry, advancing a
---finished one-shot `happy` pass into the looping `idle` animation.
function M.current(entry)
  local m = entry.mascot
  if not m then
    m = { anim = entry.reply and "idle" or "thinking", started = now_ms() }
    entry.mascot = m
  end
  local now = now_ms()
  if m.anim == "happy" then
    local _, _, finished = M.frame("happy", now - m.started)
    if finished then
      m.anim = "idle"
      m.started = now
    end
  end
  local index, delay = M.frame(m.anim, now - m.started)
  return m.anim, index, delay
end

local driver_ns = api.nvim_create_namespace("dsh_inline_mascot_float")

local driver = {
  entries = nil,
  active = nil,
  timer = nil,
  refresh_timer = nil,
  float = nil,
}

---Wire the driver to the inline entry layer.
---@param opts { entries: fun(): table[] }
function M.attach(opts)
  driver.entries = opts.entries
end

local function stop_driver_timer()
  if driver.timer then
    pcall(vim.fn.timer_stop, driver.timer)
    driver.timer = nil
  end
end

local function close_float()
  local float = driver.float
  driver.float = nil
  if not float then
    return
  end
  if float.win and api.nvim_win_is_valid(float.win) then
    pcall(api.nvim_win_set_config, float.win, { hide = true })
    pcall(api.nvim_win_close, float.win, true)
  end
  if float.buf and api.nvim_buf_is_valid(float.buf) then
    pcall(api.nvim_buf_delete, float.buf, { force = true })
  end
end

local function entry_distance(entry)
  local current_buf = api.nvim_get_current_buf()
  if entry.bufnr == current_buf then
    local line = api.nvim_win_get_cursor(0)[1]
    return math.min(
      math.abs(line - entry.selection.first),
      math.abs(line - entry.selection.last),
      math.abs(line - entry.anchor)
    )
  end

  local best = math.huge
  for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
    if api.nvim_win_get_buf(win) == entry.bufnr then
      local ok, pos = pcall(vim.fn.screenpos, win, entry.anchor, 1)
      if ok and pos and pos.row and pos.row > 0 then
        local distance = math.abs(pos.row - vim.fn.screenrow()) * 1000 + math.abs((pos.col or 1) - vim.fn.screencol())
        if distance < best then
          best = distance
        end
      end
    end
  end
  return best
end

local card_geometry

local function pick_entry()
  if not M.enabled() or not driver.entries then
    return nil
  end

  local current_buf = api.nvim_get_current_buf()
  local best, best_distance
  local fallback, fallback_distance
  for _, entry in ipairs(driver.entries()) do
    if entry.alive and M.fits(util.reply_text_width(entry.bufnr)) then
      local geom = card_geometry(entry)
      if geom and geom.visible_bottom - geom.visible_top + 1 >= M.min_rows then
        local distance = entry_distance(entry)
        if entry.bufnr == current_buf then
          if not best or distance < best_distance then
            best, best_distance = entry, distance
          end
        elseif not fallback or distance < fallback_distance then
          fallback, fallback_distance = entry, distance
        end
      end
    end
  end
  return best or fallback
end

---Screen geometry for a mascot of `float_rows` rows inside `entry`'s card.
---Returns 0-based editor coordinates for `nvim_open_win`.
card_geometry = function(entry)
  local side_above = vim.g.dsh_inline_reply_side == "above"
  local height = entry.virt_height or 0
  if height <= 0 then
    return nil
  end
  for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
    if api.nvim_win_get_buf(win) == entry.bufnr then
      local ok, info = pcall(vim.fn.getwininfo, win)
      info = ok and info[1] or nil
      if info and info.topline and info.botline then
        local win_top = info.winrow + (info.winbar or 0)
        local win_bottom = win_top + info.height - 1
        local col = info.wincol + (info.textoff or 0)

        local ok_anchor, anchor_pos = pcall(vim.fn.screenpos, win, entry.anchor, 1)
        local anchor_row = ok_anchor and anchor_pos and anchor_pos.row or 0
        if anchor_row == 0 and entry.anchor == info.topline then
          anchor_row = win_top
        end

        local card_top, card_bottom
        if side_above then
          if anchor_row > 0 then
            card_bottom = anchor_row - 1
            card_top = card_bottom - height + 1
          elseif entry.anchor > info.botline then
            local ok_prev, prev_pos = pcall(vim.fn.screenpos, win, info.botline, 1)
            if not (ok_prev and prev_pos and prev_pos.row and prev_pos.row < win_bottom) then
              return nil
            end
            card_top = win_top
            card_bottom = win_bottom
          else
            return nil
          end
        else
          if anchor_row > 0 then
            card_top = anchor_row + 1
            card_bottom = card_top + height - 1
          elseif entry.anchor < info.topline then
            local ok_next, next_pos = pcall(vim.fn.screenpos, win, info.topline, 1)
            if not (ok_next and next_pos and next_pos.row) then
              return nil
            end
            card_top = win_top
            if next_pos.row == 0 then
              -- The block fills the viewport; the next buffer line is below it.
              card_bottom = win_bottom
            elseif next_pos.row <= win_top then
              return nil
            else
              card_bottom = math.min(next_pos.row - 1, card_top + height - 1)
            end
          else
            return nil
          end
        end

        local visible_top = math.max(card_top, win_top)
        local visible_bottom = math.min(card_bottom, win_bottom)
        if visible_bottom < visible_top then
          return nil
        end
        return {
          win = win,
          card_top = card_top,
          card_bottom = card_bottom,
          visible_top = visible_top,
          visible_bottom = visible_bottom,
          col = col,
        }
      end
    end
  end
  return nil
end

local function float_valid(float)
  return float
    and float.win
    and api.nvim_win_is_valid(float.win)
    and float.buf
    and api.nvim_buf_is_valid(float.buf)
end

local function ensure_float(entry, rows, row, col)
  local float = driver.float
  if float_valid(float) then
    if float.entry ~= entry then
      float.entry = entry
      float.key = nil
      vim.wo[float.win].winhl = "Normal:" .. entry.groups.reply
    end
    if float.rows ~= rows then
      pcall(api.nvim_win_set_config, float.win, { width = NATIVE_WIDTH, height = rows })
      float.rows = rows
      float.key = nil
    end
    return float
  end
  close_float()

  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].swapfile = false
  local blanks = {}
  for i = 1, rows do
    blanks[i] = string.rep(" ", NATIVE_WIDTH)
  end
  api.nvim_buf_set_lines(buf, 0, -1, false, blanks)

  local ok, win = pcall(api.nvim_open_win, buf, false, {
    relative = "editor",
    row = row,
    col = col,
    width = NATIVE_WIDTH,
    height = rows,
    style = "minimal",
    focusable = false,
    noautocmd = true,
    zindex = 40,
    border = "none",
  })
  if not ok or not win then
    pcall(api.nvim_buf_delete, buf, { force = true })
    return nil
  end

  vim.wo[win].winhl = "Normal:" .. entry.groups.reply
  vim.wo[win].wrap = false
  vim.wo[win].cursorline = false
  vim.wo[win].winblend = 0
  vim.bo[buf].modifiable = false

  float = { win = win, buf = buf, entry = entry, rows = rows, row = row, col = col, key = nil }
  driver.float = float
  return float
end

local function do_update(entry, anim, index)
  if not entry or not entry.alive then
    close_float()
    return
  end

  local geom = card_geometry(entry)
  if not geom then
    close_float()
    return
  end

  local visible_height = geom.visible_bottom - geom.visible_top + 1
  if visible_height < M.min_rows then
    close_float()
    return
  end

  local desired = entry.mascot_rows or M.min_rows
  local rows = math.min(desired, visible_height)
  rows = math.min(M.max_rows, math.max(M.min_rows, rows))
  local row = math.min(math.max(geom.card_top, geom.visible_top), geom.visible_bottom - rows + 1)
  row = math.max(row, geom.card_top)
  if row + rows - 1 > geom.visible_bottom then
    close_float()
    return
  end

  local float = ensure_float(entry, rows, row - 1, geom.col - 1)
  if not float then
    return
  end

  local key = table.concat({ entry.id, anim, index, rows, hl_generation, entry.bg }, ":")
  if float.key ~= key then
    local lines, highlights = M.float_frame(entry, anim, index, rows)
    vim.bo[float.buf].modifiable = true
    api.nvim_buf_set_lines(float.buf, 0, -1, false, lines)
    api.nvim_buf_clear_namespace(float.buf, driver_ns, 0, -1)
    for _, h in ipairs(highlights) do
      api.nvim_buf_add_highlight(float.buf, driver_ns, h[1], h[2], h[3], h[4])
    end
    vim.bo[float.buf].modifiable = false
    float.key = key
  end

  if float.row ~= row - 1 or float.col ~= geom.col - 1 or float.rows ~= rows then
    pcall(api.nvim_win_set_config, float.win, {
      relative = "editor",
      row = row - 1,
      col = geom.col - 1,
      width = NATIVE_WIDTH,
      height = rows,
    })
    float.row, float.col = row - 1, geom.col - 1
  end
end

local updating_float = false

local function update_float(entry, anim, index)
  if updating_float then
    return
  end
  updating_float = true
  local ok, err = pcall(do_update, entry, anim, index)
  updating_float = false
  if not ok then
    vim.notify("[DSH inline] mascot: " .. tostring(err), vim.log.levels.DEBUG)
  end
end

local schedule_tick

local function tick()
  if not M.enabled() then
    driver.active = nil
    stop_driver_timer()
    close_float()
    return
  end
  local entry = driver.active
  if
    not entry
    or not entry.alive
    or not card_geometry(entry)
    or not M.fits(util.reply_text_width(entry.bufnr))
  then
    M.refresh()
    return
  end
  local anim, index, delay = M.current(entry)
  update_float(entry, anim, index)
  if driver.active == entry then
    schedule_tick(math.max(16, math.floor(delay + 0.5)))
  end
end

schedule_tick = function(delay)
  stop_driver_timer()
  driver.timer = vim.fn.timer_start(delay, function()
    driver.timer = nil
    vim.schedule(tick)
  end)
end

---Pick the visible card nearest the cursor and keep its floating mascot
---positioned inside the visible part of that card.
function M.refresh()
  if not M.enabled() then
    driver.active = nil
    stop_driver_timer()
    close_float()
    return
  end

  local active = pick_entry()
  if active ~= driver.active then
    driver.active = active
  end

  if active then
    local anim, index = M.current(active)
    update_float(active, anim, index)
    if not driver.timer then
      schedule_tick(0)
    end
  else
    close_float()
    stop_driver_timer()
  end
end

---Reposition the existing float without re-picking the entry. Cheap enough to
---call directly from WinScrolled/CursorMoved.
function M.on_scroll()
  local entry = driver.active
  if entry and entry.alive then
    local anim, index = M.current(entry)
    update_float(entry, anim, index)
  end
end

function M.debounce_refresh()
  if driver.refresh_timer then
    pcall(vim.fn.timer_stop, driver.refresh_timer)
  end
  driver.refresh_timer = vim.fn.timer_start(50, function()
    driver.refresh_timer = nil
    vim.schedule(M.refresh)
  end)
end

---Forget the active card before it is removed from the entry list.
function M.on_clear(entry)
  if driver.active == entry then
    driver.active = nil
    close_float()
    stop_driver_timer()
  end
end

---Stop all driver timers and drop the active card (used when toggling off).
function M.stop()
  driver.active = nil
  close_float()
  stop_driver_timer()
  if driver.refresh_timer then
    pcall(vim.fn.timer_stop, driver.refresh_timer)
    driver.refresh_timer = nil
  end
end

return M
