#Requires -Version 5.1
#Requires -Modules ActiveDirectory

<#
.SYNOPSIS
    Runs the complete AD clone pipeline: Export → Sanitize → Import → Validate → Report.

.DESCRIPTION
    Orchestrates the full pipeline with proper sequencing and error handling.
    Useful for automated runs or complete end-to-end testing.

.PARAMETER ConfigPath
    Path to configuration JSON file.

.PARAMETER TargetDomain
    Target domain for import (must match allowlist).

.PARAMETER RunId
    Optional Run ID. If not provided, one will be generated.

.PARAMETER Seed
    Random seed for deterministic operations.

.PARAMETER SkipExport
    Skip export step (use existing export data).

.PARAMETER SkipImport
    Skip import step (stop after sanitization).

.PARAMETER SkipValidation
    Skip validation step.

.PARAMETER SkipReporting
    Skip reporting step.

.PARAMETER DryRun
    Perform dry run (no actual import).

.PARAMETER NoConfirm
    Skip confirmation prompts (dangerous!).

.EXAMPLE
    .\Run-All.ps1 -ConfigPath ..\config.example.json -TargetDomain "dev.domain.com"

.EXAMPLE
    .\Run-All.ps1 -ConfigPath ..\config.example.json -TargetDomain "dev.domain.com" -DryRun
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$ConfigPath,
    
    [Parameter(Mandatory)]
    [string]$TargetDomain,
    
    [string]$RunId,
    
    [int]$Seed = 0,
    
    [switch]$SkipExport,
    
    [switch]$SkipImport,
    
    [switch]$SkipValidation,
    
    [switch]$SkipReporting,
    
    [switch]$DryRun,
    
    [switch]$NoConfirm
)

$ErrorActionPreference = 'Stop'
$scriptPath = Split-Path -Parent $PSCommandPath

# Import common module for logging
$modulePath = Join-Path (Split-Path -Parent $scriptPath) "src"
Import-Module (Join-Path $modulePath "Common.psm1") -Force

try {
    # Generate Run ID if not provided
    if (-not $RunId) {
        $RunId = New-RunId
    }
    
    Write-Host "`n============================================" -ForegroundColor Magenta
    Write-Host "  AD CLONE PIPELINE - FULL RUN" -ForegroundColor Magenta
    Write-Host "============================================" -ForegroundColor Magenta
    Write-Host "Run ID: $RunId" -ForegroundColor White
    Write-Host "Target Domain: $TargetDomain" -ForegroundColor White
    if ($DryRun) {
        Write-Host "Mode: DRY RUN" -ForegroundColor Yellow
    }
    Write-Host "============================================`n" -ForegroundColor Magenta
    
    $startTime = Get-Date
    $results = @{
        RunId = $RunId
        StartTime = $startTime
        Steps = @{}
    }
    
    # Step 1: Export
    if (-not $SkipExport) {
        Write-Host "`n### STEP 1: EXPORT ###`n" -ForegroundColor Cyan
        $exportParams = @{
            ConfigPath = $ConfigPath
            RunId = $RunId
        }
        if ($Seed -gt 0) { $exportParams['Seed'] = $Seed }
        if ($DryRun) { $exportParams['DryRun'] = $true }
        
        & "$scriptPath/Export-Prod.ps1" @exportParams
        
        if ($LASTEXITCODE -ne 0) {
            throw "Export step failed"
        }
        
        $results.Steps['Export'] = @{ Status = 'Success'; Time = Get-Date }
    }
    else {
        Write-Host "`n### STEP 1: EXPORT (SKIPPED) ###`n" -ForegroundColor Yellow
        $results.Steps['Export'] = @{ Status = 'Skipped'; Time = Get-Date }
    }
    
    # Step 2: Sanitize
    Write-Host "`n### STEP 2: SANITIZE ###`n" -ForegroundColor Cyan
    $sanitizeParams = @{
        ConfigPath = $ConfigPath
        RunId = $RunId
    }
    if ($Seed -gt 0) { $sanitizeParams['Seed'] = $Seed }
    
    & "$scriptPath/Sanitize.ps1" @sanitizeParams
    
    if ($LASTEXITCODE -ne 0) {
        throw "Sanitize step failed"
    }
    
    $results.Steps['Sanitize'] = @{ Status = 'Success'; Time = Get-Date }
    
    # Step 3: Import
    if (-not $SkipImport) {
        Write-Host "`n### STEP 3: IMPORT ###`n" -ForegroundColor Cyan
        $importParams = @{
            ConfigPath = $ConfigPath
            RunId = $RunId
            TargetDomain = $TargetDomain
        }
        if ($DryRun) { $importParams['DryRun'] = $true }
        if ($NoConfirm) { $importParams['NoConfirm'] = $true }
        
        & "$scriptPath/Import-Dev.ps1" @importParams
        
        if ($LASTEXITCODE -ne 0) {
            throw "Import step failed"
        }
        
        $results.Steps['Import'] = @{ Status = 'Success'; Time = Get-Date }
    }
    else {
        Write-Host "`n### STEP 3: IMPORT (SKIPPED) ###`n" -ForegroundColor Yellow
        $results.Steps['Import'] = @{ Status = 'Skipped'; Time = Get-Date }
    }
    
    # Step 4: Validate
    if (-not $SkipValidation -and -not $SkipImport -and -not $DryRun) {
        Write-Host "`n### STEP 4: VALIDATE ###`n" -ForegroundColor Cyan
        $validateParams = @{
            ConfigPath = $ConfigPath
            RunId = $RunId
            TargetDomain = $TargetDomain
        }
        
        & "$scriptPath/Validate.ps1" @validateParams
        
        # Note: Validation may exit with code 1 if issues found, but we continue
        $results.Steps['Validate'] = @{ 
            Status = if ($LASTEXITCODE -eq 0) { 'Success' } else { 'CompletedWithIssues' }
            Time = Get-Date 
        }
    }
    else {
        Write-Host "`n### STEP 4: VALIDATE (SKIPPED) ###`n" -ForegroundColor Yellow
        $results.Steps['Validate'] = @{ Status = 'Skipped'; Time = Get-Date }
    }
    
    # Step 5: Report
    if (-not $SkipReporting) {
        Write-Host "`n### STEP 5: REPORT ###`n" -ForegroundColor Cyan
        $reportParams = @{
            RunId = $RunId
        }
        
        & "$scriptPath/Report.ps1" @reportParams
        
        if ($LASTEXITCODE -ne 0) {
            Write-Host "Warning: Reporting step failed, but pipeline completed" -ForegroundColor Yellow
            $results.Steps['Report'] = @{ Status = 'Failed'; Time = Get-Date }
        }
        else {
            $results.Steps['Report'] = @{ Status = 'Success'; Time = Get-Date }
        }
    }
    else {
        Write-Host "`n### STEP 5: REPORT (SKIPPED) ###`n" -ForegroundColor Yellow
        $results.Steps['Report'] = @{ Status = 'Skipped'; Time = Get-Date }
    }
    
    # Final summary
    $endTime = Get-Date
    $duration = $endTime - $startTime
    
    Write-Host "`n============================================" -ForegroundColor Green
    Write-Host "  PIPELINE COMPLETE" -ForegroundColor Green
    Write-Host "============================================" -ForegroundColor Green
    Write-Host "Run ID: $RunId" -ForegroundColor White
    Write-Host "Duration: $($duration.ToString('hh\:mm\:ss'))" -ForegroundColor White
    Write-Host "`nStep Results:" -ForegroundColor White
    
    foreach ($step in $results.Steps.Keys) {
        $status = $results.Steps[$step].Status
        $color = switch ($status) {
            'Success' { 'Green' }
            'Skipped' { 'Yellow' }
            'CompletedWithIssues' { 'Yellow' }
            'Failed' { 'Red' }
            default { 'White' }
        }
        Write-Host "  $step : $status" -ForegroundColor $color
    }
    
    Write-Host "`nReports available at: data/reports/$RunId/index.html" -ForegroundColor White
    Write-Host "============================================`n" -ForegroundColor Green
}
catch {
    Write-Host "`n============================================" -ForegroundColor Red
    Write-Host "  PIPELINE FAILED" -ForegroundColor Red
    Write-Host "============================================" -ForegroundColor Red
    Write-Host "Error: $_" -ForegroundColor Red
    Write-Host "Check logs at: data/logs/$RunId/run.log" -ForegroundColor Red
    Write-Host "============================================`n" -ForegroundColor Red
    exit 1
}
