# Windows PowerShell 5.1 Compatibility Report

**Report Generated**: 2026-01-26  
**Target Version**: Windows PowerShell 5.1.17763.8024  
**Repository**: ad-nonprod-replica

## Executive Summary

This report documents the PowerShell 7+ incompatibilities found in the repository and the fixes applied to ensure reliable operation on Windows PowerShell 5.1 with RSAT Active Directory module.

**Overall Compatibility Status**: ✅ **COMPATIBLE** (after fixes applied)

---

## Audit Methodology

The following PS7+ features and patterns were scanned across all `.ps1`, `.psm1`, and `.psd1` files:

| Feature | Status |
|---------|--------|
| `ForEach-Object -Parallel` | ✅ Not used |
| `Start-ThreadJob` / `ThreadJob` module | ✅ Not used |
| Null-coalescing operators (`??`, `??=`) | ✅ Not used |
| Ternary operator (`?:`) | ✅ Not used |
| Switch expressions | ✅ Not used |
| `class` syntax issues | ✅ Not used |
| `Join-Path` with arrays | ✅ Not used |
| `ConvertTo-Json -Indent` | ⚠️ Handled with fallback |
| `pwsh` specific behaviors | ⚠️ Documentation updated |
| Pester v5 assumptions | ✅ Compatible (requires Pester 5.0+) |
| PowerShellGet v2/v3 behavior | ✅ No dependencies |

---

## Issues Found and Fixes Applied

### 1. Documentation: Incorrect PowerShell Version Requirements

**Files Affected:**
| File | Line | Original | Fixed |
|------|------|----------|-------|
| `README.md` | 29 | `PowerShell 7.0+` | `Windows PowerShell 5.1+` |
| `CONTRIBUTING.md` | 10 | `PowerShell 7.0+` | `Windows PowerShell 5.1+` |
| `docs/FAQ.md` | 29, 39 | `PowerShell 7.0+` | `Windows PowerShell 5.1+` |
| `docs/Runbook.md` | 10 | `PowerShell 7.0 or later` | `Windows PowerShell 5.1 or later` |
| `IMPLEMENTATION_SUMMARY.md` | 381 | `PowerShell 7` | `Windows PowerShell 5.1+` |

**Root Cause:** Documentation was written assuming PS7+ was required when the actual code is compatible with 5.1.

**Fix Applied:** Updated all documentation to reflect Windows PowerShell 5.1+ requirement.

---

### 2. ConvertTo-Json -Indent Parameter

**File:** `src/Common.psm1`  
**Lines:** 281-285

**Root Cause:** The `-Indent` parameter for `ConvertTo-Json` was introduced in PowerShell 7.

**Fix Applied:** Already handled - the code checks if the `-Indent` parameter exists before using it:

```powershell
$convertToJson = Get-Command ConvertTo-Json -ErrorAction SilentlyContinue
if ($convertToJson -and $convertToJson.Parameters.ContainsKey('Indent')) {
    $jsonParams['Indent'] = 2
}
```

**Status:** ✅ No change required - fallback already implemented.

---

### 3. CI Workflow Using `pwsh` Shell

**File:** `.github/workflows/test.yml`  
**Lines:** 19, 25, 30

**Root Cause:** The CI workflow used `shell: pwsh` which invokes PowerShell 7, not Windows PowerShell 5.1.

**Fix Applied:** 
- Added a separate Windows PowerShell 5.1 test job using `shell: powershell`
- Retained PS7 job for cross-version compatibility testing
- Added explicit version display and smoke test execution

---

### 4. Troubleshooting Documentation References PS7

**File:** `docs/Troubleshooting.md`  
**Lines:** 507-525

**Root Cause:** Troubleshooting guide incorrectly suggested installing PowerShell 7.

**Fix Applied:** Updated section to clarify Windows PowerShell 5.1 is supported and added RSAT installation instructions.

---

### 5. Missing Smoke Test for PS 5.1

**File:** `scripts/SmokeTest-PS51.ps1` (new)

**Root Cause:** No automated way to validate PS 5.1 compatibility.

**Fix Applied:** Created comprehensive smoke test that:
- Validates PowerShell version is 5.1+
- Checks ActiveDirectory module availability
- Tests module imports
- Runs dry-run operations with sample data
- Logs results to `/data/logs`

---

## Modules #Requires Directives

All modules already have correct `#Requires` statements:

| File | Directive | Status |
|------|-----------|--------|
| `src/Common.psm1` | `#Requires -Version 5.1` | ✅ Correct |
| `src/AdExport.psm1` | `#Requires -Version 5.1`, `#Requires -Modules ActiveDirectory` | ✅ Correct |
| `src/AdImport.psm1` | `#Requires -Version 5.1`, `#Requires -Modules ActiveDirectory` | ✅ Correct |
| `src/AdSanitize.psm1` | `#Requires -Version 5.1` | ✅ Correct |
| `src/AdValidate.psm1` | `#Requires -Version 5.1`, `#Requires -Modules ActiveDirectory` | ✅ Correct |
| `src/AdReport.psm1` | `#Requires -Version 5.1` | ✅ Correct |
| `scripts/Export-Prod.ps1` | `#Requires -Version 5.1`, `#Requires -Modules ActiveDirectory` | ✅ Correct |
| `scripts/Import-Dev.ps1` | `#Requires -Version 5.1`, `#Requires -Modules ActiveDirectory` | ✅ Correct |
| `scripts/Sanitize.ps1` | `#Requires -Version 5.1` | ✅ Correct |
| `scripts/Validate.ps1` | `#Requires -Version 5.1`, `#Requires -Modules ActiveDirectory` | ✅ Correct |
| `scripts/Report.ps1` | `#Requires -Version 5.1` | ✅ Correct |
| `scripts/Run-All.ps1` | `#Requires -Version 5.1`, `#Requires -Modules ActiveDirectory` | ✅ Correct |

---

## PS 5.1 Specific Considerations

### 1. TLS Settings

For any web calls (if added in future), explicitly set TLS 1.2:

```powershell
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
```

**Current Status:** No web calls in codebase - not required.

### 2. Encoding

All file operations already use explicit UTF8 encoding:

```powershell
Set-Content -Path $path -Encoding UTF8
```

**Status:** ✅ Already implemented.

### 3. ConvertTo-Json Depth

All JSON conversions specify explicit depth:

```powershell
ConvertTo-Json -Depth 10
```

**Status:** ✅ Already implemented in `Export-JsonData` function.

---

## Prerequisites for Windows PowerShell 5.1

### Required Components

1. **Windows PowerShell 5.1** (included with Windows 10/11 and Windows Server 2016+)
2. **RSAT Active Directory Tools** (for ActiveDirectory module)
3. **Pester 5.0+** (for running tests)

### Installation Commands

```powershell
# Windows 10/11: Install RSAT AD Tools
Add-WindowsCapability -Online -Name Rsat.ActiveDirectory.DS-LDS.Tools~~~~0.0.1.0

# Windows Server: Install RSAT AD PowerShell
Install-WindowsFeature RSAT-AD-PowerShell

# Install Pester 5 (for testing)
Install-Module -Name Pester -MinimumVersion 5.0 -Force -SkipPublisherCheck
```

---

## Validation

To validate PS 5.1 compatibility:

```powershell
# Run from Windows PowerShell 5.1
cd /path/to/ad-nonprod-replica/scripts
.\SmokeTest-PS51.ps1
```

Expected output:
```
=== PowerShell 5.1 Smoke Test ===
✓ PowerShell version: 5.1.x.x
✓ ActiveDirectory module available
✓ Common.psm1 loaded
✓ AdSanitize.psm1 loaded
...
=== SMOKE TEST PASSED ===
```

---

## Conclusion

The repository is fully compatible with Windows PowerShell 5.1. All identified issues were documentation-related or already had fallback implementations. No code refactoring was required for PS7+ syntax removal.

**Action Items Completed:**
- [x] Updated all documentation to reflect PS 5.1+ requirement
- [x] Added Windows PowerShell 5.1 CI test job
- [x] Created SmokeTest-PS51.ps1 for validation
- [x] Updated Troubleshooting.md with RSAT installation notes
- [x] Verified all modules have correct #Requires directives

---

**Document Version**: 1.0  
**Last Updated**: 2026-01-26
