#Requires -Version 7.4
#Requires -PSEdition Core
BeforeAll {
    $root = Split-Path $PSScriptRoot
    . "$root\scripts\winget-tools.ps1"
    . "$root\scripts\windows-path-precedence.ps1"
}
Describe 'WinGet tool migration' {
    It 'preserves an existing native command without invoking the installer' {
        Mock Resolve-WinGetClient { throw 'unexpected installation' }
        Mock Get-Command { [pscustomobject]@{ Source = 'C:\Tools\git.exe' } } -ParameterFilter { $Name -eq 'git.exe' }
        Install-WinGetTool git
        Should -Invoke Resolve-WinGetClient -Times 0
    }
    It 'does not retry a denied catalog lookup as an install' {
        function Invoke-TestClient {
            if ($args[0] -ne 'list') { throw 'unexpected install' }
            Set-Variable LASTEXITCODE -Scope 1 -Value 5
        }
        Mock Resolve-WinGetClient { 'Invoke-TestClient' }
        { Install-WinGetTool opencode-desktop } | Should -Throw '*list*failed (5)*'
    }
    It 'reports an unknown package without a network lookup' {
        { Install-WinGetTool 'unmapped-tool' } | Should -Throw '*No approved*'
    }
    It 'previews old tools without selecting a stale shim or changing the caller environment' {
        $oldRoot = $env:SCOOP
        $oldPath = $env:PATH
        try {
            $env:SCOOP = Join-Path $TestDrive 'legacy'
            $null = New-Item "$env:SCOOP\apps\eza", "$env:SCOOP\apps\customApp", "$env:SCOOP\shims" -ItemType Directory -Force
            $null = New-Item "$env:SCOOP\shims\eza.exe" -ItemType File
            $env:PATH = "$env:SCOOP\shims;$oldPath"
            $preview = & "$root\scripts\migrate-tools.ps1" -WarningAction SilentlyContinue
            ($preview | Where-Object Tool -EQ customApp).Status | Should -Be 'Needs IT source'
            ($preview | Where-Object Tool -EQ eza).Path | Should -Not -Be "$env:SCOOP\shims\eza.exe"
            $env:PATH | Should -Be "$env:SCOOP\shims;$oldPath"
        } finally {
            $env:SCOOP = $oldRoot
            $env:PATH = $oldPath
        }
    }
}
