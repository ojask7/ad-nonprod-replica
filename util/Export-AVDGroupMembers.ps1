#Requires -Version 5.1
#Requires -Modules ActiveDirectory

<#
.SYNOPSIS
    Exports AVD Profile Security Group members to an Excel workbook.

.DESCRIPTION
    Searches Active Directory for groups whose names contain "AVD" (typically
    AVD Profile SG groups, roughly 60 or fewer). For each group it retrieves
    all members and writes them to a dedicated worksheet. A summary sheet
    provides a consolidated overview of every profile.

.PARAMETER GroupNameFilter
    Wildcard filter for the AD group search. Default: "*AVD*"

.PARAMETER Server
    Domain controller to query. If omitted, uses the default DC for the
    current domain.

.PARAMETER SearchBase
    Optional search base DN to narrow the group lookup.

.PARAMETER OutputPath
    Full path for the output .xlsx file.
    Default: .\AVD-Group-Members-<yyyyMMdd-HHmmss>.xlsx

.PARAMETER IncludeNestedMembers
    When set, recursively expands nested group memberships.

.EXAMPLE
    .\Export-AVDGroupMembers.ps1
    Searches for all *AVD* groups and exports to the default file.

.EXAMPLE
    .\Export-AVDGroupMembers.ps1 -GroupNameFilter "*AVD Profile SG*" -Server dc01.domain.com -OutputPath C:\Reports\AVD.xlsx
    Targets a specific DC and output location.
#>

[CmdletBinding()]
param(
    [Parameter()]
    [string]$GroupNameFilter = "*AVD*",

    [Parameter()]
    [string]$Server,

    [Parameter()]
    [string]$SearchBase,

    [Parameter()]
    [string]$OutputPath,

    [Parameter()]
    [switch]$IncludeNestedMembers
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# ─── Helpers ────────────────────────────────────────────────────────────────

function Write-Status {
    param([string]$Message, [string]$Level = 'Info')
    $ts = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    switch ($Level) {
        'Info'    { Write-Host "[$ts]  INFO  $Message" -ForegroundColor Cyan }
        'Warn'    { Write-Host "[$ts]  WARN  $Message" -ForegroundColor Yellow }
        'Error'   { Write-Host "[$ts] ERROR  $Message" -ForegroundColor Red }
        'Success' { Write-Host "[$ts]    OK  $Message" -ForegroundColor Green }
    }
}

function Get-SafeSheetName {
    <#
    .SYNOPSIS
        Truncates and sanitises a string so it is valid as an Excel sheet name.
        Excel sheet names must be <= 31 characters and cannot contain: \ / * [ ] : ?
    #>
    param([string]$Name)

    $safe = $Name -replace '[\\\/\*\[\]\:\?]', '_'
    if ($safe.Length -gt 31) { $safe = $safe.Substring(0, 31) }
    return $safe
}

# ─── Dependency check ───────────────────────────────────────────────────────

if (-not (Get-Module -ListAvailable -Name ImportExcel)) {
    Write-Status "ImportExcel module is required but not installed." -Level Error
    Write-Status "Install it manually after verifying the package:" -Level Warn
    Write-Host ""
    Write-Host "  # 1. Ensure TLS 1.2 (required for PSGallery)" -ForegroundColor Gray
    Write-Host "  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12" -ForegroundColor Gray
    Write-Host ""
    Write-Host "  # 2. (Optional) Verify the module before installing" -ForegroundColor Gray
    Write-Host "  Find-Module ImportExcel | Select-Object Name, Version, Author, PublishedDate" -ForegroundColor Gray
    Write-Host ""
    Write-Host "  # 3. Install for current user only" -ForegroundColor Gray
    Write-Host "  Install-Module -Name ImportExcel -Scope CurrentUser -Force" -ForegroundColor Gray
    Write-Host ""
    throw "Missing required module 'ImportExcel'. See instructions above to install."
}
Import-Module ImportExcel -ErrorAction Stop

# ─── Resolve output path ────────────────────────────────────────────────────

if (-not $OutputPath) {
    $timestamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $OutputPath = Join-Path $PSScriptRoot "AVD-Group-Members-$timestamp.xlsx"
}

# Ensure parent directory exists
$outputDir = Split-Path $OutputPath -Parent
if ($outputDir -and -not (Test-Path $outputDir)) {
    New-Item -ItemType Directory -Path $outputDir -Force | Out-Null
}

# Remove existing file so Export-Excel doesn't append into old data
if (Test-Path $OutputPath) { Remove-Item $OutputPath -Force }

# ─── Build common AD query splat ────────────────────────────────────────────

$adSplat = @{}
if ($Server)     { $adSplat['Server']     = $Server }
if ($SearchBase) { $adSplat['SearchBase'] = $SearchBase }

# ─── 1. Discover AVD groups ────────────────────────────────────────────────

Write-Status "Searching for AD groups matching '$GroupNameFilter' ..."

$groups = Get-ADGroup -Filter "Name -like '$GroupNameFilter'" -Properties Name, Description, GroupScope, GroupCategory, DistinguishedName @adSplat |
    Sort-Object Name

if (-not $groups -or $groups.Count -eq 0) {
    Write-Status "No groups found matching '$GroupNameFilter'. Exiting." -Level Warn
    exit 0
}

Write-Status "Found $($groups.Count) group(s)." -Level Success

# ─── 2. Collect members per group ──────────────────────────────────────────

$summaryRows = [System.Collections.Generic.List[PSCustomObject]]::new()
$groupData   = [ordered]@{}   # groupName -> member array

$memberProperties = @(
    'SamAccountName', 'DisplayName', 'UserPrincipalName', 'Mail',
    'Title', 'Department', 'Company', 'Enabled',
    'DistinguishedName', 'ObjectClass'
)

$index = 0
foreach ($group in $groups) {
    $index++
    $pct = [math]::Round(($index / $groups.Count) * 100)
    Write-Progress -Activity "Retrieving group members" `
                   -Status "$index of $($groups.Count): $($group.Name)" `
                   -PercentComplete $pct

    Write-Status "[$index/$($groups.Count)] Processing: $($group.Name)"

    try {
        $getMemberSplat = @{
            Identity   = $group.DistinguishedName
            Properties = $memberProperties
        }
        if ($Server) { $getMemberSplat['Server'] = $Server }

        if ($IncludeNestedMembers) {
            $getMemberSplat['Recursive'] = $true
        }

        $members = @(Get-ADGroupMember @getMemberSplat |
            Where-Object { $_.objectClass -in @('user', 'computer', 'group') } |
            ForEach-Object {
                # Get-ADGroupMember returns limited props; fetch full details
                $obj = $_
                try {
                    $detail = Get-ADObject -Identity $obj.distinguishedName `
                                           -Properties $memberProperties @adSplat
                    [PSCustomObject]@{
                        SamAccountName      = $detail.SamAccountName
                        DisplayName         = $detail.DisplayName
                        UserPrincipalName   = $detail.UserPrincipalName
                        Mail                = $detail.Mail
                        Title               = $detail.Title
                        Department          = $detail.Department
                        Company             = $detail.Company
                        Enabled             = $detail.Enabled
                        ObjectClass         = $detail.ObjectClass
                        DistinguishedName   = $detail.DistinguishedName
                    }
                }
                catch {
                    # Fallback: use the limited info from Get-ADGroupMember
                    [PSCustomObject]@{
                        SamAccountName      = $obj.SamAccountName
                        DisplayName         = $obj.Name
                        UserPrincipalName   = ''
                        Mail                = ''
                        Title               = ''
                        Department          = ''
                        Company             = ''
                        Enabled             = ''
                        ObjectClass         = $obj.objectClass
                        DistinguishedName   = $obj.distinguishedName
                    }
                }
            } |
            Sort-Object DisplayName)
    }
    catch {
        Write-Status "Failed to retrieve members for '$($group.Name)': $_" -Level Error
        $members = @()
    }

    $groupData[$group.Name] = $members

    # Build summary row
    $userCount     = ($members | Where-Object ObjectClass -eq 'user').Count
    $computerCount = ($members | Where-Object ObjectClass -eq 'computer').Count
    $nestedCount   = ($members | Where-Object ObjectClass -eq 'group').Count

    $summaryRows.Add([PSCustomObject]@{
        '#'              = $index
        'Group Name'     = $group.Name
        'Description'    = $group.Description
        'Scope'          = $group.GroupScope
        'Category'       = $group.GroupCategory
        'Total Members'  = $members.Count
        'Users'          = $userCount
        'Computers'      = $computerCount
        'Nested Groups'  = $nestedCount
        'Distinguished Name' = $group.DistinguishedName
    })
}
Write-Progress -Activity "Retrieving group members" -Completed

# ─── 3. Export to Excel ─────────────────────────────────────────────────────

Write-Status "Building Excel workbook at: $OutputPath"

# --- Summary sheet (first tab) ---
$summaryParams = @{
    Path          = $OutputPath
    WorksheetName = 'Summary'
    AutoSize      = $true
    FreezeTopRow  = $true
    BoldTopRow    = $true
    AutoFilter    = $true
    Title         = 'AVD Profile Groups - Summary'
    TitleBold     = $true
    TitleSize     = 14
    TableStyle    = 'Medium6'
}

$summaryRows | Export-Excel @summaryParams

# Conditional formatting on the Summary sheet: highlight groups with 0 members
$zeroMemberRule = New-ConditionalText -Text '0' -Range 'F:F' `
    -BackgroundColor ([System.Drawing.Color]::FromArgb(255, 199, 206)) `
    -ConditionalTextColor ([System.Drawing.Color]::FromArgb(156, 0, 6))

$pkg = Open-ExcelPackage -Path $OutputPath
$ws  = $pkg.Workbook.Worksheets['Summary']
Add-ConditionalFormatting -Worksheet $ws -Address 'F2:F9999' `
    -RuleType LessThanOrEqual -ConditionValue 0 `
    -BackgroundColor ([System.Drawing.Color]::FromArgb(255, 199, 206)) `
    -ForegroundColor ([System.Drawing.Color]::FromArgb(156, 0, 6))
Close-ExcelPackage $pkg

Write-Status "Summary sheet created with $($summaryRows.Count) groups." -Level Success

# --- Per-group sheets ---
$sheetIndex = 0
foreach ($entry in $groupData.GetEnumerator()) {
    $sheetIndex++
    $groupName = $entry.Key
    $members   = $entry.Value
    $sheetName = Get-SafeSheetName -Name $groupName

    Write-Status "[$sheetIndex/$($groupData.Count)] Writing sheet: $sheetName ($($members.Count) members)"

    if ($members.Count -eq 0) {
        # Write a placeholder row so the sheet still exists
        $placeholder = @([PSCustomObject]@{
            SamAccountName    = '(no members)'
            DisplayName       = ''
            UserPrincipalName = ''
            Mail              = ''
            Title             = ''
            Department        = ''
            Company           = ''
            Enabled           = ''
            ObjectClass       = ''
            DistinguishedName = ''
        })
        $placeholder | Export-Excel -Path $OutputPath `
            -WorksheetName $sheetName `
            -AutoSize -FreezeTopRow -BoldTopRow -AutoFilter `
            -Title "$groupName" -TitleBold -TitleSize 12 `
            -TableStyle 'Light1'
    }
    else {
        $members | Export-Excel -Path $OutputPath `
            -WorksheetName $sheetName `
            -AutoSize -FreezeTopRow -BoldTopRow -AutoFilter `
            -Title "$groupName" -TitleBold -TitleSize 12 `
            -TableStyle 'Medium2'
    }
}

# ─── 4. Finished ────────────────────────────────────────────────────────────

$fileSize = (Get-Item $OutputPath).Length
$sizeKB   = [math]::Round($fileSize / 1KB, 1)

Write-Status "Export complete!" -Level Success
Write-Status "  File    : $OutputPath"
Write-Status "  Size    : $sizeKB KB"
Write-Status "  Groups  : $($groups.Count)"
Write-Status "  Sheets  : $($groupData.Count + 1) (1 summary + $($groupData.Count) profiles)"
Write-Host ""
Write-Host "Open the workbook with:" -ForegroundColor White
Write-Host "  Invoke-Item '$OutputPath'" -ForegroundColor Gray
