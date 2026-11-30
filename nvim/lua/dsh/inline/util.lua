-- Shared helpers for the inline reply card: colors, display width, status key.
local M = {}

local api = vim.api

local XTERM_16 = {
  0x000000, 0xcd0000, 0x00cd00, 0xcdcd00,
  0x0000ee, 0xcd00cd, 0x00cdcd, 0xe5e5e5,
  0x7f7f7f, 0xff0000, 0x00ff00, 0xffff00,
  0x5c5cff, 0xff00ff, 0x00ffff, 0xffffff,
}

M.NBSP = "\194\160"

---Neovim may trim whitespace at virt_lines chunk boundaries, leaving the
---underlying buffer visible as black gaps. Non-breaking spaces are not
---whitespace to that code path but still render one cell wide.
function M.space_text(count)
  return string.rep(M.NBSP, count)
end

function M.harden(text)
  return (text:gsub(" ", M.NBSP))
end

function M.get_hl(name)
  local h = api.nvim_get_hl(0, { name = name, link = false })
  if h.bg == nil and h.fg == nil then
    h = api.nvim_get_hl(0, { name = name })
  end
  return h
end

function M.to_color(value)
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

local function channel(color, divisor)
  return math.floor(color / divisor) % 256
end

function M.blend(a, b, ratio)
  local r = math.floor(channel(a, 65536) * (1 - ratio) + channel(b, 65536) * ratio)
  local g = math.floor(channel(a, 256) * (1 - ratio) + channel(b, 256) * ratio)
  local b_ = math.floor(channel(a, 1) * (1 - ratio) + channel(b, 1) * ratio)
  return r * 65536 + g * 256 + b_
end

function M.xterm_color(index)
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

function M.split_by_width(text, width)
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

-- Prefer the current window's width when it actually shows `bufnr`: with the
-- same buffer in a split and an inline card, the card must fit the window the
-- user is looking at, not the first window that happens to show the buffer.
function M.reply_text_width(bufnr)
  local target
  local current = api.nvim_get_current_win()
  if api.nvim_win_get_buf(current) == bufnr then
    target = current
  else
    for _, win in ipairs(api.nvim_list_wins()) do
      if api.nvim_win_get_buf(win) == bufnr then
        target = win
        break
      end
    end
    target = target or current
  end
  local info = vim.fn.getwininfo(target)[1]
  local width = info and info.width or vim.o.columns
  local textoff = info and info.textoff or 0
  return math.max(16, width - textoff)
end

---Human-readable spelling of `<leader><suffix>` for hints inside the card.
function M.leader_key(suffix)
  local leader = vim.g.mapleader or "\\"
  return (leader == " " and "space " or leader) .. suffix
end

function M.status_key()
  return M.leader_key("ax")
end

return M
