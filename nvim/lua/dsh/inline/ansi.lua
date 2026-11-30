-- ANSI SGR -> Neovim highlight chunks for the inline reply card.
local M = {}

local api = vim.api
local util = require("dsh.inline.util")
local card = require("dsh.inline.card")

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
      style.fg = util.xterm_color(code - 30)
    elseif code >= 90 and code <= 97 then
      style.fg = util.xterm_color(code - 90 + 8)
    elseif code == 38 then
      local mode = codes[i + 1]
      if mode == 5 then
        style.fg = util.xterm_color(codes[i + 2])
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

---Move trailing whitespace to the next run so no mid-line chunk ends with a
---space. Some terminals leave unpainted cells at such chunk boundaries.
local function carry_trailing_spaces(chunks, entry)
  local out = {}
  local carry = ""
  for _, chunk in ipairs(chunks) do
    local text = carry .. chunk[1]
    carry = ""
    local trailing = text:match("%s+$")
    if trailing then
      text = text:sub(1, #text - #trailing)
      carry = trailing
    end
    if text ~= "" then
      out[#out + 1] = { text, chunk[2] }
    end
  end
  if carry ~= "" then
    out[#out + 1] = { carry, entry.groups.reply }
  end
  return out
end

local function ansi_line_chunks(entry, line, style, content_width)
  line = line:gsub("\r", ""):gsub("\t", "  ")
  local chunks = carry_trailing_spaces(parse_ansi(entry, line, style), entry)
  local width = 0
  for _, chunk in ipairs(chunks) do
    chunk[1] = util.harden(chunk[1])
    width = width + vim.fn.strdisplaywidth(chunk[1])
  end
  local out = { { "▏" .. util.NBSP, entry.groups.border } }
  vim.list_extend(out, chunks)
  table.insert(out, { util.space_text(math.max(0, content_width - width)), entry.groups.reply })
  return out
end

function M.build_ansi_lines(entry, ansi_lines, content_width)
  local lines = {
    card.reply_chunks(entry, entry.label, entry.groups.label, content_width),
    card.reply_chunks(entry, "", entry.groups.reply, content_width),
  }

  local style = { fg = nil, bold = false, italic = false, underline = false, strike = false }
  for _, line in ipairs(ansi_lines) do
    table.insert(lines, ansi_line_chunks(entry, line, style, content_width))
  end

  table.insert(lines, card.reply_chunks(entry, "", entry.groups.reply, content_width))
  table.insert(
    lines,
    card.reply_chunks(entry, util.status_key() .. " 清除 · :DSHInlineReplyClear", entry.groups.hint, content_width)
  )
  return lines
end

return M
