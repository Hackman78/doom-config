# Doom Emacs: AI-native workspace

A trial Emacs setup running next to the Neovim config. You hand-code with
Doom's normal keymap, and Claude Code is one key away. It runs on native
Windows (scoop's Emacs 31.1).

## Install (Windows)

```powershell
pwsh -File ~/.config/doom/bootstrap/install-windows.ps1
```

It is safe to re-run. It does the following:

- sets `HOME` and `EMACS_SERVER_FILE` for your user
- applies git speed-ups for magit
- replaces Chocolatey's `claude` with Anthropic's native installer
- installs language servers for Go, Rust, Lua, TypeScript and C#, SQL
  clients (sqlite, psql, mysql) and fonts
- installs and syncs Doom Emacs
- starts an Emacs daemon at login
- adds `emacs` / `e` / `emacs-restart` to your PowerShell profile

**Opening Emacs:** run `e [files]` in a terminal, or pick **Emacs Client** in
Raycast or the Start Menu. Both open a window on the running daemon. After
changing `init.el` or `packages.el`, run `doom sync`, then `emacs-restart`.

`bootstrap/install.sh` is the older WSL2 installer, kept for reference.

## Keys

Doom's own map applies everywhere: `SPC f f`, `SPC p p`, `SPC s p`, `SPC g g`,
`SPC c a/r/f`, `gd`, `K`. Press `SPC` and wait to see it all. The table below
lists only what this config adds.

| Keys | What |
|---|---|
| `SPC j j` | Toggle the Claude window (right side) |
| `SPC j o` | New Claude session (prompts for a name if one is already running) |
| `SPC j f` | Claude full-frame / back |
| `SPC j r` / `SPC j C` | Resume a session / continue the last one |
| `SPC j l` / `SPC j k` | List sessions / stop one |
| `SPC j s` | Send the selection to Claude |
| `SPC j q` | Quick question via `/btw`, kept out of the conversation |
| `SPC j m` | Claude's model picker |
| `SPC j e` | Send Escape to Claude |
| `SPC j M` | claude-code-ide menu |
| `SPC j d` / `SPC j D` | Review: unstaged / staged diff (magit) |
| `SPC j c` | Add a review note on the line or region (works in magit diffs too) |
| `SPC j x` | Send all review notes to this project's Claude as one prompt |
| `SPC j n` / `SPC j X` | List / clear review notes |
| `SPC 9 v` | One-shot: rewrite the selection, then review it as a diff |
| `SPC 9 s` | One-shot: semantic search into a jump list |
| `SPC 9 m` / `SPC 9 x` | One-shot model / stop all |
| `SPC g w w/c/a/d` | Worktree: switch / create / create and start Claude / delete |
| `SPC k a`, `SPC k k`, `SPC 1-4` | harpoon: add / menu / jump |
| `C-p` | Find file in project (git files) |

### Inside the Claude window (ghostel)

- **Typing:** keys go to Claude.
- **Normal mode:** `C-c ESC` drops into evil normal state, where `/`, `n`,
  `v`, `y` and every motion work over the whole conversation. `i` goes back to
  typing.
- **Escape routing:** `C-c C-r` toggles whether ESC goes to Claude or to evil.
- **`C-g` goes to Claude.** ghostel passes it through, and in Claude it
  opens your external editor rather than cancelling.

### Claude's diffs

Claude's proposed edits open in ediff. Press `q` in the control window, then
answer `y` to accept. You can edit the right-hand (B) side before accepting,
and your version is what Claude gets.

## How the AI pieces fit

- **Sessions.** Each project or worktree gets its own Claude, and it keeps
  running while you work in another workspace. Start a second named session
  (`SPC j o`) when you want a clean context. Use `/btw` (`SPC j q`) for a side
  question.
- **One-shots** (`SPC 9`). Each one is a fresh `claude -p` with no history,
  run on your subscription.
  - Rewrites get no tools at all.
  - Searches can only read files.
  - Nothing runs with permissions skipped.
- **Review loop.**
  1. Read the diff (`SPC j d`).
  2. Annotate it (`SPC j c`).
  3. Send all the notes as one prompt (`SPC j x`).
- **Safety.** Claude's `executeCode` tool, which evaluates arbitrary Emacs
  Lisp, is turned off.

## SQL

`sql-mode` is built in, with `sql-indent`.

- **Connections:** add them to `local.el`, which is not committed. There is an
  example in `config.el`.
- **Passwords:** keep them in `~/.authinfo.gpg`.
- **Using it:** `SPC m c` connects, and `SPC m e` runs the paragraph at point.

## Fallbacks and known rough edges

- **claude-code-ide is patched for Windows** in `config.el`. Upstream builds
  Claude's command line with quoting that ghostel's argument splitting garbles
  on Windows, which broke the system prompt and the MCP config. Remove the
  two advices once upstream handles Windows.
- **If the in-Emacs Claude misbehaves**, run `claude` in Windows Terminal from
  the project folder instead.
- **ghostel is young.** It runs on Windows through ConPTY. Search doesn't yet
  match across soft-wrapped lines.
- **magit is slower on Windows**, because starting git processes is expensive.
  The installer applies git's own speed-ups. If it's still slow, Windows
  Defender scanning is the usual cause.
- **Workspaces may change.** Doom's workspaces (persp-mode) are flagged
  upstream as due for replacement.
- **Theme.** rose-pine-moon is a community port that the installer fetches
  into `themes/`. If it's missing, `doom-tokyo-night` is used instead.

## Files

- `init.el`, `packages.el`, `config.el`: Doom config
- `lisp/my-worktree.el`: git worktrees under `.claude/worktrees`, opened as
  Doom workspaces
- `lisp/my-oneshot.el`: one-shots in the style of ThePrimeagen's 99, run on
  `claude -p`
- `lisp/my-review.el`: annotate, then send to Claude (replaces review.nvim and
  bridge.lua)
- `bootstrap/install-windows.ps1`: Windows installer
- `bootstrap/repair-worktrees.sh`: switches existing worktrees to relative
  paths, so both Windows and WSL git can use them
- `bootstrap/install.sh`: the older WSL2 installer
