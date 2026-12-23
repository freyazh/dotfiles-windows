#Requires -Version 7.4
#Requires -PSEdition Core
# Pester tests for the shared pueue daemon bootstrap and installer regressions.

BeforeAll {
    $RepoRoot = Join-Path $PSScriptRoot '..'
    $Bootstrap = Join-Path $RepoRoot 'scripts' 'pueue-bootstrap.ps1'
    . $Bootstrap
}

Describe 'Pueue image validation' {
    It 'rejects missing files and invalid images without running them or throwing during cleanup' {
        Test-PueueExecutable -Path "$Bootstrap.missing" | Should -BeFalse
        Test-PueueExecutable -Path $Bootstrap | Should -BeFalse
    }
}

Describe 'Native Pueue pair selection' {
    BeforeEach {
        $script:Candidates = @()
        $script:Images = @()
        Mock Get-Command {
            foreach ($path in $script:Candidates) { [pscustomobject]@{ Source = $path } }
        } -ParameterFilter { $Name -eq 'pueue.exe' }
        Mock Test-PueueAdministrator { $false }
        Mock Test-PueueExecutable { $Path -in $script:Images }
        Mock Start-Process {}
        Mock Invoke-PueuedService {}
    }

    It 'skips an absent pair quietly without probing or installing anything' {
        Start-PueuedIfNeeded -Quiet -InstallService *>&1 | Should -BeFalse
        Should -Invoke Start-Process -Times 0 -Exactly
        Should -Invoke Invoke-PueuedService -Times 0 -Exactly
    }

    It 'skips split pairs and chooses both applications from one complete directory' {
        $script:Candidates = @('C:\bin\pueue.exe', 'C:\tools\pueue.exe')
        $script:Images = @('C:\bin\pueue.exe', 'C:\other\pueued.exe')
        Resolve-PueueCommand -Name pueue | Should -BeNullOrEmpty
        $script:Images += @('C:\tools\pueue.exe', 'C:\tools\pueued.exe')
        Resolve-PueueCommand -Name pueue | Should -BeExactly 'C:\tools\pueue.exe'
        Resolve-PueueCommand -Name pueued | Should -BeExactly 'C:\tools\pueued.exe'
    }

    It 'ignores shims, legacy app directories and script wrappers' {
        $script:Candidates = @(
            'C:\custom\shims\pueue.exe', 'C:\custom\apps\pueue\4.0\pueue.exe',
            'C:\scoop\bin\pueue.exe', 'C:\bin\pueue.cmd'
        )
        Mock Test-PueueExecutable { $Path -match '^C:\\(custom|scoop|bin)\\' }
        Resolve-PueueCommand -Name pueue | Should -BeNullOrEmpty
    }

    It 'never probes a PATH shadow as administrator even during profile startup' {
        Mock Test-PueueAdministrator { $true }
        $script:Candidates = @('C:\Users\test\bin\pueue.exe')
        $script:Images = @('C:\Users\test\bin\pueue.exe','C:\Users\test\bin\pueued.exe')
        Start-PueuedIfNeeded -Quiet | Should -BeFalse
        Start-PueuedIfNeeded -Quiet -InstallService | Should -BeFalse
        Should -Invoke Get-Command -Times 0 -Exactly -ParameterFilter { $Name -eq 'pueue.exe' }
        Should -Invoke Start-Process -Times 0 -Exactly
        Should -Invoke Invoke-PueuedService -Times 0 -Exactly
    }

    It 'prefers the machine pair even when PATH has another pair' -Skip:(-not $IsWindows) {
        $machine = Join-Path ([Environment]::GetFolderPath('ProgramFiles')) 'Pueue'
        $script:Candidates = @('C:\tools\pueue.exe')
        Mock Test-PueueExecutable { $true }
        Resolve-PueueCommand -Name pueue | Should -BeExactly (Join-Path $machine 'pueue.exe')
        Should -Invoke Get-Command -Times 0 -Exactly -ParameterFilter { $Name -eq 'pueue.exe' }
    }
}

Describe 'Pueue daemon bootstrap' {
    BeforeEach {
        $script:ClientCalls = 0
        $script:ReadyAfter = 2
        $script:DaemonCalls = [System.Collections.Generic.List[string]]::new()
        Mock Resolve-PueueCommand { 'C:\Program Files\Pueue\pueue.exe' }
        Mock Test-PueueAdministrator { $false }
        Mock Test-PueuedReady {
            $script:ClientCalls++
            return ($script:ClientCalls -ge $script:ReadyAfter)
        }
        Mock Start-Process {}
        Mock Start-Sleep {}
        Mock Invoke-PueuedService {
            $script:DaemonCalls.Add("$DaemonPath service $Action")
            return 0
        }
        Mock Get-Service { $null }
    }

    It 'starts detached daemon mode without waiting on inherited stdio' {
        Start-PueuedIfNeeded -InstallService -Quiet -ReadyTimeoutMilliseconds 100 | Should -BeTrue
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter {
            $FilePath -eq 'C:\Program Files\Pueue\pueued.exe' -and
            $ArgumentList -eq '--daemonize' -and $WindowStyle -eq 'Hidden' -and -not $Wait
        }
        Should -Invoke Get-Service -Times 0 -Exactly
        $script:DaemonCalls | Should -HaveCount 0
    }

    It 'does nothing when the daemon is already ready' {
        $script:ReadyAfter = 1
        Start-PueuedIfNeeded -Quiet -ReadyTimeoutMilliseconds 100 | Should -BeTrue
        Should -Invoke Start-Process -Times 0 -Exactly
        $script:DaemonCalls | Should -HaveCount 0
    }

    It 'installs and starts the matching machine service only when requested' {
        Mock Test-PueueAdministrator { $true }
        Mock Get-Service {
            if ($script:DaemonCalls.Count) {
                [pscustomobject]@{ BinaryPathName = '"C:\Program Files\Pueue\pueued.exe" service run' }
            }
        }
        Start-PueuedIfNeeded -InstallService -Quiet -ReadyTimeoutMilliseconds 100 | Should -BeTrue
        $script:DaemonCalls | Should -Be @(
            'C:\Program Files\Pueue\pueued.exe service install',
            'C:\Program Files\Pueue\pueued.exe service start'
        )
    }

    It 'leaves a mismatched existing service untouched' {
        Mock Test-PueueAdministrator { $true }
        Mock Get-Service { [pscustomobject]@{ BinaryPathName = 'C:\bin\pueued.exe service run' } }
        Start-PueuedIfNeeded -InstallService -Quiet | Should -BeFalse
        Should -Invoke Invoke-PueuedService -Times 0 -Exactly
        Should -Invoke Start-Process -Times 0 -Exactly
    }

    It 'falls back to the resolved daemon when install leaves no service' {
        Mock Test-PueueAdministrator { $true }
        Start-PueuedIfNeeded -InstallService -Quiet -ReadyTimeoutMilliseconds 100 | Should -BeTrue
        $script:DaemonCalls | Should -Be @('C:\Program Files\Pueue\pueued.exe service install')
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter {
            $FilePath -eq 'C:\Program Files\Pueue\pueued.exe' -and $ArgumentList -eq '--daemonize'
        }
        Should -Invoke Test-PueuedReady -Times 2 -Exactly -ParameterFilter {
            $ClientPath -eq 'C:\Program Files\Pueue\pueue.exe'
        }
    }

    It 'does not race a successfully started service with a detached daemon' {
        Mock Test-PueueAdministrator { $true }
        Mock Get-Service { [pscustomobject]@{ BinaryPathName = '"C:\Program Files\Pueue\pueued.exe"' } }
        Mock Wait-PueuedReady { $false }
        Start-PueuedIfNeeded -InstallService -Quiet -ReadyTimeoutMilliseconds 100 | Should -BeFalse
        $script:DaemonCalls | Should -Be @('C:\Program Files\Pueue\pueued.exe service start')
        Should -Invoke Start-Process -Times 0 -Exactly
    }
}

Describe 'Pueue readiness process timeout' {
    BeforeEach {
        $script:Probe = [pscustomobject]@{ ExitCode = 0; Hung = $false; Killed = $false; Disposed = $false }
        $script:Probe | Add-Member ScriptMethod WaitForExit { return -not $this.Hung }
        $script:Probe | Add-Member ScriptMethod Kill { $this.Killed = $args[0] }
        $script:Probe | Add-Member ScriptMethod Dispose { $this.Disposed = $true }
        Mock Start-Process { $script:Probe }
    }

    It 'bounds a hung native status probe and terminates only the probe tree' {
        $script:Probe.Hung = $true
        Test-PueuedReady -ClientPath 'C:\tools\pueue.exe' -TimeoutMilliseconds 100 | Should -BeFalse
        $script:Probe.Killed | Should -BeTrue
        $script:Probe.Disposed | Should -BeTrue
    }

    It 'accepts a native status probe that exits successfully' {
        Test-PueuedReady -ClientPath 'C:\tools\pueue.exe' | Should -BeTrue
        $script:Probe.Killed | Should -BeFalse
        $script:Probe.Disposed | Should -BeTrue
    }
}

Describe 'Package installer regressions' {
    BeforeAll {
        $script:package = Get-Content -Raw -LiteralPath (Join-Path $RepoRoot '.chezmoiscripts' 'run_onchange_after_10_packages.ps1.tmpl')
        $script:profileSource = Get-Content -Raw -LiteralPath (Join-Path $RepoRoot 'dot_config' 'powershell' 'profile.d' '12_pueue.ps1.tmpl')
        $script:specstory = Get-Content -Raw -LiteralPath (Join-Path $RepoRoot 'scripts' 'build-specstory.ps1')
    }

    It 'does not install Pueue or remove legacy binaries' {
        $package | Should -Not -Match 'Get-PueueBinaryInfo|Remove-LegacyPueueBinaries|Show-UnmanagedPueueShadows|(?im)winget[^\r\n]*install[^\r\n]*pueue'
        (Get-Content -Raw -LiteralPath $Bootstrap) | Should -Not -Match 'Remove-Item|Move-Item|ScoopOnly'
    }

    It 'shares optional startup between apply and future PowerShell profiles' {
        $package | Should -Match '(?s)if \(-not \(Resolve-PueueCommand -Name pueue\)\) \{[^}]*Write-Warning[^}]*\} elseif \(-not \(Start-PueuedIfNeeded -InstallService'
        $profileSource | Should -Match 'Start-PueuedIfNeeded -Quiet'
        $package | Should -Match 'include "scripts/pueue-bootstrap\.ps1"'
        $profileSource | Should -Match 'include "scripts/pueue-bootstrap\.ps1"'
    }

    It 'does not implicitly upgrade already-installed npm agents during apply' {
        $package | Should -Match 'Get-NpmGlobalExecutionContext'
        $package | Should -Match '\$npm\.Root'
        $package | Should -Match '\$packageManifest'
        $package | Should -Match 'already installed -- skipping'
        $package | Should -Match 'just upgrade-npm-agents'
    }

    It 'uses official SpecStory releases for apply and the compatibility command' {
        foreach ($source in @($package, $specstory)) {
            $source | Should -Match 'Install-WindowsCliRelease -Name specstory'
            $source | Should -Not -Match 'pull/191/head'
        }
    }
}
