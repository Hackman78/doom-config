;;; my-review.el --- annotate code, send the notes to Claude -*- lexical-binding: t; -*-

;; Port of the review.nvim + lua/agent/bridge.lua loop from the Neovim config.
;;
;; Read Claude's changes in magit (or any file), press `SPC j c' on a line or
;; region to attach a note, then `SPC j x' to send every note to this
;; project's Claude session as one prompt.  Notes are per project and are
;; cleared once sent.

(require 'subr-x)
(require 'seq)

(defgroup my-review nil
  "Review notes sent to Claude."
  :group 'tools)

(defface my-review-note-face
  '((t :inherit font-lock-warning-face :slant italic))
  "Face for review notes shown at the end of annotated lines.")

(defvar my-review--notes (make-hash-table :test #'equal)
  "Project root -> list of notes, newest first.
A note is a plist (:file :line :end :code :text).")

(defun my-review--root ()
  (file-name-as-directory
   (expand-file-name
    (or (and (fboundp 'projectile-project-root) (projectile-project-root))
        (when-let ((pr (project-current))) (project-root pr))
        default-directory))))

(defun my-review--notes (&optional root)
  (gethash (or root (my-review--root)) my-review--notes))

;;; where is point?

(defun my-review--location-in-magit ()
  "Return (FILE LINE CODE) for point in a magit diff, or nil."
  (when (and (derived-mode-p 'magit-diff-mode 'magit-status-mode 'magit-revision-mode)
             (fboundp 'magit-file-at-point))
    (when-let ((file (magit-file-at-point t t)))
      (let* ((section (magit-current-section))
             (line (and (fboundp 'magit-diff-hunk-line)
                        (eq (oref section type) 'hunk)
                        (ignore-errors (magit-diff-hunk-line section nil))))
             (code (string-trim-right
                    (string-remove-prefix
                     "+" (buffer-substring-no-properties
                          (line-beginning-position) (line-end-position))))))
        (list file line code)))))

(defun my-review--location ()
  "Return (FILE LINE END CODE) for point or the active region."
  (or (when-let ((m (my-review--location-in-magit)))
        (list (nth 0 m) (nth 1 m) nil (nth 2 m)))
      (let* ((file (or (buffer-file-name) (user-error "Not in a file or a magit diff")))
             (rel (file-relative-name file (my-review--root))))
        (if (use-region-p)
            (let ((beg (region-beginning)) (end (region-end)))
              (list rel (line-number-at-pos beg)
                    (line-number-at-pos (max beg (1- end)))
                    (buffer-substring-no-properties beg end)))
          (list rel (line-number-at-pos) nil
                (buffer-substring-no-properties
                 (line-beginning-position) (line-end-position)))))))

;;; overlays

(defun my-review--show (text)
  "Show TEXT at the end of the current line in a file buffer."
  (when (buffer-file-name)
    (let ((ov (make-overlay (line-end-position) (line-end-position))))
      (overlay-put ov 'my-review t)
      (overlay-put ov 'after-string
                   (propertize (concat "  ✎ " text) 'face 'my-review-note-face)))))

(defun my-review--clear-overlays (root)
  (dolist (buf (buffer-list))
    (when-let ((file (buffer-file-name buf)))
      (when (string-prefix-p root (expand-file-name file))
        (with-current-buffer buf
          (remove-overlays (point-min) (point-max) 'my-review t))))))

;;; commands

;;;###autoload
(defun my-review-add (text)
  "Attach review note TEXT to the line (or region) at point."
  (interactive (list (read-string "Note: ")))
  (when (string-empty-p (string-trim text)) (user-error "Empty note"))
  (pcase-let* ((root (my-review--root))
               (`(,file ,line ,end ,code) (my-review--location)))
    (puthash root (cons (list :file file :line line :end end
                              :code (string-trim code) :text text)
                        (my-review--notes root))
             my-review--notes)
    (when (use-region-p) (deactivate-mark))
    (save-excursion (my-review--show text))
    (message "Note %d added on %s%s" (length (my-review--notes root)) file
             (if line (format ":%d" line) ""))))

(defun my-review--format (notes)
  (concat
   "Review notes on the current changes. Address each one; ask if a note is unclear.\n\n"
   (mapconcat
    (lambda (n)
      (let ((loc (concat (plist-get n :file)
                         (if (plist-get n :line) (format ":%d" (plist-get n :line)) "")
                         (if (plist-get n :end) (format "-%d" (plist-get n :end)) "")))
            (code (plist-get n :code)))
        (concat "- " loc ": " (plist-get n :text)
                (if (string-empty-p code) ""
                  (concat "\n  > " (replace-regexp-in-string "\n" "\n  > " code))))))
    (reverse notes) "\n")))

;;;###autoload
(defun my-review-send ()
  "Send every note for this project to its Claude session, then clear them."
  (interactive)
  (let* ((root (my-review--root))
         (notes (my-review--notes root)))
    (unless notes (user-error "No review notes in %s" (abbreviate-file-name root)))
    (let ((default-directory root)
          (prompt (my-review--format notes)))
      (my-claude-send prompt)
      (remhash root my-review--notes)
      (my-review--clear-overlays root)
      (message "Sent %d note(s) to Claude" (length notes)))))

;;;###autoload
(defun my-review-list ()
  "List this project's notes; RET jumps to one."
  (interactive)
  (let* ((root (my-review--root))
         (notes (reverse (my-review--notes root)))
         (buf (get-buffer-create "*review notes*")))
    (with-current-buffer buf
      (let ((inhibit-read-only t))
        (erase-buffer)
        (setq default-directory root)
        (insert (format "-*- %d review note(s) for %s; SPC j x sends them -*-\n\n"
                        (length notes) (abbreviate-file-name root)))
        (dolist (n notes)
          (insert (format "%s:%d: %s\n" (plist-get n :file)
                          (or (plist-get n :line) 1) (plist-get n :text)))))
      (grep-mode))
    (pop-to-buffer buf)))

;;;###autoload
(defun my-review-clear ()
  "Drop every note for this project without sending."
  (interactive)
  (let ((root (my-review--root)))
    (when (yes-or-no-p "Drop all review notes for this project? ")
      (remhash root my-review--notes)
      (my-review--clear-overlays root)
      (message "Review notes cleared"))))

(provide 'my-review)
;;; my-review.el ends here
