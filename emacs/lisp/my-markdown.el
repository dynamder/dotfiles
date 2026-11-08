;;; my-markdown.el --- Markdown 写作环境 -*- lexical-binding: t; -*-

;; SPDX-License-Identifier: MIT

;;; Commentary:
;;
;; 写中文 Markdown 有两个硬约束，这个文件的配置基本都围着它们转：
;;
;; 1. 不要用 auto-fill 插真实换行。
;;    GitHub 之类的渲染器会把段落里的换行当成分段，中文又没有空格，
;;    插了换行排版会碎掉。所以要软换行：visual-line-mode。
;;
;; 2. 表格必须用 valign 做视觉对齐。
;;    一个汉字占两列，纯文本对齐（markdown-mode 默认那种）一定歪。
;;    valign 是按显示宽度渲染的，中英混排的表格才对得齐。
;;
;; 预览要外部渲染器，优先 pandoc。没有 pandoc 时 markdown-mode 的预览和导出
;; 会报错，但编辑、补全、折叠这些都不受影响。
;;
;; 3. Mermaid 图也只能外部渲染。
;;    markdown-mode 是 font-lock 主模式，只给 ```mermaid 块上色，不会执行它，
;;    它唯一能显示的图像是 ![](file)。所以这里自己调 mmdc（mermaid-cli）：光标
;;    停在块里按 C-c C-m，渲染成 png 放进 *mermaid* buffer。没有 mmdc 时报错，
;;    其余功能不受影响。为什么没走现成的 markdown-mermaid，见文件末尾那一段。
;;
;; 这里同样没有 :ensure，原因见 my-packages.el：装包是显式动作。

;;; Code:

;;; ---------------------------------------------------------------------------
;;; 写作模式的开关（纯内置，不依赖包）
;;; ---------------------------------------------------------------------------

(defun my/markdown-setup ()
  "进入 markdown 之后的写作环境设置。"
  ;; 软换行：只影响显示，不动文件内容
  (visual-line-mode 1)
  (setq-local truncate-lines nil)
  ;; 中文段落行距再放松一点，比代码里舒服
  (setq-local line-spacing 0.25)
  ;; 中文标点后面不应该有「西文句末要两个空格」的假设
  (setq-local sentence-end-double-space nil))

(add-hook 'markdown-mode-hook #'my/markdown-setup)

;;; ---------------------------------------------------------------------------
;;; 依赖包
;;; ---------------------------------------------------------------------------

(when (bound-and-true-p my/packages-ready)

  ;; markdown 本体
  (use-package markdown-mode
    :mode (("\\.md\\'"       . markdown-mode)
           ("\\.markdown\\'" . markdown-mode)
           ("README\\.md\\'"  . gfm-mode))
    :custom
    (markdown-fontify-code-blocks-natively t) ; 代码块里按对应语言着色
    (markdown-enable-math t)                  ; 支持 $...$ / $$...$$
    (markdown-list-indent-width 2)
    (markdown-hide-markup nil)                ; 中文写作时保留标记更踏实
    :config
    ;; 有 pandoc 就用它渲染预览 / 导出，没有就保持默认命令。
    ;; --embed-resources 把图片内联成 data URI：预览的 HTML 是写到临时目录里的，
    ;; 不内联的话 ![](images/a.png) 这种相对路径在临时目录里全是断的。
    (when (executable-find "pandoc")
      (setq markdown-command
            (concat "pandoc -f gfm -t html5 --standalone"
                    " --embed-resources --resource-path=."))))

  ;; C-c ' 把代码块拿到独立 buffer 里按真实语言编辑
  (use-package edit-indirect
    :defer t)

  ;; 正文用比例字体（Noto Serif SC），代码和代码块保持等宽
  (use-package mixed-pitch
    :hook (markdown-mode . mixed-pitch-mode))

  ;; 居中窄栏。注意 olivetti-body-width 的单位是「列」，
  ;; 一个汉字占两列，所以 90 列大约是一行 45 个汉字。
  (use-package olivetti
    :custom
    (olivetti-body-width 90)
    :hook (markdown-mode . olivetti-mode))

  ;; 按显示宽度对齐表格：中文表格能不能看，全靠它
  (use-package valign
    :hook ((markdown-mode . valign-mode)
           (org-mode      . valign-mode))))

;;; ---------------------------------------------------------------------------
;;; Mermaid：```mermaid 块 → png
;;;
;;; 不用 MELPA 上的 markdown-mermaid：它把 --width / --height 写死在
;;; `call-process' 的参数里，而 mermaid-cli 12 把这两个选项换成了 --size，
;;; 于是 mmdc 直接退出，而它仍然提示 "Preview generated."——因为输出文件是
;;; `make-temp-file' 提前建好的，判「文件存在」永远为真，最后看到的是空图。
;;; 这里自己调，参数跟着 12 走，顺便把主题配色也一并喂进去。
;;;
;;; 渲染一次要起一个 headless chromium，几百毫秒到几秒，所以按「代码 + 配色」
;;; 的哈希缓存：同一段代码只渲染一次，换主题后哈希变了会自动重渲染。
;;; ---------------------------------------------------------------------------

(defcustom my/mermaid-size 1600
  "渲染出的 PNG 最长边的像素数。"
  :type 'integer
  :group 'markdown)

(defvar my/mermaid-cache-dir
  (expand-file-name
   "emacs/mermaid/"
   (let ((xdg (getenv "XDG_CACHE_HOME")))
     (if (and xdg (not (string-empty-p xdg))) xdg (expand-file-name "~/.cache"))))
  "渲染结果缓存目录。放在 XDG_CACHE_HOME 下，不进仓库。")

(defun my/mermaid--block-at-point ()
  "返回光标所在 mermaid 代码块的内容；不在块里返回 nil。"
  (save-excursion
    (let ((case-fold-search t)
          (origin (point)))
      ;; 往回找最近的 ```mermaid 开围栏，再往后找它的收围栏；
      ;; 两段都找到了，还要确认 point 确实落在中间，否则只是在块外面。
      (when (re-search-backward "^[ \t]*\\(`\\{3,\\}\\)[ \t]*mermaid[ \t]*$" nil t)
        (let ((beg (line-beginning-position 2))
              (fence (length (match-string 1))))
          (when (re-search-forward
                 (format "^[ \t]*`\\{%d,\\}[ \t]*$" fence) nil t)
            (let ((end (line-beginning-position)))
              (when (and (< beg origin) (< origin end))
                (buffer-substring-no-properties beg end)))))))))

(defun my/mermaid--theme-config ()
  "按当前主题生成 mermaid 配置 JSON。
主色取 default 背景，文字取 default 前景，边框和连线借 font-lock 的两个 face，
这样 diagram 和你 buffer 的配色是一套。"
  (let* ((bg (face-attribute 'default :background nil t))
         (fg (face-attribute 'default :foreground nil t))
         (border (face-attribute 'font-lock-type-face :foreground nil t))
         (line (face-attribute 'font-lock-constant-face :foreground nil t))
         ;; 没设过颜色的 face 返回的是字符串 "unspecified-bg" / "unspecified-fg"
         ;; （Emacs 31 实测如此，batch 和 tty 下都是），直接喂给 mermaid 会报
         ;; Unsupported color format，所以这里只认真正的色值。
         (color (lambda (v fallback)
                  (if (and (stringp v) (not (string-prefix-p "unspecified" v)))
                      v fallback))))
    (require 'json)
    (json-encode
     `((theme . "base")
       (themeVariables
        . ((primaryColor . ,(funcall color bg "#ffffff"))
           (primaryTextColor . ,(funcall color fg "#000000"))
           (primaryBorderColor . ,(funcall color border (funcall color fg "#000000")))
           (lineColor . ,(funcall color line (funcall color fg "#000000")))
           (secondaryColor . ,(funcall color bg "#ffffff"))
           (tertiaryColor . ,(funcall color bg "#ffffff"))))))))

(defun my/mermaid--render (code)
  "把 CODE 渲染成 png 并返回文件路径；失败返回 nil，细节留在 `*mermaid-error*'。"
  (let* ((mmdc (or (executable-find "mmdc")
                   (user-error "mmdc not found (install mermaid-cli)")))
         (config (my/mermaid--theme-config))
         (key (secure-hash 'sha1 (concat code "\0" config)))
         (png (expand-file-name (concat key ".png") my/mermaid-cache-dir))
         (json-file (expand-file-name "config.json" my/mermaid-cache-dir)))
    (unless (file-exists-p png)
      (make-directory my/mermaid-cache-dir t)
      (with-temp-file json-file (insert config))
      (let ((mmd (make-temp-file "mermaid-" nil ".mmd"))
            (err (get-buffer-create "*mermaid-error*")))
        (unwind-protect
            (progn
              (with-temp-file mmd (insert code))
              (with-current-buffer err (erase-buffer))
              ;; -b transparent：让图的底色跟 buffer 走，而不是刷一块白
              (call-process mmdc nil err nil
                            "-i" mmd
                            "-o" png
                            "-c" json-file
                            "-b" "transparent"
                            "--size" (number-to-string my/mermaid-size))
              ;; 失败时 mmdc 可能留下半个文件，删掉，下次还能重来
              (unless (and (file-exists-p png)
                           (> (file-attribute-size (file-attributes png)) 0))
                (ignore-errors (delete-file png))))
          (ignore-errors (delete-file mmd)))))
    ;; 注意这里要重新判一次：缓存命中时上面的 `unless' 整个没执行，
    ;; 直接把它当返回值就成了 nil——第二张一模一样的图反而报错。
    (when (and (file-exists-p png)
               (> (file-attribute-size (file-attributes png)) 0))
      png)))

(defun my/markdown-mermaid-preview ()
  "渲染光标所在的 mermaid 代码块，结果显示在 `*mermaid*' buffer 里。"
  (interactive)
  (let ((code (my/mermaid--block-at-point)))
    (unless code (user-error "Point is not inside a mermaid block"))
    (let ((png (my/mermaid--render code)))
      (if (null png)
          (progn (display-buffer "*mermaid-error*")
                 (message "Mermaid render failed, see *mermaid-error*"))
        (let ((buf (get-buffer-create "*mermaid*")))
          (with-current-buffer buf
            (let ((inhibit-read-only t))
              (erase-buffer)
              (insert-file-contents png)
              (image-mode)))
          (display-buffer buf))
        (message "Mermaid rendered.")))))

(with-eval-after-load 'markdown-mode
  (define-key markdown-mode-map (kbd "C-c C-m") #'my/markdown-mermaid-preview))

(provide 'my-markdown)
;;; my-markdown.el ends here
