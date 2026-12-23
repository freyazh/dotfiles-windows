#Requires -Version 7.4
#Requires -PSEdition Core
[CmdletBinding(SupportsShouldProcess)]
param([string[]]$Install = @())

. "$PSScriptRoot\windows-path-precedence.ps1"
. "$PSScriptRoot\winget-tools.ps1"

$originalPath = $env:PATH
try {
    Set-WindowsPathPrecedence
    $roots = @($env:SCOOP, "$HOME\scoop", $env:SCOOP_GLOBAL, "$env:ProgramData\scoop") |
        Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Container) } | Select-Object -Unique
    $names = @('git', 'pwsh', 'chezmoi', 'uv', '7zip')
    foreach ($root in $roots) {
        $apps = Join-Path $root 'apps'
        if (Test-Path -LiteralPath $apps) {
            $names += Get-ChildItem -LiteralPath $apps -Directory -ErrorAction Stop |
                Where-Object Name -NE 'scoop' | Select-Object -ExpandProperty Name
        }
        $persist = Join-Path $root 'persist'
        if (Test-Path -LiteralPath $persist) { Write-Warning "Preserve data and settings in $persist" }
    }
    $names = @($names | Sort-Object -Unique)
    foreach ($name in $Install) {
        if ($name -notin $names -or -not $script:ToolIds[$name]) { throw "Not a mapped migration candidate: $name" }
    }
    foreach ($name in $names) {
        $id = $script:ToolIds[$name]
        $exe = Get-ToolCommandName $name
        $disabled = $name -eq 'fzf' -and $env:DOTFILES_DISABLE_FZF -match '^(1|true|yes|on)$'
        if (-not $disabled -and $name -in $Install -and $PSCmdlet.ShouldProcess($id, 'Install missing WinGet package')) {
            Install-WinGetTool -Name $name
        }
        $path = if ($id -and $exe -and -not $disabled) {
            (Get-Command "$exe.exe" -CommandType Application -ErrorAction SilentlyContinue).Source
        }
        $status = if ($disabled) { 'Disabled' } elseif (-not $id) { 'Needs IT source' }
                  elseif ($path) { 'Found; verify execution' } elseif (-not $exe) { 'Check installed apps' }
                  else { 'Missing' }
        [pscustomobject]@{ Tool = $name; Package = $id; Status = $status; Path = $path }
    }
} finally {
    $env:PATH = $originalPath
}
