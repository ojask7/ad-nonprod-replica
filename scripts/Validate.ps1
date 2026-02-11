#Requires -Version 5.1
#Requires -Modules ActiveDirectory

<#
.SYNOPSIS
    Validates imported AD data for hygiene and integrity.

.DESCRIPTION
    Performs comprehensive validation checks on the target domain to ensure
    no production PII exists and all relationships are intact.

.PARAMETER ConfigPath
    Path to configuration JSON file.

.PARAMETER RunId
    Run ID for this validation run.

.PARAMETER TargetDomain
    Target domain to validate.

.PARAMETER OutputPath
    Path for validation results. Default: data/validation

.EXAMPLE
    .\Validate.ps1 -ConfigPath ..\config.example.json -RunId "20231201-120000-1234" -TargetDomain "dev.domain.com"
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$ConfigPath,
    
    [Parameter(Mandatory)]
    [string]$RunId,
    
    [Parameter(Mandatory)]
    [string]$TargetDomain,
    
    [string]$OutputPath = "data/validation"
)

# Import modules
$ErrorActionPreference = 'Stop'
$scriptPath = Split-Path -Parent $PSCommandPath
$modulePath = Join-Path (Split-Path -Parent $scriptPath) "src"

Import-Module (Join-Path $modulePath "Common.psm1") -Force
Import-Module (Join-Path $modulePath "AdValidate.psm1") -Force

try {
    Set-RunId -RunId $RunId
    
    Write-Host "`n============================================" -ForegroundColor Cyan
    Write-Host "  AD VALIDATION" -ForegroundColor Cyan
    Write-Host "============================================" -ForegroundColor Cyan
    Write-Host "Run ID: $RunId" -ForegroundColor White
    Write-Host "Target Domain: $TargetDomain" -ForegroundColor White
    Write-Host "============================================`n" -ForegroundColor Cyan
    
    # Initialize logging
    Initialize-Logging -RunId $RunId -LogDirectory "data/logs"
    
    # Load configuration
    Write-Log "Loading configuration from: $ConfigPath" -Level Information
    $config = Get-AdCloneConfig -ConfigPath $ConfigPath
    
    # Get target domain settings
    $targetServer = $config.domains.target.server
    $targetBaseDN = $config.domains.target.baseDN
    $productionDomain = $config.domains.source.domain
    
    Write-Log "Target Server: $targetServer" -Level Information
    Write-Log "Target Base DN: $targetBaseDN" -Level Information
    Write-Log "Production Domain (for hygiene check): $productionDomain" -Level Information
    
    # Test connectivity
    Write-Log "`nTesting connectivity to target DC..." -Level Information
    if (-not (Test-DomainController -Server $targetServer)) {
        throw "Cannot connect to target domain controller: $targetServer"
    }
    Write-Log "✓ Connected to target DC" -Level Information
    
    # Prepare credential (if needed)
    $credential = $null
    if ($config.domains.target.credential.method -eq 'Prompt') {
        $credential = Get-Credential -Message "Enter credentials for $TargetDomain"
    }
    
    # Perform validation
    Write-Log "`nStarting validation..." -Level Information
    $validationResults = Invoke-FullValidation `
        -Server $targetServer `
        -SearchBase $targetBaseDN `
        -ProductionDomain $productionDomain `
        -Credential $credential
    
    # Display results
    Write-Log "`n=== Validation Results ===" -Level Information
    Write-Log "Total Tests: $($validationResults.Summary.TotalTests)" -Level Information
    Write-Log "Passed: $($validationResults.Summary.Passed)" -Level Information
    Write-Log "Failed: $($validationResults.Summary.Failed)" -Level Information
    
    if ($validationResults.Summary.Failed -eq 0) {
        Write-Host "`n✓ ALL VALIDATION CHECKS PASSED" -ForegroundColor Green
    }
    else {
        Write-Host "`n✗ SOME VALIDATION CHECKS FAILED" -ForegroundColor Red
        
        # Show failed tests
        foreach ($testName in $validationResults.Tests.Keys) {
            $test = $validationResults.Tests[$testName]
            if (-not $test.Passed) {
                Write-Host "`n  Failed: $testName" -ForegroundColor Yellow
                if ($test.Issues) {
                    Write-Host "    Issues found: $($test.Issues.Count)" -ForegroundColor Yellow
                }
            }
        }
    }
    
    # Save validation results
    $runOutputPath = Join-Path $OutputPath $RunId
    Ensure-Directory -Path $runOutputPath
    
    $validationJsonPath = Join-Path $runOutputPath "validation-results.json"
    Export-JsonData -Data $validationResults -OutputPath $validationJsonPath
    
    # Save manifest
    $manifest = New-RunManifest -RunId $RunId -Operation "Validate" -Metadata @{
        TargetDomain = $TargetDomain
        TargetServer = $targetServer
        Summary = $validationResults.Summary
    }
    
    $manifestPath = Join-Path $runOutputPath "validation-manifest.json"
    Save-RunManifest -Manifest $manifest -OutputPath $manifestPath
    
    Write-Log "`nValidation results saved to: $runOutputPath" -Level Information
    
    Write-Host "`n============================================" -ForegroundColor Green
    Write-Host "  VALIDATION COMPLETE" -ForegroundColor Green
    Write-Host "============================================" -ForegroundColor Green
    Write-Host "Run ID: $RunId" -ForegroundColor White
    Write-Host "Output: $runOutputPath" -ForegroundColor White
    Write-Host "============================================`n" -ForegroundColor Green
    
    # Exit with error code if validation failed
    if ($validationResults.Summary.Failed -gt 0) {
        exit 1
    }
}
catch {
    Write-Log "Validation failed: $_" -Level Error
    Write-Host "`nValidation failed. Check logs for details." -ForegroundColor Red
    exit 1
}
