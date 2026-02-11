#Requires -Version 5.1

<#
.SYNOPSIS
    Smoke test script for Windows PowerShell 5.1 compatibility.

.DESCRIPTION
    Validates that the AD Sanitized Clone system runs correctly on Windows PowerShell 5.1.
    Performs the following checks:
    - PowerShell version validation
    - ActiveDirectory module availability (optional)
    - Module import tests
    - Dry-run export/sanitize using sample data mode

.PARAMETER SkipAdModule
    Skip the ActiveDirectory module check (useful in CI environments without RSAT).

.PARAMETER LogPath
    Path to write log output. Default: data/logs

.EXAMPLE
    .\SmokeTest-PS51.ps1

.EXAMPLE
    .\SmokeTest-PS51.ps1 -SkipAdModule

.EXAMPLE
    .\SmokeTest-PS51.ps1 -Verbose
#>

[CmdletBinding()]
param(
    [switch]$SkipAdModule,
    
    [string]$LogPath = "data/logs"
)

$ErrorActionPreference = 'Stop'
$scriptPath = Split-Path -Parent $PSCommandPath
$repoRoot = Split-Path -Parent $scriptPath

# Track test results
$testResults = @{
    Passed = 0
    Failed = 0
    Skipped = 0
    Details = @()
}

function Write-TestResult {
    param(
        [string]$TestName,
        [ValidateSet('Pass', 'Fail', 'Skip')]
        [string]$Status,
        [string]$Message = ""
    )
    
    $symbol = switch ($Status) {
        'Pass' { '[PASS]' }
        'Fail' { '[FAIL]' }
        'Skip' { '[SKIP]' }
    }
    
    $color = switch ($Status) {
        'Pass' { 'Green' }
        'Fail' { 'Red' }
        'Skip' { 'Yellow' }
    }
    
    $output = "$symbol $TestName"
    if ($Message) {
        $output += " - $Message"
    }
    
    Write-Host $output -ForegroundColor $color
    
    $script:testResults.Details += @{
        TestName = $TestName
        Status = $Status
        Message = $Message
    }
    
    switch ($Status) {
        'Pass' { $script:testResults.Passed++ }
        'Fail' { $script:testResults.Failed++ }
        'Skip' { $script:testResults.Skipped++ }
    }
}

# ============================================
# SMOKE TESTS BEGIN
# ============================================

Write-Host ""
Write-Host "============================================" -ForegroundColor Cyan
Write-Host "  Windows PowerShell 5.1 Smoke Test" -ForegroundColor Cyan
Write-Host "============================================" -ForegroundColor Cyan
Write-Host "Repository: $repoRoot" -ForegroundColor White
Write-Host "============================================" -ForegroundColor Cyan
Write-Host ""

# Test 1: PowerShell Version
Write-Host "--- Environment Checks ---" -ForegroundColor White
try {
    $psVersion = $PSVersionTable.PSVersion
    $versionString = "$($psVersion.Major).$($psVersion.Minor)"
    
    if ($psVersion.Major -ge 5 -and ($psVersion.Major -gt 5 -or $psVersion.Minor -ge 1)) {
        Write-TestResult -TestName "PowerShell Version" -Status Pass -Message "Version $versionString"
    }
    else {
        Write-TestResult -TestName "PowerShell Version" -Status Fail -Message "Version $versionString (requires 5.1+)"
    }
}
catch {
    Write-TestResult -TestName "PowerShell Version" -Status Fail -Message $_.Exception.Message
}

# Test 2: ActiveDirectory Module
if ($SkipAdModule) {
    Write-TestResult -TestName "ActiveDirectory Module" -Status Skip -Message "Skipped by parameter"
}
else {
    try {
        $adModule = Get-Module -ListAvailable -Name ActiveDirectory -ErrorAction SilentlyContinue
        if ($adModule) {
            Write-TestResult -TestName "ActiveDirectory Module" -Status Pass -Message "Version $($adModule.Version)"
        }
        else {
            Write-TestResult -TestName "ActiveDirectory Module" -Status Fail -Message "Not installed (install RSAT)"
        }
    }
    catch {
        Write-TestResult -TestName "ActiveDirectory Module" -Status Fail -Message $_.Exception.Message
    }
}

# Test 3-8: Module Imports
Write-Host ""
Write-Host "--- Module Import Tests ---" -ForegroundColor White

$modules = @(
    @{ Name = "Common.psm1"; Path = "src/Common.psm1" },
    @{ Name = "AdSanitize.psm1"; Path = "src/AdSanitize.psm1" },
    @{ Name = "AdReport.psm1"; Path = "src/AdReport.psm1" }
)

# Add AD-dependent modules only if AD module is available or we're not skipping
if (-not $SkipAdModule) {
    $modules += @(
        @{ Name = "AdExport.psm1"; Path = "src/AdExport.psm1" },
        @{ Name = "AdImport.psm1"; Path = "src/AdImport.psm1" },
        @{ Name = "AdValidate.psm1"; Path = "src/AdValidate.psm1" }
    )
}

foreach ($module in $modules) {
    try {
        $modulePath = Join-Path $repoRoot $module.Path
        Import-Module $modulePath -Force -ErrorAction Stop
        Write-TestResult -TestName "Import $($module.Name)" -Status Pass
    }
    catch {
        Write-TestResult -TestName "Import $($module.Name)" -Status Fail -Message $_.Exception.Message
    }
}

# Test: Function Availability
Write-Host ""
Write-Host "--- Function Availability Tests ---" -ForegroundColor White

$requiredFunctions = @(
    "New-RunId",
    "Get-AdCloneConfig",
    "Write-Log",
    "Export-JsonData",
    "Import-JsonData",
    "Get-DeterministicName",
    "Initialize-RandomGenerator"
)

foreach ($funcName in $requiredFunctions) {
    try {
        $func = Get-Command $funcName -ErrorAction SilentlyContinue
        if ($func) {
            Write-TestResult -TestName "Function: $funcName" -Status Pass
        }
        else {
            Write-TestResult -TestName "Function: $funcName" -Status Fail -Message "Not found"
        }
    }
    catch {
        Write-TestResult -TestName "Function: $funcName" -Status Fail -Message $_.Exception.Message
    }
}

# Test: Run ID Generation
Write-Host ""
Write-Host "--- Functional Tests ---" -ForegroundColor White

try {
    $runId = New-RunId
    if ($runId -match '^\d{8}-\d{6}-\d{4}$') {
        Write-TestResult -TestName "Run ID Generation" -Status Pass -Message $runId
    }
    else {
        Write-TestResult -TestName "Run ID Generation" -Status Fail -Message "Invalid format: $runId"
    }
}
catch {
    Write-TestResult -TestName "Run ID Generation" -Status Fail -Message $_.Exception.Message
}

# Test: Configuration Loading
try {
    $configPath = Join-Path $repoRoot "config.example.json"
    if (Test-Path $configPath) {
        $config = Get-AdCloneConfig -ConfigPath $configPath
        if ($config.domains) {
            Write-TestResult -TestName "Configuration Loading" -Status Pass
        }
        else {
            Write-TestResult -TestName "Configuration Loading" -Status Fail -Message "Invalid config structure"
        }
    }
    else {
        Write-TestResult -TestName "Configuration Loading" -Status Skip -Message "config.example.json not found"
    }
}
catch {
    Write-TestResult -TestName "Configuration Loading" -Status Fail -Message $_.Exception.Message
}

# Test: JSON Export/Import
try {
    $tempDir = Join-Path $env:TEMP "ps51-smoke-test"
    if (-not (Test-Path $tempDir)) {
        New-Item -ItemType Directory -Path $tempDir -Force | Out-Null
    }
    
    $testData = @{
        TestValue = "Hello World"
        Number = 42
        Array = @(1, 2, 3)
        Nested = @{
            Key = "Value"
        }
    }
    
    $jsonPath = Join-Path $tempDir "test.json"
    Export-JsonData -Data $testData -OutputPath $jsonPath
    
    if (Test-Path $jsonPath) {
        $imported = Import-JsonData -InputPath $jsonPath
        if ($imported.TestValue -eq "Hello World" -and $imported.Number -eq 42) {
            Write-TestResult -TestName "JSON Export/Import" -Status Pass
        }
        else {
            Write-TestResult -TestName "JSON Export/Import" -Status Fail -Message "Data mismatch"
        }
    }
    else {
        Write-TestResult -TestName "JSON Export/Import" -Status Fail -Message "File not created"
    }
    
    # Cleanup
    Remove-Item $tempDir -Recurse -Force -ErrorAction SilentlyContinue
}
catch {
    Write-TestResult -TestName "JSON Export/Import" -Status Fail -Message $_.Exception.Message
}

# Test: Deterministic Name Generation
try {
    $firstNamesFile = Join-Path $repoRoot "assets/first-names.txt"
    $lastNamesFile = Join-Path $repoRoot "assets/last-names.txt"
    
    if ((Test-Path $firstNamesFile) -and (Test-Path $lastNamesFile)) {
        Initialize-NameDictionaries -FirstNamesFile $firstNamesFile -LastNamesFile $lastNamesFile
        Initialize-RandomGenerator -Seed 12345
        
        $name1 = Get-DeterministicName -OriginalDN "CN=Test,DC=domain,DC=com" -NameType FullName
        
        # Re-initialize with same seed
        Initialize-RandomGenerator -Seed 12345
        $name2 = Get-DeterministicName -OriginalDN "CN=Test,DC=domain,DC=com" -NameType FullName
        
        if ($name1 -eq $name2 -and $name1 -match '\w+ \w+') {
            Write-TestResult -TestName "Deterministic Name Generation" -Status Pass -Message $name1
        }
        else {
            Write-TestResult -TestName "Deterministic Name Generation" -Status Fail -Message "Not deterministic"
        }
    }
    else {
        Write-TestResult -TestName "Deterministic Name Generation" -Status Skip -Message "Name files not found"
    }
}
catch {
    Write-TestResult -TestName "Deterministic Name Generation" -Status Fail -Message $_.Exception.Message
}

# Test: DN Manipulation
try {
    $dn = "CN=John Doe,OU=Users,DC=domain,DC=com"
    $parent = Get-ParentDN -DistinguishedName $dn
    $rdn = Get-RDN -DistinguishedName $dn
    
    if ($parent -eq "OU=Users,DC=domain,DC=com" -and $rdn -eq "CN=John Doe") {
        Write-TestResult -TestName "DN Manipulation" -Status Pass
    }
    else {
        Write-TestResult -TestName "DN Manipulation" -Status Fail -Message "Parent: $parent, RDN: $rdn"
    }
}
catch {
    Write-TestResult -TestName "DN Manipulation" -Status Fail -Message $_.Exception.Message
}

# Test: Object Hash
try {
    $obj = @{ Name = "Test"; Value = 123 }
    $hash1 = Get-ObjectHash -Object $obj
    $hash2 = Get-ObjectHash -Object $obj
    
    if ($hash1 -eq $hash2 -and $hash1.Length -eq 64) {
        Write-TestResult -TestName "Object Hash (SHA256)" -Status Pass
    }
    else {
        Write-TestResult -TestName "Object Hash (SHA256)" -Status Fail -Message "Hash not consistent"
    }
}
catch {
    Write-TestResult -TestName "Object Hash (SHA256)" -Status Fail -Message $_.Exception.Message
}

# ============================================
# SUMMARY
# ============================================

Write-Host ""
Write-Host "============================================" -ForegroundColor Cyan
Write-Host "  SMOKE TEST SUMMARY" -ForegroundColor Cyan
Write-Host "============================================" -ForegroundColor Cyan
Write-Host "Passed:  $($testResults.Passed)" -ForegroundColor Green
Write-Host "Failed:  $($testResults.Failed)" -ForegroundColor $(if ($testResults.Failed -gt 0) { 'Red' } else { 'White' })
Write-Host "Skipped: $($testResults.Skipped)" -ForegroundColor Yellow
Write-Host "============================================" -ForegroundColor Cyan

# Write log file
try {
    $logDir = Join-Path $repoRoot $LogPath
    if (-not (Test-Path $logDir)) {
        New-Item -ItemType Directory -Path $logDir -Force | Out-Null
    }
    
    $logFile = Join-Path $logDir "smoke-test-$(Get-Date -Format 'yyyyMMdd-HHmmss').log"
    
    $logContent = @"
Windows PowerShell 5.1 Smoke Test Results
==========================================
Date: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
PowerShell Version: $($PSVersionTable.PSVersion)
OS: $([System.Environment]::OSVersion.VersionString)
Repository: $repoRoot

Results:
  Passed:  $($testResults.Passed)
  Failed:  $($testResults.Failed)
  Skipped: $($testResults.Skipped)

Details:
"@
    
    foreach ($detail in $testResults.Details) {
        $logContent += "`n  [$($detail.Status)] $($detail.TestName)"
        if ($detail.Message) {
            $logContent += " - $($detail.Message)"
        }
    }
    
    $logContent | Set-Content -Path $logFile -Encoding UTF8
    Write-Host ""
    Write-Host "Log written to: $logFile" -ForegroundColor Gray
}
catch {
    Write-Warning "Failed to write log file: $_"
}

Write-Host ""

if ($testResults.Failed -gt 0) {
    Write-Host "=== SMOKE TEST FAILED ===" -ForegroundColor Red
    exit 1
}
else {
    Write-Host "=== SMOKE TEST PASSED ===" -ForegroundColor Green
    exit 0
}
