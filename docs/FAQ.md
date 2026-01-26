# Frequently Asked Questions (FAQ)

## General Questions

### What is AD Sanitized Clone?

AD Sanitized Clone is a PowerShell-based system that exports Active Directory objects from a production domain, replaces personally identifiable information (PII) with realistic fake data, and imports the sanitized data into a development/test domain.

### Why do I need this?

- **Realistic Testing**: Test IAM changes against real AD structure without exposing production data
- **Application Development**: Dev teams need realistic AD data for testing
- **Compliance**: Meet privacy regulations by not using real user data in non-production
- **Training**: Create training environments that mirror production

### Can this be used in production?

**NO.** This tool is designed exclusively for DEV/TEST environments. Multiple safety guardrails prevent accidental use against production.

### Is this a continuous sync tool?

No. This performs one-time clones. To refresh DEV with updated PROD data, run the pipeline again.

## Installation and Setup

### What are the prerequisites?

- Windows Server or Windows 10/11 with RSAT
- Windows PowerShell 5.1+ (included with Windows) or PowerShell 7+
- Active Directory PowerShell module
- Network access to both PROD and DEV domain controllers
- Appropriate permissions (read on PROD, admin on DEV)

### How do I install it?

1. Clone or download this repository
2. Copy `config.example.json` to `config.json`
3. Edit `config.json` with your domain settings
4. Run from Windows PowerShell 5.1+ (or PowerShell 7+)

### Do I need to install anything on domain controllers?

No. Scripts run on a management workstation and connect remotely to DCs.

## Scope and Filtering

### Can I clone only specific OUs?

Yes! Use scope control in config.json:

```json
{
  "scope": {
    "baseDNs": ["OU=Engineering,OU=Corp,DC=domain,DC=com"]
  }
}
```

See [ScopeControl.md](ScopeControl.md) for details.

### Can I exclude sensitive OUs?

Yes! Use exclude patterns:

```json
{
  "scope": {
    "excludeOUPatterns": ["OU=Executives,.*", "OU=HumanResources,.*"]
  }
}
```

### Can I clone only groups, not users?

Yes:

```json
{
  "scope": {
    "includeObjectTypes": ["OU", "Group"]
  }
}
```

### What about nested groups?

Fully supported. Group memberships include nested groups, and relationships are maintained.

## Sanitization

### What data is sanitized?

- Names (given name, surname, display name)
- Email addresses
- UPNs
- Employee IDs
- Phone numbers (removed)
- Addresses (removed)
- Photos (removed)
- Descriptions and notes (removed)
- ProxyAddresses

See [SanitizationRules.md](SanitizationRules.md) for complete details.

### What data is preserved?

- Department
- Title
- Office
- Company
- City, State, Country
- Account enabled/disabled status
- Group scope and category
- OU structure and names

### Are passwords migrated?

**NO.** Passwords and password hashes are NEVER exported from production. Random passwords are generated for all users in DEV.

### Can I reverse the sanitization?

Only if you have:
1. The sanitization seed
2. The mapping files
3. The name dictionaries
4. The configuration

Treat the seed as sensitive if reversibility is a concern.

### Will I get the same sanitized names each time?

Yes, if you use the same seed. This is called deterministic sanitization. Same input + same seed = same output.

### Can I customize what gets sanitized?

Yes. Edit the `attributes` section in config.json to add or remove attributes from `preserve` and `scrub` lists.

## Dependencies and Relationships

### What happens if a user's manager is outside the export scope?

Depends on configuration:

- **SetNull** (default): Manager attribute is set to null
- **PullIntoScope**: Manager is automatically included in export
- **Skip**: Manager attribute is left as-is (may cause validation errors)

See [ScopeControl.md](ScopeControl.md#manager-out-of-scope) for details.

### What about group members outside the scope?

- **SkipMember** (default): Group is created, out-of-scope members are omitted
- **SkipGroup**: Entire group is excluded if any member is out-of-scope
- **PullIntoScope**: Members are automatically included (not fully implemented)

### Are manager hierarchies preserved?

Yes, as long as both user and manager are in scope. If manager is out-of-scope, see dependency handling above.

## Import and Safety

### Can I accidentally import to production?

Extremely unlikely. Multiple safety checks prevent this:
1. Domain allowlist enforcement
2. Production domain detection heuristics
3. Explicit confirmation prompt
4. Dry-run mode

### What is dry-run mode?

A mode that shows what would be imported without actually making changes. Always use `-DryRun` when testing a new configuration.

```powershell
.\Import-Dev.ps1 -ConfigPath ..\config.json -RunId $runId -TargetDomain "dev.domain.com" -DryRun
```

### What if I run import twice?

Objects that already exist are skipped. The script will show high "skipped" counts but won't fail.

### Can I update existing DEV objects?

Currently, no. Existing objects are skipped. To update, delete the object from DEV and re-import.

### What if import fails partway through?

Safe to re-run. The script will skip already-created objects and continue with the rest.

## Performance

### How long does it take?

Depends on object count:
- Small (< 1,000 objects): 5-10 minutes
- Medium (1,000-10,000 objects): 15-30 minutes
- Large (> 10,000 objects): 1-2 hours

### Can I speed it up?

Yes:
- Narrow scope to reduce object count
- Increase batch size in config.json
- Reduce replication wait times
- Use a faster network connection
- Run during off-hours when DCs are less busy

### Does it use much disk space?

Approximately 100MB per 10,000 objects. Mostly in JSON files.

## Validation and Reports

### What is validation?

A post-import check that verifies:
- No production PII exists in DEV
- Relationships are intact
- OU hierarchy is correct

### What if validation fails?

Review the validation report to see what failed. Common issues:
- Production emails not sanitized → Re-run sanitization
- Invalid managers → Expected if out-of-scope
- Invalid group members → Expected if out-of-scope

### What reports are generated?

- Export Summary
- Import Summary
- Reconciliation (PROD vs DEV comparison)
- Data Hygiene (PII check)
- Missing Relationships

Available in HTML, Markdown, JSON, and CSV formats.

### Where are reports stored?

`data/reports/<RunId>/index.html`

Open in a browser to view all reports.

## Hybrid and Special Scenarios

### Does it work with Azure AD / Entra ID?

No. This tool is for on-premises Active Directory only. For hybrid scenarios, export on-prem AD only (not synced attributes).

### Can I clone Azure AD attributes?

Attributes that are synced from on-prem will be included. Cloud-only attributes (like Azure AD extensions) are not supported.

### What about Exchange attributes?

Basic Exchange attributes (mail, proxyAddresses) are sanitized. Mailbox objects themselves are not migrated.

### Can I clone computer objects?

Not by default. Computer objects can be added but would need custom code. Use at your own risk.

### What about GPOs?

GPOs are not exported or imported by default. If needed, use separate GPO migration tools.

### What about LAPS passwords?

LAPS passwords are not exported (even if attribute is included). Always excluded for security.

## Troubleshooting

### Export returns 0 objects

Check:
- Scope configuration (baseDNs, patterns)
- Permissions on PROD
- Network connectivity to PROD DC
- LDAP query limits

See [Troubleshooting.md](Troubleshooting.md#no-objects-exported) for details.

### "Safety checks failed"

Target domain must be in allowlist. Update config.json:

```json
{
  "domains": {
    "target": {
      "allowlist": ["dev.domain.com", "test.domain.com"]
    }
  }
}
```

### "Access denied"

Verify account has required permissions:
- **PROD**: Read all properties, list contents
- **DEV**: Full control or Domain Admin

See [Security.md](Security.md#permission-requirements) for details.

### Import creates objects but memberships fail

- Replication delay → Increase `replicationWaitSeconds`
- Batch size too large → Reduce `batchSize`
- Members don't exist → Check if they were imported

### Validation shows production emails

Sanitization didn't run or failed. Re-run:

```powershell
.\Sanitize.ps1 -ConfigPath ..\config.json -RunId $runId
.\Import-Dev.ps1 -ConfigPath ..\config.json -RunId $runId -TargetDomain "dev.domain.com"
```

## Best Practices

### How often should I refresh DEV?

Depends on your needs:
- **Monthly**: If PROD structure changes frequently
- **Quarterly**: For stable environments
- **Ad-hoc**: When testing major changes

### Should I delete old runs?

Keep the last 2-3 runs for reference, then securely delete older data:

```powershell
Get-ChildItem data/export | Sort-Object LastWriteTime -Descending | Select-Object -Skip 3 | Remove-Item -Recurse -Confirm
```

### Can I automate this?

Yes, but carefully:
- Use Task Scheduler to run `Run-All.ps1`
- Use `-NoConfirm` flag
- Store credentials securely
- Monitor logs for failures
- Send reports to email/SharePoint

### Should I keep mapping files?

Depends:
- **Keep** if you need to reference original objects
- **Delete** if mappings are considered PII
- **Secure** if keeping (treat as sensitive)

### How do I handle service accounts?

Options:
1. Exclude from export (use `excludeByNamePatterns`)
2. Include but sanitize like normal users
3. Manually create specific service accounts in DEV

Recommendation: Exclude, then manually create known service accounts in DEV with documented passwords.

## Advanced Topics

### Can I chain multiple exports?

Yes. Export different scopes to different RunIds, then combine the sanitized data manually (requires custom scripting).

### Can I export from multiple source domains?

Not directly. Run separate exports for each domain, then import to separate DEV domains.

### Can I customize the sanitization algorithm?

Yes. Edit `src/AdSanitize.psm1`. Modify functions like `Invoke-UserSanitization` to change behavior.

### Can I use different name dictionaries?

Yes. Replace `assets/first-names.txt` and `assets/last-names.txt` with your own lists.

### Can I add custom attributes?

Yes. Add attributes to:
1. Export list in config.json
2. Sanitization preserve/scrub list
3. Import code (if attribute needs special handling)

### Can I write my own reports?

Yes. Use `src/AdReport.psm1` as a template. Load artifacts and generate custom reports.

## Support and Contributing

### Where can I get help?

1. Check [Troubleshooting.md](Troubleshooting.md)
2. Review logs at `data/logs/<RunId>/run.log`
3. This FAQ
4. Contact your IAM team

### Can I contribute improvements?

Yes! This is an internal tool designed to be modified. Best practices:
1. Test thoroughly in a lab first
2. Update documentation
3. Add Pester tests
4. Follow existing code patterns

### How do I report bugs?

Contact your IAM team with:
- Description of issue
- Steps to reproduce
- Logs from affected RunId
- Configuration file (remove credentials)

### Is there a community?

This is an internal tool for IAM engineers. Share knowledge within your organization.

## License and Legal

### Is this production-supported?

This is a tool for IAM engineers, not an enterprise product. Use at your own risk. Test thoroughly before relying on it.

### Can I use this for compliance?

The tool helps meet privacy regulations by sanitizing data, but you are responsible for:
- Proper configuration
- Validation that sanitization worked
- Secure handling of export files
- Compliance with your organization's policies

### Can I share this externally?

Check with your organization. This is designed for internal use.

---

**Document Version**: 1.0  
**Last Updated**: 2024-12-16

## Still Have Questions?

Check the other documentation files:
- [Runbook.md](Runbook.md) - Step-by-step procedures
- [ScopeControl.md](ScopeControl.md) - Filtering and scoping
- [SanitizationRules.md](SanitizationRules.md) - What gets sanitized
- [Troubleshooting.md](Troubleshooting.md) - Common issues
- [Security.md](Security.md) - Security and permissions
