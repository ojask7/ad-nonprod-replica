#Requires -Version 5.1

<#
.SYNOPSIS
    Reporting module for AD Sanitized Clone - generates reconciliation and analysis reports.

.DESCRIPTION
    Creates comprehensive reports comparing export, sanitization, and import results.
    Supports HTML, Markdown, JSON, and CSV output formats.
#>

Import-Module "$PSScriptRoot/Common.psm1" -Force

#region Report Data Collection

<#
.SYNOPSIS
    Loads run artifacts for reporting.
#>
function Get-RunArtifacts {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$RunId,
        
        [string]$DataPath = "data"
    )
    
    Write-Log "Loading artifacts for Run ID: $RunId" -Level Information
    
    $artifacts = @{
        RunId = $RunId
        ExportData = $null
        SanitizedData = $null
        ImportResults = $null
        ValidationResults = $null
    }
    
    # Load export data
    $exportPath = Join-Path $DataPath "export/$RunId/export.json"
    if (Test-Path $exportPath) {
        $artifacts.ExportData = Import-JsonData -InputPath $exportPath
        Write-Log "Loaded export data" -Level Information
    }
    else {
        Write-Log "Export data not found: $exportPath" -Level Warning
    }
    
    # Load sanitized data
    $sanitizedPath = Join-Path $DataPath "sanitized/$RunId/sanitized.json"
    if (Test-Path $sanitizedPath) {
        $artifacts.SanitizedData = Import-JsonData -InputPath $sanitizedPath
        Write-Log "Loaded sanitized data" -Level Information
    }
    else {
        Write-Log "Sanitized data not found: $sanitizedPath" -Level Warning
    }
    
    # Load import results
    $importPath = Join-Path $DataPath "import/$RunId/import-results.json"
    if (Test-Path $importPath) {
        $artifacts.ImportResults = Import-JsonData -InputPath $importPath
        Write-Log "Loaded import results" -Level Information
    }
    else {
        Write-Log "Import results not found: $importPath" -Level Warning
    }
    
    # Load validation results
    $validationPath = Join-Path $DataPath "validation/$RunId/validation-results.json"
    if (Test-Path $validationPath) {
        $artifacts.ValidationResults = Import-JsonData -InputPath $validationPath
        Write-Log "Loaded validation results" -Level Information
    }
    else {
        Write-Log "Validation results not found: $validationPath" -Level Warning
    }
    
    return $artifacts
}

#endregion

#region Export Summary Report

<#
.SYNOPSIS
    Generates export summary report.
#>
function New-ExportSummaryReport {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$ExportData
    )
    
    Write-Log "Generating export summary report..." -Level Information
    
    $report = @{
        Title = "Export Summary Report"
        Timestamp = Get-Date -Format "o"
        Summary = @{
            TotalOUs = if ($ExportData.OUs) { $ExportData.OUs.Count } else { 0 }
            TotalUsers = if ($ExportData.Users) { $ExportData.Users.Count } else { 0 }
            TotalGroups = if ($ExportData.Groups) { $ExportData.Groups.Count } else { 0 }
            TotalContacts = if ($ExportData.Contacts) { $ExportData.Contacts.Count } else { 0 }
            ManagerRelationships = if ($ExportData.ManagerRelationships) { $ExportData.ManagerRelationships.Count } else { 0 }
            GroupMemberships = if ($ExportData.GroupMemberships) { $ExportData.GroupMemberships.Count } else { 0 }
        }
        Metadata = $ExportData.Metadata
        Details = @{
            OUsByDepth = @{}
            UsersByOU = @{}
            GroupsByOU = @{}
            GroupsByType = @{
                Security = 0
                Distribution = 0
            }
            UsersByStatus = @{
                Enabled = 0
                Disabled = 0
            }
        }
    }
    
    # Analyze OUs by depth
    if ($ExportData.OUs) {
        $depths = $ExportData.OUs | ForEach-Object { 
            ($_.DistinguishedName -split ',').Count 
        } | Group-Object
        
        foreach ($depth in $depths) {
            $report.Details.OUsByDepth["Depth$($depth.Name)"] = $depth.Count
        }
    }
    
    # Analyze users by status
    if ($ExportData.Users) {
        foreach ($user in $ExportData.Users) {
            if ($user.enabled -or $user.Enabled) {
                $report.Details.UsersByStatus.Enabled++
            }
            else {
                $report.Details.UsersByStatus.Disabled++
            }
        }
    }
    
    # Analyze groups by type
    if ($ExportData.Groups) {
        foreach ($group in $ExportData.Groups) {
            $category = if ($group.groupCategory) { $group.groupCategory } else { 'Unknown' }
            if ($category -eq 'Security') {
                $report.Details.GroupsByType.Security++
            }
            elseif ($category -eq 'Distribution') {
                $report.Details.GroupsByType.Distribution++
            }
        }
    }
    
    return $report
}

#endregion

#region Import Summary Report

<#
.SYNOPSIS
    Generates import summary report.
#>
function New-ImportSummaryReport {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$ImportResults
    )
    
    Write-Log "Generating import summary report..." -Level Information
    
    $report = @{
        Title = "Import Summary Report"
        Timestamp = Get-Date -Format "o"
        Summary = @{
            OUsCreated = if ($ImportResults.OUs) { $ImportResults.OUs.Created } else { 0 }
            OUsSkipped = if ($ImportResults.OUs) { $ImportResults.OUs.Skipped } else { 0 }
            OUsErrors = if ($ImportResults.OUs) { $ImportResults.OUs.Errors } else { 0 }
            UsersCreated = if ($ImportResults.Users) { $ImportResults.Users.Created } else { 0 }
            UsersSkipped = if ($ImportResults.Users) { $ImportResults.Users.Skipped } else { 0 }
            UsersErrors = if ($ImportResults.Users) { $ImportResults.Users.Errors } else { 0 }
            GroupsCreated = if ($ImportResults.Groups) { $ImportResults.Groups.Created } else { 0 }
            GroupsSkipped = if ($ImportResults.Groups) { $ImportResults.Groups.Skipped } else { 0 }
            GroupsErrors = if ($ImportResults.Groups) { $ImportResults.Groups.Errors } else { 0 }
            MembershipsSuccessful = if ($ImportResults.Memberships) { $ImportResults.Memberships.Successful } else { 0 }
            MembershipsErrors = if ($ImportResults.Memberships) { $ImportResults.Memberships.Errors } else { 0 }
            ManagersSuccessful = if ($ImportResults.Managers) { $ImportResults.Managers.Successful } else { 0 }
            ManagersErrors = if ($ImportResults.Managers) { $ImportResults.Managers.Errors } else { 0 }
        }
        Metadata = $ImportResults.Metadata
        SuccessRates = @{
            OUs = 0
            Users = 0
            Groups = 0
            Memberships = 0
            Managers = 0
        }
    }
    
    # Calculate success rates
    if ($ImportResults.OUs) {
        $total = $ImportResults.OUs.Created + $ImportResults.OUs.Errors
        if ($total -gt 0) {
            $report.SuccessRates.OUs = [Math]::Round(($ImportResults.OUs.Created / $total) * 100, 2)
        }
    }
    
    if ($ImportResults.Users) {
        $total = $ImportResults.Users.Created + $ImportResults.Users.Errors
        if ($total -gt 0) {
            $report.SuccessRates.Users = [Math]::Round(($ImportResults.Users.Created / $total) * 100, 2)
        }
    }
    
    if ($ImportResults.Groups) {
        $total = $ImportResults.Groups.Created + $ImportResults.Groups.Errors
        if ($total -gt 0) {
            $report.SuccessRates.Groups = [Math]::Round(($ImportResults.Groups.Created / $total) * 100, 2)
        }
    }
    
    return $report
}

#endregion

#region Reconciliation Report

<#
.SYNOPSIS
    Generates reconciliation report comparing export vs sanitized vs imported.
#>
function New-ReconciliationReport {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$ExportData,
        
        [object]$SanitizedData,
        
        [object]$ImportResults
    )
    
    Write-Log "Generating reconciliation report..." -Level Information
    
    $report = @{
        Title = "Reconciliation Report"
        Timestamp = Get-Date -Format "o"
        Comparison = @{
            OUs = @{
                Exported = if ($ExportData.OUs) { $ExportData.OUs.Count } else { 0 }
                Sanitized = if ($SanitizedData.OUs) { $SanitizedData.OUs.Count } else { 0 }
                Imported = if ($ImportResults.OUs) { $ImportResults.OUs.Created } else { 0 }
                Match = $false
            }
            Users = @{
                Exported = if ($ExportData.Users) { $ExportData.Users.Count } else { 0 }
                Sanitized = if ($SanitizedData.Users) { $SanitizedData.Users.Count } else { 0 }
                Imported = if ($ImportResults.Users) { $ImportResults.Users.Created } else { 0 }
                Match = $false
            }
            Groups = @{
                Exported = if ($ExportData.Groups) { $ExportData.Groups.Count } else { 0 }
                Sanitized = if ($SanitizedData.Groups) { $SanitizedData.Groups.Count } else { 0 }
                Imported = if ($ImportResults.Groups) { $ImportResults.Groups.Created } else { 0 }
                Match = $false
            }
            ManagerRelationships = @{
                Exported = if ($ExportData.ManagerRelationships) { $ExportData.ManagerRelationships.Count } else { 0 }
                Sanitized = if ($SanitizedData.ManagerRelationships) { $SanitizedData.ManagerRelationships.Count } else { 0 }
                Imported = if ($ImportResults.Managers) { $ImportResults.Managers.Successful } else { 0 }
                Match = $false
            }
            GroupMemberships = @{
                Exported = if ($ExportData.GroupMemberships) { $ExportData.GroupMemberships.Count } else { 0 }
                Sanitized = if ($SanitizedData.GroupMemberships) { $SanitizedData.GroupMemberships.Count } else { 0 }
                Imported = if ($ImportResults.Memberships) { $ImportResults.Memberships.Successful } else { 0 }
                Match = $false
            }
        }
        Discrepancies = @()
    }
    
    # Check matches
    $report.Comparison.OUs.Match = ($report.Comparison.OUs.Exported -eq $report.Comparison.OUs.Sanitized -and $report.Comparison.OUs.Sanitized -eq $report.Comparison.OUs.Imported)
    $report.Comparison.Users.Match = ($report.Comparison.Users.Exported -eq $report.Comparison.Users.Sanitized -and $report.Comparison.Users.Sanitized -eq $report.Comparison.Users.Imported)
    $report.Comparison.Groups.Match = ($report.Comparison.Groups.Exported -eq $report.Comparison.Groups.Sanitized -and $report.Comparison.Groups.Sanitized -eq $report.Comparison.Groups.Imported)
    
    # Record discrepancies
    if (-not $report.Comparison.OUs.Match) {
        $report.Discrepancies += @{
            Type = "OUs"
            Message = "OU counts do not match across export/sanitize/import pipeline"
            Exported = $report.Comparison.OUs.Exported
            Sanitized = $report.Comparison.OUs.Sanitized
            Imported = $report.Comparison.OUs.Imported
        }
    }
    
    if (-not $report.Comparison.Users.Match) {
        $report.Discrepancies += @{
            Type = "Users"
            Message = "User counts do not match across export/sanitize/import pipeline"
            Exported = $report.Comparison.Users.Exported
            Sanitized = $report.Comparison.Users.Sanitized
            Imported = $report.Comparison.Users.Imported
        }
    }
    
    if (-not $report.Comparison.Groups.Match) {
        $report.Discrepancies += @{
            Type = "Groups"
            Message = "Group counts do not match across export/sanitize/import pipeline"
            Exported = $report.Comparison.Groups.Exported
            Sanitized = $report.Comparison.Groups.Sanitized
            Imported = $report.Comparison.Groups.Imported
        }
    }
    
    $report.OverallMatch = ($report.Discrepancies.Count -eq 0)
    
    return $report
}

#endregion

#region Data Hygiene Report

<#
.SYNOPSIS
    Generates data hygiene report from validation results.
#>
function New-DataHygieneReport {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$ValidationResults
    )
    
    Write-Log "Generating data hygiene report..." -Level Information
    
    $report = @{
        Title = "Data Hygiene Report"
        Timestamp = Get-Date -Format "o"
        Summary = @{
            TotalTests = $ValidationResults.Summary.TotalTests
            Passed = $ValidationResults.Summary.Passed
            Failed = $ValidationResults.Summary.Failed
            OverallPassed = ($ValidationResults.Summary.Failed -eq 0)
        }
        Tests = @{
            ProductionEmails = @{
                Passed = $ValidationResults.Tests.NoProductionEmails.Passed
                IssuesFound = $ValidationResults.Tests.NoProductionEmails.Issues.Count
                Issues = $ValidationResults.Tests.NoProductionEmails.Issues
            }
            PhoneNumbers = @{
                Passed = $ValidationResults.Tests.NoPhoneNumbers.Passed
                IssuesFound = $ValidationResults.Tests.NoPhoneNumbers.Issues.Count
                Issues = $ValidationResults.Tests.NoPhoneNumbers.Issues
            }
            Photos = @{
                Passed = $ValidationResults.Tests.NoPhotos.Passed
                IssuesFound = $ValidationResults.Tests.NoPhotos.Issues.Count
                Issues = $ValidationResults.Tests.NoPhotos.Issues
            }
        }
    }
    
    return $report
}

#endregion

#region Missing Relationships Report

<#
.SYNOPSIS
    Generates missing relationships report.
#>
function New-MissingRelationshipsReport {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$ValidationResults
    )
    
    Write-Log "Generating missing relationships report..." -Level Information
    
    $report = @{
        Title = "Missing Relationships Report"
        Timestamp = Get-Date -Format "o"
        Summary = @{
            InvalidManagers = if ($ValidationResults.Tests.ManagerRelationships.Issues) { 
                $ValidationResults.Tests.ManagerRelationships.Issues.Count 
            } else { 0 }
            InvalidGroupMembers = if ($ValidationResults.Tests.GroupMemberships.Issues) { 
                $ValidationResults.Tests.GroupMemberships.Issues.Count 
            } else { 0 }
            TotalIssues = 0
        }
        Details = @{
            Managers = @{
                Total = if ($ValidationResults.Tests.ManagerRelationships) { 
                    $ValidationResults.Tests.ManagerRelationships.Total 
                } else { 0 }
                Valid = if ($ValidationResults.Tests.ManagerRelationships) { 
                    $ValidationResults.Tests.ManagerRelationships.Valid 
                } else { 0 }
                Invalid = if ($ValidationResults.Tests.ManagerRelationships.Issues) { 
                    $ValidationResults.Tests.ManagerRelationships.Issues.Count 
                } else { 0 }
                Issues = if ($ValidationResults.Tests.ManagerRelationships.Issues) { 
                    $ValidationResults.Tests.ManagerRelationships.Issues 
                } else { @() }
            }
            GroupMembers = @{
                TotalGroups = if ($ValidationResults.Tests.GroupMemberships) { 
                    $ValidationResults.Tests.GroupMemberships.TotalGroups 
                } else { 0 }
                TotalMembers = if ($ValidationResults.Tests.GroupMemberships) { 
                    $ValidationResults.Tests.GroupMemberships.TotalMembers 
                } else { 0 }
                InvalidMembers = if ($ValidationResults.Tests.GroupMemberships) { 
                    $ValidationResults.Tests.GroupMemberships.InvalidMembers 
                } else { 0 }
                Issues = if ($ValidationResults.Tests.GroupMemberships.Issues) { 
                    $ValidationResults.Tests.GroupMemberships.Issues 
                } else { @() }
            }
        }
    }
    
    $report.Summary.TotalIssues = $report.Summary.InvalidManagers + $report.Summary.InvalidGroupMembers
    
    return $report
}

#endregion

#region Report Formatting

<#
.SYNOPSIS
    Formats a report as HTML.
#>
function ConvertTo-HtmlReport {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Report,
        
        [Parameter(Mandatory)]
        [string]$Title
    )
    
    $html = @"
<!DOCTYPE html>
<html>
<head>
    <meta charset="UTF-8">
    <title>$Title</title>
    <style>
        body { font-family: 'Segoe UI', Tahoma, Geneva, Verdana, sans-serif; margin: 20px; background-color: #f5f5f5; }
        .container { max-width: 1200px; margin: 0 auto; background-color: white; padding: 30px; border-radius: 8px; box-shadow: 0 2px 4px rgba(0,0,0,0.1); }
        h1 { color: #2c3e50; border-bottom: 3px solid #3498db; padding-bottom: 10px; }
        h2 { color: #34495e; margin-top: 30px; border-bottom: 1px solid #bdc3c7; padding-bottom: 5px; }
        h3 { color: #7f8c8d; }
        table { width: 100%; border-collapse: collapse; margin: 20px 0; }
        th { background-color: #3498db; color: white; padding: 12px; text-align: left; }
        td { padding: 10px; border-bottom: 1px solid #ecf0f1; }
        tr:hover { background-color: #f8f9fa; }
        .metric { display: inline-block; margin: 10px 20px 10px 0; padding: 15px; background-color: #ecf0f1; border-radius: 5px; min-width: 150px; }
        .metric-label { font-size: 0.9em; color: #7f8c8d; }
        .metric-value { font-size: 1.8em; font-weight: bold; color: #2c3e50; }
        .success { color: #27ae60; }
        .warning { color: #f39c12; }
        .error { color: #e74c3c; }
        .badge { padding: 4px 8px; border-radius: 3px; font-size: 0.85em; font-weight: bold; }
        .badge-success { background-color: #d4edda; color: #155724; }
        .badge-warning { background-color: #fff3cd; color: #856404; }
        .badge-danger { background-color: #f8d7da; color: #721c24; }
        .timestamp { color: #95a5a6; font-size: 0.9em; }
    </style>
</head>
<body>
    <div class="container">
        <h1>$Title</h1>
        <p class="timestamp">Generated: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')</p>
"@
    
    # Convert report object to HTML sections
    $html += "<h2>Summary</h2>"
    
    if ($Report.Summary) {
        $html += "<div style='margin: 20px 0;'>"
        foreach ($key in $Report.Summary.Keys) {
            $value = $Report.Summary[$key]
            $html += "<div class='metric'><div class='metric-label'>$key</div><div class='metric-value'>$value</div></div>"
        }
        $html += "</div>"
    }
    
    # Add details sections
    foreach ($section in $Report.Keys) {
        if ($section -notin @('Title', 'Timestamp', 'Summary')) {
            $html += "<h2>$section</h2>"
            $html += "<pre>" + ($Report[$section] | ConvertTo-Json -Depth 5 | Out-String) + "</pre>"
        }
    }
    
    $html += @"
    </div>
</body>
</html>
"@
    
    return $html
}

<#
.SYNOPSIS
    Formats a report as Markdown.
#>
function ConvertTo-MarkdownReport {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Report,
        
        [Parameter(Mandatory)]
        [string]$Title
    )
    
    $md = "# $Title`n`n"
    $md += "_Generated: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')_`n`n"
    
    # Summary section
    if ($Report.Summary) {
        $md += "## Summary`n`n"
        foreach ($key in $Report.Summary.Keys) {
            $value = $Report.Summary[$key]
            $md += "- **$key**: $value`n"
        }
        $md += "`n"
    }
    
    # Other sections
    foreach ($section in $Report.Keys) {
        if ($section -notin @('Title', 'Timestamp', 'Summary')) {
            $md += "## $section`n`n"
            $md += "``````json`n"
            $md += ($Report[$section] | ConvertTo-Json -Depth 5)
            $md += "`n```````n`n"
        }
    }
    
    return $md
}

#endregion

#region Full Report Generation

<#
.SYNOPSIS
    Generates a complete report bundle for a run.
#>
function New-ReportBundle {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$RunId,
        
        [string]$OutputPath = "data/reports",
        
        [string[]]$Formats = @('HTML', 'Markdown', 'JSON'),
        
        [string]$DataPath = "data"
    )
    
    Write-Log "=== Generating Report Bundle for Run ID: $RunId ===" -Level Information
    
    # Load artifacts
    $artifacts = Get-RunArtifacts -RunId $RunId -DataPath $DataPath
    
    # Create output directory
    $runReportPath = Join-Path $OutputPath $RunId
    Ensure-Directory -Path $runReportPath
    
    $reports = @{}
    
    # Generate individual reports
    if ($artifacts.ExportData) {
        $reports['ExportSummary'] = New-ExportSummaryReport -ExportData $artifacts.ExportData
    }
    
    if ($artifacts.ImportResults) {
        $reports['ImportSummary'] = New-ImportSummaryReport -ImportResults $artifacts.ImportResults
    }
    
    if ($artifacts.ExportData -and $artifacts.SanitizedData) {
        $reports['Reconciliation'] = New-ReconciliationReport -ExportData $artifacts.ExportData -SanitizedData $artifacts.SanitizedData -ImportResults $artifacts.ImportResults
    }
    
    if ($artifacts.ValidationResults) {
        $reports['DataHygiene'] = New-DataHygieneReport -ValidationResults $artifacts.ValidationResults
        $reports['MissingRelationships'] = New-MissingRelationshipsReport -ValidationResults $artifacts.ValidationResults
    }
    
    # Export in requested formats
    foreach ($reportName in $reports.Keys) {
        $report = $reports[$reportName]
        
        foreach ($format in $Formats) {
            switch ($format) {
                'HTML' {
                    $htmlContent = ConvertTo-HtmlReport -Report $report -Title $report.Title
                    $htmlPath = Join-Path $runReportPath "$reportName.html"
                    $htmlContent | Set-Content -Path $htmlPath -Encoding UTF8
                    Write-Log "Generated HTML report: $htmlPath" -Level Information
                }
                'Markdown' {
                    $mdContent = ConvertTo-MarkdownReport -Report $report -Title $report.Title
                    $mdPath = Join-Path $runReportPath "$reportName.md"
                    $mdContent | Set-Content -Path $mdPath -Encoding UTF8
                    Write-Log "Generated Markdown report: $mdPath" -Level Information
                }
                'JSON' {
                    $jsonPath = Join-Path $runReportPath "$reportName.json"
                    Export-JsonData -Data $report -OutputPath $jsonPath
                }
                'CSV' {
                    # CSV export for tabular data only
                    if ($report.Summary) {
                        $csvData = $report.Summary.GetEnumerator() | ForEach-Object {
                            [PSCustomObject]@{ Metric = $_.Key; Value = $_.Value }
                        }
                        $csvPath = Join-Path $runReportPath "$reportName-Summary.csv"
                        Export-CsvData -Data $csvData -OutputPath $csvPath
                    }
                }
            }
        }
    }
    
    # Create index.html
    $indexHtml = @"
<!DOCTYPE html>
<html>
<head>
    <meta charset="UTF-8">
    <title>AD Clone Report - Run $RunId</title>
    <style>
        body { font-family: 'Segoe UI', Tahoma, Geneva, Verdana, sans-serif; margin: 20px; background-color: #f5f5f5; }
        .container { max-width: 900px; margin: 0 auto; background-color: white; padding: 30px; border-radius: 8px; box-shadow: 0 2px 4px rgba(0,0,0,0.1); }
        h1 { color: #2c3e50; }
        .report-list { list-style: none; padding: 0; }
        .report-list li { margin: 15px 0; }
        .report-list a { display: block; padding: 15px; background-color: #3498db; color: white; text-decoration: none; border-radius: 5px; transition: background-color 0.3s; }
        .report-list a:hover { background-color: #2980b9; }
    </style>
</head>
<body>
    <div class="container">
        <h1>AD Sanitized Clone Reports</h1>
        <p><strong>Run ID:</strong> $RunId</p>
        <p><strong>Generated:</strong> $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')</p>
        <h2>Available Reports</h2>
        <ul class="report-list">
"@
    
    foreach ($reportName in $reports.Keys) {
        $indexHtml += "            <li><a href='$reportName.html'>$reportName</a></li>`n"
    }
    
    $indexHtml += @"
        </ul>
    </div>
</body>
</html>
"@
    
    $indexPath = Join-Path $runReportPath "index.html"
    $indexHtml | Set-Content -Path $indexPath -Encoding UTF8
    Write-Log "Generated index: $indexPath" -Level Information
    
    # Create run manifest
    $manifest = @{
        RunId = $RunId
        GeneratedDate = Get-Date -Format "o"
        Reports = @($reports.Keys)
        Formats = $Formats
        ReportsPath = $runReportPath
    }
    
    $manifestPath = Join-Path $runReportPath "run-manifest.json"
    Export-JsonData -Data $manifest -OutputPath $manifestPath
    
    Write-Log "=== Report Bundle Complete ===" -Level Information
    Write-Log "Reports available at: $runReportPath" -Level Information
    
    return @{
        ReportsPath = $runReportPath
        Reports = $reports
        Manifest = $manifest
    }
}

#endregion

# Export module members
Export-ModuleMember -Function @(
    'Get-RunArtifacts',
    'New-ExportSummaryReport',
    'New-ImportSummaryReport',
    'New-ReconciliationReport',
    'New-DataHygieneReport',
    'New-MissingRelationshipsReport',
    'ConvertTo-HtmlReport',
    'ConvertTo-MarkdownReport',
    'New-ReportBundle'
)
