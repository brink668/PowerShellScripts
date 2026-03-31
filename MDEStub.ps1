<#
.SYNOPSIS
    MDE Live Response universal command stub.
.PARAMETER Argument
    One or more PowerShell commands, separated by semicolons.
.EXAMPLE
    run stub.ps1 -Argument "restart-service ccmexec"
    run stub.ps1 -Argument "restart-service ccmexec;whoami;get-service wuauserv"
#>

param(
    [Parameter(Mandatory = $true)]
    [string]$Argument
)

# Split on semicolons, trim whitespace, drop empty entries
$commands = $Argument -split ';' | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' }

foreach ($cmd in $commands) {
    Write-Output ""
    Write-Output "=== $cmd ==="
    try {
        $result = Invoke-Expression $cmd 2>&1
        if ($null -ne $result) {
            $result | Out-String | Write-Output
        } else {
            Write-Output "(no output)"
        }
    }
    catch {
        Write-Output "[ERROR] $_"
    }
}
