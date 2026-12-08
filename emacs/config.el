;;; $DOOMDIR/config.el -*- lexical-binding: t; -*-

;; Place your private configuration here! Remember, you do not need to run 'doom
;; sync' after modifying this file!


;; Some functionality uses this to identify you, e.g. GPG configuration, email
;; clients, file templates and snippets. It is optional.
;; (setq user-full-name "John Doe"
;;       user-mail-address "john@doe.com")

;; Doom exposes five (optional) variables for controlling fonts in Doom:
;;
;; - `doom-font' -- the primary font to use
;; - `doom-variable-pitch-font' -- a non-monospace font (where applicable)
;; - `doom-big-font' -- used for `doom-big-font-mode'; use this for
;;   presentations or streaming.
;; - `doom-symbol-font' -- for symbols
;; - `doom-serif-font' -- for the `fixed-pitch-serif' face
;;
;; See 'C-h v doom-font' for documentation and more examples of what they
;; accept. For example:
;;
;;(setq doom-font (font-spec :family "Fira Code" :size 12 :weight 'semi-light)
;;      doom-variable-pitch-font (font-spec :family "Fira Sans" :size 13))
;;
;; If you or Emacs can't find your font, use 'M-x describe-font' to look them
;; up, `M-x eval-region' to execute elisp code, and 'M-x doom/reload-font' to
;; refresh your font settings. If Emacs still can't find your font, it likely
;; wasn't installed correctly. Font issues are rarely Doom issues!

;; 主题：themes/ 里是自写的 rose-pine 三个变体（main / moon / dawn），
;; 色值与 nvim / leaf / zellij 用的是同一套官方色板。Doom 已经把
;; `custom-theme-directory' 指到 $DOOMDIR/themes/，所以这里只写主题名。
;; 切换变体见文件末尾的 `my/switch-rose-pine'（C-c t）。
(setq doom-theme 'rose-pine)
;; 想跟随系统深浅色自动切换，可以改成 (DARK . LIGHT)：
;;
;;   (setq doom-theme '(rose-pine . rose-pine-dawn))
;;
;; 但终端（wezterm / zellij）和编辑器都固定用主变体，这里默认不自动切，
;; 免得多开一个窗口时两边底色调性对不上。

;; This determines the style of line numbers in effect. If set to `nil', line
;; numbers are disabled. For relative line numbers, set this to `relative'.
(setq display-line-numbers-type 'relative)

;; If you use `org' and don't want your org files in the default location below,
;; change `org-directory'. It must be set before org loads!
(setq org-directory "~/org/")


;; Whenever you reconfigure a package, make sure to wrap your config in an
;; `with-eval-after-load' block, otherwise Doom's defaults may override your
;; settings. E.g.
;;
;;   (with-eval-after-load 'PACKAGE
;;     (setq x y))
;;
;; The exceptions to this rule:
;;
;;   - Setting file/directory variables (like `org-directory')
;;   - Setting variables which explicitly tell you to set them before their
;;     package is loaded (see 'C-h v VARIABLE' to look them up).
;;   - Setting doom variables (which start with 'doom-' or '+').
;;
;; Here are some additional functions/macros that will help you configure Doom.
;;
;; - `load!' for loading external *.el files relative to this one
;; - `add-load-path!' for adding directories to the `load-path', relative to
;;   this file. Emacs searches the `load-path' when you load packages with
;;   `require' or `use-package'.
;; - `map!' for binding new keys
;;
;; To get information about any of these functions/macros, move the cursor over
;; the highlighted symbol at press 'K' (non-evil users must press 'C-c c k').
;; This will open documentation for it, including demos of how they are used.
;; Alternatively, use `C-h o' to look up a symbol (functions, variables, faces,
;; etc).
;;
;; You can also try 'gd' (or 'C-c c d') to jump to their definition and see how
;; they are implemented.

;;; 字体 -----------------------------------------------------------------
;; Doom 默认 doom-font = nil，等于沿用 Emacs 的原始默认字体（没有 Nerd 图标，
;; 也偏小）。这里换成 Maple Mono 的 NL（无连字）+ Nerd Font + CJK 构建。

(defvar my/latin-font "Maple Mono NL NF CN"
  "等宽拉丁字体。Maple Mono 的 NL（无连字）+ Nerd Font + CJK 构建：图标和
汉字都在同一个家族里，汉字按 2:1 对齐。")

(defvar my/cjk-font "Noto Sans SC"
  "中文字体。想换无衬线就改成 Noto Sans SC。")

(defvar my/latin-size 12 "拉丁字号（pt）。")
(defvar my/cjk-size 13 "中文字号（pt），比拉丁大一档视觉上才一样大。")

;; 注意：`font-spec' 的 :size 传整数会被当成「像素」，字号会减半
;; （12 => 6pt）。必须传浮点数才是磅值，所以这里统一 (float ...)。
(setq doom-font (font-spec :family my/latin-font :size (float my/latin-size))
      doom-variable-pitch-font (font-spec :family my/cjk-font :size (float my/cjk-size))
      doom-serif-font (font-spec :family my/cjk-font :size (float my/cjk-size))
      ;; Windows 上不压字体缓存的话，切字体和启动会明显卡顿。
      inhibit-compacting-font-caches t)

;; Nerd 图标：Doom 把 PUA 区段硬编码成 "Symbols Nerd Font Mono"，
;; nerd-icons 的 defcustom 默认也是它。本机没装这个字体，所以全是方块。
;; 改成同一个补丁字体，自带这些图标字形。
(setq nerd-icons-font-family my/latin-font)

(defun my/apply-fontsets ()
  "给 Nerd 图标的 PUA 区段和汉字指定字体。
等宽字体（Maple Mono NL NF CN）其实自带汉字，但那是 2:1 的等宽汉字、字距
偏宽；正文里仍按原来的偏好用 Noto Sans SC，不单独指定就会走系统回退（宋体）。"
  (dolist (range '((#xe000 . #xf8ff) (#xf0000 . #xfffff)))
    (set-fontset-font t range my/latin-font))
  (set-fontset-font t 'han (font-spec :family my/cjk-font :size (float my/cjk-size)))
  ;; nerd-icons 自己那套 charset 表也重指一遍（它要一个已有 frame 才能设）。
  (when (fboundp 'nerd-icons-set-font)
    (nerd-icons-set-font my/latin-font)))

;; Doom 在 window-setup-hook 上以 -100 的深度应用字体，这个 hook 在它之后跑，
;; 才能覆盖掉 Doom 写死的 "Symbols Nerd Font Mono"。
(add-hook 'window-setup-hook #'my/apply-fontsets)

;;; 主题切换 -------------------------------------------------------------
;; themes/ 下的三个变体共用 rose-pine-common.el 的色板和脸面表，差别只有
;; 底色和几个强调色。`doom-theme' 只在启动时读一次，所以再给一个会话内
;; 切换的入口，键位沿用原来 vanilla 配置里的 C-c t。
(defun my/switch-rose-pine ()
  "在 Rosé Pine 的三个变体之间切换。"
  (interactive)
  (let* ((choices '((?d . rose-pine)        ; 深色主变体
                    (?m . rose-pine-moon)   ; 更偏紫的深色
                    (?l . rose-pine-dawn))) ; 浅色
         (pick (read-char-choice
                "Rose Pine: [d] main  [m] moon  [l] dawn  "
                (mapcar #'car choices)))
         (theme (alist-get pick choices)))
    (mapc #'disable-theme (copy-sequence custom-enabled-themes))
    (load-theme theme t)
    ;; 让 `doom-theme' 跟着变，Doom 之后重新应用字体 / 刷新 modeline 时
    ;; 不会又跳回启动时那个变体。
    (setq doom-theme theme)
    (message "Switched to %s" theme)))

(map! "C-c t" #'my/switch-rose-pine)

;;; 本地小包 -------------------------------------------------------------
;; lisp/ 下放自己写的小库，不发布到 MELPA。目前是 virtline（用 overlay 的
;; before/after-string 在 buffer 里画分页的虚拟行卡片）和 dsh-inline。
(add-to-list 'load-path (expand-file-name "lisp" doom-user-dir))
(autoload 'virtline-demo "virtline-demo" "演示 virtline 虚拟行卡片。" t)

;; dsh-inline：buffer 内 inline assistant（ACP 接 dsh --profile acp）。
;; 想用 SPC a i 唤起就取消下面这行的注释。
(autoload 'dsh-inline "dsh-inline" "DSH inline assistant via ACP." t)
;; (map! :leader "a i" #'dsh-inline)

;;; 打开文件的性能 -------------------------------------------------------
;; 症状：在 git 仓库里打开任何文件都要 0.3–0.5s，几百行也照样慢；仓库外的
;; 文件却几乎是即时的。原因不是文件大小，而是 `vc-refresh-state'（挂在
;; `find-file-hook' 上）：它为每个 buffer 同步拉起五个 git 子进程
;;
;;   git ls-files -c -z -- <file>   判断是否受版本控制
;;   git status --porcelain -z ...  工作区状态
;;   git rev-parse HEAD             当前 revision
;;   git symbolic-ref HEAD          分支名（vc-mode / modeline 用）
;;   git version                    每会话一次
;;
;; Windows 上一次 process spawn 约 65ms（Linux 约 5ms），所以一次打开约
;; 0.4s 全花在这里；实测摘掉这段是 0.003s。
;;
;; 取舍：保留 VC 的后端注册（diff-hl 的 gutter、magit、vc-* 命令都还要用），
;; 只去掉「打开时刷新」。modeline 不再自动显示分支/脏标记——doom-modeline
;; 只在 `vc-mode' 非空时才查状态，所以它也不会偷偷再拉 git。需要时手动
;; `M-x vc-refresh-state'，或者 SPC g g 进 magit 看分支。
;; 更想要分支显示、也愿意为此每次打开多等 0.4s，把下面这行注释掉即可。
(remove-hook 'find-file-hook #'vc-refresh-state)

;;; Rust：不再用 rustic ---------------------------------------------------
;; 首开 .rs 时 rustic 会加载 16 个模块（约 5000 行），GUI 实测 2.2s；它主要
;; 提供 cargo 命令的 UI 包装，语言智能本来就来自 rust-analyzer。这里让 .rs
;; 直接进 Emacs 内置的 rust-ts-mode（grammar 已装好），cargo 命令交回
;; `compile'（异步进程，不阻塞 UI）。
;;
;; 映射放在 `major-mode-remap-alist'：`set-auto-mode' 会在调用 rustic-mode
;; 之前就转向，所以 rustic 永远不会被加载。包本身还留着（org-babel 的
;; rust 代码块仍引用它），确认不需要后可以再加 (package! rustic :disable t)。
(when (fboundp 'rust-ts-mode)
  ;; 先加载：否则第一次打开 .rs 时 rust-ts-mode 才被 autoload 起来，此时
  ;; tree-sitter grammar 的加载路径还没配好，`set-auto-mode' 会静默退回
  ;; fundamental-mode（实测）。require 一次顺便触发 :tools tree-sitter 的
  ;; with-eval-after-load，把 extra-load-path 配上。
  (require 'rust-ts-mode nil t)
  (dolist (mode '(rust-mode rustic-mode))
    (add-to-list 'major-mode-remap-alist (cons mode 'rust-ts-mode))))

;; Doom 只给 rustic-mode 接了 eglot（rustic-mode-local-vars-hook），换 mode 后
;; 要自己补；eglot-ensure 本身是异步的（Doom 把 eglot-sync-connect 设成 0）。
(add-hook 'rust-ts-mode-hook #'eglot-ensure)

;; 原来 SPC m b / SPC m t 上挂的是 rustic 的 cargo 命令，这里用 `compile' 补回
;; 最常用的几个。`compile' 会起异步进程，失败的行仍可 M-g M-p 跳转。
(after! rust-ts-mode
  (map! :map rust-ts-mode-map
        :localleader
        (:prefix ("b" . "build")
         :desc "cargo build"  "b" (cmd! (compile "cargo build"))
         :desc "cargo check"  "c" (cmd! (compile "cargo check"))
         :desc "cargo clippy" "C" (cmd! (compile "cargo clippy"))
         :desc "cargo run"    "r" (cmd! (compile "cargo run"))
         :desc "cargo fmt"    "f" (cmd! (compile "cargo fmt")))
        (:prefix ("t" . "test")
         :desc "cargo test"   "a" (cmd! (compile "cargo test")))))
