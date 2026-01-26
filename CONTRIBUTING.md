# Contributing to AD Sanitized Clone

Thank you for your interest in improving the AD Sanitized Clone system!

## Getting Started

1. **Fork the repository** (or create a feature branch if you have write access)
2. **Set up your development environment**:
   - Windows Server or Windows 10/11 with RSAT
   - Windows PowerShell 5.1+ (included with Windows) or PowerShell 7+
   - Active Directory PowerShell module
   - Pester 5.0+ for testing

## Development Workflow

### 1. Create a Branch

```powershell
git checkout -b feature/my-new-feature
# or
git checkout -b fix/bug-description
```

### 2. Make Changes

- Follow PowerShell best practices
- Use clear variable names
- Add comments for complex logic
- Maintain consistent formatting

### 3. Write Tests

Add or update Pester tests in `/tests`:

```powershell
Describe "My New Feature" {
    It "Should do something specific" {
        # Test code here
    }
}
```

### 4. Run Tests Locally

```powershell
cd tests
Invoke-Pester
```

Ensure all tests pass before committing.

### 5. Update Documentation

If your changes affect usage:
- Update README.md
- Update relevant docs in `/docs`
- Add examples if introducing new features

### 6. Test in Lab Environment

**CRITICAL**: Test your changes in a lab environment before submitting:

1. Test with `-DryRun` first
2. Test with small scope
3. Verify safety guardrails still work
4. Test edge cases

### 7. Commit Changes

Use clear, descriptive commit messages:

```
git commit -m "Add support for filtering by extensionAttribute

- Added new configuration option for extension attribute filtering
- Updated export module to apply filters
- Added tests for new functionality
- Updated ScopeControl.md documentation"
```

### 8. Submit Pull Request

1. Push your branch
2. Create a pull request
3. Fill out the PR template
4. Request review from @iam-team

## Code Standards

### PowerShell Style

- **Indentation**: 4 spaces (no tabs)
- **Line length**: Aim for 120 characters max
- **Functions**: Use Verb-Noun naming (e.g., `Get-UserData`)
- **Parameters**: Use full parameter names (not aliases)
- **Variables**: Use descriptive names (not `$a`, `$x`)

### Example

```powershell
function Get-SanitizedUser {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$DistinguishedName,
        
        [Parameter(Mandatory)]
        [hashtable]$Mapping
    )
    
    # Validate input
    if (-not $Mapping.ContainsKey($DistinguishedName)) {
        throw "DN not found in mapping: $DistinguishedName"
    }
    
    # Process user
    $sanitizedDN = $Mapping[$DistinguishedName]
    
    return @{
        OriginalDN = $DistinguishedName
        SanitizedDN = $sanitizedDN
    }
}
```

### Error Handling

Always use proper error handling:

```powershell
try {
    $result = Get-ADUser -Identity $samAccountName -ErrorAction Stop
}
catch {
    Write-Log "Failed to get user: $_" -Level Error
    throw
}
```

### Logging

Use the `Write-Log` function from Common.psm1:

```powershell
Write-Log "Starting export operation" -Level Information
Write-Log "Warning: Large dataset detected" -Level Warning
Write-Log "Error occurred: $($_.Exception.Message)" -Level Error
```

## Testing Guidelines

### Unit Tests

Test individual functions in isolation:

```powershell
Describe "Get-DeterministicName" {
    BeforeEach {
        Initialize-RandomGenerator -Seed 12345
    }
    
    It "Should generate consistent names with same seed" {
        $name1 = Get-DeterministicName -DN "CN=Test" -NameType FirstName
        
        Initialize-RandomGenerator -Seed 12345
        $name2 = Get-DeterministicName -DN "CN=Test" -NameType FirstName
        
        $name1 | Should -Be $name2
    }
}
```

### Integration Tests

Test end-to-end workflows in lab:

1. Export small dataset
2. Sanitize
3. Import to test domain
4. Validate
5. Verify results

### Test Coverage

Aim for:
- All exported functions have tests
- Critical paths are tested
- Edge cases are covered
- Error conditions are tested

## Documentation Guidelines

### Code Comments

```powershell
<#
.SYNOPSIS
    Brief description of function.

.DESCRIPTION
    Detailed description of what the function does.

.PARAMETER ParameterName
    Description of the parameter.

.EXAMPLE
    Example-Function -Parameter "Value"
    
    Description of what this example does.
#>
```

### User Documentation

- **Clear**: Use simple language
- **Complete**: Cover all scenarios
- **Examples**: Provide practical examples
- **Warnings**: Highlight important safety information

## Security Considerations

### Critical Rules

1. **Never** commit credentials
2. **Never** weaken safety guardrails without discussion
3. **Never** export passwords or hashes
4. **Always** validate domain allowlists
5. **Always** test in lab first

### Code Review Checklist

- [ ] No hardcoded credentials
- [ ] No sensitive data in logs
- [ ] Safety checks maintained
- [ ] Proper error handling
- [ ] Input validation
- [ ] SQL injection prevention (if applicable)
- [ ] LDAP injection prevention

## Submitting Pull Requests

### PR Checklist

Before submitting:

- [ ] All tests pass locally
- [ ] Code follows style guidelines
- [ ] Documentation updated
- [ ] Tested in lab environment
- [ ] No breaking changes (or clearly documented)
- [ ] PR template filled out
- [ ] Commit messages are clear

### Review Process

1. Submit PR
2. Automated tests run (GitHub Actions)
3. Code review by IAM team
4. Address feedback
5. Approval and merge

### After Merge

- Monitor for issues
- Be available for questions
- Help with any rollback if needed

## Need Help?

- **Questions**: Contact IAM team
- **Bugs**: Open an issue with bug_report template
- **Features**: Open an issue with feature_request template
- **Security**: Contact security team directly

## Resources

- [PowerShell Best Practices](https://docs.microsoft.com/en-us/powershell/scripting/developer/cmdlet/strongly-encouraged-development-guidelines)
- [Pester Documentation](https://pester.dev/)
- [Active Directory PowerShell](https://docs.microsoft.com/en-us/powershell/module/activedirectory/)

## License

By contributing, you agree that your contributions will be used under the same terms as the project.

---

Thank you for contributing to AD Sanitized Clone! 🎉
