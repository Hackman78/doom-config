;;; init.el -*- lexical-binding: t; -*-

;; Doom modules.  After changing this file run `doom sync' and restart Emacs.
;; Press `K' on a module name for its docs, `gd' to browse its source.

(doom! :completion
       (corfu +orderless)    ; completion popup (blink.cmp)
       vertico               ; minibuffer pickers (Snacks.picker)

       :ui
       doom                  ; doom's look
       dashboard
       hl-todo               ; TODO/FIXME/NOTE highlighting (todo-comments)
       modeline
       ophints
       (popup +defaults)
       (vc-gutter +pretty)   ; git hunks in the fringe (gitsigns)
       vi-tilde-fringe
       workspaces            ; one workspace per project / worktree
       zen                   ; SPC t z (zen-mode)

       :editor
       (evil +everywhere)    ; vim keys, also in magit, dired, ghostel...
       file-templates
       fold
       format                ; SPC c f (LSP first, then apheleia)
       snippets

       :emacs
       (dired +dirvish +icons) ; SPC o - / SPC . (oil)
       electric
       (undo +tree)          ; SPC s u (undotree)
       vc

       :term
       ghostel               ; hosts Claude Code; also SPC o t
       vterm                 ; fallback terminal

       :checkers
       (syntax +flymake)     ; diagnostics; SPC c x lists them (trouble)

       :tools
       (eval +overlay)
       lookup                ; gd, K, gD
       (lsp +eglot)          ; built-in eglot (native vim.lsp)
       magit                 ; SPC g g (fugitive / lazygit)
       tree-sitter

       :lang
       emacs-lisp
       (csharp +lsp +tree-sitter) ; csharp-ls; see config.el for the WSL setup
       (go +lsp +tree-sitter)
       (javascript +lsp +tree-sitter) ; JS and TypeScript, incl. JSX/TSX
       json
       (lua +lsp +tree-sitter)
       markdown
       (rust +lsp +tree-sitter)
       sh
       yaml

       :config
       (default +bindings +smartparens))
