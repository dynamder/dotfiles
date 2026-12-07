;;; dsh-acp.el --- Minimal ACP (JSON-RPC over stdio) client -*- lexical-binding: t; -*-

;;; Commentary:
;;
;; Agent Client Protocol runs JSON-RPC 2.0 over a child process' stdio, one
;; JSON object per line.  This file implements just enough of the transport:
;; requests with callbacks, notifications, and server-to-client requests
;; (fs/read_text_file, fs/write_text_file, session/request_permission, ...).
;;
;; No LSP Content-Length framing: ACP writes `\n'-terminated lines.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'subr-x)

(defvar dsh-acp-debug nil
  "When non-nil, log every ACP message to *Messages*.")

(cl-defstruct (dsh-acp (:constructor dsh-acp--make))
  process
  (buffer "")
  (next-id 0)
  (pending (make-hash-table :test 'eql))
  (handlers (make-hash-table :test 'equal))
  on-notification
  on-close)

(defun dsh-acp--log (fmt &rest args)
  (when dsh-acp-debug
    (message "[acp] %s" (apply #'format fmt args))))

(defun dsh-acp--send (conn object)
  "Serialize OBJECT and write one line to CONN."
  (let ((process (dsh-acp-process conn)))
    (unless (process-live-p process)
      (error "ACP connection is not live"))
    (process-send-string process (concat (json-serialize object) "\n"))))

(defun dsh-acp--new-id (conn)
  (setf (dsh-acp-next-id conn) (1+ (dsh-acp-next-id conn)))
  (dsh-acp-next-id conn))

(defun dsh-acp-request (conn method params &optional success error)
  "Send METHOD/PARAMS on CONN; call SUCCESS with result, ERROR with the error."
  (let ((id (dsh-acp--new-id conn)))
    (puthash id (cons success error) (dsh-acp-pending conn))
    (dsh-acp--send conn `((jsonrpc . "2.0")
                          (id . ,id)
                          (method . ,method)
                          (params . ,params)))
    id))

(defun dsh-acp-notify (conn method params)
  "Send a notification (no response expected)."
  (dsh-acp--send conn `((jsonrpc . "2.0")
                        (method . ,method)
                        (params . ,params))))

(defun dsh-acp--respond (conn id result)
  (dsh-acp--send conn `((jsonrpc . "2.0")
                        (id . ,id)
                        (result . ,result))))

(defun dsh-acp--respond-error (conn id code message)
  (dsh-acp--send conn `((jsonrpc . "2.0")
                        (id . ,id)
                        (error . ((code . ,code) (message . ,message))))))

(defun dsh-acp--dispatch (conn message)
  "Handle one decoded MESSAGE."
  (let ((id (alist-get 'id message))
        (method (alist-get 'method message)))
    (cond
     ;; response to one of our requests
     ((and id (or (assq 'result message) (assq 'error message)))
      (let ((entry (gethash id (dsh-acp-pending conn))))
        (remhash id (dsh-acp-pending conn))
        (when entry
          (let ((result (alist-get 'result message))
                (err (alist-get 'error message)))
            (if err
                (when (cdr entry)
                  (funcall (cdr entry) err))
              (when (car entry)
                (funcall (car entry) result)))))))
     ;; request from the agent
     ((and id method)
      (let ((handler (gethash method (dsh-acp-handlers conn))))
        (if (not handler)
            (progn
              (dsh-acp--log "no handler for %s" method)
              (dsh-acp--respond-error conn id -32601
                                      (format "method not supported: %s" method)))
          (condition-case err
              (let ((result (funcall handler (alist-get 'params message))))
                (dsh-acp--respond conn id result))
            (error
             (dsh-acp--log "handler for %s failed: %S" method err)
             (dsh-acp--respond-error conn id -32603 (error-message-string err)))))))
     ;; notification
     (method
      (when (dsh-acp-on-notification conn)
        (funcall (dsh-acp-on-notification conn) method (alist-get 'params message))))
     (t (dsh-acp--log "ignoring message %S" message)))))

(defun dsh-acp--filter (conn chunk)
  "Process output CHUNK for CONN, splitting on newlines."
  (setf (dsh-acp-buffer conn) (concat (dsh-acp-buffer conn) chunk))
  (let ((text (dsh-acp-buffer conn))
        (start 0)
        line)
    (while (string-match "\n" text start)
      (setq line (substring text start (match-beginning 0)))
      (setq start (match-end 0))
      (unless (string-empty-p (string-trim line))
        (condition-case err
            (let ((message (json-parse-string line
                                              :object-type 'alist
                                              :array-type 'list
                                              :null-object nil
                                              :false-object :false)))
              (dsh-acp--dispatch conn message))
          (error (dsh-acp--log "bad JSON: %S" err)))))
    (setf (dsh-acp-buffer conn) (substring text start))))

(defun dsh-acp--sentinel (conn _process event)
  (unless (string= event "finished\n")
    (dsh-acp--log "process event: %s" (string-trim event)))
  (dsh-acp--fail-all conn (format "ACP process ended (%s)" (string-trim event)))
  (when (dsh-acp-on-close conn)
    (funcall (dsh-acp-on-close conn) event)))

(defun dsh-acp--fail-all (conn reason)
  (maphash (lambda (_id callbacks)
             (when (cdr callbacks)
               (funcall (cdr callbacks) `((code . -32000)
                                          (message . ,reason)))))
           (dsh-acp-pending conn))
  (clrhash (dsh-acp-pending conn)))

(defun dsh-acp-set-handler (conn method handler)
  (puthash method handler (dsh-acp-handlers conn)))

(cl-defun dsh-acp-connect (&key command environment on-notification on-close)
  "Start an ACP process and return a connection object.
COMMAND is a list; ENVIRONMENT is a list of \"NAME=VALUE\" strings."
  (let* ((conn (dsh-acp--make :on-notification on-notification
                              :on-close on-close))
         (process-environment (append environment process-environment))
         (process (make-process
                   :name "dsh-acp"
                   :command command
                   :connection-type 'pipe
                   :coding 'utf-8-unix
                   :noquery t
                   :buffer (generate-new-buffer " *dsh-acp*")
                   :filter (lambda (_process chunk) (dsh-acp--filter conn chunk))
                   :sentinel (lambda (process event)
                               (dsh-acp--sentinel conn process event)))))
    (setf (dsh-acp-process conn) process)
    conn))

(defun dsh-acp-close (conn)
  (let ((process (dsh-acp-process conn)))
    (when (process-live-p process)
      (delete-process process))))

(provide 'dsh-acp)
;;; dsh-acp.el ends here
