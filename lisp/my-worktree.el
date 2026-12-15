;;; my-worktree.el --- git worktrees as Doom workspaces -*- lexical-binding: t; -*-

;; Port of lua/agent/worktree.lua from the Neovim config.
;;
;; A worktree is just another project to Doom: opening it with
;; `projectile-switch-project-by-name' gives it its own workspace, with its own
;; buffers and (via claude-code-ide) its own Claude.  So there is no
;; save/cd/restore dance here: this file only creates, lists and deletes
;; worktrees, always under <main-repo>/.claude/worktrees/<branch-slug>, the
;; same place `claude --worktree' and the Claude desktop app put them.

(require 'subr-x)
(require 'seq)

(defgroup my-worktree nil
  "Git worktrees as Doom workspaces."
  :group 'tools)

(defcustom my-worktree-subdir ".claude/worktrees"
  "Directory, relative to the main worktree, that new worktrees go in."
  :type 'string)

;;; git plumbing

(defun my-worktree--git (dir &rest args)
  "Run git ARGS in DIR.  Return (EXIT . OUTPUT), OUTPUT trimmed."
  (let ((default-directory (file-name-as-directory dir)))
    (with-temp-buffer
      (let ((exit (apply #'process-file "git" nil t nil args)))
        (cons exit (string-trim (buffer-string)))))))

(defun my-worktree--git-ok (dir &rest args)
  "Run git ARGS in DIR; return output, or signal a `user-error' on failure."
  (pcase-let ((`(,exit . ,out) (apply #'my-worktree--git dir args)))
    (unless (eq exit 0)
      (user-error "git %s failed: %s" (string-join args " ") out))
    out))

(defun my-worktree--main-root (&optional dir)
  "Return the main worktree of the repo containing DIR (default: here).
For a bare-clone layout (<project>/.bare plus a .git file) return <project>."
  (let* ((dir (or dir default-directory))
         (common (expand-file-name
                  (my-worktree--git-ok dir "rev-parse" "--path-format=absolute"
                                       "--git-common-dir"))))
    (directory-file-name (file-name-directory (directory-file-name common)))))

(defun my-worktree-list (&optional dir)
  "Return the worktrees of the repo at DIR as a list of plists.
Keys: :path :branch :head :detached :bare :locked :main."
  (let ((out (my-worktree--git-ok (or dir default-directory)
                                  "worktree" "list" "--porcelain"))
        (trees '()) (cur nil) (first t))
    (dolist (line (append (split-string out "\n") '("")))
      (cond
       ((string-empty-p line)
        (when cur
          (push (plist-put cur :main first) trees)
          (setq first nil cur nil)))
       ((string-prefix-p "worktree " line)
        (setq cur (list :path (substring line 9))))
       ((string-prefix-p "HEAD " line)
        (setq cur (plist-put cur :head (substring line 5))))
       ((string-prefix-p "branch " line)
        (setq cur (plist-put cur :branch
                             (string-remove-prefix "refs/heads/" (substring line 7)))))
       ((string= line "detached") (setq cur (plist-put cur :detached t)))
       ((string= line "bare") (setq cur (plist-put cur :bare t)))
       ((string-prefix-p "locked" line) (setq cur (plist-put cur :locked t)))))
    (seq-remove (lambda (wt) (plist-get wt :bare)) (nreverse trees))))

(defun my-worktree--dirty-p (path)
  (not (string-empty-p (cdr (my-worktree--git path "status" "--porcelain")))))

(defun my-worktree--label (wt)
  (format "%-40s %s%s %s"
          (or (plist-get wt :branch)
              (if (plist-get wt :detached)
                  (concat "(detached " (substring (plist-get wt :head) 0 7) ")")
                "?"))
          (if (plist-get wt :main) "[main] " "")
          (if (plist-get wt :locked) "[locked] " "")
          (abbreviate-file-name (plist-get wt :path))))

(defun my-worktree--read (prompt trees)
  (let* ((cands (mapcar (lambda (wt) (cons (my-worktree--label wt) wt)) trees))
         (choice (completing-read prompt cands nil t)))
    (cdr (assoc choice cands))))

(defun my-worktree--slug (branch)
  (replace-regexp-in-string "[/:]" "-" branch))

;;; opening

(defun my-worktree-open (path)
  "Open worktree PATH as a project, in its own workspace."
  (let ((path (file-name-as-directory (expand-file-name path))))
    (if (fboundp 'projectile-switch-project-by-name)
        (progn
          (when (fboundp 'projectile-add-known-project)
            (projectile-add-known-project path))
          (projectile-switch-project-by-name path))
      (project-switch-project path))))

;;;###autoload
(defun my-worktree-switch ()
  "Pick a worktree of the current repo and open it in its own workspace."
  (interactive)
  (let ((wt (my-worktree--read "Worktree: " (my-worktree-list))))
    (my-worktree-open (plist-get wt :path))))

;;; creating

(defun my-worktree--branch-exists-p (root branch)
  (eq 0 (car (my-worktree--git root "show-ref" "--verify" "--quiet"
                               (concat "refs/heads/" branch)))))

;;;###autoload
(defun my-worktree-create (branch &optional with-claude)
  "Create a worktree for BRANCH under `my-worktree-subdir' and open it.
The branch is created from HEAD if it does not exist.  With WITH-CLAUDE
\(interactively, a prefix argument) start Claude in it."
  (interactive (list (read-string "Branch: ") current-prefix-arg))
  (when (string-empty-p (string-trim branch))
    (user-error "No branch given"))
  (let* ((root (my-worktree--main-root))
         (path (expand-file-name (my-worktree--slug branch)
                                 (expand-file-name my-worktree-subdir root))))
    (when (file-exists-p path)
      (user-error "%s already exists" (abbreviate-file-name path)))
    (make-directory (file-name-directory path) t)
    (if (my-worktree--branch-exists-p root branch)
        (my-worktree--git-ok root "worktree" "add" path branch)
      (my-worktree--git-ok root "worktree" "add" "-b" branch path))
    (message "Created worktree %s" (abbreviate-file-name path))
    (my-worktree-open path)
    (when with-claude
      (let ((default-directory (file-name-as-directory path)))
        (call-interactively #'claude-code-ide)))))

;;;###autoload
(defun my-worktree-create-with-claude (branch)
  "Create a worktree for BRANCH, open it, and start Claude in it."
  (interactive (list (read-string "Branch: ")))
  (my-worktree-create branch t))

;;; deleting

(defun my-worktree--kill-workspace (path)
  "Kill the Doom workspace and buffers belonging to PATH, if any."
  (let ((name (file-name-nondirectory (directory-file-name path))))
    (when (and (fboundp '+workspace-exists-p) (+workspace-exists-p name))
      (+workspace-kill name)))
  (let ((dir (file-name-as-directory (expand-file-name path))))
    (dolist (buf (buffer-list))
      (when-let ((file (or (buffer-file-name buf)
                           (buffer-local-value 'default-directory buf))))
        (when (string-prefix-p dir (expand-file-name file))
          (kill-buffer buf)))))
  (when (fboundp 'projectile-remove-known-project)
    (ignore-errors
      (projectile-remove-known-project (file-name-as-directory path)))))

;;;###autoload
(defun my-worktree-delete ()
  "Pick a worktree (never the main one or the current one) and remove it."
  (interactive)
  (let* ((here (ignore-errors
                 (file-name-as-directory
                  (expand-file-name
                   (my-worktree--git-ok default-directory "rev-parse" "--show-toplevel")))))
         (trees (seq-remove
                 (lambda (wt)
                   (or (plist-get wt :main)
                       (equal (file-name-as-directory (plist-get wt :path)) here)))
                 (my-worktree-list))))
    (unless trees (user-error "No other worktrees to delete"))
    (let* ((wt (my-worktree--read "Delete worktree: " trees))
           (path (plist-get wt :path))
           (dirty (my-worktree--dirty-p path))
           (locked (plist-get wt :locked))
           (warning (concat (if dirty "It has UNCOMMITTED changes. " "")
                            (if locked "It is locked (probably by claude --worktree). " ""))))
      (when (yes-or-no-p (format "%sDelete worktree %s? "
                                 warning (abbreviate-file-name path)))
        (my-worktree--kill-workspace path)
        (apply #'my-worktree--git-ok (my-worktree--main-root path)
               (append '("worktree" "remove")
                       (when (or dirty locked) '("--force"))
                       (when locked '("--force"))
                       (list path)))
        (message "Deleted worktree %s" (abbreviate-file-name path))))))

(provide 'my-worktree)
;;; my-worktree.el ends here
