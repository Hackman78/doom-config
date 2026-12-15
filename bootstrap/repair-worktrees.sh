#!/usr/bin/env bash
# Switch every git worktree under a folder to relative paths, so the same
# worktrees work from Windows git and from WSL git.
#
#   bash ~/.config/doom/bootstrap/repair-worktrees.sh            # list only
#   bash ~/.config/doom/bootstrap/repair-worktrees.sh --apply    # repair
#   bash ~/.config/doom/bootstrap/repair-worktrees.sh --apply ~/code
#
# It runs *Windows* git (git.exe), because worktrees created on Windows are
# recorded as C:/... paths that WSL git can't follow.  Windows git can, and
# rewrites them as relative paths that both sides understand.
set -euo pipefail

apply=false
if [[ ${1:-} == --apply ]]; then apply=true; shift; fi
root=${1:-$HOME/work}
wingit="/mnt/c/Program Files/Git/cmd/git.exe"
[[ -x $wingit ]] || { echo "Windows git not found at $wingit" >&2; exit 1; }

# Windows git must store relative paths for worktrees it creates from now on.
if $apply; then "$wingit" config --global worktree.useRelativePaths true; fi
git config --global worktree.useRelativePaths true

total=0
for dir in "$root"/*/; do
  dir=${dir%/}
  [[ -e $dir/.git ]] || continue
  [[ -d $dir/.git ]] || continue          # skip linked worktrees themselves
  win=$(wslpath -w "$(readlink -f "$dir")")
  mapfile -t linked < <("$wingit" -C "$win" worktree list --porcelain 2>/dev/null \
                         | tr -d '\r' | sed -n 's/^worktree //p' | tail -n +2)
  (( ${#linked[@]} )) || continue
  total=$((total + ${#linked[@]}))
  echo "$(basename "$dir"): ${#linked[@]} worktree(s)"
  for wt in "${linked[@]}"; do echo "    $wt"; done
  if $apply; then
    "$wingit" -C "$win" worktree repair --relative-paths "${linked[@]}" \
      && echo "    repaired" || echo "    REPAIR FAILED (see above)"
  fi
done

if (( total == 0 )); then
  echo "No linked worktrees under $root."
elif ! $apply; then
  echo
  echo "$total worktree(s) found.  Re-run with --apply to switch them to relative paths."
fi
