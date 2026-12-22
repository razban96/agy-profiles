# agy-profiles

Isolated multi-account profiles for **Google Antigravity CLI (`agy`)** on Windows — with shared skills, rules, settings, and MCP config.

> [!WARNING]
> **Disclaimer (`AGY_CLI_FORCE_FILE_TOKEN_STORAGE=1`):** Profile isolation relies on the undocumented internal environment variable `AGY_CLI_FORCE_FILE_TOKEN_STORAGE=1`, verified on Windows **`agy` 1.6.2**. Future `agy` releases may change, rename, or remove this behavior. Review Google Antigravity's Terms of Service and test on a non-critical account before relying on this for critical workflows.

---

## What It Solves

On Windows, `agy` 1.6.x has two friction points when juggling multiple accounts (for example `work`, `personal`, and `client`):

1. **Windows Credential Manager collision:** Even when `USERPROFILE` and `HOME` are redirected, `agy` stores OAuth credentials under a single Credential Manager entry (`gemini:antigravity-unified`). Signing into a second account silently overwrites the first.
2. **Local server collision & `--no-server` ordering:** Concurrent sessions can collide on a shared local server process. `agy` requires `--no-server` **before** subcommands (e.g. `agy --no-server login`, not `agy login --no-server`).

`agy-profiles` gives every named profile its own isolated home directory (`C:\Users\<you>\.agy-profiles\<name>`), forces file-based OAuth token storage (`AGY_CLI_FORCE_FILE_TOKEN_STORAGE=1`), prepends `--no-server` automatically (unless `--server` or `--no-server` is already passed), and links your shared configuration so you only maintain skills, rules, and MCP definitions once. Your `default` profile continues to use Windows Credential Manager untouched.

---

## Architecture

```text
C:\Users\<you>\.gemini\                 C:\Users\<you>\.agy-profiles\<name>\
├── skills\            ── Junction ───► ├── .gemini\skills\              (shared)
├── GEMINI.md          ── Link/Copy ──► ├── .gemini\GEMINI.md            (shared)
├── settings.json      ── Link/Copy ──► ├── .gemini\settings.json        (shared)
└── config\                             ├── .gemini\config\
    ├── skills\        ── Junction ───► │   ├── skills\                  (shared)
    └── mcp_config.json── Link/Copy ──► │   └── mcp_config.json          (shared)
                                        │
                                        ├── .gemini\antigravity-cli\
                                        │   └── settings.json            (copy-once)
                                        ├── .gemini\antigravity-oauth-token-unified*  (isolated)
                                        ├── .gemini\conversations\       (isolated)
                                        ├── .gemini\brain\               (isolated)
                                        └── .gemini\conversation_summaries.db (isolated)

default profile ──► Windows Credential Manager (gemini:antigravity-unified)
<name>  profile ──► USERPROFILE + HOME + AGY_CLI_FORCE_FILE_TOKEN_STORAGE=1 + --no-server
```

- **Shared directory links (`skills`, `config\skills`):** Created as NTFS **Junctions** (no admin rights or Developer Mode required). If `C:\Users\<you>\.agents\skills` exists, it is preferred as the canonical skills target.
- **Shared file links (`GEMINI.md`, `settings.json`, `config\mcp_config.json`):** Tries **SymbolicLink** first; if privilege/Developer Mode is unavailable, automatically falls back to **HardLink** (same drive) or **Copy** (cross-drive).
- **Isolated per profile:** OAuth token files (`antigravity-oauth-token-unified*`), `conversations\`, `brain\`, `conversation_summaries.db`, and copy-once `antigravity-cli\settings.json`.
- **Custom root:** Set `$env:AGY_PROFILES_ROOT` to store profiles elsewhere (e.g. `D:\agy-profiles`).

---

## Requirements

- **Windows 10 / 11**
- **PowerShell 7+** (`pwsh`)
- **Google Antigravity CLI** (`agy.exe`) on `PATH`
- **Windows Terminal (`wt.exe`)** — *optional*, required only for `agy-tab` and `agy-win`
- **Windows Developer Mode** — *optional*, enables live file SymbolicLinks (especially cross-drive) instead of the automatic HardLink/Copy fallback

---

## Install & Uninstall

### Install

```powershell
git clone https://github.com/razban96/agy-profiles.git
cd agy-profiles
.\install.ps1
```

Reload your profile (or open a new `pwsh` window):

```powershell
. $PROFILE
```

`install.ps1` is idempotent and inserts a clearly marked `# >>> agy-profiles >>>` / `# <<< agy-profiles <<<` block into `$PROFILE`. Useful options:

- `-ProfilePath <path>` — target a custom PowerShell profile file
- `-Copy` — copy the module into your user `PSModulePath` instead of importing from the repo directory
- `-ModuleInstallDir <path>` — override the copy destination
- `-WhatIf` — preview changes without editing `$PROFILE`

### Uninstall

```powershell
.\uninstall.ps1
```

Removes only the marked `agy-profiles` block from `$PROFILE` without touching anything else or deleting your profile data. Supports `-ProfilePath` and `-WhatIf`.

---

## Quick Start & Saving Accounts

```powershell
# 1. Initialize and sign in to your first isolated profile
agy-profile-init work
agy-profile work login

# 2. Or use headless/incognito auth to pick the exact Google account
agy-profile personal login --no-browser

# 3. Verify all profiles, auth files, and link health
agy-status
```

Your existing `default` login in Windows Credential Manager remains untouched. You can run `agy-profile work`, `agy-profile personal`, and `agy` (`default`) side-by-side in separate terminals.

---

## Command Reference

| Command | Key Flags / Usage | Description |
| :--- | :--- | :--- |
| `agy-profile-init` | `<name>`, `-All`, `-Relink`, `-Quiet` | Creates profile directory structure, shared links (Junction / Symlink / HardLink / Copy), and copy-once `antigravity-cli\settings.json`. `-Relink` backs up regular files (`.bak.<ts>`) before relinking. |
| `agy-profile` | `<name> [agy args...]` | Runs `agy.exe` inside `<name>` with redirected `USERPROFILE`/`HOME`, `AGY_CLI_FORCE_FILE_TOKEN_STORAGE=1`, and `--no-server` prepended before subcommands. Supports short-flag pass-through (`-p`, `-c`, `-i`, `-r`). |
| `agy-use` | `<name> [-Start] [-AgyArgs <args[]>]` | Binds `agy`, updates the prompt (`[agy:<name>]`), and sets `$env:AGY_ACTIVE_PROFILE` in the current shell session. `-Start` launches `agy` immediately; `off`/`clear`/`none` unbinds. |
| `agy-unuse` | *(none)* | Restores the previous `agy` function, original `prompt`, and clears `$env:AGY_ACTIVE_PROFILE`. |
| `agy-tab` | `<name>` / `-All`, `-IncludeDefault`, `-Split`, `-Dir <path>`, `-AgyArgs <args[]>`, `-NoStart`, `-DryRun` | Opens one or more profiles in Windows Terminal (`wt.exe`) tabs or split panes. |
| `agy-win` | `<name>`, `-Dir <path>`, `-AgyArgs <args[]>`, `-NoStart`, `-DryRun` | Opens a profile in a new Windows Terminal (`wt.exe`) window. |
| `agy-profiles-status` | `[-Name <names[]>] [-SkipUsage] [-TimeoutSec <sec>]` *(alias: `agy-status`)* | Shows `default` and named profiles with account email, quota usage (`Weekly`, `FiveHour`, `ClaudeGPT`), and shared link health (`OK (x/y)`, `OK (x/y, N hardlink)`, or `WARN: ...`). |
| `agy-profile-rm` | `<name> [-WhatIf] [-Confirm:$false]` | Safely removes a named profile (`ConfirmImpact = 'High'`) by unlinking reparse points first and verifying none remain before recursive delete. Refuses `default` and path-traversal names. |

---

## Workflows & Examples

### Short-flag pass-through

`agy-profile` intentionally avoids `[CmdletBinding()]` so PowerShell does not intercept `agy.exe` short flags:

```powershell
agy-profile work -p "Summarize git diff"
agy-profile work -c                           # continue last session
agy-profile personal -i "Explain this error"  # interactive initial prompt
agy-profile client -r                         # resume session
```

### Bind a terminal session

```powershell
agy-use work -Start
# Prompt changes to [agy:work] ...
agy -p "Check failing tests"
agy-unuse
```

### Multi-tab & multi-window (Windows Terminal)

```powershell
# Open tabs for every initialized profile
agy-tab -All

# Open a split pane for work in a specific repo
agy-tab work -Split -Dir C:\code\my-app

# Launch with prompt args containing semicolons (safely wrapped with -EncodedCommand)
agy-tab work -Dir C:\code\my-app -AgyArgs '-p','run tests; summarize failures'

# Open tabs for every initialized profile (plus default)
agy-tab -All -IncludeDefault

# Open a new window for personal
agy-win personal -Dir C:\code\my-app

# Preview the exact wt.exe command without launching
agy-tab work -Dir C:\code\my-app -AgyArgs '-p','check tests' -DryRun
```

---

## Security & Safe Removal

- **Non-traversing removal:** `agy-profile-rm` unlinks every reparse point (Junction and SymbolicLink) inside the profile directory **without traversing into targets**, double-checks that zero reparse points remain, and only then removes the directory contents. Your shared `skills\`, `GEMINI.md`, `settings.json`, and `mcp_config.json` are never deleted.
- **Guardrails:** `agy-profile-rm` refuses to delete `default`, rejects path traversal names (e.g. `..\foo`, `a/b`, `.`), and supports `-WhatIf`.
- **No secrets stored in this repo:** Token files stay strictly inside each profile's isolated folder; MCP OAuth tokens are isolated per profile even though `mcp_config.json` is shared.

---

## Documentation

- **Quick-reference PDF (2-page A4):** [`docs/agy-profiles-cheatsheet.pdf`](docs/agy-profiles-cheatsheet.pdf)
- **Troubleshooting guide:** [`docs/TROUBLESHOOTING.md`](docs/TROUBLESHOOTING.md) (Developer Mode, HardLink vs. SymbolicLink vs. Copy, `--no-server` ordering, missing `wt.exe`, login collisions, `AGY_PROFILES_ROOT`, MCP OAuth tokens)

---

## Development & Tests

```powershell
# Lint
Invoke-ScriptAnalyzer -Path . -Recurse -Settings ./PSScriptAnalyzerSettings.psd1

# Test (fully isolated in $TestDrive — never touches real profiles)
Invoke-Pester ./tests/AgyProfiles.Tests.ps1 -Output Detailed
```

---

## License

[MIT License](LICENSE) © 2026 `razban96`
