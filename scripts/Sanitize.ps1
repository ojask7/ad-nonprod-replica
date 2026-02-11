#Requires -Version 5.1

<#
.SYNOPSIS
    Sanitizes exported AD data by replacing PII with fake data.

.DESCRIPTION
    Takes exported AD data and sanitizes it by replacing names, emails, phone numbers,
    and other PII with deterministic fake data. Maintains referential integrity.

.PARAMETER ConfigPath
    Path to configuration JSON file.

.PARAMETER RunId
    Run ID of the export to sanitize.

.PARAMETER ExportPath
    Path to export data. Default: data/export

.PARAMETER OutputPath
    Path for sanitized output. Default: data/sanitized

.PARAMETER Seed
    Random seed for deterministic generation. If not provided, uses config value.

.EXAMPLE
    .\Sanitize.ps1 -ConfigPath ..\config.example.json -RunId "20231201-120000-1234"
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$ConfigPath,
    
    [Parameter(Mandatory)]
    [string]$RunId,
    
    [string]$ExportPath = "data/export",
    
    [string]$OutputPath = "data/sanitized",
    
    [int]$Seed = 0
)

# Import modules
$ErrorActionPreference = 'Stop'
$scriptPath = Split-Path -Parent $PSCommandPath
$modulePath = Join-Path (Split-Path -Parent $scriptPath) "src"

Import-Module (Join-Path $modulePath "Common.psm1") -Force
Import-Module (Join-Path $modulePath "AdSanitize.psm1") -Force

try {
    Set-RunId -RunId $RunId
    
    Write-Host "`n============================================" -ForegroundColor Cyan
    Write-Host "  AD SANITIZATION" -ForegroundColor Cyan
    Write-Host "============================================" -ForegroundColor Cyan
    Write-Host "Run ID: $RunId" -ForegroundColor White
    Write-Host "============================================`n" -ForegroundColor Cyan
    
    # Initialize logging
    Initialize-Logging -RunId $RunId -LogDirectory "data/logs"
    
    # Load configuration
    Write-Log "Loading configuration from: $ConfigPath" -Level Information
    $config = Get-AdCloneConfig -ConfigPath $ConfigPath
    
    # Override seed if provided
    if ($Seed -gt 0) {
        $config.sanitization.seed = $Seed
    }
    
    Write-Log "Using seed: $($config.sanitization.seed)" -Level Information
    
    # Load export data
    $exportJsonPath = Join-Path $ExportPath "$RunId/export.json"
    if (-not (Test-Path $exportJsonPath)) {
        throw "Export data not found: $exportJsonPath"
    }
    
    Write-Log "Loading export data from: $exportJsonPath" -Level Information
    $exportData = Import-JsonData -InputPath $exportJsonPath
    
    Write-Log "Loaded export data:" -Level Information
    Write-Log "  OUs: $($exportData.OUs.Count)" -Level Information
    Write-Log "  Users: $($exportData.Users.Count)" -Level Information
    Write-Log "  Groups: $($exportData.Groups.Count)" -Level Information
    
    # Perform sanitization
    Write-Log "`nStarting sanitization..." -Level Information
    $sanitizedData = Invoke-FullSanitization -ExportData $exportData -Config $config
    
    # Save sanitized data
    $runOutputPath = Join-Path $OutputPath $RunId
    Ensure-Directory -Path $runOutputPath
    
    $sanitizedJsonPath = Join-Path $runOutputPath "sanitized.json"
    Export-JsonData -Data $sanitizedData -OutputPath $sanitizedJsonPath
    
    # Save mappings separately for reference
    $mappingsPath = Join-Path $runOutputPath "mappings.json"
    Export-JsonData -Data $sanitizedData.Mappings -OutputPath $mappingsPath
    
    # Save manifest
    $manifest = New-RunManifest -RunId $RunId -Operation "Sanitize" -Metadata @{
        Seed = $config.sanitization.seed
        SourceBaseDN = $config.domains.source.baseDN
        TargetBaseDN = $config.domains.target.baseDN
        ObjectCounts = $sanitizedData.Metadata.Counts
    }
    
    $manifestPath = Join-Path $runOutputPath "sanitize-manifest.json"
    Save-RunManifest -Manifest $manifest -OutputPath $manifestPath
    
    Write-Log "`nSanitization artifacts saved to: $runOutputPath" -Level Information
    
    Write-Host "`n============================================" -ForegroundColor Green
    Write-Host "  SANITIZATION COMPLETE" -ForegroundColor Green
    Write-Host "============================================" -ForegroundColor Green
    Write-Host "Run ID: $RunId" -ForegroundColor White
    Write-Host "Output: $runOutputPath" -ForegroundColor White
    Write-Host "Seed: $($config.sanitization.seed)" -ForegroundColor White
    Write-Host "============================================`n" -ForegroundColor Green
}
catch {
    Write-Log "Sanitization failed: $_" -Level Error
    Write-Host "`nSanitization failed. Check logs for details." -ForegroundColor Red
    exit 1
}
