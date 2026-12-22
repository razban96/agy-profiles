# Troubleshooting — `agy-profiles`

Common issues and fixes when running isolated Google Antigravity CLI (`agy`) profiles on Windows.

---

## 1. Symbolic link errors & Windows Developer Mode

On Windows, creating file **SymbolicLinks** normally requires either an elevated PowerShell prompt or **Windows Developer Mode**.

### Automatic fallback behavior

`agy-profile-init` handles link creation gracefully without requiring admin rights:

| Resource | Primary Link Type | Fallback (if privilege denied) | Live Updates? |
| :--- | :--- | :--- | :--- |
| Directories (`skills`, `config\skills`) | **Junction** | *(None needed — junctions work without admin/Developer Mode)* | Yes |
| Files (`GEMINI.md`, `settings.json`, `config\mcp_config.json`) on same drive | **SymbolicLink** | **HardLink** (`[HARDLINK]`) | Yes (same NTFS inode) |
| Files across different drives | **SymbolicLink** | **Copy** (`[WARN] Copied ...`) | No (re-run `agy-profile-init -Relink` after edits) |

### Enabling Windows Developer Mode (optional)

If you prefer true live SymbolicLinks (especially when `AGY_PROFILES_ROOT` is on a different drive from `%USERPROFILE%`):

1. Open **Settings → System → For developers** (Windows 11) or **Settings → Update & Security → For developers** (Windows 10).
2. Turn **Developer Mode** **On**.
3. Re-link existing profiles so copies/hardlinks are replaced cleanly:

```powershell
agy-profile-init -All -Relink
```

Existing regular files are backed up with a timestamped `.bak.<timestamp>` suffix before linking.

### HardLink caveats

- HardLinks only work within the **same NTFS volume** (for example, both on `C:\`).
- Some editors perform "atomic save" (write to temp file, rename over target), which can break a HardLink so the profile copy stops tracking edits. If you notice drift, run `agy-profile-init -All -Relink` or enable Developer Mode to use SymbolicLinks.

---

## 2. `--no-server` flag ordering

Windows `agy` expects `--no-server` **before** subcommands (for example, `agy --no-server login`, not `agy login --no-server`).

`agy-profile` automatically prepends `--no-server` when invoking `agy.exe` (for both `default` and named profiles, unless `--server` or `--no-server` is already passed), preventing concurrent sessions from colliding over a shared local background server process.

If you invoke `agy.exe` manually with redirected `USERPROFILE`/`HOME`:

```powershell
$env:USERPROFILE = "C:\Users\<you>\.agy-profiles\work"
$env:HOME        = $env:USERPROFILE
$env:AGY_CLI_FORCE_FILE_TOKEN_STORAGE = "1"
agy --no-server login
```

Always confirm `--no-server` precedes subcommands (`login`, `logout`, etc.).

---

## 3. Windows Terminal (`wt.exe`) is missing

`agy-tab` and `agy-win` launch tabs, split panes, and new windows using Windows Terminal (`wt.exe`).

- **Install Windows Terminal:** install from the Microsoft Store or via winget:
  ```powershell
  winget install --id Microsoft.WindowsTerminal -e
  ```
- **Verify it is on `PATH`:**
  ```powershell
  Get-Command wt.exe
  ```
- **Alternative without `wt.exe`:** you can still run multiple accounts side-by-side in separate plain `pwsh.exe` windows using `agy-use <name> -Start` or `agy-profile <name>`.

---

## 4. Login collisions, wrong account, or signing out

### Why collisions happen without `agy-profiles`

Even when `USERPROFILE` and `HOME` are redirected, Windows `agy` 1.6.x stores OAuth credentials in **Windows Credential Manager** under the single target `gemini:antigravity-unified`. Signing into a second account overwrites the first.

`agy-profiles` avoids this by setting `AGY_CLI_FORCE_FILE_TOKEN_STORAGE=1` for named profiles so each profile writes its own OAuth token file inside its isolated directory (`antigravity-oauth-token-unified*`). Your `default` profile keeps using Windows Credential Manager untouched.

### Checking which profile is logged in

```powershell
agy-status
```

Verify each profile shows its own account / token status and healthy shared links (`OK (x/y)`).

### Accidentally signed into the wrong account inside a profile

1. Run logout inside **that** profile only:
   ```powershell
   agy-profile work logout
   ```
2. Sign back in with the intended account:
   ```powershell
   agy-profile work login
   # or headless / copy-paste URL:
   agy-profile work login --no-browser
   ```
3. Confirm with `agy-status`.

### Resetting a broken profile cleanly

To wipe a single named profile without touching `default` or your shared `~/.gemini` files:

```powershell
agy-profile-rm work            # prompts for confirmation (ConfirmImpact = High)
agy-profile-init work
agy-profile work login
```

`agy-profile-rm` unlinks all reparse points (Junctions and SymbolicLinks) **before** removing the profile folder, so your real shared `skills/`, `GEMINI.md`, `settings.json`, and `mcp_config.json` are never deleted.

### Browser opens signed into the wrong Google session

Use `--no-browser` and paste the printed authorization URL into an incognito window or the browser profile belonging to that account:

```powershell
agy-profile client login --no-browser
```

---

## 5. Custom storage location (`AGY_PROFILES_ROOT`)

By default, profiles live at `C:\Users\<you>\.agy-profiles`. To store profiles on another drive (for example, `D:\agy-profiles`):

```powershell
# Current session
$env:AGY_PROFILES_ROOT = 'D:\agy-profiles'

# Persist for your user account (restart terminal afterward)
[Environment]::SetEnvironmentVariable('AGY_PROFILES_ROOT', 'D:\agy-profiles', 'User')
```

Notes:
- If `AGY_PROFILES_ROOT` is on a different drive from `C:\Users\<you>\.gemini`, file links will fall back to copies unless Windows Developer Mode is enabled (directory junctions still work cross-volume).
- Re-run `agy-profile-init -All -Relink` after moving an existing root directory.

---

## 6. MCP OAuth tokens are isolated per profile

`config\mcp_config.json` is **shared** (linked from your base `.gemini` folder), so all profiles see the same MCP server definitions. However, **MCP OAuth tokens and local session state** are stored inside each profile's isolated home directory.

If an MCP server requires browser OAuth (for example, GitHub, Google Workspace, or Linear), you will need to authorize it once per profile the first time you use it in that profile. This is intentional — it lets `work` and `personal` authenticate against different tenants/accounts on the same MCP server.

---

## 7. `AGY_CLI_FORCE_FILE_TOKEN_STORAGE=1` stopped working after an `agy` update

`AGY_CLI_FORCE_FILE_TOKEN_STORAGE=1` is an **undocumented internal flag** verified on Windows `agy` 1.6.2. A future `agy` release could rename, gate, or remove it.

Symptoms after updating `agy`:
- Running `agy-profile work login` overwrites `default`'s Credential Manager entry.
- `agy-status` stops detecting per-profile token files.

What to do:
1. Avoid signing in across multiple profiles until you verify isolation on a test profile.
2. Check the installed version with `agy --version`.
3. Check the repository issues / releases at `https://github.com/razban96/agy-profiles` for updates or workarounds.

---

## 8. `agy-tab` / `agy-win` arguments with semicolons (`;`) or quotes

Windows Terminal (`wt.exe`) treats `;` as a command separator. `agy-tab` and `agy-win` automatically wrap `AgyArgs` using PowerShell `-EncodedCommand` (Base64 UTF-16LE) so semicolons, spaces, and quotes pass through safely.

Use `-DryRun` to inspect the exact generated `wt.exe` command before launching:

```powershell
agy-tab work -Dir 'C:\code\my-app' -AgyArgs '-p','run tests; summarize' -DryRun
```

---

## 9. `agy-use` prompt or function seems stuck

Run:

```powershell
agy-unuse
```

This restores the original `prompt` function, restores or removes `Function:\agy`, and clears `$env:AGY_ACTIVE_PROFILE`. Opening a fresh PowerShell tab also starts completely unbound.
