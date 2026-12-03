;;; rose-pine-common.el --- Rosé Pine 三个变体的共享实现 -*- lexical-binding: t; -*-

;; SPDX-License-Identifier: MIT

;;; Commentary:
;;
;; 三个变体（main / moon / dawn）共用这里的调色板和脸面表，避免把同一份
;; 脸面清单抄三遍。
;;
;; 色值取自官方色板，未经改动：
;;   https://rosepinetheme.com/palette/
;;   https://github.com/rose-pine/rose-pine-palette/blob/main/dist/css/rose-pine.css
;;
;; 官方给的语义（见 rose-pine-palette 的 README）：
;;
;;   base            主背景
;;   surface         次级背景（输入框、面板）
;;   overlay         再上一层
;;   muted           低对比前景 —— 注释、被忽略的东西
;;   subtle          中对比前景 —— 标点、运算符、未选中的项
;;   text            高对比前景 —— 正文
;;   highlight-low   光标行
;;   highlight-med   选区
;;   highlight-high  光标背景、边框
;;
;;   love  红   内建、错误、git delete
;;   gold  黄   字符串、警告
;;   rose  青   布尔、数字、git change
;;   pine  绿   函数、成功
;;   foam  蓝   类型、键名、信息
;;   iris  紫   关键字、参数、链接
;;
;; 这套主题最早是给 vanilla Emacs 写的，迁到 Doom 后仍然原样保留：
;; Doom 只是替我们设好了 `custom-theme-directory' = $DOOMDIR/themes/，
;; 所以把文件放回 themes/、在 config.el 里 `(setq doom-theme 'rose-pine)'
;; 就能直接 load-theme。模块化的 Doom 脸面（doom-modeline、dashboard、
;; corfu、magit、org……）在下面按包分组补齐；这些脸面要等对应包加载后
;; 才存在，所以延迟注册。
;;
;; 与社区那个 emacs 移植（thongpv87/rose-pine-emacs）的关键差别：那个把
;; outline-N 和 bold 全部设成 surface（#555169），走的是 nano-emacs 的极低
;; 对比路线，标题和加粗会灰成一片。这里按官方"高对比前景"的定位处理，
;; 因为写文档时标题必须看得清。

;;; Code:

(defconst rose-pine-palettes
  '((main . ((base           . "#191724")
             (surface        . "#1f1d2e")
             (overlay        . "#26233a")
             (muted          . "#6e6a86")
             (subtle         . "#908caa")
             (text           . "#e0def4")
             (love           . "#eb6f92")
             (gold           . "#f6c177")
             (rose           . "#ebbcba")
             (pine           . "#31748f")
             (foam           . "#9ccfd8")
             (iris           . "#c4a7e7")
             (highlight-low  . "#21202e")
             (highlight-med  . "#403d52")
             (highlight-high . "#524f67")))
    (moon . ((base           . "#232136")
             (surface        . "#2a273f")
             (overlay        . "#393552")
             (muted          . "#6e6a86")
             (subtle         . "#908caa")
             (text           . "#e0def4")
             (love           . "#eb6f92")
             (gold           . "#f6c177")
             (rose           . "#ea9a97")
             (pine           . "#3e8fb0")
             (foam           . "#9ccfd8")
             (iris           . "#c4a7e7")
             (highlight-low  . "#2a283e")
             (highlight-med  . "#44415a")
             (highlight-high . "#56526e")))
    (dawn . ((base           . "#faf4ed")
             (surface        . "#fffaf3")
             (overlay        . "#f2e9e1")
             (muted          . "#9893a5")
             (subtle         . "#797593")
             (text           . "#575279")
             (love           . "#b4637a")
             (gold           . "#ea9d34")
             (rose           . "#d7827e")
             (pine           . "#286983")
             (foam           . "#56949f")
             (iris           . "#907aa9")
             (highlight-low  . "#f4ede8")
             (highlight-med  . "#dfdad9")
             (highlight-high . "#cecacd"))))
  "官方色板的三个变体，值即 hex 字符串。")

;;; ---------------------------------------------------------------------------
;;; 脸面清单
;;
;; 属性值里出现的符号（base / text / iris ...）在定义主题时会被替换成色值，
;; 不出现的就原样保留（t、bold、1.3 这种）。
;; ---------------------------------------------------------------------------

(defconst rose-pine--core-faces
  '((default                            (:background base :foreground text))
    (cursor                             (:background text))
    (fringe                             (:background base :foreground muted))
    (internal-border                    (:background base))
    (vertical-border                    (:foreground highlight-high))
    (window-divider                     (:foreground surface))
    (window-divider-first-pixel         (:foreground overlay))
    (window-divider-last-pixel          (:foreground overlay))
    (scroll-bar                         (:background surface))

    ;; --- 选区与高亮 ---
    (region                             (:background highlight-med :foreground text))
    (secondary-selection                (:background overlay))
    (highlight                          (:background highlight-med))
    (hl-line                            (:background highlight-low))
    (trailing-whitespace                (:foreground love :underline t))
    (show-paren-match                   (:foreground rose :weight bold))
    (show-paren-match-expression        (:background highlight-med))
    (show-paren-mismatch                (:background love :foreground text))

    ;; --- 语义色 ---
    (error                              (:foreground love :weight bold))
    (warning                            (:foreground gold :weight bold))
    (success                            (:foreground pine :weight bold))
    (shadow                             (:foreground muted))
    (escape-glyph                       (:foreground gold))
    (homoglyph                          (:foreground gold))
    (nobreak-space                      (:foreground subtle))
    (glyphless-char                     (:foreground muted))

    ;; --- 链接与按钮 ---
    (link                               (:foreground iris :underline t))
    (link-visited                       (:foreground rose :underline t))
    (button                             (:foreground iris :underline t))
    (minibuffer-prompt                  (:foreground iris :weight bold))
    (help-key-binding                   (:foreground foam :background overlay
                                         :box (:line-width -1 :color highlight-high)))

    ;; --- modeline / 框架 ---
    (mode-line                          (:background surface :foreground text))
    (mode-line-active                   (:background surface :foreground text))
    (mode-line-inactive                 (:background base :foreground muted))
    (mode-line-emphasis                 (:foreground rose :weight bold))
    (mode-line-buffer-id                (:foreground iris :weight bold))
    (mode-line-highlight                (:background highlight-high))
    (header-line                        (:background surface :foreground subtle))
    (tab-bar                            (:background base :foreground muted))
    (tab-bar-tab                        (:background surface :foreground text :weight bold))
    (tab-bar-tab-inactive               (:background base :foreground muted))
    (tab-line                           (:background base :foreground muted))
    (tab-line-tab                       (:background surface :foreground text :weight bold))
    (tab-line-tab-inactive              (:background base :foreground muted))
    (tooltip                            (:background overlay :foreground text))

    ;; --- Doom 自带脸面（dashboard 模块在主题加载前就定义了这些） ---
    (+dashboard-banner                  (:foreground muted))
    (+dashboard-footer                  (:foreground iris))
    (+dashboard-footer-icon             (:foreground pine))
    (+dashboard-loaded                  (:foreground muted))
    (+dashboard-menu-desc               (:foreground rose))
    (+dashboard-menu-title              (:foreground iris :weight bold))

    ;; --- 搜索 ---
    (isearch                            (:background gold :foreground base :weight bold))
    (isearch-fail                       (:background love :foreground base :weight bold))
    (lazy-highlight                     (:background highlight-high :foreground text))
    (match                              (:background highlight-high :foreground love :weight bold))
    (completions-common-part            (:foreground foam))
    (completions-first-difference       (:foreground love :weight bold))
    (completions-annotations            (:foreground muted))
    (completions-group-title            (:foreground iris :weight bold))
    (completions-group-separator        (:foreground overlay))

    ;; --- 行号 ---
    (line-number                        (:background base :foreground muted))
    (line-number-current-line           (:background highlight-low :foreground rose :weight bold))
    (line-number-major-tick             (:foreground gold))
    (line-number-minor-tick             (:foreground subtle))

    ;; --- 语法 ---
    (font-lock-comment-face             (:foreground muted :slant italic))
    (font-lock-comment-delimiter-face   (:foreground muted))
    (font-lock-doc-face                 (:foreground subtle :slant italic))
    (font-lock-doc-markup-face          (:foreground muted))
    (font-lock-string-face              (:foreground gold))
    (font-lock-keyword-face             (:foreground iris))
    (font-lock-builtin-face             (:foreground love))
    (font-lock-function-name-face       (:foreground pine))
    (font-lock-function-call-face       (:foreground pine))
    (font-lock-variable-name-face       (:foreground text))
    (font-lock-variable-use-face        (:foreground text))
    (font-lock-type-face                (:foreground foam))
    (font-lock-constant-face            (:foreground rose))
    (font-lock-number-face              (:foreground rose))
    (font-lock-property-name-face       (:foreground foam))
    (font-lock-property-use-face        (:foreground foam))
    (font-lock-operator-face            (:foreground subtle))
    (font-lock-bracket-face             (:foreground subtle))
    (font-lock-delimiter-face           (:foreground subtle))
    (font-lock-escape-face              (:foreground love))
    (font-lock-negation-char-face       (:foreground love))
    (font-lock-preprocessor-face        (:foreground rose))
    (font-lock-regexp-face              (:foreground foam))
    (font-lock-warning-face             (:foreground gold :weight bold)))

  "启动时就存在的脸面。outline / hl-line 要等各自的库加载，放在下面那组。")

(defconst rose-pine--markdown-faces
  '((markdown-header-face-1            (:foreground iris :weight bold :height 1.25))
    (markdown-header-face-2            (:foreground foam :weight bold :height 1.15))
    (markdown-header-face-3            (:foreground rose :weight bold :height 1.08))
    (markdown-header-face-4            (:foreground gold :weight bold))
    (markdown-header-face-5            (:foreground pine :weight bold))
    (markdown-header-face-6            (:foreground love :weight bold))
    (markdown-bold-face                (:foreground text :weight bold))
    (markdown-italic-face              (:foreground rose :slant italic))
    (markdown-inline-code-face         (:foreground foam :background overlay))
    (markdown-code-face                (:background highlight-low))
    (markdown-pre-face                 (:foreground foam :background highlight-low))
    (markdown-language-keyword-face    (:foreground pine :slant italic))
    (markdown-language-info-face       (:foreground muted))
    (markdown-link-face                (:foreground iris :underline t))
    (markdown-url-face                 (:foreground foam :underline t))
    (markdown-plain-url-face           (:foreground foam :underline t))
    (markdown-reference-face           (:foreground iris))
    (markdown-footnote-face            (:foreground iris))
    (markdown-markup-face              (:foreground muted))
    (markdown-list-face                (:foreground love :weight bold))
    (markdown-blockquote-face          (:foreground subtle :slant italic))
    (markdown-table-face               (:foreground subtle))
    (markdown-hr-face                  (:foreground muted))
    (markdown-html-tag-name-face       (:foreground foam))
    (markdown-html-attr-name-face      (:foreground gold))
    (markdown-html-attr-value-face     (:foreground rose))
    (markdown-missing-link-face        (:foreground love :weight bold))
    (markdown-error-face               (:foreground love :underline t))
    (markdown-comment-face             (:foreground muted :slant italic)))

  "markdown-mode 加载后才存在的脸面。")

(defconst rose-pine--package-faces
  '((outline
     (outline-1                          (:foreground iris :weight bold))
     (outline-2                          (:foreground foam :weight bold))
     (outline-3                          (:foreground rose :weight bold))
     (outline-4                          (:foreground gold :weight bold))
     (outline-5                          (:foreground pine :weight bold))
     (outline-6                          (:foreground love :weight bold))
     (outline-7                          (:foreground iris))
     (outline-8                          (:foreground foam)))
    (hl-line
     (hl-line                             (:background highlight-low)))
    (diff-mode
     (diff-header                     (:foreground subtle))
     (diff-file-header                (:foreground text :weight bold))
     (diff-hunk-header                (:foreground iris))
     (diff-added                      (:foreground pine))
     (diff-removed                    (:foreground love))
     (diff-changed                    (:foreground gold))
     (diff-indicator-added            (:foreground pine))
     (diff-indicator-removed          (:foreground love))
     (diff-indicator-changed          (:foreground gold))
     (diff-refine-added               (:background pine :foreground base))
     (diff-refine-removed             (:background love :foreground base))
     (diff-refine-changed             (:background gold :foreground base)))
    (dired
     (dired-directory                 (:foreground iris :weight bold))
     (dired-header                    (:foreground foam :weight bold))
     (dired-mark                      (:foreground gold))
     (dired-marked                    (:foreground rose :weight bold))
     (dired-flagged                   (:foreground love :weight bold))
     (dired-symlink                   (:foreground foam))
     (dired-warning                   (:foreground gold))
     (dired-ignored                   (:foreground muted)))
    (flymake
     (flymake-error                   (:underline (:style wave :color love)))
     (flymake-warning                 (:underline (:style wave :color gold)))
     (flymake-note                    (:underline (:style wave :color foam))))
    (whitespace
     (whitespace-space                (:foreground highlight-high))
     (whitespace-hspace               (:foreground highlight-high))
     (whitespace-tab                  (:foreground highlight-high))
     (whitespace-newline              (:foreground highlight-high))
     (whitespace-trailing             (:background love :foreground love))
     (whitespace-line                 (:background highlight-low))
     (whitespace-big-indent           (:background love :foreground base))
     (whitespace-space-before-tab     (:background gold :foreground base))
     (whitespace-space-after-tab      (:background gold :foreground base)))
    (vertico
     (vertico-current                 (:background highlight-med :foreground text)))
    (marginalia
     (marginalia-documentation        (:foreground muted))
     (marginalia-file-name            (:foreground subtle))
     (marginalia-size                 (:foreground foam))
     (marginalia-mode                 (:foreground rose))
     (marginalia-date                 (:foreground foam))
     (marginalia-number               (:foreground rose))
     (marginalia-type                 (:foreground pine))
     (marginalia-key                  (:foreground iris)))
    (consult
     (consult-preview-match           (:background highlight-high :foreground love))
     (consult-preview-line            (:background highlight-low))
     (consult-line-number             (:foreground muted))
     (consult-line-number-prefix      (:foreground muted))
     (consult-file                    (:foreground text))
     (consult-heading                 (:foreground iris))
     (consult-key                     (:foreground rose))
     (consult-separator               (:foreground overlay)))
    (which-key
     (which-key-key-face              (:foreground iris :weight bold))
     (which-key-separator-face        (:foreground muted))
     (which-key-group-description-face (:foreground rose))
     (which-key-command-description-face (:foreground text)))
    (embark
     (embark-keybinding               (:foreground pine :weight bold))
     (embark-keymap                   (:foreground iris :slant italic))
     (embark-target                   (:background highlight-med :foreground text))
     (embark-collect-group-title      (:foreground iris :weight bold))
     (embark-collect-group-separator  (:foreground overlay))
     (embark-collect-annotation       (:foreground muted))
     (embark-selected                 (:background highlight-high :foreground text)))
    (doom-modeline
     (doom-modeline                       (:background surface :foreground text))
     (doom-modeline-bar                   (:background pine))
     (doom-modeline-bar-inactive          (:background surface))
     (doom-modeline-emphasis              (:foreground rose :weight bold))
     (doom-modeline-highlight             (:background highlight-high :foreground text))
     (doom-modeline-buffer-path           (:foreground text))
     (doom-modeline-buffer-file           (:foreground text :weight bold))
     (doom-modeline-buffer-modified       (:foreground love :weight bold))
     (doom-modeline-buffer-major-mode     (:foreground pine))
     (doom-modeline-buffer-minor-mode     (:foreground muted))
     (doom-modeline-project-name          (:foreground iris))
     (doom-modeline-project-dir           (:foreground iris :weight bold))
     (doom-modeline-project-root-dir      (:foreground iris :weight bold))
     (doom-modeline-workspace-name        (:foreground gold))
     (doom-modeline-persp-name            (:foreground gold))
     (doom-modeline-vcs-default           (:foreground foam))
     (doom-modeline-info                  (:foreground foam))
     (doom-modeline-warning               (:foreground gold))
     (doom-modeline-urgent                (:foreground love))
     (doom-modeline-input-method          (:foreground rose :weight bold))
     (doom-modeline-time                  (:foreground subtle))
     (doom-modeline-panel                 (:background highlight-med :foreground text)))
    (solaire-mode
     (solaire-default-face                (:background base :foreground text))
     (solaire-fringe-face                 (:background base :foreground muted))
     (solaire-line-number-face            (:background base :foreground muted))
     (solaire-hl-line-face                (:background highlight-low))
     (solaire-org-hide-face               (:foreground base))
     (solaire-region-face                 (:background highlight-med :foreground text))
     (solaire-mode-line-face              (:background surface :foreground text))
     (solaire-mode-line-active-face       (:background surface :foreground text))
     (solaire-mode-line-inactive-face     (:background base :foreground muted))
     (solaire-header-line-face            (:background surface :foreground subtle)))
    (corfu
     (corfu-default                       (:background overlay :foreground text))
     (corfu-current                       (:background highlight-med :foreground text))
     (corfu-bar                           (:background muted))
     (corfu-border                        (:background highlight-high))
     (corfu-annotations                   (:foreground muted))
     (corfu-deprecated                    (:foreground muted :strike-through t))
     (corfu-echo                          (:foreground muted))
     (corfu-indexed                       (:foreground muted))
     (corfu-quick1                        (:background iris :foreground base :weight bold))
     (corfu-quick2                        (:background gold :foreground base :weight bold)))
    (corfu-popupinfo
     (corfu-popupinfo                     (:background surface :foreground text)))
    (popup
     (popup-face                          (:background overlay :foreground text))
     (popup-summary-face                  (:background surface :foreground muted))
     (popup-tip-face                      (:background overlay :foreground text))
     (popup-menu-face                     (:background overlay :foreground text))
     (popup-menu-mouse-face               (:background highlight-med :foreground text))
     (popup-menu-selection-face           (:background highlight-med :foreground text))
     (popup-menu-summary-face             (:background surface :foreground muted))
     (popup-isearch-match                 (:background gold :foreground base))
     (popup-scroll-bar-foreground-face    (:background muted))
     (popup-scroll-bar-background-face    (:background surface)))
    (flycheck
     (flycheck-error                      (:underline (:style wave :color love)))
     (flycheck-warning                    (:underline (:style wave :color gold)))
     (flycheck-info                       (:underline (:style wave :color foam)))
     (flycheck-unnecessary                (:underline (:style wave :color subtle)))
     (flycheck-deprecated                 (:underline (:style wave :color muted)))
     (flycheck-fringe-error               (:foreground love))
     (flycheck-fringe-warning             (:foreground gold))
     (flycheck-fringe-info                (:foreground foam))
     (flycheck-error-list-error           (:foreground love))
     (flycheck-error-list-warning         (:foreground gold))
     (flycheck-error-list-info            (:foreground foam))
     (flycheck-error-list-line-number     (:foreground muted))
     (flycheck-error-list-filename        (:foreground text))
     (flycheck-error-list-highlight       (:background highlight-low)))
    (diff-hl
     (diff-hl-insert                      (:foreground pine :background pine))
     (diff-hl-change                      (:foreground gold :background gold))
     (diff-hl-delete                      (:foreground love :background love))
     (diff-hl-reference-insert            (:foreground subtle :background subtle))
     (diff-hl-reference-change            (:foreground subtle :background subtle))
     (diff-hl-reference-delete            (:foreground love :background love))
     (diff-hl-dired-insert                (:foreground pine))
     (diff-hl-dired-change                (:foreground gold))
     (diff-hl-dired-delete                (:foreground love))
     (diff-hl-dired-ignored               (:foreground muted))
     (diff-hl-dired-unknown               (:foreground subtle))
     (diff-hl-margin-insert               (:background pine))
     (diff-hl-margin-change               (:background gold))
     (diff-hl-margin-delete               (:background love))
     (diff-hl-reverted-hunk-highlight     (:background highlight-med)))
    (diredfl
     (diredfl-dir-heading                 (:foreground foam :weight bold))
     (diredfl-dir-name                    (:foreground iris :weight bold))
     (diredfl-dir-priv                    (:foreground iris))
     (diredfl-file-name                   (:foreground text))
     (diredfl-file-suffix                 (:foreground subtle))
     (diredfl-symlink                     (:foreground foam))
     (diredfl-date-time                   (:foreground muted))
     (diredfl-number                      (:foreground rose))
     (diredfl-ignored-file-name           (:foreground muted))
     (diredfl-executable-tag              (:foreground pine))
     (diredfl-flag-mark                   (:foreground gold :weight bold))
     (diredfl-flag-mark-line              (:background highlight-low))
     (diredfl-deletion                    (:foreground love :weight bold))
     (diredfl-deletion-file-name          (:foreground love :strike-through t))
     (diredfl-compressed-file-name        (:foreground gold))
     (diredfl-compressed-file-suffix      (:foreground gold))
     (diredfl-autofile-name               (:foreground foam))
     (diredfl-tagged-autofile-name        (:foreground foam))
     (diredfl-read-priv                   (:foreground pine))
     (diredfl-write-priv                  (:foreground love))
     (diredfl-exec-priv                   (:foreground gold))
     (diredfl-no-priv                     (:foreground muted))
     (diredfl-other-priv                  (:foreground iris))
     (diredfl-link-priv                   (:foreground foam))
     (diredfl-rare-priv                   (:foreground rose)))
    (hl-todo
     (hl-todo                             (:foreground love :weight bold)))
    (evil
     (evil-ex-commands                    (:foreground iris))
     (evil-ex-info                        (:foreground gold))
     (evil-ex-search                      (:background gold :foreground base))
     (evil-ex-lazy-highlight              (:background highlight-high :foreground text))
     (evil-ex-substitute-matches          (:background highlight-high :foreground love))
     (evil-ex-substitute-replacement      (:foreground pine :weight bold :underline t)))
    (evil-snipe
     (evil-snipe-first-match-face         (:background gold :foreground base))
     (evil-snipe-matches-face             (:background highlight-med :foreground text)))
    (evil-goggles
     (evil-goggles-default-face           (:background highlight-med :foreground text)))
    (smartparens
     (sp-show-pair-match-face             (:foreground rose :weight bold))
     (sp-show-pair-mismatch-face          (:background love :foreground text))
     (sp-show-pair-enclosing              (:background highlight-med))
     (sp-pair-overlay-face                (:background highlight-med))
     (sp-wrap-overlay-face                (:background highlight-med)))
    (vundo
     (vundo-default                       (:background base :foreground text))
     (vundo-node                          (:foreground foam))
     (vundo-stem                          (:foreground muted))
     (vundo-branch-stem                   (:foreground iris :weight bold))
     (vundo-highlight                     (:foreground love :weight bold))
     (vundo-saved                         (:foreground pine))
     (vundo-last-saved                    (:foreground gold :weight bold))
     (vundo-diff-highlight                (:background highlight-med)))
    (org
     (org-todo                            (:foreground love :weight bold))
     (org-done                            (:foreground pine :weight bold))
     (org-headline-done                   (:foreground muted))
     (org-headline-todo                   (:foreground text))
     (org-date                            (:foreground foam :underline t))
     (org-date-selected                   (:background highlight-med :foreground text))
     (org-table                           (:foreground foam))
     (org-table-row                       (:foreground foam))
     (org-formula                         (:foreground rose))
     (org-link                            (:foreground iris :underline t))
     (org-code                            (:foreground foam :background highlight-low))
     (org-verbatim                        (:foreground rose :background highlight-low))
     (org-block                           (:foreground text :background highlight-low :extend t))
     (org-block-begin-line                (:foreground muted :background overlay :extend t))
     (org-block-end-line                  (:foreground muted :background overlay :extend t))
     (org-meta-line                       (:foreground muted))
     (org-document-title                  (:foreground iris :weight bold))
     (org-document-info                   (:foreground subtle))
     (org-document-info-keyword           (:foreground muted))
     (org-special-keyword                 (:foreground muted))
     (org-drawer                          (:foreground muted))
     (org-property-value                  (:foreground subtle))
     (org-tag                             (:foreground foam :weight normal))
     (org-priority                        (:foreground love :weight bold))
     (org-checkbox                        (:foreground gold :weight bold))
     (org-checkbox-statistics-done        (:foreground pine :weight bold))
     (org-checkbox-statistics-todo        (:foreground love :weight bold))
     (org-warning                         (:foreground gold :weight bold))
     (org-ellipsis                        (:foreground muted :underline nil))
     (org-hide                            (:foreground base))
     (org-indent                          (:foreground base))
     (org-footnote                        (:foreground iris))
     (org-quote                           (:foreground subtle :slant italic))
     (org-verse                           (:foreground subtle))
     (org-agenda-date                     (:foreground foam))
     (org-agenda-date-today               (:foreground iris :weight bold))
     (org-agenda-date-weekend             (:foreground subtle))
     (org-agenda-structure                (:foreground iris :weight bold))
     (org-agenda-done                     (:foreground muted))
     (org-scheduled                       (:foreground pine))
     (org-scheduled-today                 (:foreground pine :weight bold))
     (org-scheduled-previously            (:foreground gold))
     (org-deadline-announce               (:foreground love))
     (org-upcoming-deadline               (:foreground gold))
     (org-agenda-dimmed-todo-face         (:foreground muted))
     (org-list-dt                         (:foreground foam :weight bold)))
    (magit-section
     (magit-section-highlight             (:background highlight-low))
     (magit-section-heading               (:foreground iris :weight bold))
     (magit-section-secondary-heading     (:foreground foam :weight bold))
     (magit-section-heading-selection     (:background highlight-med :foreground text))
     (magit-section-child-count           (:foreground muted)))
    (magit
     (magit-dimmed                        (:foreground muted))
     (magit-hash                          (:foreground muted))
     (magit-tag                           (:foreground gold))
     (magit-branch-local                  (:foreground foam))
     (magit-branch-remote                 (:foreground pine))
     (magit-branch-remote-head            (:foreground pine :weight bold))
     (magit-branch-current                (:foreground rose :weight bold))
     (magit-branch-upstream               (:foreground gold :slant italic))
     (magit-branch-warning                (:foreground love))
     (magit-head                          (:foreground text :weight bold))
     (magit-refname                       (:foreground rose))
     (magit-refname-stash                 (:foreground gold))
     (magit-refname-wip                   (:foreground love))
     (magit-keyword                       (:foreground iris))
     (magit-keyword-squash                (:foreground gold))
     (magit-signature-good                (:foreground pine))
     (magit-signature-bad                 (:foreground love))
     (magit-signature-untrusted           (:foreground gold))
     (magit-signature-expired             (:foreground gold))
     (magit-signature-revoked             (:foreground love))
     (magit-cherry-unmatched              (:foreground muted))
     (magit-cherry-equivalent             (:foreground gold))
     (magit-filename                      (:foreground text))
     (magit-log-author                    (:foreground foam))
     (magit-log-date                      (:foreground muted))
     (magit-log-graph                     (:foreground muted))
     (magit-process-ok                    (:foreground pine))
     (magit-process-ng                    (:foreground love))
     (magit-bisect-good                   (:foreground pine))
     (magit-bisect-bad                    (:foreground love))
     (magit-bisect-skip                   (:foreground gold))
     (magit-sequence-pick                 (:foreground foam))
     (magit-sequence-stop                 (:foreground love))
     (magit-sequence-part                 (:foreground gold))
     (magit-sequence-head                 (:foreground pine))
     (magit-sequence-drop                 (:foreground love))
     (magit-sequence-done                 (:foreground muted))
     (magit-sequence-onto                 (:foreground subtle))
     (magit-diff-file-heading             (:foreground text :weight bold))
     (magit-diff-file-heading-highlight   (:background highlight-low :foreground text))
     (magit-diff-hunk-heading             (:background overlay :foreground iris))
     (magit-diff-hunk-heading-highlight   (:background highlight-med :foreground iris))
     (magit-diff-context                  (:foreground subtle))
     (magit-diff-context-highlight        (:background highlight-low :foreground subtle))
     (magit-diff-added                    (:foreground pine))
     (magit-diff-added-highlight          (:background highlight-low :foreground pine))
     (magit-diff-removed                  (:foreground love))
     (magit-diff-removed-highlight        (:background highlight-low :foreground love))
     (magit-diff-our                      (:foreground rose))
     (magit-diff-base                     (:foreground gold))
     (magit-diff-their                    (:foreground foam))
     (magit-diffstat-added                (:foreground pine))
     (magit-diffstat-removed              (:foreground love))
     (magit-diff-whitespace-warning       (:background love))
     (magit-header-line                   (:background surface :foreground text))
     (magit-header-line-key               (:foreground iris :weight bold)))
    (git-commit
     (git-commit-summary                  (:foreground text :weight bold))
     (git-commit-overlong-summary         (:foreground love :weight bold))
     (git-commit-nonempty-second-line     (:foreground love))
     (git-commit-keyword                  (:foreground gold))
     (git-commit-trailer-token            (:foreground iris))
     (git-commit-trailer-value            (:foreground subtle))
     (git-commit-comment-branch-local     (:foreground foam))
     (git-commit-comment-branch-remote    (:foreground pine))
     (git-commit-comment-detached         (:foreground gold))
     (git-commit-comment-heading          (:foreground iris :weight bold))
     (git-commit-comment-file             (:foreground subtle))
     (git-commit-comment-action           (:foreground pine))))

  "只在对应包加载后才存在的脸面：(库名 脸面清单...)。")

;;; ---------------------------------------------------------------------------
;;; 实现
;;; ---------------------------------------------------------------------------

(defun rose-pine--resolve (palette value)
  "把 VALUE 里的调色板符号递归替换成 PALETTE 中的色值。

必须递归：`:underline (:style wave :color love)` 这种属性的值是**嵌套的
plist**，只替换顶层的话 `love` 会原样留下，Emacs 就会报
`Invalid face underline: :style, wave, :color, love`。"
  (cond
   ((and (symbolp value) (assq value palette))
    (cdr (assq value palette)))
   ((consp value)
    (mapcar (lambda (v) (rose-pine--resolve palette v)) value))
   (t value)))

(defun rose-pine--apply (theme palette specs)
  "给 THEME 应用 SPECS。

两件事值得说明：

1. 未定义的脸面直接跳过。给不存在的脸面设色会报 `Invalid face'，
   而 markdown / outline 这些脸面要等各自的库加载后才存在。
2. `custom--inhibit-theme-enable' 在 load-theme 之外默认是 `apply-only-user'，
   意思是「只记录不生效」。延迟应用发生在主题已经启用之后，如果不把它
   绑成 nil，颜色只会记进主题设置里，屏幕上一点变化都没有。"
  (let ((custom--inhibit-theme-enable
         (unless (custom-theme-enabled-p theme) t)))
    (dolist (spec specs)
      (when (facep (car spec))
        (custom-theme-set-faces
         theme
         (list (car spec)
               (list (list t (rose-pine--resolve palette (nth 1 spec))))))))))

(defun rose-pine--apply-deferred (theme palette)
  "登记那些要等包加载后才存在的脸面。"
  (dolist (group rose-pine--package-faces)
    (let ((library (car group)))
      (with-eval-after-load library
        (rose-pine--apply theme palette (cdr group)))))
  (with-eval-after-load 'markdown-mode
    (rose-pine--apply theme palette rose-pine--markdown-faces)))

(defun rose-pine--define (theme variant)
  "把 VARIANT 变体定义成主题 THEME。"
  (let ((palette (alist-get variant rose-pine-palettes)))
    (unless palette
      (error "Rosé Pine: unknown variant %s" variant))
    (rose-pine--apply theme palette rose-pine--core-faces)
    (rose-pine--apply-deferred theme palette)))

(provide 'rose-pine-common)
;;; rose-pine-common.el ends here
