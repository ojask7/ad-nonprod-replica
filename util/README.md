# util/

Ad-hoc utility scripts that complement the main AD Sanitized Clone pipeline.

## Export-AVDGroupMembers.ps1

Queries Active Directory for groups whose names contain **AVD** (e.g. *AVD Profile SG* groups), retrieves every member, and writes the results to an Excel workbook.

### Prerequisites

| Requirement | Notes |
|---|---|
| PowerShell 5.1+ | Windows PowerShell or PowerShell 7 |
| `ActiveDirectory` module | RSAT / AD DS tools |
| `ImportExcel` module | Auto-installed from PSGallery if missing |

### Usage

```powershell
# Default — find all *AVD* groups, save to util/AVD-Group-Members-<timestamp>.xlsx
.\Export-AVDGroupMembers.ps1

# Custom filter & output
.\Export-AVDGroupMembers.ps1 -GroupNameFilter "*AVD Profile SG*" `
                             -Server dc01.domain.com `
                             -OutputPath C:\Reports\AVD-Profiles.xlsx

# Include recursively nested members
.\Export-AVDGroupMembers.ps1 -IncludeNestedMembers
```

### Parameters

| Parameter | Default | Description |
|---|---|---|
| `-GroupNameFilter` | `*AVD*` | Wildcard filter for `Get-ADGroup -Filter` |
| `-Server` | *(default DC)* | Domain controller to query |
| `-SearchBase` | *(domain root)* | Narrow lookup to a specific OU |
| `-OutputPath` | `.\AVD-Group-Members-<timestamp>.xlsx` | Output file path |
| `-IncludeNestedMembers` | `$false` | Recursively expand nested group members |

### Output format

The generated `.xlsx` workbook contains:

1. **Summary** sheet (first tab) — one row per AVD group with columns:
   `#`, `Group Name`, `Description`, `Scope`, `Category`, `Total Members`, `Users`, `Computers`, `Nested Groups`, `Distinguished Name`

2. **One sheet per AVD group** — each named after the group (truncated to 31 chars). Columns:
   `SamAccountName`, `DisplayName`, `UserPrincipalName`, `Mail`, `Title`, `Department`, `Company`, `Enabled`, `ObjectClass`, `DistinguishedName`

All sheets include frozen header rows, auto-filters, and auto-sized columns.
