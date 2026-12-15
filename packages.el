;; -*- no-byte-compile: t; -*-
;;; $DOOMDIR/packages.el

;; Claude Code as an IDE peer: the real `claude' TUI in a terminal, talking to
;; Emacs over the same IDE/MCP protocol claudecode.nvim uses.
(package! claude-code-ide
  :recipe (:host github :repo "manzaltu/claude-code-ide.el"))

;; harpoon-style marks (the Neovim config's <leader>a / <C-e> / <leader>1-4).
(package! harpoon)

;; SQL: indentation for the built-in sql-mode.  Formatting goes through Doom's
;; :editor format (apheleia), which already maps sql-mode to pgformatter.
(package! sql-indent)
