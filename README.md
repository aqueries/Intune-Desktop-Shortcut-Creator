# Intune Desktop Shortcut Creator

<sub>Based on [ShortCut_CreatorV2](https://github.com/Shehab1Noaman/Community/tree/main/ShortCut_CreatorV2)
by **Shehab1Noaman** — all original credit for the concept and the V2 implementation goes to them.
This repository is a fork/extension of that work, kept here so improvements can be tracked
separately; see the upstream repository for the canonical original version.</sub>

---

A PowerShell + WinForms tool that packages desktop shortcuts (and arbitrary files/folders)
into `.intunewin` Win32 apps ready for upload to Microsoft Intune. It generates the install,
uninstall and detection scripts for you, runs `IntuneWinAppUtil.exe` to produce the package,
then offers to test-deploy the result locally before you upload anything.

### What it produces

For a given application/shortcut name, the tool creates:

| File | Purpose |
| --- | --- |
| `Install_<Name>.ps1` | Deploys the shortcut/file to the target machine |
| `Uninstall_<Name>.ps1` | Removes the shortcut/file |
| `Detection_<Name>.ps1` | Intune detection rule (checks version `.ini` + deployed item) |
| `<Version>.ini` | Version stamp used by the detection script |
| `IntuneInstructions_<Name>.txt` | The exact Install/Uninstall commands to paste into Intune |
| `Install_<Name>.intunewin` | The packaged Win32 app |

### Deployment scope and locations

Pick who the app installs for, and where the shortcut lands. Both are set in the **Deployment**
box on the main window.

| | All users (system) | Current user |
| --- | --- | --- |
| Desktop | `C:\Users\Public\Desktop` | `%USERPROFILE%\Desktop` |
| Start Menu | `C:\ProgramData\Microsoft\Windows\Start Menu\Programs` | `%APPDATA%\Microsoft\Windows\Start Menu\Programs` |
| Icons | `C:\ProgramData\ShortcutsIcons` | `%APPDATA%\ShortcutsIcons` |
| Version stamps | `C:\ProgramData\ShortcutsVersion\<Name>` | `%APPDATA%\ShortcutsVersion\<Name>` |

Desktop and Start Menu are independent checkboxes — tick either or both, and the install,
uninstall and detection scripts all cover every location you chose.

Per-user installs keep everything under `%APPDATA%` rather than `ProgramData`, because a standard
user cannot write to `ProgramData`. The generated scripts leave `$env:APPDATA` and
`$env:USERPROFILE` unexpanded so they resolve for whoever the app installs for, not for whoever
built the package.

> **Match the Intune install behaviour to the scope.** A per-user package must be assigned with
> **Install behavior: User**, and an all-users package with **System**. Get this wrong and the
> paths resolve for the wrong account. The window shows a reminder, and
> `IntuneInstructions_<Name>.txt` records the required setting along with the exact folders the
> package deploys to.

Dropped files (Drop File + Create Shortcut mode) go to whatever destination folder you choose,
default `C:\Users\Public\Shortcuts`.

---

## Project folders

You point the tool at a **project folder** — a pre-created folder per app, typed directly or
picked with Browse (default `C:\IntunePackages`). It doubles as the output location:

```
<ProjectFolder>\
  Install_<Name>.intunewin        The packaged Win32 app
  Detection_<Name>.ps1            Copied out for easy upload to Intune
  IntuneInstructions_<Name>.txt   Install/Uninstall commands to paste into Intune
  TempWorkingDir\                 Staging area + PackagingLog.txt
```

Everything that gets packaged is assembled in `TempWorkingDir\`, which is the folder handed to
`IntuneWinAppUtil.exe`. It is left in place after packaging so you can inspect it, and the
post-package window can delete it for you when you are done.

> **Project folders inside user profiles.** If the folder lives under `C:\Users\...`, an elevated
> admin account may not be able to reach it. Rather than blocking the local test, the tool offers
> to copy the working files to `C:\Temp\` (creating it if needed), run the test from there, and
> delete the copy afterwards. You can cancel instead.

If a `.intunewin` for the same name already exists in the project folder, you are asked to
confirm before it is replaced.

---

## Supported modes

1. **Create Shortcut** — target can be a URL, a local `.exe` path, or an MS Store app ID
   (AppUserModelID). Places a `.lnk` on the desktop, the Start Menu, or both.
2. **Copy File/Folder** — copies a chosen file or folder to the desktop, the Start Menu, or
   both, and manages it as a Win32 app. Useful for deploying a pre-made `.lnk`, or a folder of
   links, straight into the Start Menu.
3. **Drop File + Create Shortcut** — deploys a file to a destination folder of your choosing,
   then puts a shortcut to it on the desktop, the Start Menu, or both. Uninstall removes the
   file, every shortcut, the icon and the version stamp.

### Icons

The icon field accepts `.ico`, `.png`, `.jpg` and `.jpeg`. Anything that is not already an icon
is converted to a multi-resolution `.ico` (256, 64, 48, 32 and 16 px) at packaging time using
`System.Drawing` — no external tools needed. A 32x32 preview appears next to the field once you
pick a file.

---

## Version in this repository

| File | Notes |
| --- | --- |
| `ShortCut_CreatorV3_3.ps1` | The tool. Three action modes, image-to-icon conversion, a post-package test/cleanup window, and self-managed `IntuneWinAppUtil.exe` |
| `start.cmd` | Double-click launcher for the script |
| `.gitignore` | Keeps a downloaded `IntuneWinAppUtil.exe` out of the repository |
| `LICENSE` | See [License](#license) below |

Earlier versions (the V2 script/EXE and V3) have been removed. The original V2 implementation
is still available in the
[upstream repository](https://github.com/Shehab1Noaman/Community/tree/main/ShortCut_CreatorV2).

`IntuneWinAppUtil.exe` (Microsoft's Win32 Content Prep Tool) must sit in the same directory as
the script. **It is not distributed with this repository** — it is Microsoft's binary, and it is
`.gitignore`d so a downloaded copy is never committed by accident. On first run the script says
so — before you fill anything in — and offers to download it from
[Microsoft's official repository](https://github.com/microsoft/Microsoft-Win32-Content-Prep-Tool),
or to open that page so you can fetch it yourself.

If it *is* there, the script checks weekly whether a newer build has been published and offers
to update it. The check compares the local file's git blob hash against the one the GitHub API
reports for the published copy, so it is exact and downloads nothing unless you say yes. Choosing
**Keep current** suppresses the prompt for that particular build. The check is advisory only —
if you are offline, behind a proxy, or GitHub is unreachable, it is logged and skipped, and
packaging carries on regardless.

---

## Requirements

- Windows with PowerShell 5.1 (WinForms / `System.Drawing`)
- `IntuneWinAppUtil.exe` in the script directory — not shipped here, but the script downloads it
  for you on first run
- Permission to write to the script directory (so the tool can be downloaded there) and to the
  chosen project folder
- Local administrator rights, if you want to use the local test deployment (it prompts for UAC)
- Internet access to github.com for the download and update check only — packaging itself is
  entirely offline

## Usage

Double-click **`start.cmd`**. It runs the script from its own folder, so it works from a
desktop shortcut or any working directory, and it sets the execution policy for that one run
only — nothing is changed machine-wide. No console window sits behind the GUI.

If the GUI does not appear, run it with the `debug` argument to keep the console open and see
what PowerShell reported:

```bash
start.cmd debug
```

Or invoke the script directly:

```bash
powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File ".\ShortCut_CreatorV3_3.ps1"
```

Fill in the GUI (name, version, project folder, action type, target, icon), then press
**Generate Package**. Text fields can be typed into or browsed to, and support Ctrl+A.

### After packaging

A **Package Complete** window opens with two sections:

- **Local test deployment** — run the Install, Detection or Uninstall script on this machine
  before uploading. Each runs elevated via UAC, with its output and exit code shown in a console
  pane. Handy for confirming a detection rule actually returns 0 when it should. If the project
  folder sits inside a user profile, you are offered a staged run from `C:\Temp` first.
- **Working file cleanup** — lists the contents of `TempWorkingDir`, with buttons to refresh,
  open it in Explorer, or delete it. Deletion confirms first with the exact file list, and never
  touches the project folder or the `.intunewin`.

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
- Added the **Drop File + Create Shortcut** mode
- Staging moved out of `%TEMP%` into `TempWorkingDir` inside the project folder, so the build
  files sit next to the package they produced
- Icons can be supplied as PNG/JPG and are converted to multi-resolution `.ico` automatically,
  with a preview in the GUI
- Path fields are editable rather than read-only, and support Ctrl+A
- Folder pickers use the modern Explorer dialog (navigation pane, address bar, search) instead
  of the legacy Win95-style folder tree
- Added the post-package window: elevated local test runs for Install/Detection/Uninstall, and
  reviewable cleanup of the working files
- Local testing detects project folders inside a user profile and offers to stage the run from
  `C:\Temp`, cleaning up afterwards, instead of refusing to run
- Both main windows are resizable and size themselves to their content, so nothing is clipped
- A missing `IntuneWinAppUtil.exe` is detected at startup and can be downloaded from Microsoft's
  official repository, instead of failing once the form is already filled in
- An outdated `IntuneWinAppUtil.exe` is detected too, via a weekly hash comparison against the
  published copy, with a one-click update
- Shortcuts can be deployed per-user under `%APPDATA%` as well as system-wide, with icon and
  version-stamp paths following the chosen scope
- Shortcuts can be placed in the Start Menu as well as, or instead of, the desktop

## Planned improvements

Nothing outstanding right now.

## License

Follows the licensing of the upstream project. See the
[original repository](https://github.com/Shehab1Noaman/Community/tree/main/ShortCut_CreatorV2)
for details.
