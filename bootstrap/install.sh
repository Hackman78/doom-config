#!/usr/bin/env bash
# Install everything this Doom config needs, inside WSL2 Ubuntu 26.04.
#
#   bash ~/.config/doom/bootstrap/install.sh
#
# Safe to re-run: every step checks whether it is already done.  It asks for
# your sudo password once (apt), and prompts before anything interactive
# (claude login, gh login).  Takes ~15-25 minutes, mostly the Emacs build.
set -euo pipefail

EMACS_VERSION=31.1
ZIG_VERSION=0.17.1      # ghostel needs 0.17.x exactly

BIN="$HOME/.local/bin"
OPT="$HOME/.local/opt"
SRC="$HOME/.local/src"
mkdir -p "$BIN" "$OPT" "$SRC"
export PATH="$BIN:$HOME/go/bin:$HOME/.cargo/bin:$HOME/.dotnet/tools:$PATH"

step() { printf '\n\033[1;35m==> %s\033[0m\n' "$*"; }
have() { command -v "$1" >/dev/null 2>&1; }

# Windows' PATH is appended inside WSL; make sure Linux tools win.
linux_have() { local p; p=$(command -v "$1" 2>/dev/null) && [[ $p != /mnt/* ]]; }

# --------------------------------------------------------------------------
step "apt packages (build deps for Emacs, CLI tools, SQL clients, fonts)"
sudo sed -i 's/^Types: deb$/Types: deb deb-src/' /etc/apt/sources.list.d/ubuntu.sources 2>/dev/null || true
sudo apt-get update
sudo apt-get build-dep -y emacs
sudo apt-get install -y \
  build-essential autoconf texinfo pkg-config curl wget git xz-utils unzip jq \
  libgccjit-15-dev libtree-sitter-dev libgtk-3-dev libwebp-dev libsqlite3-dev \
  libjansson-dev libgnutls28-dev libxml2-dev librsvg2-dev libjpeg-dev libtiff-dev \
  libgif-dev libpng-dev libharfbuzz-dev libvterm-dev cmake libtool-bin \
  ripgrep fd-find gnupg \
  postgresql-client default-mysql-client sqlite3 pgformatter \
  golang-go nodejs npm shellcheck gh dotnet-sdk-10.0 \
  fonts-jetbrains-mono fontconfig
# Ubuntu names fd "fdfind".
[[ -e $BIN/fd ]] || ln -s "$(command -v fdfind)" "$BIN/fd"

# --------------------------------------------------------------------------
step "Emacs $EMACS_VERSION (GTK3 on X11, native-comp, tree-sitter)"
# X11 rather than pgtk (Wayland): WSLg integrates X11 windows with Windows
# properly (snapping, maximize/minimize), and Wayland ones only partly.
if have emacs && emacs --version | head -1 | grep -q " $EMACS_VERSION" \
   && emacs -Q --batch --eval '(princ system-configuration-options)' | grep -q -- --with-x-toolkit=gtk3; then
  echo "already installed: $(emacs --version | head -1)"
else
  cd "$SRC"
  tarball="emacs-$EMACS_VERSION.tar.xz"
  [[ -f $tarball ]] || wget -q "https://ftp.gnu.org/gnu/emacs/$tarball"
  [[ -f $tarball.sig ]] || wget -q "https://ftp.gnu.org/gnu/emacs/$tarball.sig"
  # Check the GNU signature.  The keyring is GNU's own list of maintainer keys.
  [[ -f gnu-keyring.gpg ]] || wget -q https://ftp.gnu.org/gnu/gnu-keyring.gpg
  if ! gpg --quiet --keyring ./gnu-keyring.gpg --no-default-keyring \
       --verify "$tarball.sig" "$tarball"; then
    echo "Signature check FAILED for $tarball; stopping." >&2
    exit 1
  fi
  rm -rf "emacs-$EMACS_VERSION"
  tar xf "$tarball"
  cd "emacs-$EMACS_VERSION"
  ./configure --with-x-toolkit=gtk3 --with-native-compilation=aot --with-tree-sitter \
              --with-modules --with-sqlite3 --with-rsvg --without-compress-install
  make -j"$(nproc)"
  sudo make install
fi

# --------------------------------------------------------------------------
step "Zig $ZIG_VERSION (builds ghostel's terminal module from source)"
if have zig && [[ $(zig version) == "$ZIG_VERSION" ]]; then
  echo "already installed: zig $(zig version)"
else
  cd "$OPT"
  dir="zig-x86_64-linux-$ZIG_VERSION"
  [[ -d $dir ]] || curl -fsSL "https://ziglang.org/download/$ZIG_VERSION/$dir.tar.xz" | tar xJ
  ln -sf "$OPT/$dir/zig" "$BIN/zig"
fi

# --------------------------------------------------------------------------
step "Language servers (gopls, rust-analyzer, lua-language-server, typescript, csharp-ls)"
linux_have gopls || go install golang.org/x/tools/gopls@latest

if ! linux_have rustup; then
  # rustup's official installer (https://rustup.rs).
  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --no-modify-path
fi
rustup component add rust-analyzer rust-src

if ! linux_have lua-language-server; then
  mkdir -p "$OPT/lua-language-server"
  lua_ls=$(curl -fsSL https://api.github.com/repos/LuaLS/lua-language-server/releases/latest | jq -r .tag_name)
  curl -fsSL "https://github.com/LuaLS/lua-language-server/releases/download/$lua_ls/lua-language-server-$lua_ls-linux-x64.tar.gz" \
    | tar xz -C "$OPT/lua-language-server"
  ln -sf "$OPT/lua-language-server/bin/lua-language-server" "$BIN/lua-language-server"
fi

export PATH="$HOME/.dotnet/tools:$PATH"
# csharp-ls 0.29+ needs .NET 11; Ubuntu ships .NET 10, so stay on 0.28.0.
linux_have csharp-ls || dotnet tool install --global csharp-ls --version 0.28.0

npm config set prefix "$HOME/.local" >/dev/null
linux_have typescript-language-server || npm install -g typescript typescript-language-server

# --------------------------------------------------------------------------
step "Claude Code CLI (native installer)"
if linux_have claude; then
  echo "already installed: $(claude --version)"
else
  curl -fsSL https://claude.ai/install.sh | bash
fi

# Inline renderer, so the whole session is plain text you can search with
# vim keys; and C-g (which ghostel passes through) no longer opens an editor.
mkdir -p "$HOME/.claude"
settings="$HOME/.claude/settings.json"
[[ -f $settings ]] || echo '{}' > "$settings"
jq '.tui = "default"' "$settings" > "$settings.tmp" && mv "$settings.tmp" "$settings"
keys="$HOME/.claude/keybindings.json"
if [[ ! -f $keys ]]; then
  cat > "$keys" <<'JSON'
{
  "$schema": "https://www.schemastore.org/claude-code-keybindings.json",
  "bindings": [
    {
      "context": "Chat",
      "bindings": { "ctrl+g": null, "alt+e": "chat:externalEditor" }
    }
  ]
}
JSON
else
  echo "NOTE: $keys exists; make sure it unbinds ctrl+g and binds alt+e to chat:externalEditor"
fi

# --------------------------------------------------------------------------
step "git config (copied from your Windows git)"
wingit="/mnt/c/Program Files/Git/cmd/git.exe"
copy_git() {
  local v
  [[ -n $(git config --global --get "$1" || true) ]] && return 0
  v=$("$wingit" config --global --get "$1" 2>/dev/null | tr -d '\r' || true)
  [[ -n $v ]] && git config --global "$1" "$v"
  return 0
}
if [[ -x $wingit ]]; then
  for k in user.name user.email user.signingkey gpg.format commit.gpgsign core.autocrlf core.eol; do
    copy_git "$k"
  done
  # Pushes go through the Windows OpenSSH client and agent, where your key lives.
  [[ -n $(git config --global --get core.sshCommand || true) ]] || \
    git config --global core.sshCommand /mnt/c/Windows/System32/OpenSSH/ssh.exe
else
  echo "Windows git not found at $wingit; set user.name/user.email yourself."
fi
git config --global core.excludesfile "$HOME/.gitignore_global"
touch "$HOME/.gitignore_global"
for pat in 'tmp/' '.claude/worktrees/'; do
  grep -qxF "$pat" "$HOME/.gitignore_global" || echo "$pat" >> "$HOME/.gitignore_global"
done

# Does commit signing actually work from WSL?
tmp=$(mktemp -d)
if git -C "$tmp" init -q && git -C "$tmp" commit -q --allow-empty -m signing-test 2>/dev/null; then
  echo "git commit signing: OK"
else
  echo "WARNING: a signed test commit failed from WSL.  Your signing key lives in the"
  echo "         Windows ssh-agent, which Linux ssh-keygen can't reach.  Commits from"
  echo "         Emacs will fail while commit.gpgsign=true.  Fix: bridge the agent into"
  echo "         WSL (e.g. npiperelay + socat), or put a signing key inside WSL."
fi
rm -rf "$tmp"

# --------------------------------------------------------------------------
step "Doom Emacs"
if [[ ! -d $HOME/.config/emacs ]]; then
  git clone --depth 1 https://github.com/doomemacs/core "$HOME/.config/emacs"
fi
# The theme is copied in (it isn't packaged anywhere).
themes="$HOME/.config/doom/themes"
mkdir -p "$themes"
for t in doom-rose-pine-moon-theme.el; do
  [[ -f $themes/$t ]] || curl -fsSL \
    "https://raw.githubusercontent.com/donniebreve/rose-pine-doom-emacs/main/$t" -o "$themes/$t"
done
[[ -d $HOME/.config/emacs/.local/straight ]] || "$HOME/.config/emacs/bin/doom" install --no-config
"$HOME/.config/emacs/bin/doom" sync --env   # --env: so GUI Emacs sees ~/.local/bin, go, cargo
ln -sf "$HOME/.config/emacs/bin/doom" "$BIN/doom"

# --------------------------------------------------------------------------
step "Logins (interactive)"
echo "If you haven't yet: run 'claude' once and log in with your Claude account."
gh auth status >/dev/null 2>&1 || echo "Run 'gh auth login' to use GitHub from WSL."

cat <<EOF

Done.  Next:
  1. Make sure ~/.local/bin is on your PATH (add to ~/.bashrc):
       export PATH="\$HOME/.local/bin:\$HOME/go/bin:\$HOME/.cargo/bin:\$HOME/.dotnet/tools:\$PATH"
  2. Log in to Claude:   claude
  3. Clone a repo into ~/code and start Emacs:   emacs &
     (Emacs also appears in the Windows Start menu via WSLg.)
  4. First Claude session (SPC j o) compiles ghostel's module with Zig: answer y.
  5. Inside Emacs: M-x nerd-icons-install-fonts (once).
  6. Run 'doom doctor' if anything looks off.
EOF
