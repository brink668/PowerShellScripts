# Set Dell R730 Fan Speed to 15%
# Requires: ipmitool installed and IPMI access to the server

param(
    [string]$IPMIHost = "localhost",
    [string]$Username = "root",
    [string]$Password = "calvin",
    [int]$FanPercentage = 15
)

# Validate fan percentage (0-100)
if ($FanPercentage -lt 0 -or $FanPercentage -gt 100) {
    Write-Error "Fan percentage must be between 0 and 100"
    exit 1
}

# Convert percentage to hex value (0-FF)
# Dell R730 uses 0x00 (0%) to 0xFF (100%)
$hexValue = [int][math]::Round(($FanPercentage / 100) * 255)
$hexString = "{0:X2}" -f $hexValue

Write-Host "Setting Dell R730 fan speed to $FanPercentage% (0x$hexString)..." -ForegroundColor Cyan

try {
    # Disable automatic fan control first
    Write-Host "Disabling automatic fan control..." -ForegroundColor Yellow
    ipmitool -I lanplus -H $IPMIHost -U $Username -P $Password raw 0x2c 0x01 0x00 0x02
    
    # Set fan speed to desired percentage
    Write-Host "Setting fan speed to $FanPercentage%..." -ForegroundColor Yellow
    ipmitool -I lanplus -H $IPMIHost -U $Username -P $Password raw 0x2c 0x01 0x00 0x01 0x$hexString
    
    Write-Host "✓ Fan speed set to $FanPercentage%" -ForegroundColor Green
}
catch {
    Write-Error "Failed to set fan speed: $_"
    exit 1
}
