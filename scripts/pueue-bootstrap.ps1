#Requires -Version 7.4
#Requires -PSEdition Core
# pueue-bootstrap.ps1 — make the pueue client usable without a manual daemon
# terminal. Included into both the package installer and the PowerShell profile.

function Test-PueueExecutable {
    param([Parameter(Mandatory)][string]$Path)

    $stream = $reader = $null
    try {
        $file = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
        if ($file -isnot [IO.FileInfo] -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            return $false
        }
        for ($dir = $file.Directory; $dir; $dir = $dir.Parent) {
            if ($dir.Attributes -band [IO.FileAttributes]::ReparsePoint) { return $false }
        }
        # Inspect the image without running a candidate to learn its version.
        $stream = $file.OpenRead()
        $reader = [System.Reflection.PortableExecutable.PEReader]::new($stream)
        return ($reader.PEHeaders.IsExe -and -not $reader.PEHeaders.IsDll -and -not $reader.HasMetadata)
    } catch {
        return $false
    } finally {
        if ($reader) { $reader.Dispose() }
        if ($stream) { $stream.Dispose() }
    }
}

function Resolve-PueueCommand {
    param([Parameter(Mandatory)][ValidateSet('pueue', 'pueued')][string]$Name)

    # An elevated profile or apply must not even run a PATH client for status.
    $programFiles = [Environment]::GetFolderPath('ProgramFiles')
    if ($programFiles) {
        $machine = Join-Path $programFiles 'Pueue'
        if ((Test-PueueExecutable (Join-Path $machine 'pueue.exe')) -and
            (Test-PueueExecutable (Join-Path $machine 'pueued.exe'))) {
            return Join-Path $machine "$Name.exe"
        }
    }
    if ($false -ne (Test-PueueAdministrator)) { return $null }

    # Only a complete, adjacent pair qualifies for per-user daemon mode.
    foreach ($command in Get-Command pueue.exe -All -CommandType Application -ErrorAction SilentlyContinue) {
        $client = $command.Source
        if (-not [IO.Path]::IsPathFullyQualified($client) -or [IO.Path]::GetFileName($client) -ne 'pueue.exe') { continue }
        if ($client -match '[\\/](scoop|shims|apps[\\/]pueue)[\\/]') { continue }
        $directory = [IO.Path]::GetDirectoryName($client)
        if ((Test-PueueExecutable $client) -and (Test-PueueExecutable (Join-Path $directory 'pueued.exe'))) {
            return Join-Path $directory "$Name.exe"
        }
    }
    return $null
}

function Test-PueueAdministrator {
    if (-not $IsWindows) { return $false }
    try {
        $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
        $principal = [Security.Principal.WindowsPrincipal]$identity
        return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch {
        return $null
    }
}

function Invoke-PueuedService {
    param([string]$DaemonPath, [ValidateSet('install', 'start')][string]$Action, [switch]$Quiet)

    if ($Quiet) { & $DaemonPath service $Action *> $null }
    else { & $DaemonPath service $Action 2>&1 | Out-Host }
    return $LASTEXITCODE
}

function Test-PueuedReady {
    param(
        [AllowNull()][string]$ClientPath,
        [int]$TimeoutMilliseconds = 500
    )

    if (-not $ClientPath) { $ClientPath = Resolve-PueueCommand -Name pueue }
    if (-not $ClientPath) { return $false }
    $process = $null
    try {
        $process = Start-Process -FilePath $ClientPath -ArgumentList 'status' -WindowStyle Hidden -PassThru
        if (-not $process.WaitForExit([Math]::Max(1, $TimeoutMilliseconds))) {
            try { $process.Kill($true) } catch { $null = $_ }
            return $false
        }
        return ($process.ExitCode -eq 0)
    } catch {
        return $false
    } finally {
        if ($process) { $process.Dispose() }
    }
}

function Wait-PueuedReady {
    param(
        [Parameter(Mandatory)][string]$ClientPath,
        [int]$TimeoutMilliseconds = 3000
    )

    $timeout = [Math]::Max(1, $TimeoutMilliseconds)
    $clock = [System.Diagnostics.Stopwatch]::StartNew()
    while ($clock.ElapsedMilliseconds -lt $timeout) {
        $remaining = $timeout - [int]$clock.ElapsedMilliseconds
        if (Test-PueuedReady -ClientPath $ClientPath -TimeoutMilliseconds ([Math]::Min(500, $remaining))) {
            return $true
        }
        $remaining = $timeout - [int]$clock.ElapsedMilliseconds
        if ($remaining -le 0) { break }
        Start-Sleep -Milliseconds ([Math]::Min(100, $remaining))
    }
    return (Test-PueuedReady -ClientPath $ClientPath -TimeoutMilliseconds 1)
}

function Start-PueuedIfNeeded {
    [CmdletBinding()]
    param(
        # The package installer opts into Pueue 4's built-in Windows service.
        # A normal shell never changes service state; it only uses daemon mode.
        [switch]$InstallService,
        [switch]$Quiet,
        [int]$ReadyTimeoutMilliseconds = 3000
    )

    $clientPath = Resolve-PueueCommand -Name pueue
    if (-not $clientPath) {
        if (-not $Quiet) { Write-Warning 'Skipping optional Pueue: no usable native pueue.exe / pueued.exe pair.' }
        return $false
    }
    $daemonPath = Join-Path (Split-Path -Parent $clientPath) 'pueued.exe'

    if (Test-PueuedReady -ClientPath $clientPath) {
        if (-not $Quiet) { Write-Host '==> pueued already running' -ForegroundColor Cyan }
        return $true
    }

    if ($InstallService -and (Test-PueueAdministrator)) {
        try {
            $service = Get-Service -Name pueued -ErrorAction SilentlyContinue
            if (-not $service) {
                if (-not $Quiet) { Write-Host '==> pueued: installing built-in Windows service' -ForegroundColor Cyan }
                $installExitCode = Invoke-PueuedService -DaemonPath $daemonPath -Action install -Quiet:$Quiet
                if ($installExitCode -ne 0 -and -not $Quiet) {
                    Write-Warning 'pueued service install failed; falling back to daemon mode'
                }
                $service = Get-Service -Name pueued -ErrorAction SilentlyContinue
            }

            if ($service) {
                # Starting by service name would otherwise run a stale registration.
                $image = [regex]::Escape($daemonPath)
                if ($service.BinaryPathName -notmatch "^`"$image`"(?:\s|$)" -and
                    ($daemonPath -match '\s' -or $service.BinaryPathName -notmatch "^$image(?:\s|$)")) {
                    if (-not $Quiet) { Write-Warning 'Existing pueued service does not point to the selected daemon; leaving it unchanged.' }
                    return $false
                }
                if (-not $Quiet) { Write-Host '==> pueued: starting Windows service' -ForegroundColor Cyan }
                $serviceStartExitCode = Invoke-PueuedService -DaemonPath $daemonPath -Action start -Quiet:$Quiet
                if ($serviceStartExitCode -ne 0) {
                    if (-not $Quiet) { Write-Warning 'pueued service start failed; falling back to daemon mode' }
                } elseif (Wait-PueuedReady -ClientPath $clientPath -TimeoutMilliseconds $ReadyTimeoutMilliseconds) {
                    return $true
                } else {
                    if (-not $Quiet) { Write-Warning 'pueued service started but did not become ready' }
                    return $false
                }
            }
        } catch {
            if (-not $Quiet) { Write-Warning "pueued service setup failed; falling back to daemon mode: $_" }
        }
    }

    if (-not $Quiet) { Write-Host '==> pueued: starting detached daemon' -ForegroundColor Cyan }
    try {
        # Pueue's daemonized child inherits stdio. PowerShell native redirection
        # therefore waits forever for pipe EOF even after the launcher exits.
        Start-Process -FilePath $daemonPath -ArgumentList '--daemonize' -WindowStyle Hidden
    } catch {
        if (-not $Quiet) { Write-Warning "pueued --daemonize failed: $_" }
        return $false
    }

    $ready = Wait-PueuedReady -ClientPath $clientPath -TimeoutMilliseconds $ReadyTimeoutMilliseconds
    if (-not $ready -and -not $Quiet) { Write-Warning 'pueued started but did not become ready' }
    return $ready
}
