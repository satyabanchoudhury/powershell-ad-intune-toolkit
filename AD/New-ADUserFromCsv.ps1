<#
.SYNOPSIS
    Bulk-creates Active Directory users from a CSV file (new-joiner onboarding).

.DESCRIPTION
    For each row in the CSV the script:
      - builds the sAMAccountName / UPN from first and last name
      - skips users that already exist
      - creates the account in the given OU with a random temporary password
      - forces a password change at first logon
      - adds the user to the listed security groups
    Every action is written to a log and a results CSV. Supports -WhatIf.

.PARAMETER CsvPath
    Path to the input CSV (see samples/new-users.csv).

.PARAMETER UpnSuffix
    UPN suffix, for example contoso.local.

.PARAMETER ResultPath
    Where to write the results CSV (contains temporary passwords - store securely and delete after hand-over).

.EXAMPLE
    .\New-ADUserFromCsv.ps1 -CsvPath ..\samples\new-users.csv -UpnSuffix contoso.local -WhatIf

.NOTES
    Author : Satyaban Choudhury
    Requires: RSAT ActiveDirectory module, rights to create users in the target OU.
    Lab/template script - test in a non-production domain first.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)][ValidateScript({ Test-Path $_ })][string]$CsvPath,
    [Parameter(Mandatory)][string]$UpnSuffix,
    [string]$ResultPath = ".\onboarding-results-$(Get-Date -Format yyyyMMdd-HHmm).csv",
    [string]$LogPath = ".\onboarding-$(Get-Date -Format yyyyMMdd).log"
)

Import-Module ActiveDirectory -ErrorAction Stop

function Write-Log {
    param([string]$Message, [ValidateSet('INFO', 'WARN', 'ERROR')][string]$Level = 'INFO')
    $line = "{0} [{1}] {2}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message
    Add-Content -Path $LogPath -Value $line
    Write-Host $line
}

function New-TempPassword {
    param([int]$Length = 16)
    $sets = @('ABCDEFGHJKLMNPQRSTUVWXYZ', 'abcdefghijkmnopqrstuvwxyz', '23456789', '!@#$%*?-')
    $chars = foreach ($s in $sets) { $s[(Get-Random -Maximum $s.Length)] }
    $all = -join $sets
    $chars += 1..($Length - $chars.Count) | ForEach-Object { $all[(Get-Random -Maximum $all.Length)] }
    -join ($chars | Sort-Object { Get-Random })
}

$results = [System.Collections.Generic.List[object]]::new()
$rows = Import-Csv -Path $CsvPath

foreach ($row in $rows) {
    $first = $row.FirstName.Trim()
    $last  = $row.LastName.Trim()
    $sam   = ("{0}.{1}" -f $first, $last).ToLower() -replace '[^a-z0-9.]', ''
    if ($sam.Length -gt 20) { $sam = $sam.Substring(0, 20) }
    $upn   = "$sam@$UpnSuffix"

    if (Get-ADUser -Filter "sAMAccountName -eq '$sam'" -ErrorAction SilentlyContinue) {
        Write-Log "User $sam already exists - skipped" 'WARN'
        $results.Add([pscustomobject]@{ User = $sam; Status = 'Skipped (exists)'; TempPassword = '' })
        continue
    }

    $password = New-TempPassword
    $params = @{
        Name                  = "$first $last"
        GivenName             = $first
        Surname               = $last
        DisplayName           = "$first $last"
        SamAccountName        = $sam
        UserPrincipalName     = $upn
        EmailAddress          = $upn
        Path                  = $row.OU
        AccountPassword       = (ConvertTo-SecureString $password -AsPlainText -Force)
        ChangePasswordAtLogon = $true
        Enabled               = $true
    }
    # optional attributes - only pass them when the CSV has a value
    foreach ($field in 'Title', 'Department', 'Office', 'Manager') {
        if ($row.$field) { $params[$field] = $row.$field.Trim() }
    }

    if ($PSCmdlet.ShouldProcess($upn, 'Create AD user')) {
        try {
            New-ADUser @params -ErrorAction Stop
            Write-Log "Created $upn in $($row.OU)"
            foreach ($group in ($row.Groups -split ';' | Where-Object { $_ })) {
                try {
                    Add-ADGroupMember -Identity $group.Trim() -Members $sam -ErrorAction Stop
                    Write-Log "  added $sam to $group"
                } catch {
                    Write-Log "  failed to add $sam to ${group}: $($_.Exception.Message)" 'ERROR'
                }
            }
            $results.Add([pscustomobject]@{ User = $upn; Status = 'Created'; TempPassword = $password })
        } catch {
            Write-Log "Failed to create ${upn}: $($_.Exception.Message)" 'ERROR'
            $results.Add([pscustomobject]@{ User = $upn; Status = "Error: $($_.Exception.Message)"; TempPassword = '' })
        }
    }
}

if ($results.Count -and -not $WhatIfPreference) {
    $results | Export-Csv -Path $ResultPath -NoTypeInformation
    Write-Log "Results written to $ResultPath (contains temporary passwords - protect this file)" 'WARN'
}
$results | Format-Table User, Status -AutoSize
