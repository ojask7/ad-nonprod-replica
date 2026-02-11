#Requires -Version 5.1
#Requires -Modules ActiveDirectory

<#
.SYNOPSIS
    Imports sanitized AD data into DEV domain.

.DESCRIPTION
    Imports OUs, Users, Groups, and relationships into the target DEV domain
    with strong safety guardrails. Requires explicit confirmation.

.PARAMETER ConfigPath
    Path to configuration JSON file.

.PARAMETER RunId
    Run ID of the sanitized data to import.

.PARAMETER SanitizedPath
    Path to sanitized data. Default: data/sanitized

.PARAMETER OutputPath
    Path for import results. Default: data/import

.PARAMETER TargetDomain
    Target domain name (must match allowlist).

.PARAMETER DryRun
    Show what would be imported without actually importing.

.PARAMETER NoConfirm
    Skip confirmation prompt (dangerous!).

.PARAMETER Force
    Force import even with safety warnings.

.EXAMPLE
    .\Import-Dev.ps1 -ConfigPath ..\config.example.json -RunId "20231201-120000-1234" -TargetDomain "dev.domain.com"

.EXAMPLE
    .\Import-Dev.ps1 -ConfigPath ..\config.example.json -RunId "20231201-120000-1234" -TargetDomain "dev.domain.com" -DryRun
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$ConfigPath,
    
    [Parameter(Mandatory)]
    [string]$RunId,
    
    [string]$SanitizedPath = "data/sanitized",
    
    [string]$OutputPath = "data/import",
    
    [Parameter(Mandatory)]
    [string]$TargetDomain,
    
    [switch]$DryRun,
    
    [switch]$NoConfirm,
    
    [switch]$Force
)

# Import modules
$ErrorActionPreference = 'Stop'
$scriptPath = Split-Path -Parent $PSCommandPath
$modulePath = Join-Path (Split-Path -Parent $scriptPath) "src"

Import-Module (Join-Path $modulePath "Common.psm1") -Force
Import-Module (Join-Path $modulePath "AdImport.psm1") -Force

try {
    Set-RunId -RunId $RunId
    
    Write-Host "`n============================================" -ForegroundColor Cyan
    Write-Host "  AD IMPORT - DEV Environment" -ForegroundColor Cyan
    Write-Host "============================================" -ForegroundColor Cyan
    Write-Host "Run ID: $RunId" -ForegroundColor White
    Write-Host "Target Domain: $TargetDomain" -ForegroundColor White
    if ($DryRun) {
        Write-Host "Mode: DRY RUN" -ForegroundColor Yellow
    }
    Write-Host "============================================`n" -ForegroundColor Cyan
    
    # Initialize logging
    Initialize-Logging -RunId $RunId -LogDirectory "data/logs"
    
    # Load configuration
    Write-Log "Loading configuration from: $ConfigPath" -Level Information
    $config = Get-AdCloneConfig -ConfigPath $ConfigPath
    
    # Get target domain settings
    $targetServer = $config.domains.target.server
    $targetBaseDN = $config.domains.target.baseDN
    $allowlist = $config.domains.target.allowlist
    
    Write-Log "Target Server: $targetServer" -Level Information
    Write-Log "Target Base DN: $targetBaseDN" -Level Information
    
    # SAFETY CHECKS
    Write-Log "`n=== PERFORMING SAFETY CHECKS ===" -Level Information
    
    if (-not (Test-ImportSafety -TargetDomain $TargetDomain -TargetServer $targetServer -Allowlist $allowlist -Force:$Force)) {
        throw "Safety checks failed. Import aborted."
    }
    
    # Load sanitized data
    $sanitizedJsonPath = Join-Path $SanitizedPath "$RunId/sanitized.json"
    if (-not (Test-Path $sanitizedJsonPath)) {
        throw "Sanitized data not found: $sanitizedJsonPath"
    }
    
    Write-Log "Loading sanitized data from: $sanitizedJsonPath" -Level Information
    $sanitizedData = Import-JsonData -InputPath $sanitizedJsonPath
    
    Write-Log "Loaded sanitized data:" -Level Information
    Write-Log "  OUs: $($sanitizedData.OUs.Count)" -Level Information
    Write-Log "  Users: $($sanitizedData.Users.Count)" -Level Information
    Write-Log "  Groups: $($sanitizedData.Groups.Count)" -Level Information
    Write-Log "  Manager Relationships: $($sanitizedData.ManagerRelationships.Count)" -Level Information
    Write-Log "  Group Memberships: $($sanitizedData.GroupMemberships.Count)" -Level Information
    
    # Confirmation prompt
    if (-not (Confirm-ImportOperation -TargetDomain $TargetDomain -ImportData $sanitizedData -NoConfirm:$NoConfirm)) {
        Write-Log "Import cancelled" -Level Warning
        exit 0
    }
    
    # Prepare credential (if needed)
    $credential = $null
    if ($config.domains.target.credential.method -eq 'Prompt') {
        $credential = Get-Credential -Message "Enter credentials for $TargetDomain"
    }
    
    # Import operations
    $importResults = @{
        Metadata = @{
            RunId = $RunId
            ImportDate = Get-Date -Format "o"
            TargetDomain = $TargetDomain
            TargetServer = $targetServer
            TargetBaseDN = $targetBaseDN
            DryRun = $DryRun.IsPresent
        }
    }
    
    # 1. Import OUs
    Write-Log "`n=== Importing OUs ===" -Level Information
    $importResults.OUs = Import-ADOrganizationalUnits `
        -OUs $sanitizedData.OUs `
        -Server $targetServer `
        -DryRun:$DryRun `
        -Credential $credential
    
    # Wait for replication if configured
    if ($config.import.waitForReplication -and -not $DryRun) {
        Write-Log "Waiting $($config.import.replicationWaitSeconds) seconds for replication..." -Level Information
        Start-Sleep -Seconds $config.import.replicationWaitSeconds
    }
    
    # 2. Import Users
    Write-Log "`n=== Importing Users ===" -Level Information
    $importResults.Users = Import-ADUsers `
        -Users $sanitizedData.Users `
        -Server $targetServer `
        -TargetBaseDN $targetBaseDN `
        -PasswordLength $config.sanitization.passwords.length `
        -DryRun:$DryRun `
        -Credential $credential
    
    # 3. Import Groups
    Write-Log "`n=== Importing Groups ===" -Level Information
    $importResults.Groups = Import-ADGroups `
        -Groups $sanitizedData.Groups `
        -Server $targetServer `
        -DryRun:$DryRun `
        -Credential $credential
    
    # Wait for replication
    if ($config.import.waitForReplication -and -not $DryRun) {
        Write-Log "Waiting $($config.import.replicationWaitSeconds) seconds for replication..." -Level Information
        Start-Sleep -Seconds $config.import.replicationWaitSeconds
    }
    
    # 4. Import Group Memberships
    Write-Log "`n=== Importing Group Memberships ===" -Level Information
    $importResults.Memberships = Import-GroupMemberships `
        -Memberships $sanitizedData.GroupMemberships `
        -Server $targetServer `
        -BatchSize $config.import.batchSize `
        -RetryAttempts $config.import.retryAttempts `
        -RetryDelaySeconds $config.import.retryDelaySeconds `
        -DryRun:$DryRun `
        -Credential $credential
    
    # 5. Import Manager Relationships
    Write-Log "`n=== Importing Manager Relationships ===" -Level Information
    $importResults.Managers = Import-ManagerRelationships `
        -ManagerRelationships $sanitizedData.ManagerRelationships `
        -Server $targetServer `
        -DryRun:$DryRun `
        -Credential $credential
    
    # Summary
    Write-Log "`n=== Import Summary ===" -Level Information
    Write-Log "OUs: $($importResults.OUs.Created) created, $($importResults.OUs.Skipped) skipped, $($importResults.OUs.Errors) errors" -Level Information
    Write-Log "Users: $($importResults.Users.Created) created, $($importResults.Users.Skipped) skipped, $($importResults.Users.Errors) errors" -Level Information
    Write-Log "Groups: $($importResults.Groups.Created) created, $($importResults.Groups.Skipped) skipped, $($importResults.Groups.Errors) errors" -Level Information
    Write-Log "Memberships: $($importResults.Memberships.Successful) successful, $($importResults.Memberships.Errors) errors" -Level Information
    Write-Log "Managers: $($importResults.Managers.Successful) successful, $($importResults.Managers.Errors) errors" -Level Information
    
    if (-not $DryRun) {
        # Save import results
        $runOutputPath = Join-Path $OutputPath $RunId
        Ensure-Directory -Path $runOutputPath
        
        $importJsonPath = Join-Path $runOutputPath "import-results.json"
        Export-JsonData -Data $importResults -OutputPath $importJsonPath
        
        # Save manifest
        $manifest = New-RunManifest -RunId $RunId -Operation "Import" -Metadata @{
            TargetDomain = $TargetDomain
            TargetServer = $targetServer
            Results = $importResults
        }
        
        $manifestPath = Join-Path $runOutputPath "import-manifest.json"
        Save-RunManifest -Manifest $manifest -OutputPath $manifestPath
        
        Write-Log "`nImport results saved to: $runOutputPath" -Level Information
    }
    
    Write-Host "`n============================================" -ForegroundColor Green
    Write-Host "  IMPORT COMPLETE" -ForegroundColor Green
    Write-Host "============================================" -ForegroundColor Green
    Write-Host "Run ID: $RunId" -ForegroundColor White
    if (-not $DryRun) {
        Write-Host "Output: $runOutputPath" -ForegroundColor White
    }
    Write-Host "============================================`n" -ForegroundColor Green
}
catch {
    Write-Log "Import failed: $_" -Level Error
    Write-Host "`nImport failed. Check logs for details." -ForegroundColor Red
    exit 1
}
