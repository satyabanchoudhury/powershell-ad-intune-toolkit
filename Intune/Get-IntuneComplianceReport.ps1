<#
.SYNOPSIS
    Exports an Intune managed-device compliance report using Microsoft Graph.

.DESCRIPTION
    Connects to Microsoft Graph with read-only scopes, pulls every Intune managed device
    and produces:
      - a full CSV (device, user, OS, version, compliance state, encryption, last sync)
      - a console summary by compliance state and OS
      - a list of devices that have not synced for more than -StaleSyncDays days
    Useful for weekly endpoint compliance reviews and audit evidence.

.EXAMPLE
    .\Get-IntuneComplianceReport.ps1 -OutputFolder C:\Reports -StaleSyncDays 14

.NOTES
    Author : Satyaban Choudhury
    Requires: Microsoft.Graph.Authentication and Microsoft.Graph.DeviceManagement modules
              Install-Module Microsoft.Graph -Scope CurrentUser
    Scope    : DeviceManagementManagedDevices.Read.All (read-only)
#>
[CmdletBinding()]
param(
    [string]$OutputFolder = ".",
    [ValidateRange(1, 365)][int]$StaleSyncDays = 14,
    [string]$TenantId
)

$required = 'Microsoft.Graph.Authentication', 'Microsoft.Graph.DeviceManagement'
foreach ($m in $required) {
    if (-not (Get-Module -ListAvailable -Name $m)) { throw "Module $m is missing. Run: Install-Module Microsoft.Graph -Scope CurrentUser" }
}

$connect = @{ Scopes = 'DeviceManagementManagedDevices.Read.All'; NoWelcome = $true }
if ($TenantId) { $connect.TenantId = $TenantId }
Connect-MgGraph @connect

$properties = 'deviceName', 'userPrincipalName', 'operatingSystem', 'osVersion', 'complianceState', 'isEncrypted',
              'lastSyncDateTime', 'model', 'manufacturer', 'serialNumber', 'managedDeviceOwnerType', 'enrolledDateTime'
$devices = Get-MgDeviceManagementManagedDevice -All -Property $properties

$report = $devices | ForEach-Object {
    $daysSinceSync = if ($_.LastSyncDateTime) { [int]((Get-Date) - $_.LastSyncDateTime).TotalDays } else { $null }
    [pscustomobject]@{
        DeviceName      = $_.DeviceName
        User            = $_.UserPrincipalName
        OS              = $_.OperatingSystem
        OSVersion       = $_.OsVersion
        Compliance      = $_.ComplianceState
        Encrypted       = $_.IsEncrypted
        Ownership       = $_.ManagedDeviceOwnerType
        Model           = "$($_.Manufacturer) $($_.Model)".Trim()
        Serial          = $_.SerialNumber
        Enrolled        = $_.EnrolledDateTime
        LastSync        = $_.LastSyncDateTime
        DaysSinceSync   = $daysSinceSync
    }
}

$stamp = Get-Date -Format 'yyyyMMdd'
$file = Join-Path $OutputFolder "intune-compliance-$stamp.csv"
$report | Sort-Object Compliance, DeviceName | Export-Csv -Path $file -NoTypeInformation

Write-Host "`n=== Compliance summary ($($report.Count) devices) ==="
$report | Group-Object Compliance | Sort-Object Count -Descending | Format-Table Name, Count -AutoSize
Write-Host "=== By operating system ==="
$report | Group-Object OS | Sort-Object Count -Descending | Format-Table Name, Count -AutoSize

$notEncrypted = $report | Where-Object { $_.OS -eq 'Windows' -and -not $_.Encrypted }
$stale = $report | Where-Object { $_.DaysSinceSync -gt $StaleSyncDays }
Write-Host ("Windows devices without encryption : {0}" -f @($notEncrypted).Count)
Write-Host ("Devices not synced in {0}+ days    : {1}" -f $StaleSyncDays, @($stale).Count)
if ($stale) { $stale | Select-Object DeviceName, User, LastSync, DaysSinceSync | Format-Table -AutoSize }

Write-Host "Full report saved to $file"
Disconnect-MgGraph | Out-Null
