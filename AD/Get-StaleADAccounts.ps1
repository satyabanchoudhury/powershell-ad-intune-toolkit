<#
.SYNOPSIS
    Reports enabled user and computer accounts that have not logged on for N days.

.DESCRIPTION
    Uses lastLogonTimestamp (replicated, accurate to roughly 14 days) to find stale
    enabled accounts - a common SOC 2 / ISO 27001 access-review control.
    Read-only: the script never disables anything. Review the CSV, then act.

.EXAMPLE
    .\Get-StaleADAccounts.ps1 -Days 90 -OutputFolder C:\Reports

.NOTES
    Author : Satyaban Choudhury
    Requires: RSAT ActiveDirectory module (read access is enough).
#>
[CmdletBinding()]
param(
    [ValidateRange(30, 3650)][int]$Days = 90,
    [string]$SearchBase,
    [string]$OutputFolder = "."
)

Import-Module ActiveDirectory -ErrorAction Stop
$cutoff = (Get-Date).AddDays(-$Days)
$stamp = Get-Date -Format 'yyyyMMdd'
$common = @{ Filter = 'Enabled -eq $true' }
if ($SearchBase) { $common.SearchBase = $SearchBase }

function Convert-LastLogon($value) {
    if ($value) { [DateTime]::FromFileTime($value) } else { $null }
}

$users = Get-ADUser @common -Properties lastLogonTimestamp, whenCreated, Description, PasswordLastSet, Department |
    ForEach-Object {
        $last = Convert-LastLogon $_.lastLogonTimestamp
        [pscustomobject]@{
            Type            = 'User'
            Name            = $_.SamAccountName
            DisplayName     = $_.Name
            Department      = $_.Department
            LastLogon       = $last
            DaysInactive    = if ($last) { [int]((Get-Date) - $last).TotalDays } else { 'Never' }
            PasswordLastSet = $_.PasswordLastSet
            Created         = $_.whenCreated
            DistinguishedName = $_.DistinguishedName
        }
    } | Where-Object { (-not $_.LastLogon -and $_.Created -lt $cutoff) -or ($_.LastLogon -and $_.LastLogon -lt $cutoff) }

$computers = Get-ADComputer @common -Properties lastLogonTimestamp, whenCreated, Description, OperatingSystem |
    ForEach-Object {
        $last = Convert-LastLogon $_.lastLogonTimestamp
        [pscustomobject]@{
            Type            = 'Computer'
            Name            = $_.Name
            DisplayName     = $_.OperatingSystem
            Department      = ''
            LastLogon       = $last
            DaysInactive    = if ($last) { [int]((Get-Date) - $last).TotalDays } else { 'Never' }
            PasswordLastSet = $null
            Created         = $_.whenCreated
            DistinguishedName = $_.DistinguishedName
        }
    } | Where-Object { (-not $_.LastLogon -and $_.Created -lt $cutoff) -or ($_.LastLogon -and $_.LastLogon -lt $cutoff) }

$report = @($users) + @($computers) |
    Sort-Object Type, @{ Expression = { if ($_.LastLogon) { $_.LastLogon } else { [datetime]::MinValue } } }
$file = Join-Path $OutputFolder "stale-ad-accounts-$Days-days-$stamp.csv"
$report | Export-Csv -Path $file -NoTypeInformation

Write-Host ("Stale users: {0}  |  Stale computers: {1}  |  Threshold: {2} days" -f @($users).Count, @($computers).Count, $Days)
Write-Host "Report saved to $file"
