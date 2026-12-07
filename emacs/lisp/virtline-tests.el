;;; virtline-tests.el --- Regression tests for virtline -*- lexical-binding: t; -*-

;;; Commentary:
;;
;; Run from the repository root:
;;
;;   emacs -Q --batch -L emacs/lisp -l emacs/lisp/virtline-tests.el \
;;         -f ert-run-tests-batch-and-exit

;;; Code:

(require 'ert)
(require 'virtline)

(defun virtline-tests--rows (block)
  (length (split-string (virtline-refresh block) "\n" t)))

(defun virtline-tests--footer (block)
  (car (last (split-string (virtline-refresh block) "\n" t))))

(defun virtline-tests--block-at-line (line &rest args)
  "Create a block anchored at LINE in the current buffer."
  (goto-char (point-min))
  (forward-line (1- line))
  (apply #'virtline-create (point) args))

(ert-deftest virtline-pagination-keeps-height ()
  "Pages have a fixed height; the short last page is padded."
  (with-temp-buffer
    (insert "anchor\n")
    (let* ((lines (mapcar (lambda (i) (format "row %02d" i))
                          (number-sequence 1 40)))
           (block (virtline-create (point-min) lines :title "T")))
      (should (= 14 (virtline-tests--rows block))) ; title + 12 + footer
      (virtline-goto-page block 'last)
      (should (= 14 (virtline-tests--rows block)))
      (should (string-match-p "4/4" (virtline-tests--footer block)))
      (let ((virtline-pad-pages nil))
        (should (= 6 (virtline-tests--rows block))))
      (virtline-fold-toggle block)
      (should (= 4 (virtline-tests--rows block)))
      (should (string-match-p "已折叠" (virtline-tests--footer block)))
      (virtline-delete block))))

(ert-deftest virtline-same-anchor-order ()
  "Blocks on one line stack newest-first and can be removed together."
  (with-temp-buffer
    (insert "anchor\nnext\n")
    (let* ((old (virtline-create (point-min) '("OLD")))
           (new (virtline-create (point-min) '("NEW"))))
      (should (> (overlay-get (virtline-overlay new) 'priority)
                 (overlay-get (virtline-overlay old) 'priority)))
      (should (equal (virtline-blocks) (list new old)))
      (virtline-delete-all)
      (should-not (virtline-blocks)))))

(ert-deftest virtline-targeting ()
  "Exact anchor wins; otherwise nearest line, ties go to the block above."
  (with-temp-buffer
    (dotimes (i 40) (insert (format "line %02d\n" i)))
    (let ((upper (virtline-tests--block-at-line 10 '("A")))
          (lower (virtline-tests--block-at-line 30 '("B"))))
      (goto-char (point-min))
      (forward-line 19)                 ; line 20: equal distance
      (should (eq (virtline-nearest) upper))
      (forward-line 19)                 ; line 39: closer to B
      (should (eq (virtline-nearest) lower))
      (goto-char (point-min))
      (forward-line 29)                 ; line 30
      (should (eq (virtline-at (point)) lower))
      (virtline-delete upper)
      (virtline-delete lower))))

(ert-deftest virtline-navigation ()
  "next/prev block jump between anchor lines."
  (with-temp-buffer
    (dotimes (i 40) (insert (format "line %02d\n" i)))
    (let ((a (virtline-tests--block-at-line 10 '("A")))
          (b (virtline-tests--block-at-line 30 '("B"))))
      (goto-char (point-min))
      (virtline-next-block)
      (should (= 10 (line-number-at-pos)))
      (virtline-next-block)
      (should (= 30 (line-number-at-pos)))
      (virtline-prev-block)
      (should (= 10 (line-number-at-pos)))
      (should-error (virtline-prev-block) :type 'user-error)
      (virtline-delete a)
      (virtline-delete b))))

(ert-deftest virtline-width-uses-narrowest-window ()
  "A block renders to the narrowest window showing its buffer."
  (with-temp-buffer
    (insert "anchor\n")
    (let* ((block (virtline-create (point-min) '("x")))
           (buffer (current-buffer))
           (original (selected-window)))
      (let ((previous (window-buffer original)))
        (unwind-protect
            (progn
              (set-window-buffer original buffer)
            (let ((other (split-window original nil 'right)))
              (set-window-buffer other buffer)
                (should (= (virtline--width block)
                           (apply #'min
                                  (mapcar #'window-body-width
                                          (get-buffer-window-list buffer nil t)))))))
          (when (and (window-live-p original) (> (length (window-list)) 1))
            (delete-other-windows original))
          (set-window-buffer original previous)
          (virtline-delete block))))))

(ert-deftest virtline-eob-without-newline ()
  "A card after the final line is pushed to its own row."
  (with-temp-buffer
    (insert "last line without newline")
    (goto-char (point-max))
    (let* ((block (virtline-create (point) '("card")))
           (string (virtline-refresh block)))
      (should (eq (aref string 0) ?\n))
      (virtline-delete block))))

(ert-deftest virtline-ansi-and-width ()
  "ANSI colours become face properties; CJK rows keep the requested width."
  (with-temp-buffer
    (insert "x")
    (let ((text (virtline-ansi-text "\e[31mred\e[0m plain")))
      (should (equal (get-text-property 0 'face text) '(:foreground "red3"))))
    (should (= 40 (string-width (virtline--line (make-string 100 ?中) 40))))))

(provide 'virtline-tests)
;;; virtline-tests.el ends here
