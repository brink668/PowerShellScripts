# Automatic Dell R730 Fan Speed Control Based on Temperature
# Monitors system temp and adjusts fan speed dynamically

param(
    [string]$IPMIHost = "localhost",
    [string]$Username = "root",
    [string]$Password = "calvin",
    [int]$CheckIntervalSeconds = 30,
    [int]$CoolTemp = 35,        # Target: ramp down fans
    [int]$NormalTemp = 45,      # Normal operating: moderate fans
    [int]$WarmTemp = 55,        # Getting warm: increase fans
    [int]$HotTemp = 65,         # Hot: aggressive cooling
    [int]$CriticalTemp = 75     # Critical: max fans
)

# Fan speed mapping (percentage)
$fanSpeeds = @{
    "Cool"     = 15
    "Normal"   = 30
    "Warm"     = 50
    "Hot"      = 75
    "Critical" = 100
}

function Get-SystemTemperature {
    <#
    .SYNOPSIS
    Retrieves the highest temperature from all sensors via IPMI
    #>
    try {
        # Get all temperature sensors via IPMI
        $sensorOutput = ipmitool -I lanplus -H $IPMIHost -U $Username -P $Password sdr type Temperature
        
        if (-not $sensorOutput) {
            Write-Warning "No temperature sensors found"
            return $null
        }
        
        # Parse temperature values (format varies, extract numeric values)
        $temps = @()
        foreach ($line in $sensorOutput) {
            if ($line -match '(\d+)\s+degrees') {
                $temps += [int]$matches[1]
            }
        }
        
        if ($temps.Count -gt 0) {
            # Return the highest temperature
            return ($temps | Measure-Object -Maximum).Maximum
        }
        
        return $null
    }
    catch {
        Write-Error "Failed to get temperature: $_"
        return $null
    }
}

function Set-FanSpeed {
    param(
        [int]$Percentage
    )
    
    # Convert percentage to hex value
    $hexValue = [int][math]::Round(($Percentage / 100) * 255)
    $hexString = "{0:X2}" -f $hexValue
    
    try {
        # Disable automatic fan control
        ipmitool -I lanplus -H $IPMIHost -U $Username -P $Password raw 0x2c 0x01 0x00 0x02 | Out-Null
        
        # Set fan speed
        ipmitool -I lanplus -H $IPMIHost -U $Username -P $Password raw 0x2c 0x01 0x00 0x01 0x$hexString | Out-Null
        
        return $true
    }
    catch {
        Write-Error "Failed to set fan speed: $_"
        return $false
    }
}

function Get-ThermalState {
    param(
        [int]$Temperature
    )
    
    if ($Temperature -le $CoolTemp) {
        return "Cool"
    }
    elseif ($Temperature -le $NormalTemp) {
        return "Normal"
    }
    elseif ($Temperature -le $WarmTemp) {
        return "Warm"
    }
    elseif ($Temperature -le $HotTemp) {
        return "Hot"
    }
    else {
        return "Critical"
    }
}

# Main monitoring loop
Write-Host "╔════════════════════════════════════════════════════╗" -ForegroundColor Cyan
Write-Host "║  Dell R730 Automatic Fan Speed Control (Starting)  ║" -ForegroundColor Cyan
Write-Host "╠════════════════════════════════════════════════════╣" -ForegroundColor Cyan
Write-Host "║  Temperature Thresholds:                           ║" -ForegroundColor Cyan
Write-Host "║  • Cool:     ≤ $CoolTemp°C    → $($fanSpeeds['Cool'])% fans" -ForegroundColor Cyan
Write-Host "║  • Normal:   $CoolTemp-$NormalTemp°C  → $($fanSpeeds['Normal'])% fans" -ForegroundColor Cyan
Write-Host "║  • Warm:     $NormalTemp-$WarmTemp°C  → $($fanSpeeds['Warm'])% fans" -ForegroundColor Cyan
Write-Host "║  • Hot:      $WarmTemp-$HotTemp°C  → $($fanSpeeds['Hot'])% fans" -ForegroundColor Cyan
Write-Host "║  • Critical: > $CriticalTemp°C   → $($fanSpeeds['Critical'])% fans" -ForegroundColor Cyan
Write-Host "║  Check Interval: $CheckIntervalSeconds seconds" -ForegroundColor Cyan
Write-Host "╚════════════════════════════════════════════════════╝" -ForegroundColor Cyan

$lastFanSpeed = $null
$lastThermalState = $null

while ($true) {
    $currentTemp = Get-SystemTemperature
    
    if ($null -eq $currentTemp) {
        Write-Warning "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') - Could not read temperature, retrying..."
        Start-Sleep -Seconds $CheckIntervalSeconds
        continue
    }
    
    $thermalState = Get-ThermalState -Temperature $currentTemp
    $targetFanSpeed = $fanSpeeds[$thermalState]
    
    # Only change fan speed if thermal state changed
    if ($thermalState -ne $lastThermalState -or $targetFanSpeed -ne $lastFanSpeed) {
        $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
        $statusColor = switch ($thermalState) {
            "Cool"     { "Green" }
            "Normal"   { "White" }
            "Warm"     { "Yellow" }
            "Hot"      { "DarkRed" }
            "Critical" { "Red" }
        }
        
        Write-Host "[$timestamp] Temp: $currentTemp°C | State: $thermalState → Setting fans to $targetFanSpeed%" -ForegroundColor $statusColor
        
        if (Set-FanSpeed -Percentage $targetFanSpeed) {
            $lastFanSpeed = $targetFanSpeed
            $lastThermalState = $thermalState
        }
        else {
            Write-Warning "Failed to update fan speed!"
        }
    }
    else {
        $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
        Write-Host "[$timestamp] Temp: $currentTemp°C | State: $thermalState (fans at $targetFanSpeed%) - No change" -ForegroundColor Gray
    }
    
    Start-Sleep -Seconds $CheckIntervalSeconds
}
