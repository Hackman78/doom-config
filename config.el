;;; $DOOMDIR/config.el -*- lexical-binding: t; -*-

;; Doom Emacs, set up as an AI-native workspace: hand-code with Doom's normal
;; keymap, Claude Code one key away.  See README.md for the keymap.

(add-load-path! "lisp")

;; SPC p p offers every repo under these folders (one level deep).
(setq projectile-project-search-path
      '(("~/work/" . 1) ("~/projects/" . 1) ("~/code/" . 1)))


;;; Look

;; SPC h t tries any other theme until restart.
(setq doom-theme 'doom-gruvbox
      doom-font (font-spec :family "JetBrains Mono" :size 21)
      display-line-numbers-type 'relative)

;; Leave the Windows key to Windows, so Win+... shortcuts (Raycast, snapping,
;; the Start menu) work while Emacs has focus.  Doom makes it Emacs's super
;; modifier, which swallows those shortcuts; nothing here uses super.
(when (eq system-type 'windows-nt)
  (setq w32-lwindow-modifier nil
        w32-rwindow-modifier nil
        w32-pass-lwindow-to-system t
        w32-pass-rwindow-to-system t))

;; Keep autosave files (#file#) in Doom's cache instead of next to the file.
;; Doom's own rule only matches paths starting with /, which Windows paths
;; (c:/...) don't, so add one that matches everything.
(add-to-list 'auto-save-file-name-transforms
             `(".*" ,(file-name-concat doom-cache-dir "autosave/") sha1)
             t)

;; Emacs Everywhere on Windows: the package files its Windows settings under
;; `desktop-window-manager', but reports the system as `windows', so they never
;; apply and it fails with "Wrong type argument: emacs-everywhere-app, nil".
;; File a copy under the name it looks for.  Drop once fixed upstream.
(after! emacs-everywhere
  (when (eq system-type 'windows-nt)
    (unless (assq 'windows emacs-everywhere-system-configs)
      (push (cons 'windows
                  (cdr (assq 'desktop-window-manager
                             emacs-everywhere-system-configs)))
            emacs-everywhere-system-configs)
      (setq emacs-everywhere--system-configured nil))))

;; Clipboard like the Neovim config: y/d/p use Emacs's own kill ring and
;; registers; SPC y / SPC Y yank to the Windows clipboard ("+y / "+Y), and "+p
;; or Shift+Insert paste from it.
(setq select-enable-clipboard nil)

(after! evil
  (evil-define-operator my-yank-to-clipboard (beg end type)
    "Yank to the system clipboard, like \"+y."
    :move-point nil :repeat nil
    (evil-yank beg end type ?+))
  (evil-define-operator my-yank-eol-to-clipboard (beg end type)
    "Yank to the end of the line into the system clipboard, like \"+Y."
    :motion evil-end-of-line-or-visual-line :move-point nil :repeat nil
    (evil-yank beg end type ?+)))

(map! "S-<insert>" #'clipboard-yank)

;; Terminals keep sharing the clipboard: text copied out of ghostel (Claude's
;; output, a mouse drag) is usually meant for another app.
(add-hook 'ghostel-mode-hook
          (lambda () (setq-local select-enable-clipboard t)))

;; Emacs Everywhere moves text through the Windows clipboard (it copies the
;; app's selection in with Ctrl+C, and pastes the result back), so give it the
;; clipboard while it runs.
(defun my-with-clipboard-a (fn &rest args)
  "Call FN with ARGS with the kill ring tied to the system clipboard."
  (let ((select-enable-clipboard t))
    (apply fn args)))
(after! emacs-everywhere
  (advice-add 'emacs-everywhere-insert-selection :around #'my-with-clipboard-a)
  (advice-add 'emacs-everywhere-finish :around #'my-with-clipboard-a))

;; Open every frame maximized.
(add-to-list 'initial-frame-alist '(fullscreen . maximized))
(add-to-list 'default-frame-alist '(fullscreen . maximized))


;;; Editing (the Neovim options that matter)

(setq-default tab-width 4
              fill-column 80
              truncate-lines t)              ; nowrap
(add-hook 'prog-mode-hook #'display-fill-column-indicator-mode) ; colorcolumn=80
(setq scroll-margin 8)


;;; LSP: eglot + tree-sitter.  Any server on PATH just works.

(after! eglot
  (setq-default eglot-workspace-configuration
                '(:gopls (:staticcheck t :analyses (:unusedparams t))
                  :rust-analyzer (:cargo (:allFeatures t)
                                  :checkOnSave t))))

;; C#: eglot's default, csharp-ls (a dotnet global tool), against the Windows
;; .NET SDK.


;;; magit on Windows: starting git processes is slow here, so call the real
;;; git.exe (not a .cmd launcher) and skip refreshing status buffers that
;;; aren't visible.

(when (eq system-type 'windows-nt)
  (let ((git "C:/Program Files/Git/mingw64/bin/git.exe"))
    (when (file-executable-p git)
      (setq magit-git-executable git)))
  (setq magit-refresh-status-buffer nil))


;;; Claude Code (SPC j)

;; Start every Claude here as its own top-level session.  If Emacs was launched
;; from inside another Claude Code session (say, the desktop app's terminal),
;; it inherits that session's CLAUDE* variables, and Claude started in Emacs
;; then thinks it is a child session: it turns transcript saving off, so
;; /resume can't find it.  Drop them all.
(setq process-environment
      (seq-remove (lambda (var) (string-prefix-p "CLAUDE" var))
                  process-environment))

;; Claude's inline renderer, so the whole session is plain text you can search
;; with vim keys.  Set here, not in ~/.claude/settings.json, so Claude outside
;; Emacs (Windows Terminal, Neovim) keeps its own renderer.
(setenv "CLAUDE_CODE_DISABLE_ALTERNATE_SCREEN" "1")

(use-package! claude-code-ide
  :commands (claude-code-ide claude-code-ide-toggle claude-code-ide-menu
             claude-code-ide-resume claude-code-ide-continue
             claude-code-ide-list-sessions claude-code-ide-stop
             claude-code-ide-send-prompt claude-code-ide-insert-at-mentioned
             claude-code-ide-send-escape)
  :init
  (setq claude-code-ide-terminal-backend 'ghostel ; searchable with vim keys
        claude-code-ide-no-flicker nil           ; keep the inline renderer
        claude-code-ide-use-side-window t
        claude-code-ide-window-side 'right
        claude-code-ide-window-width 100
        claude-code-ide-focus-on-open t
        ;; Never let Claude evaluate arbitrary Emacs Lisp.
        claude-code-ide-enable-execute-code nil)
  :config
  ;; Give Claude xref, tree-sitter, imenu and project tools.
  (claude-code-ide-emacs-tools-setup)
  (when (eq system-type 'windows-nt)
    (advice-add 'claude-code-ide--build-claude-command
                :around #'my-claude--posix-quoting)
    (advice-add 'claude-code-ide--build-claude-command
                :filter-return #'my-claude--fix-mcp-config-quoting)))

;; Windows patches for claude-code-ide.  It builds Claude's command line as
;; one string; ghostel splits that with `split-string-shell-command', which
;; uses Unix shell rules, and runs it with no shell.  Two arguments come out
;; wrong on Windows:
;;
;; 1. --append-system-prompt is quoted with `shell-quote-argument', whose
;;    backslash escapes the split keeps literally on Windows, so the prompt
;;    is cut into fragments.  Quote with plain quotes instead, which the
;;    split does understand.
;; 2. --mcp-config is escaped for `sh -c', which left stray backslashes in the
;;    JSON (upstream PR #240, closed unmerged).  Re-quote it as a
;;    single-quoted string, which passes through unchanged; a ' inside the
;;    JSON becomes the JSON escape '.
;;
;; Drop both once upstream handles Windows.
(defun my-claude--plain-quote (arg)
  "Quote ARG so `split-string-shell-command' on Windows returns it intact."
  (cond ((not (string-search "'" arg)) (concat "'" arg "'"))
        ((not (string-search "\"" arg)) (concat "\"" arg "\""))
        (t (error "Can't quote an argument holding both ' and \": %s" arg))))

(defun my-claude--posix-quoting (orig &rest args)
  "Call ORIG with ARGS, quoting shell arguments with plain quotes."
  (cl-letf (((symbol-function 'shell-quote-argument)
             (lambda (arg &optional _posix) (my-claude--plain-quote arg))))
    (apply orig args)))

(defun my-claude--fix-mcp-config-quoting (cmd)
  "Re-quote the --mcp-config argument in claude command line CMD."
  (if (string-match " --mcp-config \"\\(\\(?:[^\"\\\\]\\|\\\\.\\)*\\)\"" cmd)
      (let* ((escaped (match-string 1 cmd))
             (json (replace-regexp-in-string "\\\\\\(.\\)" "\\1" escaped t))
             (json (string-replace "'" "\\u0027" json)))
        (replace-match (concat " --mcp-config '" json "'") t t cmd))
    cmd))

;; ghostel builds its native module from source with Zig instead of
;; downloading an unsigned binary.  Keep the module outside straight's build
;; folder, which `doom sync' rebuilds from scratch, so it survives updates.
(setq ghostel-module-directory (file-name-concat doom-data-dir "ghostel/"))
(after! ghostel
  (setq ghostel-module-auto-install 'compile))

;; On Windows the build has to target MinGW, as ghostel's own release builds
;; do: Zig's default target can't compile its C++ dependencies there.
;; `ghostel-module-compile' reads the command below; the automatic first-use
;; build hard-codes its arguments, so add the target to that call too.
(when (eq system-type 'windows-nt)
  (setq ghostel-module-compile-command
        "zig build --prefix %s -Doptimize=ReleaseFast -Dcpu=baseline -Dtarget=x86_64-windows-gnu")
  (defadvice! my-ghostel--mingw-target-a (fn &rest args)
    :around #'ghostel--compile-module
    (let ((process-file-fn (symbol-function 'process-file)))
      (cl-letf (((symbol-function 'process-file)
                 (lambda (program &rest rest)
                   (apply process-file-fn program
                          (if (equal program "zig")
                              (append rest '("-Dtarget=x86_64-windows-gnu"))
                            rest)))))
        (apply fn args)))))

(defun my-claude--send-later (text tries)
  "Send TEXT once a freshly started session accepts it; give up after TRIES."
  (run-with-timer
   1 nil
   (lambda ()
     (condition-case err
         (claude-code-ide-send-prompt text)
       (error
        (if (> tries 0)
            (my-claude--send-later text (1- tries))
          (kill-new text)
          (message "Couldn't reach Claude (%s); the text is on the kill ring"
                   (error-message-string err))))))))

(defun my-claude-send (text)
  "Send TEXT to this project's Claude session as one prompt.
Starts a session first if there is none (the bridge.lua behaviour)."
  (require 'claude-code-ide)
  (condition-case nil
      (claude-code-ide-send-prompt text)
    (error
     (call-interactively #'claude-code-ide)
     ;; The TUI needs a few seconds before it takes input.
     (run-with-timer 3 nil #'my-claude--send-later text 10))))

(defun my-claude-btw (question)
  "Ask QUESTION with /btw: answered from context, kept out of the conversation."
  (interactive "sQuick question (/btw): ")
  (my-claude-send (concat "/btw " question)))

(defun my-claude-model ()
  "Open Claude's model picker in the current session."
  (interactive)
  (my-claude-send "/model"))

(defun my-claude--window ()
  (seq-find (lambda (w)
              (string-prefix-p "*claude-code" (buffer-name (window-buffer w))))
            (window-list)))

(defvar my-claude--zoom-config nil
  "Window layout saved by `my-claude-zoom'.")

(defun my-claude-zoom ()
  "Make the Claude window fill the frame; run again to put the layout back."
  (interactive)
  (if my-claude--zoom-config
      (progn (set-window-configuration my-claude--zoom-config)
             (setq my-claude--zoom-config nil))
    (let ((win (or (my-claude--window)
                   (user-error "No Claude window is showing (SPC j j)"))))
      (setq my-claude--zoom-config (current-window-configuration))
      ;; A side window can't be the only window, so show the buffer in the
      ;; main window instead.
      (let ((buf (window-buffer win)))
        (select-window (window-main-window))
        (delete-other-windows)
        (set-window-buffer (selected-window) buf)))))

;;; One-shot AI (SPC 9) and review notes

(require 'my-oneshot)
(require 'my-review)
(require 'my-worktree)


;;; SQL: built-in sql-mode.  Connections live in `sql-connection-alist'
;;; (set it in local.el, which is not committed); passwords come from
;;; ~/.authinfo.gpg.  Example local.el entry:
;;;
;;;   (setq sql-connection-alist
;;;         '((app-dev (sql-product 'postgres) (sql-server "localhost")
;;;                    (sql-port 5432) (sql-user "postgres")
;;;                    (sql-database "app"))))
;;;
;;; with a matching ~/.authinfo.gpg line:
;;;   machine localhost port 5432 login postgres password <secret>

(setq sql-password-wallet (list (expand-file-name "~/.authinfo.gpg")))

(use-package! sql-indent
  :hook (sql-mode . sqlind-minor-mode))

(map! :after sql
      :map sql-mode-map
      :localleader
      :desc "Connect"          "c" #'sql-connect
      :desc "Pick SQLi buffer" "s" #'sql-set-sqli-buffer
      :desc "Run paragraph"    "e" #'sql-send-paragraph
      :desc "Run region"       "r" #'sql-send-region
      :desc "Run buffer"       "b" #'sql-send-buffer
      :desc "List tables"      "l" #'sql-list-all
      :desc "Describe table"   "t" #'sql-list-table)

(let ((local (expand-file-name "local.el" doom-user-dir)))
  (when (file-exists-p local) (load local nil t)))


;;; harpoon

(use-package! harpoon
  :commands (harpoon-add-file harpoon-toggle-quick-menu harpoon-clear
             harpoon-go-to-1 harpoon-go-to-2 harpoon-go-to-3 harpoon-go-to-4))


;;; Keys.  Everything else is Doom's default map: SPC f f, SPC p p, SPC s p,
;;; SPC g g, SPC c a/r/f, gd, K...  Press SPC and wait to see it.

(map! :n "C-p" #'projectile-find-file   ; git files

      :leader
      :desc "Yank to clipboard"          :nv "y" #'my-yank-to-clipboard
      :desc "Yank to EOL to clipboard"   :n  "Y" #'my-yank-eol-to-clipboard

      (:prefix-map ("j" . "claude")
       :desc "Toggle Claude window"   "j" #'claude-code-ide-toggle
       :desc "New Claude session"     "o" #'claude-code-ide
       :desc "Full-frame toggle"      "f" #'my-claude-zoom
       :desc "Resume a session"       "r" #'claude-code-ide-resume
       :desc "Continue last session"  "C" #'claude-code-ide-continue
       :desc "List sessions"          "l" #'claude-code-ide-list-sessions
       :desc "Stop session"           "k" #'claude-code-ide-stop
       :desc "Model (/model)"         "m" #'my-claude-model
       :desc "Quick question (/btw)"  "q" #'my-claude-btw
       :desc "Send selection"         "s" #'claude-code-ide-insert-at-mentioned
       :desc "Send Escape to Claude"  "e" #'claude-code-ide-send-escape
       :desc "Claude menu"            "M" #'claude-code-ide-menu
       :desc "Diff unstaged"          "d" #'magit-diff-unstaged
       :desc "Diff staged"            "D" #'magit-diff-staged
       :desc "Add review note"        "c" #'my-review-add
       :desc "Send review notes"      "x" #'my-review-send
       :desc "List review notes"      "n" #'my-review-list
       :desc "Clear review notes"     "X" #'my-review-clear)

      (:prefix-map ("9" . "one-shot AI")
       :desc "Search (quickfix)"      "s" #'my-oneshot-search
       :desc "Rewrite selection"      "v" #'my-oneshot-rewrite
       :desc "Model"                  "m" #'my-oneshot-select-model
       :desc "Stop all"               "x" #'my-oneshot-stop-all)

      (:prefix "p"
       ;; <leader>pv from Neovim (:Oil): this file's folder, full window,
       ;; cursor on the file.  Same as SPC o -.
       :desc "Open file's directory"  "v" #'dired-jump)

      (:prefix "g"
       (:prefix-map ("w" . "worktree")
        :desc "Switch worktree"       "w" #'my-worktree-switch
        :desc "Create worktree"       "c" #'my-worktree-create
        :desc "Create + start Claude" "a" #'my-worktree-create-with-claude
        :desc "Delete worktree"       "d" #'my-worktree-delete))

      (:prefix-map ("k" . "harpoon")
       :desc "Add file"               "a" #'harpoon-add-file
       :desc "Menu"                   "k" #'harpoon-toggle-quick-menu
       :desc "Clear"                  "c" #'harpoon-clear)
      :desc "Harpoon 1" "1" #'harpoon-go-to-1
      :desc "Harpoon 2" "2" #'harpoon-go-to-2
      :desc "Harpoon 3" "3" #'harpoon-go-to-3
      :desc "Harpoon 4" "4" #'harpoon-go-to-4)
