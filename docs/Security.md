# Security Guide

This document covers security considerations, permission requirements, and best practices for the AD Sanitized Clone system.

## Security Model

### Design Principles

1. **Least Privilege**: Minimum permissions required for each operation
2. **Defense in Depth**: Multiple safety checks to prevent accidents
3. **Separation of Concerns**: Different credentials for source and target
4. **Audit Trail**: Comprehensive logging of all operations
5. **No Secrets in Transit**: Passwords never exported or transmitted

## Permission Requirements

### Source Domain (PROD) - Read-Only

The account used for export requires:

#### Minimum Permissions
- **Read** all properties on:
  - User objects
  - Group objects
  - OrganizationalUnit objects
  - (Optional) Contact objects
- **List Contents** on OUs being exported
- **Read** group membership

#### Recommended: Create Dedicated Service Account

```powershell
# In PROD domain (as Domain Admin)
New-ADUser -Name "SVC-ADClone-Export" `
           -SamAccountName "svc-adclone-export" `
           -Enabled $true `
           -PasswordNeverExpires $true `
           -AccountPassword (ConvertTo-SecureString "ComplexPassword123!" -AsPlainText -Force)

# Grant read permissions on target OUs
# Use Active Directory Users and Computers > Advanced Features
# Right-click OU > Properties > Security > Advanced > Add
# Principal: svc-adclone-export
# Type: Allow
# Applies to: This object and all descendant objects
# Permissions:
#   - Read all properties
#   - List contents
```

#### Verify Permissions

```powershell
# Test read access
$cred = Get-Credential -UserName "svc-adclone-export@domain.com"
Get-ADUser -Filter * -Server dc01.domain.com -Credential $cred -ResultSetSize 10

Get-ADGroup -Filter * -Server dc01.domain.com -Credential $cred -ResultSetSize 10

Get-ADOrganizationalUnit -Filter * -Server dc01.domain.com -Credential $cred -ResultSetSize 10
```

### Target Domain (DEV) - Full Write

The account used for import requires:

#### Minimum Permissions
- **Full Control** on:
  - OUs being created/managed
  - User objects
  - Group objects
- **Create** child objects (OUs, Users, Groups)
- **Modify** group membership

#### Recommended: Use Domain Admin (in DEV only!)

```powershell
# In DEV domain
# Add operator to Domain Admins (DEV is non-production)
Add-ADGroupMember -Identity "Domain Admins" -Members "operator-account" -Server devdc01.dev.domain.com
```

**Rationale**: DEV is non-production, so Domain Admin is acceptable for simplicity.

#### Alternative: Delegated Permissions (More Secure)

```powershell
# Create dedicated admin account for DEV management
New-ADUser -Name "SVC-ADClone-Import" `
           -SamAccountName "svc-adclone-import" `
           -Enabled $true `
           -Server devdc01.dev.domain.com

# Delegate permissions on target OUs
# Delegate Control Wizard:
# - Create, delete, and manage user accounts
# - Create, delete, and manage groups
# - Modify the membership of a group
# - Create and delete organizational units
```

## Credential Management

### Methods

#### 1. Current User (Recommended for Interactive Use)

```json
{
  "credential": {
    "method": "CurrentUser"
  }
}
```

**Pros**: No password storage, uses Windows authentication
**Cons**: Must run as privileged user

#### 2. Prompt (Recommended for Manual Runs)

```json
{
  "credential": {
    "method": "Prompt"
  }
}
```

**Pros**: No password storage, flexible
**Cons**: Requires interactive session

#### 3. Secure File (For Automation - Use with Caution)

```powershell
# Create secure credential file
$cred = Get-Credential
$cred | Export-Clixml -Path "C:\secure\adclone-cred.xml"

# Protect file
$acl = Get-Acl "C:\secure\adclone-cred.xml"
$acl.SetAccessRuleProtection($true, $false)
$acl.Access | ForEach-Object { $acl.RemoveAccessRule($_) }
$rule = New-Object System.Security.AccessControl.FileSystemAccessRule("DOMAIN\operator-account", "FullControl", "Allow")
$acl.AddAccessRule($rule)
Set-Acl "C:\secure\adclone-cred.xml" $acl
```

```json
{
  "credential": {
    "method": "SecureFile",
    "path": "C:\\secure\\adclone-cred.xml"
  }
}
```

**Pros**: Automation-friendly
**Cons**: Credentials stored on disk (encrypted, but still risk)

### Best Practices

1. **Never** commit credentials to git
2. **Never** share credential files
3. **Rotate** service account passwords quarterly
4. **Audit** service account usage regularly
5. **Use** separate accounts for source and target
6. **Limit** service account logon to specific servers

## Safety Guardrails

### 1. Domain Allowlist

Prevents accidental import to production domains.

```json
{
  "domains": {
    "target": {
      "allowlist": ["dev.domain.com", "test.domain.com"]
    }
  }
}
```

**How it works**:
- Import script checks target domain against allowlist
- Rejects import if not in allowlist
- `-Force` can override (use with extreme caution)

**Recommended allowlist**:
- Dev environments
- Test environments
- Lab environments
- **NOT production domains**

### 2. Confirmation Prompt

Requires explicit "YES" before import.

```powershell
============================================
  IMPORT CONFIRMATION REQUIRED
============================================
Target Domain: dev.domain.com
OUs to create: 150
Users to create: 5000
Groups to create: 300
============================================

Type 'YES' to proceed with import: 
```

**Bypass**: `-NoConfirm` flag (not recommended for manual runs)

### 3. Production Domain Detection

Heuristics to detect production domains:
- Domain contains "prod" or "production"
- Domain doesn't contain "dev" or "test"
- Configurable with `-Force` override

### 4. Dry Run Mode

Test operations without making changes.

```powershell
.\Import-Dev.ps1 -ConfigPath ..\config.json -RunId $runId -TargetDomain "dev.domain.com" -DryRun
```

**Use cases**:
- Testing new configurations
- Verifying scope settings
- Estimating import time
- Training new operators

### 5. No Password Export

**Critical**: Passwords and password hashes are NEVER exported from production.

**Implementation**:
- Export module explicitly excludes password attributes
- Import generates random passwords for all users
- Users must reset password on first logon to DEV

**Random Password Characteristics**:
- 24 characters (configurable)
- Mix of uppercase, lowercase, numbers, special characters
- Cryptographically random
- Unique per user

## Data Protection

### In Transit

1. **LDAP Traffic**: Use LDAPS (port 636) when possible
2. **File Transfer**: If moving between systems, use encrypted channels
3. **Network Isolation**: Run on trusted management networks

**Enable LDAPS** (optional):
```json
{
  "domains": {
    "source": {
      "server": "dc01.domain.com",
      "port": 636,
      "useLDAPS": true
    }
  }
}
```

### At Rest

1. **Export Data**: Contains PII before sanitization
2. **Sanitized Data**: Contains mapping to original identities
3. **Logs**: Contain metadata and object counts

**Protection measures**:

```powershell
# 1. Restrict data directory permissions
$acl = Get-Acl "data"
$acl.SetAccessRuleProtection($true, $false)
$acl.Access | ForEach-Object { $acl.RemoveAccessRule($_) }

# Add only authorized users
$rule1 = New-Object System.Security.AccessControl.FileSystemAccessRule("DOMAIN\IAM-Team", "FullControl", "ContainerInherit,ObjectInherit", "None", "Allow")
$rule2 = New-Object System.Security.AccessControl.FileSystemAccessRule("DOMAIN\operator-account", "FullControl", "ContainerInherit,ObjectInherit", "None", "Allow")

$acl.AddAccessRule($rule1)
$acl.AddAccessRule($rule2)
Set-Acl "data" $acl

# 2. Enable auditing
# Configure via Group Policy:
# Computer Configuration > Windows Settings > Security Settings > Local Policies > Audit Policy
# - Audit object access: Success, Failure
```

**Retention policy**:
- Keep run data for 30 days
- Keep logs for 90 days
- Archive important runs securely
- Securely delete old data:

```powershell
# Secure delete (Windows)
cipher /w:data\export\old-run-id

# Or use sdelete
sdelete -p 3 data\export\old-run-id
```

### Sanitization Seed

The random seed enables deterministic sanitization.

**Security implications**:
- Seed + mappings + dictionaries = reversible
- Treat seed as sensitive if reversibility is a concern
- Rotate seed periodically

**Recommendations**:
1. Use different seed for each environment (dev, test, staging)
2. Don't share seed publicly
3. Document seed securely (password manager, encrypted doc)
4. Consider if mappings should be retained (might not need them)

## Audit and Compliance

### Logging

All operations are logged:

```
[2024-12-16 14:30:00] [Information] Export started
[2024-12-16 14:30:05] [Information] Connected to DC: dc01.domain.com
[2024-12-16 14:30:10] [Information] Exported 5000 users
[2024-12-16 14:30:15] [Information] Export complete
```

**Log locations**:
- File: `data/logs/<RunId>/run.log`
- Console: Real-time output

**Log retention**: 90 days (configurable)

### Manifests

Each operation creates a manifest:

```json
{
  "RunId": "20231201-120000-1234",
  "Operation": "Export",
  "Timestamp": "2024-12-16T14:30:00Z",
  "User": "operator-account",
  "Computer": "MGMT-SERVER-01",
  "Metadata": {
    "SourceDomain": "domain.com",
    "ObjectCounts": {
      "Users": 5000,
      "Groups": 300
    }
  }
}
```

**Use cases**:
- Audit trail
- Compliance reporting
- Troubleshooting
- Capacity planning

### Reports

Generate compliance reports:

```powershell
# Data hygiene report verifies no PII
.\Report.ps1 -RunId $runId

# Check data hygiene section:
# - No production emails: PASS
# - No phone numbers: PASS
# - No photos: PASS
```

**Retain reports** for compliance purposes.

## Network Security

### Firewall Rules

**Management Server** (running scripts) needs:
- **Outbound** to PROD DC: TCP 389, 636, 3268, 3269 (LDAP/LDAPS)
- **Outbound** to DEV DC: TCP 389, 636, 3268, 3269, 88 (LDAP/LDAPS/Kerberos)

**Restrict**:
- Only authorized management servers should connect
- Use source IP restrictions on DCs
- Consider jump servers/bastion hosts

### Segmentation

Recommended network segmentation:

```
[PROD AD] <-- Read Only --> [Management Network] <-- Full Access --> [DEV AD]
                                     |
                                     v
                            [IAM Operator Workstation]
```

**Principles**:
1. Management network is separate from user networks
2. Operators connect to management network via VPN/jump host
3. Production and DEV domains are isolated from each other
4. No direct access from DEV to PROD (only via management network)

## Incident Response

### If Production Data Exposed

1. **Immediately** stop operations
2. Run validation to identify scope:
   ```powershell
   .\Validate.ps1 -ConfigPath ..\config.json -RunId $runId -TargetDomain "dev.domain.com"
   ```
3. Review data hygiene report for specific issues
4. Remediate:
   - If in DEV: Delete/sanitize affected objects
   - If exported files: Securely delete files
5. Investigate root cause
6. Document incident
7. Notify security/compliance team if required

### If Credentials Compromised

1. **Immediately** disable affected accounts:
   ```powershell
   Disable-ADAccount -Identity "svc-adclone-export" -Server dc01.domain.com
   Disable-ADAccount -Identity "svc-adclone-import" -Server devdc01.dev.domain.com
   ```
2. Reset passwords
3. Review logs for unauthorized usage
4. Rotate related credentials
5. Re-enable with new passwords

### If Wrong Domain Targeted

**Prevention**: Safety checks prevent this.

**If it happens** (extremely unlikely):
1. Stop operation immediately
2. Do NOT attempt to rollback (might cause more damage)
3. Assess what was created
4. Engage AD administrators
5. Document what occurred
6. Plan careful remediation

## Compliance Considerations

### GDPR / Privacy Regulations

**Export phase**:
- Contains real PII temporarily
- Ensure proper authorization
- Log access for audit

**Sanitized phase**:
- PII is anonymized
- Mappings are linkable (treat as PII)
- Or: Delete mappings if not needed

**DEV domain**:
- Should contain no real PII
- Validation confirms sanitization
- Still treat as sensitive (organization structure revealed)

### SOX / Compliance

- Document who can run exports
- Log all operations
- Retain audit trail
- Periodic access reviews
- Separation of duties (different accounts for PROD read vs DEV write)

## Security Checklist

Before each run:
- [ ] Using correct credentials
- [ ] Target domain is correct (dev/test)
- [ ] Safety checks enabled
- [ ] Running from authorized system
- [ ] Logs are being captured
- [ ] Network connectivity verified

After each run:
- [ ] Validation passed
- [ ] Data hygiene confirmed
- [ ] Reports generated
- [ ] Logs reviewed
- [ ] Manifests created
- [ ] Consider secure deletion of export files (if no longer needed)

Periodic reviews:
- [ ] Rotate service account passwords
- [ ] Review permissions (least privilege)
- [ ] Audit logs for anomalies
- [ ] Update allowlists
- [ ] Test incident response procedures
- [ ] Review and update documentation

---

**Document Version**: 1.0  
**Last Updated**: 2024-12-16  
**Classification**: Internal Use Only
