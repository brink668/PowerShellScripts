# Delete Files and Folders Older Than 30 Days from C:\temp\data\

param(
    [int]$DaysOld = 30,
    [switch]$DeleteEmptyFolders,
    [switch]$WhatIf
)

$Path = "C:\temp\data\"

# Validate path exists
if (-not (Test-Path -Path $Path)) {
    Write-Error "Path does not exist: $Path"
    exit 1
}

$cutoffDate = (Get-Date).AddDays(-$DaysOld)
$itemsDeleted = 0
$itemsFailed = 0
$foldersDeleted = 0
$totalSizeDeleted = 0

Write-Host "╔════════════════════════════════════════════════════╗" -ForegroundColor Cyan
Write-Host "║  Delete Files and Folders Older Than $DaysOld Days" -ForegroundColor Cyan
Write-Host "╠════════════════════════════════════════════════════╣" -ForegroundColor Cyan
Write-Host "  Path:        $Path" -ForegroundColor White
Write-Host "  Cutoff Date: $($cutoffDate.ToString('yyyy-MM-dd HH:mm:ss'))" -ForegroundColor White
Write-Host "  Delete Folders: $DeleteEmptyFolders" -ForegroundColor White
if ($WhatIf) {
    Write-Host "  Mode:        SIMULATION (WhatIf)" -ForegroundColor Yellow
}
Write-Host "╚════════════════════════════════════════════════════╝" -ForegroundColor Cyan
Write-Host ""

# Get all files older than cutoff date
Write-Host "Scanning for files older than $DaysOld days..." -ForegroundColor Yellow
$oldFiles = @(Get-ChildItem -Path $Path -File -Recurse | Where-Object { $_.LastWriteTime -lt $cutoffDate })

if ($oldFiles.Count -eq 0) {
    Write-Host "✓ No files found older than $DaysOld days" -ForegroundColor Green
}
else {
    Write-Host "Found $($oldFiles.Count) file(s) to delete" -ForegroundColor Yellow
    Write-Host ""
    
    foreach ($file in $oldFiles) {
        $age = ((Get-Date) - $file.LastWriteTime).Days
        $size = $file.Length
        $totalSizeDeleted += $size
        
        try {
            if ($WhatIf) {
                Write-Host "[SIMULATION] Deleting: $($file.FullName) (Age: $age days, Size: $([math]::Round($size/1MB, 2))MB)" -ForegroundColor Cyan
            }
            else {
                Remove-Item -Path $file.FullName -Force -ErrorAction Stop
                Write-Host "✓ Deleted: $($file.FullName) (Age: $age days, Size: $([math]::Round($size/1MB, 2))MB)" -ForegroundColor Green
                $itemsDeleted++
            }
        }
        catch {
            Write-Host "✗ Failed to delete: $($file.FullName) - $_" -ForegroundColor Red
            $itemsFailed++
        }
    }
}

# Delete empty folders if requested
if ($DeleteEmptyFolders) {
    Write-Host ""
    Write-Host "Scanning for empty folders..." -ForegroundColor Yellow
    
    # Get all folders and sort by depth (deepest first) to delete child folders before parents
    $allFolders = @(Get-ChildItem -Path $Path -Directory -Recurse | Sort-Object { $_.FullName.Split([IO.Path]::DirectorySeparatorChar).Count } -Descending)
    
    foreach ($folder in $allFolders) {
        # Check if folder is empty
        $itemCount = @(Get-ChildItem -Path $folder.FullName -Force).Count
        
        if ($itemCount -eq 0) {
            try {
                if ($WhatIf) {
                    Write-Host "[SIMULATION] Deleting empty folder: $($folder.FullName)" -ForegroundColor Cyan
                }
                else {
                    Remove-Item -Path $folder.FullName -Force -ErrorAction Stop
                    Write-Host "✓ Deleted empty folder: $($folder.FullName)" -ForegroundColor Green
                    $foldersDeleted++
                }
            }
            catch {
                Write-Host "✗ Failed to delete folder: $($folder.FullName) - $_" -ForegroundColor Red
            }
        }
    }
}

# Summary
Write-Host ""
Write-Host "╔════════════════════════════════════════════════════╗" -ForegroundColor Cyan
Write-Host "║  Deletion Summary" -ForegroundColor Cyan
Write-Host "╠════════════════════════════════════════════════════╣" -ForegroundColor Cyan

if ($WhatIf) {
    $totalSizeGB = [math]::Round($totalSizeDeleted/1GB, 2)
    Write-Host "  Files to delete:     $($oldFiles.Count)" -ForegroundColor Yellow
    Write-Host "  Space to free:       $totalSizeGB GB" -ForegroundColor Yellow
    Write-Host "  (Mode: SIMULATION - No files were actually deleted)" -ForegroundColor Yellow
}
else {
    $totalSizeGB = [math]::Round($totalSizeDeleted/1GB, 2)
    Write-Host "  Files deleted:       $itemsDeleted" -ForegroundColor Green
    Write-Host "  Space freed:         $totalSizeGB GB" -ForegroundColor Green
    Write-Host "  Deletion failures:   $itemsFailed" -ForegroundColor $(if ($itemsFailed -gt 0) { "Red" } else { "Green" })
    if ($DeleteEmptyFolders) {
        Write-Host "  Empty folders deleted: $foldersDeleted" -ForegroundColor Green
    }
}

Write-Host "╚════════════════════════════════════════════════════╝" -ForegroundColor Cyan
