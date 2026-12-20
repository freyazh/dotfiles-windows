# Windows dotfiles task runner. Install with: winget install --exact --id Casey.Just
# Recipes run under PowerShell 7.
set windows-shell := ["pwsh.exe", "-NoLogo", "-Command"]
set shell := ["pwsh", "-NoLogo", "-Command"]

# list recipes
default:
    @just --list

# preview pending changes
diff:
    chezmoi diff

# apply dotfiles
apply:
    chezmoi apply --init

# pull latest from the repo and apply
update:
    chezmoi update --init

# edit the source of a managed file
edit FILE:
    chezmoi edit {{FILE}}

# Upgrade Yazi plugins declared in ~/.config/yazi/package.toml. The latest
# git.yazi needs a matched yazi/ya >= 26.8.15; upgrade the WinGet package first.
upgrade-yazi-plugins:
    winget upgrade --source winget --exact --id sxyazi.yazi; if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    $env:YAZI_CONFIG_HOME = Join-Path $HOME '.config\yazi'; ya pkg upgrade

# Explicitly upgrade installed WinGet packages; never called during migration.
upgrade-winget:
    winget upgrade --all --accept-source-agreements --accept-package-agreements

# upgrade npm coding agents (close Pi/OpenCode/Codex/Copilot first; Windows locks live executables)
upgrade-npm-agents:
    pwsh -NoProfile -File ./scripts/run-package-source-command.ps1 -Action UpgradeNpmAgents

# upgrade the summarize CLI (plain npm global, not part of the agent stack)
upgrade-summarize:
    pwsh -NoProfile -File ./scripts/run-package-source-command.ps1 -Action UpgradeSummarize

# upgrade Oh My Pi through its official prebuilt-binary installer
upgrade-omp:
    pwsh -NoProfile -File ./scripts/upgrade-omp.ps1

# fast-forward the chezmoi-managed pi-agents external checkout
upgrade-pia:
    chezmoi apply --refresh-externals

# upgrade the complete Pi/pia/OMP + npm-agent stack (close running agents first)
# Deliberately not part of `just upgrade`: live executables may be locked.
upgrade-agents: upgrade-npm-agents upgrade-omp upgrade-pia

# Upgrade the official Windows dev CLI (selected by the personal tools suite).
# Deliberately not in `just upgrade`: on a host without Herdr this would install it.
upgrade-dev:
    pwsh -NoProfile -File ./scripts/upgrade-windows-cli.ps1 -Name dev-cli

# upgrade everything
upgrade: upgrade-winget

upgrade-translate:
    throw 'No approved translate package source; contact IT.'

# Verified official-installer Herdr update plus binary-matched global skill refresh.
# Run outside Herdr after detaching; restart Herdr deliberately after completion.
upgrade-herdr:
    pwsh -NoProfile -File ./scripts/upgrade-herdr.ps1

# `hc update` for the installer-managed herdr-core (Herdr 2 runtime). Running
# terminals keep running; safe from inside an hc terminal. Skips when absent.
upgrade-herdr-core:
    pwsh -NoProfile -Command ". ./scripts/herdr-installers.ps1; exit (Update-HerdrCore)"

# Upgrade the official native Windows SpecStory release.
upgrade-specstory:
    pwsh -NoProfile -File ./scripts/upgrade-windows-cli.ps1 -Name specstory

# Compatibility alias for the former PR #191 build command.
specstory-build:
    pwsh -NoProfile -File ./scripts/build-specstory.ps1

# enable OpenSSH (pops UAC if needed); exits nonzero unless local readiness verifies
enable-sshd:
    pwsh -NoProfile -File ./scripts/enable-sshd.ps1 -RequireSuccess

# install WSL2 (Docker Desktop backend) — pops one UAC prompt; reboot required after
enable-wsl:
    pwsh -NoProfile -File ./scripts/enable-wsl.ps1

# install a WSL2 Ubuntu distro + bootstrap cross-platform dotfiles (needs installWsl + reboot first)
enable-wsl-ubuntu:
    pwsh -NoProfile -File ./scripts/enable-wsl-ubuntu.ps1

# install the cross-platform dotfiles inside an EXISTING WSL distro (VPN on if behind GFW)
wsl-dotfiles distro="Ubuntu-24.04":
    pwsh -NoProfile -File ./scripts/bootstrap-wsl-dotfiles.ps1 -Distro {{distro}}

# install Hack Nerd Font machine-wide so Alacritty sees it (run from ELEVATED pwsh)
install-fonts-machine-wide:
    throw 'No approved Hack Nerd Font package. Request a machine-wide installation from IT.'

# --- Windows-in-Docker test harness (x86-64 Linux + KVM host only) ---

# launch the test VM (web viewer http://localhost:8006, RDP localhost:3389 dev/dev)
docker-up:
    #!/usr/bin/env bash
    docker compose -f docker/windows/compose.yml up -d
    echo "Web viewer: http://localhost:8006   RDP: localhost:3389 (dev/dev)"

# stop the test VM (keeps the disk)
docker-down:
    #!/usr/bin/env bash
    docker compose -f docker/windows/compose.yml down

# stop the test VM and delete its disk
docker-clean:
    #!/usr/bin/env bash
    docker compose -f docker/windows/compose.yml down -v

# tail the VM boot/install logs
docker-logs:
    #!/usr/bin/env bash
    docker compose -f docker/windows/compose.yml logs -f

# lint PowerShell with PSScriptAnalyzer
lint:
    Invoke-ScriptAnalyzer -Path . -Recurse -Settings ./PSScriptAnalyzerSettings.psd1 | Format-Table -AutoSize

# run Pester tests
test:
    Invoke-Pester -CI

# serve the docs site locally
docs-serve:
    pwsh -NoProfile -File ./scripts/run-package-source-command.ps1 -Action DocsServe

# build the docs site (strict)
docs-build:
    pwsh -NoProfile -File ./scripts/run-package-source-command.ps1 -Action DocsBuild

# Upgrade only selected, installed personal tools through their current owners.
upgrade-personal:
    pwsh -NoProfile -File ./scripts/upgrade-personal-tools.ps1

# Read-only preview of the same selected and installed set.
upgrade-personal-check:
    pwsh -NoProfile -File ./scripts/upgrade-personal-tools.ps1 -WhatIf
