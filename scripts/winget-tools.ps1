#Requires -Version 7.4
#Requires -PSEdition Core
# Keys also identify old package directories during read-only migration.
$script:ToolIds = [ordered]@{
    git = 'Git.Git'
    gh = 'GitHub.cli'
    pwsh = 'Microsoft.PowerShell'
    chezmoi = 'twpayne.chezmoi'
    glab = 'GLab.GLab'
    '7zip' = '7zip.7zip'
    make = 'ezwinports.make'
    just = 'Casey.Just'
    starship = 'Starship.Starship'
    zoxide = 'ajeetdsouza.zoxide'
    fzf = 'junegunn.fzf'
    fd = 'sharkdp.fd'
    ripgrep = 'BurntSushi.ripgrep.MSVC'
    bat = 'sharkdp.bat'
    eza = 'eza-community.eza'
    glow = 'charmbracelet.glow'
    jq = 'jqlang.jq'
    delta = 'dandavison.delta'
    lazygit = 'JesseDuffield.lazygit'
    neovim = 'Neovim.Neovim'
    micro = 'zyedidia.micro'
    yazi = 'sxyazi.yazi'
    btop = 'aristocratos.btop4win'
    television = 'alexpasmantier.television'
    tlrc = 'tldr-pages.tlrc'
    uv = 'astral-sh.uv'
    gnupg = 'GnuPG.GnuPG'
    'nodejs-lts' = 'OpenJS.NodeJS.LTS'
    bun = 'Oven-sh.Bun'
    gcc = 'BrechtSanders.WinLibs.POSIX.UCRT'
    'tree-sitter' = 'tree-sitter.tree-sitter-cli'
    win32yank = 'equalsraf.win32yank'
    go = 'GoLang.Go'
    rustup = 'Rustlang.Rustup'
    ruby = 'RubyInstallerTeam.Ruby.3.4'
    ffmpeg = 'Gyan.FFmpeg'
    imagemagick = 'ImageMagick.ImageMagick'
    'opencode-desktop' = 'Anomaly.OpenCode.Desktop'
    gitleaks = 'Gitleaks.Gitleaks'
    'yt-dlp' = 'yt-dlp.yt-dlp'
    tesseract = 'UB-Mannheim.TesseractOCR'
    ngrok = 'Ngrok.Ngrok'
    cloudflared = 'Cloudflare.cloudflared'
    terraform = 'Hashicorp.Terraform'
    opentofu = 'OpenTofu.Tofu'
    clink = 'chrisant996.Clink'
    zig = 'zig.zig'
}
$script:ToolCommands = @{
    '7zip' = '7z'; ripgrep = 'rg'; neovim = 'nvim'; television = 'tv'
    tlrc = 'tldr'; gnupg = 'gpg'; 'nodejs-lts' = 'node'; btop = 'btop4win'
    imagemagick = 'magick'; opentofu = 'tofu'; 'opencode-desktop' = $null
}

function Get-ToolCommandName([string]$Name) {
    if ($script:ToolCommands.ContainsKey($Name)) { return $script:ToolCommands[$Name] }
    $Name
}

function Resolve-WinGetClient {
    $aliasPath = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\winget.exe'
    if (Test-Path -LiteralPath $aliasPath -PathType Leaf) { return $aliasPath }
    (Get-Command winget.exe -CommandType Application -ErrorAction SilentlyContinue).Source
}

function Install-WinGetTool {
    param([Parameter(Mandatory)][string]$Name)
    $ErrorActionPreference = 'Stop'
    $PSNativeCommandUseErrorActionPreference = $false
    $id = $script:ToolIds[$Name]
    if (-not $id) { throw "No approved package mapping for $Name" }
    $command = Get-ToolCommandName $Name
    if ($command -and (Get-Command "$command.exe" -CommandType Application -ErrorAction SilentlyContinue)) {
        return
    }
    $client = Resolve-WinGetClient
    if (-not $client) { throw "WinGet unavailable: ask IT for $id" }
    $selector = @('--id', $id, '--exact', '--source', 'winget', '--disable-interactivity')
    & $client list @selector --accept-source-agreements *> $null
    $result = $LASTEXITCODE
    # APPINSTALLER_CLI_ERROR_NO_APPLICATIONS_FOUND. Never interpret a failed
    # catalog lookup or a policy denial as permission to try another source.
    if ($result -eq 0x8A150014) {
        & $client install @selector --silent --no-upgrade --accept-source-agreements --accept-package-agreements | Out-Host
        if ($LASTEXITCODE) { throw "WinGet install $id failed ($LASTEXITCODE)" }
    } elseif ($result) {
        throw "WinGet list $id failed ($result)"
    }
    Set-WindowsPathPrecedence
    if ($command -and -not (Get-Command "$command.exe" -CommandType Application -ErrorAction SilentlyContinue)) {
        throw "$id installed but $command.exe is not on PATH; verify its installation and restart the terminal"
    }
}
