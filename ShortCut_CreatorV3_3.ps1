# Intune Win32 Shortcut Packaging Script - Enhanced Single GUI Version (Boolean Fix)

#region Add Required Assemblies
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

# WinForms' FolderBrowserDialog is the old Win95-style tree. The modern Explorer
# folder picker is the Vista+ common item dialog (IFileOpenDialog with the
# "pick folders" option), which .NET Framework never exposes, so bind it directly.
if (-not ([System.Management.Automation.PSTypeName]'ShortcutCreator.ModernFolderPicker').Type) {
    Add-Type -Language CSharp -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

namespace ShortcutCreator
{
    // Only the members used below carry real signatures; the rest are placeholders
    // that keep the vtable slots in the correct order and are never called.
    [ComImport, Guid("42f85136-db7e-439c-85f1-e4075d135fc8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    internal interface IFileDialog
    {
        // IModalWindow
        [PreserveSig] int Show(IntPtr parent);
        // IFileDialog
        void SetFileTypes();
        void SetFileTypeIndex();
        void GetFileTypeIndex();
        void Advise();
        void Unadvise();
        void SetOptions(uint fos);
        void GetOptions(out uint fos);
        void SetDefaultFolder(IShellItem psi);
        void SetFolder(IShellItem psi);
        void GetFolder();
        void GetCurrentSelection();
        void SetFileName([MarshalAs(UnmanagedType.LPWStr)] string pszName);
        void GetFileName();
        void SetTitle([MarshalAs(UnmanagedType.LPWStr)] string pszTitle);
        void SetOkButtonLabel([MarshalAs(UnmanagedType.LPWStr)] string pszText);
        void SetFileNameLabel();
        void GetResult(out IShellItem ppsi);
        void AddPlace();
        void SetDefaultExtension();
        void Close();
        void SetClientGuid();
        void ClearClientData();
        void SetFilter();
    }

    [ComImport, Guid("43826d1e-e718-42ee-bc55-a1e261c37bfe"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    internal interface IShellItem
    {
        void BindToHandler();
        void GetParent();
        void GetDisplayName(uint sigdnName, [MarshalAs(UnmanagedType.LPWStr)] out string ppszName);
        void GetAttributes();
        void Compare();
    }

    [ComImport, ClassInterface(ClassInterfaceType.None), Guid("DC1C5A9C-E88A-4dde-A5A1-60F82A20AEF7")]
    internal class FileOpenDialog { }

    public static class ModernFolderPicker
    {
        private const uint FOS_PICKFOLDERS      = 0x00000020;
        private const uint FOS_FORCEFILESYSTEM  = 0x00000040;
        private const uint FOS_PATHMUSTEXIST    = 0x00000800;
        private const uint SIGDN_FILESYSPATH    = 0x80058000;
        private const int  S_OK                 = 0;

        [DllImport("shell32.dll", CharSet = CharSet.Unicode, PreserveSig = false)]
        private static extern void SHCreateItemFromParsingName(
            [MarshalAs(UnmanagedType.LPWStr)] string pszPath,
            IntPtr pbc,
            [MarshalAs(UnmanagedType.LPStruct)] Guid riid,
            [MarshalAs(UnmanagedType.Interface)] out IShellItem ppv);

        // Returns the selected folder, or null when the user cancels.
        public static string Show(string title, string initialDirectory, IntPtr owner)
        {
            IFileDialog dialog = (IFileDialog)(new FileOpenDialog());
            try
            {
                uint options;
                dialog.GetOptions(out options);
                dialog.SetOptions(options | FOS_PICKFOLDERS | FOS_FORCEFILESYSTEM | FOS_PATHMUSTEXIST);

                if (!string.IsNullOrEmpty(title)) { dialog.SetTitle(title); }
                dialog.SetOkButtonLabel("Select Folder");

                if (!string.IsNullOrEmpty(initialDirectory) && System.IO.Directory.Exists(initialDirectory))
                {
                    try
                    {
                        IShellItem start;
                        SHCreateItemFromParsingName(initialDirectory, IntPtr.Zero, typeof(IShellItem).GUID, out start);
                        if (start != null) { dialog.SetFolder(start); }
                    }
                    catch { /* an unreachable start folder is not worth failing over */ }
                }

                if (dialog.Show(owner) != S_OK) { return null; }

                IShellItem result;
                dialog.GetResult(out result);
                string path;
                result.GetDisplayName(SIGDN_FILESYSPATH, out path);
                Marshal.ReleaseComObject(result);
                return path;
            }
            finally
            {
                Marshal.ReleaseComObject(dialog);
            }
        }
    }
}
'@
}
#endregion

# Ensure the script is running in the correct directory
Set-Location -Path $PSScriptRoot

#region Logger Function
function Write-Log {
    param (
        [string]$Message,
        [string]$LogFile
    )
    $TimeStamp = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
    $LogMessage = "$TimeStamp - $Message"

    # Write log to file
    try {
        $LogMessage | Out-File -FilePath $LogFile -Append -Encoding UTF8
    }
    catch {
        # Fallback if logging to file fails (e.g., permissions)
        Write-Host "WARNING: Could not write to log file $LogFile. Message: $($_.Exception.Message)"
    }
}
#endregion

#region GUI Helper Functions

# Convert a PNG or JPEG to a .ico file (256x256) using System.Drawing only
function Convert-ImageToIco {
    param(
        [string]$SourceImagePath,
        [string]$DestIcoPath
    )
    Add-Type -AssemblyName System.Drawing

    $sizes = @(256, 64, 48, 32, 16)
    $memStream = New-Object System.IO.MemoryStream

    # ICO header: reserved(2) + type(2) + count(2)
    $count = $sizes.Count
    [byte[]]$header = @(0,0, 1,0, [byte]$count, 0)
    $memStream.Write($header, 0, $header.Length)

    # We'll build each image bytes first, then write the directory + data
    $imageDataList = New-Object System.Collections.Generic.List[byte[]]
    $srcBitmap = New-Object System.Drawing.Bitmap($SourceImagePath)

    foreach ($size in $sizes) {
        $bmp = New-Object System.Drawing.Bitmap($size, $size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
        $g = [System.Drawing.Graphics]::FromImage($bmp)
        $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $g.DrawImage($srcBitmap, 0, 0, $size, $size)
        $g.Dispose()

        $ms = New-Object System.IO.MemoryStream
        $bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
        $imageDataList.Add($ms.ToArray())
        $ms.Dispose()
        $bmp.Dispose()
    }
    $srcBitmap.Dispose()

    # Directory entries: 16 bytes each, data offset starts after header(6) + directory(count*16)
    $dataOffset = 6 + ($count * 16)
    $dirStream = New-Object System.IO.MemoryStream
    for ($i = 0; $i -lt $count; $i++) {
        $sz   = $sizes[$i]
        $data = $imageDataList[$i]
        $w    = if ($sz -ge 256) { 0 } else { [byte]$sz }
        $h    = if ($sz -ge 256) { 0 } else { [byte]$sz }
        [byte[]]$entry = @(
            $w, $h,        # width, height (0 = 256)
            0, 0,          # colour count, reserved
            1, 0,          # colour planes
            32, 0,         # bits per pixel
            [byte]($data.Length -band 0xFF),
            [byte](($data.Length -shr 8) -band 0xFF),
            [byte](($data.Length -shr 16) -band 0xFF),
            [byte](($data.Length -shr 24) -band 0xFF),
            [byte]($dataOffset -band 0xFF),
            [byte](($dataOffset -shr 8) -band 0xFF),
            [byte](($dataOffset -shr 16) -band 0xFF),
            [byte](($dataOffset -shr 24) -band 0xFF)
        )
        $dirStream.Write($entry, 0, $entry.Length)
        $dataOffset += $data.Length
    }

    # Write header, directory, then all image data
    $memStream.Write($dirStream.ToArray(), 0, [int]$dirStream.Length)
    foreach ($data in $imageDataList) {
        $memStream.Write($data, 0, $data.Length)
    }

    [System.IO.File]::WriteAllBytes($DestIcoPath, $memStream.ToArray())
    $memStream.Dispose()
    $dirStream.Dispose()
}

# Bring a window to the front once, without pinning it there. Leaving TopMost on
# would park the whole app above every other window for as long as it is open,
# which stops the user putting anything else on top of it. Flicking TopMost on and
# straight back off raises the window past the foreground lock, then hands normal
# Z-order behaviour back to Windows.
function Show-FormInForeground {
    param ([Parameter(Mandatory = $true)][System.Windows.Forms.Form]$Form)

    if ($Form.IsDisposed) { return }
    $Form.TopMost = $true
    $Form.Activate()
    $Form.BringToFront()
    $Form.TopMost = $false
}

# A message box with meaningful button labels. MessageBox cannot relabel its own
# buttons, so this is a small purpose-built equivalent: an icon, a message, and
# one button per option plus Cancel.
# Returns the text of the button that was clicked, or $null if cancelled.
function Show-ChoicePrompt {
    param (
        [Parameter(Mandatory = $true)][string[]]$Options,
        [string]$Title = "Select",
        [string]$Message = "",
        [ValidateSet("Question", "Warning", "Information")][string]$IconType = "Question",
        [int]$MessageHeight = 40,
        [string]$CancelText = "Cancel",
        # Pass the form this prompt was raised from. An owned window always sits
        # above its owner, so without this the prompt is shoved behind any parent
        # that has TopMost set — it flashes up, vanishes, and the caller looks hung.
        [System.Windows.Forms.Form]$Owner = $null
    )

    $script:ChoicePromptResult = $null

    $FontNormal = [System.Drawing.Font]::new("Microsoft Sans Serif", 10)
    $btnHeight = 30
    $btnSpacing = 8
    $margin = 20

    # Size the buttons to the longest label so nothing is clipped.
    $allLabels = @($Options) + @($CancelText)
    $widest = 0
    foreach ($label in $allLabels) {
        $w = [System.Windows.Forms.TextRenderer]::MeasureText($label, $FontNormal).Width
        if ($w -gt $widest) { $widest = $w }
    }
    $btnWidth = [Math]::Max(100, $widest + 30)

    $buttonRowWidth = ($allLabels.Count * $btnWidth) + (($allLabels.Count - 1) * $btnSpacing)
    $clientWidth = [Math]::Max(400, $buttonRowWidth + ($margin * 2))

    $Form = New-Object System.Windows.Forms.Form
    $Form.Text = $Title
    $Form.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
    $Form.StartPosition = 'CenterParent'
    $Form.MinimizeBox = $false
    $Form.MaximizeBox = $false
    $Form.ShowInTaskbar = $false
    $Form.ClientSize = New-Object System.Drawing.Size($clientWidth, ($MessageHeight + $btnHeight + 60))
    # CenterParent has no parent to centre on when the prompt is unowned, and
    # nothing guarantees it lands on top, so raise it once as it opens instead.
    if (-not $Owner) {
        $Form.StartPosition = 'CenterScreen'
        $Form.Add_Shown({ Show-FormInForeground -Form $this })
    }

    $icon = switch ($IconType) {
        "Warning"     { [System.Drawing.SystemIcons]::Warning }
        "Information" { [System.Drawing.SystemIcons]::Information }
        default       { [System.Drawing.SystemIcons]::Question }
    }

    $picIcon = New-Object System.Windows.Forms.PictureBox
    $picIcon.Image = $icon.ToBitmap()
    $picIcon.SizeMode = [System.Windows.Forms.PictureBoxSizeMode]::AutoSize
    $picIcon.Left = $margin
    $picIcon.Top = 20
    $Form.Controls.Add($picIcon)

    $lblMessage = New-Object System.Windows.Forms.Label
    $lblMessage.Text = $Message
    $lblMessage.Left = $margin + 55
    $lblMessage.Top = 20
    $lblMessage.Width = $Form.ClientSize.Width - $margin - $lblMessage.Left
    $lblMessage.Height = $MessageHeight
    $lblMessage.Font = $FontNormal
    $Form.Controls.Add($lblMessage)

    $btnTop = $Form.ClientSize.Height - $btnHeight - 15
    $btnLeft = $Form.ClientSize.Width - $margin - $buttonRowWidth
    $firstButton = $null

    foreach ($label in $Options) {
        $btn = New-Object System.Windows.Forms.Button
        $btn.Text = $label
        $btn.Left = $btnLeft
        $btn.Top = $btnTop
        $btn.Width = $btnWidth
        $btn.Height = $btnHeight
        $btn.Font = $FontNormal
        # DialogResult closes the form; $this.Text records which button did it.
        $btn.DialogResult = [System.Windows.Forms.DialogResult]::OK
        $btn.Add_Click({ $script:ChoicePromptResult = $this.Text })
        $Form.Controls.Add($btn)
        if ($firstButton -eq $null) { $firstButton = $btn }
        $btnLeft += $btnWidth + $btnSpacing
    }

    $btnCancel = New-Object System.Windows.Forms.Button
    $btnCancel.Text = $CancelText
    $btnCancel.Left = $btnLeft
    $btnCancel.Top = $btnTop
    $btnCancel.Width = $btnWidth
    $btnCancel.Height = $btnHeight
    $btnCancel.Font = $FontNormal
    $btnCancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $Form.Controls.Add($btnCancel)

    $Form.AcceptButton = $firstButton
    $Form.CancelButton = $btnCancel

    if ($Owner) { $dialogResult = $Form.ShowDialog($Owner) } else { $dialogResult = $Form.ShowDialog() }
    $Form.Dispose()

    if ($dialogResult -eq [System.Windows.Forms.DialogResult]::Cancel) { return $null }
    return $script:ChoicePromptResult
}

# Microsoft's Win32 Content Prep Tool, from its official repository.
$Script:IntuneWinAppUtilUrl  = "https://github.com/microsoft/Microsoft-Win32-Content-Prep-Tool/raw/master/IntuneWinAppUtil.exe"
$Script:IntuneWinAppUtilPage = "https://github.com/microsoft/Microsoft-Win32-Content-Prep-Tool"
$Script:IntuneWinAppUtilTree = "https://api.github.com/repos/microsoft/Microsoft-Win32-Content-Prep-Tool/git/trees/master"
$Script:UpdateStateFile      = Join-Path -Path $env:LOCALAPPDATA -ChildPath "ShortcutCreator\updatecheck.json"
$Script:UpdateCheckDays      = 7

# Git's blob hash for a file: sha1("blob <bytelength>\0" + contents). The GitHub
# tree API reports the same value, so the local copy can be compared against the
# published one without downloading anything.
function Get-GitBlobSha {
    param ([Parameter(Mandatory = $true)][string]$Path)

    $bytes  = [System.IO.File]::ReadAllBytes($Path)
    $header = [Text.Encoding]::ASCII.GetBytes("blob $($bytes.Length)" + [char]0)
    $buffer = New-Object byte[] ($header.Length + $bytes.Length)
    [Array]::Copy($header, 0, $buffer, 0, $header.Length)
    [Array]::Copy($bytes,  0, $buffer, $header.Length, $bytes.Length)

    $sha1 = [System.Security.Cryptography.SHA1]::Create()
    try   { return (($sha1.ComputeHash($buffer) | ForEach-Object { $_.ToString('x2') }) -join '') }
    finally { $sha1.Dispose() }
}

# Download the tool to $Path. Returns $true on success.
function Save-IntuneWinAppUtil {
    param ([Parameter(Mandatory = $true)][string]$Path)

    $targetFolder = Split-Path -Path $Path -Parent
    # Download to a temp file first, so a failure never leaves a half-written exe
    # sitting where the script expects a working tool.
    $tempFile = Join-Path -Path $env:TEMP -ChildPath ("IntuneWinAppUtil_{0}.tmp" -f ([guid]::NewGuid().ToString('N')))
    Show-ProgressWindow -Title "Downloading..." -Message "Fetching IntuneWinAppUtil.exe from GitHub, please wait."

    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -Uri $Script:IntuneWinAppUtilUrl -OutFile $tempFile -UseBasicParsing -ErrorAction Stop

        # Confirm we received an executable rather than an error or sign-in page.
        $signature = New-Object byte[] 2
        $stream = [System.IO.File]::OpenRead($tempFile)
        try { $null = $stream.Read($signature, 0, 2) } finally { $stream.Close() }
        if ($signature[0] -ne 0x4D -or $signature[1] -ne 0x5A) {
            throw "The downloaded file is not a Windows executable. The download may have been redirected or blocked."
        }

        Move-Item -LiteralPath $tempFile -Destination $Path -Force -ErrorAction Stop
        # Clear the mark-of-the-web so Windows does not block the tool on first run.
        try { Unblock-File -LiteralPath $Path -ErrorAction Stop } catch { }

        Close-ProgressWindow
        Write-Log -Message "Downloaded IntuneWinAppUtil.exe to '$Path'." -LogFile $Script:LogFile
        return $true
    }
    catch {
        Close-ProgressWindow
        if (Test-Path -LiteralPath $tempFile) { Remove-Item -LiteralPath $tempFile -Force -ErrorAction SilentlyContinue }
        Write-Log -Message "Failed to download IntuneWinAppUtil.exe: $($_.Exception.Message)" -LogFile $Script:LogFile
        [System.Windows.Forms.MessageBox]::Show(
            ("Could not download IntuneWinAppUtil.exe.`n`n$($_.Exception.Message)`n`n" +
             "Download it manually from:`n$($Script:IntuneWinAppUtilPage)`n`nand save it into:`n   $targetFolder"),
            "Download Failed",
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null
        return $false
    }
}

# Read/write the small state file used to throttle update checks and to remember
# a version the user chose to skip.
function Get-UpdateState {
    if (-not (Test-Path -LiteralPath $Script:UpdateStateFile -PathType Leaf)) { return $null }
    try { return (Get-Content -LiteralPath $Script:UpdateStateFile -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop) }
    catch { return $null }
}

function Set-UpdateState {
    param ([string]$SkippedSha)
    try {
        $dir = Split-Path -Path $Script:UpdateStateFile -Parent
        if (-not (Test-Path -LiteralPath $dir -PathType Container)) {
            New-Item -ItemType Directory -Path $dir -Force -ErrorAction Stop | Out-Null
        }
        [PSCustomObject]@{
            LastCheck  = (Get-Date).ToString("o")
            SkippedSha = $SkippedSha
        } | ConvertTo-Json | Set-Content -LiteralPath $Script:UpdateStateFile -Encoding UTF8 -ErrorAction Stop
    }
    catch {
        # A missing state file only costs an extra check next time; never fail over it.
        Write-Log -Message "Could not write update state file: $($_.Exception.Message)" -LogFile $Script:LogFile
    }
}

# Compare the local tool against the published one and offer to update.
# Entirely advisory: any failure here leaves the existing tool in place.
function Update-IntuneWinAppUtil {
    param ([Parameter(Mandatory = $true)][string]$Path)

    $state = Get-UpdateState
    if ($state -ne $null -and -not [string]::IsNullOrWhiteSpace($state.LastCheck)) {
        try {
            if (([DateTime]::Parse($state.LastCheck)).AddDays($Script:UpdateCheckDays) -gt (Get-Date)) {
                Write-Log -Message "Skipping IntuneWinAppUtil.exe update check (checked within the last $($Script:UpdateCheckDays) days)." -LogFile $Script:LogFile
                return
            }
        } catch { }
    }

    try {
        $localSha = Get-GitBlobSha -Path $Path

        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $tree = Invoke-RestMethod -Uri $Script:IntuneWinAppUtilTree -UseBasicParsing -TimeoutSec 8 `
                                  -Headers @{ 'User-Agent' = 'ShortCut-Creator' } -ErrorAction Stop
        $entry = $tree.tree | Where-Object { $_.path -eq 'IntuneWinAppUtil.exe' } | Select-Object -First 1
        if ($entry -eq $null) { throw "IntuneWinAppUtil.exe was not found in the repository listing." }

        Set-UpdateState -SkippedSha $(if ($state) { $state.SkippedSha } else { $null })

        if ($localSha -eq $entry.sha) {
            Write-Log -Message "IntuneWinAppUtil.exe is up to date (blob $localSha)." -LogFile $Script:LogFile
            return
        }

        # Do not nag about a version the user has already declined.
        if ($state -ne $null -and $state.SkippedSha -eq $entry.sha) {
            Write-Log -Message "A newer IntuneWinAppUtil.exe is available but was previously skipped (blob $($entry.sha))." -LogFile $Script:LogFile
            return
        }

        $localVersion = "unknown"
        try {
            $vi = (Get-Item -LiteralPath $Path).VersionInfo.FileVersion
            if (-not [string]::IsNullOrWhiteSpace($vi)) { $localVersion = $vi }
        } catch { }
        $localSize = (Get-Item -LiteralPath $Path).Length

        Write-Log -Message "IntuneWinAppUtil.exe is out of date. Local blob $localSha ($localSize bytes), published blob $($entry.sha) ($($entry.size) bytes)." -LogFile $Script:LogFile

        $choice = Show-ChoicePrompt `
            -Options @("Update now") `
            -CancelText "Keep current" `
            -Title "IntuneWinAppUtil.exe Update Available" `
            -IconType "Information" `
            -MessageHeight 105 `
            -Message ("A newer IntuneWinAppUtil.exe is published in Microsoft's repository.`n`n" +
                      "   Installed:  version $localVersion, $localSize bytes`n" +
                      "   Published:  $($entry.size) bytes`n`n" +
                      "Updating replaces the copy in the script folder. Packaging works either way.")

        if ($choice -eq "Update now") {
            if (Save-IntuneWinAppUtil -Path $Path) {
                [System.Windows.Forms.MessageBox]::Show(
                    "IntuneWinAppUtil.exe has been updated.",
                    "Update Complete",
                    [System.Windows.Forms.MessageBoxButtons]::OK,
                    [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
            }
        }
        else {
            # Remember this exact version so the prompt does not reappear for it.
            Set-UpdateState -SkippedSha $entry.sha
            Write-Log -Message "User kept the current IntuneWinAppUtil.exe; skipping blob $($entry.sha)." -LogFile $Script:LogFile
        }
    }
    catch {
        # Offline, proxied, rate-limited: none of these should stop the user working.
        Write-Log -Message "IntuneWinAppUtil.exe update check skipped: $($_.Exception.Message)" -LogFile $Script:LogFile
    }
}

# Verify IntuneWinAppUtil.exe is present, and offer to fetch it if it is not.
# Returns $true when the tool is ready to use.
function Confirm-IntuneWinAppUtil {
    param (
        [Parameter(Mandatory = $true)][string]$Path
    )

    if (Test-Path -LiteralPath $Path -PathType Leaf) {
        Update-IntuneWinAppUtil -Path $Path
        return $true
    }

    $targetFolder = Split-Path -Path $Path -Parent
    Write-Log -Message "IntuneWinAppUtil.exe not found at '$Path'." -LogFile $Script:LogFile

    $choice = Show-ChoicePrompt `
        -Options @("Download it now", "Open download page") `
        -Title "IntuneWinAppUtil.exe Not Found" `
        -IconType "Warning" `
        -MessageHeight 100 `
        -Message ("Microsoft's Win32 Content Prep Tool is needed to build .intunewin packages, " +
                  "and is not in the script folder:`n`n   $targetFolder`n`n" +
                  "It can be downloaded from Microsoft's official GitHub repository.")

    if ($choice -eq "Open download page") {
        Write-Log -Message "User chose to download IntuneWinAppUtil.exe manually." -LogFile $Script:LogFile
        try { Start-Process $Script:IntuneWinAppUtilPage } catch { }
        [System.Windows.Forms.MessageBox]::Show(
            "Save IntuneWinAppUtil.exe into:`n`n   $targetFolder`n`nthen run this script again.",
            "Download Manually",
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
        return $false
    }

    if ($choice -ne "Download it now") {
        Write-Log -Message "User cancelled at the IntuneWinAppUtil.exe download prompt." -LogFile $Script:LogFile
        return $false
    }

    if (-not (Save-IntuneWinAppUtil -Path $Path)) { return $false }

    Set-UpdateState -SkippedSha $null
    [System.Windows.Forms.MessageBox]::Show(
        "IntuneWinAppUtil.exe downloaded to:`n`n   $targetFolder",
        "Download Complete",
        [System.Windows.Forms.MessageBoxButtons]::OK,
        [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
    return $true
}

# Attach Ctrl+A select-all to any TextBox
function Add-SelectAll {
    param([System.Windows.Forms.TextBox]$TextBox)
    $TextBox.Add_KeyDown({
        if ($_.Control -and $_.KeyCode -eq [System.Windows.Forms.Keys]::A) {
            $this.SelectAll()
            $_.SuppressKeyPress = $true
        }
    })
}

# Function to display a GUI popup for file selection
function Get-FileBrowserInput {
    param (
        [string]$Title,
        [string]$Filter = "All Files (*.*)|*.*",
        [string]$InitialDirectory = (Get-Location).Path
    )
    Write-Log -Message "Get-FileBrowserInput called. Title: '$Title', Filter: '$Filter', InitialDirectory: '$InitialDirectory'" -LogFile $Script:LogFile

    try {
        $OpenFileDialog = New-Object System.Windows.Forms.OpenFileDialog
        $OpenFileDialog.Title = $Title
        $OpenFileDialog.Filter = $Filter
        $OpenFileDialog.InitialDirectory = $InitialDirectory
        $OpenFileDialog.RestoreDirectory = $true
        $OpenFileDialog.CheckFileExists = $true
        $OpenFileDialog.CheckPathExists = $true

        $dialogResult = $OpenFileDialog.ShowDialog()
        Write-Log -Message "File dialog result: '$dialogResult'" -LogFile $Script:LogFile

        if ($dialogResult -eq [System.Windows.Forms.DialogResult]::OK) {
            Write-Log -Message "Selected file: '$($OpenFileDialog.FileName)'" -LogFile $Script:LogFile
            return $OpenFileDialog.FileName
        } else {
            Write-Log -Message "File selection cancelled." -LogFile $Script:LogFile
            return $null # User cancelled
        }
    }
    catch {
        $errorMessage = "Error in Get-FileBrowserInput: $($_.Exception.Message)"
        Write-Log -Message $errorMessage -LogFile $Script:LogFile
        [System.Windows.Forms.MessageBox]::Show($errorMessage, "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
        return $null
    }
}

# Function to display a GUI popup for folder selection.
# Uses the modern Explorer picker; falls back to the legacy tree if unavailable.
function Get-FolderBrowserInput {
    param (
        [string]$Title,
        [string]$InitialDirectory = (Get-Location).Path,
        [System.IntPtr]$OwnerHandle = [System.IntPtr]::Zero
    )
    Write-Log -Message "Get-FolderBrowserInput called. Title: '$Title', InitialDirectory: '$InitialDirectory'" -LogFile $Script:LogFile

    try {
        $selectedPath = [ShortcutCreator.ModernFolderPicker]::Show($Title, $InitialDirectory, $OwnerHandle)

        if ([string]::IsNullOrWhiteSpace($selectedPath)) {
            Write-Log -Message "Folder selection cancelled." -LogFile $Script:LogFile
            return $null # User cancelled
        }

        Write-Log -Message "Selected folder: '$selectedPath'" -LogFile $Script:LogFile
        return $selectedPath
    }
    catch {
        Write-Log -Message "Modern folder picker failed, falling back to FolderBrowserDialog. Error: $($_.Exception.Message)" -LogFile $Script:LogFile

        try {
            $FolderBrowserDialog = New-Object System.Windows.Forms.FolderBrowserDialog
            $FolderBrowserDialog.Description = $Title
            $FolderBrowserDialog.SelectedPath = $InitialDirectory
            $FolderBrowserDialog.ShowNewFolderButton = $true

            $dialogResult = $FolderBrowserDialog.ShowDialog()
            Write-Log -Message "Folder dialog result: '$dialogResult'" -LogFile $Script:LogFile

            if ($dialogResult -eq [System.Windows.Forms.DialogResult]::OK) {
                Write-Log -Message "Selected folder: '$($FolderBrowserDialog.SelectedPath)'" -LogFile $Script:LogFile
                return $FolderBrowserDialog.SelectedPath
            } else {
                Write-Log -Message "Folder selection cancelled." -LogFile $Script:LogFile
                return $null # User cancelled
            }
        }
        catch {
            $errorMessage = "Error in Get-FolderBrowserInput: $($_.Exception.Message)"
            Write-Log -Message $errorMessage -LogFile $Script:LogFile
            [System.Windows.Forms.MessageBox]::Show($errorMessage, "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
            return $null
        }
    }
}

# Define the function to display the error message with an exit button
function Show-ErrorAndExit {
    param (
        [string]$Message,
        [string]$LogMessage = "",
        [string]$LogFile = ""
    )

    # Display a GUI message box with an Exit button
    [System.Windows.Forms.MessageBox]::Show(
        $Message,
        "Error",
        [System.Windows.Forms.MessageBoxButtons]::OK,
        [System.Windows.Forms.MessageBoxIcon]::Error
    )
    if($LogFile -ne "" -and $LogMessage -ne ""){
        # Log the error message to the log file
        Write-Log -Message $LogMessage -LogFile $LogFile
    }
    exit 1
}

# Check existing IntuneWinAppUtil file and confirm deletion
function DeleteFileWithConfirmation {
    param (
        [string]$FilePath,
        [string]$LogFile,
        [string]$FileNameForPrompt
    )

    Write-Log -Message "DeleteFileWithConfirmation called for '$FilePath'." -LogFile $LogFile
    # Show a Yes/No message box asking if the user wants to delete the file
    $result = [System.Windows.Forms.MessageBox]::Show("The $FileNameForPrompt file already exists in the destination folder. Do you want to delete it: $FilePath?",
                                                       "Delete File Confirmation",
                                                       [System.Windows.Forms.MessageBoxButtons]::YesNo,
                                                       [System.Windows.Forms.MessageBoxIcon]::Question)

    Write-Log -Message "Deletion confirmation dialog result: '$result'." -LogFile $LogFile
    # Check the result of the message box (Yes or No)
    if ($result -eq [System.Windows.Forms.DialogResult]::Yes) {
        # If Yes, delete the file
        try {
            Remove-Item $FilePath -Force -ErrorAction Stop
            Write-Log -Message "File '$FilePath' deleted successfully." -LogFile $LogFile
            return $true
        }
        catch {
            $errorMessage = "Failed to delete file '$FilePath'. Error: $($_.Exception.Message)"
            Show-ErrorAndExit -Message $errorMessage -LogMessage $errorMessage -LogFile $LogFile
            return $false
        }
    } else {
        # If No, exit the script
        Show-ErrorAndExit -Message 'The process has been canceled. Please rerun the script and choose another output path or allow deletion.'`
                          -LogMessage 'File deletion canceled by user. Exiting script.' -LogFile $LogFile
        return $false
    }
}

# Function to show an indeterminate progress window
function Show-ProgressWindow {
    param (
        [string]$Title = "Processing...",
        [string]$Message = "Please wait while the operation completes."
    )

    $Form = New-Object System.Windows.Forms.Form
    $Form.Text = $Title
    $Form.Size = New-Object System.Drawing.Size(400, 150)
    $Form.StartPosition = 'CenterScreen'
    $Form.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
    $Form.MinimizeBox = $false
    $Form.MaximizeBox = $false
    $Form.ControlBox = $false

    $Label = New-Object System.Windows.Forms.Label
    $Label.Text = $Message
    $Label.Left = 20
    $Label.Top = 20
    $Label.Width = $Form.ClientSize.Width - 40
    $Label.AutoSize = $true
    $Label.Font = [System.Drawing.Font]::new("Microsoft Sans Serif", 10)
    $Form.Controls.Add($Label)

    $ProgressBar = New-Object System.Windows.Forms.ProgressBar
    $ProgressBar.Style = [System.Windows.Forms.ProgressBarStyle]::Marquee
    $ProgressBar.Left = 20
    $ProgressBar.Top = $Label.Bottom + 20
    $ProgressBar.Width = $Form.ClientSize.Width - 40
    $ProgressBar.Height = 25
    $Form.Controls.Add($ProgressBar)

    $Script:ProgressForm = $Form
    $Script:ProgressForm.Show() | Out-Null
    # Raised once so it is not lost behind another window, but not pinned there —
    # packaging can take a while and the user is free to work over the top of it.
    Show-FormInForeground -Form $Script:ProgressForm
    # This is crucial: allow the form to render before blocking operations start
    [System.Windows.Forms.Application]::DoEvents()
}

# Function to close the progress window
function Close-ProgressWindow {
    if ($Script:ProgressForm -ne $null -and !$Script:ProgressForm.IsDisposed) {
        $Script:ProgressForm.Close()
        $Script:ProgressForm.Dispose()
        $Script:ProgressForm = $null
    }
}

# Main GUI for all inputs
function Show-MainConfigurationGUI {
    $Form = New-Object System.Windows.Forms.Form
    $Form.Text = "Shortcut Creator"
    $Form.Size = New-Object System.Drawing.Size(700, 700)
    $Form.StartPosition = 'CenterScreen'
    $Form.MaximizeBox = $true
    $Form.MinimizeBox = $false
    $Form.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::Sizable

    $FontHeader = [System.Drawing.Font]::new("Microsoft Sans Serif", 12, [System.Drawing.FontStyle]::Bold)
    $FontNormal = [System.Drawing.Font]::new("Microsoft Sans Serif", 10)
    $FontSmallGui = [System.Drawing.Font]::new("Microsoft Sans Serif", 8)

    $yPos = 20
    $labelHeight = 20
    $textBoxHeight = 25
    $controlSpacing = 10

    #region -- Global Inputs --
    $lblGlobal = New-Object System.Windows.Forms.Label
    $lblGlobal.Text = "Global Application Settings"
    $lblGlobal.Left = 20
    $lblGlobal.Top = $yPos
    $lblGlobal.AutoSize = $true
    $lblGlobal.Font = $FontHeader
    $Form.Controls.Add($lblGlobal)
    $yPos += $labelHeight + $controlSpacing

    $lblShortcutName = New-Object System.Windows.Forms.Label
    $lblShortcutName.Text = "App/Shortcut Name (e.g., 'MyCompanyApp'):"
    $lblShortcutName.Left = 20
    $lblShortcutName.Top = $yPos
    $lblShortcutName.AutoSize = $true
    $lblShortcutName.Font = $FontNormal
    $Form.Controls.Add($lblShortcutName)
    $yPos += $labelHeight

    $txtShortcutName = New-Object System.Windows.Forms.TextBox
    $txtShortcutName.Text = "MyApp"
    $txtShortcutName.Left = 20
    $txtShortcutName.Top = $yPos
    $txtShortcutName.Width = 300
    $txtShortcutName.Height = $textBoxHeight
    $txtShortcutName.Font = $FontNormal
    $Form.Controls.Add($txtShortcutName)
    Add-SelectAll $txtShortcutName
    $yPos += $textBoxHeight + $controlSpacing

    $lblShortcutVersion = New-Object System.Windows.Forms.Label
    $lblShortcutVersion.Text = "App/Shortcut Version (e.g., '1.0'):"
    $lblShortcutVersion.Left = 20
    $lblShortcutVersion.Top = $yPos
    $lblShortcutVersion.AutoSize = $true
    $lblShortcutVersion.Font = $FontNormal
    $Form.Controls.Add($lblShortcutVersion)
    $yPos += $labelHeight

    $txtShortcutVersion = New-Object System.Windows.Forms.TextBox
    $txtShortcutVersion.Text = "1.0"
    $txtShortcutVersion.Left = 20
    $txtShortcutVersion.Top = $yPos
    $txtShortcutVersion.Width = 100
    $txtShortcutVersion.Height = $textBoxHeight
    $txtShortcutVersion.Font = $FontNormal
    $Form.Controls.Add($txtShortcutVersion)
    Add-SelectAll $txtShortcutVersion
    $yPos += $textBoxHeight + $controlSpacing

    $lblOutputFolder = New-Object System.Windows.Forms.Label
    $lblOutputFolder.Text = "Project Folder (select or type your pre-created app folder):"
    $lblOutputFolder.Left = 20
    $lblOutputFolder.Top = $yPos
    $lblOutputFolder.AutoSize = $true
    $lblOutputFolder.Font = $FontNormal
    $Form.Controls.Add($lblOutputFolder)
    $yPos += $labelHeight

    $txtOutputFolder = New-Object System.Windows.Forms.TextBox
    $txtOutputFolder.Text = "C:\IntunePackages"
    $txtOutputFolder.Left = 20
    $txtOutputFolder.Top = $yPos
    $txtOutputFolder.Width = 400
    $txtOutputFolder.Height = $textBoxHeight
    $txtOutputFolder.ReadOnly = $false
    Add-SelectAll $txtOutputFolder
    $txtOutputFolder.Font = $FontNormal
    $Form.Controls.Add($txtOutputFolder)

    $btnBrowseOutput = New-Object System.Windows.Forms.Button
    $btnBrowseOutput.Text = "Browse..."
    $btnBrowseOutput.Left = $txtOutputFolder.Right + 10
    $btnBrowseOutput.Top = $yPos
    $btnBrowseOutput.Width = 100
    $btnBrowseOutput.Height = $textBoxHeight
    $btnBrowseOutput.Add_Click({
        $selectedFolder = Get-FolderBrowserInput -Title "Select Project Base Folder" -InitialDirectory $txtOutputFolder.Text -OwnerHandle $Form.Handle
        if ($selectedFolder) {
            $txtOutputFolder.Text = $selectedFolder
        }
    })
    $Form.Controls.Add($btnBrowseOutput)
    $yPos += $textBoxHeight + $controlSpacing * 2
    #endregion

    #region -- Main Action Type --
    $grpActionType = New-Object System.Windows.Forms.GroupBox
    $grpActionType.Text = "Choose Action Type"
    $grpActionType.Left = 20
    $grpActionType.Top = $yPos
    $grpActionType.Width = $Form.ClientSize.Width - 40
    $grpActionType.Height = 60
    $grpActionType.Font = $FontNormal
    $Form.Controls.Add($grpActionType)

    $rbCreateShortcut = New-Object System.Windows.Forms.RadioButton
    $rbCreateShortcut.Text = "Create Shortcut"
    $rbCreateShortcut.Left = 20
    $rbCreateShortcut.Top = 20
    $rbCreateShortcut.AutoSize = $true
    $rbCreateShortcut.Checked = $true
    $grpActionType.Controls.Add($rbCreateShortcut)

    $rbCopyFileFolder = New-Object System.Windows.Forms.RadioButton
    $rbCopyFileFolder.Text = "Copy File/Folder"
    $rbCopyFileFolder.Left = $rbCreateShortcut.Right + 50
    $rbCopyFileFolder.Top = 20
    $rbCopyFileFolder.AutoSize = $true
    $grpActionType.Controls.Add($rbCopyFileFolder)

    $rbDropFileShortcut = New-Object System.Windows.Forms.RadioButton
    $rbDropFileShortcut.Text = "Drop File + Create Shortcut"
    $rbDropFileShortcut.Left = $rbCopyFileFolder.Right + 50
    $rbDropFileShortcut.Top = 20
    $rbDropFileShortcut.AutoSize = $true
    $grpActionType.Controls.Add($rbDropFileShortcut)
    $yPos += $grpActionType.Height + $controlSpacing
    #endregion

    #region -- Deployment Scope and Locations --
    $grpDeployment = New-Object System.Windows.Forms.GroupBox
    $grpDeployment.Text = "Deployment"
    $grpDeployment.Left = 20
    $grpDeployment.Top = $yPos
    $grpDeployment.Width = $Form.ClientSize.Width - 40
    $grpDeployment.Height = 95
    $grpDeployment.Font = $FontNormal
    $Form.Controls.Add($grpDeployment)

    $lblScope = New-Object System.Windows.Forms.Label
    $lblScope.Text = "Install for:"
    $lblScope.Left = 20
    $lblScope.Top = 24
    $lblScope.AutoSize = $true
    $lblScope.Font = $FontNormal
    $grpDeployment.Controls.Add($lblScope)

    $rbScopeSystem = New-Object System.Windows.Forms.RadioButton
    $rbScopeSystem.Text = "All users (system)"
    $rbScopeSystem.Left = $lblScope.Right + 10
    $rbScopeSystem.Top = 22
    $rbScopeSystem.AutoSize = $true
    $rbScopeSystem.Checked = $true
    $grpDeployment.Controls.Add($rbScopeSystem)

    $rbScopeUser = New-Object System.Windows.Forms.RadioButton
    $rbScopeUser.Text = "Current user (%APPDATA%)"
    $rbScopeUser.Left = $rbScopeSystem.Right + 25
    $rbScopeUser.Top = 22
    $rbScopeUser.AutoSize = $true
    $grpDeployment.Controls.Add($rbScopeUser)

    $lblPlaceIn = New-Object System.Windows.Forms.Label
    $lblPlaceIn.Text = "Place in:"
    $lblPlaceIn.Left = 20
    $lblPlaceIn.Top = 56
    $lblPlaceIn.AutoSize = $true
    $lblPlaceIn.Font = $FontNormal
    $grpDeployment.Controls.Add($lblPlaceIn)

    $chkDesktop = New-Object System.Windows.Forms.CheckBox
    $chkDesktop.Text = "Desktop"
    $chkDesktop.Left = $rbScopeSystem.Left
    $chkDesktop.Top = 54
    $chkDesktop.AutoSize = $true
    $chkDesktop.Checked = $true
    $grpDeployment.Controls.Add($chkDesktop)

    $chkStartMenu = New-Object System.Windows.Forms.CheckBox
    $chkStartMenu.Text = "Start Menu"
    $chkStartMenu.Left = $rbScopeUser.Left
    $chkStartMenu.Top = 54
    $chkStartMenu.AutoSize = $true
    $grpDeployment.Controls.Add($chkStartMenu)

    $lblScopeHint = New-Object System.Windows.Forms.Label
    $lblScopeHint.Text = ""
    $lblScopeHint.Left = $chkStartMenu.Right + 20
    $lblScopeHint.Top = 56
    $lblScopeHint.Width = $grpDeployment.ClientSize.Width - $chkStartMenu.Right - 30
    $lblScopeHint.Height = 30
    $lblScopeHint.Font = $FontSmallGui
    $lblScopeHint.ForeColor = [System.Drawing.Color]::DimGray
    $grpDeployment.Controls.Add($lblScopeHint)

    # Copying a file into the Start Menu is not meaningful, so that option only
    # applies to the two modes that actually create a shortcut.
    $UpdateDeploymentOptions = {
        if ($rbScopeUser.Checked) {
            $lblScopeHint.Text = "Assign as a User-context app in Intune."
        } else {
            $lblScopeHint.Text = "Assign as a System-context app in Intune."
        }
    }

    $rbScopeSystem.Add_CheckedChanged($UpdateDeploymentOptions)
    $rbScopeUser.Add_CheckedChanged($UpdateDeploymentOptions)
    $yPos += $grpDeployment.Height + $controlSpacing
    #endregion

    #region -- Shortcut Options (Conditional Visibility) --
    $grpShortcutOptions = New-Object System.Windows.Forms.GroupBox
    $grpShortcutOptions.Text = "Shortcut Configuration"
    $grpShortcutOptions.Left = 20
    $grpShortcutOptions.Top = $yPos
    $grpShortcutOptions.Width = $Form.ClientSize.Width - 40
    $grpShortcutOptions.Height = 200
    $grpShortcutOptions.Font = $FontNormal
    $Form.Controls.Add($grpShortcutOptions)

    $innerY = 20

    # Shortcut Target Type
    $lblTargetType = New-Object System.Windows.Forms.Label
    $lblTargetType.Text = "Shortcut Target Type:"
    $lblTargetType.Left = 20
    $lblTargetType.Top = $innerY
    $lblTargetType.AutoSize = $true # Corrected: used $true
    $lblTargetType.Font = $FontNormal
    $grpShortcutOptions.Controls.Add($lblTargetType)
    $innerY += $labelHeight

    $rbTargetURL = New-Object System.Windows.Forms.RadioButton
    $rbTargetURL.Text = "URL"
    $rbTargetURL.Left = 20
    $rbTargetURL.Top = $innerY
    $rbTargetURL.AutoSize = $true # Corrected: used $true
    $rbTargetURL.Checked = $true # Corrected: used $true
    $grpShortcutOptions.Controls.Add($rbTargetURL)

    $rbTargetFilePath = New-Object System.Windows.Forms.RadioButton
    $rbTargetFilePath.Text = ".exe File Path"
    $rbTargetFilePath.Left = $rbTargetURL.Right + 20
    $rbTargetFilePath.Top = $innerY
    $rbTargetFilePath.AutoSize = $true # Corrected: used $true
    $grpShortcutOptions.Controls.Add($rbTargetFilePath)

    $rbTargetMsApp = New-Object System.Windows.Forms.RadioButton
    $rbTargetMsApp.Text = "Microsoft Store App (AppUserModelID)"
    $rbTargetMsApp.Left = $rbTargetFilePath.Right + 20
    $rbTargetMsApp.Top = $innerY
    $rbTargetMsApp.AutoSize = $true # Corrected: used $true
    $grpShortcutOptions.Controls.Add($rbTargetMsApp)
    $innerY += $labelHeight + $controlSpacing

    $lblTargetValue = New-Object System.Windows.Forms.Label
    $lblTargetValue.Text = "Target Value (URL, File Path, or App ID):"
    $lblTargetValue.Left = 20
    $lblTargetValue.Top = $innerY
    $lblTargetValue.AutoSize = $true # Corrected: used $true
    $lblTargetValue.Font = $FontNormal
    $grpShortcutOptions.Controls.Add($lblTargetValue)
    $innerY += $labelHeight

    $txtTargetValue = New-Object System.Windows.Forms.TextBox
    $txtTargetValue.Text = "https://example.com"
    $txtTargetValue.Left = 20
    $txtTargetValue.Top = $innerY
    $txtTargetValue.Width = $grpShortcutOptions.ClientSize.Width - 150
    $txtTargetValue.Height = $textBoxHeight
    $txtTargetValue.Font = $FontNormal
    $grpShortcutOptions.Controls.Add($txtTargetValue)
    Add-SelectAll $txtTargetValue

    $btnBrowseTarget = New-Object System.Windows.Forms.Button
    $btnBrowseTarget.Text = "Browse..."
    $btnBrowseTarget.Left = $txtTargetValue.Right + 10
    $btnBrowseTarget.Top = $innerY
    $btnBrowseTarget.Width = 100
    $btnBrowseTarget.Height = $textBoxHeight
    $btnBrowseTarget.Add_Click({
        $selectedPath = Get-FileBrowserInput -Title "Select Target File" -Filter "Executable Files (*.exe)|*.exe|All Files (*.*)|*.*"
        if ($selectedPath) {
            $txtTargetValue.Text = $selectedPath
        }
    })
    $grpShortcutOptions.Controls.Add($btnBrowseTarget)
    $innerY += $textBoxHeight + $controlSpacing * 2

    # Shortcut Icon Path
    $lblIconPath = New-Object System.Windows.Forms.Label
    $lblIconPath.Text = "Shortcut Icon (.ico / .png / .jpg — will auto-convert):"
    $lblIconPath.Left = 20
    $lblIconPath.Top = $innerY
    $lblIconPath.AutoSize = $true # Corrected: used $true
    $lblIconPath.Font = $FontNormal
    $grpShortcutOptions.Controls.Add($lblIconPath)
    $innerY += $labelHeight

    $txtIconPath = New-Object System.Windows.Forms.TextBox
    $txtIconPath.Text = ""
    $txtIconPath.Left = 20
    $txtIconPath.Top = $innerY
    $txtIconPath.Width = $grpShortcutOptions.ClientSize.Width - 220
    $txtIconPath.Height = $textBoxHeight
    $txtIconPath.ReadOnly = $false
    Add-SelectAll $txtIconPath
    $txtIconPath.Font = $FontNormal
    $grpShortcutOptions.Controls.Add($txtIconPath)

    # Small icon preview box
    $picIconPreview = New-Object System.Windows.Forms.PictureBox
    $picIconPreview.Left = $txtIconPath.Right + 10
    $picIconPreview.Top = $innerY - 2
    $picIconPreview.Width = 32
    $picIconPreview.Height = 32
    $picIconPreview.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
    $picIconPreview.SizeMode = [System.Windows.Forms.PictureBoxSizeMode]::Zoom
    $grpShortcutOptions.Controls.Add($picIconPreview)

    $btnBrowseIcon = New-Object System.Windows.Forms.Button
    $btnBrowseIcon.Text = "Browse..."
    $btnBrowseIcon.Left = $picIconPreview.Right + 6
    $btnBrowseIcon.Top = $innerY
    $btnBrowseIcon.Width = 100
    $btnBrowseIcon.Height = $textBoxHeight
    $btnBrowseIcon.Add_Click({
        $selectedIcon = Get-FileBrowserInput -Title "Select Shortcut Icon" -Filter "Image Files (*.ico;*.png;*.jpg;*.jpeg)|*.ico;*.png;*.jpg;*.jpeg|All Files (*.*)|*.*"
        if ($selectedIcon) {
            $txtIconPath.Text = $selectedIcon
            try {
                $picIconPreview.Image = [System.Drawing.Image]::FromFile($selectedIcon)
            } catch { $picIconPreview.Image = $null }
        }
    })
    $grpShortcutOptions.Controls.Add($btnBrowseIcon)

    # Set initial visibility
    $grpShortcutOptions.Visible = $rbCreateShortcut.Checked
    $btnBrowseTarget.Visible = $rbTargetFilePath.Checked

    # Handle radio button clicks to update visibility and default text
    $rbCreateShortcut.Add_CheckedChanged({
        $grpShortcutOptions.Visible = $rbCreateShortcut.Checked
        $grpCopyFileFolder.Visible = -not $rbCreateShortcut.Checked -and -not $rbDropFileShortcut.Checked
        $grpDropFileShortcut.Visible = $rbDropFileShortcut.Checked
    })

    # Event handlers for Target Type radio buttons
    $rbTargetURL.Add_CheckedChanged({
        if ($rbTargetURL.Checked) {
            $lblTargetValue.Text = "URL (e.g., https://example.com):"
            $txtTargetValue.Text = "https://example.com"
            $btnBrowseTarget.Visible = $false
        }
    })

    $rbTargetFilePath.Add_CheckedChanged({
        if ($rbTargetFilePath.Checked) {
            $lblTargetValue.Text = "File Path (e.g., C:\Program Files\App\App.exe):"
            $txtTargetValue.Text = "C:\Program Files\MyApplication\App.exe"
            $btnBrowseTarget.Visible = $true
        }
    })

    $rbTargetMsApp.Add_CheckedChanged({
        if ($rbTargetMsApp.Checked) {
            $lblTargetValue.Text = "AppUserModelID (e.g., Microsoft.CompanyPortal_8wekyb3d8bbwe!App):"
            $txtTargetValue.Text = "Microsoft.CompanyPortal_8wekyb3d8bbwe!App"
            $btnBrowseTarget.Visible = $false
        }
    })

    #endregion

    #region -- Copy File/Folder Options (Conditional Visibility) --
    $grpCopyFileFolder = New-Object System.Windows.Forms.GroupBox
    $grpCopyFileFolder.Text = "Copy File/Folder Configuration"
    $grpCopyFileFolder.Left = 20
    $grpCopyFileFolder.Top = $yPos
    $grpCopyFileFolder.Width = $Form.ClientSize.Width - 40
    $grpCopyFileFolder.Height = 100
    $grpCopyFileFolder.Font = $FontNormal
    $Form.Controls.Add($grpCopyFileFolder)

    $innerYCopy = 20

    $lblCopySourcePath = New-Object System.Windows.Forms.Label
    $lblCopySourcePath.Text = "Source File or Folder Path:"
    $lblCopySourcePath.Left = 20
    $lblCopySourcePath.Top = $innerYCopy
    $lblCopySourcePath.AutoSize = $true # Corrected: used $true
    $lblCopySourcePath.Font = $FontNormal
    $grpCopyFileFolder.Controls.Add($lblCopySourcePath)
    $innerYCopy += $labelHeight

    $txtCopySourcePath = New-Object System.Windows.Forms.TextBox
    $txtCopySourcePath.Text = "D:\MyDocument.pdf"
    $txtCopySourcePath.Left = 20
    $txtCopySourcePath.Top = $innerYCopy
    $txtCopySourcePath.Width = $grpCopyFileFolder.ClientSize.Width - 150
    $txtCopySourcePath.Height = $textBoxHeight
    $txtCopySourcePath.ReadOnly = $false
    Add-SelectAll $txtCopySourcePath
    $txtCopySourcePath.Font = $FontNormal
    $grpCopyFileFolder.Controls.Add($txtCopySourcePath)

    $btnBrowseCopySource = New-Object System.Windows.Forms.Button
    $btnBrowseCopySource.Text = "Browse..."
    $btnBrowseCopySource.Left = $txtCopySourcePath.Right + 10
    $btnBrowseCopySource.Top = $innerYCopy
    $btnBrowseCopySource.Width = 100
    $btnBrowseCopySource.Height = $textBoxHeight
    $btnBrowseCopySource.Add_Click({
        $choice = Show-ChoicePrompt -Owner $Form -Options @("File", "Folder") -Title "Select Type" `
                                    -Message "Do you want to copy a file or a folder?"

        if ($choice -eq "File") {
            $selectedItem = Get-FileBrowserInput -Title "Select File to Copy" -Filter "All Files (*.*)|*.*"
            if ($selectedItem) {
                $txtCopySourcePath.Text = $selectedItem
            }
        }
        elseif ($choice -eq "Folder") {
            $selectedFolder = Get-FolderBrowserInput -Title "Select Folder to Copy" -OwnerHandle $Form.Handle
            if ($selectedFolder) {
                $txtCopySourcePath.Text = $selectedFolder
            }
        }
    })
    $grpCopyFileFolder.Controls.Add($btnBrowseCopySource)

    # Set initial visibility (opposite of shortcut options)
    $grpCopyFileFolder.Visible = -not $rbCreateShortcut.Checked -and -not $rbDropFileShortcut.Checked
    #endregion

    #region -- Drop File + Create Shortcut Options --
    $grpDropFileShortcut = New-Object System.Windows.Forms.GroupBox
    $grpDropFileShortcut.Text = "Drop File + Create Shortcut Configuration"
    $grpDropFileShortcut.Left = 20
    $grpDropFileShortcut.Top = $yPos
    $grpDropFileShortcut.Width = $Form.ClientSize.Width - 40
    $grpDropFileShortcut.Height = 180
    $grpDropFileShortcut.Font = $FontNormal
    $Form.Controls.Add($grpDropFileShortcut)

    $innerYDrop = 20

    # Source File
    $lblDropSourceFile = New-Object System.Windows.Forms.Label
    $lblDropSourceFile.Text = "Source File to Deploy:"
    $lblDropSourceFile.Left = 20
    $lblDropSourceFile.Top = $innerYDrop
    $lblDropSourceFile.AutoSize = $true
    $lblDropSourceFile.Font = $FontNormal
    $grpDropFileShortcut.Controls.Add($lblDropSourceFile)
    $innerYDrop += $labelHeight

    $txtDropSourceFile = New-Object System.Windows.Forms.TextBox
    $txtDropSourceFile.Text = "C:\Temp\MyFile.pdf"
    $txtDropSourceFile.Left = 20
    $txtDropSourceFile.Top = $innerYDrop
    $txtDropSourceFile.Width = $grpDropFileShortcut.ClientSize.Width - 150
    $txtDropSourceFile.Height = $textBoxHeight
    $txtDropSourceFile.ReadOnly = $false
    Add-SelectAll $txtDropSourceFile
    $txtDropSourceFile.Font = $FontNormal
    $grpDropFileShortcut.Controls.Add($txtDropSourceFile)

    $btnBrowseDropSource = New-Object System.Windows.Forms.Button
    $btnBrowseDropSource.Text = "Browse..."
    $btnBrowseDropSource.Left = $txtDropSourceFile.Right + 10
    $btnBrowseDropSource.Top = $innerYDrop
    $btnBrowseDropSource.Width = 100
    $btnBrowseDropSource.Height = $textBoxHeight
    $btnBrowseDropSource.Add_Click({
        $selectedItem = Get-FileBrowserInput -Title "Select File to Deploy" -Filter "All Files (*.*)|*.*"
        if ($selectedItem) { $txtDropSourceFile.Text = $selectedItem }
    })
    $grpDropFileShortcut.Controls.Add($btnBrowseDropSource)
    $innerYDrop += $textBoxHeight + $controlSpacing

    # Destination Folder
    $lblDropDestFolder = New-Object System.Windows.Forms.Label
    $lblDropDestFolder.Text = "Destination Folder (where file will be dropped, e.g. C:\Users\Public\Shortcuts):"
    $lblDropDestFolder.Left = 20
    $lblDropDestFolder.Top = $innerYDrop
    $lblDropDestFolder.AutoSize = $true
    $lblDropDestFolder.Font = $FontNormal
    $grpDropFileShortcut.Controls.Add($lblDropDestFolder)
    $innerYDrop += $labelHeight

    $txtDropDestFolder = New-Object System.Windows.Forms.TextBox
    $txtDropDestFolder.Text = "C:\Users\Public\Shortcuts"
    $txtDropDestFolder.Left = 20
    $txtDropDestFolder.Top = $innerYDrop
    $txtDropDestFolder.Width = $grpDropFileShortcut.ClientSize.Width - 150
    $txtDropDestFolder.Height = $textBoxHeight
    $txtDropDestFolder.Font = $FontNormal
    $grpDropFileShortcut.Controls.Add($txtDropDestFolder)
    Add-SelectAll $txtDropDestFolder

    $btnBrowseDropDest = New-Object System.Windows.Forms.Button
    $btnBrowseDropDest.Text = "Browse..."
    $btnBrowseDropDest.Left = $txtDropDestFolder.Right + 10
    $btnBrowseDropDest.Top = $innerYDrop
    $btnBrowseDropDest.Width = 100
    $btnBrowseDropDest.Height = $textBoxHeight
    $btnBrowseDropDest.Add_Click({
        $selectedFolder = Get-FolderBrowserInput -Title "Select Destination Folder" -InitialDirectory $txtDropDestFolder.Text -OwnerHandle $Form.Handle
        if ($selectedFolder) { $txtDropDestFolder.Text = $selectedFolder }
    })
    $grpDropFileShortcut.Controls.Add($btnBrowseDropDest)
    $innerYDrop += $textBoxHeight + $controlSpacing

    # Shortcut Icon
    $lblDropIconPath = New-Object System.Windows.Forms.Label
    $lblDropIconPath.Text = "Shortcut Icon (.ico / .png / .jpg — will auto-convert):"
    $lblDropIconPath.Left = 20
    $lblDropIconPath.Top = $innerYDrop
    $lblDropIconPath.AutoSize = $true
    $lblDropIconPath.Font = $FontNormal
    $grpDropFileShortcut.Controls.Add($lblDropIconPath)
    $innerYDrop += $labelHeight

    $txtDropIconPath = New-Object System.Windows.Forms.TextBox
    $txtDropIconPath.Text = ""
    $txtDropIconPath.Left = 20
    $txtDropIconPath.Top = $innerYDrop
    $txtDropIconPath.Width = $grpDropFileShortcut.ClientSize.Width - 220
    $txtDropIconPath.Height = $textBoxHeight
    $txtDropIconPath.ReadOnly = $false
    Add-SelectAll $txtDropIconPath
    $txtDropIconPath.Font = $FontNormal
    $grpDropFileShortcut.Controls.Add($txtDropIconPath)

    # Small icon preview box
    $picDropIconPreview = New-Object System.Windows.Forms.PictureBox
    $picDropIconPreview.Left = $txtDropIconPath.Right + 10
    $picDropIconPreview.Top = $innerYDrop - 2
    $picDropIconPreview.Width = 32
    $picDropIconPreview.Height = 32
    $picDropIconPreview.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
    $picDropIconPreview.SizeMode = [System.Windows.Forms.PictureBoxSizeMode]::Zoom
    $grpDropFileShortcut.Controls.Add($picDropIconPreview)

    $btnBrowseDropIcon = New-Object System.Windows.Forms.Button
    $btnBrowseDropIcon.Text = "Browse..."
    $btnBrowseDropIcon.Left = $picDropIconPreview.Right + 6
    $btnBrowseDropIcon.Top = $innerYDrop
    $btnBrowseDropIcon.Width = 100
    $btnBrowseDropIcon.Height = $textBoxHeight
    $btnBrowseDropIcon.Add_Click({
        $selectedIcon = Get-FileBrowserInput -Title "Select Shortcut Icon" -Filter "Image Files (*.ico;*.png;*.jpg;*.jpeg)|*.ico;*.png;*.jpg;*.jpeg|All Files (*.*)|*.*"
        if ($selectedIcon) {
            $txtDropIconPath.Text = $selectedIcon
            try {
                $picDropIconPreview.Image = [System.Drawing.Image]::FromFile($selectedIcon)
            } catch { $picDropIconPreview.Image = $null }
        }
    })
    $grpDropFileShortcut.Controls.Add($btnBrowseDropIcon)

    # Wire up CheckedChanged for Copy and DropFileShortcut radio buttons
    $rbCopyFileFolder.Add_CheckedChanged({
        $grpCopyFileFolder.Visible = $rbCopyFileFolder.Checked
        $grpShortcutOptions.Visible = $false
        $grpDropFileShortcut.Visible = $false
        & $UpdateDeploymentOptions
    })
    $rbDropFileShortcut.Add_CheckedChanged({
        $grpDropFileShortcut.Visible = $rbDropFileShortcut.Checked
        $grpShortcutOptions.Visible = $false
        $grpCopyFileFolder.Visible = $false
        & $UpdateDeploymentOptions
    })

    $grpDropFileShortcut.Visible = $false
    & $UpdateDeploymentOptions
    #endregion

    #region -- Action Buttons --
    # The three mode group boxes share a top edge, so the window has to clear the
    # tallest of them whichever one is currently showing.
    $tallestGroupBottom = (@($grpShortcutOptions.Bottom, $grpCopyFileFolder.Bottom, $grpDropFileShortcut.Bottom) |
                           Measure-Object -Maximum).Maximum
    $buttonRowHeight = 35
    $Form.ClientSize = New-Object System.Drawing.Size(
        $Form.ClientSize.Width,
        ($tallestGroupBottom + 20 + $buttonRowHeight + 20))

    $btnGenerate = New-Object System.Windows.Forms.Button
    $btnGenerate.Text = "Generate Package"
    $btnGenerate.Width = 130
    $btnGenerate.Height = $buttonRowHeight
    $btnGenerate.Font = $FontNormal
    $Form.Controls.Add($btnGenerate)

    $btnCancel = New-Object System.Windows.Forms.Button
    $btnCancel.Text = "Cancel"
    $btnCancel.Width = 100
    $btnCancel.Height = $buttonRowHeight
    $btnCancel.Font = $FontNormal
    $Form.Controls.Add($btnCancel)

    $btnCancel.Left = $Form.ClientSize.Width - $btnCancel.Width - 20
    $btnGenerate.Left = $btnCancel.Left - $btnGenerate.Width - 10
    $btnGenerate.Top = $Form.ClientSize.Height - $buttonRowHeight - 20
    $btnCancel.Top = $btnGenerate.Top

    # Anchors go on only now the form is its final size. Applied earlier, every
    # Bottom-anchored control would shift by the difference between the starting
    # height and this one and end up off the bottom of the window.
    $anchorTLR = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
    foreach ($c in @($txtOutputFolder, $grpActionType, $grpDeployment,
                     $grpShortcutOptions, $grpCopyFileFolder, $grpDropFileShortcut)) {
        $c.Anchor = $anchorTLR
    }
    # Controls inside the group boxes stretch with their parent.
    foreach ($c in @($txtTargetValue, $txtIconPath, $txtCopySourcePath,
                     $txtDropSourceFile, $txtDropDestFolder, $txtDropIconPath)) {
        $c.Anchor = $anchorTLR
    }
    $anchorTR = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Right
    foreach ($c in @($btnBrowseOutput, $btnBrowseTarget, $btnBrowseIcon, $picIconPreview,
                     $btnBrowseCopySource, $btnBrowseDropSource, $btnBrowseDropDest,
                     $btnBrowseDropIcon, $picDropIconPreview)) {
        $c.Anchor = $anchorTR
    }
    $anchorBR = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Right
    $btnGenerate.Anchor = $anchorBR
    $btnCancel.Anchor = $anchorBR

    # The current layout is the smallest sensible size; growing from here is fine.
    $chromeWidth  = $Form.Width - $Form.ClientSize.Width
    $chromeHeight = $Form.Height - $Form.ClientSize.Height
    $Form.MinimumSize = New-Object System.Drawing.Size(
        ($Form.ClientSize.Width + $chromeWidth),
        ($Form.ClientSize.Height + $chromeHeight))

    $script:FormResult = $null

    $btnGenerate.Add_Click({
        # --- Validation Logic ---
        $errors = @()

        if ([string]::IsNullOrWhiteSpace($txtShortcutName.Text)) { $errors += "Application/Shortcut Name is required." }
        if ([string]::IsNullOrWhiteSpace($txtShortcutVersion.Text)) { $errors += "Version is required." }
        if ([string]::IsNullOrWhiteSpace($txtOutputFolder.Text)) { $errors += "Output Folder is required." }
        elseif (-not (Test-Path $txtOutputFolder.Text -PathType Container)) { $errors += "Output Folder does not exist." }

        if (-not $chkDesktop.Checked -and -not $chkStartMenu.Checked) {
            $errors += "Choose at least one location to place the shortcut in (Desktop or Start Menu)."
        }

        if ($rbCreateShortcut.Checked) {
            if ([string]::IsNullOrWhiteSpace($txtTargetValue.Text)) { $errors += "Shortcut Target Value is required." }

            if ($rbTargetFilePath.Checked) {
                if (-not (Test-Path $txtTargetValue.Text)) { $errors += "Shortcut Target File Path does not exist." }
            } elseif ($rbTargetURL.Checked) {
                if (-not ($txtTargetValue.Text -match '^(https?|ftp|sftp|file)://')) {
                    $errors += "Invalid URL format for Shortcut Target. Must start with http(s)://, ftp://, sftp://, or file://."
                }
            }

            if ([string]::IsNullOrWhiteSpace($txtIconPath.Text)) { $errors += "Shortcut Icon Path is required." }
            elseif (-not (Test-Path $txtIconPath.Text -PathType Leaf)) { $errors += "Shortcut Icon file does not exist." }
            elseif ((Get-Item $txtIconPath.Text).Extension -notin @('.ico','.png','.jpg','.jpeg')) {
                $errors += "Shortcut Icon must be a .ico, .png, or .jpg file."
            }

        } elseif ($rbCopyFileFolder.Checked) {
            if ([string]::IsNullOrWhiteSpace($txtCopySourcePath.Text)) { $errors += "Source File or Folder Path is required for copying." }
            elseif (-not (Test-Path $txtCopySourcePath.Text)) { $errors += "Source File or Folder for copying does not exist." }
        } elseif ($rbDropFileShortcut.Checked) {
            if ([string]::IsNullOrWhiteSpace($txtDropSourceFile.Text)) { $errors += "Source File is required for Drop File + Shortcut." }
            elseif (-not (Test-Path $txtDropSourceFile.Text -PathType Leaf)) { $errors += "Source File for Drop File + Shortcut does not exist." }
            if ([string]::IsNullOrWhiteSpace($txtDropDestFolder.Text)) { $errors += "Destination Folder is required for Drop File + Shortcut." }
            if ([string]::IsNullOrWhiteSpace($txtDropIconPath.Text)) { $errors += "Icon Path is required for Drop File + Shortcut." }
            elseif (-not (Test-Path $txtDropIconPath.Text -PathType Leaf)) { $errors += "Icon file for Drop File + Shortcut does not exist." }
            elseif ((Get-Item $txtDropIconPath.Text).Extension -notin @('.ico','.png','.jpg','.jpeg')) { $errors += "Icon must be a .ico, .png, or .jpg file." }
        }

        if ($errors.Count -gt 0) {
            [System.Windows.Forms.MessageBox]::Show(($errors | Out-String), "Validation Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning)
            return
        }

        # Collect all inputs into a PSCustomObject
        $script:FormResult = [PSCustomObject]@{
            ShortcutName        = $txtShortcutName.Text.Trim()
            ShortcutVersion     = $txtShortcutVersion.Text.Trim()
            OutputFolder        = $txtOutputFolder.Text.Trim()
            DeployScope         = if ($rbScopeUser.Checked) { "User" } else { "System" }
            PlaceOnDesktop      = $chkDesktop.Checked
            PlaceInStartMenu    = $chkStartMenu.Checked
            ActionType          = if ($rbCreateShortcut.Checked) { "CreateShortCut" } elseif ($rbCopyFileFolder.Checked) { "CopyFileFolder" } else { "DropFileShortcut" }
            ShortcutTargetType = if ($rbCreateShortcut.Checked) {
                                     if ($rbTargetURL.Checked) { "URL" }
                                     elseif ($rbTargetFilePath.Checked) { "FilePath" }
                                     elseif ($rbTargetMsApp.Checked) { "MsApp" }
                                     else { $null }
                                   } else { $null }
            ShortcutTarget      = if ($rbCreateShortcut.Checked) { $txtTargetValue.Text.Trim() } else { $null }
            ShortcutIcon        = if ($rbCreateShortcut.Checked) { $txtIconPath.Text.Trim() } else { $null }
            CopySourcePath      = if ($rbCopyFileFolder.Checked) { $txtCopySourcePath.Text.Trim() } else { $null }
            DropSourceFile      = if ($rbDropFileShortcut.Checked) { $txtDropSourceFile.Text.Trim() } else { $null }
            DropDestFolder      = if ($rbDropFileShortcut.Checked) { $txtDropDestFolder.Text.Trim() } else { $null }
            DropIconPath        = if ($rbDropFileShortcut.Checked) { $txtDropIconPath.Text.Trim() } else { $null }
        }
        $Form.Close()
    })

    $btnCancel.Add_Click({
        $script:FormResult = $null
        $Form.Close()
    })
    #endregion

    $Form.ShowDialog() | Out-Null
    return $script:FormResult
}
#endregion

#region Main Script Logic Execution

# Define common paths (LogFile needs to be defined early for Write-Log to work)
$WorkingDir = Join-Path -Path $env:TEMP -ChildPath "IntuneWinPackage\TempApp"
$Script:LogFile = Join-Path -Path $WorkingDir -ChildPath "PackagingLog.txt"

# Create a temporary working directory for initial logging
try {
    New-Item -ItemType Directory -Path $WorkingDir -Force | Out-Null
} catch {
    Show-ErrorAndExit -Message "Failed to create initial working directory: $WorkingDir. Error: $($_.Exception.Message)" `
                      -LogMessage "Failed to create initial working directory: $WorkingDir. Error: $($_.Exception.Message)"
}

Write-Log -Message "Script started. Initial log file: $Script:LogFile" -LogFile $Script:LogFile

# Check for the packaging tool up front, so a missing IntuneWinAppUtil.exe is dealt
# with before the user fills in the whole form rather than after.
$IntuneWinAppUtilPath = Join-Path -Path $PSScriptRoot -ChildPath "IntuneWinAppUtil.exe"
if (-not (Confirm-IntuneWinAppUtil -Path $IntuneWinAppUtilPath)) {
    Write-Log -Message "IntuneWinAppUtil.exe unavailable. Exiting script." -LogFile $Script:LogFile
    exit 1
}

# Get all inputs from the single GUI window
$UserInput = Show-MainConfigurationGUI

if ($UserInput -eq $null) {
    Show-ErrorAndExit -Message 'Script terminated by user cancellation or no inputs provided.' -LogMessage 'User cancelled main GUI. Exiting script.' -LogFile $Script:LogFile
}

# Update paths based on UserInput — structure:
#   <SelectedFolder>\               ← project root (intunewin, detection, instructions)
#   <SelectedFolder>\TempWorkingDir\ ← temp files (safely deleted)
$ShortcutName    = $UserInput.ShortcutName
$ShortcutVersion = $UserInput.ShortcutVersion
$ProjectFolder   = $UserInput.OutputFolder                                          # use folder exactly as chosen
$WorkingDir      = Join-Path -Path $ProjectFolder -ChildPath "TempWorkingDir"      # temp files only
$OutputFolder    = $ProjectFolder                                                   # .intunewin goes here
$Script:LogFile  = Join-Path -Path $WorkingDir -ChildPath "PackagingLog.txt"

# Create temp working directory inside the chosen project folder
try {
    New-Item -ItemType Directory -Path $WorkingDir -Force | Out-Null
} catch {
    Show-ErrorAndExit -Message "Failed to create TempWorkingDir: $WorkingDir. Error: $($_.Exception.Message)" `
                      -LogMessage "Failed to create project directories. Error: $($_.Exception.Message)" -LogFile $Script:LogFile
}
# Start Writing the Log
Write-Log -Message "User provided Shortcut Name: $($UserInput.ShortcutName)" -LogFile $Script:LogFile
Write-Log -Message "User provided Version: $($UserInput.ShortcutVersion)" -LogFile $Script:LogFile
Write-Log -Message "User provided Output Folder: $($UserInput.OutputFolder)" -LogFile $Script:LogFile
Write-Log -Message "User chose Action Type: $($UserInput.ActionType)" -LogFile $Script:LogFile

# Check IntuneWinAppUtil for packaging
# $IntuneWinAppUtilPath was resolved and verified at startup.
$IntuneWinFile = Join-Path -Path $ProjectFolder -ChildPath "Install_$ShortcutName.intunewin"

if (Test-Path $IntuneWinFile) {
    if (-not (DeleteFileWithConfirmation -FilePath $IntuneWinFile -LogFile $Script:LogFile -FileNameForPrompt "$ShortcutName.intunewin")) {
        Show-ErrorAndExit -Message "Failed to delete existing .intunewin file. Exiting." `
                          -LogMessage "Failed to delete existing .intunewin file. Exiting." -LogFile $Script:LogFile
    }
}
##### Log the chooses
if ($UserInput.ActionType -eq "CreateShortCut") {
    Write-Log -Message "Shortcut Target Type: $($UserInput.ShortcutTargetType)" -LogFile $Script:LogFile
    Write-Log -Message "Shortcut Target: $($UserInput.ShortcutTarget)" -LogFile $Script:LogFile
    Write-Log -Message "Shortcut Icon Path: $($UserInput.ShortcutIcon)" -LogFile $Script:LogFile
} elseif ($UserInput.ActionType -eq "CopyFileFolder") {
    Write-Log -Message "Copy Source Path: $($UserInput.CopySourcePath)" -LogFile $Script:LogFile
} else { # DropFileShortcut
    Write-Log -Message "Drop Source File: $($UserInput.DropSourceFile)" -LogFile $Script:LogFile
    Write-Log -Message "Drop Destination Folder: $($UserInput.DropDestFolder)" -LogFile $Script:LogFile
    Write-Log -Message "Drop Shortcut Icon: $($UserInput.DropIconPath)" -LogFile $Script:LogFile
}


# Create Version, Install, Uninstall, Detection, Instructions files for Intune
$InstallScriptPath = Join-Path -Path $WorkingDir -ChildPath "Install_$ShortcutName.ps1"
$UninstallScriptPath = Join-Path -Path $WorkingDir -ChildPath "Uninstall_$ShortcutName.ps1"
$DetectionScriptPath = Join-Path -Path $WorkingDir -ChildPath "Detection_$ShortcutName.ps1"
$InstructionsFilePath = Join-Path -Path $ProjectFolder -ChildPath "IntuneInstructions_$ShortcutName.txt"
$ShortcutVersionInstallPath = Join-Path -Path $WorkingDir -ChildPath "$ShortcutVersion.ini"

# Generate common paths for installation scripts
# Endpoint paths differ by scope. For per-user installs these must stay unexpanded
# so they resolve for whoever the app installs for -- the strings below are emitted
# verbatim into the generated scripts, which expand them at deployment time.
$IsPerUser = ($UserInput.DeployScope -eq "User")

if ($IsPerUser) {
    $PublicDesktopFolder = '$env:USERPROFILE\Desktop'
    $StartMenuFolder     = '$env:APPDATA\Microsoft\Windows\Start Menu\Programs'
    $ShortcutIconPath    = '$env:APPDATA\ShortcutsIcons'
    $ShortcutVersionPath = '$env:APPDATA\ShortcutsVersion\' + $ShortcutName
    $IconLocationRoot    = '%APPDATA%\ShortcutsIcons'
    $IntuneContext       = "User"
} else {
    $PublicDesktopFolder = 'C:\Users\Public\Desktop'
    $StartMenuFolder     = 'C:\ProgramData\Microsoft\Windows\Start Menu\Programs'
    $ShortcutIconPath    = 'C:\ProgramData\ShortcutsIcons'
    $ShortcutVersionPath = 'C:\ProgramData\ShortcutsVersion\' + $ShortcutName
    $IconLocationRoot    = '%ALLUSERSPROFILE%\ShortcutsIcons'
    $IntuneContext       = "System"
}

# Where the .lnk (or copied item) is placed on the endpoint.
$DeployFolders = @()
if ($UserInput.PlaceOnDesktop)   { $DeployFolders += $PublicDesktopFolder }
if ($UserInput.PlaceInStartMenu) { $DeployFolders += $StartMenuFolder }
if ($DeployFolders.Count -eq 0)  { $DeployFolders += $PublicDesktopFolder }

# A PowerShell array literal for the generated scripts, e.g. "C:\...", "$env:APPDATA\..."
$DeployFoldersLiteral = (($DeployFolders | ForEach-Object { '"' + $_ + '"' }) -join ', ')

Write-Log -Message "Deployment scope: $($UserInput.DeployScope) (Intune $IntuneContext context)" -LogFile $Script:LogFile
Write-Log -Message "Deployment folders: $($DeployFolders -join ' ; ')" -LogFile $Script:LogFile
$CopyFile = $UserInput.CopySourcePath # Use value from GUI

# Create Version file for Intune
@"
# Version.ini
# Version control
$ShortcutVersion
"@ | Set-Content -Path $ShortcutVersionInstallPath -Encoding UTF8
Write-Log -Message "Created version file: $ShortcutVersionInstallPath" -LogFile $Script:LogFile

# Create instructions file for Intune
@"
Intune Packaging Instructions for $ShortcutName :

Install Command: powershell.exe -ExecutionPolicy Bypass -File ".\Install_$ShortcutName.ps1"
Uninstall Command: powershell.exe -ExecutionPolicy Bypass -File ".\Uninstall_$ShortcutName.ps1"
Detection Rules: Check Detection Script

Install behaviour: $IntuneContext
  Set "Install behavior" to $IntuneContext on the Program tab, otherwise the paths
  below will not resolve for the intended user.

Deploys to:
$(($DeployFolders | ForEach-Object { "  $_" }) -join "`r`n")
"@ | Set-Content -Path $InstructionsFilePath
Write-Log -Message "Created Instructions file: $InstructionsFilePath" -LogFile $Script:LogFile

#++++++++++++++++++++++++++++++++++++++++++#

# Helper: if the icon is a PNG/JPG, convert it to .ico in the working dir and return the new path
function Resolve-IconPath {
    param([string]$IconPath, [string]$WorkingDir, [string]$ShortcutName)
    $ext = [System.IO.Path]::GetExtension($IconPath).ToLower()
    if ($ext -in @('.png','.jpg','.jpeg')) {
        $convertedIco = Join-Path $WorkingDir "$ShortcutName-converted.ico"
        Write-Log -Message "Converting '$IconPath' to .ico -> '$convertedIco'" -LogFile $Script:LogFile
        Convert-ImageToIco -SourceImagePath $IconPath -DestIcoPath $convertedIco
        return $convertedIco
    }
    return $IconPath
}

#Process the user's choice

if ($UserInput.ActionType -eq "CopyFileFolder") {

    # Copy the selected file/folder to the working directory
    try {
        Copy-Item -Path $CopyFile -Destination $WorkingDir -Recurse -Force -ErrorAction Stop
        $FileName = [System.IO.Path]::GetFileName($CopyFile)
        $FileExtension = [System.IO.Path]::GetExtension($CopyFile)
        $NewFileNameWithExtension = "$ShortcutName$FileExtension"
        Write-Log -Message "Copied file/folder '$FileName' to: $WorkingDir" -LogFile $Script:LogFile
        Rename-Item -Path (Join-Path -Path $WorkingDir -ChildPath $FileName) -NewName $NewFileNameWithExtension -ErrorAction Stop
        Write-Log -Message " Renamed '$FileName' to '$NewFileNameWithExtension'" -LogFile $Script:LogFile
    }
    catch {
        Show-ErrorAndExit -Message "Failed to copy file/folder '$CopyFile' to working directory. Error: $($_.Exception.Message)" `
                          -LogMessage "Failed to copy file/folder '$CopyFile'. Error: $($_.Exception.Message)" -LogFile $Script:LogFile
    }

    # Create Install file for Intune - File / Folder
    @"
# Install_$ShortcutName.ps1
# Copy the item into place ($($UserInput.DeployScope) scope)

# Source files sit beside this script. Resolve them against the script's own
# folder rather than ".\", which points at whatever working directory the caller
# happened to have - that is the content folder under Intune, but not when the
# script is run by hand or elevated, where it becomes C:\Windows\System32.
`$SourceDir = if (`$PSScriptRoot) { `$PSScriptRoot } else { Split-Path -Parent `$MyInvocation.MyCommand.Definition }

`$Destinations   = @($DeployFoldersLiteral)
`$VersionFolder  = "$ShortcutVersionPath"

foreach (`$dest in `$Destinations) {
    if (-not (Test-Path `$dest)) { New-Item -ItemType Directory -Path `$dest -Force | Out-Null }
    Copy-Item -Path (Join-Path `$SourceDir "$NewFileNameWithExtension") -Destination `$dest -Recurse -Force -ErrorAction Stop
}

if (-not (Test-Path `$VersionFolder)) { New-Item -ItemType Directory -Path `$VersionFolder -Force | Out-Null }
Copy-Item -Path (Join-Path `$SourceDir "$ShortcutVersion.ini") -Destination `$VersionFolder -Recurse -Force -ErrorAction Stop
"@ | Set-Content -Path $InstallScriptPath

    # Log the creation of the install script
    Write-Log -Message "Created install script: $InstallScriptPath" -LogFile $Script:LogFile

    # Create Uninstall file for Intune
    @"
# Uninstall_$ShortcutName.ps1
# Remove the item from every location it was deployed to
`$Destinations  = @($DeployFoldersLiteral)
`$VersionFolder = "$ShortcutVersionPath"

foreach (`$dest in `$Destinations) {
    Remove-Item -Path (Join-Path `$dest "$NewFileNameWithExtension") -Recurse -Force -ErrorAction SilentlyContinue
}
Remove-Item -Path (Join-Path `$VersionFolder "$ShortcutVersion.ini") -Force -ErrorAction SilentlyContinue
"@ | Set-Content -Path $UninstallScriptPath

    # Log the creation of the uninstall script
    Write-Log -Message "Created uninstall script: $UninstallScriptPath" -LogFile $Script:LogFile

    # Create Detection file for Intune
    @"
# Detection_$ShortcutName.ps1
# Detection Script for $ShortcutName (Copy File/Folder)
`$Destinations  = @($DeployFoldersLiteral)
`$VersionFolder = "$ShortcutVersionPath"

`$detected = Test-Path (Join-Path `$VersionFolder "$ShortcutVersion.ini")
foreach (`$dest in `$Destinations) {
    if (-not (Test-Path (Join-Path `$dest "$NewFileNameWithExtension"))) { `$detected = `$false }
}

if (`$detected) {
    Write-Host "Version .ini file and item installation detected."
    exit 0
} else {
    Write-Host "Version .ini file or item installation not detected."
    exit 1
}
"@ | Set-Content -Path $DetectionScriptPath

    # Log the creation of the detection script
    Write-Log -Message "Created detection script: $DetectionScriptPath" -LogFile $Script:LogFile

}elseif ($UserInput.ActionType -eq "CreateShortCut") {
        $ShortcutTargetType = $UserInput.ShortcutTargetType
        $ShortcutTarget = $UserInput.ShortcutTarget
        $ShortcutIcon = Resolve-IconPath -IconPath $UserInput.ShortcutIcon -WorkingDir $WorkingDir -ShortcutName $ShortcutName

        # Generate shortcut (.lnk) file in working directory
        $ShortcutPath = Join-Path -Path $WorkingDir -ChildPath "$ShortcutName.lnk"
        try {
            $WScriptShell = New-Object -ComObject WScript.Shell
            $Shortcut = $WScriptShell.CreateShortcut($ShortcutPath)
            if ($ShortcutTargetType.ToLower() -eq 'msapp') {
                $Shortcut.TargetPath = "%windir%\explorer.exe"
                $Shortcut.Arguments = "shell:AppsFolder\$ShortcutTarget"
            } else {
                $Shortcut.TargetPath = $ShortcutTarget
            }
            $Shortcut.IconLocation = "$IconLocationRoot\$ShortcutName.ico"
            $Shortcut.Save()
            Write-Log -Message "Created shortcut: $ShortcutPath" -LogFile $Script:LogFile
        }
        catch {
            Show-ErrorAndExit -Message "Failed to create shortcut file. Error: $($_.Exception.Message)" `
                              -LogMessage "Failed to create shortcut file. Error: $($_.Exception.Message)" -LogFile $Script:LogFile
        }

        # Copy the shortcut icon to working directory
        try {
            Copy-Item -Path "$ShortcutIcon" -Destination "$WorkingDir\$ShortcutName.ico" -Force -ErrorAction Stop
            Write-Log -Message "Copied icon to: $WorkingDir\$ShortcutName.ico" -LogFile $Script:LogFile
        }
        catch {
            Show-ErrorAndExit -Message "Failed to copy shortcut icon. Error: $($_.Exception.Message)" `
                              -LogMessage "Failed to copy shortcut icon. Error: $($_.Exception.Message)" -LogFile $Script:LogFile
        }
        #===========
        # Build Install script content
        @"
# Install_$ShortcutName.ps1
# Deploy the shortcut, its icon and the version stamp ($($UserInput.DeployScope) scope)

# Source files sit beside this script. Resolve them against the script's own
# folder rather than ".\", which points at whatever working directory the caller
# happened to have - that is the content folder under Intune, but not when the
# script is run by hand or elevated, where it becomes C:\Windows\System32.
`$SourceDir = if (`$PSScriptRoot) { `$PSScriptRoot } else { Split-Path -Parent `$MyInvocation.MyCommand.Definition }

`$Destinations   = @($DeployFoldersLiteral)
`$IconFolder     = "$ShortcutIconPath"
`$VersionFolder  = "$ShortcutVersionPath"

if (-not (Test-Path `$IconFolder)) { New-Item -ItemType Directory -Path `$IconFolder -Force | Out-Null }
Copy-Item -Path (Join-Path `$SourceDir "$ShortcutName.ico") -Destination `$IconFolder -Force -ErrorAction Stop

foreach (`$dest in `$Destinations) {
    if (-not (Test-Path `$dest)) { New-Item -ItemType Directory -Path `$dest -Force | Out-Null }
    Copy-Item -Path (Join-Path `$SourceDir "$ShortcutName.lnk") -Destination `$dest -Force -ErrorAction Stop
}

if (-not (Test-Path `$VersionFolder)) { New-Item -ItemType Directory -Path `$VersionFolder -Force | Out-Null }
Copy-Item -Path (Join-Path `$SourceDir "$ShortcutVersion.ini") -Destination `$VersionFolder -Force -ErrorAction Stop
"@ | Set-Content -Path $InstallScriptPath
        Write-Log -Message "Created install script: $InstallScriptPath" -LogFile $Script:LogFile

        # Build Uninstall script content
        @"
# Uninstall_$ShortcutName.ps1
# Remove the shortcut from every location, plus the icon and version stamp
`$Destinations  = @($DeployFoldersLiteral)
`$IconFolder    = "$ShortcutIconPath"
`$VersionFolder = "$ShortcutVersionPath"

foreach (`$dest in `$Destinations) {
    Remove-Item -Path (Join-Path `$dest "$ShortcutName.lnk") -Force -ErrorAction SilentlyContinue
}
Remove-Item -Path (Join-Path `$IconFolder "$ShortcutName.ico") -Force -ErrorAction SilentlyContinue
Remove-Item -Path (Join-Path `$VersionFolder "$ShortcutVersion.ini") -Force -ErrorAction SilentlyContinue
"@ | Set-Content -Path $UninstallScriptPath
        Write-Log -Message "Created uninstall script: $UninstallScriptPath" -LogFile $Script:LogFile

        # Create Detection file for Intune ###
        @"
# Detection_$ShortcutName.ps1
# Detection Script for $ShortcutName
`$Destinations  = @($DeployFoldersLiteral)
`$VersionFolder = "$ShortcutVersionPath"

`$detected = Test-Path (Join-Path `$VersionFolder "$ShortcutVersion.ini")
foreach (`$dest in `$Destinations) {
    if (-not (Test-Path (Join-Path `$dest "$ShortcutName.lnk"))) { `$detected = `$false }
}

if (`$detected) {
    Write-Host "Version .ini file and Shortcut installation detected."
    exit 0
} else {
    Write-Host "Version .ini file and Shortcut installation not detected."
    exit 1
}
"@ | Set-Content -Path $DetectionScriptPath
        Write-Log -Message "Created detection script: $DetectionScriptPath" -LogFile $Script:LogFile

}
# End if ($UserInput.ActionType -eq "CreateShortCut")

#region -- Drop File + Create Shortcut --
elseif ($UserInput.ActionType -eq "DropFileShortcut") {
    $DropSourceFile  = $UserInput.DropSourceFile
    $DropDestFolder  = $UserInput.DropDestFolder
    $DropIconPath    = Resolve-IconPath -IconPath $UserInput.DropIconPath -WorkingDir $WorkingDir -ShortcutName $ShortcutName
    $DropFileName    = [System.IO.Path]::GetFileName($DropSourceFile)
    $DropFileExt     = [System.IO.Path]::GetExtension($DropSourceFile)
    $DropDeployedName = "$ShortcutName$DropFileExt"
    $DropDeployedPath = "$DropDestFolder\$DropDeployedName"

    # Copy the source file into the working directory (renamed)
    try {
        Copy-Item -Path $DropSourceFile -Destination "$WorkingDir\$DropDeployedName" -Force -ErrorAction Stop
        Write-Log -Message "Copied source file '$DropSourceFile' to working dir as '$DropDeployedName'" -LogFile $Script:LogFile
    }
    catch {
        Show-ErrorAndExit -Message "Failed to copy source file. Error: $($_.Exception.Message)" `
                          -LogMessage "Failed to copy source file. Error: $($_.Exception.Message)" -LogFile $Script:LogFile
    }

    # Copy the icon into the working directory
    try {
        Copy-Item -Path $DropIconPath -Destination "$WorkingDir\$ShortcutName.ico" -Force -ErrorAction Stop
        Write-Log -Message "Copied icon '$DropIconPath' to working dir as '$ShortcutName.ico'" -LogFile $Script:LogFile
    }
    catch {
        Show-ErrorAndExit -Message "Failed to copy icon file. Error: $($_.Exception.Message)" `
                          -LogMessage "Failed to copy icon file. Error: $($_.Exception.Message)" -LogFile $Script:LogFile
    }

    # Create the .lnk shortcut in the working directory pointing to the deployed file location
    $ShortcutPath = Join-Path -Path $WorkingDir -ChildPath "$ShortcutName.lnk"
    try {
        $WScriptShell = New-Object -ComObject WScript.Shell
        $Shortcut = $WScriptShell.CreateShortcut($ShortcutPath)
        $Shortcut.TargetPath    = $DropDeployedPath
        $Shortcut.IconLocation  = "$ShortcutIconPath\$ShortcutName.ico"
        $Shortcut.WorkingDirectory = $DropDestFolder
        $Shortcut.Save()
        Write-Log -Message "Created shortcut: $ShortcutPath -> $DropDeployedPath" -LogFile $Script:LogFile
    }
    catch {
        Show-ErrorAndExit -Message "Failed to create shortcut. Error: $($_.Exception.Message)" `
                          -LogMessage "Failed to create shortcut. Error: $($_.Exception.Message)" -LogFile $Script:LogFile
    }

    # Install script
    @"
# Install_$ShortcutName.ps1
# Drop the file, then place a shortcut to it ($($UserInput.DeployScope) scope)

# Source files sit beside this script. Resolve them against the script's own
# folder rather than ".\", which points at whatever working directory the caller
# happened to have - that is the content folder under Intune, but not when the
# script is run by hand or elevated, where it becomes C:\Windows\System32.
`$SourceDir = if (`$PSScriptRoot) { `$PSScriptRoot } else { Split-Path -Parent `$MyInvocation.MyCommand.Definition }

`$Destinations   = @($DeployFoldersLiteral)
`$DropFolder     = "$DropDestFolder"
`$IconFolder     = "$ShortcutIconPath"
`$VersionFolder  = "$ShortcutVersionPath"

# 1. Ensure destination folder exists and copy the file there
if (-not (Test-Path `$DropFolder)) { New-Item -ItemType Directory -Path `$DropFolder -Force | Out-Null }
Copy-Item -Path (Join-Path `$SourceDir "$DropDeployedName") -Destination `$DropFolder -Force -ErrorAction Stop

# 2. Copy icon to the icon folder
if (-not (Test-Path `$IconFolder)) { New-Item -ItemType Directory -Path `$IconFolder -Force | Out-Null }
Copy-Item -Path (Join-Path `$SourceDir "$ShortcutName.ico") -Destination `$IconFolder -Force -ErrorAction Stop

# 3. Place the shortcut in each chosen location
foreach (`$dest in `$Destinations) {
    if (-not (Test-Path `$dest)) { New-Item -ItemType Directory -Path `$dest -Force | Out-Null }
    Copy-Item -Path (Join-Path `$SourceDir "$ShortcutName.lnk") -Destination `$dest -Force -ErrorAction Stop
}

# 4. Version tracking
if (-not (Test-Path `$VersionFolder)) { New-Item -ItemType Directory -Path `$VersionFolder -Force | Out-Null }
Copy-Item -Path (Join-Path `$SourceDir "$ShortcutVersion.ini") -Destination `$VersionFolder -Force -ErrorAction Stop
"@ | Set-Content -Path $InstallScriptPath
    Write-Log -Message "Created install script: $InstallScriptPath" -LogFile $Script:LogFile

    # Uninstall script
    @"
# Uninstall_$ShortcutName.ps1
`$Destinations  = @($DeployFoldersLiteral)
`$IconFolder    = "$ShortcutIconPath"
`$VersionFolder = "$ShortcutVersionPath"

foreach (`$dest in `$Destinations) {
    Remove-Item -Path (Join-Path `$dest "$ShortcutName.lnk") -Force -ErrorAction SilentlyContinue
}
Remove-Item -Path (Join-Path `$IconFolder "$ShortcutName.ico") -Force -ErrorAction SilentlyContinue
Remove-Item -Path "$DropDeployedPath" -Force -ErrorAction SilentlyContinue
Remove-Item -Path (Join-Path `$VersionFolder "$ShortcutVersion.ini") -Force -ErrorAction SilentlyContinue
"@ | Set-Content -Path $UninstallScriptPath
    Write-Log -Message "Created uninstall script: $UninstallScriptPath" -LogFile $Script:LogFile

    # Detection script
    @"
# Detection_$ShortcutName.ps1
`$Destinations  = @($DeployFoldersLiteral)
`$VersionFolder = "$ShortcutVersionPath"

`$detected = (Test-Path (Join-Path `$VersionFolder "$ShortcutVersion.ini")) -and (Test-Path "$DropDeployedPath")
foreach (`$dest in `$Destinations) {
    if (-not (Test-Path (Join-Path `$dest "$ShortcutName.lnk"))) { `$detected = `$false }
}

if (`$detected) {
    Write-Host "Version file, shortcut, and deployed file all detected."
    exit 0
} else {
    Write-Host "One or more components not detected."
    exit 1
}
"@ | Set-Content -Path $DetectionScriptPath
    Write-Log -Message "Created detection script: $DetectionScriptPath" -LogFile $Script:LogFile
}
#endregion Drop File + Create Shortcut

Close-ProgressWindow
Show-ProgressWindow -Title "Packaging Win32 App..." -Message "Creating .intunewin file, please wait. This may take a moment."
Write-Log -Message "Executing IntuneWinAppUtil.exe" -LogFile $Script:LogFile

$Arguments = "-c `"$WorkingDir`" -s `"$InstallScriptPath`" -o `"$OutputFolder`""
Write-Log -Message "Executing: $IntuneWinAppUtilPath $Arguments" -LogFile $Script:LogFile

$Process = Start-Process -FilePath $IntuneWinAppUtilPath -ArgumentList $Arguments -Wait -PassThru -WindowStyle Hidden
Write-Log -Message "Process exit code: $($Process.ExitCode)" -LogFile $Script:LogFile

# Handle process exit codes
if ($Process.ExitCode -eq 0) {
    Write-Log -Message "Packaging completed successfully! .intunewin file is located at $OutputFolder" -LogFile $Script:LogFile
} else {
    Write-Log -Message "Packaging failed with exit code $($Process.ExitCode). Check the log file for details: $($Script:LogFile)" -LogFile $Script:LogFile
}

# Copy Detection Script to Output Folder for easy access
Copy-Item -Path $DetectionScriptPath -Destination $OutputFolder -Recurse -Force -ErrorAction SilentlyContinue
Write-Log -Message "Copied Detection script to output folder: $OutputFolder" -LogFile $Script:LogFile

Close-ProgressWindow

#region -- Post-Package GUI: Test Deployment + Cleanup --
#region -- Post-Package GUI: Test Deployment + Cleanup --
function Show-PostPackageGUI {
    param(
        [string]$ShortcutName,
        [string]$WorkingDir,
        [string]$ProjectFolder,
        [string]$InstallScriptPath,
        [string]$UninstallScriptPath,
        [string]$DetectionScriptPath,
        [string]$LogFile
    )

    $Form = New-Object System.Windows.Forms.Form
    $Form.Text = "Package Complete - $ShortcutName"
    $Form.StartPosition = 'CenterScreen'
    $Form.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::Sizable
    $Form.MaximizeBox = $true
    # This window sticks around while the user runs test installs, so it behaves
    # like a normal window: raised once when it opens (below), then free to be
    # covered up or minimised out of the way.
    $Form.MinimizeBox = $true
    $Form.Add_Shown({ Show-FormInForeground -Form $this })

    $FontHeader = [System.Drawing.Font]::new("Microsoft Sans Serif", 12, [System.Drawing.FontStyle]::Bold)
    $FontNormal = [System.Drawing.Font]::new("Microsoft Sans Serif", 10)
    $FontSmall  = [System.Drawing.Font]::new("Microsoft Sans Serif", 9)

    # Size the window to its content. Project paths can be long, so measure them
    # rather than guessing a fixed width and clipping. 620 keeps the widest button
    # row from wrapping; the screen caps it so a deep path cannot run off-screen.
    $lblProjectText = "Project folder:     $ProjectFolder"
    $lblWorkingText = "Temp working dir:  $WorkingDir"
    $widestText = 0
    foreach ($t in @($lblProjectText, $lblWorkingText)) {
        $w = [System.Windows.Forms.TextRenderer]::MeasureText($t, $FontSmall).Width
        if ($w -gt $widestText) { $widestText = $w }
    }
    $minContentWidth = 620
    $maxContentWidth = [int]([System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea.Width * 0.9)
    $contentWidth = [Math]::Max($minContentWidth, $widestText + 45)
    $contentWidth = [Math]::Min($contentWidth, $maxContentWidth)
    $Form.ClientSize = New-Object System.Drawing.Size($contentWidth, 500)

    # Capture params into locals for safe closure inside scriptblocks
    $localForm        = $Form
    $localWorkingDir  = $WorkingDir
    $localShortcutName = $ShortcutName
    $localProjectFolder = $ProjectFolder
    $localLogFile     = $LogFile

    $yPos = 15

    # ── Title ─────────────────────────────────────────────────────────────────
    $lblTitle = New-Object System.Windows.Forms.Label
    $lblTitle.Text = "✔  Package created successfully"
    $lblTitle.Left = 20
    $lblTitle.Top  = $yPos
    $lblTitle.AutoSize = $true
    $lblTitle.Font = $FontHeader
    $lblTitle.ForeColor = [System.Drawing.Color]::DarkGreen
    $Form.Controls.Add($lblTitle)
    $yPos += 30

    # These two are the widest content on the form. They stretch with the window,
    # and ellipsize rather than clip if it is dragged narrower than the path.
    $lblProject = New-Object System.Windows.Forms.Label
    $lblProject.Text = $lblProjectText
    $lblProject.Left = 20
    $lblProject.Top  = $yPos
    $lblProject.AutoSize = $false
    $lblProject.AutoEllipsis = $true
    $lblProject.Width = $Form.ClientSize.Width - 40
    $lblProject.Height = 18
    $lblProject.Font = $FontSmall
    $Form.Controls.Add($lblProject)
    $yPos += 20

    $lblWorking = New-Object System.Windows.Forms.Label
    $lblWorking.Text = $lblWorkingText
    $lblWorking.Left = 20
    $lblWorking.Top  = $yPos
    $lblWorking.AutoSize = $false
    $lblWorking.AutoEllipsis = $true
    $lblWorking.Width = $Form.ClientSize.Width - 40
    $lblWorking.Height = 18
    $lblWorking.Font = $FontSmall
    $Form.Controls.Add($lblWorking)
    $yPos += 26

    $sep1 = New-Object System.Windows.Forms.Label
    $sep1.Text = ""; $sep1.Left = 20; $sep1.Top = $yPos
    $sep1.Width = $Form.ClientSize.Width - 40; $sep1.Height = 2
    $sep1.BorderStyle = [System.Windows.Forms.BorderStyle]::Fixed3D
    $Form.Controls.Add($sep1)
    $yPos += 12

    # ── Local Test Deployment ─────────────────────────────────────────────────
    $lblTestHeader = New-Object System.Windows.Forms.Label
    $lblTestHeader.Text = "Local Test Deployment"
    $lblTestHeader.Left = 20; $lblTestHeader.Top = $yPos
    $lblTestHeader.AutoSize = $true; $lblTestHeader.Font = $FontHeader
    $Form.Controls.Add($lblTestHeader)
    $yPos += 28

    $lblTestInfo = New-Object System.Windows.Forms.Label
    $lblTestInfo.Text = "Run the Install, Detection, or Uninstall scripts directly on this machine to test before uploading to Intune."
    $lblTestInfo.Left = 20; $lblTestInfo.Top = $yPos
    $lblTestInfo.Width = $Form.ClientSize.Width - 40; $lblTestInfo.Height = 30
    $lblTestInfo.AutoSize = $false; $lblTestInfo.Font = $FontSmall
    $Form.Controls.Add($lblTestInfo)
    $yPos += 34

    # Console output box
    $txtStatus = New-Object System.Windows.Forms.RichTextBox
    $txtStatus.Left = 20; $txtStatus.Top = $yPos
    $txtStatus.Width = $Form.ClientSize.Width - 40; $txtStatus.Height = 80
    $txtStatus.ReadOnly = $true
    $txtStatus.Font = [System.Drawing.Font]::new("Consolas", 9)
    $txtStatus.BackColor = [System.Drawing.Color]::FromArgb(30,30,30)
    $txtStatus.ForeColor = [System.Drawing.Color]::LightGreen
    $txtStatus.Text = "Ready. Choose an action above to test locally."
    $Form.Controls.Add($txtStatus)
    $yPos += 88

    $RunScript = {
        param([string]$ScriptPath, [string]$Label)

        $runDir     = $localWorkingDir
        $stagingDir = $null

        # ── User-profile path detection ────────────────────────────────────────
        # If the working dir is inside a user profile (C:\Users\<anyone>\...), an
        # elevated admin account may not be able to reach it. Offer to stage a copy
        # under C:\Temp and run the test from there instead.
        $profilesRoot = [System.IO.Path]::GetFullPath("$env:SystemDrive\Users")
        if ($localWorkingDir.StartsWith($profilesRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
            $choice = Show-ChoicePrompt `
                -Owner $localForm `
                -Options @("Copy to C:\Temp and test") `
                -Title "Project Folder Not Accessible to Admin Account" `
                -IconType "Warning" `
                -MessageHeight 120 `
                -Message ("Your project folder is inside a user profile:`n`n" +
                          "   $localWorkingDir`n`n" +
                          "When the test runs elevated, the admin account may not have access to it. " +
                          "The working files can be copied to C:\Temp and the test run from there. " +
                          "The copy is deleted automatically when the test finishes.")

            if ($choice -ne "Copy to C:\Temp and test") {
                Write-Log -Message "Local test [$Label] cancelled at the C:\Temp staging prompt." -LogFile $localLogFile
                return
            }

            $tempRoot   = Join-Path -Path $env:SystemDrive -ChildPath "Temp"
            $stagingDir = Join-Path -Path $tempRoot -ChildPath ("ShortcutCreatorTest_" + $localShortcutName + "_" + (Get-Date).ToString("yyyyMMdd_HHmmss"))

            try {
                if (-not (Test-Path -LiteralPath $tempRoot -PathType Container)) {
                    New-Item -ItemType Directory -Path $tempRoot -Force -ErrorAction Stop | Out-Null
                }
                New-Item -ItemType Directory -Path $stagingDir -Force -ErrorAction Stop | Out-Null
                Copy-Item -Path (Join-Path -Path $localWorkingDir -ChildPath '*') -Destination $stagingDir -Recurse -Force -ErrorAction Stop
                Write-Log -Message "Staged working files for [$Label] to: $stagingDir" -LogFile $localLogFile
            }
            catch {
                [System.Windows.Forms.MessageBox]::Show(
                    $localForm,
                    "Could not stage the working files to C:\Temp.`n`n$($_.Exception.Message)",
                    "Staging Failed",
                    [System.Windows.Forms.MessageBoxButtons]::OK,
                    [System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null
                Write-Log -Message "Local test [$Label] staging failed: $($_.Exception.Message)" -LogFile $localLogFile
                return
            }

            # Run the staged copy, not the original.
            $runDir     = $stagingDir
            $ScriptPath = Join-Path -Path $stagingDir -ChildPath (Split-Path -Path $ScriptPath -Leaf)
        }
        # ──────────────────────────────────────────────────────────────────────

        $txtStatus.Clear()
        if ($stagingDir) { $txtStatus.AppendText("Staged working files to $stagingDir`n") }
        $txtStatus.AppendText("Running $Label as Administrator ...`n")
        [System.Windows.Forms.Application]::DoEvents()
        try {
            # Elevated processes can't redirect stdout/stderr directly, so we capture
            # output to a file and read it back after the process exits. It lives beside
            # the scripts being run, so an admin on another account can still write it.
            #
            # '*>&1' merges every stream into the pipeline, not just errors. The
            # generated scripts report through Write-Host, which goes to the
            # information stream - with '2>&1' none of it reached Tee-Object and the
            # box showed an exit code with no explanation above it.
            $tempOut = Join-Path -Path $runDir -ChildPath "_TestOutput_$Label.txt"

            # The trailing 'exit $LASTEXITCODE' is what makes the exit code mean
            # anything. Without it powershell.exe reports its own success at running
            # the pipeline - always 0 - and swallows the script's own exit code, so a
            # detection script correctly reporting "not installed" with exit 1 came
            # back as 0. A script that throws still aborts the block before the exit
            # runs, which leaves powershell.exe returning its own failure code.
            $psi = New-Object System.Diagnostics.ProcessStartInfo
            $psi.FileName       = "powershell.exe"
            $psi.Arguments      = "-ExecutionPolicy Bypass -Command `"& { `$ErrorActionPreference='Continue'; & '$ScriptPath' *>&1 | Tee-Object -FilePath '$tempOut'; exit `$LASTEXITCODE }`""
            $psi.WorkingDirectory = $runDir
            $psi.Verb           = "runas"          # triggers UAC elevation
            $psi.UseShellExecute = $true           # required for runas verb
            $psi.WindowStyle    = [System.Diagnostics.ProcessWindowStyle]::Hidden

            $proc = [System.Diagnostics.Process]::Start($psi)
            $proc.WaitForExit()

            # Read captured output
            if (Test-Path $tempOut) {
                $output = Get-Content -Path $tempOut -Raw
                Remove-Item $tempOut -Force -ErrorAction SilentlyContinue
                if ($output) { $txtStatus.AppendText($output.TrimEnd() + "`n") }
            }

            # Spell out what the code means. Detection inverts the usual reading:
            # Intune treats 0 as "already installed, do nothing" and non-zero as
            # "not installed, go ahead" - so for Detection a 1 is an ordinary
            # answer, not a failure, and is not coloured like one.
            if ($Label -eq "Detection") {
                if ($proc.ExitCode -eq 0) {
                    $txtStatus.SelectionColor = [System.Drawing.Color]::LightGreen
                    $verdict = "DETECTED - Intune would treat this machine as already installed"
                } else {
                    $txtStatus.SelectionColor = [System.Drawing.Color]::Gold
                    $verdict = "NOT DETECTED - Intune would install onto this machine"
                }
            } elseif ($proc.ExitCode -eq 0) {
                $txtStatus.SelectionColor = [System.Drawing.Color]::LightGreen
                $verdict = "$Label succeeded"
            } else {
                $txtStatus.SelectionColor = [System.Drawing.Color]::OrangeRed
                $verdict = "$Label FAILED"
            }
            $txtStatus.AppendText("$verdict  (exit code $($proc.ExitCode))`n")
            $txtStatus.SelectionColor = [System.Drawing.Color]::LightGreen
            Write-Log -Message "Local test [$Label] completed. Exit code: $($proc.ExitCode) - $verdict" -LogFile $localLogFile
        } catch {
            # User cancelled UAC prompt or other launch error
            $txtStatus.SelectionColor = [System.Drawing.Color]::OrangeRed
            $txtStatus.AppendText("ERROR: $($_.Exception.Message)`n")
            $txtStatus.AppendText("(Did you cancel the UAC prompt?)`n")
            $txtStatus.SelectionColor = [System.Drawing.Color]::LightGreen
            Write-Log -Message "Local test [$Label] error: $($_.Exception.Message)" -LogFile $localLogFile
        }
        finally {
            # Always remove the staged copy, whether the test passed, failed or threw.
            if ($stagingDir -and (Test-Path -LiteralPath $stagingDir -PathType Container)) {
                try {
                    Remove-Item -LiteralPath $stagingDir -Recurse -Force -ErrorAction Stop
                    $txtStatus.AppendText("Cleaned up staged copy.`n")
                    Write-Log -Message "Removed staged test folder: $stagingDir" -LogFile $localLogFile
                }
                catch {
                    $txtStatus.SelectionColor = [System.Drawing.Color]::OrangeRed
                    $txtStatus.AppendText("Could not remove staged copy: $stagingDir`n")
                    $txtStatus.SelectionColor = [System.Drawing.Color]::LightGreen
                    Write-Log -Message "Failed to remove staged test folder '$stagingDir': $($_.Exception.Message)" -LogFile $localLogFile
                }
            }
        }
    }

    $btnInstall = New-Object System.Windows.Forms.Button
    $btnInstall.Text = "▶  Run Install"; $btnInstall.Left = 20; $btnInstall.Top = $yPos
    $btnInstall.Width = 170; $btnInstall.Height = 35; $btnInstall.Font = $FontNormal
    $btnInstall.BackColor = [System.Drawing.Color]::FromArgb(0,120,215)
    $btnInstall.ForeColor = [System.Drawing.Color]::White
    $btnInstall.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $btnInstall.Add_Click({ & $RunScript -ScriptPath $InstallScriptPath -Label "Install" })
    $Form.Controls.Add($btnInstall)

    $btnDetect = New-Object System.Windows.Forms.Button
    $btnDetect.Text = "🔍  Run Detection"
    $btnDetect.Left = $btnInstall.Right + 15; $btnDetect.Top = $yPos
    $btnDetect.Width = 170; $btnDetect.Height = 35; $btnDetect.Font = $FontNormal
    $btnDetect.BackColor = [System.Drawing.Color]::FromArgb(80,80,80)
    $btnDetect.ForeColor = [System.Drawing.Color]::White
    $btnDetect.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $btnDetect.Add_Click({ & $RunScript -ScriptPath $DetectionScriptPath -Label "Detection" })
    $Form.Controls.Add($btnDetect)

    $btnUninstall = New-Object System.Windows.Forms.Button
    $btnUninstall.Text = "✖  Run Uninstall"
    $btnUninstall.Left = $btnDetect.Right + 15; $btnUninstall.Top = $yPos
    $btnUninstall.Width = 170; $btnUninstall.Height = 35; $btnUninstall.Font = $FontNormal
    $btnUninstall.BackColor = [System.Drawing.Color]::FromArgb(196,43,28)
    $btnUninstall.ForeColor = [System.Drawing.Color]::White
    $btnUninstall.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $btnUninstall.Add_Click({ & $RunScript -ScriptPath $UninstallScriptPath -Label "Uninstall" })
    $Form.Controls.Add($btnUninstall)
    $yPos += 48

    $sep2 = New-Object System.Windows.Forms.Label
    $sep2.Text = ""; $sep2.Left = 20; $sep2.Top = $yPos
    $sep2.Width = $Form.ClientSize.Width - 40; $sep2.Height = 2
    $sep2.BorderStyle = [System.Windows.Forms.BorderStyle]::Fixed3D
    $Form.Controls.Add($sep2)
    $yPos += 12

    # ── Cleanup ───────────────────────────────────────────────────────────────
    $lblCleanup = New-Object System.Windows.Forms.Label
    $lblCleanup.Text = "Working File Cleanup"
    $lblCleanup.Left = 20; $lblCleanup.Top = $yPos
    $lblCleanup.AutoSize = $true; $lblCleanup.Font = $FontHeader
    $Form.Controls.Add($lblCleanup)
    $yPos += 26

    $lblCleanupInfo = New-Object System.Windows.Forms.Label
    $lblCleanupInfo.Text = "Only the TempWorkingDir folder will be deleted. Your project folder and .intunewin file are untouched."
    $lblCleanupInfo.Left = 20; $lblCleanupInfo.Top = $yPos
    $lblCleanupInfo.Width = $Form.ClientSize.Width - 40; $lblCleanupInfo.Height = 28
    $lblCleanupInfo.AutoSize = $false; $lblCleanupInfo.Font = $FontSmall
    $lblCleanupInfo.ForeColor = [System.Drawing.Color]::DimGray
    $Form.Controls.Add($lblCleanupInfo)
    $yPos += 30

    # File list showing contents of TempWorkingDir
    $lstFiles = New-Object System.Windows.Forms.ListBox
    $lstFiles.Left = 20; $lstFiles.Top = $yPos
    $lstFiles.Width = $Form.ClientSize.Width - 40; $lstFiles.Height = 110
    $lstFiles.Font = [System.Drawing.Font]::new("Consolas", 9)
    $lstFiles.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
    $lstFiles.SelectionMode = [System.Windows.Forms.SelectionMode]::None

    $PopulateFileList = {
        $lstFiles.Items.Clear()
        if (Test-Path $localWorkingDir) {
            $items = Get-ChildItem -Path $localWorkingDir -Recurse -Force
            if ($items.Count -eq 0) {
                $lstFiles.Items.Add("  (folder is empty)")
            } else {
                foreach ($item in $items) {
                    $rel  = $item.FullName.Substring($localWorkingDir.Length).TrimStart('\')
                    $size = if ($item.PSIsContainer) { "[folder]" } else { "{0:N0} KB" -f [math]::Max(1, [math]::Ceiling($item.Length / 1KB)) }
                    $lstFiles.Items.Add("  $rel`t$size")
                }
            }
        } else {
            $lstFiles.Items.Add("  (TempWorkingDir has already been deleted)")
        }
    }
    & $PopulateFileList
    $Form.Controls.Add($lstFiles)
    $yPos += 116

    # Refresh / Open / Delete buttons
    $btnRefresh = New-Object System.Windows.Forms.Button
    $btnRefresh.Text = "↻  Refresh"
    $btnRefresh.Left = 20; $btnRefresh.Top = $yPos
    $btnRefresh.Width = 110; $btnRefresh.Height = 32; $btnRefresh.Font = $FontNormal
    $btnRefresh.Add_Click({ & $PopulateFileList })
    $Form.Controls.Add($btnRefresh)

    $btnOpenFolder = New-Object System.Windows.Forms.Button
    $btnOpenFolder.Text = "📂  Open Temp Folder"
    $btnOpenFolder.Left = $btnRefresh.Right + 10; $btnOpenFolder.Top = $yPos
    $btnOpenFolder.Width = 180; $btnOpenFolder.Height = 32; $btnOpenFolder.Font = $FontNormal
    $btnOpenFolder.Add_Click({ Start-Process explorer.exe -ArgumentList $localWorkingDir })
    $Form.Controls.Add($btnOpenFolder)

    $btnDelete = New-Object System.Windows.Forms.Button
    $btnDelete.Text = "🗑  Delete TempWorkingDir"
    $btnDelete.Left = $btnOpenFolder.Right + 10; $btnDelete.Top = $yPos
    $btnDelete.Width = 210; $btnDelete.Height = 32; $btnDelete.Font = $FontNormal
    $btnDelete.BackColor = [System.Drawing.Color]::FromArgb(196,43,28)
    $btnDelete.ForeColor = [System.Drawing.Color]::White
    $btnDelete.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $btnDelete.Add_Click({
        if (-not (Test-Path $localWorkingDir)) {
            [System.Windows.Forms.MessageBox]::Show(
                $localForm,
                "TempWorkingDir no longer exists — nothing to delete.",
                "Already Deleted",
                [System.Windows.Forms.MessageBoxButtons]::OK,
                [System.Windows.Forms.MessageBoxIcon]::Information)
            return
        }

        # Build file list for the confirm dialog
        $fileLines = Get-ChildItem -Path $localWorkingDir -Recurse -Force |
            Where-Object { -not $_.PSIsContainer } |
            ForEach-Object { "  " + $_.FullName.Substring($localWorkingDir.Length).TrimStart('\') }
        $fileList = $fileLines -join "`n"

        $confirm = [System.Windows.Forms.MessageBox]::Show(
            $localForm,
            "The following files inside TempWorkingDir will be permanently deleted:`n`n$fileList`n`nYour project folder and .intunewin file are NOT affected.`n`nProceed?",
            "Confirm — Delete TempWorkingDir only",
            [System.Windows.Forms.MessageBoxButtons]::YesNo,
            [System.Windows.Forms.MessageBoxIcon]::Warning)

        if ($confirm -eq [System.Windows.Forms.DialogResult]::Yes) {
            try {
                Remove-Item -Path $localWorkingDir -Recurse -Force -ErrorAction Stop
                Write-Log -Message "TempWorkingDir deleted by user: $localWorkingDir" -LogFile $localLogFile
                $txtStatus.Clear()
                $txtStatus.AppendText("TempWorkingDir deleted successfully.`nProject folder intact: $localProjectFolder")
                $btnDelete.Enabled    = $false
                $btnOpenFolder.Enabled = $false
                $btnRefresh.Enabled   = $false
                & $PopulateFileList
            } catch {
                [System.Windows.Forms.MessageBox]::Show(
                    $localForm,
                    "Failed to delete: $($_.Exception.Message)", "Error",
                    [System.Windows.Forms.MessageBoxButtons]::OK,
                    [System.Windows.Forms.MessageBoxIcon]::Error)
            }
        }
    })
    $Form.Controls.Add($btnDelete)
    $yPos += 42

    # ── Close button ──────────────────────────────────────────────────────────
    $btnClose = New-Object System.Windows.Forms.Button
    $btnClose.Text = "Close"
    $btnClose.Width = 90; $btnClose.Height = 30
    $btnClose.Left = $Form.ClientSize.Width - 110; $btnClose.Top = $yPos
    $btnClose.Font = $FontNormal
    $btnClose.Add_Click({ $Form.Close() })
    $Form.Controls.Add($btnClose)

    $yPos += $btnClose.Height + 20
    $Form.ClientSize = New-Object System.Drawing.Size($Form.ClientSize.Width, $yPos)

    # Anchors are applied only now, once the form is its final size. Setting them
    # during layout would make every Bottom-anchored control shift by the
    # difference between the placeholder height and this one, pushing the button
    # rows off the bottom of the window.
    $anchorTLR = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
    $anchorBL  = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left
    foreach ($c in @($lblProject, $lblWorking, $sep1, $lblTestInfo, $txtStatus, $sep2, $lblCleanupInfo)) {
        $c.Anchor = $anchorTLR
    }
    # The file list soaks up any extra height.
    $lstFiles.Anchor = $anchorTLR -bor [System.Windows.Forms.AnchorStyles]::Bottom
    foreach ($c in @($btnRefresh, $btnOpenFolder, $btnDelete)) { $c.Anchor = $anchorBL }
    $btnClose.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Right

    # Everything above is laid out for this size, so treat it as the floor. The
    # window can be grown freely from here; the file list takes up the extra room.
    $chromeWidth  = $Form.Width - $Form.ClientSize.Width
    $chromeHeight = $Form.Height - $Form.ClientSize.Height
    $Form.MinimumSize = New-Object System.Drawing.Size(($minContentWidth + $chromeWidth), ($yPos + $chromeHeight))

    $Form.ShowDialog() | Out-Null
}

Show-PostPackageGUI `
    -ShortcutName        $ShortcutName `
    -WorkingDir          $WorkingDir `
    -ProjectFolder       $ProjectFolder `
    -InstallScriptPath   $InstallScriptPath `
    -UninstallScriptPath $UninstallScriptPath `
    -DetectionScriptPath $DetectionScriptPath `
    -LogFile             $Script:LogFile

#endregion
