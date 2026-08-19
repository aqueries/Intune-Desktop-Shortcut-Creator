# Based on ShortCut_CreatorV2 by Shehab1Noaman
# Source: https://github.com/Shehab1Noaman/Community/tree/main/ShortCut_CreatorV2

All original credit for the concept and the V2 implementation goes to **Shehab1Noaman**.
This repository is a fork/extension of that work, kept here so improvements can be tracked
separately. Please refer to the upstream repository for the canonical original version.

---

## Intune Desktop Shortcut Creator

A PowerShell + WinForms tool that packages desktop shortcuts (and arbitrary files/folders)
into `.intunewin` Win32 apps ready for upload to Microsoft Intune. It generates the install,
uninstall and detection scripts for you, then runs `IntuneWinAppUtil.exe` to produce the
package.

### What it produces

For a given application/shortcut name, the tool creates:

| File | Purpose |
| --- | --- |
| `Install_<Name>.ps1` | Deploys the shortcut/file to the target machine |
| `Uninstall_<Name>.ps1` | Removes the shortcut/file |
| `Detection_<Name>.ps1` | Intune detection rule (checks version `.ini` + deployed item) |
| `<Version>.ini` | Version stamp used by the detection script |
| `IntuneInstructions_<Name>.txt` | The exact Install/Uninstall commands to paste into Intune |
| `<Name>.intunewin` | The packaged Win32 app |

### Deployment paths used on the endpoint

- Shortcuts: `C:\Users\Public\Desktop`
- Icons: `C:\ProgramData\ShortcutsIcons`
- Version stamps: `C:\ProgramData\ShortcutsVersion\<Name>`

### Supported modes

1. **Create Shortcut** — target can be a URL, a local file path, or an MS Store app ID (`msapp`).
2. **Copy File/Folder** — copies a chosen file or folder to the endpoint and manages it as a Win32 app.


---

## Workspaces

Each shortcut lives in its own **workspace folder**. The script asks you to pick that folder
before the main window opens (the folder browser can create a new one). If the folder already
contains a workspace, its settings and assets are loaded straight back into the GUI, so
rebuilding or bumping the version of an existing package is a matter of opening its folder.

```
<Workspace>\
  workspace.json          Saved configuration for this shortcut
  Assets\
    <Name>.ico            Icon, imported from wherever you browsed to
    Payload\<item>        The file or folder to copy (copy mode)
  Build\                  Staging folder handed to IntuneWinAppUtil.exe (rebuilt every run)
  Output\                 .intunewin, Detection_<Name>.ps1, IntuneInstructions_<Name>.txt
  Logs\                   One log file per packaging run
```

Assets you browse to are **copied into** `Assets\`, so the workspace stays self-contained and
can be moved or committed elsewhere without breaking. Paths in `workspace.json` are relative
to the workspace root.

The workspace is also the output location: `Output\` receives the finished `.intunewin`, the
detection script and the Intune instructions file.

### Opening a folder that is not yet a workspace

A folder with no `workspace.json` is treated as new. The app/shortcut name is seeded from the
folder name, and if the folder already holds a `.ico` (in `Assets\` or the root) or an item in
`Assets\Payload\`, those are picked up automatically.

### Buttons

- **Save Workspace** — imports the assets and writes `workspace.json` without packaging.
- **Generate Package** — saves the workspace, then rebuilds `Build\` and produces the
  `.intunewin` in `Output\`. A previous `.intunewin` for the same name is replaced.
- **Open Workspace...** — choose or create the workspace folder. The main window opens first;
  nothing can be saved or packaged until a workspace is open, so **Save Workspace** and
  **Generate Package** stay disabled until then. Once one is open the button reads **Change...**
  and switches to a different workspace without restarting the script.

---

## Version in this repository

| File | Notes |
| --- | --- |
| `ShortCut_CreatorV3.1.ps1` | Current version — workspace-based: one folder per shortcut holding its config, assets and output |

Earlier versions (the V2 script/EXE and V3) have been removed. The original V2 implementation
is still available in the
[upstream repository](https://github.com/Shehab1Noaman/Community/tree/main/ShortCut_CreatorV2).

`IntuneWinAppUtil.exe` (Microsoft's Win32 Content Prep Tool) must sit in the same directory
as the script — the script exits with an error if it is missing.

---

## Requirements

- Windows with PowerShell 5.1 (WinForms / `System.Drawing`)
- `IntuneWinAppUtil.exe` in the script directory
- Permission to write to the chosen workspace folder

## Usage

```bash
powershell.exe -ExecutionPolicy Bypass -File ".\ShortCut_CreatorV3.1.ps1"
```

Pick the workspace folder when prompted, fill in the GUI (name, version, target, icon), then
press **Generate Package**. The `.intunewin`, detection script and Intune instructions land in
the workspace `Output` folder, with a log of every step in `Logs`.

### In Intune

Create a new **Windows app (Win32)**, upload the `.intunewin`, then set:

- **Install command:** `powershell.exe -ExecutionPolicy Bypass -File ".\Install_<Name>.ps1"`
- **Uninstall command:** `powershell.exe -ExecutionPolicy Bypass -File ".\Uninstall_<Name>.ps1"`
- **Detection rule:** custom script → upload `Detection_<Name>.ps1`

These exact commands are also written to `IntuneInstructions_<Name>.txt` for each package.

---

## Changes from the original

- Consolidated the multi-step popup wizard into one GUI form
- Added input validation (required fields, URL format checks) before packaging starts
- Added structured logging with a fallback when the log file cannot be written
- Wrapped file/folder dialogs in error handling instead of failing silently
- Added folder selection to the copy mode
- Reorganised around per-shortcut workspace folders that store the config, assets and output
- Assets are imported into the workspace so it is self-contained and reusable
- Reopening a workspace reloads its settings and assets into the GUI
- Build staging moved out of `%TEMP%` and into the workspace, and is kept for inspection
- Replaced the legacy folder-tree browser with the modern Explorer folder picker
- Fixed the exit-code check that never fired, so failed packaging is now reported

## Planned improvements

- [ ] Per-user (`%APPDATA%`) shortcut option alongside Public Desktop
- [ ] Start Menu shortcut support
- [ ] Batch/CSV-driven packaging for multiple shortcuts in one run
- [ ] Command-line/unattended mode with no GUI
- [ ] Auto-download of `IntuneWinAppUtil.exe` if not present

## License

Follows the licensing of the upstream project. See the
[original repository](https://github.com/Shehab1Noaman/Community/tree/main/ShortCut_CreatorV2)
for details.
