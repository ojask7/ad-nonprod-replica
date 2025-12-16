# Sanitization Rules Guide

This document explains what data is scrubbed, what is preserved, and how sanitization works.

## Overview

The sanitization process replaces production PII with fake data while maintaining:
- Referential integrity (DNs, manager links, group memberships)
- Determinism (same input + seed = same output)
- Realistic appearance (names, emails look real)

## Deterministic Generation

### How It Works

1. **Seed-based**: Configuration specifies a random seed
2. **Hashing**: Each DN is hashed to create a unique but stable value
3. **Mapping**: Hash determines which fake name to use
4. **Consistency**: Same object always gets same fake data with same seed

### Benefits

- **Reproducible**: Re-running with same seed produces identical output
- **Testable**: Can verify sanitization worked correctly
- **Traceable**: Mappings are saved for reference
- **Safe**: No way to reverse engineer original data without seed + dictionary

### Configuration

```json
{
  "sanitization": {
    "seed": 12345,
    "preserveDeterminism": true
  }
}
```

**Important**: Keep the seed value secure if mappings must remain private.

## User Sanitization

### Names

#### What Happens
- **givenName**: Replaced with realistic first name from dictionary
- **sn**: Replaced with realistic last name from dictionary
- **displayName**: Replaced with "FirstName LastName"
- **CN**: Updated to match new displayName

#### Source
- First names: `assets/first-names.txt` (100 common names)
- Last names: `assets/last-names.txt` (100 common surnames)

#### Example
```
Original:
  givenName: Jennifer
  sn: Anderson
  displayName: Jennifer Anderson
  CN: Jennifer Anderson

Sanitized:
  givenName: Mary
  sn: Garcia
  displayName: Mary Garcia
  CN: Mary Garcia
```

### Email and UPN

#### What Happens
- **mail**: `firstname.lastname@dev.domain.com`
- **userPrincipalName**: `firstname.lastname@dev.domain.com`
- **proxyAddresses**: Replaced with `SMTP:firstname.lastname@dev.domain.com`

#### Configuration
```json
{
  "sanitization": {
    "email": {
      "targetDomain": "dev.domain.com",
      "format": "{firstname}.{lastname}@{domain}"
    },
    "upn": {
      "targetDomain": "dev.domain.com"
    }
  }
}
```

#### Example
```
Original:
  mail: jennifer.anderson@domain.com
  userPrincipalName: jennifer.anderson@domain.com
  proxyAddresses:
    - SMTP:jennifer.anderson@domain.com
    - smtp:janderson@domain.com

Sanitized:
  mail: mary.garcia@dev.domain.com
  userPrincipalName: mary.garcia@dev.domain.com
  proxyAddresses:
    - SMTP:mary.garcia@dev.domain.com
```

### SamAccountName

#### What Happens
- Replaced with `firstname.lastname` (lowercase)
- Handles collisions by appending number

#### Example
```
Original: janderson
Sanitized: mary.garcia

If collision: mary.garcia1, mary.garcia2, etc.
```

### Employee ID

#### What Happens
- Replaced with sequential ID in format: `DEV######`
- Starting number and format are configurable

#### Configuration
```json
{
  "sanitization": {
    "employeeId": {
      "format": "DEV{0:D6}",
      "startNumber": 100000
    }
  }
}
```

#### Example
```
Original: E123456
Sanitized: DEV100001
```

### Phone Numbers

#### What Happens
All phone number attributes are **scrubbed** (set to null):
- telephoneNumber
- mobile
- ipPhone
- officePhone
- homePhone
- otherTelephone

#### Rationale
Phone numbers are PII and not needed in DEV environments.

### Physical Addresses

#### What Happens
Sensitive location attributes are **scrubbed**:
- streetAddress
- homeAddress

Preserved (may be useful for testing):
- office
- city
- state
- postalCode
- country

### Photos

#### What Happens
- **thumbnailPhoto**: Scrubbed (removed)

#### Rationale
Photos are PII and not necessary in DEV.

### Descriptions and Notes

#### What Happens
Free-text fields that may contain PII are **scrubbed**:
- description
- info
- notes

### Extension Attributes

#### What Happens
- Configurable: Can preserve or scrub
- Default: Check configuration

#### Configuration
```json
{
  "attributes": {
    "user": {
      "preserve": [
        "extensionAttribute1",
        "extensionAttribute2"
      ],
      "scrub": [
        "extensionAttribute15"
      ]
    }
  }
}
```

### Preserved Attributes

These attributes are **preserved** as-is (safe for DEV):
- department
- title
- office
- company
- city
- state
- postalCode
- country
- enabled (account status)

#### Rationale
- Useful for testing applications
- No personal identifiers
- Reflect organizational structure

## Group Sanitization

### Names

#### What Happens
- **samAccountName**: Preserved (group names are not PII)
- **CN**: Preserved
- **displayName**: Preserved if present

#### Rationale
Group names reflect business functions, not personal information.

### Email

#### What Happens
- **mail**: Replaced with `groupname@dev.domain.com`

#### Example
```
Original: engineering@domain.com
Sanitized: engineering@dev.domain.com
```

### Descriptions

#### What Happens
- **description**: Scrubbed (may contain references to people)
- **info**: Scrubbed

### Membership

#### What Happens
- **member**: DNs updated to sanitized DNs
- Out-of-scope members handled per configuration

### Preserved Attributes

- groupScope (Global, Universal, DomainLocal)
- groupCategory (Security, Distribution)

## OU Sanitization

### What Happens
- **Name**: Preserved
- **Description**: Preserved (usually functional)
- **DN**: Base DN updated to target domain

#### Example
```
Original: OU=Engineering,OU=Corp,DC=domain,DC=com
Sanitized: OU=Engineering,OU=Corp,DC=dev,DC=domain,DC=com
```

### Rationale
OU structure reflects organization, not PII.

## Relationship Sanitization

### Manager Links

#### What Happens
1. Original managerDN looked up in mapping
2. Replaced with sanitized managerDN
3. If manager is out-of-scope: depends on configuration

#### Example
```
Original:
  User DN: CN=John Doe,OU=Corp,DC=domain,DC=com
  Manager DN: CN=Jane Smith,OU=Corp,DC=domain,DC=com

Sanitized:
  User DN: CN=Robert Wilson,OU=Corp,DC=dev,DC=domain,DC=com
  Manager DN: CN=Mary Garcia,OU=Corp,DC=dev,DC=domain,DC=com
```

### Group Membership

#### What Happens
1. Group DN updated to target domain
2. Each member DN updated to sanitized DN
3. Out-of-scope members handled per configuration

#### Example
```
Original:
  Group: CN=Engineers,OU=Groups,DC=domain,DC=com
  Members:
    - CN=John Doe,OU=Users,DC=domain,DC=com
    - CN=Jane Smith,OU=Users,DC=domain,DC=com

Sanitized:
  Group: CN=Engineers,OU=Groups,DC=dev,DC=domain,DC=com
  Members:
    - CN=Robert Wilson,OU=Users,DC=dev,DC=domain,DC=com
    - CN=Mary Garcia,OU=Users,DC=dev,DC=domain,DC=com
```

## Mappings

### What Is Saved

The sanitization process creates mapping files:

1. **DN Mapping**: `original_dn -> sanitized_dn`
2. **SamAccountName Mapping**: `original_sam -> sanitized_sam`
3. **UPN Mapping**: Derived from sam mapping

### Location
```
data/sanitized/<RunId>/mappings.json
```

### Structure
```json
{
  "DN": {
    "CN=John Doe,OU=Users,DC=domain,DC=com": "CN=Robert Wilson,OU=Users,DC=dev,DC=domain,DC=com"
  },
  "SamAccountName": {
    "jdoe": "robert.wilson"
  }
}
```

### Usage
- **Troubleshooting**: Map sanitized objects back to originals
- **Testing**: Verify specific users were sanitized correctly
- **Auditing**: Prove sanitization occurred

### Security Note
Keep mappings secure if they could be used to identify individuals.

## What Is NOT Sanitized

These items are **not exported or imported** at all:

- **Passwords**: Never exported from PROD, generated randomly in DEV
- **Password hashes**: Not exported for security
- **GUIDs**: New GUIDs generated in DEV
- **SIDs**: New SIDs generated in DEV
- **Account expiration dates**: Not exported
- **Last logon timestamps**: Not exported
- **Bad password counts**: Not exported

## Validation

After sanitization, run validation to ensure no PII leaked:

```powershell
.\Validate.ps1 -ConfigPath ..\config.json -RunId $runId -TargetDomain "dev.domain.com"
```

Checks:
- ✅ No @domain.com email addresses
- ✅ No phone numbers (any format)
- ✅ No thumbnail photos
- ✅ All DNs use target base DN
- ✅ All UPNs use target domain

## Customizing Sanitization

### Add Attributes to Preserve

Edit `config.json`:

```json
{
  "attributes": {
    "user": {
      "preserve": [
        "department",
        "title",
        "customAttribute1"
      ]
    }
  }
}
```

### Add Attributes to Scrub

```json
{
  "attributes": {
    "user": {
      "scrub": [
        "description",
        "info",
        "customAttribute2"
      ]
    }
  }
}
```

### Change Name Format

Modify code in `src/AdSanitize.psm1`:

```powershell
# Change from "FirstName LastName" to "LastName, FirstName"
$displayName = "$lastName, $firstName"
```

### Use Custom Name Dictionaries

Replace `assets/first-names.txt` and `assets/last-names.txt` with your own lists.

Requirements:
- One name per line
- Plain text file
- UTF-8 encoding

## Frequently Asked Questions

**Q: Can I reverse the sanitization?**
A: Only if you have the seed, configuration, and mapping files. Treat seed as a secret.

**Q: Will running sanitization twice give the same result?**
A: Yes, if using the same seed, configuration, and source data.

**Q: What if I need to preserve specific users?**
A: Use scope control to exclude them, or manually mark them and add custom logic.

**Q: Can I sanitize only specific attributes?**
A: Yes, modify the `preserve` and `scrub` lists in configuration.

**Q: Are nested groups handled?**
A: Yes, nested groups are supported. Members can be other groups.

**Q: What about dynamic groups?**
A: Dynamic/query-based groups are treated as regular groups; membership is snapshot at export time.

---

**Document Version**: 1.0  
**Last Updated**: 2024-12-16
