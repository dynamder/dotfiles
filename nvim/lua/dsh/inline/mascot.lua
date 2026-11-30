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

---0-based sprite row where a `rows`-tall crop starts.
---Centered near the face; clamped to the sprite and kept even so the
---half-block pairs retain the source art's alignment.
local function crop_start(rows)
  local height = rows * 2
  local max_start = data.height - height
  local start = math.max(0, math.min(max_start, 16 - rows))
  return start - start % 2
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
  local start = crop_start(rows)
  local out = {}

  for r = 0, rows - 1 do
    local top = source[start + r * 2 + 1] or ""
    local bottom = source[start + r * 2 + 2] or ""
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
end

local function whale_row_chunks(entry, runs)
  local chunks = {}
  for _, run in ipairs(runs) do
    local group
    if run.fg == nil then
      group = entry.groups.reply
    else
      group = whale_hl(entry, run.fg, run.bg)
    end
    chunks[#chunks + 1] = { string.rep(run.char, run.n), group }
  end
  return chunks
end

---Compose the whale column and the already-rendered card content.
---@param entry table
---@param anim string
---@param index integer
---@param rows integer 8..15
---@param content_lines table[] chunk lists, each already starts with "▏ "
---@param content_width integer text width of the content area
function M.compose(entry, anim, index, rows, content_lines, content_width)
  local specs = specs_for(anim, index, rows)
  local content_n = #content_lines
  local offset = content_n < rows and math.floor((rows - content_n) / 2) or 0
  local total = math.max(rows, content_n + offset)
  local lines = {}

  for row = 1, total do
    local line = {}
    if row <= rows then
      vim.list_extend(line, whale_row_chunks(entry, specs[row]))
    else
      line[#line + 1] = { string.rep(" ", NATIVE_WIDTH), entry.groups.reply }
    end
    line[#line + 1] = { " ", entry.groups.reply }

    local content_index = row - offset
    if content_index >= 1 and content_index <= content_n then
      vim.list_extend(line, content_lines[content_index])
    else
      line[#line + 1] = { "▏ ", entry.groups.border }
      line[#line + 1] = { string.rep(" ", content_width), entry.groups.reply }
    end
    lines[row] = line
  end

  return lines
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

local driver = {
  entries = nil,
  render = nil,
  active = nil,
  timer = nil,
  refresh_timer = nil,
}

---Wire the driver to the inline entry layer.
---@param opts { entries: fun(): table[], render: fun(entry: table) }
function M.attach(opts)
  driver.entries = opts.entries
  driver.render = opts.render
end

local function stop_driver_timer()
  if driver.timer then
    pcall(vim.fn.timer_stop, driver.timer)
    driver.timer = nil
  end
end

local function entry_visible(entry)
  if not entry.alive or not api.nvim_buf_is_valid(entry.bufnr) then
    return false
  end
  local height = entry.virt_height or 0
  if height <= 0 then
    return false
  end
  local anchor = entry.anchor
  local first, last
  if vim.g.dsh_inline_reply_side == "above" then
    first = anchor - height
    last = anchor - 1
  else
    first = anchor + 1
    last = anchor + height
  end
  for _, win in ipairs(api.nvim_list_wins()) do
    if api.nvim_win_get_buf(win) == entry.bufnr then
      local ok, info = pcall(vim.fn.getwininfo, win)
      info = ok and info[1] or nil
      if info and info.topline and info.botline then
        -- The anchor line being on screen is enough: `virt_lines` immediately
        -- above/below it are on screen too. The span check catches the case
        -- where only the virtual block itself is visible and the anchor has
        -- scrolled out.
        if anchor >= info.topline and anchor <= info.botline then
          return true
        end
        if last >= info.topline and first <= info.botline then
          return true
        end
      end
    end
  end
  return false
end

local function entry_distance(entry)
  local best = math.huge
  for _, win in ipairs(api.nvim_list_wins()) do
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
  if best < math.huge then
    return best
  end
  if entry.bufnr == api.nvim_get_current_buf() then
    local line = api.nvim_win_get_cursor(0)[1]
    return math.min(
      math.abs(line - entry.selection.first),
      math.abs(line - entry.selection.last),
      math.abs(line - entry.anchor)
    )
  end
  return math.huge
end

local function pick_entry()
  if not M.enabled() or not driver.entries then
    return nil
  end
  local best, best_distance
  for _, entry in ipairs(driver.entries()) do
    if entry.alive and entry_visible(entry) and M.fits(util.reply_text_width(entry.bufnr)) then
      local distance = entry_distance(entry)
      if not best or distance < best_distance then
        best, best_distance = entry, distance
      end
    end
  end
  return best
end

local schedule_tick

local function tick()
  if not M.enabled() then
    driver.active = nil
    stop_driver_timer()
    return
  end
  local entry = driver.active
  if
    not entry
    or not entry.alive
    or not entry_visible(entry)
    or not M.fits(util.reply_text_width(entry.bufnr))
  then
    M.refresh()
    return
  end
  local anim, index, delay = M.current(entry)
  local key = anim .. ":" .. index
  if key ~= entry.mascot_frame_key then
    entry.mascot_frame_key = key
    if driver.render then
      driver.render(entry)
    end
  end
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

---Pick the visible card nearest the cursor and keep its animation ticking.
function M.refresh()
  if not M.enabled() then
    local old = driver.active
    driver.active = nil
    stop_driver_timer()
    if old and old.alive and driver.render then
      driver.render(old)
    end
    return
  end

  local active = pick_entry()
  if active ~= driver.active then
    local old = driver.active
    driver.active = active
    if old and old.alive and driver.render then
      old.mascot_frame_key = nil
      driver.render(old)
    end
    if active and driver.render then
      active.mascot_frame_key = nil
      driver.render(active)
    end
  end

  if active then
    if not driver.timer then
      schedule_tick(0)
    end
  else
    stop_driver_timer()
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

function M.is_active(entry)
  return driver.active == entry
end

---Forget the active card before it is removed from the entry list.
function M.on_clear(entry)
  if driver.active == entry then
    driver.active = nil
    stop_driver_timer()
  end
end

---Stop all driver timers and drop the active card (used when toggling off).
function M.stop()
  driver.active = nil
  stop_driver_timer()
  if driver.refresh_timer then
    pcall(vim.fn.timer_stop, driver.refresh_timer)
    driver.refresh_timer = nil
  end
end

return M
