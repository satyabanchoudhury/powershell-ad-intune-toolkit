<#
.SYNOPSIS
    Offboards a leaver in Active Directory in a safe, auditable way.

.DESCRIPTION
    Steps performed (each one logged, supports -WhatIf):
      1. Exports the user's current group memberships to CSV (for rollback / audit).
      2. Disables the account and resets the password to a random value.
      3. Removes all group memberships except the primary group (Domain Users).
      4. Stamps the description with the leaving date and ticket number.
      5. Hides the user from the address list (if Exchange attributes exist).
      6. Moves the account to the Disabled Users OU.
    Mailbox, OneDrive and licence clean-up in Microsoft 365 is handled separately.

.EXAMPLE
    .\Invoke-ADUserOffboarding.ps1 -Identity john.doe -Ticket INC12345 -DisabledOU "OU=Disabled Users,DC=contoso,DC=local" -WhatIf

.NOTES
    Author : Satyaban Choudhury
    Requires: RSAT ActiveDirectory module. Lab/template script - test before production use.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)][string]$Identity,
    [Parameter(Mandatory)][string]$Ticket,
    [Parameter(Mandatory)][string]$DisabledOU,
    [string]$BackupFolder = ".\offboarding-backup",
    [string]$LogPath = ".\offboarding-$(Get-Date -Format yyyyMMdd).log"
)

Import-Module ActiveDirectory -ErrorAction Stop

function Write-Log {
    param([string]$Message, [string]$Level = 'INFO')
    $line = "{0} [{1}] {2}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message
    Add-Content -Path $LogPath -Value $line
    Write-Host $line
}

$user = Get-ADUser -Identity $Identity -Properties MemberOf, Description -ErrorAction Stop
$stamp = Get-Date -Format 'yyyy-MM-dd'
Write-Log "Starting offboarding for $($user.SamAccountName) (ticket $Ticket)"

# 1. Backup group membership
if (-not (Test-Path $BackupFolder)) { New-Item -ItemType Directory -Path $BackupFolder | Out-Null }
$backupFile = Join-Path $BackupFolder "$($user.SamAccountName)-groups-$stamp.csv"
$user.MemberOf | ForEach-Object { [pscustomobject]@{ User = $user.SamAccountName; GroupDN = $_ } } |
    Export-Csv -Path $backupFile -NoTypeInformation
Write-Log "Group membership backed up to $backupFile ($($user.MemberOf.Count) groups)"

# 2. Disable + reset password
if ($PSCmdlet.ShouldProcess($user.SamAccountName, 'Disable account and reset password')) {
    $random = -join ((33..126) | Get-Random -Count 24 | ForEach-Object { [char]$_ })
    Set-ADAccountPassword -Identity $user -Reset -NewPassword (ConvertTo-SecureString $random -AsPlainText -Force)
    Disable-ADAccount -Identity $user
    Write-Log "Account disabled and password reset"
}

# 3. Remove group memberships
foreach ($groupDn in $user.MemberOf) {
    if ($PSCmdlet.ShouldProcess($groupDn, "Remove $($user.SamAccountName)")) {
        try {
            Remove-ADGroupMember -Identity $groupDn -Members $user -Confirm:$false -ErrorAction Stop
            Write-Log "Removed from $groupDn"
        } catch {
            Write-Log "Could not remove from ${groupDn}: $($_.Exception.Message)" 'ERROR'
        }
    }
}

# 4 + 5. Description and GAL
if ($PSCmdlet.ShouldProcess($user.SamAccountName, 'Update description / hide from GAL')) {
    $set = @{ Description = "Disabled $stamp - $Ticket - $($user.Description)" }
    Set-ADUser -Identity $user @set
    try {
        # Only succeeds where the Exchange schema extension exists (hybrid / on-prem Exchange)
        Set-ADUser -Identity $user -Replace @{ msExchHideFromAddressLists = $true } -ErrorAction Stop
        Write-Log "Hidden from address lists"
    } catch {
        Write-Log "msExchHideFromAddressLists not available - skipped" 'WARN'
    }
    Write-Log "Description updated"
}

# 6. Move to Disabled OU
if ($PSCmdlet.ShouldProcess($user.DistinguishedName, "Move to $DisabledOU")) {
    Move-ADObject -Identity $user.DistinguishedName -TargetPath $DisabledOU
    Write-Log "Moved to $DisabledOU"
}

Write-Log "Offboarding complete for $($user.SamAccountName). Next: M365 licence, mailbox conversion, device wipe in Intune."
