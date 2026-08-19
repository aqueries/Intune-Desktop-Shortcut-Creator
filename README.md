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

## Versions in this repository

| File | Notes |
| --- | --- |
| `ShortCut_CreatorV2.ps1` | Original upstream script (multi-popup wizard flow) |
| `ShortCut_CreatorV2.EXE` | Original compiled upstream build |
| `ShortCut_CreatorV3.ps1` | Rewritten as a single consolidated GUI with logging and validation |
| `ShortCut_CreatorV3.1.ps1` | V3 plus file **or** folder selection when copying (V3 was file-only) |

`IntuneWinAppUtil.exe` (Microsoft's Win32 Content Prep Tool) must sit in the same directory
as the script — the script exits with an error if it is missing.

---

## Requirements

- Windows with PowerShell 5.1 (WinForms / `System.Drawing`)
- `IntuneWinAppUtil.exe` in the script directory
- Permission to write to the chosen output folder

## Usage

```bash
powershell.exe -ExecutionPolicy Bypass -File ".\ShortCut_CreatorV3.1.ps1"
```

Fill in the GUI (name, version, target, icon, output folder), then submit. The `.intunewin`
file and the detection script are copied to your chosen output folder, alongside a log file
recording every step.

### In Intune

Create a new **Windows app (Win32)**, upload the `.intunewin`, then set:

- **Install command:** `powershell.exe -ExecutionPolicy Bypass -File ".\Install_<Name>.ps1"`
- **Uninstall command:** `powershell.exe -ExecutionPolicy Bypass -File ".\Uninstall_<Name>.ps1"`
- **Detection rule:** custom script → upload `Detection_<Name>.ps1`

These exact commands are also written to `IntuneInstructions_<Name>.txt` for each package.

---

## Changes from the original

- Consolidated the multi-step popup wizard into one GUI form (V3)
- Added input validation (required fields, URL format checks) before packaging starts
- Added structured logging with a fallback when the log file cannot be written
- Wrapped file/folder dialogs in error handling instead of failing silently
- Added folder selection to the copy mode (V3.1)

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
