#Requires -Version 7.4
#Requires -PSEdition Core
# 20_aliases.ps1 — aliases and small helper functions. Modern-CLI replacements
# are guarded so they only shadow the builtin when the tool is installed.

# --- modern replacements ---
function Test-ListingTool([string]$Name) {
    $tool = Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue
    if (-not $tool) { return $false }
    try {
        $ErrorActionPreference = 'Stop'
        & $tool.Source --version *> $null
        return $LASTEXITCODE -eq 0
    } catch {
        Write-Verbose "Keeping the built-in command: $($_.Exception.Message)"
        return $false
    }
}
if (Test-ListingTool eza) {
    Set-Variable DotfilesManagedLs -Scope Global -Value $true
    # With redirected stdin, eza needs an explicit directory for a bare listing.
    function global:Invoke-DotfilesListing([string[]]$Options, [object[]]$Arguments) {
        if (!$Arguments.Count) { $Arguments = @('.') }
        eza --icons=always @Options @Arguments
    }
    function global:ll { Invoke-DotfilesListing @('-l', '--git') $args }
    function global:la { Invoke-DotfilesListing @('-la', '--git') $args }
    function global:lt { Invoke-DotfilesListing @('--tree', '--level=2') $args }
    Remove-Item Alias:ls -ErrorAction SilentlyContinue
    function global:ls { Invoke-DotfilesListing @() $args }
} elseif (Get-Variable DotfilesManagedLs -Scope Global -ErrorAction SilentlyContinue) {
    Remove-Variable DotfilesManagedLs -Scope Global
    Set-Alias -Name ls -Value Get-ChildItem -Scope Global
}
if (Test-ListingTool bat) {
    Set-Variable DotfilesManagedCat -Scope Global -Value $true
    Remove-Item Alias:cat -ErrorAction SilentlyContinue
    function global:cat { bat @args }
    if (-not $env:BAT_THEME) { $env:BAT_THEME = 'ansi' }
} elseif (Get-Variable DotfilesManagedCat -Scope Global -ErrorAction SilentlyContinue) {
    Remove-Variable DotfilesManagedCat -Scope Global
    Set-Alias -Name cat -Value Get-Content -Scope Global
}
if (Get-Command nvim -ErrorAction SilentlyContinue) {
    Set-Alias -Name vim -Value nvim -Scope Global
    Set-Alias -Name vi  -Value nvim -Scope Global
}
if (Get-Command lazygit -ErrorAction SilentlyContinue) {
    Set-Alias -Name lg -Value lazygit -Scope Global
}

# Microsoft-managed machines may already reserve `dev` for the unrelated
# DevTool. Keep that PATH-selected command intact and expose our repository/task
# CLI under its package name instead.
$devCliExe = Join-Path $HOME '.local\bin\dev-cli.exe'
if (Test-Path -LiteralPath $devCliExe) {
    Set-Alias -Name dev-cli -Value $devCliExe -Scope Global
}

# --- unix muscle-memory ---
# `which foo` — resolve a command like the unix tool. pwsh's native equivalent
# is Get-Command (alias gcm); this prints just the path for executables and a
# short description for aliases / functions / cmdlets.
function global:which {
    param([Parameter(Mandatory, ValueFromRemainingArguments)][string[]]$Name)
    foreach ($n in $Name) {
        $c = Get-Command $n -ErrorAction SilentlyContinue
        if (-not $c) { Write-Error "which: $n not found"; continue }
        switch ($c.CommandType) {
            'Application' { $c.Source }
            'Alias'       { '{0}: aliased to {1}' -f $n, $c.Definition }
            default       { '{0}: {1}' -f $n, $c.CommandType }
        }
    }
}

# unix / mac command names → Windows equivalents (muscle memory)
function global:ifconfig { ipconfig @args }
function global:open { Invoke-Item @args }          # open a file/dir in its default app
function global:pbcopy { $input | Set-Clipboard }   # pipe into it: some-cmd | pbcopy
function global:pbpaste { Get-Clipboard }
function global:reboot { Restart-Computer @args }   # unix `reboot`; add -Force to skip prompts
function global:touch {
    param([Parameter(Mandatory, ValueFromRemainingArguments)][string[]]$Path)
    foreach ($p in $Path) {
        if (Test-Path -LiteralPath $p) { (Get-Item -LiteralPath $p).LastWriteTime = Get-Date }
        else { New-Item -ItemType File -Path $p -Force | Out-Null }
    }
}

# --- git shortcuts live in 21_git.ps1 (full oh-my-zsh git-plugin port) ---

# --- shell / dotfiles management ---
# reload the current session's profile
function global:reload { . $PROFILE }
# jump to the chezmoi source dir
function global:chezmoi-cd {
    try {
        $ErrorActionPreference = 'Stop'
        $exe = Get-Command chezmoi -CommandType Application
        $source = @(& $exe.Source source-path)
        if ($LASTEXITCODE -or $source.Count -ne 1 -or
            -not [IO.Path]::IsPathFullyQualified($source[0]) -or
            -not (Test-Path -LiteralPath $source[0] -PathType Container)) {
            throw 'chezmoi did not return a usable source directory.'
        }
        Set-Location -LiteralPath $source[0]
    } catch {
        Write-Warning "chezmoi-cd: $($_.Exception.Message)"
    }
}
# chezmoi apply / update, then reload (twins of the unix `cas` / `cau`)
# cau uses --init so newly-added prompts get asked on pull (noop if none added).
function global:cas { chezmoi apply @args; . $PROFILE }
function global:cau { chezmoi update --init @args; . $PROFILE }

# --- run-for: time-box an external command (e.g. `run-for 5 ping example.com`) ---
function global:run-for {
    param(
        [Parameter(Mandatory)][int]$Seconds,
        [Parameter(Mandatory, ValueFromRemainingArguments)][string[]]$Command
    )
    $rest = if ($Command.Count -gt 1) { $Command[1..($Command.Count - 1)] } else { @() }
    $p = Start-Process -FilePath $Command[0] -ArgumentList $rest -PassThru -NoNewWindow
    if (-not $p.WaitForExit($Seconds * 1000)) {
        $p.Kill()
        Write-Warning "run-for: timed out after ${Seconds}s"
    }
}
