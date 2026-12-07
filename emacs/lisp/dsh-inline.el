;;; dsh-inline.el --- Inline assistant backed by DSH's ACP agent -*- lexical-binding: t; -*-

;;; Commentary:
;;
;; The Emacs counterpart of the Neovim inline assistant: ask in the
;; minibuffer, stream the answer into a `virtline' card under the selection (or
;; under the current line), and apply the edits the agent made to a temporary
;; copy of the buffer when it changed the editable lines.
;;
;; Context rules mirror the Neovim implementation:
;;   - visual selection: context = editable = selection, card under its last line;
;;   - no selection:     context = current line +/- `dsh-inline-context-lines',
;;                       editable = current line, card under it.
;;
;; The whole buffer is copied to a temp file whose line numbers match the
;; buffer; the prompt tells the agent to read it for context and to edit only
;; the editable lines.  After the turn, changes outside that range are dropped.
;;
;; Requires `dsh' on PATH (`dsh --profile acp'), or a custom
;; `dsh-inline-command'.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'subr-x)
(require 'project)
(require 'dsh-acp)
(require 'virtline)

(defgroup dsh-inline nil
  "Inline assistant backed by DSH."
  :group 'tools
  :prefix "dsh-inline-")

(defcustom dsh-inline-command
  (if (eq system-type 'windows-nt)
      '("cmd.exe" "/c" "dsh" "--profile" "acp")
    '("dsh" "--profile" "acp"))
  "Command used to start the ACP agent."
  :type '(repeat string))

(defcustom dsh-inline-permission-mode "workspace-write"
  "Value of DSH_PERMISSION_MODE for the agent process."
  :type 'string)

(defcustom dsh-inline-context-lines 8
  "Lines before and after point sent as context when there is no selection."
  :type 'integer)

(defcustom dsh-inline-max-rows 12
  "Maximum card rows; see `virtline-max-rows'."
  :type 'integer)

(defvar dsh-inline-history nil
  "Prompt history for `dsh-inline'.")

(when (boundp 'savehist-additional-variables)
  (add-to-list 'savehist-additional-variables 'dsh-inline-history))

(defconst dsh-inline--presets
  '(("explain" . "Explain the selected code. Do not edit anything.")
    ("refactor" . "Refactor the selected code.")
    ("tests" . "Write tests for the selected code.")
    ("fix" . "Fix the bug in the selected code.")))

;;; Connection ---------------------------------------------------------

(defvar dsh-inline--conn nil)
(defvar dsh-inline--ready nil)
(defvar dsh-inline--waiters nil)
(defvar dsh-inline--requests (make-hash-table :test 'equal))

(defun dsh-inline--on-close (&rest _)
  (setq dsh-inline--conn nil
        dsh-inline--ready nil))

(defun dsh-inline--connect ()
  (setq dsh-inline--conn
        (dsh-acp-connect
         :command dsh-inline-command
         :environment (list (format "DSH_PERMISSION_MODE=%s"
                                    dsh-inline-permission-mode))
         :on-notification #'dsh-inline--on-notification
         :on-close #'dsh-inline--on-close))
  (let ((conn dsh-inline--conn))
    (dsh-acp-set-handler conn "fs/read_text_file" #'dsh-inline--fs-read)
    (dsh-acp-set-handler conn "fs/write_text_file" #'dsh-inline--fs-write)
    (dsh-acp-set-handler conn "session/request_permission" #'dsh-inline--permission)
    (dsh-acp-request
     conn "initialize"
     `((protocolVersion . 1)
       (clientCapabilities . ((fs . ((readTextFile . t) (writeTextFile . t)))))
       (clientInfo . ((name . "dsh-inline.el") (version . "0.1"))))
     (lambda (_result)
       (setq dsh-inline--ready t)
       (let ((waiters dsh-inline--waiters))
         (setq dsh-inline--waiters nil)
         (dolist (waiter waiters) (funcall waiter conn))))
     (lambda (err)
       (message "DSH inline: initialize failed: %s"
                (alist-get 'message err))
       (setq dsh-inline--conn nil dsh-inline--ready nil)
       (let ((waiters dsh-inline--waiters))
         (setq dsh-inline--waiters nil)
         (dolist (waiter waiters) (funcall waiter nil)))))))

(defun dsh-inline--ensure (callback)
  "Call CALLBACK with a ready connection, starting one if needed."
  (cond
   ((and dsh-inline--conn dsh-inline--ready
         (process-live-p (dsh-acp-process dsh-inline--conn)))
    (funcall callback dsh-inline--conn))
   (t
    (unless (and dsh-inline--conn
                 (process-live-p (dsh-acp-process dsh-inline--conn)))
      (dsh-inline--connect))
    (push callback dsh-inline--waiters))))

;;; Requests -----------------------------------------------------------

(cl-defstruct (dsh-inline--request (:constructor dsh-inline--make-request))
  buffer card copy-path original-lines editable context session-id
  text tool timer finished cancelled modified-tick)

(defun dsh-inline--lines (buffer)
  "Lines of BUFFER without the trailing empty element."
  (with-current-buffer buffer
    (let ((lines (split-string (buffer-substring-no-properties
                                (point-min) (point-max))
                               "\n")))
      (if (and lines (string-empty-p (car (last lines))))
          (butlast lines)
        lines))))

(defun dsh-inline--range (buffer)
  "Return context/edit line ranges for BUFFER, mirroring the Neovim config."
  (with-current-buffer buffer
    (let* ((total (line-number-at-pos (point-max)))
           (line (line-number-at-pos))
           (selection (and (use-region-p)
                           (list (line-number-at-pos (region-beginning))
                                 (line-number-at-pos (region-end)))))
           (first (if selection (car selection) (max 1 (- line dsh-inline-context-lines))))
           (last (if selection (cadr selection) (min total (+ line dsh-inline-context-lines))))
           (edit-first (if selection (car selection) line))
           (edit-last (if selection (cadr selection) line)))
      (list :context-first first
            :context-last last
            :edit-first edit-first
            :edit-last edit-last
            :anchor (if selection edit-last line)))))

(defun dsh-inline--cwd (buffer)
  (with-current-buffer buffer
    (or (ignore-errors
          (when-let* ((project (project-current nil)))
            (expand-file-name (project-root project))))
        (expand-file-name default-directory))))

(defun dsh-inline--write-copy (buffer)
  (let* ((name (or (and (buffer-file-name buffer)
                        (file-name-nondirectory (buffer-file-name buffer)))
                   "untitled"))
         (path (make-temp-file (format "dsh-inline-%s-" name))))
    (with-current-buffer buffer
      (write-region (point-min) (point-max) path nil 'silent))
    path))

(defun dsh-inline--filetype (buffer)
  (with-current-buffer buffer
    (or (and (buffer-file-name)
             (file-name-extension (buffer-file-name)))
        (string-remove-suffix "-mode" (symbol-name major-mode)))))

(defun dsh-inline--prompt (request user)
  (let* ((copy (dsh-inline--request-copy-path request))
         (context (dsh-inline--request-context request))
         (editable (dsh-inline--request-editable request))
         (cf (plist-get context :context-first))
         (cl (plist-get context :context-last))
         (ef (plist-get editable :edit-first))
         (el (plist-get editable :edit-last)))
    (string-join
     (list
      (format "You are a knowledgeable developer working in the Emacs text editor. You edit %s code on behalf of a user, directly in their active Emacs buffer.

- Follow the user's prompt, enclosed in <prompt></prompt> tags
- Make changes by editing `%s`, which holds the buffer. Never edit any other file, nor run commands
- Only edit the code you have been told you can edit
- Preserve the exact indentation (tabs/spaces) of the surrounding code
- A request phrased as a question (\"Can we...\", \"Could you...\") is still a change to make
- Only reply, in English and without editing, when the user wants an explanation rather than a change"
              (dsh-inline--filetype (dsh-inline--request-buffer request))
              copy)
      (format "The buffer is copied to `%s`; line numbers match the Emacs buffer. Read lines %d-%d for context. Edit only lines %d-%d, and do not edit anything else."
              copy cf cl ef el)
      (format "<prompt>\n%s\n</prompt>" user)
      "Answer in the same natural language as the user's request. Keep code identifiers, paths, and command names as they are.")
     "\n\n")))

;;; Rendering ----------------------------------------------------------

(defun dsh-inline--leaf-binary ()
  (or (executable-find "leaf")
      (cl-find-if #'file-exists-p
                  (list (expand-file-name "~/.cargo/bin/leaf")
                        (expand-file-name "~/.local/bin/leaf")))))

(defun dsh-inline--ansi (markdown width)
  "Render MARKDOWN to ANSI text at WIDTH, falling back to plain text."
  (let ((rendered
         (when-let* ((leaf (dsh-inline--leaf-binary)))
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

(defun dsh-inline--render (request)
  "Redraw REQUEST's card from the streaming text."
  (setf (dsh-inline--request-timer request) nil)
  (let ((card (dsh-inline--request-card request))
        (buffer (dsh-inline--request-buffer request))
        (text (dsh-inline--request-text request))
        (tool (dsh-inline--request-tool request)))
    (when (and (buffer-live-p buffer)
               (virtline--live-p card))
      (with-current-buffer buffer
        (setf (virtline-title card)
              (format "DSH · %s" (or tool "streaming")))
        (virtline-update card
                         (split-string (if (string-empty-p (or text ""))
                                           "…"
                                         text)
                                       "\n"))
        (virtline-goto-page card 'last)))))

(defun dsh-inline--schedule-render (request)
  (unless (dsh-inline--request-timer request)
    (setf (dsh-inline--request-timer request)
          (run-with-timer 0.08 nil
                          (lambda () (dsh-inline--render request))))))

;;; Diff / apply -------------------------------------------------------

(defun dsh-inline--lcs-matches (a b)
  "Return matching (I . J) index pairs between vectors A and B."
  (let* ((n (length a))
         (m (length b))
         (dp (make-vector (1+ n) nil)))
    (dotimes (i (1+ n))
      (aset dp i (make-vector (1+ m) 0)))
    (dotimes (i n)
      (dotimes (j m)
        (aset (aref dp (1+ i)) (1+ j)
              (if (equal (aref a i) (aref b j))
                  (1+ (aref (aref dp i) j))
                (max (aref (aref dp (1+ i)) j)
                     (aref (aref dp i) (1+ j)))))))
    (let ((matches nil) (i n) (j m))
      (while (and (> i 0) (> j 0))
        (cond
         ((equal (aref a (1- i)) (aref b (1- j)))
          (push (cons (1- i) (1- j)) matches)
          (setq i (1- i) j (1- j)))
         ((>= (aref (aref dp (1- i)) j) (aref (aref dp i) (1- j)))
          (setq i (1- i)))
         (t (setq j (1- j)))))
      matches)))

(defun dsh-inline--hunks (from to)
  "Return hunks (POS FROM-COUNT TO-COUNT) between line vectors FROM and TO.
POSitions are 0-based."
  (let* ((n (length from))
         (m (length to))
         (prefix 0))
    (while (and (< prefix n) (< prefix m)
                (equal (aref from prefix) (aref to prefix)))
      (setq prefix (1+ prefix)))
    (let ((suffix 0))
      (while (and (< suffix (- n prefix)) (< suffix (- m prefix))
                  (equal (aref from (- n 1 suffix))
                         (aref to (- m 1 suffix))))
        (setq suffix (1+ suffix)))
      (let* ((a (cl-subseq from prefix (- n suffix)))
             (b (cl-subseq to prefix (- m suffix)))
             (matches (if (and (<= (* (length a) (length b)) 250000))
                          (dsh-inline--lcs-matches a b)
                        nil))
             (hunks nil)
             (ai 0) (bi 0))
        (dolist (match matches)
          (let ((i (car match)) (j (cdr match)))
            (when (or (> i ai) (> j bi))
              (push (list (+ prefix ai) (- i ai) (- j bi)) hunks))
            (setq ai (1+ i) bi (1+ j))))
        (when (or (< ai (length a)) (< bi (length b)))
          (push (list (+ prefix ai) (- (length a) ai) (- (length b) bi)) hunks))
        (nreverse hunks)))))

(defun dsh-inline--keep-editable (original edited edit-first edit-last)
  "Merge EDITED into ORIGINAL, dropping changes outside EDIT-FIRST..EDIT-LAST."
  (let ((hunks (dsh-inline--hunks (vconcat original) (vconcat edited)))
        (out nil)
        (pos 0))
    (dolist (hunk hunks)
      (let* ((p (nth 0 hunk))
             (a (nth 1 hunk))
             (b (nth 2 hunk))
             (allowed (if (zerop a)
                          (and (>= p (1- edit-first)) (<= p edit-last))
                        (and (>= (1+ p) edit-first)
                             (<= (+ p a) edit-last)))))
        (setq out (nconc out (cl-subseq original pos p)))
        (setq out (nconc out (if allowed
                                 (cl-subseq edited p (+ p b))
                               (cl-subseq original p (+ p a)))))
        (setq pos (+ p a))))
    (nconc out (cl-subseq original pos))))

(defun dsh-inline--read-copy (request)
  (let ((path (dsh-inline--request-copy-path request)))
    (when (file-exists-p path)
      (with-temp-buffer
        (insert-file-contents path)
        (let ((lines (split-string (buffer-string) "\n")))
          (if (and lines (string-empty-p (car (last lines))))
              (butlast lines)
            lines))))))

(defun dsh-inline--apply (request edited)
  "Apply EDITED lines to REQUEST's buffer.  Return non-nil when it changed."
  (let* ((buffer (dsh-inline--request-buffer request))
         (original (dsh-inline--request-original-lines request))
         (edit-first (plist-get (dsh-inline--request-editable request) :edit-first))
         (edit-last (plist-get (dsh-inline--request-editable request) :edit-last))
         (merged (dsh-inline--keep-editable original edited edit-first edit-last)))
    (cond
     ((equal merged original) nil)
     ((not (buffer-live-p buffer)) nil)
     ((/= (buffer-chars-modified-tick buffer)
          (dsh-inline--request-modified-tick request))
      (message "DSH inline: buffer changed while the agent was working; edits not applied")
      nil)
     (t
      (with-current-buffer buffer
        (let* ((orig-count (length original))
               (tail (- orig-count edit-last))
               (new (cl-subseq merged (1- edit-first)
                               (- (length merged) tail))))
          (save-excursion
            (goto-char (point-min))
            (forward-line (1- edit-first))
            (let* ((beg (point))
                   (at-eob (progn (forward-line (1+ (- edit-last edit-first)))
                                  (>= (point) (point-max))))
                   (end (point))
                   (trailing (if at-eob
                                 (eq (char-before (point-max)) ?\n)
                               t))
                   (text (concat (mapconcat #'identity new "\n")
                                 (if (and trailing new) "\n" ""))))
              (undo-boundary)
              (atomic-change-group
                (delete-region beg end)
                (goto-char beg)
                (insert text))))
          t))))))

;;; Agent requests -----------------------------------------------------

(defun dsh-inline--fs-read (params)
  (let* ((path (alist-get 'path params))
         (content (with-temp-buffer
                    (insert-file-contents path)
                    (buffer-string))))
    `((content . ,content))))

(defun dsh-inline--fs-write (params)
  (let* ((path (alist-get 'path params))
         (content (alist-get 'content params))
         (session (alist-get 'sessionId params))
         (request (gethash session dsh-inline--requests)))
    (if (and request
             (equal (dsh-inline--normalize-path path)
                    (dsh-inline--normalize-path
                     (dsh-inline--request-copy-path request))))
        (progn
          (with-temp-buffer
            (insert content)
            (write-region (point-min) (point-max) path nil 'silent))
          nil)
      (error "refusing to write %s" path))))

(defun dsh-inline--normalize-path (path)
  (if (fboundp 'file-truename)
      (condition-case nil (file-truename path) (error path))
    path))

(defun dsh-inline--permission (params)
  (let* ((session (alist-get 'sessionId params))
         (options (alist-get 'options params))
         (allow (cl-find-if (lambda (option)
                              (equal (alist-get 'kind option) "allow_once"))
                            options)))
    (if (and (gethash session dsh-inline--requests) allow)
        `((outcome . ((outcome . "selected")
                      (optionId . ,(alist-get 'optionId allow)))))
      `((outcome . ((outcome . "cancelled")))))))

(defun dsh-inline--on-notification (method params)
  (when (equal method "session/update")
    (let* ((session (alist-get 'sessionId params))
           (request (gethash session dsh-inline--requests))
           (update (alist-get 'update params))
           (kind (alist-get 'sessionUpdate update)))
      (when request
        (cond
         ((equal kind "agent_message_chunk")
          (let ((text (alist-get 'text (alist-get 'content update))))
            (when text
              (setf (dsh-inline--request-text request)
                    (concat (dsh-inline--request-text request) text))
              (dsh-inline--schedule-render request))))
         ((equal kind "tool_call")
          (setf (dsh-inline--request-tool request) (alist-get 'title update))
          (dsh-inline--schedule-render request))
         ((equal kind "tool_call_update")
          (setf (dsh-inline--request-tool request) nil)
          (dsh-inline--schedule-render request)))))))

;;; Lifecycle ----------------------------------------------------------

(defun dsh-inline--stop-timer (request)
  (when (timerp (dsh-inline--request-timer request))
    (cancel-timer (dsh-inline--request-timer request)))
  (setf (dsh-inline--request-timer request) nil))

(defun dsh-inline--cancel (request)
  "Cancel REQUEST: tell the agent and drop the temp copy."
  (unless (dsh-inline--request-finished request)
    (setf (dsh-inline--request-cancelled request) t)
    (let ((session (dsh-inline--request-session-id request)))
      (when (and session dsh-inline--conn dsh-inline--ready)
        (ignore-errors
          (dsh-acp-notify dsh-inline--conn "session/cancel"
                          `((sessionId . ,session)))))))
  (dsh-inline--stop-timer request)
  (when (and (dsh-inline--request-session-id request)
             (dsh-inline--request-copy-path request))
    (remhash (dsh-inline--request-session-id request) dsh-inline--requests))
  (ignore-errors
    (when (dsh-inline--request-copy-path request)
      (delete-file (dsh-inline--request-copy-path request)))))

(defun dsh-inline--finish (request stop-reason)
  (unless (dsh-inline--request-finished request)
    (setf (dsh-inline--request-finished request) t)
    (dsh-inline--stop-timer request)
    (let* ((buffer (dsh-inline--request-buffer request))
           (card (dsh-inline--request-card request))
           (edited (unless (or (equal stop-reason "cancelled")
                               (dsh-inline--request-cancelled request))
                     (dsh-inline--read-copy request)))
           (changed (and edited (dsh-inline--apply request edited)))
           (reply (string-trim (or (dsh-inline--request-text request) ""))))
      (cond
       ((equal stop-reason "cancelled")
        (when (and (buffer-live-p buffer) (virtline--live-p card))
          (with-current-buffer buffer
            (setf (virtline-title card) "DSH · 已取消")
            (virtline-update card (list "请求已取消"))
            (virtline-goto-page card 0))))
       (changed
        (when (and (buffer-live-p buffer) (virtline--live-p card))
          (with-current-buffer buffer (virtline-delete card)))
        (message "DSH inline: 已应用改动"))
       (t
        (when (and (buffer-live-p buffer) (virtline--live-p card))
          (with-current-buffer buffer
            (setf (virtline-title card) "DSH")
            (virtline-update
             card
             (split-string
              (dsh-inline--ansi (if (string-empty-p reply) "（空回复）" reply)
                                (virtline--width card))
              "\n"))
            (virtline-goto-page card 0))))))
    (when (dsh-inline--request-session-id request)
      (remhash (dsh-inline--request-session-id request) dsh-inline--requests))
    (ignore-errors
      (when (dsh-inline--request-copy-path request)
        (delete-file (dsh-inline--request-copy-path request))))))

;;; Entry --------------------------------------------------------------

(defun dsh-inline--card-title ()
  "DSH · 连接中")

(defun dsh-inline--start (buffer prompt)
  "Send PROMPT for BUFFER; create the card and connect as needed."
  (let* ((range (dsh-inline--range buffer))
         (anchor (plist-get range :anchor))
         (request (dsh-inline--make-request
                   :buffer buffer
                   :original-lines (dsh-inline--lines buffer)
                   :editable (list :edit-first (plist-get range :edit-first)
                                   :edit-last (plist-get range :edit-last))
                   :context (list :context-first (plist-get range :context-first)
                                  :context-last (plist-get range :context-last))
                   :copy-path (dsh-inline--write-copy buffer)
                   :modified-tick (with-current-buffer buffer
                                    (buffer-chars-modified-tick))
                   :text "")))
    (with-current-buffer buffer
      (save-excursion
        (goto-char (point-min))
        (forward-line (1- anchor))
        (setf (dsh-inline--request-card request)
              (virtline-create
               (point) (list "连接中…")
               :title (dsh-inline--card-title)
               :rows dsh-inline-max-rows
               :on-delete (lambda (_block) (dsh-inline--cancel request))))))
    (dsh-inline--ensure
     (lambda (conn) (dsh-inline--begin conn request prompt)))
    request))

(defun dsh-inline--begin (conn request prompt)
  "Open a session for REQUEST, or report a connection failure."
  (if (not conn)
      (progn
        (when (virtline--live-p (dsh-inline--request-card request))
          (with-current-buffer (dsh-inline--request-buffer request)
            (virtline-update (dsh-inline--request-card request)
                             (list "无法连接 DSH（检查 `dsh-inline-command`）"))))
        (dsh-inline--cancel request))
    (dsh-acp-request
     conn "session/new"
     `((cwd . ,(dsh-inline--cwd (dsh-inline--request-buffer request)))
       (mcpServers . []))
     (lambda (result)
       (dsh-inline--session-ready conn request (alist-get 'sessionId result) prompt))
     (lambda (err) (dsh-inline--fail request err)))))

(defun dsh-inline--session-ready (conn request session prompt)
  "Send PROMPT once SESSION exists."
  (setf (dsh-inline--request-session-id request) session)
  (puthash session request dsh-inline--requests)
  (if (dsh-inline--request-cancelled request)
      (progn
        (dsh-acp-notify conn "session/cancel" `((sessionId . ,session)))
        (dsh-inline--cancel request))
    (progn
      (with-current-buffer (dsh-inline--request-buffer request)
        (when (virtline--live-p (dsh-inline--request-card request))
          (setf (virtline-title (dsh-inline--request-card request))
                "DSH · 思考中")))
      (dsh-acp-request
       conn "session/prompt"
       `((sessionId . ,session)
         (prompt . ,(vector (list (cons 'type "text")
                                  (cons 'text
                                        (dsh-inline--prompt request prompt))))))
       (lambda (result)
         (dsh-inline--finish request (alist-get 'stopReason result)))
       (lambda (err) (dsh-inline--fail request err))))))

(defun dsh-inline--fail (request err)
  (setf (dsh-inline--request-finished request) t)
  (dsh-inline--stop-timer request)
  (let ((card (dsh-inline--request-card request))
        (buffer (dsh-inline--request-buffer request)))
    (when (and (buffer-live-p buffer) (virtline--live-p card))
      (with-current-buffer buffer
        (setf (virtline-title card) "DSH · 出错")
        (virtline-update card
                         (list (format "错误：%s" (alist-get 'message err))))
        (virtline-goto-page card 0))))
  (when (dsh-inline--request-session-id request)
    (remhash (dsh-inline--request-session-id request) dsh-inline--requests))
  (ignore-errors
    (when (dsh-inline--request-copy-path request)
      (delete-file (dsh-inline--request-copy-path request)))))

;;;###autoload
(defun dsh-inline (preset)
  "Ask DSH to edit or explain code at point, streaming into a card.
With a prefix argument, pick PRESET (explain/refactor/tests/fix) first.
`C-g' at the prompt aborts before anything is created or sent."
  (interactive
   (list (when current-prefix-arg
           (completing-read "DSH preset: "
                            (mapcar #'car dsh-inline--presets) nil t))))
  (let* ((instruction (alist-get preset dsh-inline--presets nil nil #'equal))
         (prompt (read-string (format "DSH%s: "
                                      (if preset (format " [%s]" preset) ""))
                              nil 'dsh-inline-history)))
    (when (string-empty-p (string-trim prompt))
      (user-error "空 prompt，已取消"))
    (dsh-inline--start (current-buffer)
                       (if instruction
                           (format "%s\n\n%s" instruction prompt)
                         prompt))
    (message "DSH: 已发送（C-c v n/p 翻页，d 取消）")))

(provide 'dsh-inline)
;;; dsh-inline.el ends here
