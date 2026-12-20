#Requires -Version 7.4
#Requires -PSEdition Core

BeforeAll {
    $RepoRoot        = Join-Path $PSScriptRoot '..'
    $PackageTemplate = Join-Path $RepoRoot '.chezmoiscripts' 'run_onchange_after_10_packages.ps1.tmpl'
    . (Join-Path $RepoRoot 'scripts' 'personal-tools.ps1')
}

Describe 'translate install path' {
    It 'no longer go-installs translate or pins a version for it' {
        $package = Get-Content -Raw -LiteralPath $PackageTemplate
        $package | Should -Not -Match 'go install "github\.com/daviddwlee84/translate'
        $package | Should -Not -Match '\$translateVersion'
    }

    It 'reports the legacy selection without resolving or probing a translator' {
        Mock Get-Command { throw 'unexpected PATH lookup' } -ParameterFilter { $Name -eq 'translate' }
        Mock Get-PersonalToolVersion { throw 'unexpected probe' }
        $data = @{installTranslate=$true}
        (Install-SelectedPersonalTools $data 3>&1) | Should -Match 'translate: no approved source'
        $result = Update-SelectedPersonalTools $data
        $result.Tool | Should -Be 'translate'
        $result.Status | Should -Be 'skipped'
        $result.Reason | Should -Be 'no approved source'
        Should -Invoke Get-Command -Times 0 -Exactly -ParameterFilter { $Name -eq 'translate' }
        Should -Invoke Get-PersonalToolVersion -Times 0 -Exactly
    }
}

Describe 'Herdr translation without an approved source' {
    BeforeAll {
        $source = Get-Content -Raw -LiteralPath (Join-Path $RepoRoot 'dot_config\herdr\pane-translate.ps1')
        # Exercise argument handling without loading a live Herdr environment.
        $pane = [scriptblock]::Create($source.Replace(". (Join-Path `$PSScriptRoot '_common.ps1')", ''))
        function Show-HerdrNotice($Message) { throw $Message }
        function Test-HerdrPresent { throw 'unexpected capture' }
    }

    It 'rejects split, inline, copy and viewer requests before reading pane data' {
        { & $pane visible } | Should -Throw '*no approved source*'
        { & $pane visible --inline --to fr } | Should -Throw '*no approved source*'
        { & $pane recent:20 --copy --to=fr } | Should -Throw '*no approved source*'
        { & $pane __view nonexistent.fixture } | Should -Throw '*no approved source*'
    }

    It 'still allows dry-run previews without a translator' {
        function Test-HerdrPresent { $true }
        function Assert-HerdrServerFresh { $true }
        function Resolve-HerdrPane { 'w1:t1:p1' }
        function Get-HerdrPaneText { 'preview text' }
        Mock Out-Host {}
        & $pane visible --dry-run
        Should -Invoke Out-Host -Times 1 -Exactly
    }
}
