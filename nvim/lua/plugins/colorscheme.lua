-- 主题（colorscheme）配置
--
-- Catppuccin 系列：catppuccin-latte / catppuccin-frappe / catppuccin-macchiato / catppuccin-mocha
-- Rosé Pine 系列：rose-pine / rose-pine-moon / rose-pine-dawn
--
-- 切换主题：<leader>uC（LazyVim 自带的选择器，支持实时预览）
-- 修改默认主题：改下面 "LazyVim/LazyVim" 里的 opts.colorscheme

return {
  -- 让 LazyVim 在启动时加载指定主题；换成 "rose-pine" 等即可换默认主题
  {
    "LazyVim/LazyVim",
    opts = {
      colorscheme = "rose-pine",
    },
  },

  -- Catppuccin
  {
    "catppuccin/nvim",
    name = "catppuccin",
    lazy = true,
    opts = {
      flavour = "mocha", -- mocha(最深) | macchiato | frappe | latte(浅色)
      -- 跟随 `:set background=dark/light` 自动换变体
      background = { light = "latte", dark = "mocha" },
      transparent_background = false, -- 想透明背景就改成 true
      term_colors = true,
      styles = {
        comments = { "italic" },
        keywords = { "italic" },
      },
      lsp_styles = {
        underlines = {
          errors = { "undercurl" },
          hints = { "undercurl" },
          warnings = { "undercurl" },
          information = { "undercurl" },
        },
      },
      integrations = {
        aerial = true,
        alpha = true,
        cmp = true,
        dashboard = true,
        flash = true,
        fzf = true,
        grug_far = true,
        gitsigns = true,
        headlines = true,
        illuminate = true,
        indent_blankline = { enabled = true },
        leap = true,
        lsp_trouble = true,
        mason = true,
        mini = true,
        navic = { enabled = true, custom_bg = "lualine" },
        neotest = true,
        neotree = true,
        noice = true,
        notify = true,
        snacks = true,
        telescope = true,
        treesitter_context = true,
        which_key = true,
      },
    },
    specs = {
      {
        "akinsho/bufferline.nvim",
        optional = true,
        opts = function(_, opts)
          if (vim.g.colors_name or ""):find("catppuccin") then
            opts.highlights = require("catppuccin.special.bufferline").get_theme()
          end
        end,
      },
    },
  },

  -- Rosé Pine
  --
  -- 这一块做两件事：
  --   1. 透明背景：Normal / NormalNC 的 bg 交给终端（ghostty 的
  --      background-opacity = 0.88 + niri 的 window-rule blur）。
  --      补全菜单 / 浮窗 / 状态栏仍在下面改回实色 surface，否则
  --      文字直接压在模糊壁纸上，对比度看运气。
  --   2. 语法高亮对齐官方 Zed 主题（rose-pine/zed 的 theme JSON），
  --      重点是数字/常量从 gold 改回 rose、注释从 subtle 改回 muted。
  {
    "rose-pine/neovim",
    name = "rose-pine",
    lazy = true,
    opts = {
      -- auto: 跟随 `background`（dark 用 dark_variant，light 用 dawn）
      -- 也可以写死成 main / moon / dawn
      variant = "auto",
      dark_variant = "main",
      dim_inactive_windows = false,
      extend_background_behind_borders = true,
      enable = {
        terminal = true,
        legacy_highlights = true, -- 兼容旧版本 Neovim
        migrations = true, -- 自动处理废弃选项
      },
      styles = {
        bold = true,
        italic = true,
        -- 设 true 后 Normal/NormalNC/NormalFloat/Pmenu/StatusLine/TabLine
        -- 等都会被改成 bg = NONE，面板也一起透明
        transparency = true,
      },

      -- 插件在应用 transparency 之后才合并 highlight_groups，所以这里的覆盖
      -- 既能改语法色，也能单独调某个面板（比如想恢复实色就写 bg = "surface"）。
      -- 值可以直接写调色板角色名。
      highlight_groups = {
        -- ── 数字 / 常量 / 枚举成员：gold → rose ──────────────────────
        -- 插件默认把 number / constant / float 全塞给 gold（和字符串同色），
        -- 一屏代码里金色面积翻倍，"不像原版"的主因就在这里。Zed 用 rose。
        Number = { fg = "rose" },
        Float = { fg = "rose" },
        Constant = { fg = "rose" },
        ["@number"] = { fg = "rose" },
        ["@number.float"] = { fg = "rose" },
        ["@constant"] = { fg = "rose" },
        ["@constant.builtin"] = { fg = "rose" },
        ["@constant.macro"] = { fg = "rose" },
        ["@type.enum.member"] = { fg = "rose" },

        -- ── 注释：普通注释 muted，doc 注释 subtle ────────────────────
        -- 插件默认两者都是 subtle，比 Zed 亮一档。italic 会从原组继承。
        Comment = { fg = "muted" },
        ["@comment"] = { fg = "muted" },
        -- 插件里这组是被注释掉的，靠 @comment 继承；不显式写的话
        -- 会跟着 Comment 一起变暗，和 Zed 的层级正好相反。
        ["@comment.documentation"] = { fg = "subtle" },

        -- ── 其余零碎对齐 Zed ────────────────────────────────────────
        ["@property"] = { fg = "iris" },
        ["@module"] = { fg = "foam" },
        ["@module.builtin"] = { fg = "foam", bold = true },
        ["@namespace"] = { fg = "foam" },
        ["@function.method.call"] = { fg = "rose" },
        ["@string.escape"] = { fg = "iris" },

        -- ── 面板全部保持透明 ────────────────────────────────────────
        -- transparency = true 已经把 NormalFloat / Pmenu / FloatBorder /
        -- StatusLine / WhichKey* / Telescope* / Trouble* 的 bg 设为 NONE，
        -- 这里不再覆盖，补全菜单、文档浮窗、which-key、picker 都直接透出
        -- ghostty 的 alpha 与 niri 的模糊。
        --
        -- 它们之所以能一起透，是因为底层插件都只是 link 到这几个组：
        --   blink.cmp  BlinkCmpMenu→Pmenu, BlinkCmpDoc→NormalFloat,
        --              BlinkCmpMenuBorder→Pmenu
        --   noice      NoicePopup→NormalFloat
        --   snacks     SnacksPicker(窗口 Normal)→NormalFloat, Border→Border
        --   which-key  WhichKeyFloat/WhichKeyNormal→NONE
        --   winbar     WinBar/WinBarNC 不在插件的 transparency 列表里，单独补上
        WinBar = { fg = "subtle", bg = "NONE" },
        -- inherit = false 是必要的：插件给 WinBarNC 带了 blend = 60，
        -- 只覆盖 bg 的话 blend 会残留，最后被合成为一块实色（#0a090e）。
        WinBarNC = { fg = "muted", bg = "NONE", inherit = false },

        -- ── 选中项：不铺底，只把前景提亮一档 ────────────────────────
        -- 插件默认 PmenuSel 是 surface 上一块 overlay 实色（#26233a），
        -- 在透明底上显得像贴了张卡片。改成 Pmenu 的 subtle → text，
        -- 靠亮度差区分，blink.cmp 的 BlinkCmpMenuSelection link 到这组。
        PmenuSel = { fg = "text", bg = "NONE" },
        -- 滚动条槽也是同样的道理：只留浮动标记（muted），别铺一条实色带。
        PmenuSbar = { bg = "NONE" },
        PmenuThumb = { bg = "muted" },

        -- ── 光标行：Buffer 与 explorer 统一都不铺底 ──────────────────
        -- Buffer 的光标行原来是一整条 highlight_low（#21202e）。
        CursorLine = { bg = "NONE" },
        -- snacks 的列表窗把 CursorLine 映射到这两组，而它们默认 link 到
        -- Visual（#332d41），所以 explorer 的选中行比 buffer 更紫更亮
        -- —— 这就是两边看起来不一致的原因。一起改成不铺底。
        -- 注意它们由 snacks 在打开 picker 时以 default = true 创建，
        -- 这里先定义好，snacks 就不会再覆盖。
        SnacksPickerListCursorLine = { bg = "NONE" },
        SnacksPickerPreviewCursorLine = { bg = "NONE" },
      },
    },
  },
}
