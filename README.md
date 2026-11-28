# PowerShell AD & Intune Admin Toolkit

Practical PowerShell scripts for the identity and endpoint tasks I handle as a Sr. System & Network Administrator: **joiner / leaver automation in Active Directory**, **stale-account access reviews** for SOC 2 / ISO 27001, and **Intune device compliance reporting** via Microsoft Graph.

> ⚠️ **Lab / template repository.** Scripts are generic, written from my day-to-day admin work, and contain no employer data, domains or credentials. Every script that makes changes supports `-WhatIf`. Always test in a lab or non-production OU first.

## Scripts

| Script | What it does | Changes data? |
|---|---|---|
| [`AD/New-ADUserFromCsv.ps1`](AD/New-ADUserFromCsv.ps1) | Bulk onboarding from CSV: builds sAMAccountName/UPN, skips duplicates, random temp password, force change at logon, adds groups, logs everything | Yes (`-WhatIf` supported) |
| [`AD/Invoke-ADUserOffboarding.ps1`](AD/Invoke-ADUserOffboarding.ps1) | Leaver process: backs up groups to CSV, disables account, resets password, removes groups, stamps ticket number, hides from GAL, moves to Disabled OU | Yes (`-WhatIf` supported) |
| [`AD/Get-StaleADAccounts.ps1`](AD/Get-StaleADAccounts.ps1) | Finds enabled users/computers inactive for N days (default 90) for access reviews | No (read-only report) |
| [`Intune/Get-IntuneComplianceReport.ps1`](Intune/Get-IntuneComplianceReport.ps1) | Exports all Intune managed devices with compliance, encryption and last-sync status; flags non-encrypted and stale devices | No (read-only, Graph `DeviceManagementManagedDevices.Read.All`) |

## Requirements

- Windows PowerShell 5.1 or PowerShell 7+
- **AD scripts:** RSAT `ActiveDirectory` module, delegated rights on the target OUs
- **Intune script:** `Install-Module Microsoft.Graph -Scope CurrentUser` and consent for `DeviceManagementManagedDevices.Read.All`

## Usage examples

```powershell
# Preview onboarding without creating anything
.\AD\New-ADUserFromCsv.ps1 -CsvPath .\samples\new-users.csv -UpnSuffix contoso.local -WhatIf

# Offboard a leaver (dry run first, then without -WhatIf)
.\AD\Invoke-ADUserOffboarding.ps1 -Identity rahul.mehta -Ticket INC12345 `
    -DisabledOU "OU=Disabled Users,DC=contoso,DC=local" -WhatIf

# Quarterly access review: accounts inactive for 90+ days
.\AD\Get-StaleADAccounts.ps1 -Days 90 -OutputFolder C:\Reports

# Weekly Intune compliance report
.\Intune\Get-IntuneComplianceReport.ps1 -OutputFolder C:\Reports -StaleSyncDays 14
```

## Design principles

- **Safe by default:** `SupportsShouldProcess` (`-WhatIf` / `-Confirm`) on every script that changes AD
- **Auditable:** timestamped log files and CSV outputs that can be attached to tickets or audit evidence
- **Least privilege:** reporting scripts only need read access; Graph uses a read-only scope
- **Reversible:** offboarding exports group membership before removing it, so access can be restored

## Roadmap

- Intune: device clean-up of stale records, BitLocker key escrow check
- Microsoft 365: licence removal and shared-mailbox conversion for leavers
- Pester tests and PSScriptAnalyzer in a GitHub Actions workflow

---
**Author:** Satyaban Choudhury · SC-200 · MD-102 · CCNA · Fortinet Certified Associate – Cybersecurity · [Portfolio](https://satyabanchoudhury.github.io/)
