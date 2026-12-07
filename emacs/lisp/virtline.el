;;; virtline.el --- Multi-line virtual blocks for Emacs buffers -*- lexical-binding: t; -*-

;; Author: dotfiles
;; Keywords: convenience, tools
;; Package-Requires: ((emacs "29.1"))

;;; Commentary:
;;
;; `virtline' renders a block of display-only lines ("virtual lines") anchored
;; to a buffer line, using an overlay's `before-string' / `after-string'.  The
;; block never touches buffer text: no undo entries, no save/LSP/git noise.
;;
;;   (setq block (virtline-create (point) '("hello" "world") :title "demo"))
;;   (virtline-update block '("new" "content"))
;;   (virtline-delete block)
;;
;; Blocks are paginated: a block taller than the window cannot be scrolled
;; through (window-start must be a buffer position, so redisplay cannot start
;; in the middle of an overlay string).  Keep every page inside the window and
;; let the user page through with `virtline-next-page' / `virtline-prev-page'.
;;
;; Limitations worth knowing:
;; - point cannot enter the block; `next-line' jumps over it wholesale;
;; - `isearch'/`occur' do not see it;
;; - the block is not a buffer line, so line numbers skip it.

;;; Code:

(require 'cl-lib)
(require 'ansi-color)

(defgroup virtline nil
  "Display-only multi-line blocks in buffers."
  :group 'editing
  :prefix "virtline-")

(defface virtline-face
  '((t :inherit default :extend t :background "#26233a"))
  "Base face of a virtual line block (Rosé Pine `overlay').")

(defface virtline-title-face
  '((t :inherit bold :extend t :background "#403d52" :foreground "#e0def4"))
  "Face of a block's title row.")

(defface virtline-footer-face
  '((t :inherit italic :extend t :background "#26233a" :foreground "#908caa"))
  "Face of a block's footer row.")

(defcustom virtline-max-rows 12
  "Maximum number of content rows per page.
The block is additionally clamped so that title, content and footer fit in
the window; a taller block could not be scrolled into view."
  :type 'integer)

(defcustom virtline-min-width 30
  "Minimum width, in columns, used to render a block."
  :type 'integer)

(defcustom virtline-pad-pages t
  "When non-nil, every page of a block has the same height.
Without padding, moving to a short last page shrinks the block and shifts
everything below it; with several blocks in one buffer that is disorienting."
  :type 'boolean)

(defvar virtline--serial 0
  "Creation counter, used to order blocks anchored on the same line.")

(defvar-local virtline--blocks nil
  "Virtual line blocks registered in this buffer.")

(cl-defstruct (virtline (:constructor make-virtline))
  buffer overlay lines title rows page folded above on-delete)

(defun virtline--live-p (vl)
  "Return non-nil when VL still has a live overlay."
  (let ((ov (virtline-overlay vl)))
    (and (overlayp ov) (overlay-buffer ov) t)))

(defun virtline--prune ()
  "Drop blocks whose anchor line was deleted."
  (setq virtline--blocks (cl-remove-if-not #'virtline--live-p virtline--blocks)))

(defun virtline--windows (vl)
  "Return the windows currently showing VL's buffer."
  (get-buffer-window-list (virtline-buffer vl) nil t))

(defun virtline--width (vl)
  "Render width: the narrowest window showing VL's buffer, in columns."
  (let ((windows (virtline--windows vl)))
    (max virtline-min-width
         (if windows
             (apply #'min (mapcar #'window-body-width windows))
           (window-body-width (selected-window))))))

(defun virtline--height-cap (vl)
  "Rows that fit in the shortest window showing VL, keeping one row of margin."
  (let ((windows (virtline--windows vl)))
    (max 1 (- (if windows
                  (apply #'min (mapcar #'window-body-height windows))
                (window-body-height (selected-window)))
              2))))

(defun virtline--rows (vl)
  "Effective content rows per page for VL."
  (let* ((chrome (+ (if (virtline-title vl) 1 0) 1)) ; title? + footer
         (cap (max 1 (- (virtline--height-cap vl) chrome))))
    (min (or (virtline-rows vl) virtline-max-rows) cap)))

(defun virtline--pad (string width)
  "Truncate STRING to WIDTH columns and pad it with spaces."
  (let* ((string (if (> (string-width string) width)
                     (truncate-string-to-width string width nil nil "…")
                   string))
         (string (concat string
                         (make-string (max 0 (- width (string-width string))) ?\s))))
    string))

(defun virtline--row (text width face)
  "Render TEXT as one padded row of WIDTH columns using FACE."
  (let ((row (virtline--pad (concat " " text) width)))
    (add-face-text-property 0 (length row) face 'append row)
    row))

(defun virtline--line (text width)
  (virtline--row text width 'virtline-face))

(defun virtline--footer (vl page pages total)
  (if (virtline-folded vl)
      (format "已折叠 · %d 行 · f 展开 · d 清除" total)
    (format "%s · n/p 翻页 · f 折叠 · d 清除"
            (if (> pages 1)
                (format "%d/%d" (1+ page) pages)
              (format "%d 行" total)))))

;;;###autoload
(defun virtline-create (pos lines &rest args)
  "Create a virtual block anchored to POS, showing LINES.

ARGS is a plist with:
  :title    optional string shown in the title row;
  :rows     override `virtline-max-rows' for this block;
  :above    when non-nil, display the block above the anchor line;
  :priority display order for blocks sharing an anchor line: a higher
            priority is shown closer to the anchor line.  Defaults to
            creation order, so the newest block comes first;
  :on-delete function called with the block when it is deleted.

LINES is a list of strings; they are truncated to the window width.  Use
`virtline-ansi-text' to turn ANSI-coloured output into propertized strings."
  (let* ((buffer (current-buffer))
         (bol (save-excursion (goto-char pos) (line-beginning-position)))
         (eol (save-excursion (goto-char pos) (line-end-position)))
         (vl (make-virtline :buffer buffer
                            :lines (copy-sequence lines)
                            :title (plist-get args :title)
                            :rows (plist-get args :rows)
                            :page 0
                            :folded nil
                            :above (plist-get args :above)
                            :on-delete (plist-get args :on-delete))))
    (setq virtline--serial (1+ virtline--serial))
    (setf (virtline-overlay vl) (make-overlay bol eol buffer))
    (overlay-put (virtline-overlay vl) 'virtline vl)
    (overlay-put (virtline-overlay vl) 'priority
                 (or (plist-get args :priority) virtline--serial))
    (overlay-put (virtline-overlay vl) 'evaporate t)
    (push vl virtline--blocks)
    (virtline-refresh vl)
    vl))

(defun virtline-update (vl lines)
  "Replace the content of VL with LINES and redisplay it."
  (setf (virtline-lines vl) (copy-sequence lines))
  (virtline-refresh vl))

;;;###autoload
(defun virtline-delete (vl)
  "Delete VL and its overlay."
  (when (virtline--live-p vl)
    (delete-overlay (virtline-overlay vl)))
  (when (virtline-on-delete vl)
    (funcall (virtline-on-delete vl) vl))
  (when (buffer-live-p (virtline-buffer vl))
    (with-current-buffer (virtline-buffer vl)
      (setq virtline--blocks (delq vl virtline--blocks)))))

(defun virtline-refresh (vl)
  "Redisplay VL and return the generated overlay string."
  (when (buffer-live-p (virtline-buffer vl))
    (with-current-buffer (virtline-buffer vl)
      (let* ((width (virtline--width vl))
             (rows (virtline--rows vl))
             (lines (virtline-lines vl))
             (total (length lines))
             (folded (virtline-folded vl))
             (per (max 1 (if folded 2 rows)))
             (height (when virtline-pad-pages
                       (min (if folded 2 rows) total)))
             (pages (max 1 (ceiling total per)))
             (page (min (max 0 (virtline-page vl)) (1- pages)))
             (start (* page per))
             (body (cl-subseq lines start (min total (+ start per))))
             (parts nil))
        (setf (virtline-page vl) page)
        (when (virtline-title vl)
          (push (virtline--row (virtline-title vl) width 'virtline-title-face)
                parts))
        (dolist (line body)
          (push (virtline--line line width) parts))
        (when height
          (dotimes (_ (max 0 (- height (length body))))
            (push (virtline--line "" width) parts)))
        (push (virtline--row (virtline--footer vl page pages total)
                             width 'virtline-footer-face)
              parts)
        (let* ((string (concat (mapconcat #'identity (nreverse parts) "\n") "\n"))
               ;; A card after the last line of a buffer that lacks a final
               ;; newline would start on that line's row; push it down.
               (string (if (and (not (virtline-above vl))
                                (let ((end (overlay-end (virtline-overlay vl))))
                                  (and (= end (point-max))
                                       (not (eq (char-before end) ?\n)))))
                           (concat "\n" string)
                         string)))
          (when (virtline--live-p vl)
            (overlay-put (virtline-overlay vl)
                         (if (virtline-above vl) 'before-string 'after-string)
                         string))
          string)))))

(defun virtline-at (&optional pos)
  "Return the block anchored at POS, or nil."
  (virtline--prune)
  (let ((pos (or pos (point))))
    (cl-find-if (lambda (vl)
                  (let ((ov (virtline-overlay vl)))
                    (and (overlayp ov) (overlay-buffer ov)
                         (<= (overlay-start ov) pos)
                         (<= pos (overlay-end ov)))))
                virtline--blocks)))

(defun virtline--anchor-line (vl)
  "Line number VL is anchored to."
  (line-number-at-pos (overlay-start (virtline-overlay vl))))

(defun virtline-nearest (&optional pos)
  "Return the live block closest to POS, or nil.
Distance is measured in buffer lines.  On a tie the block above point wins:
you are more likely to act on the answer you just scrolled past than on the
one below the line you are editing."
  (virtline--prune)
  (let ((line (line-number-at-pos (or pos (point))))
        (best nil) (best-dist nil) (best-above nil))
    (dolist (vl (cl-remove-if-not #'virtline--live-p virtline--blocks))
      (let* ((anchor (virtline--anchor-line vl))
             (dist (abs (- line anchor)))
             (above (if (<= anchor line) 1 0)))
        (when (or (null best)
                  (< dist best-dist)
                  (and (= dist best-dist) (> above best-above)))
          (setq best vl best-dist dist best-above above))))
    best))

(defun virtline-blocks (&optional buffer)
  "Return live blocks in BUFFER, ordered by anchor line.
Blocks sharing a line are ordered by display priority, newest first."
  (with-current-buffer (or buffer (current-buffer))
    (virtline--prune)
    (sort (cl-remove-if-not #'virtline--live-p virtline--blocks)
          (lambda (a b)
            (let ((la (virtline--anchor-line a))
                  (lb (virtline--anchor-line b)))
              (if (= la lb)
                  (> (or (overlay-get (virtline-overlay a) 'priority) 0)
                     (or (overlay-get (virtline-overlay b) 'priority) 0))
                (< la lb)))))))

(defun virtline-goto-page (vl page)
  "Show PAGE of VL.  PAGE may be `last'."
  (setf (virtline-page vl) (if (eq page 'last) most-positive-fixnum (max 0 page)))
  (virtline-refresh vl))

(defun virtline-fold-toggle (vl)
  "Fold or unfold VL."
  (setf (virtline-folded vl) (not (virtline-folded vl)))
  (setf (virtline-page vl) 0)
  (virtline-refresh vl))

(defun virtline-refresh-all (&optional buffer)
  "Redisplay every block in BUFFER."
  (with-current-buffer (or buffer (current-buffer))
    (virtline--prune)
    (dolist (vl virtline--blocks)
      (virtline-refresh vl))))

(defun virtline--window-size-change (&rest _)
  "Re-render blocks after the window geometry changed."
  (dolist (buffer (buffer-list))
    (when (and (buffer-local-value 'virtline--blocks buffer)
               (get-buffer-window buffer t))
      (with-current-buffer buffer
        (virtline-refresh-all)))))

(add-hook 'window-size-change-functions #'virtline--window-size-change)
(add-hook 'window-configuration-change-hook #'virtline--window-size-change)

;;; ANSI helper

(defun virtline-ansi-text (string)
  "Turn ANSI SGR sequences in STRING into `face' text properties.
`ansi-color-apply' stores colours in `font-lock-face', which is not reliable
inside overlay strings, so copy it over to `face'."
  (let ((text (ansi-color-apply string))
        (index 0))
    (while (< index (length text))
      (let ((face (get-text-property index 'font-lock-face text)))
        (when face
          (put-text-property index (1+ index) 'face face text)))
      (setq index (1+ index)))
    text))

;;; Commands

(defun virtline--block-at-point ()
  (or (virtline-at) (virtline-nearest)
      (user-error "当前 buffer 没有 virtline 块")))

(defun virtline-next-page (&optional n)
  "Show the next page of the block at point."
  (interactive "p")
  (let ((vl (virtline--block-at-point)))
    (virtline-goto-page vl (+ (virtline-page vl) (or n 1)))))

(defun virtline-prev-page (&optional n)
  "Show the previous page of the block at point."
  (interactive "p")
  (let ((vl (virtline--block-at-point)))
    (virtline-goto-page vl (- (virtline-page vl) (or n 1)))))

;;;###autoload
(defun virtline-toggle-fold ()
  "Fold or unfold the block at point."
  (interactive)
  (virtline-fold-toggle (virtline--block-at-point)))

;;;###autoload
(defun virtline-delete-here ()
  "Delete the block at point."
  (interactive)
  (virtline-delete (virtline--block-at-point)))

(defun virtline--goto-anchor (vl)
  (goto-char (overlay-start (virtline-overlay vl)))
  (beginning-of-line)
  (message "L%d  %s" (virtline--anchor-line vl) (or (virtline-title vl) "")))

(defun virtline-next-block (&optional n)
  "Jump to the anchor of the N-th next block."
  (interactive "p")
  (dotimes (_ (or n 1))
    (let* ((line (line-number-at-pos))
           (next (cl-find-if (lambda (vl) (> (virtline--anchor-line vl) line))
                             (virtline-blocks))))
      (if next
          (virtline--goto-anchor next)
        (user-error "后面没有 virtline 块")))))

(defun virtline-prev-block (&optional n)
  "Jump to the anchor of the N-th previous block."
  (interactive "p")
  (dotimes (_ (or n 1))
    (let* ((line (line-number-at-pos))
           (prev (car (last (cl-remove-if-not
                             (lambda (vl) (< (virtline--anchor-line vl) line))
                             (virtline-blocks))))))
      (if prev
          (virtline--goto-anchor prev)
        (user-error "前面没有 virtline 块")))))

;;;###autoload
(defun virtline-list ()
  "Pick one of the blocks in the current buffer and jump to its anchor."
  (interactive)
  (let* ((blocks (virtline-blocks))
         (choices (cl-loop for vl in blocks
                           for index from 1
                           collect (cons (format "%2d. L%-4d %-24s %d 行"
                                                 index
                                                 (virtline--anchor-line vl)
                                                 (or (virtline-title vl) "(无标题)")
                                                 (length (virtline-lines vl)))
                                         vl))))
    (unless choices
      (user-error "当前 buffer 没有 virtline 块"))
    (virtline--goto-anchor
     (cdr (assoc (completing-read "Virtline: " choices nil t) choices)))))

;;;###autoload
(defun virtline-delete-all ()
  "Delete every block in the current buffer."
  (interactive)
  (let ((blocks (copy-sequence virtline--blocks)))
    (dolist (vl blocks)
      (virtline-delete vl))
    (message "已清除 %d 个 virtline 块" (length blocks))))

(defvar virtline-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "C-c v n") #'virtline-next-page)
    (define-key map (kbd "C-c v p") #'virtline-prev-page)
    (define-key map (kbd "C-c v f") #'virtline-toggle-fold)
    (define-key map (kbd "C-c v d") #'virtline-delete-here)
    (define-key map (kbd "C-c v ]") #'virtline-next-block)
    (define-key map (kbd "C-c v [") #'virtline-prev-block)
    (define-key map (kbd "C-c v l") #'virtline-list)
    (define-key map (kbd "C-c v D") #'virtline-delete-all)
    map)
  "Keymap for `virtline-mode'.")

;;;###autoload
(define-minor-mode virtline-mode
  "Minor mode for navigating virtline blocks in the current buffer."
  :lighter " VL"
  :keymap virtline-mode-map)

(provide 'virtline)
;;; virtline.el ends here
