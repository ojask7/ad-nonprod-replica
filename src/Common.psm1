#Requires -Version 5.1

<#
.SYNOPSIS
    Common utilities for AD Sanitized Clone operations.

.DESCRIPTION
    Provides shared functionality for logging, configuration management,
    run ID generation, and helper functions used across all modules.
#>

# Module-level variables
$script:CurrentRunId = $null
$script:LogPath = $null
$script:Config = $null

#region Run ID Management

<#
.SYNOPSIS
    Generates a new Run ID for tracking operations.
#>
function New-RunId {
    [CmdletBinding()]
    param()
    
    $timestamp = Get-Date -Format "yyyyMMdd-HHmmss"
    $random = Get-Random -Minimum 1000 -Maximum 9999
    $runId = "$timestamp-$random"
    
    Write-Verbose "Generated Run ID: $runId"
    return $runId
}

<#
.SYNOPSIS
    Sets the current Run ID for the session.
#>
function Set-RunId {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$RunId
    )
    
    $script:CurrentRunId = $RunId
    Write-Verbose "Set current Run ID to: $RunId"
}

<#
.SYNOPSIS
    Gets the current Run ID for the session.
#>
function Get-RunId {
    [CmdletBinding()]
    param()
    
    if (-not $script:CurrentRunId) {
        $script:CurrentRunId = New-RunId
    }
    
    return $script:CurrentRunId
}

#endregion

#region Configuration Management

<#
.SYNOPSIS
    Loads configuration from a JSON file.
#>
function Get-AdCloneConfig {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$ConfigPath
    )
    
    if (-not (Test-Path $ConfigPath)) {
        throw "Configuration file not found: $ConfigPath"
    }
    
    try {
        $config = Get-Content $ConfigPath -Raw | ConvertFrom-Json
        $script:Config = $config
        Write-Verbose "Loaded configuration from: $ConfigPath"
        return $config
    }
    catch {
        throw "Failed to load configuration: $_"
    }
}

<#
.SYNOPSIS
    Gets the current configuration.
#>
function Get-CurrentConfig {
    [CmdletBinding()]
    param()
    
    if (-not $script:Config) {
        throw "Configuration not loaded. Call Get-AdCloneConfig first."
    }
    
    return $script:Config
}

<#
.SYNOPSIS
    Validates required configuration sections.
#>
function Test-ConfigurationValid {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Config,
        
        [Parameter(Mandatory)]
        [string[]]$RequiredSections
    )
    
    $valid = $true
    $missing = @()
    
    foreach ($section in $RequiredSections) {
        $parts = $section -split '\.'
        $current = $Config
        $found = $true
        
        foreach ($part in $parts) {
            if ($null -eq $current.$part) {
                $found = $false
                break
            }
            $current = $current.$part
        }
        
        if (-not $found) {
            $missing += $section
            $valid = $false
        }
    }
    
    if (-not $valid) {
        Write-Error "Missing required configuration sections: $($missing -join ', ')"
    }
    
    return $valid
}

#endregion

#region Logging

<#
.SYNOPSIS
    Initializes logging for the current run.
#>
function Initialize-Logging {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$RunId,
        
        [string]$LogDirectory = "data/logs",
        
        [ValidateSet('Verbose', 'Information', 'Warning', 'Error')]
        [string]$LogLevel = 'Information'
    )
    
    # Create log directory
    $logDir = Join-Path $LogDirectory $RunId
    if (-not (Test-Path $logDir)) {
        New-Item -ItemType Directory -Path $logDir -Force | Out-Null
    }
    
    $logFile = Join-Path $logDir "run.log"
    $script:LogPath = $logFile
    
    Write-Log -Message "=== Run ID: $RunId ===" -Level Information
    Write-Log -Message "Logging initialized at $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')" -Level Information
    Write-Log -Message "Log level: $LogLevel" -Level Information
    
    return $logFile
}

<#
.SYNOPSIS
    Writes a log message to file and console.
#>
function Write-Log {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [string]$Message,
        
        [ValidateSet('Verbose', 'Information', 'Warning', 'Error')]
        [string]$Level = 'Information'
    )
    
    process {
        $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
        $logMessage = "[$timestamp] [$Level] $Message"
        
        # Write to console
        switch ($Level) {
            'Verbose' { Write-Verbose $Message }
            'Information' { Write-Host $logMessage -ForegroundColor Cyan }
            'Warning' { Write-Warning $Message }
            'Error' { Write-Error $Message }
        }
        
        # Write to file if logging is initialized
        if ($script:LogPath) {
            try {
                Add-Content -Path $script:LogPath -Value $logMessage -ErrorAction SilentlyContinue
            }
            catch {
                # Silently fail if we can't write to log
            }
        }
    }
}

#endregion

#region File System Helpers

<#
.SYNOPSIS
    Ensures a directory exists, creating it if necessary.
#>
function Ensure-Directory {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Path
    )
    
    if (-not (Test-Path $Path)) {
        New-Item -ItemType Directory -Path $Path -Force | Out-Null
        Write-Verbose "Created directory: $Path"
    }
    
    return $Path
}

<#
.SYNOPSIS
    Exports data to JSON file with proper formatting.
#>
function Export-JsonData {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Data,
        
        [Parameter(Mandatory)]
        [string]$OutputPath,
        
        [switch]$Compress
    )
    
    try {
        $directory = Split-Path $OutputPath -Parent
        if ($directory) {
            Ensure-Directory -Path $directory
        }
        
        $jsonParams = @{ Depth = 10 }

        if ($Compress) {
            $jsonParams['Compress'] = $true
        }

        # Windows PowerShell 5.1 doesn't support -Indent on ConvertTo-Json.
        # Keep pretty output by default, and only set -Indent when available.
        if (-not $Compress) {
            $convertToJson = Get-Command ConvertTo-Json -ErrorAction SilentlyContinue
            if ($convertToJson -and $convertToJson.Parameters.ContainsKey('Indent')) {
                $jsonParams['Indent'] = 2
            }
        }

        $json = $Data | ConvertTo-Json @jsonParams
        $json | Set-Content -Path $OutputPath -Encoding UTF8
        
        Write-Log "Exported data to: $OutputPath" -Level Information
    }
    catch {
        Write-Log "Failed to export JSON: $_" -Level Error
        throw
    }
}

<#
.SYNOPSIS
    Imports data from JSON file.
#>
function Import-JsonData {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$InputPath
    )
    
    if (-not (Test-Path $InputPath)) {
        throw "Input file not found: $InputPath"
    }
    
    try {
        $data = Get-Content $InputPath -Raw | ConvertFrom-Json
        Write-Log "Imported data from: $InputPath" -Level Information
        return $data
    }
    catch {
        Write-Log "Failed to import JSON: $_" -Level Error
        throw
    }
}

<#
.SYNOPSIS
    Exports data to CSV file.
#>
function Export-CsvData {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object[]]$Data,
        
        [Parameter(Mandatory)]
        [string]$OutputPath
    )
    
    try {
        $directory = Split-Path $OutputPath -Parent
        if ($directory) {
            Ensure-Directory -Path $directory
        }
        
        $Data | Export-Csv -Path $OutputPath -NoTypeInformation -Encoding UTF8
        Write-Log "Exported CSV to: $OutputPath" -Level Information
    }
    catch {
        Write-Log "Failed to export CSV: $_" -Level Error
        throw
    }
}

#endregion

#region Distinguished Name Helpers

<#
.SYNOPSIS
    Parses a Distinguished Name into components.
#>
function Get-DnComponents {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$DistinguishedName
    )
    
    $components = @()
    $parts = $DistinguishedName -split '(?<!\\),'
    
    foreach ($part in $parts) {
        if ($part -match '^([^=]+)=(.+)$') {
            $components += @{
                Type = $Matches[1]
                Value = $Matches[2]
            }
        }
    }
    
    return $components
}

<#
.SYNOPSIS
    Gets the parent DN of a Distinguished Name.
#>
function Get-ParentDN {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$DistinguishedName
    )
    
    $parts = $DistinguishedName -split '(?<!\\),', 2
    
    if ($parts.Count -gt 1) {
        return $parts[1]
    }
    
    return $null
}

<#
.SYNOPSIS
    Gets the RDN (Relative Distinguished Name) from a DN.
#>
function Get-RDN {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$DistinguishedName
    )
    
    $parts = $DistinguishedName -split '(?<!\\),', 2
    return $parts[0]
}

<#
.SYNOPSIS
    Replaces the domain portion of a DN.
#>
function Convert-DnDomain {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$DistinguishedName,
        
        [Parameter(Mandatory)]
        [string]$SourceBaseDN,
        
        [Parameter(Mandatory)]
        [string]$TargetBaseDN
    )
    
    if ($DistinguishedName -like "*,$SourceBaseDN") {
        return $DistinguishedName -replace [regex]::Escape($SourceBaseDN) + '$', $TargetBaseDN
    }
    
    return $DistinguishedName
}

#endregion

#region Run Manifest

<#
.SYNOPSIS
    Creates a run manifest with metadata about the operation.
#>
function New-RunManifest {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$RunId,
        
        [Parameter(Mandatory)]
        [ValidateSet('Export', 'Sanitize', 'Import', 'Validate', 'Report')]
        [string]$Operation,
        
        [hashtable]$Metadata = @{}
    )
    
    $manifest = [ordered]@{
        RunId = $RunId
        Operation = $Operation
        Timestamp = Get-Date -Format "o"
        User = $env:USERNAME
        Computer = $env:COMPUTERNAME
        PowerShellVersion = $PSVersionTable.PSVersion.ToString()
        Metadata = $Metadata
    }
    
    return $manifest
}

<#
.SYNOPSIS
    Saves a run manifest to file.
#>
function Save-RunManifest {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Manifest,
        
        [Parameter(Mandatory)]
        [string]$OutputPath
    )
    
    Export-JsonData -Data $Manifest -OutputPath $OutputPath
    Write-Log "Saved run manifest to: $OutputPath" -Level Information
}

#endregion

#region Hash and Checksum

<#
.SYNOPSIS
    Computes a hash of an object for comparison purposes.
#>
function Get-ObjectHash {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Object
    )
    
    $json = $Object | ConvertTo-Json -Depth 10 -Compress
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
    $hash = [System.Security.Cryptography.SHA256]::Create().ComputeHash($bytes)
    
    return [System.BitConverter]::ToString($hash) -replace '-', ''
}

#endregion

#region AD Connection Helpers

<#
.SYNOPSIS
    Tests connectivity to a domain controller.
#>
function Test-DomainController {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Server,
        
        [int]$Port = 389
    )
    
    try {
        $tcpClient = New-Object System.Net.Sockets.TcpClient
        $tcpClient.Connect($Server, $Port)
        $tcpClient.Close()
        return $true
    }
    catch {
        Write-Log "Cannot connect to DC $Server on port $Port" -Level Warning
        return $false
    }
}

<#
.SYNOPSIS
    Validates that the target domain is in the allowlist.
#>
function Test-TargetDomainAllowed {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$TargetDomain,
        
        [Parameter(Mandatory)]
        [string[]]$Allowlist
    )
    
    $allowed = $Allowlist -contains $TargetDomain
    
    if (-not $allowed) {
        Write-Log "Target domain '$TargetDomain' is NOT in allowlist: $($Allowlist -join ', ')" -Level Error
        Write-Log "This is a SAFETY CHECK to prevent accidental modification of production domains." -Level Error
    }
    else {
        Write-Log "Target domain '$TargetDomain' is in allowlist." -Level Information
    }
    
    return $allowed
}

#endregion

#region Progress Tracking

<#
.SYNOPSIS
    Writes a progress message with consistent formatting.
#>
function Write-Progress {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Activity,
        
        [string]$Status,
        
        [int]$PercentComplete = -1,
        
        [int]$Id = 0
    )
    
    $params = @{
        Activity = $Activity
        Id = $Id
    }
    
    if ($Status) {
        $params['Status'] = $Status
    }
    
    if ($PercentComplete -ge 0) {
        $params['PercentComplete'] = $PercentComplete
    }
    
    Microsoft.PowerShell.Utility\Write-Progress @params
}

#endregion

# Export functions
Export-ModuleMember -Function @(
    'New-RunId',
    'Set-RunId',
    'Get-RunId',
    'Get-AdCloneConfig',
    'Get-CurrentConfig',
    'Test-ConfigurationValid',
    'Initialize-Logging',
    'Write-Log',
    'Ensure-Directory',
    'Export-JsonData',
    'Import-JsonData',
    'Export-CsvData',
    'Get-DnComponents',
    'Get-ParentDN',
    'Get-RDN',
    'Convert-DnDomain',
    'New-RunManifest',
    'Save-RunManifest',
    'Get-ObjectHash',
    'Test-DomainController',
    'Test-TargetDomainAllowed',
    'Write-Progress'
)
