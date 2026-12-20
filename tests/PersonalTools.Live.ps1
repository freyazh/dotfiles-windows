#Requires -Version 7.4
#Requires -PSEdition Core
param([Parameter(Mandatory)][string]$Root)
$ErrorActionPreference = 'Stop'
if (-not $IsWindows -or $env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_ENVIRONMENT -ne 'github-hosted') {
    throw 'Live acceptance requires a disposable GitHub-hosted Windows runner.'
}
$Root = [IO.Path]::GetFullPath($Root)
$expectedHome = Join-Path $Root 'home'
if ([IO.Path]::GetFullPath($HOME) -ne $expectedHome) {
    throw 'The child process does not have the isolated HOME environment.'
}
$RepoRoot = Split-Path $PSScriptRoot
. (Join-Path $RepoRoot 'scripts/windows-cli-release.ps1')
. (Join-Path $RepoRoot 'scripts/personal-tools.ps1')
$script:Failures = [Collections.Generic.List[string]]::new()
function Register-Failure($What) { $script:Failures.Add($What) }
function Install-DevCli { Install-WindowsCliRelease -Name dev-cli }
$devPath = Join-Path $HOME '.local\bin\dev-cli.exe'
# No implicit migration: explicit false overrides both legacy switches.
Install-SelectedPersonalTools -Data @{installPersonalTools=$false;installHerdr=$true;installTranslate=$true}
if ($script:Failures.Count -or (Test-Path -LiteralPath $devPath)) { throw 'Explicit false installed a tool or failed' }
Install-SelectedPersonalTools -Data @{installPersonalTools=$true}
if ($script:Failures.Count) { throw "Installer failures: $($script:Failures -join ', ')" }
$records = foreach ($tool in Get-PersonalTools) {
    $owner = Get-PersonalToolOwner -Tool $tool
    if ($tool.Id -ne 'dev-cli') {
        if ($owner.Kind -ne 'unavailable' -or $owner.Path) { throw "Unexpected owner: $($tool.Id)" }
        [pscustomobject]@{tool=$tool.Id;owner=$owner.Kind;status='skipped';reason='no approved source'}
        continue
    }
    if ($owner.Kind -ne 'release' -or $owner.Path -ne $devPath) { throw 'Wrong dev-cli installation owner or path' }
    $version = Get-PersonalToolVersion -Tool $tool -Path $owner.Path
    $help = @(& $owner.Path --help 2>&1) -join "`n"
    if ($LASTEXITCODE -ne 0 -or -not $help) { throw "Help failed: $($tool.Id)" }
    $completion = @(& $owner.Path completion powershell 2>&1) -join "`n"
    if ($LASTEXITCODE -ne 0 -or $completion -notmatch 'Register-ArgumentCompleter') { throw "Completion failed: $($tool.Id)" }
    $parseErrors = $null
    [Management.Automation.Language.Parser]::ParseInput($completion,[ref]$null,[ref]$parseErrors) | Out-Null
    if ($parseErrors.Count) { throw "PowerShell completion parse failed: $($tool.Id)" }
    [pscustomobject]@{tool=$tool.Id;owner=$owner.Kind;status='passed';version=$version;help='passed';completion='passed';sha256=(Get-FileHash $owner.Path -Algorithm SHA256).Hash}
}
$before = ($records | Where-Object tool -EQ 'dev-cli').sha256
Install-SelectedPersonalTools -Data @{installPersonalTools=$true}
if ($script:Failures.Count -or $before -ne (Get-FileHash -LiteralPath $devPath -Algorithm SHA256).Hash) {
    throw 'Install-only reapply failed or changed dev-cli'
}
$preview = @(Update-SelectedPersonalTools -Data @{installPersonalTools=$true} -WhatIf)
if ($preview.Count -ne 5 -or ($preview | Where-Object { $_.Status -ne 'skipped' -or $_.Reason -ne 'no approved source' })) {
    throw 'Expected five unavailable personal tools in the upgrade preview'
}
$records | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $Root 'personal-tools-live.json') -Encoding utf8
Write-Host 'PASS: dev-cli release, version/help/completion, five source gaps, false gate and install-only reapply'
