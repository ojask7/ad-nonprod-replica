#Requires -Version 5.1

<#
.SYNOPSIS
    Generates comprehensive reports for an AD clone run.

.DESCRIPTION
    Creates reconciliation reports in multiple formats (HTML, Markdown, JSON, CSV)
    comparing export, sanitization, and import results.

.PARAMETER RunId
    Run ID to generate reports for.

.PARAMETER DataPath
    Base path for data artifacts. Default: data

.PARAMETER OutputPath
    Path for report output. Default: data/reports

.PARAMETER Formats
    Report formats to generate. Default: HTML, Markdown, JSON

.EXAMPLE
    .\Report.ps1 -RunId "20231201-120000-1234"

.EXAMPLE
    .\Report.ps1 -RunId "20231201-120000-1234" -Formats HTML,JSON,CSV
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$RunId,
    
    [string]$DataPath = "data",
    
    [string]$OutputPath = "data/reports",
    
    [string[]]$Formats = @('HTML', 'Markdown', 'JSON')
)

# Import modules
$ErrorActionPreference = 'Stop'
$scriptPath = Split-Path -Parent $PSCommandPath
$modulePath = Join-Path (Split-Path -Parent $scriptPath) "src"

Import-Module (Join-Path $modulePath "Common.psm1") -Force
Import-Module (Join-Path $modulePath "AdReport.psm1") -Force

try {
    Set-RunId -RunId $RunId
    
    Write-Host "`n============================================" -ForegroundColor Cyan
    Write-Host "  AD CLONE REPORTING" -ForegroundColor Cyan
    Write-Host "============================================" -ForegroundColor Cyan
    Write-Host "Run ID: $RunId" -ForegroundColor White
    Write-Host "Formats: $($Formats -join ', ')" -ForegroundColor White
    Write-Host "============================================`n" -ForegroundColor Cyan
    
    # Initialize logging
    Initialize-Logging -RunId $RunId -LogDirectory "data/logs"
    
    # Generate report bundle
    Write-Log "Generating report bundle..." -Level Information
    $reportBundle = New-ReportBundle -RunId $RunId -OutputPath $OutputPath -Formats $Formats -DataPath $DataPath
    
    # Display summary
    Write-Log "`n=== Report Summary ===" -Level Information
    Write-Log "Reports Generated: $($reportBundle.Reports.Count)" -Level Information
    
    foreach ($reportName in $reportBundle.Reports.Keys) {
        Write-Log "  - $reportName" -Level Information
    }
    
    Write-Log "`nReports Location: $($reportBundle.ReportsPath)" -Level Information
    Write-Log "Index: $($reportBundle.ReportsPath)/index.html" -Level Information
    
    Write-Host "`n============================================" -ForegroundColor Green
    Write-Host "  REPORTING COMPLETE" -ForegroundColor Green
    Write-Host "============================================" -ForegroundColor Green
    Write-Host "Run ID: $RunId" -ForegroundColor White
    Write-Host "Output: $($reportBundle.ReportsPath)" -ForegroundColor White
    Write-Host "`nOpen index.html in a browser to view all reports." -ForegroundColor White
    Write-Host "============================================`n" -ForegroundColor Green
}
catch {
    Write-Log "Reporting failed: $_" -Level Error
    Write-Host "`nReporting failed. Check logs for details." -ForegroundColor Red
    exit 1
}
