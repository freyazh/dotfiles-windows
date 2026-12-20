#Requires -Version 7.4
#Requires -PSEdition Core
# Shared selection/ownership policy for install-only apply and explicit upgrades.
# exp is deferred until its native Windows canonical-storage contract is complete.
function Get-PersonalTools {
    @(
        [pscustomobject]@{ Id = 'dev-cli'; Binary = 'dev-cli'; Manager = 'release'; VersionName = 'dev' }
        foreach ($id in 'translate', 'lazychezmoi', 'lazyclash', 'lazymlflow', 'lazypueue') {
            [pscustomobject]@{ Id = $id; Binary = $id; Manager = 'unavailable'; VersionName = $id }
        }
    )
}

function Get-SelectedPersonalTools {
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Data)
    if ($Data.Contains('installPersonalTools')) {
        if ($Data['installPersonalTools'] -eq $true) { Get-PersonalTools }
        return
    }
    # Compatibility applies only while the new key is absent. An explicit false
    # must never be overridden by the old translation or Herdr selections.
    Get-PersonalTools | Where-Object {
        ($_.Id -eq 'dev-cli' -and $Data['installHerdr'] -eq $true) -or
        ($_.Id -eq 'translate' -and $Data['installTranslate'] -eq $true)
    }
}

# Compatibility only: no legacy installation root is trusted or searched.
function Get-PersonalScoopRoot {
    return $null
}

function Get-PersonalToolOwner {
    param(
        [Parameter(Mandatory)]$Tool,
        [string]$ScoopRoot,
        [string]$BinRoot = (Join-Path $HOME '.local\bin')
    )
    if ($Tool.Id -ne 'dev-cli' -or $Tool.Manager -ne 'release') {
        return [pscustomobject]@{ Kind = 'unavailable'; Path = $null; Id = $Tool.Id }
    }
    $candidate = Join-Path $BinRoot 'dev-cli.exe'
    $kind = 'missing'
    if (Test-Path -LiteralPath $candidate -PathType Leaf) { $kind = 'release' }
    elseif (Get-Command dev-cli -ListImported -ErrorAction SilentlyContinue) { $kind = 'unmanaged' }
    [pscustomobject]@{ Kind = $kind; Path = $candidate; Id = $Tool.Id }
}

function Get-PersonalToolVersion {
    param([Parameter(Mandatory)]$Tool, [Parameter(Mandatory)][string]$Path)
    if ($Tool.Id -ne 'dev-cli' -or $Tool.Manager -ne 'release') {
        throw "$($Tool.Id): no approved source; refusing to run a version probe"
    }
    if ($Path -ne (Join-Path $HOME '.local\bin\dev-cli.exe')) {
        throw 'Refusing to probe dev-cli outside its owned installation path'
    }
    $output = @(& $Path --version 2>&1) -join "`n"
    if ($LASTEXITCODE -ne 0 -or $output.Trim() -notmatch ('^' + [regex]::Escape($Tool.VersionName) + ' version \S+$')) {
        throw "Could not verify $($Tool.Id) at its owned installation path"
    }
    $output.Trim()
}

function Install-SelectedPersonalTools {
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Data)
    foreach ($tool in @(Get-SelectedPersonalTools -Data $Data)) {
        try {
            $owner = Get-PersonalToolOwner -Tool $tool
            if ($owner.Kind -eq 'unavailable') {
                Write-Warning "$($tool.Id): no approved source; skipping installation and preserving existing copies."
                continue
            }
            if ($tool.Id -ne 'dev-cli' -or $owner.Kind -notin @('missing', 'release')) {
                Write-Warning "$($tool.Id): existing installation is unmanaged or shadows the expected package; preserved."
                continue
            }
            Install-DevCli
        } catch { Write-Warning $_; Register-Failure "personal:$($tool.Id)" }
    }
}

function Update-SelectedPersonalTools {
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$Data)
    foreach ($tool in @(Get-SelectedPersonalTools -Data $Data)) {
        $owner = Get-PersonalToolOwner -Tool $tool
        if ($tool.Id -ne 'dev-cli' -or $owner.Kind -ne 'release') {
            $reason = if ($owner.Kind -eq 'unavailable') { 'no approved source' } else { $owner.Kind }
            Write-Host "$($tool.Id): $reason; skipping"
            [pscustomobject]@{ Tool = $tool.Id; Status = 'skipped'; Reason = $reason }
            continue
        }
        if (-not $PSCmdlet.ShouldProcess($owner.Path, "Upgrade $($tool.Id) through $($owner.Kind)")) { continue }
        try {
            $before = Get-PersonalToolVersion -Tool $tool -Path $owner.Path
            Install-WindowsCliRelease -Name dev-cli -Upgrade
            $afterOwner = Get-PersonalToolOwner -Tool $tool
            if ($afterOwner.Kind -ne $owner.Kind) { throw 'Installation ownership changed during upgrade' }
            $after = Get-PersonalToolVersion -Tool $tool -Path $afterOwner.Path
            Write-Host "$($tool.Id): $before -> $after"
            [pscustomobject]@{ Tool = $tool.Id; Status = $(if ($before -eq $after) { 'unchanged' } else { 'updated' }); Version = $after }
        } catch {
            Write-Warning "$($tool.Id): $_"
            [pscustomobject]@{ Tool = $tool.Id; Status = 'failed'; Reason = [string]$_ }
        }
    }
}
