-- Card chrome for an inline reply: highlight groups, status block, builtin
-- (non-leaf) markdown fallback. This module never touches extmarks or timers.
local M = {}

local api = vim.api
local uv = vim.uv
local fmt = string.format
local util = require("dsh.inline.util")

function M.entry_groups(id)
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

function M.apply_entry_highlights(entry)
  local dark = vim.o.background ~= "light"
  local normal = util.get_hl("Normal")
  local normal_bg = normal.bg or (dark and 0x1e1e2e or 0xf5f5f5)
  local normal_fg = normal.fg or (dark and 0xd8dee9 or 0x1f2328)
  local border = util.get_hl("Comment").fg or entry.accent
  local code = util.get_hl("String").fg or border
  local heading = util.get_hl("Function").fg or entry.accent

  entry.bg = util.to_color(vim.g.dsh_inline_reply_bg)
    or util.blend(normal_bg, entry.accent, dark and 0.18 or 0.12)
  entry.fg = normal_fg
  entry.ansi_groups = {}
  entry.ansi_count = 0
  entry.hl_generation = (entry.hl_generation or 0) + 1
  entry.content_cache = nil
  entry.layout = nil

  local g = entry.groups
  api.nvim_set_hl(0, g.reply, { bg = entry.bg, fg = normal_fg })
  api.nvim_set_hl(0, g.border, { bg = entry.bg, fg = border })
  api.nvim_set_hl(0, g.label, { bg = entry.bg, fg = heading, bold = true })
  api.nvim_set_hl(0, g.heading, { bg = entry.bg, fg = heading, bold = true })
  api.nvim_set_hl(0, g.code, { bg = entry.bg, fg = code })
  api.nvim_set_hl(0, g.hint, { bg = entry.bg, fg = border, italic = true })
  api.nvim_set_hl(0, g.sel, { bg = entry.bg })
end

function M.reply_chunks(entry, text, hl_group, content_width)
  local padding = math.max(0, content_width - vim.fn.strdisplaywidth(text))
  return {
    { "▏" .. util.NBSP, entry.groups.border },
    { util.harden(text), hl_group },
    { util.space_text(padding), entry.groups.reply },
  }
end

function M.build_status_lines(entry, content_width)
  local elapsed = math.floor((uv.hrtime() - entry.started) / 1e9)
  local lines = {}

  local function push(text, hl_group)
    for _, wrapped in ipairs(util.split_by_width(text, content_width)) do
      table.insert(lines, M.reply_chunks(entry, wrapped, hl_group, content_width))
    end
  end

  push(fmt("%s · 正在处理… %ds", entry.label, elapsed), entry.groups.label)
  push("", entry.groups.reply)
  push(
    fmt(
      "context lines %d-%d · edit lines %d-%d",
      entry.context.first,
      entry.context.last,
      entry.edit.first,
      entry.edit.last
    ),
    entry.groups.hint
  )
  push(
    fmt(
      "%s 清除 · %s 折叠 · :DSHInlineReplyClear",
      util.status_key(),
      util.leader_key("af")
    ),
    entry.groups.hint
  )
  return lines
end

---Collapsed card: one static summary line plus a key hint. No rail and no
---animation; the mascot skips folded entries entirely.
function M.build_fold_lines(entry, content_width)
  local lines = {}
  local function push(text, hl_group, hl_glyph)
    for index, wrapped in ipairs(util.split_by_width(text, math.max(4, content_width - 2))) do
      local padding = math.max(0, content_width - vim.fn.strdisplaywidth(wrapped) - 2)
      lines[#lines + 1] = {
        { (index == 1 and "▸" or " ") .. util.NBSP, hl_glyph or entry.groups.border },
        { util.harden(wrapped), hl_group },
        { util.space_text(padding), entry.groups.reply },
      }
    end
  end

  if entry.reply then
    local count = 0
    for _ in vim.gsplit(entry.reply, "\n", { plain = true }) do
      count = count + 1
    end
    push(fmt("%s · 已折叠 · %d 行", entry.label, count), entry.groups.label)
  else
    local elapsed = math.floor((uv.hrtime() - entry.started) / 1e9)
    push(fmt("%s · 正在处理… %ds", entry.label, elapsed), entry.groups.label)
  end
  push(fmt("%s 展开 · %s 清除", util.leader_key("af"), util.status_key()), entry.groups.hint, entry.groups.hint)
  return lines
end

function M.build_builtin_lines(entry, reply, content_width)
  local lines = {}
  local function push(text, hl_group)
    for _, wrapped in ipairs(util.split_by_width(text, content_width)) do
      table.insert(lines, M.reply_chunks(entry, wrapped, hl_group, content_width))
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
  push(util.status_key() .. " 清除 · :DSHInlineReplyClear", entry.groups.hint)
  return lines
end

return M
