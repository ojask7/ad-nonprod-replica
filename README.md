# AD Sanitized Clone

Production-ready system for cloning on-premises Active Directory domains with PII sanitization and strong safety guardrails to avoid any data propgation issues to non PROD 

## 🎯 Purpose

Clone an on-prem Active Directory domain (PROD: `domain.com`) into a DEV domain (`dev.domain.com`) by:
- Exporting OUs, users, groups, and relationships
- Sanitizing/anonymizing all PII deterministically
- Importing into DEV with comprehensive safety checks
- Validating data hygiene and structural integrity
- Generating reconciliation reports

## ⚠️ Safety First

**CRITICAL**: This tool is designed to **ONLY** run against DEV/TEST environments.

- ✅ Multiple safety guardrails prevent accidental production modification
- ✅ Domain allowlist enforcement
- ✅ Explicit confirmation required before import
- ✅ No password/hash export from PROD (generates random passwords in DEV)
- ✅ Dry-run mode available for all operations

## 🚀 Quick Start

### Prerequisites

- **Windows Server** or **Windows 10/11** with RSAT installed
- **Windows PowerShell 5.1+** (included with Windows 10/11 and Server 2016+)
- **Active Directory PowerShell Module** (from RSAT)
- Domain credentials with:
  - Read access to source domain
  - Admin access to target domain

### Supported PowerShell Versions

| Version | Status | Notes |
|---------|--------|-------|
| Windows PowerShell 5.1 | ✅ Supported | Recommended for production use |
| PowerShell 7.x | ✅ Supported | Also works if you prefer PS7 |

> **Note:** This tool is designed to run on Windows PowerShell 5.1 which is available by default on Windows. PowerShell 7 is NOT required.

### Basic Usage

1. **Configure**:
   ```powershell
   Copy-Item config.example.json config.json
   # Edit config.json with your domain settings
   ```

2. **Run Full Pipeline**:
   ```powershell
   cd scripts
   .\Run-All.ps1 -ConfigPath ..\config.json -TargetDomain "dev.domain.com"
   ```

3. **View Reports**:
   Open `data/reports/<RunId>/index.html` in your browser

### Step-by-Step Usage

Run individual steps for more control:

```powershell
# 1. Export from PROD
.\Export-Prod.ps1 -ConfigPath ..\config.json -RunId "20231201-120000-1234"

# 2. Sanitize data
.\Sanitize.ps1 -ConfigPath ..\config.json -RunId "20231201-120000-1234"

# 3. Import to DEV
.\Import-Dev.ps1 -ConfigPath ..\config.json -RunId "20231201-120000-1234" -TargetDomain "dev.domain.com"

# 4. Validate
.\Validate.ps1 -ConfigPath ..\config.json -RunId "20231201-120000-1234" -TargetDomain "dev.domain.com"

# 5. Generate Reports
.\Report.ps1 -RunId "20231201-120000-1234"
```

## 📋 Key Features

### Scope Control
- Filter by base DNs, OU patterns, object types
- Include/exclude users and groups by name patterns
- Handle out-of-scope dependencies (managers, group members)

### Sanitization
- **Deterministic**: Same input + seed = same output
- Replace names with realistic fake names
- Scrub emails, UPNs, phone numbers, photos
- Preserve safe attributes (department, title, office)
- Maintain referential integrity (manager links, group memberships)

### Safety Guardrails
- Domain allowlist enforcement
- Explicit confirmation prompts
- Dry-run mode
- Never exports/imports password hashes
- Comprehensive logging

### Reporting
- Export summary
- Import summary
- PROD vs DEV reconciliation
- Data hygiene validation
- Missing relationships analysis
- Multiple formats: HTML, Markdown, JSON, CSV

## 📁 Repository Structure

```
/
├── src/                    # PowerShell modules
│   ├── Common.psm1         # Shared utilities
│   ├── AdExport.psm1       # Export with scope control
│   ├── AdSanitize.psm1     # Deterministic sanitization
│   ├── AdImport.psm1       # Safe import with guardrails
│   ├── AdValidate.psm1     # Validation checks
│   └── AdReport.psm1       # Reconciliation reporting
├── scripts/                # Main operation scripts
│   ├── Export-Prod.ps1
│   ├── Sanitize.ps1
│   ├── Import-Dev.ps1
│   ├── Validate.ps1
│   ├── Report.ps1
│   └── Run-All.ps1
├── docs/                   # Documentation
│   ├── Runbook.md
│   ├── ScopeControl.md
│   ├── SanitizationRules.md
│   ├── Troubleshooting.md
│   ├── Security.md
│   └── FAQ.md
├── assets/                 # Name dictionaries
├── tests/                  # Pester tests
├── data/                   # Runtime data (gitignored)
│   ├── export/
│   ├── sanitized/
│   ├── import/
│   ├── validation/
│   ├── reports/
│   └── logs/
└── config.example.json     # Configuration template
```

## 📖 Documentation

- **[Runbook](docs/Runbook.md)** - Step-by-step operational procedures
- **[Scope Control](docs/ScopeControl.md)** - How to filter exports safely
- **[Sanitization Rules](docs/SanitizationRules.md)** - What gets scrubbed and how
- **[Troubleshooting](docs/Troubleshooting.md)** - Common issues and solutions
- **[Security](docs/Security.md)** - Security considerations and best practices
- **[FAQ](docs/FAQ.md)** - Frequently asked questions

## 🔒 What This Tool Does NOT Do

- ❌ Does **not** migrate passwords or password hashes
- ❌ Does **not** migrate GPOs (by default)
- ❌ Does **not** migrate computer objects
- ❌ Does **not** sync ongoing changes (one-time clone)
- ❌ Does **not** preserve GUIDs or SIDs
- ❌ Does **not** run against production (safety enforced)

## 🛡️ Security Considerations

1. **Credentials**: Use least-privilege accounts
2. **Logs**: Contain metadata; protect accordingly
3. **Mappings**: Store DN/SAM mappings securely if needed for reference
4. **Seed**: Keep the sanitization seed secret if reversibility is a concern
5. **Target Domain**: Ensure dev.domain.com is properly isolated from production

## 🧪 Testing

```powershell
# Run Pester tests
cd tests
Invoke-Pester
```

## 🤝 Contributing

This is a production tool for IAM engineers. When modifying:
1. Test thoroughly in a lab environment first
2. Update documentation
3. Add Pester tests for new features
4. Follow existing code patterns

## 📝 License

Internal use only - modify as needed for your organization.

## 🆘 Support

For issues or questions:
1. Check [Troubleshooting](docs/Troubleshooting.md)
2. Review logs at `data/logs/<RunId>/run.log`
3. Check [FAQ](docs/FAQ.md)
4. Contact your IAM team

---

**Remember**: Always use `-DryRun` first when testing against a new environment!
