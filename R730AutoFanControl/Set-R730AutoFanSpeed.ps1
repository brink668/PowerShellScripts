# Automatic Dell R730 Fan Speed Control Based on Temperature
# Monitors system temp and adjusts fan speed dynamically

param(
    [string]$IPMIHost = "192.168.88.231",
    [string]$Username = "root",
    [string]$Password = "calvin",
    [int]$CheckIntervalSeconds = 30,
    [int]$CoolTemp = 33,        # Cool: minimum fans
    [int]$CoolPlusTemp = 35,    # Just above cool
    [int]$MildTemp = 37,        # Mild
    [int]$MildPlusTemp = 39,    # Upper mild
    [int]$NormalTemp = 41,      # Normal idle
    [int]$WarmIdleTemp = 44,    # Warm idle
    [int]$ModerateTemp = 48,    # Moderate load
    [int]$ElevatedTemp = 52,    # Elevated
    [int]$WarmTemp = 56,        # Warm
    [int]$HighTemp = 60,        # High
    [int]$HotTemp = 65,         # Hot
    [int]$VeryHotTemp = 70,     # Very hot
    [int]$CriticalTemp = 75     # Critical: max fans
)

$IPMITool = "C:\Program Files (x86)\Dell\SysMgt\bmc\ipmitool.exe"

# Fan speed mapping (percentage)
$fanSpeeds = @{
    "Cool"     = 5
    "CoolPlus" = 6
    "Mild"     = 7
    "MildPlus" = 8
    "Normal"   = 10
    "WarmIdle" = 25
    "Moderate" = 30
    "Elevated" = 40
    "Warm"     = 50
    "High"     = 60
    "Hot"      = 75
    "VeryHot"  = 90
    "Critical" = 100
}

function Get-SystemTemperature {
    <#
    .SYNOPSIS
    Retrieves the highest temperature from all sensors via IPMI
    #>
    try {
        # Get all temperature sensors via IPMI
        $sensorOutput = & $IPMITool -I lanplus -H $IPMIHost -U $Username -P $Password sdr type Temperature
        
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
        & $IPMITool -I lanplus -H $IPMIHost -U $Username -P $Password raw 0x30 0x30 0x01 0x00 | Out-Null

        # Set fan speed (0xff = all fans)
        & $IPMITool -I lanplus -H $IPMIHost -U $Username -P $Password raw 0x30 0x30 0x02 0xff 0x$hexString | Out-Null
        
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
    elseif ($Temperature -le $CoolPlusTemp) {
        return "CoolPlus"
    }
    elseif ($Temperature -le $MildTemp) {
        return "Mild"
    }
    elseif ($Temperature -le $MildPlusTemp) {
        return "MildPlus"
    }
    elseif ($Temperature -le $NormalTemp) {
        return "Normal"
    }
    elseif ($Temperature -le $WarmIdleTemp) {
        return "WarmIdle"
    }
    elseif ($Temperature -le $ModerateTemp) {
        return "Moderate"
    }
    elseif ($Temperature -le $ElevatedTemp) {
        return "Elevated"
    }
    elseif ($Temperature -le $WarmTemp) {
        return "Warm"
    }
    elseif ($Temperature -le $HighTemp) {
        return "High"
    }
    elseif ($Temperature -le $HotTemp) {
        return "Hot"
    }
    elseif ($Temperature -le $VeryHotTemp) {
        return "VeryHot"
    }
    else {
        return "Critical"
    }
}

# Main monitoring loop
Write-Host "====================================================" -ForegroundColor Cyan
Write-Host "  Dell R730 Automatic Fan Speed Control (Starting)   " -ForegroundColor Cyan
Write-Host "====================================================" -ForegroundColor Cyan
Write-Host "  Temperature Thresholds:                            " -ForegroundColor Cyan
Write-Host "  - Cool:     <= ${CoolTemp}C    -> $($fanSpeeds['Cool'])% fans" -ForegroundColor Cyan
Write-Host "  - CoolPlus: ${CoolTemp}-${CoolPlusTemp}C  -> $($fanSpeeds['CoolPlus'])% fans" -ForegroundColor Cyan
Write-Host "  - Mild:     ${CoolPlusTemp}-${MildTemp}C  -> $($fanSpeeds['Mild'])% fans" -ForegroundColor Cyan
Write-Host "  - MildPlus: ${MildTemp}-${MildPlusTemp}C  -> $($fanSpeeds['MildPlus'])% fans" -ForegroundColor Cyan
Write-Host "  - Normal:   ${MildPlusTemp}-${NormalTemp}C  -> $($fanSpeeds['Normal'])% fans" -ForegroundColor Cyan
Write-Host "  - WarmIdle: ${NormalTemp}-${WarmIdleTemp}C  -> $($fanSpeeds['WarmIdle'])% fans" -ForegroundColor Cyan
Write-Host "  - Moderate: ${WarmIdleTemp}-${ModerateTemp}C  -> $($fanSpeeds['Moderate'])% fans" -ForegroundColor Cyan
Write-Host "  - Elevated: ${ModerateTemp}-${ElevatedTemp}C  -> $($fanSpeeds['Elevated'])% fans" -ForegroundColor Cyan
Write-Host "  - Warm:     ${ElevatedTemp}-${WarmTemp}C  -> $($fanSpeeds['Warm'])% fans" -ForegroundColor Cyan
Write-Host "  - High:     ${WarmTemp}-${HighTemp}C  -> $($fanSpeeds['High'])% fans" -ForegroundColor Cyan
Write-Host "  - Hot:      ${HighTemp}-${HotTemp}C  -> $($fanSpeeds['Hot'])% fans" -ForegroundColor Cyan
Write-Host "  - VeryHot:  ${HotTemp}-${VeryHotTemp}C  -> $($fanSpeeds['VeryHot'])% fans" -ForegroundColor Cyan
Write-Host "  - Critical: > ${CriticalTemp}C   -> $($fanSpeeds['Critical'])% fans" -ForegroundColor Cyan
Write-Host "  Check Interval: $CheckIntervalSeconds seconds" -ForegroundColor Cyan
Write-Host "====================================================" -ForegroundColor Cyan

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
            "CoolPlus" { "Green" }
            "Mild"     { "DarkGreen" }
            "MildPlus" { "DarkGreen" }
            "Normal"   { "White" }
            "WarmIdle" { "White" }
            "Moderate" { "Yellow" }
            "Elevated" { "Yellow" }
            "Warm"     { "Yellow" }
            "High"     { "DarkYellow" }
            "Hot"      { "DarkRed" }
            "VeryHot"  { "Red" }
            "Critical" { "Red" }
        }
        
        Write-Host "[$timestamp] Temp: ${currentTemp}C | State: $thermalState -> Setting fans to $targetFanSpeed%" -ForegroundColor $statusColor
        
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
        Write-Host "[$timestamp] Temp: ${currentTemp}C | State: $thermalState (fans at $targetFanSpeed%) - No change" -ForegroundColor Gray
    }
    
    Start-Sleep -Seconds $CheckIntervalSeconds
}
