#Requires -Version 7.4
#Requires -PSEdition Core
BeforeAll {
    $RepoRoot = Split-Path $PSScriptRoot -Parent
    . (Join-Path $RepoRoot 'scripts/personal-tools.ps1')
    function Install-DevCli {}
    function Register-Failure { param($what) }
    function Install-WindowsCliRelease { param($Name, [switch]$Upgrade) }
}

Describe 'Authoritative personal suite selection' {
    It 'selects all six independently of Herdr and the old translation switch' {
        $tools = @(Get-SelectedPersonalTools @{ installPersonalTools = $true; installHerdr = $false; installTranslate = $false })
        $tools.Count | Should -Be 6
        $tools.Id | Should -Not -Contain 'exp-cli'
        $tools.Id | Should -Contain 'lazychezmoi'
        ($tools | Where-Object Id -EQ 'dev-cli').Binary | Should -BeExactly 'dev-cli'
    }
    It 'treats explicit false as authoritative even with both old selectors enabled' {
        @(Get-SelectedPersonalTools @{ installPersonalTools = $false; installHerdr = $true; installTranslate = $true }).Count | Should -Be 0
    }
    It 'uses legacy selections only while the new key is missing' {
        @(Get-SelectedPersonalTools @{ installHerdr = $true; installTranslate = $false }).Id | Should -BeExactly 'dev-cli'
        @(Get-SelectedPersonalTools @{ installHerdr = $false; installTranslate = $true }).Id | Should -BeExactly 'translate'
        @(Get-SelectedPersonalTools @{}).Count | Should -Be 0
    }
}

Describe 'Install and upgrade boundaries' {
    BeforeEach {
        Mock Install-DevCli {}
        Mock Install-WindowsCliRelease {}
        Mock Register-Failure {}
        Mock Get-PersonalToolVersion { throw 'unexpected version probe' }
    }
    It 'does nothing for an explicitly disabled suite' {
        Install-SelectedPersonalTools @{ installPersonalTools = $false; installHerdr = $true; installTranslate = $true }
        Should -Invoke Install-DevCli -Times 0 -Exactly
        @(Update-SelectedPersonalTools @{ installPersonalTools = $false; installHerdr = $true; installTranslate = $true }).Count | Should -Be 0
        Should -Invoke Get-PersonalToolVersion -Times 0 -Exactly
    }
    It 'preserves unknown installations without invoking their executable or manager' {
        Mock Get-PersonalToolOwner { [pscustomobject]@{Kind='unmanaged';Path='untrusted';Id=$Tool.Id} }
        Install-SelectedPersonalTools @{ installPersonalTools=$true }
        $results=@(Update-SelectedPersonalTools @{ installPersonalTools=$true })
        $results.Count | Should -Be 6
        @($results | Where-Object Status -NE 'skipped').Count | Should -Be 0
        Should -Invoke Get-PersonalToolVersion -Times 0 -Exactly
        Should -Invoke Install-DevCli -Times 0 -Exactly
        Should -Invoke Install-WindowsCliRelease -Times 0 -Exactly
    }
    It 'never installs a missing tool during an explicit aggregate upgrade' {
        Mock Get-PersonalToolOwner { [pscustomobject]@{Kind='missing';Path='missing';Id=$Tool.Id} }
        $results=@(Update-SelectedPersonalTools @{ installPersonalTools=$true })
        $results.Count | Should -Be 6
        Should -Invoke Install-WindowsCliRelease -Times 0 -Exactly
        Should -Invoke Get-PersonalToolVersion -Times 0 -Exactly
    }
    It 'previews owned upgrades without executing binaries or changing managers' {
        Mock Get-PersonalToolOwner { [pscustomobject]@{Kind=$Tool.Manager;Path='owned';Id=$Tool.Id} }
        $preview = @(Update-SelectedPersonalTools @{ installPersonalTools=$true } -WhatIf)
        $preview.Count | Should -Be 5
        @($preview | Where-Object Reason -NE 'no approved source').Count | Should -Be 0
        Should -Invoke Get-PersonalToolVersion -Times 0 -Exactly
        Should -Invoke Install-WindowsCliRelease -Times 0 -Exactly
    }
    It 'continues after an owned upgrade failure and records the failure' {
        Mock Get-PersonalToolOwner { [pscustomobject]@{Kind=$Tool.Manager;Path='owned';Id=$Tool.Id} }
        Mock Get-PersonalToolVersion { "$($Tool.VersionName) version v1.0.0" }
        Mock Install-WindowsCliRelease { throw 'fixture download failed' }
        $results=@(Update-SelectedPersonalTools @{ installPersonalTools=$true })
        ($results | Where-Object Tool -EQ 'dev-cli').Status | Should -Be 'failed'
        @($results | Where-Object Status -EQ 'skipped').Count | Should -Be 5
        Should -Invoke Get-PersonalToolVersion -Times 1 -Exactly
    }
    It 'installs only dev-cli and reports each unavailable tool on apply and upgrade' {
        Mock Get-PersonalToolOwner { [pscustomobject]@{Kind='unavailable';Path=$null;Id=$Tool.Id} }
        Mock Get-PersonalToolOwner { [pscustomobject]@{Kind='missing';Path='missing';Id='dev-cli'} } -ParameterFilter { $Tool.Id -eq 'dev-cli' }
        $warnings = @(Install-SelectedPersonalTools @{installPersonalTools=$true} 3>&1)
        $warnings.Count | Should -Be 5
        $results = @(Update-SelectedPersonalTools @{installPersonalTools=$true})
        foreach ($id in 'translate','lazychezmoi','lazyclash','lazymlflow','lazypueue') {
            $warnings -join "`n" | Should -Match "${id}: no approved source"
            $result = $results | Where-Object Tool -EQ $id
            $result.Status | Should -Be 'skipped'
            $result.Reason | Should -Be 'no approved source'
        }
        Should -Invoke Install-DevCli -Times 1 -Exactly
        Should -Invoke Register-Failure -Times 0 -Exactly
        Should -Invoke Get-PersonalToolVersion -Times 0 -Exactly
        Should -Invoke Install-WindowsCliRelease -Times 0 -Exactly
    }

    It 'upgrades only the owned dev-cli release and verifies it before and after' {
        Mock Get-PersonalToolOwner { [pscustomobject]@{Kind='unavailable';Path=$null;Id=$Tool.Id} }
        Mock Get-PersonalToolOwner { [pscustomobject]@{Kind='release';Path='owned';Id='dev-cli'} } -ParameterFilter { $Tool.Id -eq 'dev-cli' }
        Mock Get-PersonalToolVersion { 'dev version v1.0.0' } -ParameterFilter { $Tool.Id -eq 'dev-cli' -and $Path -eq 'owned' }
        $results = @(Update-SelectedPersonalTools @{installPersonalTools=$true})
        ($results | Where-Object Tool -EQ 'dev-cli').Status | Should -Be 'unchanged'
        Should -Invoke Install-WindowsCliRelease -Times 1 -Exactly -ParameterFilter { $Name -eq 'dev-cli' -and $Upgrade }
        Should -Invoke Get-PersonalToolVersion -Times 2 -Exactly
    }
}

Describe 'Personal tool ownership' {
    It 'never adopts or probes a legacy tool, even when passed release metadata' {
        foreach ($tool in Get-PersonalTools | Where-Object Id -NE 'dev-cli') {
            $tool.Manager = 'release'
            $owner = Get-PersonalToolOwner $tool -ScoopRoot $RepoRoot -BinRoot $RepoRoot
            $owner.Kind | Should -Be 'unavailable'
            $owner.Path | Should -BeNullOrEmpty
            { Get-PersonalToolVersion $tool -Path 'not-a-binary.fixture' } | Should -Throw '*no approved source*'
        }
    }
    It 'only recognizes dev-cli.exe under the owned bin directory, never dev.exe' {
        $tool = Get-PersonalTools | Where-Object Id -EQ 'dev-cli'
        $expected = Join-Path $RepoRoot 'dev-cli.exe'
        Mock Test-Path { $true } -ParameterFilter { $LiteralPath -eq $expected }
        $owner = Get-PersonalToolOwner $tool -BinRoot $RepoRoot
        $owner.Kind | Should -Be 'release'
        $owner.Path | Should -Be $expected
        { Get-PersonalToolVersion $tool -Path 'not-a-binary.fixture' } | Should -Throw '*outside its owned installation path*'
    }
}
