# Troubleshooting Guide

This guide helps diagnose and resolve common issues with the AD Sanitized Clone system.

## First-Time Setup: Unblocking Downloaded Files

If you downloaded this repository as a ZIP file from GitHub, Windows marks all files as "blocked" for security. You MUST unblock them before running:

```powershell
# Run this from the repository root directory (as Administrator)
Get-ChildItem -Path . -Recurse | Unblock-File

# Or unblock individual scripts
Unblock-File -Path .\scripts\Export-Prod.ps1
Unblock-File -Path .\scripts\Sanitize.ps1
Unblock-File -Path .\scripts\Import-Dev.ps1
# ... etc
```

**Symptoms of blocked files:**
- Security warning prompts when running scripts
- Parser errors like "The string is missing the terminator"
- Unexpected syntax errors in otherwise valid scripts

## General Troubleshooting Steps

1. **Check logs**: `data/logs/<RunId>/run.log`
2. **Review console output**: Look for error messages
3. **Verify configuration**: Use `Get-Content config.json | ConvertFrom-Json`
4. **Test connectivity**: Use `Test-DomainController` functions
5. **Check permissions**: Verify account has required access

## Common Issues

### Export Issues

#### Issue: "Cannot connect to DC"

**Symptoms:**
- Error message: "Cannot connect to domain controller"
- Network timeout

**Causes:**
- Network/firewall blocking LDAP ports (389, 636, 3268, 3269)
- DC name incorrect or not resolvable
- DC is offline

**Solutions:**
```powershell
# 1. Test DNS resolution
Resolve-DnsName dc01.domain.com

# 2. Test LDAP connectivity
Test-NetConnection -ComputerName dc01.domain.com -Port 389

# 3. Test with IP if DNS fails
Test-NetConnection -ComputerName 10.0.0.10 -Port 389

# 4. Verify DC is online
ping dc01.domain.com

# 5. Try alternate DC
# Update config.json with different server name
```

#### Issue: "Access denied" during export

**Symptoms:**
- Error: "Access is denied"
- Error: "Insufficient access rights"

**Causes:**
- Account lacks read permissions
- Protected objects (adminSDHolder, etc.)
- Credential not passed correctly

**Solutions:**
```powershell
# 1. Verify account can read AD
$cred = Get-Credential
Get-ADUser -Filter * -Server dc01.domain.com -Credential $cred -ResultSetSize 1

# 2. Check if running as correct user
whoami

# 3. Update credential method in config.json
"credential": {
  "method": "Prompt"  # Force credential prompt
}

# 4. Grant required permissions
# In AD, grant account:
# - Read all properties
# - List contents
# On specific OUs being exported
```

#### Issue: No objects exported (count is 0)

**Symptoms:**
- Export completes but counts are all 0
- Log shows "Exported 0 OUs/Users/Groups"

**Causes:**
- Scope too restrictive
- Base DNs incorrect
- OU patterns excluding everything

**Solutions:**
```powershell
# 1. Test with widest possible scope
# Set in config.json:
"baseDNs": ["DC=domain,DC=com"],
"includeOUPatterns": [".*"],
"excludeOUPatterns": [],
"includeObjectTypes": ["OU", "User", "Group"]

# 2. Verify base DNs exist
Get-ADOrganizationalUnit -Identity "OU=Corp,DC=domain,DC=com" -Server dc01.domain.com

# 3. Test OU pattern matching
$testDN = "OU=Engineering,OU=Corp,DC=domain,DC=com"
$testDN -match "OU=Corp,.*"  # Should be True

# 4. Run export in verbose mode
.\Export-Prod.ps1 -ConfigPath ..\config.json -Verbose
```

#### Issue: Expected users/groups missing

**Symptoms:**
- Some users or groups not in export
- Count lower than expected

**Causes:**
- Filtered by scope rules
- In excluded OU
- Disabled and excludeDisabled is true
- Matches exclude pattern

**Solutions:**
```powershell
# 1. Check if user exists and where
Get-ADUser -Filter "samAccountName -eq 'jdoe'" -Server dc01.domain.com -Properties distinguishedName

# 2. Test if DN matches scope
$userDN = "CN=John Doe,OU=Users,DC=domain,DC=com"
$userDN -match "OU=Excluded,.*"  # Should be False if you want it included

# 3. Check user status
Get-ADUser -Filter "samAccountName -eq 'jdoe'" -Properties Enabled
# If Enabled = False and excludeDisabled = true, user is filtered

# 4. Review export with scope in verbose mode
$export = Get-Content data/export/<RunId>/export.json | ConvertFrom-Json
$export.Users | Where-Object { $_.samAccountName -like "*doe*" }
```

### Sanitization Issues

#### Issue: "First names file not found"

**Symptoms:**
- Error: "First names file not found: assets/first-names.txt"

**Causes:**
- Name dictionary files missing
- Running from wrong directory
- Files not in expected location

**Solutions:**
```powershell
# 1. Check file exists
Test-Path assets/first-names.txt
Test-Path assets/last-names.txt

# 2. Run from repository root
cd /path/to/ad-sanitized-clone
.\scripts\Sanitize.ps1 -ConfigPath config.json -RunId $runId

# 3. Verify file paths in config
{
  "sanitization": {
    "names": {
      "firstNamesFile": "assets/first-names.txt",  # Relative to repo root
      "lastNamesFile": "assets/last-names.txt"
    }
  }
}

# 4. Create files if missing
New-Item -ItemType File -Path assets/first-names.txt
# Add names, one per line
```

#### Issue: "Export data not found"

**Symptoms:**
- Error during sanitize: "Export data not found"

**Causes:**
- Wrong RunId specified
- Export didn't complete
- Files deleted or moved

**Solutions:**
```powershell
# 1. List available exports
Get-ChildItem data/export

# 2. Verify export completed
Get-Content data/export/<RunId>/export-manifest.json | ConvertFrom-Json

# 3. Use correct RunId
# RunId from export step output

# 4. Re-run export if needed
.\Export-Prod.ps1 -ConfigPath ..\config.json
```

#### Issue: Sanitization produces same names for different users

**Symptoms:**
- Multiple users get same sanitized name
- Collisions in samAccountName

**Expected Behavior:**
This is **normal** - the collision handling appends numbers:
- First user: `john.smith`
- Second user: `john.smith1`
- Third user: `john.smith2`

If you want more unique names, add more entries to name dictionaries.

### Import Issues

#### Issue: "Safety checks failed"

**Symptoms:**
- Error: "Target domain not in allowlist"
- Error: "SAFETY CHECK FAILED"

**Causes:**
- Target domain not in allowlist
- Possible production domain detected
- Safety check preventing accidental damage

**Solutions:**
```powershell
# 1. Verify target domain is correct
# Should be: dev.domain.com, NOT domain.com

# 2. Add to allowlist in config.json
"target": {
  "domain": "dev.domain.com",
  "allowlist": ["dev.domain.com", "test.domain.com"]
}

# 3. If genuinely needed to override (DANGEROUS):
.\Import-Dev.ps1 -ConfigPath ..\config.json -RunId $runId -TargetDomain "dev.domain.com" -Force

# WARNING: -Force bypasses safety checks. Use only if you're absolutely certain.
```

#### Issue: "User already exists" errors (many)

**Symptoms:**
- Many "User already exists" messages
- High skipped count

**Causes:**
- Re-running import
- Objects already exist in target
- Previous import didn't complete

**Expected Behavior:**
This is **normal** when re-running import. Objects are skipped, not re-created.

**Solutions:**
```powershell
# If you want to re-import:
# 1. Delete existing objects from DEV first (manual)
# 2. Re-run import

# If skipped objects are wrong:
# 1. Check if they have correct samAccountName
Get-ADUser -Server devdc01.dev.domain.com -Filter "samAccountName -eq 'john.smith'"

# 2. If wrong attributes, delete and re-import
Remove-ADUser -Identity "john.smith" -Server devdc01.dev.domain.com -Confirm:$false
```

#### Issue: Import fails partway through

**Symptoms:**
- Import starts then errors
- Some objects created, some not
- Errors in specific object types

**Causes:**
- Permissions issue partway through
- Object name conflicts
- Parent OU doesn't exist
- Replication delay

**Solutions:**
```powershell
# 1. Check where it failed
Get-Content data/logs/<RunId>/run.log | Select-String "Error"

# 2. Verify objects that should exist
# If "parent OU not found" errors:
Get-ADOrganizationalUnit -Filter * -Server devdc01.dev.domain.com

# 3. Increase replication wait time in config.json
"import": {
  "waitForReplication": true,
  "replicationWaitSeconds": 30  # Increase from 10
}

# 4. Re-run import - will skip already-created objects
.\Import-Dev.ps1 -ConfigPath ..\config.json -RunId $runId -TargetDomain "dev.domain.com"
```

#### Issue: Group memberships fail to import

**Symptoms:**
- Groups created successfully
- Membership errors
- Empty groups

**Causes:**
- Members don't exist yet
- Replication delay
- Batch size too large
- Nested group issues

**Solutions:**
```powershell
# 1. Verify members exist
$groupMembers = Get-Content data/sanitized/<RunId>/sanitized.json | ConvertFrom-Json | Select -ExpandProperty GroupMemberships
$firstGroup = $groupMembers[0]
Get-ADObject -Filter "distinguishedName -eq '$($firstGroup.Members[0])'" -Server devdc01.dev.domain.com

# 2. Increase wait time between user and group membership import
# In config.json:
"import": {
  "replicationWaitSeconds": 30
}

# 3. Reduce batch size
"import": {
  "batchSize": 50  # Default is 100
}

# 4. Re-run import for memberships only
# (Requires custom scripting - or re-run full import)
```

### Validation Issues

#### Issue: "Production emails found"

**Symptoms:**
- Validation fails: "✗ Found N production email addresses"
- Data hygiene report shows production emails

**Causes:**
- Sanitization didn't replace emails
- ProxyAddresses not updated
- Group email addresses not sanitized

**Solutions:**
```powershell
# 1. Check which objects have production emails
$validation = Get-Content data/validation/<RunId>/validation-results.json | ConvertFrom-Json
$validation.Tests.NoProductionEmails.Issues

# 2. Verify sanitization ran
Get-Content data/sanitized/<RunId>/sanitized.json | ConvertFrom-Json | Select -ExpandProperty Users | Select -First 5 mail

# Should show @dev.domain.com, not @domain.com

# 3. If sanitization failed, re-run
.\Sanitize.ps1 -ConfigPath ..\config.json -RunId $runId

# 4. If objects were imported before sanitization (wrong!):
# Delete from DEV and re-import correctly
```

#### Issue: "Invalid manager/member DNs"

**Symptoms:**
- Validation fails: manager/member doesn't exist
- Missing relationships report shows issues

**Causes:**
- Out-of-scope dependencies
- Import failed for some objects
- DN mapping incorrect

**Solutions:**
```powershell
# 1. Check missing relationships report
$validation = Get-Content data/validation/<RunId>/validation-results.json | ConvertFrom-Json
$validation.Tests.ManagerRelationships.Issues

# 2. Verify manager/member exists
Get-ADUser -Filter "distinguishedName -eq '<manager DN>'" -Server devdc01.dev.domain.com

# 3. If managers/members are out of scope by design:
# This is expected - validation will flag them

# 4. If should be in scope:
# Review scope configuration
# Re-export with adjusted scope or dependency resolution
```

### Reporting Issues

#### Issue: "Artifacts not found"

**Symptoms:**
- Report generation fails
- "Export data not found" or similar

**Causes:**
- RunId doesn't exist
- Files deleted
- Files not in expected location

**Solutions:**
```powershell
# 1. Verify RunId
Get-ChildItem data/export
Get-ChildItem data/sanitized
Get-ChildItem data/import

# 2. Check which artifacts exist
Test-Path data/export/<RunId>/export.json
Test-Path data/sanitized/<RunId>/sanitized.json
Test-Path data/import/<RunId>/import-results.json
Test-Path data/validation/<RunId>/validation-results.json

# 3. Re-run missing steps
# If sanitized missing:
.\Sanitize.ps1 -ConfigPath ..\config.json -RunId $runId

# If import missing:
.\Import-Dev.ps1 -ConfigPath ..\config.json -RunId $runId -TargetDomain "dev.domain.com"
```

## Performance Issues

### Slow Export

**Causes:**
- Large number of objects
- Slow network to DC
- DC under load

**Solutions:**
```powershell
# 1. Export in smaller scopes
# Use baseDNs to split:
# Run 1: OU=Corp,DC=domain,DC=com
# Run 2: OU=Apps,DC=domain,DC=com

# 2. Use closer DC
# Update server in config.json

# 3. Run during off-hours
# Schedule via Task Scheduler

# 4. Exclude unnecessary object types
"includeObjectTypes": ["OU", "User"]  # Skip groups if not needed
```

### Slow Import

**Causes:**
- Batch size too small
- Replication waits too long
- Target DC under load

**Solutions:**
```powershell
# 1. Increase batch size
"import": {
  "batchSize": 200  # Default 100
}

# 2. Reduce replication wait if not needed
"import": {
  "waitForReplication": false
}

# 3. Reduce retry attempts
"import": {
  "retryAttempts": 1  # Default 3
}
```

## PowerShell Issues

### Issue: "Module not found"

**Symptoms:**
- Error: "The specified module 'ActiveDirectory' was not loaded"

**Solutions:**
```powershell
# 1. Install RSAT tools
# Windows 10/11:
Add-WindowsCapability -Online -Name Rsat.ActiveDirectory.DS-LDS.Tools~~~~0.0.1.0

# Windows Server:
Install-WindowsFeature RSAT-AD-PowerShell

# 2. Import manually
Import-Module ActiveDirectory

# 3. Verify module available
Get-Module -ListAvailable ActiveDirectory
```

### Issue: "PowerShell version too old"

**Symptoms:**
- Error: "The script cannot be run because it requires at least PowerShell version 5.1"
- Scripts won't run

**Solutions:**
```powershell
# 1. Check version
$PSVersionTable.PSVersion

# 2. Windows PowerShell 5.1 is included with Windows 10/11 and Windows Server 2016+
# If you see version < 5.1, you need to update Windows or install WMF 5.1

# 3. Run from Windows PowerShell (not PowerShell Core 6.x)
# Use the 'Windows PowerShell' application (powershell.exe)
cd /path/to/ad-sanitized-clone/scripts
.\Export-Prod.ps1 -ConfigPath ..\config.json

# Note: PowerShell 7 is NOT required - Windows PowerShell 5.1 works fine
```

### Installing Required Components for Windows PowerShell 5.1

```powershell
# 1. Install RSAT AD Tools (Windows 10/11)
Add-WindowsCapability -Online -Name Rsat.ActiveDirectory.DS-LDS.Tools~~~~0.0.1.0

# 1. Install RSAT AD Tools (Windows Server)
Install-WindowsFeature RSAT-AD-PowerShell

# 2. Install Pester 5 (for running tests)
Install-Module -Name Pester -MinimumVersion 5.0 -Force -SkipPublisherCheck

# 3. Verify everything is installed
$PSVersionTable.PSVersion                    # Should be 5.1.x or 7.x
Get-Module -ListAvailable ActiveDirectory    # Should show ActiveDirectory module
Get-Module -ListAvailable Pester             # Should show Pester 5.x
```

## Getting Help

### Enable Verbose Logging

```powershell
.\Export-Prod.ps1 -ConfigPath ..\config.json -Verbose
```

### Review Full Logs

```powershell
# View entire log
Get-Content data/logs/<RunId>/run.log

# View errors only
Get-Content data/logs/<RunId>/run.log | Select-String "ERROR"

# View warnings
Get-Content data/logs/<RunId>/run.log | Select-String "WARNING"

# View last 50 lines
Get-Content data/logs/<RunId>/run.log -Tail 50
```

### Collect Diagnostic Info

```powershell
# Create diagnostic bundle
$runId = "<RunId>"
$diagPath = "diagnostics-$runId"
New-Item -ItemType Directory -Path $diagPath

# Copy logs
Copy-Item data/logs/$runId/* $diagPath/

# Copy manifests
Copy-Item data/export/$runId/*-manifest.json $diagPath/ -ErrorAction SilentlyContinue
Copy-Item data/sanitized/$runId/*-manifest.json $diagPath/ -ErrorAction SilentlyContinue
Copy-Item data/import/$runId/*-manifest.json $diagPath/ -ErrorAction SilentlyContinue

# Export configuration (remove credentials first!)
Get-Content config.json | ConvertFrom-Json | ConvertTo-Json -Depth 10 | Set-Content $diagPath/config.json

# Compress
Compress-Archive -Path $diagPath -DestinationPath "diagnostics-$runId.zip"
```

### Still Stuck?

1. Check [FAQ](FAQ.md) for common questions
2. Review [Security](Security.md) for permission requirements
3. Check logs thoroughly
4. Contact IAM team with diagnostic bundle

---

**Document Version**: 1.0  
**Last Updated**: 2024-12-16
