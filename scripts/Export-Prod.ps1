#Requires -Version 5.1
#Requires -Modules ActiveDirectory

<#
.SYNOPSIS
    Exports Active Directory objects from production domain.

.DESCRIPTION
    Exports OUs, Users, Groups, and Contacts from the source domain with
    scope control. Creates JSON and optional CSV exports.

.PARAMETER ConfigPath
    Path to configuration JSON file.

.PARAMETER RunId
    Optional Run ID. If not provided, one will be generated.

.PARAMETER OutputPath
    Base output path for exports. Default: data/export

.PARAMETER Seed
    Random seed for deterministic operations. Default: from config.

.PARAMETER DryRun
    Show what would be exported without actually exporting.

.EXAMPLE
    .\Export-Prod.ps1 -ConfigPath ..\config.example.json

.EXAMPLE
    .\Export-Prod.ps1 -ConfigPath ..\config.example.json -RunId "20231201-120000-1234" -Verbose
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$ConfigPath,
    
    [string]$RunId,
    
    [string]$OutputPath = "data/export",
    
    [int]$Seed = 0,
    
    [switch]$DryRun
)

# Import modules
$ErrorActionPreference = 'Stop'
$scriptPath = Split-Path -Parent $PSCommandPath
$modulePath = Join-Path (Split-Path -Parent $scriptPath) "src"

Import-Module (Join-Path $modulePath "Common.psm1") -Force
Import-Module (Join-Path $modulePath "AdExport.psm1") -Force

try {
    # Generate or set Run ID
    if (-not $RunId) {
        $RunId = New-RunId
    }
    Set-RunId -RunId $RunId
    
    Write-Host "`n============================================" -ForegroundColor Cyan
    Write-Host "  AD EXPORT - Production" -ForegroundColor Cyan
    Write-Host "============================================" -ForegroundColor Cyan
    Write-Host "Run ID: $RunId" -ForegroundColor White
    Write-Host "============================================`n" -ForegroundColor Cyan
    
    # Initialize logging
    Initialize-Logging -RunId $RunId -LogDirectory "data/logs"
    
    # Load configuration
    Write-Log "Loading configuration from: $ConfigPath" -Level Information
    $config = Get-AdCloneConfig -ConfigPath $ConfigPath
    
    # Validate configuration
    $requiredSections = @('domains.source', 'scope', 'attributes')
    if (-not (Test-ConfigurationValid -Config $config -RequiredSections $requiredSections)) {
        throw "Configuration validation failed"
    }
    
    # Get source domain settings
    $sourceDomain = $config.domains.source.domain
    $sourceServer = $config.domains.source.server
    $sourceBaseDN = $config.domains.source.baseDN
    
    Write-Log "Source Domain: $sourceDomain" -Level Information
    Write-Log "Source Server: $sourceServer" -Level Information
    Write-Log "Source Base DN: $sourceBaseDN" -Level Information
    
    # Test connectivity
    Write-Log "Testing connectivity to source DC..." -Level Information
    if (-not (Test-DomainController -Server $sourceServer)) {
        throw "Cannot connect to source domain controller: $sourceServer"
    }
    Write-Log "✓ Connected to source DC" -Level Information
    
    # Get scope settings
    $scopeBaseDNs = if ($config.scope.baseDNs) { $config.scope.baseDNs } else { @($sourceBaseDN) }
    $includeOUPatterns = if ($config.scope.includeOUPatterns) { $config.scope.includeOUPatterns } else { @('.*') }
    $excludeOUPatterns = if ($config.scope.excludeOUPatterns) { $config.scope.excludeOUPatterns } else { @() }
    $includeObjectTypes = if ($config.scope.includeObjectTypes) { $config.scope.includeObjectTypes } else { @('OU', 'User', 'Group') }
    
    Write-Log "`nScope Configuration:" -Level Information
    Write-Log "  Base DNs: $($scopeBaseDNs -join ', ')" -Level Information
    Write-Log "  Include Object Types: $($includeObjectTypes -join ', ')" -Level Information
    Write-Log "  Include OU Patterns: $($includeOUPatterns -join ', ')" -Level Information
    Write-Log "  Exclude OU Patterns: $($excludeOUPatterns -join ', ')" -Level Information
    
    if ($DryRun) {
        Write-Host "`n[DRY RUN MODE] - No data will be exported`n" -ForegroundColor Yellow
    }
    
    # Prepare credential (if needed)
    $credential = $null
    if ($config.domains.source.credential.method -eq 'Prompt') {
        $credential = Get-Credential -Message "Enter credentials for $sourceDomain"
    }
    
    # Export data
    $exportData = @{
        Metadata = @{
            RunId = $RunId
            ExportDate = Get-Date -Format "o"
            SourceDomain = $sourceDomain
            SourceServer = $sourceServer
            SourceBaseDN = $sourceBaseDN
            ScopeBaseDNs = $scopeBaseDNs
            IncludeObjectTypes = $includeObjectTypes
        }
    }
    
    # Export OUs
    if ('OU' -in $includeObjectTypes) {
        $exportData.OUs = Export-ADOrganizationalUnits `
            -Server $sourceServer `
            -BaseDNs $scopeBaseDNs `
            -IncludeOUPatterns $includeOUPatterns `
            -ExcludeOUPatterns $excludeOUPatterns `
            -Credential $credential
    }
    else {
        $exportData.OUs = @()
    }
    
    # Get list of in-scope OU DNs for filtering users/groups
    $inScopeOUDNs = $exportData.OUs | ForEach-Object { $_.DistinguishedName }
    
    # Export Users
    if ('User' -in $includeObjectTypes) {
        $exportData.Users = Export-ADUsers `
            -Server $sourceServer `
            -BaseDNs $scopeBaseDNs `
            -InScopeOUDNs $inScopeOUDNs `
            -AttributesToExport $config.attributes.user.export `
            -IncludeByOU:($config.scope.users.includeByOU) `
            -IncludeByFilter $config.scope.users.includeByFilter `
            -ExcludeDisabled:($config.scope.users.excludeDisabled) `
            -ExcludeNamePatterns $config.scope.users.excludeByNamePatterns `
            -Credential $credential
        
        # Export manager relationships
        $exportData.ManagerRelationships = Export-ManagerRelationships -Users $exportData.Users
        
        # Resolve manager dependencies
        if ($config.scope.dependencies.managerOutOfScope) {
            $managerResolution = Resolve-ManagerDependencies `
                -Users $exportData.Users `
                -ManagerRelationships $exportData.ManagerRelationships `
                -Strategy $config.scope.dependencies.managerOutOfScope `
                -Server $sourceServer `
                -AttributesToExport $config.attributes.user.export `
                -Credential $credential
            
            $exportData.ManagerRelationships = $managerResolution.ModifiedRelationships
            if ($managerResolution.AdditionalUsers) {
                $exportData.Users += $managerResolution.AdditionalUsers
                Write-Log "Added $($managerResolution.AdditionalUsers.Count) users due to manager dependencies" -Level Information
            }
        }
    }
    else {
        $exportData.Users = @()
        $exportData.ManagerRelationships = @()
    }
    
    # Export Groups
    if ('Group' -in $includeObjectTypes) {
        $exportData.Groups = Export-ADGroups `
            -Server $sourceServer `
            -BaseDNs $scopeBaseDNs `
            -InScopeOUDNs $inScopeOUDNs `
            -AttributesToExport $config.attributes.group.export `
            -IncludeByOU:($config.scope.groups.includeByOU) `
            -IncludeNamePatterns $config.scope.groups.includeByNamePatterns `
            -ExcludeNamePatterns $config.scope.groups.excludeByNamePatterns `
            -Credential $credential
        
        # Export group memberships
        $exportData.GroupMemberships = Export-GroupMembership `
            -Groups $exportData.Groups `
            -Server $sourceServer `
            -Credential $credential
        
        # Resolve group member dependencies
        if ($config.scope.dependencies.groupMemberOutOfScope) {
            $memberResolution = Resolve-GroupMemberDependencies `
                -Users $exportData.Users `
                -Groups $exportData.Groups `
                -Memberships $exportData.GroupMemberships `
                -Strategy $config.scope.dependencies.groupMemberOutOfScope
            
            $exportData.GroupMemberships = $memberResolution.ModifiedMemberships
        }
    }
    else {
        $exportData.Groups = @()
        $exportData.GroupMemberships = @()
    }
    
    # Export Contacts
    if ('Contact' -in $includeObjectTypes) {
        $exportData.Contacts = Export-ADContacts `
            -Server $sourceServer `
            -BaseDNs $scopeBaseDNs `
            -AttributesToExport @('mail', 'displayName') `
            -Credential $credential
    }
    else {
        $exportData.Contacts = @()
    }
    
    # Summary
    Write-Log "`n=== Export Summary ===" -Level Information
    Write-Log "OUs: $($exportData.OUs.Count)" -Level Information
    Write-Log "Users: $($exportData.Users.Count)" -Level Information
    Write-Log "Groups: $($exportData.Groups.Count)" -Level Information
    Write-Log "Contacts: $($exportData.Contacts.Count)" -Level Information
    Write-Log "Manager Relationships: $($exportData.ManagerRelationships.Count)" -Level Information
    Write-Log "Group Memberships: $($exportData.GroupMemberships.Count)" -Level Information
    
    if (-not $DryRun) {
        # Save export data
        $runOutputPath = Join-Path $OutputPath $RunId
        Ensure-Directory -Path $runOutputPath
        
        $exportJsonPath = Join-Path $runOutputPath "export.json"
        Export-JsonData -Data $exportData -OutputPath $exportJsonPath
        
        # Save manifest
        $manifest = New-RunManifest -RunId $RunId -Operation "Export" -Metadata @{
            SourceDomain = $sourceDomain
            SourceServer = $sourceServer
            ObjectCounts = @{
                OUs = $exportData.OUs.Count
                Users = $exportData.Users.Count
                Groups = $exportData.Groups.Count
                Contacts = $exportData.Contacts.Count
            }
        }
        
        $manifestPath = Join-Path $runOutputPath "export-manifest.json"
        Save-RunManifest -Manifest $manifest -OutputPath $manifestPath
        
        Write-Log "`nExport artifacts saved to: $runOutputPath" -Level Information
        Write-Host "`n============================================" -ForegroundColor Green
        Write-Host "  EXPORT COMPLETE" -ForegroundColor Green
        Write-Host "============================================" -ForegroundColor Green
        Write-Host "Run ID: $RunId" -ForegroundColor White
        Write-Host "Output: $runOutputPath" -ForegroundColor White
        Write-Host "============================================`n" -ForegroundColor Green
    }
}
catch {
    Write-Log "Export failed: $_" -Level Error
    Write-Host "`nExport failed. Check logs for details." -ForegroundColor Red
    exit 1
}
