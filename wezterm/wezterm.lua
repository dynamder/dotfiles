--[[ ==========================================================================
     WezTerm — modern look, ported from the Alacritty configuration
     --------------------------------------------------------------------------
     Lives in  <dotfiles>\wezterm\wezterm.lua  (this repository)
     Exposed to WezTerm as  %USERPROFILE%\.config\wezterm  (junction -> wezterm/)

     Alacritty settings this file mirrors:
         font        Maple Mono NL NF CN (no ligatures), 12pt
         colours     ~/AppData/Roaming/alacritty/themes/themes/rose-pine.toml
         window      138x35, opacity 0.98 (now 0.95, still below 1.0 for the Acrylic backdrop), padding 5px
         shell       nu
     Everything else below is the "modernisation" pass: native (non-retro) tab
     bar with integrated window buttons, CJK/emoji fallbacks, bar cursor,
     no scroll bar, pane dimming, Windows-Terminal-style key bindings, ...

     Reload after editing:  Ctrl+Shift+R
     ========================================================================== ]]

local wezterm = require("wezterm")
local config = wezterm.config_builder()

-- ───────────────────────────── gpu backend ─────────────────────────────────
-- Nightly's WebGpu path is noticeably smoother for tab-bar/cursor animation on
-- Windows. If a driver update ever breaks it, delete this line (WezTerm falls
-- back to OpenGL) or set it to 'OpenGl'.
config.front_end = "WebGpu"

-- ───────────────────────────── theme ───────────────────────────────────────
-- Colours are read from the very same Alacritty theme file Alacritty uses, so
-- both terminals render an identical palette. Swap the name for any file in
-- C:\Users\atomt\AppData\Roaming\alacritty\themes\themes\ — e.g.
--   'catppuccin_mocha'  'tokyo_night'  'gruvbox_dark'  'kanagawa_wave'
local THEME = "rose-pine"

local theme = require("theme").load(THEME)
local pal = theme.palette

config.colors = theme.colors

-- ───────────────────────────── font ────────────────────────────────────────
config.font = wezterm.font_with_fallback({
	-- Same size as Alacritty. "NL" is Maple Mono's no-ligature build; the NF CN
	-- cut also carries the Nerd Font icons and 2:1-aligned CJK glyphs, so one
	-- family covers Latin, icons and Chinese/Japanese text.
	{ family = "Maple Mono NL NF CN", weight = "Regular", style = "Normal" },
	-- Fallbacks for what that cut lacks: emoji and rare CJK. Missing families
	-- are ignored, so the list is safe to keep even if a font is uninstalled.
	"Symbols Nerd Font Mono",
	"Microsoft YaHei",
	"Noto Sans SC",
	"Segoe UI Emoji",
})
config.font_size = 12.0
-- A little extra breathing room between lines; 1.0 is WezTerm's default.
config.line_height = 1.05

-- ───────────────────────────── window ──────────────────────────────────────
config.initial_cols = 138
config.initial_rows = 35
-- Windows 11 (build 26200 here) blur-behind. Acrylic blurs whatever sits
-- behind the window; 'Mica' would only sample the desktop wallpaper and
-- 'Tabbed' would follow the tab colour. Backdrop effects need opacity < 1.0
-- to be visible at all, hence 0.95 instead of Alacritty's 0.98.
config.window_background_opacity = 0.88
config.win32_system_backdrop = "Acrylic"
config.text_background_opacity = 1.0 -- keep text fully opaque
config.window_padding = { left = 12, right = 12, top = 10, bottom = 10 }
config.adjust_window_size_when_changing_font_size = false
config.window_close_confirmation = "NeverPrompt"

-- Custom-drawn window buttons merged into the tab bar (no old-style title bar).
config.window_decorations = "INTEGRATED_BUTTONS|RESIZE"
config.integrated_title_buttons = { "Hide", "Maximize", "Close" }
config.window_frame = {
	font = wezterm.font({ family = "Maple Mono NL NF CN", weight = "Bold" }),
	-- Native tab bar height/label size. Windows defaults this to 10.0, which is
	-- why the bar feels cramped out of the box.
	font_size = 13.0,
	active_titlebar_bg = pal.bar,
	inactive_titlebar_bg = pal.bar,
	active_titlebar_fg = pal.fg,
	inactive_titlebar_fg = pal.dim,
	active_titlebar_border_bottom = pal.raised,
	inactive_titlebar_border_bottom = pal.bar,
	button_fg = pal.dim,
	button_bg = pal.bar,
	button_hover_fg = pal.fg,
	button_hover_bg = pal.hover,
	border_left_color = pal.bar,
	border_right_color = pal.bar,
	border_top_color = pal.bar,
	border_bottom_color = pal.bar,
}

-- ───────────────────────────── tab bar ─────────────────────────────────────
-- `use_fancy_tab_bar = true` selects WezTerm's *native* tab bar (padded tabs,
-- per-tab close button, roomier strip). Setting it to false gives the plain
-- retro strip, which is what looked cramped.
-- The colours themselves come from the tab_bar table built in
-- theme.lua.
--
-- NOTE: bar.wezterm at the bottom of this file takes the tab bar over and
-- forces `use_fancy_tab_bar = false` + a top strip, so the fancy settings
-- below currently apply only if that plugin is removed.
config.use_fancy_tab_bar = true
config.tab_bar_at_bottom = false
config.hide_tab_bar_if_only_one_tab = false -- required: hosts the window buttons
config.show_new_tab_button_in_tab_bar = true
config.show_tab_index_in_tab_bar = false -- no "1:" prefix in the label
config.tab_max_width = 34 -- retro bar only

-- ───────────────────────────── cursor ──────────────────────────────────────
config.default_cursor_style = "BlinkingBar"
config.cursor_thickness = "2px"
config.animation_fps = 60
config.max_fps = 120

-- ───────────────────────────── panes / scrollback ──────────────────────────
config.scrollback_lines = 10000
config.enable_scroll_bar = false
config.alternate_buffer_wheel_scroll_speed = 3
config.inactive_pane_hsb = {
	saturation = 0.9,
	brightness = 0.7,
}
-- colours of the pane-selector overlay (Ctrl+Shift+P -> pane selector)
config.pane_select_fg_color = pal.bg
config.pane_select_bg_color = pal.accent

-- ───────────────────────────── behaviour ───────────────────────────────────
config.audible_bell = "Disabled"
config.visual_bell = {
	fade_in_function = "EaseIn",
	fade_in_duration_ms = 60,
	fade_out_function = "EaseOut",
	fade_out_duration_ms = 120,
}
config.check_for_updates = false
config.enable_kitty_graphics = true -- image previews (yazi/viu/kitty tools)

-- Default shell: nushell. We were on `brush` only because the stable WezTerm
-- (20240203) scrolled the screen on every keystroke when nushell's OSC 133
-- semantic-prompt escapes were active. That bug is fixed in the nightly build
-- (20261129) we run now, so `nu` is the default again.
--
-- Note: nu always reads its own config (%APPDATA%\nushell\config.nu); there is
-- no login-shell flag to add here the way bash/zsh have one.
config.default_prog = { [[C:\Program Files\nu\bin\nu.exe]] }
-- Alternatives:
--   brush:      { [[C:\Users\atomt\.cargo\bin\brush.exe]] }
--   PowerShell: { 'pwsh.exe', '-NoLogo' }

-- ───────────────────────────── key bindings ────────────────────────────────
-- WezTerm's defaults are already good; these are the Windows-Terminal-ish
-- additions people reach for. (Everything else is unchanged: Ctrl+Shift+T new
-- tab, Ctrl+Shift+W close, Ctrl+Shift+P command palette, Ctrl+Shift+Space
-- quick-select, Ctrl+Shift+F search, Ctrl+Shift+X copy mode, Ctrl+Shift+C/V
-- copy/paste, Ctrl+Tab next tab, Ctrl+Shift+drag to move the window.)
config.keys = {
	-- splits, WT style
	{ key = "d", mods = "CTRL|SHIFT", action = wezterm.action.SplitHorizontal({ domain = "CurrentPaneDomain" }) },
	{ key = "e", mods = "CTRL|SHIFT", action = wezterm.action.SplitVertical({ domain = "CurrentPaneDomain" }) },
	-- zoom / maximise the current pane
	{ key = "z", mods = "CTRL|SHIFT", action = wezterm.action.TogglePaneZoomState },
	-- font size on the keys that follow the physical layout
	{ key = "+", mods = "CTRL", action = wezterm.action.IncreaseFontSize },
	{ key = "-", mods = "CTRL", action = wezterm.action.DecreaseFontSize },
	-- fullscreen without needing Fn
	{ key = "F11", mods = "NONE", action = wezterm.action.ToggleFullScreen },
}

-- ───────────────────────────── misc polish ─────────────────────────────────
-- Ctrl+Shift+Space quick-select also picks up paths and hashes.
config.quick_select_patterns = {
	[[\b[0-9a-f]{7,40}\b]],
	[[(?:[A-Za-z]:\\|\.{1,2}[\\/])[^\s"'`]+]],
}
config.selection_word_boundary = " \t\n{}[]()\"'-.,;:!?@$%^&=|<>/"

-- ───────────────────────────── status bar ──────────────────────────────────
-- bar.wezterm: community tab/status bar modelled on rose-pine/tmux. It takes
-- the tab bar over (retro strip at the top, cwd/process/clock on the right)
-- and is the reason `use_fancy_tab_bar` above is effectively false.
--
-- The plugin is cloned into WezTerm's runtime dir on first load, so the very
-- first start needs network (or a pre-populated cache). pcall keeps a failed
-- clone/update from leaving you without a terminal: the native tab bar is used
-- instead. `wezterm.plugin.update_all()` refreshes it later.
local ok, bar = pcall(wezterm.plugin.require, "https://github.com/adriankarlen/bar.wezterm")
if ok then
	bar.apply_to_config(config, {
		position = "top",
		-- A little more air: the bar's defaults are 0/2 padding per tab.
		padding = { left = 2, right = 2, tabs = { left = 1, right = 3 } },
		max_width = 40,
		modules = {
			tabs = {
				-- LazyVim-like: no solid block behind the active tab, just
				-- brighter text; inactive tabs drop to bright-black.
				active_tab_bg = "background",
				active_tab_fg = "foreground",
				inactive_tab_bg = "background",
				inactive_tab_fg = 9, -- bright black -> #6e6a86
				-- Hover must not fall back to "transparent": a transparent tab
				-- cell shows the light window surface (same bug as the window
				-- buttons), so give it a slightly raised theme tone.
				tab_hover_bg = pal.raised,
				tab_hover_fg = pal.fg,
				-- Retro integrated window buttons inherit `new_tab` colours.
				-- Leaving the bg transparent exposed the window surface behind the
				-- bar (the washed-out white block around ., -, x).
				new_tab_bg = "background",
				new_tab_fg = "foreground",
			},
		},
	})
else
	wezterm.log_error("bar.wezterm unavailable; keeping the native tab bar")
end

-- bar.wezterm hardcodes `tab_bar.background = "transparent"`. Over the
-- translucent Acrylic window that shows the blurred desktop (white on a light
-- wallpaper) instead of the terminal colour, so put the theme background back.
-- The plugin rewrites the palette from its own window-config-reloaded handler
-- after startup, which is why this has to re-apply from a handler as well.
local tab_bar_bg = pal.bg
config.colors.tab_bar = config.colors.tab_bar or {}
config.colors.tab_bar.background = tab_bar_bg

local function enforce_tab_bar_bg(window)
	local overrides = window:get_config_overrides() or {}
	local colors = overrides.colors
	if type(colors) ~= "table" or type(colors.tab_bar) ~= "table" then
		return
	end
	if colors.tab_bar.background == tab_bar_bg then
		return
	end
	colors.tab_bar.background = tab_bar_bg
	window:set_config_overrides(overrides)
end

-- window-config-reloaded runs right after the plugin's own handler; update-status
-- is the fallback for the reloads where the plugin handler runs last.
wezterm.on("window-config-reloaded", enforce_tab_bar_bg)
wezterm.on("update-status", enforce_tab_bar_bg)

return config
