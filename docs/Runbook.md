# AD Sanitized Clone - Operations Runbook

This runbook provides step-by-step procedures for operating the AD Sanitized Clone system.

## Prerequisites Checklist

Before starting, ensure you have:

- [ ] Windows Server or Windows 10/11 with RSAT installed
- [ ] Windows PowerShell 5.1 or later (included with Windows)
- [ ] Active Directory PowerShell module
- [ ] Read access to source domain (PROD)
- [ ] Admin access to target domain (DEV)
- [ ] Sufficient disk space (estimate 100MB per 10,000 objects)
- [ ] Network connectivity to both domain controllers
- [ ] Configuration file prepared

## Configuration Setup

### 1. Copy and Edit Configuration

```powershell
cd /path/to/ad-sanitized-clone
Copy-Item config.example.json config.json
notepad config.json
```

### 2. Key Configuration Sections

Update these critical settings:

#### Source Domain
```json
"source": {
  "domain": "domain.com",
  "server": "dc01.domain.com",
  "baseDN": "DC=domain,DC=com"
}
```

#### Target Domain (DEV)
```json
"target": {
  "domain": "dev.domain.com",
  "server": "devdc01.dev.domain.com",
  "baseDN": "DC=dev,DC=domain,DC=com",
  "allowlist": ["dev.domain.com", "test.domain.com"]
}
```

#### Scope Control
```json
"scope": {
  "baseDNs": [
    "OU=Corp,DC=domain,DC=com"
  ],
  "includeObjectTypes": ["OU", "User", "Group"]
}
```

### 3. Validate Configuration

```powershell
# Test that config file is valid JSON
Get-Content config.json | ConvertFrom-Json
```

## Standard Operating Procedures

### Procedure 1: Full Clone (Recommended for First Run)

Use this for a complete clone with all safety checks.

```powershell
cd scripts

# Step 1: Test connectivity (dry run)
.\Run-All.ps1 -ConfigPath ..\config.json -TargetDomain "dev.domain.com" -DryRun

# Step 2: Review dry run output
# Verify object counts look reasonable

# Step 3: Execute full clone
.\Run-All.ps1 -ConfigPath ..\config.json -TargetDomain "dev.domain.com"

# Step 4: Review reports
# Open data/reports/<RunId>/index.html in browser

# Step 5: Verify in AD Users and Computers
# Connect to dev.domain.com and spot-check objects
```

**Expected Duration**: 
- Small (< 1,000 objects): 5-10 minutes
- Medium (1,000-10,000 objects): 15-30 minutes
- Large (> 10,000 objects): 1-2 hours

### Procedure 2: Incremental/Scoped Clone

Use this when you only need specific OUs or object types.

```powershell
# 1. Update config.json with narrow scope
# Example: Only clone OU=Engineering

# Edit scope section:
{
  "scope": {
    "baseDNs": ["OU=Engineering,OU=Corp,DC=domain,DC=com"],
    "includeObjectTypes": ["OU", "User", "Group"]
  }
}

# 2. Run export
.\Export-Prod.ps1 -ConfigPath ..\config.json

# 3. Check export counts
# Look at logs: data/logs/<RunId>/run.log

# 4. Continue with sanitize and import
$runId = "<RunId-from-export>"
.\Sanitize.ps1 -ConfigPath ..\config.json -RunId $runId
.\Import-Dev.ps1 -ConfigPath ..\config.json -RunId $runId -TargetDomain "dev.domain.com"
```

### Procedure 3: Re-clone (Update Existing DEV)

When DEV domain already has objects and you want to refresh:

```powershell
# Option A: Delete existing objects in DEV first (manual)
# Use AD Users and Computers to delete OUs you're re-cloning

# Option B: Let import skip existing objects
# Import script will skip objects that already exist

.\Run-All.ps1 -ConfigPath ..\config.json -TargetDomain "dev.domain.com"

# Objects with same samAccountName will be skipped
# Check import results for skipped count
```

### Procedure 4: Export Only (For Analysis)

Export PROD data for analysis without importing:

```powershell
.\Export-Prod.ps1 -ConfigPath ..\config.json

# Data will be in: data/export/<RunId>/export.json
# Open with: Get-Content data/export/<RunId>/export.json | ConvertFrom-Json

# Analyze counts:
$export = Get-Content data/export/<RunId>/export.json | ConvertFrom-Json
Write-Host "OUs: $($export.OUs.Count)"
Write-Host "Users: $($export.Users.Count)"
Write-Host "Groups: $($export.Groups.Count)"
```

## Monitoring and Verification

### During Execution

Monitor progress with these indicators:

1. **Console Output**: Live progress messages
2. **Log File**: `data/logs/<RunId>/run.log`
3. **Progress Bars**: Shown for batch operations

### After Completion

#### 1. Check Logs
```powershell
Get-Content data/logs/<RunId>/run.log -Tail 50
```

Look for:
- "COMPLETE" messages
- Error counts (should be 0)
- Object counts matching expectations

#### 2. Review Reports
```powershell
# Open in browser
start data/reports/<RunId>/index.html
```

Check these reports:
- **Export Summary**: Verify counts from PROD
- **Import Summary**: Check success rates (should be 100%)
- **Reconciliation**: Ensure counts match across pipeline
- **Data Hygiene**: Must show ZERO production PII
- **Missing Relationships**: Note any broken links

#### 3. Spot-Check in AD
```powershell
# Connect to DEV DC
$devServer = "devdc01.dev.domain.com"

# Check sample user
Get-ADUser -Server $devServer -Filter "samAccountName -eq 'john.smith'" -Properties mail, userPrincipalName, manager

# Verify sanitization:
# - mail should be @dev.domain.com
# - displayName should be fake name
# - No production phone numbers
```

#### 4. Validate Structure
```powershell
.\Validate.ps1 -ConfigPath ..\config.json -RunId $runId -TargetDomain "dev.domain.com"

# Should show:
# - NoProductionEmails: PASS
# - NoPhoneNumbers: PASS
# - NoPhotos: PASS
# - OUHierarchy: PASS
# - ManagerRelationships: PASS
# - GroupMemberships: PASS
```

## Rollback Procedures

### If Import Fails Mid-Run

1. **Do NOT re-run immediately** - diagnose first
2. Check logs for specific error
3. Fix underlying issue (permissions, connectivity, etc.)
4. Safe to re-run import - it will skip already-created objects

### If Wrong Objects Imported

1. **Do NOT run against production to "fix" it**
2. Delete incorrect objects from DEV manually
3. Update scope in config.json
4. Re-run with corrected scope

### If Production Data Leaked

1. **Immediately** run validation:
   ```powershell
   .\Validate.ps1 -ConfigPath ..\config.json -RunId $runId -TargetDomain "dev.domain.com"
   ```
2. If production emails/phones found:
   ```powershell
   # Get list from validation report
   # Manually sanitize those specific objects in DEV
   ```
3. Investigate why sanitization failed
4. Fix issue and re-run sanitize step

## Maintenance Tasks

### Weekly

- [ ] Review logs for any warnings
- [ ] Check disk space in `data/` directory
- [ ] Verify DEV domain is healthy

### Monthly

- [ ] Clean old run data (keep last 3 runs):
  ```powershell
  # List runs
  Get-ChildItem data/export | Sort-Object LastWriteTime -Descending | Select-Object -Skip 3
  
  # Delete old runs (manual confirmation)
  Get-ChildItem data/export | Sort-Object LastWriteTime -Descending | Select-Object -Skip 3 | Remove-Item -Recurse -Confirm
  ```

- [ ] Review and update scope if PROD structure changed
- [ ] Test pipeline end-to-end with `-DryRun`

### Quarterly

- [ ] Review and update configuration
- [ ] Update fake name dictionaries if needed
- [ ] Review security: rotate credentials, audit access
- [ ] Update documentation for any process changes

## Troubleshooting Quick Reference

| Symptom | Likely Cause | Solution |
|---------|--------------|----------|
| "Cannot connect to DC" | Network/firewall | Check connectivity, DNS resolution |
| "Safety checks failed" | Domain not in allowlist | Update config.json allowlist |
| "Access denied" | Insufficient permissions | Verify credentials have required access |
| "User already exists" | Re-running import | Normal - objects are skipped |
| "Manager DN not found" | Out-of-scope dependency | Check scope config, consider PullIntoScope |
| "Production emails found" | Sanitization failed | Check sanitization rules, re-run sanitize |

See [Troubleshooting.md](Troubleshooting.md) for detailed solutions.

## Emergency Contacts

- **AD Team**: [Contact info]
- **IAM Team**: [Contact info]
- **Security Team**: [Contact info]

## Appendix: Command Reference

### Quick Commands

```powershell
# Generate a new Run ID
Import-Module ./src/Common.psm1
New-RunId

# Check what would be exported (dry run)
.\Export-Prod.ps1 -ConfigPath ..\config.json -DryRun

# Export with specific seed for reproducibility
.\Export-Prod.ps1 -ConfigPath ..\config.json -Seed 12345

# Import without confirmation (automation)
.\Import-Dev.ps1 -ConfigPath ..\config.json -RunId $runId -TargetDomain "dev.domain.com" -NoConfirm

# Generate reports in specific formats
.\Report.ps1 -RunId $runId -Formats HTML,JSON,CSV

# Run full pipeline skipping validation
.\Run-All.ps1 -ConfigPath ..\config.json -TargetDomain "dev.domain.com" -SkipValidation
```

---

**Document Version**: 1.0  
**Last Updated**: 2024-12-16  
**Owner**: IAM Engineering Team
