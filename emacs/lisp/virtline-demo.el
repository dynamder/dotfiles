;;; virtline-demo.el --- Demo for virtline -*- lexical-binding: t; -*-

;;; Commentary:
;;
;; M-x virtline-demo RET
;;
;; Creates a scratch buffer with a fake code excerpt, one hint card, and binds
;; C-c v i to an inline-assistant entry point:
;;
;;   C-c v i      read a prompt in the minibuffer, then stream a fake reply
;;                into a new card at point (or at the selection start);
;;   C-u C-c v i  pick a preset (explain / refactor / tests / fix) first;
;;   C-g          abort the prompt: no card is created, nothing is sent.
;;
;; The prompt is deliberately a plain `read-string': the minibuffer blocks
;; keyboard commands only while you type, and the request itself is sent after
;; it returns.  `virtline-demo-stop' cancels any in-flight fake streams.

;;; Code:

(require 'cl-lib)
(require 'virtline)
(require 'subr-x)

(defvar virtline-demo--history nil
  "History of inline prompts, kept across sessions via `savehist'.")

(when (boundp 'savehist-additional-variables)
  (add-to-list 'savehist-additional-variables 'virtline-demo--history))

(defvar virtline-demo--timers nil
  "Fake streaming timers started by the demo.")

(defconst virtline-demo--presets
  '("explain" "refactor" "tests" "fix"))

;;; Fake backend -------------------------------------------------------

(defun virtline-demo--leaf-binary ()
  "Find leaf on PATH or in the usual cargo/local bin directories."
  (or (executable-find "leaf")
      (cl-find-if #'file-exists-p
                  (list (expand-file-name "~/.cargo/bin/leaf")
                        (expand-file-name "~/.local/bin/leaf")))))

(defun virtline-demo--leaf (markdown width)
  "Render MARKDOWN to ANSI at WIDTH, falling back to plain text."
  (let ((rendered
         (when-let* ((leaf (virtline-demo--leaf-binary)))
           (with-temp-buffer
             (insert markdown)
             (when (zerop (call-process-region
                           (point-min) (point-max) leaf t t nil
                           "--inline" (format "ansi:%d" width)))
               (buffer-string))))))
    (virtline-ansi-text
     (if (and rendered (not (string-empty-p rendered)))
         rendered
       markdown))))

(defun virtline-demo--snippet (text)
  "First few lines of TEXT, shortened, for echoing the context back."
  (let* ((lines (split-string (string-trim (or text "")) "\n"))
         (head (cl-subseq lines 0 (min 5 (length lines)))))
    (if head
        (mapconcat (lambda (line)
                     (truncate-string-to-width line 60 nil nil "…"))
                   head "\n")
      "（无）")))

(defun virtline-demo--reply (prompt context preset)
  "Build the fake reply that echoes PROMPT and CONTEXT."
  (format "## 关于「%s」

> 你问：%s

上下文片段：

```text
%s
```

### 会怎么做

1. 卡片是 display-only 的：overlay 的 `after-string`，不进 buffer；
2. 每页高度按窗口夹紧，短页用空行补齐，翻页不会顶动下面的内容；
3. 流式更新按 60ms 节流，结束时再用 leaf 重排一次。

### 关键代码

```lisp
(virtline-update card
                 (split-string text \"\\n\"))
```

| 组件 | 做法 |
|------|------|
| 虚拟行 | `after-string` |
| 颜色 | `ansi-color` → `face` |
| 多卡 | `priority` + 块间跳转 |

> 这是一段假回复，用来演示入口、取消和流式渲染。
"
          (or preset "ask") prompt (virtline-demo--snippet context)))

;;; Streaming ----------------------------------------------------------

(defun virtline-demo--cancel (timer)
  "Cancel TIMER and forget it."
  (when (timerp timer)
    (cancel-timer timer))
  (setq virtline-demo--timers (delq timer virtline-demo--timers)))

(defun virtline-demo--stream (card text)
  "Stream TEXT into CARD, then render it as markdown."
  (let* ((buffer (current-buffer))
         (title (virtline-title card))
         (pos 0)
         (step 28)
         timer)
    (setq timer
          (run-with-timer
           0.06 0.06
           (lambda ()
             (cond
              ((not (buffer-live-p buffer))
               (virtline-demo--cancel timer))
              ((not (virtline--live-p card))
               (virtline-demo--cancel timer))
              (t
               (setq pos (min (length text) (+ pos step)))
               (with-current-buffer buffer
                 (virtline-update
                  card (split-string (substring text 0 pos) "\n"))
                 (virtline-goto-page card 'last))
               (when (>= pos (length text))
                 (virtline-demo--cancel timer)
                 (with-current-buffer buffer
                   (when (virtline--live-p card)
                     (setf (virtline-title card)
                           (replace-regexp-in-string " · streaming" "" title))
                     (virtline-update
                      card (split-string
                            (virtline-demo--leaf text (virtline--width card))
                            "\n"))
                     (virtline-goto-page card 0)))
                 (message "DSH: 完成（C-c v n/p 翻页，d 清除）")))))))
    (push timer virtline-demo--timers)
    timer))

;;; Entry point --------------------------------------------------------

(defun virtline-demo-send (anchor prompt context preset)
  "Create a card at ANCHOR and stream a fake reply for PROMPT and CONTEXT.
Separated from the minibuffer command so it can be driven from tests."
  (let ((card (virtline-create
               anchor (list "…")
               :title (format "DSH · %s · streaming" (or preset "ask")))))
    (virtline-demo--stream card
                           (virtline-demo--reply prompt context preset))
    card))

;;;###autoload
(defun virtline-demo-inline (&optional preset)
  "Ask for a prompt in the minibuffer and stream a reply into a card.
With a prefix argument, pick one of `virtline-demo--presets' first.
`C-g' at the prompt aborts before anything is created or sent."
  (interactive
   (list (when current-prefix-arg
           (completing-read "DSH preset: " virtline-demo--presets nil t))))
  (let* ((anchor (if (use-region-p) (region-beginning) (point)))
         (context (if (use-region-p)
                      (buffer-substring-no-properties (region-beginning) (region-end))
                    (or (thing-at-point 'line t) "")))
         (prompt (read-string (format "DSH%s: "
                                      (if preset (format " [%s]" preset) ""))
                              nil 'virtline-demo--history)))
    (when (string-empty-p (string-trim prompt))
      (user-error "空 prompt，已取消"))
    (virtline-demo-send anchor prompt context preset)
    (message "DSH: 已发送（C-c v n/p 翻页，d 清除）")))

;;;###autoload
(defun virtline-demo-stop ()
  "Cancel every fake stream started by `virtline-demo'."
  (interactive)
  (mapc #'cancel-timer (copy-sequence virtline-demo--timers))
  (setq virtline-demo--timers nil)
  (message "virtline demo: stopped"))

;;;###autoload
(defun virtline-demo ()
  "Open a scratch buffer wired to the inline-assistant demo."
  (interactive)
  (virtline-demo-stop)
  (let ((buffer (get-buffer-create "*virtline-demo*")))
    (switch-to-buffer buffer)
    (read-only-mode -1)
    (erase-buffer)
    (dotimes (i 24)
      (insert (format "line %02d: (message \"hello from %d\")\n" i i)))
    (goto-char (point-min))
    (forward-line 1)
    (virtline-create (point)
                     (list "C-c v i  唤起 inline assistant（C-u 选预设）"
                           "RET 发送后卡片流式更新；C-g 取消，不建卡")
                     :title "virtline demo")
    (goto-char (point-min))
    (forward-line 11)
    (virtline-mode 1)
    (local-set-key (kbd "C-c v i") #'virtline-demo-inline)
    (message "C-c v i 唤起 inline assistant；选中几行再按，选区会作为上下文")))

(provide 'virtline-demo)
;;; virtline-demo.el ends here
