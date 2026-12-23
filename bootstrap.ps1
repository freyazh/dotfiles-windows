#Requires -Version 5.1
<#
.SYNOPSIS
    Bootstrap a fresh Windows machine with these dotfiles.

.DESCRIPTION
    Uses winget (App Installer) to install missing Git, 7-Zip, PowerShell 7,
    chezmoi and uv without upgrading existing tools, then runs `chezmoi init
    --apply` against this repo. Safe to re-run.
    Works from Windows PowerShell 5.1 or pwsh 7. Chezmoi runs the repo's .ps1
    scripts via pwsh regardless (see [interpreters.ps1] in .chezmoi.toml.tmpl).

    Behind the GFW: keep a VPN on for this step. Some packages download
    from GitHub releases, which the `useChineseMirror` option does NOT cover
    (that only redirects pip/npm/cargo/go/node at runtime).

.EXAMPLE
    # From a fresh Windows PowerShell / pwsh session:
    irm https://raw.githubusercontent.com/freyazh/dotfiles-windows/main/bootstrap.ps1 | iex

.EXAMPLE
    # Local testing against a checked-out copy:
    ./bootstrap.ps1 -Source .

.EXAMPLE
    # Unattended minimal bootstrap from a checked-out copy:
    ./bootstrap.ps1 -NonInteractive -Role minimal -Name 'Ada Lovelace' -Email 'ada@example.com'
#>
[CmdletBinding()]
param(
    # Remote repo (default): chezmoi shorthand or full URL.
    [string]$Repo = 'freyazh/dotfiles-windows',
    [string]$Branch = 'main',
    # Local source dir; when set, overrides -Repo (for testing an unpushed tree).
    [string]$Source,
    # A valid initializer is required for no-arg Invoke-Expression; defaulted
    # parameters are not added to $PSBoundParameters, so this does not preseed
    # or otherwise change the interactive path.
    [ValidateSet('workstation', 'minimal')]
    [string]$Role = 'workstation',
    [switch]$NonInteractive,
    [string]$Name,
    [string]$Email
)

function Info($m) { Write-Host "==> $m" -ForegroundColor Cyan }
function Ok($m)   { Write-Host "==> $m" -ForegroundColor Green }

function Test-BootstrapEmail {
    param([string]$Value)

    if ([string]::IsNullOrWhiteSpace($Value) -or $Value -ne $Value.Trim()) { return $false }
    if ($Value -notmatch '^[^@\s]+@[^@\s]+$') { return $false }

    try {
        $address = New-Object System.Net.Mail.MailAddress($Value)
        return $address.Address -eq $Value
    } catch {
        return $false
    }
}

function Assert-BootstrapParameters {
    param(
        [System.Collections.IDictionary]$BoundParameters,
        [switch]$NonInteractive,
        [string]$Role,
        [string]$Name,
        [string]$Email
    )

    $hasUnattendedValues = $BoundParameters.ContainsKey('Role') -or
                           $BoundParameters.ContainsKey('Name') -or
                           $BoundParameters.ContainsKey('Email')
    if (-not $NonInteractive) {
        if ($hasUnattendedValues) {
            throw '-Role, -Name, and -Email are only valid with -NonInteractive.'
        }
        return
    }

    if (-not $BoundParameters.ContainsKey('Role') -or $Role -ne 'minimal') {
        throw '-NonInteractive requires an explicit -Role minimal.'
    }
    if (-not $BoundParameters.ContainsKey('Name') -or [string]::IsNullOrWhiteSpace($Name)) {
        throw '-NonInteractive requires a nonblank -Name.'
    }
    if (-not $BoundParameters.ContainsKey('Email') -or -not (Test-BootstrapEmail $Email)) {
        throw '-NonInteractive requires a valid -Email address.'
    }
}

function Resolve-BootstrapCommand {
    param([Parameter(Mandatory)][string]$CommandName)

    $command = Get-Command $CommandName -CommandType Application -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if (-not $command) { return $null }
    if ($command.PSObject.Properties['Path'] -and $command.Path) { return [string]$command.Path }
    if ($command.Source) { return [string]$command.Source }
    return $null
}

function Get-UnattendedChezmoiConfigCandidates {
    $candidates = @()
    if ($env:CHEZMOI_CONFIG_FILE) { $candidates += $env:CHEZMOI_CONFIG_FILE }

    $configRoots = @()
    if ($env:XDG_CONFIG_HOME) { $configRoots += (Join-Path $env:XDG_CONFIG_HOME 'chezmoi') }
    if ($env:USERPROFILE) { $configRoots += (Join-Path $env:USERPROFILE '.config\chezmoi') }
    foreach ($root in $configRoots) {
        foreach ($extension in 'json', 'jsonc', 'toml', 'yaml', 'yml') {
            $candidates += (Join-Path $root "chezmoi.$extension")
        }
    }

    $seen = @{}
    foreach ($candidate in $candidates) {
        if ($candidate -and -not $seen.ContainsKey($candidate)) {
            $seen[$candidate] = $true
            $candidate
        }
    }
}

function Get-ChezmoiSourcePath {
    param([Parameter(Mandatory)][string]$ChezmoiPath)

    try {
        $global:LASTEXITCODE = $null
        $sourceOutput = @(& $ChezmoiPath source-path 2>$null)
        if ($null -eq $LASTEXITCODE -or $LASTEXITCODE -ne 0 -or $sourceOutput.Count -eq 0) {
            return $null
        }
        [string]($sourceOutput | Select-Object -Last 1)
    } catch {
        return $null
    }
}

function Assert-UnattendedFreshState {
    param([switch]$NonInteractive)

    if (-not $NonInteractive) { return }

    foreach ($configPath in @(Get-UnattendedChezmoiConfigCandidates)) {
        if (Test-Path -LiteralPath $configPath -PathType Leaf) {
            throw "Unattended minimal bootstrap requires fresh chezmoi state; existing config found at '$configPath'. Use interactive chezmoi init or edit the existing chezmoi data/config instead."
        }
    }

    $chezmoiPath = Resolve-BootstrapCommand chezmoi
    if (-not $chezmoiPath) { return }
    $sourcePath = Get-ChezmoiSourcePath -ChezmoiPath $chezmoiPath
    if ($sourcePath -and (Test-Path -LiteralPath $sourcePath -PathType Container)) {
        throw "Unattended minimal bootstrap requires fresh chezmoi state; existing source found at '$sourcePath'. Use interactive chezmoi init or edit the existing chezmoi data/config instead."
    }
}

function Resolve-BootstrapWinget {
    $path = Resolve-BootstrapCommand winget
    if ($path) { return $path }
    if ($env:LOCALAPPDATA) {
        $aliasPath = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\winget.exe'
        if (Test-Path -LiteralPath $aliasPath -PathType Leaf) { return $aliasPath }
    }
    throw 'winget not found. Install or update App Installer, enable its winget.exe app execution alias, and retry.'
}

function Invoke-BootstrapWinget {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Id)

    Info "Installing $Id"
    $global:LASTEXITCODE = $null
    & $Path install --id $Id --exact --source winget --no-upgrade --silent `
        --accept-source-agreements --accept-package-agreements --disable-interactivity | Out-Host
    if ($null -eq $LASTEXITCODE -or $LASTEXITCODE -ne 0) {
        throw "winget install $Id failed (exit $LASTEXITCODE)."
    }
}

function Install-BaselineTools {
    $packages = [ordered]@{
        git = 'Git.Git'
        '7z' = '7zip.7zip'
        pwsh = 'Microsoft.PowerShell'
        chezmoi = 'twpayne.chezmoi'
        uv = 'astral-sh.uv'
    }
    $winget = $null
    foreach ($tool in $packages.Keys) {
        if (Test-BaselineCommand $tool) { continue }
        if (-not $winget) { $winget = Resolve-BootstrapWinget }
        Invoke-BootstrapWinget -Path $winget -Id $packages[$tool]
        Update-BootstrapPath
        if (-not (Test-BaselineCommand $tool)) {
            throw "$tool not found on PATH after installing $($packages[$tool]). Open a new terminal and retry bootstrap."
        }
    }
}

function Test-BaselineCommand {
    param([Parameter(Mandatory)][string]$CommandName)

    if (Resolve-BootstrapCommand $CommandName) { return $true }
    # The 7-Zip installer does not normally put 7z.exe on PATH.
    if ($CommandName -eq '7z') {
        foreach ($root in $env:ProgramW6432, $env:ProgramFiles, ${env:ProgramFiles(x86)}) {
            if ($root -and (Test-Path -LiteralPath "$root\7-Zip\7z.exe" -PathType Leaf)) {
                $env:PATH = Merge-BootstrapPath -PathValues @($env:PATH, "$root\7-Zip")
                return [bool](Resolve-BootstrapCommand 7z)
            }
        }
    }
    return $false
}

function ConvertTo-BootstrapPathEntries {
    param([AllowNull()][string[]]$PathValues)

    # Match whole directories, including direct app bins as well as shims.
    $roots = @(
        "$HOME\scoop"
        if ($env:USERPROFILE) { "$env:USERPROFILE\scoop" }
        if ($env:ProgramData) { "$env:ProgramData\scoop" }
        $env:SCOOP
        $env:SCOOP_GLOBAL
    )
    $excluded = foreach ($root in $roots) {
        if (-not [string]::IsNullOrWhiteSpace($root)) {
            [Environment]::ExpandEnvironmentVariables($root).Trim().Trim('"').Replace('/', '\').TrimEnd('\') + '\'
        }
    }
    $seen = [System.Collections.Generic.HashSet[string]]::new(
        [System.StringComparer]::OrdinalIgnoreCase
    )
    foreach ($value in $PathValues) {
        $expandedValue = [Environment]::ExpandEnvironmentVariables([string]$value)
        :entries foreach ($entry in ($expandedValue -split ';')) {
            $candidate = $entry.Trim()
            $key = $candidate.Trim('"').Replace('/', '\').TrimEnd('\') + '\'
            foreach ($prefix in $excluded) {
                if ($key.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) { continue entries }
            }
            if ($candidate -and $seen.Add($candidate)) {
                $candidate
            }
        }
    }
}

function Merge-BootstrapPath {
    param([AllowNull()][string[]]$PathValues)
    @(ConvertTo-BootstrapPathEntries -PathValues $PathValues) -join ';'
}

function Get-PersistedBootstrapPath {
    param([ValidateSet('Machine', 'User')][string]$Scope)
    [System.Environment]::GetEnvironmentVariable('Path', $Scope)
}

function Update-BootstrapPath {
    # Keep this self-contained mirror aligned with
    # scripts/windows-path-precedence.ps1: process-only/portable entries first,
    # persisted User entries next in stored order, and Machine entries last.
    $processEntries = @(ConvertTo-BootstrapPathEntries -PathValues $env:PATH)
    $userEntries = @(ConvertTo-BootstrapPathEntries -PathValues (
        Get-PersistedBootstrapPath -Scope User
    ))
    $machineEntries = @(ConvertTo-BootstrapPathEntries -PathValues (
        Get-PersistedBootstrapPath -Scope Machine
    ))

    $persisted = [System.Collections.Generic.HashSet[string]]::new(
        [System.StringComparer]::OrdinalIgnoreCase
    )
    foreach ($entry in @($userEntries) + @($machineEntries)) {
        $null = $persisted.Add($entry)
    }
    $processOnlyEntries = @($processEntries | Where-Object {
        -not $persisted.Contains($_)
    })

    $env:PATH = Merge-BootstrapPath -PathValues @(
        $processOnlyEntries -join ';'
        $userEntries -join ';'
        $machineEntries -join ';'
    )
}

function Invoke-PwshProbeProcess {
    param([Parameter(Mandatory)][string]$Path)

    $probeCommand = @'
$payload = [ordered]@{
    PSEdition = [string]$PSVersionTable.PSEdition
    Major = [int]$PSVersionTable.PSVersion.Major
    Version = $PSVersionTable.PSVersion.ToString()
}
[Console]::Out.WriteLine('__DOTFILES_BOOTSTRAP_PWSH__' + ($payload | ConvertTo-Json -Compress))
'@

    try {
        $output = @(& $Path -NoProfile -NonInteractive -Command $probeCommand 2>&1)
        $exitCode = if ($null -eq $LASTEXITCODE) { 0 } else { [int]$LASTEXITCODE }
    } catch {
        throw "PowerShell candidate '$Path' could not be launched: $($_.Exception.Message)"
    }

    [pscustomobject]@{
        ExitCode = $exitCode
        Output = $output
    }
}

function Get-PwshRuntime {
    param([Parameter(Mandatory)][string]$Path)

    $probe = Invoke-PwshProbeProcess -Path $Path
    if ($probe.ExitCode -ne 0) {
        throw "PowerShell candidate '$Path' exited with code $($probe.ExitCode)."
    }

    $marker = '__DOTFILES_BOOTSTRAP_PWSH__'
    $markedLine = @($probe.Output | ForEach-Object { [string]$_ } |
        Where-Object { $_.StartsWith($marker) } | Select-Object -Last 1)
    if ($markedLine.Count -ne 1) {
        throw "PowerShell candidate '$Path' returned no valid version probe result."
    }

    try {
        $data = $markedLine[0].Substring($marker.Length) | ConvertFrom-Json -ErrorAction Stop
    } catch {
        throw "PowerShell candidate '$Path' returned an invalid version probe result."
    }

    $major = 0
    if (-not [int]::TryParse([string]$data.Major, [ref]$major) -or
        [string]::IsNullOrWhiteSpace([string]$data.Version) -or
        [string]::IsNullOrWhiteSpace([string]$data.PSEdition)) {
        throw "PowerShell candidate '$Path' returned an incomplete version probe result."
    }
    if ([string]$data.PSEdition -ne 'Core') {
        throw "PowerShell candidate '$Path' is PSEdition '$($data.PSEdition)'; Core is required."
    }
    $runtimeVersion = $null
    # Compare the full version, not just Major: modern scripts depend on the
    # .NET 8 / native-argument baseline. This probe itself remains 5.1-compatible.
    $numericVersion = ([string]$data.Version -split '[-+]', 2)[0]
    if (-not [version]::TryParse($numericVersion, [ref]$runtimeVersion)) {
        throw "PowerShell candidate '$Path' returned an invalid version '$($data.Version)'."
    }
    if ($runtimeVersion -lt [version]'7.4') {
        throw "PowerShell candidate '$Path' is version '$($data.Version)'; version 7.4 or newer is required. Upgrade the owning installation, open a new terminal, then retry bootstrap."
    }

    [pscustomobject]@{
        Path = $Path
        PSEdition = [string]$data.PSEdition
        Major = $major
        Version = [string]$data.Version
    }
}

function Get-RequiredPwshRuntime {
    $pwshPath = Resolve-BootstrapCommand pwsh
    if (-not $pwshPath) {
        throw 'pwsh not found on PATH after install. Open a new terminal and re-run bootstrap.'
    }
    Get-PwshRuntime -Path $pwshPath
}

function Invoke-ChezmoiCommand {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string[]]$ArgumentList
    )

    & $Path @ArgumentList
    $exitCode = if ($null -eq $LASTEXITCODE) { 0 } else { [int]$LASTEXITCODE }
    if ($exitCode -ne 0) {
        throw "chezmoi $($ArgumentList[0]) failed (exit $exitCode)."
    }
}

function Test-ChezmoiSourceRepo {
    param([Parameter(Mandatory)][string]$Path)

    $sourcePath = Get-ChezmoiSourcePath -ChezmoiPath $Path
    return [bool]($sourcePath -and (Test-Path -LiteralPath (Join-Path $sourcePath '.git')))
}

function Get-UnattendedChezmoiArguments {
    param(
        [Parameter(Mandatory)][ValidateSet('workstation', 'minimal')][string]$Role,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$Email
    )

    @(
        '--no-tty'
        '--promptDefaults'
        '--promptChoice'
        "Role: workstation (full desktop) or minimal (shell only)=$Role"
        '--promptString'
        "Your full name (git)=$Name"
        '--promptString'
        "Your git email=$Email"
    )
}

function Invoke-ChezmoiSetup {
    param(
        [Parameter(Mandatory)][string]$ChezmoiPath,
        [string]$Repo = 'freyazh/dotfiles-windows',
        [string]$Branch = 'main',
        [string]$Source,
        [ValidateSet('workstation', 'minimal')][string]$Role,
        [switch]$NonInteractive,
        [string]$Name,
        [string]$Email
    )

    $promptArgs = if ($NonInteractive) {
        @(Get-UnattendedChezmoiArguments -Role $Role -Name $Name -Email $Email)
    } else {
        @()
    }

    if ($Source) {
        $arguments = @('init', '--apply', '--source', $Source) + $promptArgs
        Info "chezmoi init --apply --source $Source"
        Invoke-ChezmoiCommand -Path $ChezmoiPath -ArgumentList $arguments
        return
    }

    if (-not $NonInteractive -and (Test-ChezmoiSourceRepo -Path $ChezmoiPath)) {
        Info 'chezmoi update (git pull + apply)'
        Invoke-ChezmoiCommand -Path $ChezmoiPath -ArgumentList @('update', '--init')
        return
    }

    $arguments = @('init', '--apply', '--branch', $Branch, $Repo) + $promptArgs
    Info "chezmoi init --apply --branch $Branch $Repo"
    Invoke-ChezmoiCommand -Path $ChezmoiPath -ArgumentList $arguments
}

function Invoke-Bootstrap {
    [CmdletBinding()]
    param(
        [string]$Repo = 'freyazh/dotfiles-windows',
        [string]$Branch = 'main',
        [string]$Source,
        [ValidateSet('workstation', 'minimal')]
        [string]$Role = 'workstation',
        [switch]$NonInteractive,
        [string]$Name,
        [string]$Email
    )

    Assert-BootstrapParameters -BoundParameters $PSBoundParameters `
        -NonInteractive:$NonInteractive -Role $Role -Name $Name -Email $Email
    # Normalize before unattended-state probes or installer command resolution.
    Update-BootstrapPath
    Assert-UnattendedFreshState -NonInteractive:$NonInteractive

    $previousErrorActionPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Stop'
    try {
        Info 'Windows dotfiles bootstrap'

        Install-BaselineTools

        $runtime = Get-RequiredPwshRuntime
        Ok "PowerShell $($runtime.Version) ($($runtime.PSEdition)): $($runtime.Path)"

        $chezmoiPath = Resolve-BootstrapCommand chezmoi
        if (-not $chezmoiPath) {
            throw 'chezmoi not found on PATH after install. Open a new terminal and re-run bootstrap.'
        }

        Invoke-ChezmoiSetup -ChezmoiPath $chezmoiPath -Repo $Repo -Branch $Branch -Source $Source `
            -Role $Role -NonInteractive:$NonInteractive -Name $Name -Email $Email

        Ok 'Done. Open a new pwsh session to load the managed profile.'
    } finally {
        $ErrorActionPreference = $previousErrorActionPreference
    }
}

# Dot-sourcing loads testable functions; file execution and the canonical
# `irm .../bootstrap.ps1 | iex` path still run the bootstrap with no arguments.
if ($MyInvocation.InvocationName -ne '.') {
    Invoke-Bootstrap @PSBoundParameters
}
