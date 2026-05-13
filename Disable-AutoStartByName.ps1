# Disables autostart entries whose name or command contains a given pattern,
# across ALL user profiles on the machine (requires admin).
#
# Searches:
#   - HKLM Run/RunOnce (32 + 64-bit)
#   - Each user's HKCU Run/RunOnce (live via HKU for logged-on users,
#     offline via `reg load` of NTUSER.DAT for others)
#   - Common Startup + each user's Startup folder
#   - Enabled scheduled tasks (machine-wide)
#
# Usage:
#   .\Disable-AutoStartByName.ps1 -Name discord
#   .\Disable-AutoStartByName.ps1 -Name discord -WhatIf
#   .\Disable-AutoStartByName.ps1 -Name 'discord','spotify'
#   .\Disable-AutoStartByName.ps1 -Name discord -CurrentUserOnly

[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
param(
    [Parameter(Mandatory = $true)]
    [string[]]$Name,

    [switch]$CurrentUserOnly
)

function Test-Match {
    param([string]$Text)
    if ([string]::IsNullOrEmpty($Text)) { return $false }
    foreach ($n in $Name) {
        if ($Text -like "*$n*") { return $true }
    }
    return $false
}

function Test-IsAdmin {
    $id = [System.Security.Principal.WindowsIdentity]::GetCurrent()
    (New-Object System.Security.Principal.WindowsPrincipal($id)).IsInRole(
        [System.Security.Principal.WindowsBuiltInRole]::Administrator)
}

$isAdmin = Test-IsAdmin
if (-not $CurrentUserOnly -and -not $isAdmin) {
    Write-Warning "Not elevated. HKLM, other user profiles, and common startup will be skipped. Re-run as admin for full coverage, or pass -CurrentUserOnly to silence this."
}

$disabled = @()

function Remove-FromRunKey {
    param([string]$Key, [string]$Scope)
    if (-not (Test-Path $Key)) { return }
    try { $props = Get-ItemProperty -Path $Key -ErrorAction Stop } catch { return }
    foreach ($prop in $props.PSObject.Properties) {
        if ($prop.Name -in 'PSPath','PSParentPath','PSChildName','PSDrive','PSProvider') { continue }
        if ((Test-Match $prop.Name) -or (Test-Match ([string]$prop.Value))) {
            if ($PSCmdlet.ShouldProcess("$Key\$($prop.Name)", "Remove registry autostart ($Scope)")) {
                try {
                    Remove-ItemProperty -Path $Key -Name $prop.Name -ErrorAction Stop
                    $script:disabled += [pscustomobject]@{
                        Source = 'Registry'; Scope = $Scope; Location = $Key
                        Name = $prop.Name; Value = $prop.Value
                    }
                } catch {
                    Write-Warning "Failed to remove $Key\$($prop.Name): $_"
                }
            }
        }
    }
}

# --- HKLM (machine-wide) ---
if (-not $CurrentUserOnly) {
    $hklmKeys = @(
        'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run'
        'HKLM:\Software\Microsoft\Windows\CurrentVersion\RunOnce'
        'HKLM:\Software\Wow6432Node\Microsoft\Windows\CurrentVersion\Run'
        'HKLM:\Software\Wow6432Node\Microsoft\Windows\CurrentVersion\RunOnce'
    )
    foreach ($k in $hklmKeys) { Remove-FromRunKey -Key $k -Scope 'Machine' }
}

# --- Current user's HKCU ---
Remove-FromRunKey -Key 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'     -Scope 'CurrentUser'
Remove-FromRunKey -Key 'HKCU:\Software\Microsoft\Windows\CurrentVersion\RunOnce' -Scope 'CurrentUser'

# --- Other user profiles ---
if (-not $CurrentUserOnly -and $isAdmin) {
    # Ensure HKU: drive is available
    if (-not (Get-PSDrive -Name HKU -ErrorAction SilentlyContinue)) {
        New-PSDrive -Name HKU -PSProvider Registry -Root HKEY_USERS -Scope Script | Out-Null
    }

    # Build list of profiles from ProfileList
    $profileListKey = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList'
    $profiles = Get-ChildItem $profileListKey -ErrorAction SilentlyContinue | ForEach-Object {
        $sid = $_.PSChildName
        # Skip well-known service SIDs (S-1-5-18/19/20)
        if ($sid -match '^S-1-5-(18|19|20)$') { return }
        $path = (Get-ItemProperty $_.PSPath -ErrorAction SilentlyContinue).ProfileImagePath
        if (-not $path -or -not (Test-Path $path)) { return }
        # Skip current user (already handled via HKCU above)
        $currentSid = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        if ($sid -eq $currentSid) { return }
        [pscustomobject]@{ Sid = $sid; ProfilePath = $path; UserName = Split-Path $path -Leaf }
    }

    foreach ($p in $profiles) {
        $loadedHere = $false
        $hiveRoot   = "HKU:\$($p.Sid)"

        if (-not (Test-Path $hiveRoot)) {
            # Not loaded — user not logged in. Load NTUSER.DAT manually.
            $ntuser = Join-Path $p.ProfilePath 'NTUSER.DAT'
            if (-not (Test-Path $ntuser)) {
                Write-Warning "No NTUSER.DAT for $($p.UserName), skipping"
                continue
            }
            $tempKey = "TempHive_$($p.Sid)"
            $hiveRoot = "HKU:\$tempKey"
            $regOut = & reg.exe load "HKU\$tempKey" "$ntuser" 2>&1
            if ($LASTEXITCODE -ne 0) {
                Write-Warning "Could not load hive for $($p.UserName) (likely in use): $regOut"
                continue
            }
            $loadedHere = $true
        }

        try {
            Remove-FromRunKey -Key "$hiveRoot\Software\Microsoft\Windows\CurrentVersion\Run"     -Scope "User:$($p.UserName)"
            Remove-FromRunKey -Key "$hiveRoot\Software\Microsoft\Windows\CurrentVersion\RunOnce" -Scope "User:$($p.UserName)"
        } finally {
            if ($loadedHere) {
                # Force GC so the hive file handle releases before unload
                [gc]::Collect(); [gc]::WaitForPendingFinalizers()
                $unloadKey = $hiveRoot -replace '^HKU:\\',''
                & reg.exe unload "HKU\$unloadKey" 2>&1 | Out-Null
                if ($LASTEXITCODE -ne 0) {
                    Write-Warning "Failed to unload hive HKU\$unloadKey (file may remain locked until reboot)"
                }
            }
        }
    }
}

# --- Startup folders ---
function Remove-FromStartupFolder {
    param([string]$Folder, [string]$Scope)
    if (-not (Test-Path $Folder)) { return }
    Get-ChildItem -Path $Folder -File -ErrorAction SilentlyContinue | ForEach-Object {
        $target = $_.FullName
        if ($_.Extension -eq '.lnk') {
            try {
                $shell = New-Object -ComObject WScript.Shell
                $target = $shell.CreateShortcut($_.FullName).TargetPath
            } catch {}
        }
        if ((Test-Match $_.Name) -or (Test-Match $target)) {
            if ($PSCmdlet.ShouldProcess($_.FullName, "Remove startup entry ($Scope)")) {
                try {
                    Remove-Item -Path $_.FullName -Force -ErrorAction Stop
                    $script:disabled += [pscustomobject]@{
                        Source = 'StartupFolder'; Scope = $Scope; Location = $Folder
                        Name = $_.Name; Value = $target
                    }
                } catch {
                    Write-Warning "Failed to remove $($_.FullName): $_"
                }
            }
        }
    }
}

# Common startup
if (-not $CurrentUserOnly) {
    Remove-FromStartupFolder -Folder ([Environment]::GetFolderPath('CommonStartup')) -Scope 'Machine'
}

# Per-user Startup folders
$startupRel = 'AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Startup'
if ($CurrentUserOnly) {
    Remove-FromStartupFolder -Folder ([Environment]::GetFolderPath('Startup')) -Scope 'CurrentUser'
} else {
    Get-ChildItem 'C:\Users' -Directory -ErrorAction SilentlyContinue | ForEach-Object {
        $folder = Join-Path $_.FullName $startupRel
        Remove-FromStartupFolder -Folder $folder -Scope "User:$($_.Name)"
    }
}

# --- Scheduled tasks ---
try {
    Get-ScheduledTask -ErrorAction Stop | Where-Object { $_.State -ne 'Disabled' } | ForEach-Object {
        $task = $_
        $actionText = ($task.Actions | ForEach-Object { "$($_.Execute) $($_.Arguments)" }) -join ' '
        if ((Test-Match $task.TaskName) -or (Test-Match $actionText)) {
            $full = "$($task.TaskPath)$($task.TaskName)"
            if ($PSCmdlet.ShouldProcess($full, 'Disable scheduled task')) {
                try {
                    Disable-ScheduledTask -TaskName $task.TaskName -TaskPath $task.TaskPath -ErrorAction Stop | Out-Null
                    $disabled += [pscustomobject]@{
                        Source = 'ScheduledTask'; Scope = 'Machine'; Location = $task.TaskPath
                        Name = $task.TaskName; Value = $actionText.Trim()
                    }
                } catch {
                    Write-Warning "Failed to disable task ${full}: $_"
                }
            }
        }
    }
} catch {
    Write-Warning "Could not enumerate scheduled tasks: $_"
}

if ($disabled.Count -eq 0) {
    Write-Host "No matching autostart entries found for: $($Name -join ', ')" -ForegroundColor Yellow
} else {
    Write-Host "`nDisabled $($disabled.Count) entr$(if($disabled.Count -eq 1){'y'}else{'ies'}):" -ForegroundColor Green
    $disabled | Format-Table -AutoSize
}
