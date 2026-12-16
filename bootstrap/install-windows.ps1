# Set up this Doom config on native Windows.
#
#   pwsh -File ~/.config/doom/bootstrap/install-windows.ps1
#
# Safe to re-run: each step checks whether it is already done.  Needs scoop
# (already installed).  The only step that needs admin is removing the old
# Chocolatey claude, which goes through gsudo and asks first.
$ErrorActionPreference = 'Stop'

function Step($msg) { Write-Host "`n==> $msg" -ForegroundColor Magenta }
function Have($cmd) { [bool](Get-Command $cmd -ErrorAction SilentlyContinue) }
function Set-UserEnv($name, $value) {
    if ([Environment]::GetEnvironmentVariable($name, 'User') -ne $value) {
        [Environment]::SetEnvironmentVariable($name, $value, 'User')
        Write-Host "set $name=$value"
    }
    Set-Item "env:$name" $value
}

$Doom      = Join-Path $env:USERPROFILE '.config\emacs'
$DoomDir   = Join-Path $env:USERPROFILE '.config\doom'
$EmacsBin  = Join-Path $env:USERPROFILE 'scoop\apps\emacs\current\bin'

# ---------------------------------------------------------------------------
Step 'Environment: HOME, and where emacsclient finds the daemon'
# Without HOME, Emacs treats AppData\Roaming as home.  Doom keeps its server
# file in ~/.config/emacs/server/, so tell emacsclient where it is.
Set-UserEnv 'HOME' $env:USERPROFILE
Set-UserEnv 'EMACS_SERVER_FILE' (Join-Path $Doom 'server\server')

# ---------------------------------------------------------------------------
Step 'git speed-ups for magit (Windows process start-up is slow)'
git config --global core.preloadindex true
git config --global core.fscache true
git config --global core.untrackedCache true
git config --global gc.auto 256

# ---------------------------------------------------------------------------
Step 'Claude Code: native installer instead of Chocolatey'
# Only claude-code: Chocolatey's `claude' package is the Claude desktop app.
if (Test-Path 'C:\ProgramData\chocolatey\lib\claude-code') {
    Write-Host 'Removing Chocolatey claude-code (admin prompt follows).'
    gsudo choco uninstall claude-code -y
}
$claudeBin = Join-Path $env:USERPROFILE '.local\bin'
$claude = Join-Path $claudeBin 'claude.exe'
if (-not (Test-Path $claude)) {
    # Anthropic's official Windows installer; it keeps claude up to date.
    Invoke-RestMethod https://claude.ai/install.ps1 | Invoke-Expression
}
# The native install lives in ~/.local/bin; make sure that's on PATH.
$userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
if (($userPath -split ';') -notcontains $claudeBin) {
    [Environment]::SetEnvironmentVariable('Path', "$claudeBin;$userPath", 'User')
}
if (($env:Path -split ';') -notcontains $claudeBin) { $env:Path = "$claudeBin;$env:Path" }
& $claude --version

# ---------------------------------------------------------------------------
Step 'Tools from scoop (language servers, SQL clients, fonts)'
if (-not (scoop bucket list | Select-String -Quiet 'nerd-fonts')) { scoop bucket add nerd-fonts }
foreach ($app in 'lua-language-server', 'rust-analyzer', 'sqlite', 'postgresql',
                 'mariadb', 'JetBrains-Mono', 'NerdFontsSymbolsOnly', 'zig') {
    if (-not (scoop list $app 6>$null | Select-String -Quiet $app)) { scoop install $app }
}

Step 'Language servers (gopls, TypeScript, C#)'
if (-not (Have gopls)) { go install golang.org/x/tools/gopls@latest }
if (-not (Have typescript-language-server)) { npm install -g typescript typescript-language-server }
# csharp-ls 0.29+ needs .NET 11; stay on 0.28.0 for the .NET 10 SDK.
if (-not (Have csharp-ls)) { dotnet tool install --global csharp-ls --version 0.28.0 }

# ---------------------------------------------------------------------------
Step 'Doom Emacs'
if (-not (Test-Path $Doom)) {
    git clone --depth 1 https://github.com/doomemacs/core $Doom
}
# `doom' must be on PATH: on Windows Doom re-launches itself by name between
# steps (install hands over to sync), and stalls if it can't find itself.
$doomBin = Join-Path $Doom 'bin'
$userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
if (($userPath -split ';') -notcontains $doomBin) {
    [Environment]::SetEnvironmentVariable('Path', "$userPath;$doomBin", 'User')
}
if (($env:Path -split ';') -notcontains $doomBin) { $env:Path += ";$doomBin" }
# -! accepts doom's prompts, which it otherwise waits on forever.
& "$doomBin\doom.ps1" -! sync

# ---------------------------------------------------------------------------
Step 'Emacs daemon at login, emacsclient everywhere'
$shell = New-Object -ComObject WScript.Shell
$startup = [Environment]::GetFolderPath('Startup')
$lnk = $shell.CreateShortcut((Join-Path $startup 'Emacs Daemon.lnk'))
$lnk.TargetPath = Join-Path $EmacsBin 'runemacs.exe'
$lnk.Arguments = '--daemon'
$lnk.WorkingDirectory = $env:USERPROFILE
$lnk.Save()
Write-Host "Startup: Emacs Daemon -> runemacs --daemon"
# Scoop already made 'Emacs Client' in the Start Menu (emacsclientw -c -n -a ""),
# which Raycast finds.  It opens a frame on the daemon, starting one if needed.

# 'Emacs Everywhere' in the Start Menu: edit the text field of whatever app
# has focus in an Emacs popup (C-c C-c pastes it back).  Give it a hotkey in
# Raycast.  It runs in the background, so it doesn't steal focus from the app.
$programs = [Environment]::GetFolderPath('Programs')
$lnk = $shell.CreateShortcut((Join-Path $programs 'Emacs Everywhere.lnk'))
$lnk.TargetPath = Join-Path $EmacsBin 'emacsclientw.exe'
$lnk.Arguments = "-a `"`" -f `"$(Join-Path $Doom 'server\server')`" --eval `"(emacs-everywhere)`""
$lnk.WorkingDirectory = $env:USERPROFILE
$lnk.WindowStyle = 7   # minimized: no flash of a console
$lnk.Save()
Write-Host "Start Menu: Emacs Everywhere"

# PowerShell: `emacs [files]` opens them in the daemon (reusing a frame).
$marker = '# >>> doom emacsclient >>>'
if (-not (Select-String -Quiet -SimpleMatch $marker $PROFILE -ErrorAction SilentlyContinue)) {
    Add-Content $PROFILE @"

$marker
# emacs / e: open files in the running Emacs daemon (starts one if needed).
function emacs { & '$EmacsBin\emacsclientw.exe' -n -r -a '' @args }
Set-Alias e emacs
# The real binary, for doom and anything that needs a standalone Emacs.
function emacs-standalone { & '$EmacsBin\runemacs.exe' @args }
# Restart the daemon after changing init.el / packages.el (and doom sync).
function emacs-restart {
    & '$EmacsBin\emacsclient.exe' -e '(kill-emacs)' 2>`$null
    Start-Sleep 1
    & '$EmacsBin\runemacs.exe' --daemon
}
# <<< doom emacsclient <<<
"@
    Write-Host "Added emacs / e / emacs-restart to $PROFILE"
}

Write-Host @"

Done.  Next:
  1. Open a new terminal (so HOME and the profile functions load).
  2. Run 'claude' once and log in, if you haven't.
  3. Start the daemon now (it starts by itself from the next login):
       emacs-restart
  4. Open Emacs: 'e' in a terminal, or 'Emacs Client' from Raycast.
  5. First Claude session (SPC j o) compiles ghostel's module with Zig: answer y.
"@
