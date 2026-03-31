#Requires -RunAsAdministrator

<#
.SYNOPSIS
    Logs off all user sessions on the local Windows machine.

.DESCRIPTION
    Queries all active user sessions using quser and logs each one off
    with logoff. The current session can optionally be excluded.

.PARAMETER ExcludeSelf
    If specified, skips the session of the user running the script.

.EXAMPLE
    .\LogOffAllUsers.ps1
    .\LogOffAllUsers.ps1 -ExcludeSelf
#>

[CmdletBinding()]
param(
    [switch]$ExcludeSelf
)

function Get-UserSessions {
    $quserOutput = quser 2>&1

    if ($LASTEXITCODE -ne 0) {
        if ($quserOutput -match 'No User exists') {
            return @()
        }
        throw "quser failed: $quserOutput"
    }

    $lines = $quserOutput | Select-Object -Skip 1

    foreach ($line in $lines) {
        # quser output is fixed-width; parse by position
        # Handle both console and RDP sessions (SESSIONNAME may be blank for disconnected)
        if ($line -match '^\s*(\S+)\s+(\S+)\s+(\d+)\s+(\S+)') {
            [PSCustomObject]@{
                Username    = $Matches[1]
                SessionName = $Matches[2]
                Id          = [int]$Matches[3]
                State       = $Matches[4]
            }
        }
        elseif ($line -match '^\s*(\S+)\s+(\d+)\s+(\S+)') {
            [PSCustomObject]@{
                Username    = $Matches[1]
                SessionName = ''
                Id          = [int]$Matches[2]
                State       = $Matches[3]
            }
        }
    }
}

$sessions = @(Get-UserSessions)

if ($sessions.Count -eq 0) {
    Write-Host 'No user sessions found.' -ForegroundColor Yellow
    exit 0
}

if ($ExcludeSelf) {
    $currentSessionId = [System.Diagnostics.Process]::GetCurrentProcess().SessionId
    $sessions = @($sessions | Where-Object { $_.Id -ne $currentSessionId })

    if ($sessions.Count -eq 0) {
        Write-Host 'No other user sessions found (only your own session is active).' -ForegroundColor Yellow
        exit 0
    }
}

Write-Host "Sessions to log off:" -ForegroundColor Cyan
$sessions | Format-Table Username, SessionName, Id, State -AutoSize

foreach ($session in $sessions) {
    try {
        Write-Host "Logging off $($session.Username) (Session $($session.Id))..." -NoNewline
        logoff $session.Id
        Write-Host ' Done' -ForegroundColor Green
    }
    catch {
        Write-Host " Failed: $_" -ForegroundColor Red
    }
}

Write-Host "`nComplete." -ForegroundColor Cyan
