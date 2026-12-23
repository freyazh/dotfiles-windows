#Requires -Version 7.4
#Requires -PSEdition Core
# ~/.config/herdr/pane-translate.ps1
# Source: dot_config/herdr/pane-translate.ps1 (managed by chezmoi)
#
# Only --dry-run can capture text while translate has no approved source.
# Keep existing keybind and Quick Action arguments, but never send terminal
# contents to a binary found on PATH or in a legacy installation directory.
#
# HOW MUCH TO CAPTURE — the whole design question, and the measured answers:
#
#   * An agent pane on the ALTERNATE SCREEN has no scrollback at all. A Claude
#     Code pane reports scroll.max_offset_from_bottom = 0 and `pane read --source
#     recent --lines 1000` returns exactly viewport_rows — identical to --source
#     visible. Rows that leave the alternate screen never enter herdr's host
#     scrollback, so no --lines value can recover them. Hence the default mode is
#     `visible`, which is not a compromise: it tracks whatever you scrolled to
#     INSIDE the app, so "the current page" is exact.
#   * `herdr pane read` caps at 1000 lines with no offset flag, so recent:1000 is
#     the hard ceiling (the same limit pane-copy.ps1 documents).
#   * A 1000-line read is ~62 KB, and translate costs roughly 10 KB ~ 60 s. The
#     REAL cap is a character budget (HERDR_TRANSLATE_MAX_CHARS, default 12000),
#     not a line count; recent:N is only a coarse selector the budget then trims,
#     and every trim is announced in the header.
#
# Usage:
#   pane-translate.ps1 [MODE] [PANE_ID] [--to LANG] [--copy|--inline|--dry-run]
#   pane-translate.ps1 __view CAPTURE_FILE LABEL [--to LANG]
#
#   MODE     visible (default) | recent:N   (N clamped to 1..1000)
#
# Env: HERDR_TRANSLATE_MAX_CHARS (12000)
#
# Consumers: the prefix+t keybind and the translate-pane* herdr-plus Quick Actions.
# See docs/translate.md § "Translate a herdr pane".

param([Parameter(ValueFromRemainingArguments)] [string[]] $Argument)

. (Join-Path $PSScriptRoot '_common.ps1')

function Show-Usage {
    # Held: without a pause a bad arg shape looks identical to a dead keybind.
    Show-HerdrNotice 'usage: pane-translate.ps1 [visible|recent:N] [PANE_ID] [--to LANG] [--copy|--inline|--dry-run]' 3
    exit 64
}

# --- the text filter --------------------------------------------------------
# Native PowerShell rather than the unix side's embedded python3: python is not a
# dependency of this directory on Windows. Keep the two implementations in step.
function Format-HerdrCapture {
    param([string[]] $Lines, [string] $Mode, [int] $Budget)

    $footer = '^\s*(\?\s*for shortcuts|ctrl\s*\+|[Ee]sc to |shift\s*\+\s*tab|[>›❯»]\s|[>›❯»]\s*$)'
    # Keywords that only ever appear in a live input/status fixture, matched
    # anywhere on the line (a vim-mode indicator can precede them).
    $chromeKey = '(⏵⏵|\? for shortcuts|bypass permissions|shift\s*\+\s*tab|--\s*(INSERT|NORMAL|VISUAL)\s*--|esc to interrupt)'
    # A status bar is the other bottom fixture: several separated fields, no prose.
    $status = '^[^\n]*( · | │ )([^\n]*( · | │ )){1,}[^\n]*$'
    # A working spinner row: a glyph, then an elapsed/token counter in parentheses.
    $spinner = '^\s*[✽✻✳✢·*✶]\s.*\(.*\d+\s*(s|m|ms)\b.*\)\s*$'
    $boxTop = '^\s*[╭┌][─═━]'
    $boxBottom = '^\s*[╰└][─═━]'
    $boxSide = '^\s*[│┃|]'
    # A full-width rule, optionally carrying a trailing label.
    $rule = '^\s*[─═━_]{20,}(\s+\S.*)?$'

    $isChrome = {
        param([string] $Line)
        ($Line -cmatch $footer) -or ($Line -match $chromeKey) -or ($Line -cmatch $status) -or
        ($Line -cmatch $spinner) -or ($Line -cmatch $boxBottom) -or ($Line -cmatch $boxSide)
    }

    $ls = [System.Collections.Generic.List[string]]::new()
    foreach ($l in $Lines) { $null = $ls.Add($l) }
    while ($ls.Count -gt 0 -and [string]::IsNullOrWhiteSpace($ls[$ls.Count - 1])) { $ls.RemoveAt($ls.Count - 1) }

    # Two passes over the bottom, repeated until stable: a row-wise walk, then a
    # block-wise cut at a rule. Cutting a status block can expose another footer
    # row that the first walk had stopped above.
    for ($pass = 0; $pass -lt 3; $pass++) {
        $orig = @($ls)
        $i = $orig.Count
        while ($i -gt 0) {
            $ln = $orig[$i - 1]
            if ([string]::IsNullOrWhiteSpace($ln) -or (& $isChrome $ln)) { $i--; continue }
            if ($ln -cmatch $boxTop) { $i--; break }
            break
        }
        # A custom status line is a whole BLOCK of non-prose rows the walk cannot
        # enumerate. What it does have is a reliable anchor: a full-width rule
        # separating it from the transcript. Cut from that rule, but only when it
        # is near the bottom AND something below it is recognisable chrome — so a
        # rule printed mid-transcript is left alone.
        $floor = [Math]::Max(0, $orig.Count - 31)
        for ($r = $orig.Count - 1; $r -ge $floor; $r--) {
            if ($r -ge $i) { continue }
            if ($orig[$r] -cmatch $rule) {
                $below = $false
                for ($k = $r + 1; $k -lt $orig.Count; $k++) { if (& $isChrome $orig[$k]) { $below = $true; break } }
                if ($below) { $i = $r; break }
            }
        }
        $ls = [System.Collections.Generic.List[string]]::new()
        for ($k = 0; $k -lt $i; $k++) { $null = $ls.Add($orig[$k]) }
        while ($ls.Count -gt 0 -and [string]::IsNullOrWhiteSpace($ls[$ls.Count - 1])) { $ls.RemoveAt($ls.Count - 1) }
        if ($ls.Count -eq $orig.Count) { break }
    }

    # Collapsed-transcript markers carry no translatable prose.
    for ($k = 0; $k -lt $ls.Count; $k++) {
        if ($ls[$k] -cmatch '^\s*(…|\.\.\.)\s*\+\d+ lines?\b') { $ls[$k] = "[$([char]0x2026)]" }
    }

    # --- top-edge boundary repair (recent:N only) ---------------------------
    # `visible` is literally what the user is looking at: mark it, never trim it.
    $note = ''
    if ($Mode -ne 'visible' -and $ls.Count -gt 0) {
        $boundary = '^(\s*$|[●⏺⎿•✻>❯$#]\s|[─═━]{10,}|[A-Z0-9][^\n]{0,60}:\s*$)'
        $margin = [Math]::Min(40, [Math]::Max(5, [int]($ls.Count * 15 / 100)))
        $cut = -1
        for ($k = 0; $k -lt [Math]::Min($margin, $ls.Count); $k++) {
            if ($ls[$k] -cmatch $boundary) { $cut = $k; break }
        }
        if ($cut -lt 0) {
            $note = '[… continued from earlier output …]'
        } elseif ($cut -gt 0) {
            $ls.RemoveRange(0, $cut)
            $note = '[… earlier output omitted …]'
        }
    }

    # --- dedent -------------------------------------------------------------
    # Load-bearing. translate's bitext classifies a block as Code once its indent
    # is >= base + 2 relative to the document's base margin, and an agent pane
    # renders its prose behind a uniform left margin — leave it and every
    # paragraph is classified as code and silently left untranslated.
    #
    # The base is the MODAL indent, not the minimum. An agent transcript mixes
    # turn markers at column 0 with prose at column 5; min() would be 0, dedent
    # nothing, and lose the whole page.
    $counts = @{}
    foreach ($l in $ls) {
        if (-not [string]::IsNullOrWhiteSpace($l)) {
            $n = $l.Length - $l.TrimStart(' ').Length
            $counts[$n] = 1 + [int]$counts[$n]
        }
    }
    if ($counts.Count -gt 0) {
        $top = ($counts.Values | Measure-Object -Maximum).Maximum
        $base = ($counts.Keys | Where-Object { $counts[$_] -eq $top } | Measure-Object -Minimum).Minimum
        if ($base -gt 0) {
            for ($k = 0; $k -lt $ls.Count; $k++) {
                $l = $ls[$k]
                if (-not [string]::IsNullOrWhiteSpace($l)) {
                    $ls[$k] = $l.Substring([Math]::Min($base, $l.Length - $l.TrimStart(' ').Length))
                }
            }
        }
    }
    for ($k = 0; $k -lt $ls.Count; $k++) { $ls[$k] = $ls[$k].Replace("`t", '    ').TrimEnd() }

    # --- collapse blank runs ------------------------------------------------
    $out = [System.Collections.Generic.List[string]]::new()
    foreach ($l in $ls) {
        if ($l -eq '' -and $out.Count -gt 0 -and $out[$out.Count - 1] -eq '') { continue }
        $null = $out.Add($l)
    }
    while ($out.Count -gt 0 -and $out[0] -eq '') { $out.RemoveAt(0) }

    # --- character budget ---------------------------------------------------
    # The real cap. Drop leading blank-line-delimited blocks until we fit, so the
    # newest content always survives and the cut always lands on a boundary.
    $trimmed = $false
    while ((($out -join "`n").Length -gt $Budget) -and $out.Count -gt 1) {
        $trimmed = $true
        $nxt = -1
        for ($k = 1; $k -lt $out.Count; $k++) { if ($out[$k] -eq '') { $nxt = $k; break } }
        if ($nxt -lt 0) {
            # One block bigger than the budget: fall back to a line-wise trim.
            while ((($out -join "`n").Length -gt $Budget) -and $out.Count -gt 1) { $out.RemoveAt(0) }
            break
        }
        $out.RemoveRange(0, $nxt + 1)
        while ($out.Count -gt 0 -and $out[0] -eq '') { $out.RemoveAt(0) }
    }
    if ($trimmed -and -not $note) { $note = '[… earlier output omitted …]' }
    if ($note) { $out.Insert(0, ''); $out.Insert(0, $note) }

    $body = ($out -join "`n")
    [pscustomobject]@{
        Text  = $body
        Stats = "raw_lines=$($Lines.Count) out_lines=$($out.Count) out_chars=$($body.Length) trimmed=$([int]$trimmed)"
    }
}

function Invoke-HerdrTranslate {
    Show-HerdrNotice 'pane-translate: no approved source for translate; use --dry-run to preview the capture.' 3
    exit 1
}

$argv = @($Argument | Where-Object { $null -ne $_ -and $_ -ne '' })

if ($argv.Count -ge 1 -and $argv[0] -eq '__view') {
    if ($argv.Count -lt 2) { Show-Usage }
    Invoke-HerdrTranslate
}

$mode = 'visible'
$paneArg = ''
$act = 'split'
$positional = 0
for ($k = 0; $k -lt $argv.Count; $k++) {
    switch -regex ($argv[$k]) {
        '^--to$' { if ($k + 1 -ge $argv.Count) { Show-Usage }; $k++; break }
        '^--to=' { break }
        '^--copy$' { $act = 'copy'; break }
        '^--inline$' { $act = 'inline'; break }
        '^--dry-run$' { $act = 'dry'; break }
        '^-' { Show-Usage }
        default {
            $positional++
            if ($positional -eq 1) { $mode = $argv[$k] }
            elseif ($positional -eq 2) { $paneArg = $argv[$k] }
            else { Show-Usage }
        }
    }
}

if ($act -ne 'dry') { Invoke-HerdrTranslate }
if (-not (Test-HerdrPresent)) { exit 1 }
if (-not (Assert-HerdrServerFresh)) { exit 1 }

# herdr-plus injects $HERDR_PLUS_PANE_ID; the keybind injects $HERDR_ACTIVE_PANE_ID
# (as an env var, since it does not expand $VAR in the command string here).
if (-not $paneArg -or $paneArg -like '$*') { $paneArg = $env:HERDR_PLUS_PANE_ID }
$pane = Resolve-HerdrPane $paneArg
if (-not $pane) { Show-HerdrNotice 'pane-translate: could not determine a pane id' 3; exit 1 }

$lines = 0
if ($mode -eq 'visible') {
    $source = 'visible'
} elseif ($mode -match '^recent:(\d+)$') {
    # recent-unwrapped joins soft wraps, so long lines never reach the translator
    # broken mid-word. 1000 is herdr's hard per-read ceiling.
    $source = 'recent-unwrapped'
    $lines = [Math]::Min(1000, [Math]::Max(1, [int]$Matches[1]))
} else {
    Show-HerdrNotice "pane-translate: mode must be visible or recent:N (got '$mode')" 3
    exit 64
}

$content = Get-HerdrPaneText -PaneId $pane -Source $source -Lines $lines
if ($null -eq $content) { Show-HerdrNotice "pane-translate: failed to read $pane" 3; exit 1 }

$budget = if ($env:HERDR_TRANSLATE_MAX_CHARS) { [int]$env:HERDR_TRANSLATE_MAX_CHARS } else { 12000 }
$result = Format-HerdrCapture -Lines ($content -split "`r?`n") -Mode $mode -Budget $budget
if (-not $result.Text) { Show-HerdrNotice "pane-translate: nothing to translate in $pane" 3; exit 1 }

$label = "$pane ($mode)"
$result.Text | Out-Host
Write-Host "--- $label`: $($result.Stats)" -ForegroundColor DarkGray
