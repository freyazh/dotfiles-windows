# Tools

The install set lives in `.chezmoiscripts/run_onchange_after_10_packages.ps1.tmpl`
(the single source of truth), gated by the init toggles. **WinGet** handles CLI
tools; **winget** handles GUI apps.

## CLI tools (WinGet)

The repo also provides [`appsrc`](appsrc.md), a native PowerShell helper for
read-only CLI provenance and duplicate-installation checks. It requires no extra package.

| Tool | Purpose |
|---|---|
| git, gh, glab | version control + GitHub / GitLab CLIs |
| neovim | editor (LazyVim, pre-configured) |
| micro | non-modal terminal editor; baseline fallback for [editorcfg](editor.md) |
| lazygit | git TUI with delta rendering and [`I` branch containment/PR insights](lazygit.md) |
| zoxide | smarter `cd` |
| fzf, fd, ripgrep | fuzzy find / file search / grep |
| bat, eza | `cat` / `ls` replacements |
| glow | Markdown reader / pager — renders `.md` in the terminal |
| delta | git diff pager |
| jq | JSON processor |
| yazi, btop | file manager / system monitor; Yazi includes guarded `git.yazi` status signs ([guide](yazi.md)) |
| pueue | background command queue (`pueue` client + `pueued` daemon). An elevated apply installs and starts its built-in Windows service; without elevation, apply starts detached daemon mode and the first future pwsh silently recovers it. |
| television (`tv`) | fuzzy picker / channel launcher |
| tldr (tlrc) | community man-page cheatsheets; `tldrf` adds `zh_TW → zh → en` fallback |
| gh dash | GitHub PR/issue dashboard TUI (gh extension; installs once `gh` is authenticated) |
| starship | prompt |
| node | JS runtime (`nodejs-lts`) |
| uv | Python package/runtime manager |
| bun | JS runtime + package manager (backs copilot-proxy) |
| just | task runner (this repo's `justfile`) |
| make | GNU make |
| gcc | C compiler for Neovim tree-sitter parsers (MinGW-w64; nvim-treesitter's `main` branch compiles via `tree-sitter build` → Rust `cc` crate, which needs gcc/clang/MSVC — **not** zig) |
| tree-sitter | tree-sitter CLI (nvim-treesitter `main` branch) |
| win32yank | clipboard provider for Neovim |
| gnupg | `gpg` (git commit signing, verification) |

Runtimes are **native (WinGet), not mise** — see [rationale](rationale.md#runtimes-scoop-natives-not-mise-on-windows).
`node` (`nodejs-lts`) and `bun` come from scoop; `go`, `rust` (rustup), `ruby`
are added when **Extra runtimes** is enabled. A default **Python** is uv-managed:
`uv python install --default --preview` puts `python`/`python3` in `~/.local/bin`
(on PATH ahead of the Store's `python.exe` app-alias), so `python`, `uv run`, and
`uv venv` all work without the Microsoft Store.

## GUI apps (winget)

| App | winget id |
|---|---|
| VSCode | `Microsoft.VisualStudioCode` |
| Cursor | `Anysphere.Cursor` |
| Windows Terminal | `Microsoft.WindowsTerminal` |
| Alacritty | `Alacritty.Alacritty` |
| WezTerm | `wez.wezterm` (tmux-like multiplexer; managed `~/.config/wezterm/wezterm.lua` sets pwsh as the shell + Nerd Font) |
| PowerToys | `Microsoft.PowerToys` |
| [Files](https://github.com/files-community/Files) | `FilesCommunity.Files` (file manager; stable) |
| Raycast | `9PFXXSHC64H3` (msstore) |
| Antigravity | `Google.Antigravity` |
| Docker Desktop | `Docker.DockerDesktop` (WSL2 backend via the `installWsl` toggle — see below) |
| Discord | `Discord.Discord` |
| Claude Desktop | `Anthropic.Claude` |
| ChatGPT | `9PLM9XGG6VKS` (msstore) |
| Chrome | `Google.Chrome` |
| Arc | `TheBrowserCompany.Arc` |
| Zen Browser | `Zen-Team.Zen-Browser` |
| Grammarly | `Grammarly.Grammarly` |
| Steam (gaming) | `Valve.Steam` |

**Docker Desktop's WSL2 backend** (`installWsl` toggle, on for workstation) is set up
by `scripts/enable-wsl.ps1` via `wsl --install --no-distribution` — only the WSL2
platform, not a Linux distro (Docker creates its own `docker-desktop` distro).
`wsl --install` needs admin **and** a reboot, so a non-elevated `chezmoi apply`
self-elevates with a single UAC prompt (like scoop), runs the install, then prints a
restart notice — reboot, then Docker Desktop starts on the WSL2 backend. Re-run or
retry (e.g. if the UAC prompt was declined) with `just enable-wsl`. Already-installed
machines are a no-op (no UAC). On a proxy / corporate / GFW network where the WSL app
download is reset ("connection reset"), the script falls back to enabling the WSL2
features **offline via DISM** and points at the kernel MSI + `wsl --update`. WSL as a
*Linux shell* stays out of scope — see
[rationale](rationale.md#powershell-7-default-cmdexe-optional-via-clink).

**Unattended WSL Ubuntu + dotfiles** (`installWslUbuntu`, off by default) goes further:
`scripts/enable-wsl-ubuntu.ps1` registers `Ubuntu-24.04` with **no OOBE** (creates your
user via `wsl -u root`, passwordless sudo, WSL auto-login), then — in the default
`headless` mode — runs a **frozen-from-Windows** chezmoi one-liner that installs the
cross-platform dotfiles (`daviddwlee84/dotfiles`, `ubuntu_server` profile) with no
prompts inside WSL. `wslUbuntuBootstrap` can instead be `interactive` (the parent repo's
prompts on first login) or `none` (set up the distro only). Requires the WSL2 platform
(`installWsl`) + its reboot first; run or retry with `just enable-wsl-ubuntu`. Linux GUI
apps work out of the box via **WSLg** if you later switch the frozen profile to
`ubuntu_desktop`. This is an opt-in *bridge* — the Linux config lives in the
cross-platform repo, not here.

## Utility apps (winget)

Enabled by **Install utility apps**:

| App | winget id | What |
|---|---|---|
| CPU-Z | `CPUID.CPU-Z` | CPU/mainboard info |
| GPU-Z | `TechPowerUp.GPU-Z` | GPU info + sensors |
| HWiNFO | `REALiX.HWiNFO` | full hardware monitoring |
| TreeSize Free | `JAMSoftware.TreeSize.Free` | disk-usage explorer |
| WinDirStat | `WinDirStat.WinDirStat` | disk-usage treemap |
| Everything | `voidtools.Everything` | instant filename search |
| ShareX | `ShareX.ShareX` | screenshots + screen recording |
| OBS Studio | `OBSProject.OBSStudio` | screen recording / streaming |
| VLC | `VideoLAN.VLC` | media player |
| Rufus | `Rufus.Rufus` | bootable USB creator |
| Tailscale | `Tailscale.Tailscale` | mesh VPN |

!!! note "Launchers & the Alt+Space clash"
    **Raycast** (Microsoft Store, id `9PFXXSHC64H3`) is the default launcher.
    It shares **Alt+Space** with **PowerToys Run** — disable PowerToys Run
    (PowerToys Settings › PowerToys Run › off) or rebind one. Raycast for Windows
    is still a Store beta; if it won't install, fall back to
    [Flow Launcher](https://www.flowlauncher.com/):
    `winget install Flow-Launcher.Flow-Launcher`.

!!! note "Notepad++ is opt-in"
    Dropped from the default set: on Windows-on-ARM its installer is a
    low-reputation binary that Windows Defender / SmartScreen flags as PUA
    (a false positive, aggravated by managed-machine PUA protection), and it's
    redundant with VSCode / Cursor / nvim. Add it yourself if you want it:
    `winget install Notepad++.Notepad++`.

!!! note "Managed / corporate machines"
    The **Managed machine** init toggle skips apps that org policy commonly
    blocks — **Grammarly** and **Tailscale** (its MSI fails with exit `1625`
    under policy). Leave the toggle off on a personal machine to install them.

Ask IT for Hack Nerd Font / Mono if glyphs are missing. No font package is installed automatically.

## AI agents

Enabled by **Install coding agents**:

- **Claude Code** — `Anthropic.ClaudeCode` via **winget** (the native Windows
  build; distinct from `Anthropic.Claude`, the desktop app under GUI apps).
  Upgraded with `just upgrade-winget`, not npm.
- **OpenCode** (`opencode-ai`), **Codex** (`@openai/codex`), **Copilot CLI**
  (`@github/copilot`) — installed globally via **npm** (provided by the WinGet `node`).
  On a corporate machine, npm may use an internal pull-through mirror because
  `registry.npmjs.org` is blocked. npm honours that configured registry; Bun does
  not, so `copilot-proxy` prefers npm for its private prefix. Diagnose the mirror
  with `npm view <package>@<version> version`, not `npm ping`; the matching
  symptom records are `copilot-api-connectionrefused-stale-bun-only-module`
  and `packagefeedproxy-npm-404-wrong-base-path` under `pitfalls/`.
- **Pi** (`@earendil-works/pi-coding-agent`) — installed through the same
  corporate-first npm policy into native Node's owned persistent prefix, always
  with `--ignore-scripts --no-bin-links`. A managed `pi.cmd` plus private
  `pia-pi.ps1` launcher
  resolve the package's declared `bin.pi` entrypoint directly, so unrelated npm
  `pi` shims are preserved. Migration of the exact deprecated predecessor
  `@mariozechner/pi-coding-agent` snapshots the previous package and shims and
  rolls them back if canonical installation fails. The wrapper blocks only
  self-inclusive Pi updates (`pi update`, `--self`, or `--all`); model- and
  extension-only updates still work. Use `just upgrade-npm-agents` for Pi itself
  so prefix, source policy, and rollback remain enforced.
  PowerShell installs an argv-preserving `pi` function that calls the private
  launcher directly. `pi.cmd` is a trusted interactive cmd.exe shim, like npm's
  own batch shims; automation with arbitrary argv should call
  `~/.config/powershell/bin/pia-pi.ps1` with a PowerShell argument array (or use
  `pia`, whose launcher avoids shell parsing).
- **Oh My Pi (`omp`)** — installed as the official prebuilt Windows binary by
  invoking `https://omp.sh/install.ps1` with `-Binary`. The install is accepted
  only when `%LOCALAPPDATA%\omp\omp.exe` exists and returns a non-empty successful
  `--version`. native Git's real `bin` directory is placed on PATH so the upstream
  installer can record its `bash.exe` for OMP shell features.
- **`pia`** — a chezmoi external fast-forwards
  `daviddwlee84/pi-agents` into `~/.local/share/pi-agents`; its `bin` directory is
  promoted in both PowerShell and native User PATH only when `bin/pia.cmd`
  exists. `PIA_PI_BIN` and `PIA_OMP_BIN` default to the owned launchers without
  replacing explicit user overrides. There is no scheduled refresh; run
  `just upgrade-pia` explicitly. The checkout is an immutable
  deployment mirror: `pia use` stores the selection in `~/.config/pi-agents`,
  while runtimes, sessions, and handoffs stay under `~/.local/state/pi-agents`.
  PowerShell caches `pia completion powershell` under
  `~/.cache/pwsh-init/pia.ps1`, keyed by both the launcher timestamp and the
  checkout's Git revision. After `just upgrade-pia`, open a new shell or run
  `reload`; `pia use <Tab>` then offers the combo IDs from the refreshed
  checkout without paying a Node startup on every completion.
  `gitleaks` is installed with this bundle because `pia handoff` uses it for the
  final local secret scan.
- **Codex native footer** — chezmoi non-destructively merges a provider-neutral
  status line (model/reasoning, fast mode, branch, context, tasks, directory)
  into `~/.codex/config.toml`. No fork or PATH shim; see
  [Codex status line](codex-status-line.md).
- **Codex lifecycle hooks** — every apply converges Herdr and optional peon-ping
  hooks into the inline `config.toml` representation. Legacy `hooks.json` is
  backed up and retired only when every entry is Herdr-owned; foreign hooks fail
  closed and remain untouched. Commands use PowerShell `-EncodedCommand` because
  Codex 0.144 on Windows wraps the whole hook through `cmd.exe /C`, which breaks
  nested quoted `-File "..."` paths. Review newly generated identities once with
  Codex `/hooks`; chezmoi never writes hook trust hashes.
- **OpenCode Desktop** — GUI companion to the `opencode-ai` CLI, via scoop
  (`Anomaly.OpenCode.Desktop`).
- **claude-hud** — a statusline HUD below the Claude Code prompt. One
  `run_onchange` merger (`.chezmoiscripts/run_onchange_after_25_claude_settings.ps1.tmpl`)
  independently deep-merges `~/.claude/settings.json` and the stable
  `~/.claude/plugins/claude-hud/config.json`, preserving live-only state in each.
  The latter enforces the managed **Full policy for claude-hud 0.8.0**: English
  labels, Expanded layout, a non-compact usage bar, activity plus
  token/usage/cost/speed/session timestamps/memory/cache/version indicators, and
  Git/Jujutsu state. Custom text, auth/provider fields, ordering, colors,
  thresholds, time/model formatting, external usage paths and future keys remain
  user-owned. The optional `~/.claude/claude-hud.json` per-config override is
  never touched and can intentionally shadow the managed base. The plugin
  self-installs from its marketplace on first launch; its guarded Git Bash
  status-line command runs with scoop's `node` and silently no-ops until the
  plugin cache exists. The settings overlay also enables
  `pyright-lsp` and sets `permissions.defaultMode: auto` plus
  `skipDangerousModePermissionPrompt`. **Restart Claude Code** after
  `chezmoi apply` to load a newly installed plugin. See
  [running multiple agents](claude-code-agents.md).
- **Desktop notifications** — `apprise` (`uv tool install --with pywin32 apprise`)
  fires native Windows toasts on Claude Code's **Notification** (needs your
  attention) and **Stop** (task finished) events, via a native-pwsh hook
  (`~/.claude/hooks/notify.ps1`) the settings overlay wires into `hooks`. Routing
  lives in `~/.config/apprise/apprise.yaml` — the `windows://` backend tagged
  `desktop`; add your own remote services (Discord/Slack/…) in the create-once
  `~/.config/apprise/custom.yaml`. Port of the parent repo's `notify.sh` +
  `apprise.yaml`.

The official **ChatGPT** desktop app installs via the Microsoft Store (see GUI
apps); **Codex** is the `@openai/codex` npm CLI above, not a Store app. SpecStory
now ships an official Windows CLI and installs with the coding-agent bundle.
The installer selects the latest stable release, verifies its published SHA-256,
and probes the binary before placing it in `~/.local/bin`. No Go build is needed.
The legacy `installSpecstoryBuild` key remains a standalone opt-in;
`just upgrade-specstory` upgrades it, and `just specstory-build` is a compatibility alias.

The SpecStory/dev-cli installer retries transient Windows file locks for up to five
seconds. Upgrades rename the previous binary aside, then publish the verified
release, restoring the previous binary if publication fails. Running sessions
keep their old version; new launches use the update. A locked
`*.exe.previous-<id>` backup stays beside the executable until a later successful
upgrade can clean it up. Persistent locks report the affected paths and fail the
explicit upgrade; package apply still records the failure and continues.

The repository/task dashboard installs as `~/.local/bin/dev-cli.exe`; PowerShell's
`dev-cli` alias and completion use that exact path. Bare `dev` keeps its existing
command resolution for internal DevTool. Older installations may have left a
`~/.local/bin/dev.exe`; the installer preserves it because the name alone does
not prove ownership. Inspect `Get-Command dev, dev-cli -All` after `reload`.


Herdr and herdr-plus temporarily inherit an enabled Windows static system proxy
when explicit proxy environment variables are absent. This makes native curl/Go
follow the same connection as PowerShell downloads; it does not change package
registries, persistent environment variables, or the public fallback policy.

## PowerShell modules (PSGallery)

- **PSFzf** — fzf key bindings (Ctrl+t files, Ctrl+r history).
- **AudioDeviceCmdlets** — absolute volume + mute for the `sysvol`/`sysmute` helpers.

## Opt-in dev stacks

Off by default; enable the matching init prompt:

| Toggle | Installs |
|---|---|
| Local LLM tools | Ollama (`Ollama.Ollama`) + LiteLLM (`uv tool install 'litellm[proxy]'`) |
| summarize | [`summarize`](https://github.com/steipete/summarize) — YouTube / podcast / web / PDF → LLM summary, defaulting to 繁體中文 output. No WinGet manifest, so it is an npm global (`@steipete/summarize`, Node 24+ from the baseline `nodejs-lts`) plus WinGet `ffmpeg`/`yt-dlp`/`tesseract`. `--cli claude|codex|gemini|pi` reuses an already-authenticated coding CLI instead of an API key. `~/.summarize/config.json` is a `modify_` overlay because summarize rewrites that file itself; wrappers `ytsum`/`sumq`/`suml`/`sumj` live in `profile.d/32_summarize.ps1`. Upgrade with `just upgrade-summarize`. See [summarize](summarize.md). |
| Tunnel tools | ngrok, cloudflared (WinGet) |
| IaC tools | Terraform, OpenTofu (WinGet) + Azure CLI & the `azure-devops` extension (`az devops`/`az repos`, winget) |
| OpenSSH server | Microsoft OpenSSH Server (sshd): preserves an existing Microsoft MSI install or installs the Windows capability, verifies the service/listener/firewall, and sets a real pwsh executable as the machine-wide default shell. Needs admin; see the checklist below. |
| herdr multiplexer | herdr, a native Windows terminal multiplexer (**stable 0.9.1+**). No WinGet manifest — installs via the hash-verified official herdr.dev installer; config managed at `~/.config/herdr/config.toml` (pwsh as the default shell). The independent personal-tools suite installs [`dev`](https://github.com/daviddwlee84/dev-cli) from its latest official Windows release with SHA-256 verification into `~\.local\bin`, exposed as `dev-cli` so Microsoft DevTool may keep `dev` (`prefix+d` dashboard; PowerShell completion), and herdr-plus (`prefix+y` Quick Actions / `prefix+O` Projects). WinGet Go is still installed for herdr-plus even when Extra runtimes is off. Apply installs missing dev-cli versions only; `just upgrade-dev` selects the latest release. Six low-frequency pane/workspace copy operations live under `prefix+y`; the interactive path picker stays on `prefix+p`. `prefix+alt+e` directly edits the existing non-empty `HERDR_CONFIG_PATH` target, or `~/.config/herdr/config.toml` by default, validates that exact file, and reloads the current server through its inherited socket; it never invokes chezmoi. Before opening the editor it makes a unique same-directory metadata-preserving backup. An editor or validation failure retains the rejected bytes as a restrictive `config.toml.invalid-*` sibling and atomically restores the prior valid target; a reload failure keeps the valid edited target and its backup. `$env:EDITOR` must name one blocking executable or wrapper — put arguments such as `code --wait` in the wrapper rather than the variable; when it is unset, the helper falls back to nvim, then explicitly waited Notepad. A later `chezmoi apply` can reassert the canonical `[theme]`, `[ui]`, `[terminal]`, and `[keys]` tables. Persistence is a separate manual, selective edit of `.chezmoitemplates/herdr/config.toml`; never use `chezmoi add` or `chezmoi re-add` on this `modify_` target, because those commands can replace/bypass the merger and import runtime-owned state. Every apply exports the installed Herdr binary's official skill into both agent skill roots. See [rationale](rationale.md#terminal-multiplexer-wezterm-stable-default-herdr-native-beta). |
| Clink (cmd.exe) | [Clink](https://chrisant996.github.io/clink/) (WinGet) — Bash-style line editing for `cmd.exe`, so **starship** + **zoxide** + **fzf** work in the DOS prompt. Reuses the shared `starship.toml`; registers a per-user cmd AutoRun, deploys our `starship.lua`, and fetches the community `clink-zoxide` / `clink-fzf` bridges into `%LocalAppData%\clink`. pwsh stays the default — this is an opt-in secondary shell with prompt + nav parity only. See [rationale](rationale.md#powershell-7-default-cmdexe-optional-via-clink) & [Shell](shell.md#cmdexe-via-clink). |
| try (ephemeral workspaces) | [`try`](https://github.com/tobi/try) via `gem install try-cli` (ruby installed if absent). Dated `~/src/tries/YYYY-MM-DD-name` trial dirs + a fuzzy selector; `tri <git-url>` clones into one. The pwsh command is **`tri`** (`try` is a reserved keyword — bareword `try` won't parse; `& try` works). See [Shell](shell.md#try). |
| translate | Requires a separately approved native package. |
| Rime input method | [Weasel / 小狼毫](https://github.com/rime/weasel) (`Rime.Weasel`), Rime for Windows, registered as **Traditional Chinese**. Machine-scope NSIS installer, so applying raises a **UAC prompt**. The `*.custom.yaml` under `%APPDATA%\Rime` is chezmoi-managed and the engine-level part is **shared byte-for-byte with the macOS/Linux repo** (Squirrel / ibus-rime). See [Input method](input-method.md). |

### OpenSSH server: inspect, enable, verify

OpenSSH is opt-in. Inspect it first from the chezmoi source directory; check-only
mode does not install a capability, change a service/firewall/registry value, or
request elevation:

```powershell
pwsh -NoProfile -File .\scripts\enable-sshd.ps1 -CheckOnly
```

Then use a **local elevated pwsh window** and keep it open until a second host has
proved a new connection works:

```powershell
just enable-sshd
```

The helper detects a usable Microsoft OpenSSH MSI/service before considering the
Windows capability, so it never installs a competing server merely because the
capability reports `NotPresent`. Use a machine-wide native PowerShell 7 for the SSH default shell.
`DefaultShellCommandOption` is reported but deliberately left untouched; verify
command mode on the installed OpenSSH version instead of copying a historical
registry value.

An existing compatible TCP/22 rule is preserved and any broad scope is reported,
not silently rewritten during a remote session. If no compatible rule exists,
the helper creates only an inbound Domain/Private + `LocalSubnet` rule. Local
readiness also requires an **active** Private or DomainAuthenticated network;
Public-only or incomplete firewall/network inspection fails closed with Windows
Settings guidance. The helper never opens Public, changes the network category,
edits `sshd_config`, or provisions `authorized_keys`. `just enable-sshd` exits
nonzero unless all local readiness checks pass; the embedded chezmoi run remains
nonfatal so one optional setup failure cannot abort the full apply.

From another host, prove all three behaviors before closing the elevated window:

```powershell
ssh windows-host '$PSVersionTable.PSEdition; $PSVersionTable.PSVersion; [Environment]::ProcessPath'
ssh windows-host 'exit 23'
$LASTEXITCODE  # must be 23
ssh -t windows-host
```

A local failure restores the prior `DefaultShell` exactly and removes only a
firewall rule created by that invocation. If the external test fails, restore the
captured prior registry state from the still-open local elevated window; do not
remove a value that existed before setup.

## Package registries

One shared policy is applied both at install time and in interactive shells
(`profile.d/05_mirrors.ps1`):

- **Managed machines** route pip/uv through the company PyPI pull-through
  registry and npm through the company npm pull-through registry. The PyPI path
  ultimately serves artifacts from the corporate Azure Artifacts backend. IT
  provisions NuGet separately, so the dotfiles do not rewrite it.
- **China mirrors** apply only on non-managed machines: pip/uv use Tsinghua,
  npm uses npmmirror, RubyGems uses Ruby China, Go uses goproxy.cn, and rustup
  uses rsproxy. WinGet runtime downloads are unaffected.
- No company Go, Rust, or Ruby registry was discovered, so managed machines
  leave those ecosystems at their existing defaults.

Managed policy wins when both machine toggles are true. A separate
`allowPublicPackageFallback` prompt is **off by default**. When enabled on a
managed machine, repo-owned npm agent installs/updates and uv dependency
resolution (Apprise, LiteLLM, Herdr tomlkit, and docs commands) try the corporate
source first. A timeout, temporary network failure, or explicit HTTP 5xx may
trigger exactly one source-isolated retry against public PyPI/npm. Authentication
or policy errors (401/403), TLS/certificate failures, 404/package absence, rate
limits, solver/build errors, and local permission failures never fall back.

Corporate and public indexes are never configured together. Each attempt clears
extra index/registry inputs in its child process, preserves the parent shell and
cache, and reports the retry explicitly. Switching source modes also removes only
known endpoint values emitted by earlier repo versions; every other user/IT
value survives, and `local.ps1` remains the final interactive override.

## Television (tv) channels

Custom pickers under `%APPDATA%\television\cable\` (run `tv` to browse, or `tv <name>`):

| Channel | What |
|---|---|
| `aliases` | PowerShell aliases & functions (cached at shell startup) |
| `git-ops` | common git commands → Enter copies to clipboard |
| `ports` | listening TCP ports → Ctrl+K kills the owning process |
| `kill-process` | processes by memory → Enter/Ctrl+K kill, Ctrl+D force-kill |
| `apps` | launch an app from Start Menu shortcuts |
| `channels` | browse every tv channel by description → Enter opens the selected one |
| `translate` | translation history → Enter copies the translation, Ctrl+Y the original, Ctrl+S speaks it (opt-in `translate`) |

## Upgrades

Install and upgrade are separate. `chezmoi apply` only installs what's missing;
upgrades are explicit:

```powershell
just upgrade-winget    # winget upgrade --all
just upgrade-npm-agents # Pi/OpenCode/Codex/Copilot; close them first (Windows locks executables)
just upgrade-omp       # rerun the official -Binary installer, then verify omp.exe
just upgrade-pia       # refresh the chezmoi external checkout
just upgrade-agents    # aggregate the three commands above
just upgrade-dev       # verified official Windows dev-cli release (personal suite)
just upgrade-herdr     # verified official installer + matching global skill (run outside Herdr)
just upgrade-yazi-plugins # winget upgrade --exact --id sxyazi.yazi, then ya pkg upgrade
just upgrade-summarize # npm update -g @steipete/summarize (opt-in tool; not in `just upgrade`)
```

The agent upgrades are deliberately not dependencies of bare `just upgrade`:
Windows may lock a running CLI or OMP binary, and `pia` should not move to a new
combo revision in the middle of an active session.

## Personal tools

The verified dev-cli release retains its own lifecycle. The other personal tools
and Pueue have no approved WinGet mapping. They are reported rather than installed
from an unapproved source. See `scripts/winget-tools.ps1` for the CLI catalog.

## GUI clients and Herdr 2 (Sheprd, Herdr App, herdr-core)

Herdr now has **two runtimes that do not share sessions**: Herdr 1 (the
`herdr` TUI above, with the third-party [Sheprd](https://sheprd.org/) GUI and
iOS clients) and Herdr 2 (`herdr-core` / `hc` with the official
[Herdr App](https://herdr.dev/)). They install alongside each other. Every
install below is **install-only**: existing copies are skipped, apply never
launches an app or enables launch at login, and failures join the package
summary. Each upstream PowerShell installer is pinned by commit and SHA-256
and runs in its own pwsh process; it then verifies its release payload.

| Component | Gate | Arch | Install location | Updates |
|---|---|---|---|---|
| herdr-core (`hc`) | `installHerdr` | x64 only (ARM64 skips) | `%LOCALAPPDATA%\Programs\herdr-core` (+ `hc.exe`, user PATH) | `just upgrade-herdr-core` (`hc update`; terminals keep running) |
| Sheprd (formerly Herdr UI) | `installHerdr` + `installWindowsApps` | x64 / ARM64 | `%LOCALAPPDATA%\Programs\Herdr UI` (`sheprd.exe` + legacy `herdr-gpui.exe`) | in-app **Check for Updates** |
| Herdr App | `installHerdr` + `installWindowsApps` | x64 only | `%LOCALAPPDATA%\Programs\herdr-app` | in-app (Settings > Updates) |

`installHerdr` defaults on for workstation and off for minimal. herdr-core
templates and quoted shell commands need `sh` on PATH (Git for Windows).

**Sheprd** connects to the Herdr 1 daemon; TUI and GUI share sessions. The
rename kept the install directory, AppUserModelID `so.pen.herdr-gpui`,
settings, sign-ins and paired machines. The Start menu shortcut is now
**Sheprd** (`sheprd-launcher.exe`, no console window), and Explorer gains
**Open in Sheprd**. Its GUI supports ARM64, but the native Windows ARM64
daemon remains less tested upstream. `just upgrade-herdr` only updates the
Herdr 1 daemon and its skill.

**Herdr App** runs its terminals in herdr-core: closing the window leaves
them running. Usage telemetry is on by default (Settings > Privacy). Mods are
trusted code, not sandboxed.

### Herdr App config (`~/.config/herdr-app`)

Deployed only where the app installs (`installHerdr` + `installWindowsApps`,
x64). Only user-owned files are managed, with the same semantics and
byte-identical fragments as the parent repo:

| File | Managed as |
|---|---|
| `keys.json` | `modify_` overlay (`modify_keys.json.ps1.tmpl`): adds the [tmux-prefix](https://herdr.dev/mods/herdrdev/tmux-prefix/) keys, preserves the rest |
| `settings.json` | `modify_` overlay: `appearance`, `minimum_contrast`; the rest stays app-owned |
| `mods/tmux-prefix/` | vendored unchanged from `herdrdev/herdr-layout-examples` (pinned) |

An empty or missing file is left for Herdr to create with its defaults; the
next apply merges. Invalid JSON is passed through untouched. The merge engine
is `scripts/herdr-app-json-merge.ps1`. In app terminals, Ctrl+B opens the
tmux-style prefix hint. The herdr TUI also uses Ctrl+B: press **Ctrl+B Ctrl+B**
to pass a literal prefix through.
