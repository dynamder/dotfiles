--[[ ==========================================================================
     theme.lua — reuse the Alacritty theme collection in WezTerm
     --------------------------------------------------------------------------
     WezTerm ships a built-in colour-scheme list, but none of them are the exact
     palette Alacritty is using. This module reads an Alacritty theme file
     (*.toml from https://github.com/alacritty/alacritty-theme) and converts it
     into a WezTerm `colors` table, so both terminals stay identical.

     Rosé Pine is only the fallback (and the default `THEME` in wezterm.lua);
     any name from the Alacritty themes/ directory works.

     WezTerm 20240203 does not expose `wezterm.serde`, so the small amount of
     TOML we need (section headers + `key = "value"` pairs) is parsed by hand.

     Usage:
         local theme = require('theme').load('rose-pine')
         config.colors = theme.colors
     ========================================================================== ]]

local M = {}

-- Where the Alacritty theme files live. `alacritty/` in this repository is
-- linked to %APPDATA%\alacritty by install.ps1, so both terminals read the very
-- same *.toml files (vendored from alacritty/alacritty-theme, flat layout).
local appdata = os.getenv('APPDATA')
M.theme_dir = appdata and (appdata .. '\\alacritty\\themes\\')
  or 'C:\\Users\\atomt\\AppData\\Roaming\\alacritty\\themes\\'

-- Rosé Pine. Used when the .toml cannot be read or parsed, so a broken theme
-- path can never leave you with an unusable terminal.
local FALLBACK = {
  primary = { background = '#191724', foreground = '#e0def4' },
  cursor = { text = '#e0def4', cursor = '#524f67' },
  selection = { text = '#e0def4', background = '#403d52' },
  normal = {
    black = '#26233a', red = '#eb6f92', green = '#31748f', yellow = '#f6c177',
    blue = '#9ccfd8', magenta = '#c4a7e7', cyan = '#ebbcba', white = '#e0def4',
  },
  bright = {
    black = '#6e6a86', red = '#eb6f92', green = '#31748f', yellow = '#f6c177',
    blue = '#9ccfd8', magenta = '#c4a7e7', cyan = '#ebbcba', white = '#e0def4',
  },
}

-- ── tiny helpers (no bitwise operators: works on Lua 5.1 / 5.4 alike) ───────

local function to_rgb(hex)
  if type(hex) ~= 'string' then return nil end
  hex = hex:gsub('^#', '')
  if #hex == 3 then hex = hex:gsub('(.)', '%1%1') end
  if #hex ~= 6 then return nil end
  local n = tonumber(hex, 16)
  if not n then return nil end
  return math.floor(n / 65536) % 256, math.floor(n / 256) % 256, n % 256
end

local function to_hex(r, g, b)
  local function clamp(v) return math.max(0, math.min(255, math.floor(v + 0.5))) end
  return string.format('#%02x%02x%02x', clamp(r), clamp(g), clamp(b))
end

-- Blend `a` towards `b`; t = 0 keeps a, t = 1 gives b.
local function blend(a, b, t)
  local ar, ag, ab = to_rgb(a)
  local br, bg, bb = to_rgb(b)
  if not ar or not br then return a end
  return to_hex(ar + (br - ar) * t, ag + (bg - ag) * t, ab + (bb - ab) * t)
end

M.blend = blend

-- ── TOML reading ───────────────────────────────────────────────────────────

-- Strip a trailing comment without touching `#` inside a quoted value.
local function strip_comment(line)
  local i = 1
  while true do
    local hash = line:find('#', i, true)
    if not hash then return line end
    local before = line:sub(1, hash - 1)
    local _, quotes = before:gsub('"', '')
    if quotes % 2 == 0 then
      return line:sub(1, hash - 1)
    end
    i = hash + 1
  end
end

-- Parse the subset of TOML used by Alacritty themes. Returns a nested table.
function M.parse(text)
  local root = {}
  local section = root

  for raw in tostring(text):gmatch('[^\r\n]+') do
    local line = strip_comment(raw):gsub('^%s+', ''):gsub('%s+$', '')
    if line ~= '' then
      local header = line:match('^%[%[?([^%]]+)%]%]?$')
      if header then
        section = root
        for part in header:gmatch('[^%.]+') do
          part = part:gsub('^%s+', ''):gsub('%s+$', '')
          section[part] = section[part] or {}
          section = section[part]
        end
      else
        local key, value = line:match('^([%w_%-%.]+)%s*=%s*(.+)$')
        if key then
          value = value:gsub('%s+$', '')
          local quoted = value:match('^"(.*)"$') or value:match("^'(.*)'$")
          if quoted then
            section[key] = quoted
          elseif value ~= 'None' and value ~= 'none' and value ~= 'nil' then
            local n = tonumber(value)
            section[key] = n or value:gsub('^%[', ''):gsub('%]$', '')
          end
          -- `None` values are simply left unset so the fallback applies.
        end
      end
    end
  end

  return root
end

-- Read + parse a theme file. Returns nil when it is missing or unreadable.
function M.read(path)
  local ok, f = pcall(io.open, path, 'r')
  if not ok or not f then return nil end
  local text = f:read '*a'
  f:close()
  if not text or #text == 0 then return nil end

  local ok2, parsed = pcall(M.parse, text)
  if not ok2 or type(parsed) ~= 'table' then return nil end
  return parsed.colors or parsed
end

-- ── Alacritty palette -> WezTerm color table ───────────────────────────────

-- `c` is the parsed [colors] table (from a theme file, or FALLBACK).
function M.to_wezterm(c)
  c = c or {}
  local primary = c.primary or {}
  local cursor = c.cursor or {}
  local vimode = c.vi_mode_cursor or {}
  local selection = c.selection or {}
  local normal = c.normal or {}
  local bright = c.bright or {}
  local search = c.search or {}
  local matches = search.matches or {}
  local focused = search.focused_match or {}
  local hints = c.hints or {}
  local hints_start = hints.start or {}

  local bg = primary.background or FALLBACK.primary.background
  local fg = primary.foreground or FALLBACK.primary.foreground
  local accent = focused.background or bright.magenta or normal.magenta or fg
  local raise_hi = 0.13

  local colors = {
    foreground = fg,
    background = bg,

    -- cursor / selection, straight from the Alacritty theme
    cursor_bg = cursor.cursor or vimode.cursor or fg,
    cursor_fg = cursor.text or vimode.text or bg,
    cursor_border = cursor.cursor or fg,
    selection_fg = selection.text or fg,
    selection_bg = selection.background or bright.black or bg,

    -- pane chrome
    split = normal.black or blend(bg, fg, raise_hi),
    scrollbar_thumb = selection.background or blend(bg, fg, 0.25),
    compose_cursor = bright.cyan or normal.cyan or fg,
    visual_bell = selection.background or blend(bg, fg, 0.2),

    -- ANSI palette
    ansi = {
      normal.black or FALLBACK.normal.black,
      normal.red or FALLBACK.normal.red,
      normal.green or FALLBACK.normal.green,
      normal.yellow or FALLBACK.normal.yellow,
      normal.blue or FALLBACK.normal.blue,
      normal.magenta or FALLBACK.normal.magenta,
      normal.cyan or FALLBACK.normal.cyan,
      normal.white or FALLBACK.normal.white,
    },
    brights = {
      bright.black or normal.black or FALLBACK.bright.black,
      bright.red or normal.red or FALLBACK.bright.red,
      bright.green or normal.green or FALLBACK.bright.green,
      bright.yellow or normal.yellow or FALLBACK.bright.yellow,
      bright.blue or normal.blue or FALLBACK.bright.blue,
      bright.magenta or normal.magenta or FALLBACK.bright.magenta,
      bright.cyan or normal.cyan or FALLBACK.bright.cyan,
      bright.white or normal.white or FALLBACK.bright.white,
    },

    -- copy-mode / search highlights (mapped from Alacritty's search colors).
    -- These fields take a ColorSpec, hence the `{ Color = ... }` wrapper.
    copy_mode_active_highlight_bg = { Color = focused.background or selection.background or bg },
    copy_mode_active_highlight_fg = { Color = focused.foreground or bg },
    copy_mode_inactive_highlight_bg = { Color = matches.background or selection.background or bg },
    copy_mode_inactive_highlight_fg = { Color = matches.foreground or fg },

    -- Alacritty "hints" == WezTerm Quick Select (Ctrl+Shift+Space).
    -- Alacritty paints the hint *label* with hints.start and the rest of the
    -- match with hints.end. In most themes those tones sit within a hair of the
    -- terminal background, so the label is drawn as an accent-coloured pill
    -- (dark text on the theme accent = readable at a glance) and only the
    -- matched text keeps the Alacritty hint tone.
    quick_select_label_bg = { Color = accent },
    quick_select_label_fg = { Color = bg },
    quick_select_match_bg = { Color = hints_start.background or selection.background or bg },
    quick_select_match_fg = { Color = hints_start.foreground or fg },
  }

  -- Native tab bar: the bar itself is a slightly raised tint of the theme
  -- background, while the *active* tab keeps the plain background so that it
  -- visually merges with the terminal content below it (the Windows Terminal /
  -- VS Code look). Also drives `window_frame` in wezterm.lua via `palette`.
  local bar = blend(bg, fg, 0.06)
  local bar_strong = blend(bg, fg, 0.12)
  local dim = bright.black or blend(fg, bg, 0.45)

  colors.tab_bar = {
    background = bar,
    active_tab = {
      bg_color = bg,      -- merges with the terminal content
      fg_color = fg,
      intensity = 'Bold',
    },
    inactive_tab = {
      bg_color = bar,
      fg_color = dim,
    },
    inactive_tab_hover = {
      bg_color = bar_strong,
      fg_color = fg,
      italic = false,
    },
    new_tab = {
      bg_color = bar,
      fg_color = dim,
    },
    new_tab_hover = {
      bg_color = bar_strong,
      fg_color = accent,
      italic = false,
    },
    -- divider between inactive tabs (native tab bar only)
    inactive_tab_edge = bar,
  }

  local palette = {
    bg = bg,
    fg = fg,
    dim = dim,
    accent = accent,
    bar = bar,               -- tab-bar background
    raised = bar_strong,     -- borders / hover
    hover = blend(bg, fg, 0.18),
  }

  return colors, palette
end

-- ── public entry point ─────────────────────────────────────────────────────

-- load('rose-pine') -> { colors = <wezterm colors>, palette = {...},
--                        source = 'file' | 'fallback', path = <tried path> }
function M.load(name)
  name = name or 'rose-pine'
  local path = M.theme_dir .. name .. '.toml'

  local parsed = M.read(path)
  local source = 'file'
  if not parsed then
    parsed = FALLBACK
    source = 'fallback'
  end

  local colors, palette = M.to_wezterm(parsed)
  return {
    name = name,
    path = path,
    source = source,
    colors = colors,
    palette = palette,
  }
end

return M
