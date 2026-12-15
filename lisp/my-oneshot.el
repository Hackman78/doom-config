;;; my-oneshot.el --- 99-style one-shot Claude calls -*- lexical-binding: t; -*-

;; Port of ThePrimeagen/99 as used in the Neovim config, on `claude -p'.
;;
;; Every request is a fresh `claude -p' process with no history, so unrelated
;; questions never share (or bloat) a context.  Unlike 99 it never passes
;; --dangerously-skip-permissions: a rewrite runs with no tools at all, and a
;; search may only read.  Rewrites are shown as a diff you accept, not applied
;; blindly.  Billing is your Claude subscription, the same as 99.

(require 'subr-x)
(require 'seq)

(defgroup my-oneshot nil
  "One-shot Claude calls."
  :group 'tools)

(defcustom my-oneshot-program "claude"
  "The Claude Code CLI."
  :type 'string)

(defcustom my-oneshot-model "sonnet"
  "Model passed to --model.  Change it with `my-oneshot-select-model'."
  :type 'string)

(defcustom my-oneshot-models '("sonnet" "opus" "haiku")
  "Models offered by `my-oneshot-select-model'."
  :type '(repeat string))

(defcustom my-oneshot-search-tools "Read,Grep,Glob"
  "Tools a search may use.  Read-only on purpose."
  :type 'string)

(defvar my-oneshot--procs nil "Running one-shot processes.")

;;; running claude

(defun my-oneshot--max-prompt ()
  "Longest prompt that fits on the command line.
Windows caps a whole command line at 32767 characters; Linux caps one
argument at 128 KiB."
  (if (eq system-type 'windows-nt) 30000 120000))

(defun my-oneshot--args (prompt tools)
  "Arguments for a headless run of PROMPT allowed only TOOLS (\"\" means none).
PROMPT has to be the -p argument itself: claude treats a request arriving on
stdin as untrusted input and refuses to follow it."
  (when (> (length prompt) (my-oneshot--max-prompt))
    (user-error "Selection too large for a one-shot; use the Claude session"))
  (list "-p" prompt
        "--model" my-oneshot-model
        "--output-format" "text"
        "--no-session-persistence"
        "--tools" tools
        "--disallowedTools" "mcp__*"))

(defun my-oneshot--run (name prompt tools callback)
  "Run claude on PROMPT with TOOLS; call CALLBACK with stdout."
  (let* ((args (my-oneshot--args prompt tools))
         (buf (generate-new-buffer (format " *%s*" name)))
         (proc (make-process
                :name name
                :buffer buf
                :command (cons my-oneshot-program args)
                :connection-type 'pipe
                :noquery t
                :sentinel
                (lambda (p _event)
                  (when (memq (process-status p) '(exit signal))
                    (setq my-oneshot--procs (delq p my-oneshot--procs))
                    (let ((out (with-current-buffer (process-buffer p)
                                 (string-trim (buffer-string)))))
                      (kill-buffer (process-buffer p))
                      (if (and (eq (process-status p) 'exit)
                               (eq (process-exit-status p) 0))
                          (funcall callback out)
                        (message "%s failed (%s): %s" name
                                 (process-exit-status p)
                                 (truncate-string-to-width out 300)))))))))
    (push proc my-oneshot--procs)
    ;; Close stdin at once, or claude waits 3s for piped input.
    (process-send-eof proc)
    (message "%s: asking %s…" name my-oneshot-model)
    proc))

(defun my-oneshot--strip-fences (text)
  "Drop a surrounding ``` fence if the model added one."
  (if (string-match "\\````[^\n]*\n\\(\\(?:.\\|\n\\)*?\\)\n?```\\'" text)
      (match-string 1 text)
    text))

;;; rewrite region

;;;###autoload
(defun my-oneshot-rewrite (beg end instruction)
  "Rewrite the region BEG..END following INSTRUCTION, then review it as a diff."
  (interactive
   (if (use-region-p)
       (list (region-beginning) (region-end) (read-string "Rewrite how: "))
     (user-error "Select the code to rewrite first")))
  (let* ((buf (current-buffer))
         (file (or (buffer-file-name) (buffer-name)))
         (lang (string-remove-suffix "-mode" (symbol-name major-mode)))
         (start (copy-marker beg))
         (stop (copy-marker end t))
         (original (buffer-substring-no-properties beg end))
         (build
          (lambda (lines)
            (let ((before (buffer-substring-no-properties
                           (save-excursion (goto-char beg) (forward-line (- lines)) (point))
                           beg))
                  (after (buffer-substring-no-properties
                          end
                          (save-excursion (goto-char end) (forward-line lines) (point)))))
              (concat
               "Rewrite the code in <selection> following the instruction.\n"
               "Reply with ONLY the replacement code: no explanation, no "
               "markdown fences. Keep the original indentation.\n\n"
               "<instruction>" instruction "</instruction>\n"
               "<file>" file "</file>\n<language>" lang "</language>\n"
               "<before>\n" before "</before>\n"
               "<selection>\n" original "</selection>\n"
               "<after>\n" after "</after>\n"))))
         ;; Send 50 lines of context each side, less if that won't fit on
         ;; the command line.
         (prompt (seq-some (lambda (n)
                             (let ((p (funcall build n)))
                               (and (<= (length p) (my-oneshot--max-prompt)) p)))
                           '(50 20 5 0))))
    (unless prompt
      (user-error "Selection too large for a one-shot; use the Claude session"))
    (my-oneshot--run
     "claude-rewrite" prompt ""
     (lambda (out)
       (my-oneshot--review buf start stop original (my-oneshot--strip-fences out))))))

(defun my-oneshot--review (buf start stop original new)
  "Show ORIGINAL vs NEW for BUF's START..STOP and offer to apply it."
  (let ((a (generate-new-buffer "*claude-rewrite: original*"))
        (b (generate-new-buffer "*claude-rewrite: proposed*")))
    (with-current-buffer a (insert original))
    (with-current-buffer b (insert new))
    (let ((diff (diff-no-select a b nil t)))
      (pop-to-buffer diff)
      (unwind-protect
          (cond
           ((not (buffer-live-p buf)) (message "Buffer is gone; rewrite dropped"))
           ((y-or-n-p "Apply this rewrite? ")
            (with-current-buffer buf
              (save-excursion
                (goto-char start)
                (delete-region start stop)
                (insert new)))
            (message "Rewrite applied (undo with u)"))
           (t (message "Rewrite discarded")))
        (quit-window t (get-buffer-window diff))
        (kill-buffer a)
        (kill-buffer b)))))

;;; semantic search

;;;###autoload
(defun my-oneshot-search (question)
  "Ask Claude where QUESTION is answered in this project; list hits in grep-mode."
  (interactive (list (read-string "Search for: ")))
  (let* ((root (or (and (fboundp 'projectile-project-root) (projectile-project-root))
                   default-directory))
         (default-directory root)
         (prompt (concat
                  "Find the places in this codebase that answer: " question "\n"
                  "Reply with ONLY lines of the form path:line: short reason\n"
                  "Paths relative to the current directory. At most 30 lines. "
                  "No other text.")))
    (my-oneshot--run
     "claude-search" prompt my-oneshot-search-tools
     (lambda (out)
       (let ((buf (get-buffer-create "*claude-search*")))
         (with-current-buffer buf
           (let ((inhibit-read-only t))
             (erase-buffer)
             (setq default-directory root)
             (insert (format "-*- Claude search: %s -*-\n\n" question))
             (dolist (line (split-string out "\n" t))
               (when (string-match-p "\\`[^ :]+:[0-9]+" line)
                 (insert line "\n"))))
           (grep-mode))
         (pop-to-buffer buf))))))

;;; misc

;;;###autoload
(defun my-oneshot-select-model ()
  "Pick the model one-shots use."
  (interactive)
  (setq my-oneshot-model
        (completing-read (format "One-shot model (now %s): " my-oneshot-model)
                         my-oneshot-models nil nil))
  (message "One-shot model: %s" my-oneshot-model))

;;;###autoload
(defun my-oneshot-stop-all ()
  "Kill every running one-shot."
  (interactive)
  (let ((n (length my-oneshot--procs)))
    (mapc #'delete-process my-oneshot--procs)
    (setq my-oneshot--procs nil)
    (message "Stopped %d one-shot(s)" n)))

(provide 'my-oneshot)
;;; my-oneshot.el ends here
