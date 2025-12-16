# Scope Control Guide

This guide explains how to use scope control to limit exports to specific AD branches and object types.

## Overview

Scope control allows you to:
- Export only specific OUs and their contents
- Filter users and groups by name patterns
- Control dependency resolution for out-of-scope objects
- Create targeted clones for testing specific applications or departments

## Configuration Structure

```json
{
  "scope": {
    "baseDNs": [],
    "includeOUPatterns": [],
    "excludeOUPatterns": [],
    "includeObjectTypes": [],
    "excludeObjectTypes": [],
    "groups": {},
    "users": {},
    "dependencies": {}
  }
}
```

## Base DNs

### Purpose
Define the root starting points for the export. Only objects under these DNs will be considered.

### Examples

**Single OU:**
```json
"baseDNs": [
  "OU=Corp,DC=domain,DC=com"
]
```

**Multiple OUs:**
```json
"baseDNs": [
  "OU=Corp,DC=domain,DC=com",
  "OU=Apps,DC=domain,DC=com",
  "OU=ServiceAccounts,DC=domain,DC=com"
]
```

**Entire domain:**
```json
"baseDNs": [
  "DC=domain,DC=com"
]
```

## OU Patterns

### Include Patterns

Regular expressions to match OUs that should be included.

**Include all OUs (default):**
```json
"includeOUPatterns": [".*"]
```

**Include specific OU names:**
```json
"includeOUPatterns": [
  "OU=Engineering,.*",
  "OU=Sales,.*"
]
```

**Include OUs by naming convention:**
```json
"includeOUPatterns": [
  "OU=PROD-.*",
  "OU=APP-.*"
]
```

### Exclude Patterns

Regular expressions to match OUs that should be excluded.

**Exclude deprecated/archived OUs:**
```json
"excludeOUPatterns": [
  "OU=Deprecated,.*",
  "OU=Archived,.*",
  "OU=ToBeDeleted,.*"
]
```

**Exclude specific departments:**
```json
"excludeOUPatterns": [
  "OU=Executives,.*",
  "OU=HumanResources,.*"
]
```

### Pattern Tips

- Patterns are evaluated in order: excludes win over includes
- Use `.*` to match anything
- Use `^` for start of string, `$` for end
- Escape special characters: `\.`, `\(`, `\)`

## Object Types

### Include Object Types

Specify which types of AD objects to export.

**All supported types:**
```json
"includeObjectTypes": ["OU", "User", "Group", "Contact"]
```

**Users and groups only:**
```json
"includeObjectTypes": ["User", "Group"]
```

**OUs only (for structure analysis):**
```json
"includeObjectTypes": ["OU"]
```

### Exclude Object Types

Override includes for specific types.

**Exclude contacts:**
```json
"includeObjectTypes": ["OU", "User", "Group", "Contact"],
"excludeObjectTypes": ["Contact"]
```

## User Filtering

### Include by OU

Control whether users must be in explicitly included OUs.

**Only users in scoped OUs:**
```json
"users": {
  "includeByOU": true
}
```

**All users matching filter, regardless of OU:**
```json
"users": {
  "includeByOU": false
}
```

### Include by LDAP Filter

LDAP filter to identify users to include.

**All enabled users:**
```json
"users": {
  "includeByFilter": "(&(objectClass=user)(objectCategory=person)(!(userAccountControl:1.2.840.113556.1.4.803:=2)))"
}
```

**Users with email addresses:**
```json
"users": {
  "includeByFilter": "(&(objectClass=user)(objectCategory=person)(mail=*))"
}
```

### Exclude Disabled Users

**Exclude disabled accounts:**
```json
"users": {
  "excludeDisabled": true
}
```

### Exclude by Name Pattern

**Exclude admin and service accounts:**
```json
"users": {
  "excludeByNamePatterns": [
    "^admin.*",
    "^svc.*",
    "^test.*"
  ]
}
```

## Group Filtering

### Include by OU

**Only groups in scoped OUs:**
```json
"groups": {
  "includeByOU": true
}
```

### Include by Name Pattern

**Include application groups:**
```json
"groups": {
  "includeByNamePatterns": [
    "^APP-.*",
    "^GRP-.*"
  ]
}
```

### Exclude by Name Pattern

**Exclude built-in and privileged groups:**
```json
"groups": {
  "excludeByNamePatterns": [
    "^Domain Admins$",
    "^Enterprise Admins$",
    "^Schema Admins$",
    "^Backup Operators$",
    "^Account Operators$"
  ]
}
```

## Dependency Resolution

### Manager Out of Scope

What to do when a user's manager is outside the export scope.

**Set manager to null (safest):**
```json
"dependencies": {
  "managerOutOfScope": "SetNull"
}
```

**Pull manager into scope:**
```json
"dependencies": {
  "managerOutOfScope": "PullIntoScope"
}
```
- Automatically includes the manager in the export
- Useful for preserving org charts
- May pull in more users than expected

**Skip manager attribute:**
```json
"dependencies": {
  "managerOutOfScope": "Skip"
}
```
- Leaves manager attribute as-is
- Will fail validation if manager doesn't exist in DEV

### Group Member Out of Scope

What to do when a group has members outside the export scope.

**Skip the member (recommended):**
```json
"dependencies": {
  "groupMemberOutOfScope": "SkipMember"
}
```
- Keeps the group, omits out-of-scope members
- Most common choice

**Skip the entire group:**
```json
"dependencies": {
  "groupMemberOutOfScope": "SkipGroup"
}
```
- Excludes groups with any out-of-scope members
- Use for groups that must have complete membership

**Pull member into scope:**
```json
"dependencies": {
  "groupMemberOutOfScope": "PullIntoScope"
}
```
- Automatically includes out-of-scope members
- Not fully implemented; currently behaves like SkipMember

## Common Scenarios

### Scenario 1: Single Department Clone

Clone only the Engineering department.

```json
{
  "scope": {
    "baseDNs": [
      "OU=Engineering,OU=Corp,DC=domain,DC=com"
    ],
    "includeOUPatterns": [".*"],
    "excludeOUPatterns": [],
    "includeObjectTypes": ["OU", "User", "Group"],
    "users": {
      "includeByOU": true,
      "excludeDisabled": false,
      "excludeByNamePatterns": ["^admin.*", "^svc.*"]
    },
    "groups": {
      "includeByOU": true,
      "excludeByNamePatterns": ["^Domain Admins$"]
    },
    "dependencies": {
      "managerOutOfScope": "SetNull",
      "groupMemberOutOfScope": "SkipMember"
    }
  }
}
```

### Scenario 2: Application-Specific Clone

Clone only groups and users for a specific application.

```json
{
  "scope": {
    "baseDNs": [
      "OU=Groups,DC=domain,DC=com",
      "OU=Users,DC=domain,DC=com"
    ],
    "includeOUPatterns": [".*"],
    "excludeOUPatterns": [],
    "includeObjectTypes": ["Group", "User"],
    "users": {
      "includeByOU": false,
      "excludeDisabled": true,
      "excludeByNamePatterns": []
    },
    "groups": {
      "includeByOU": false,
      "includeByNamePatterns": [
        "^MyApp-.*"
      ],
      "excludeByNamePatterns": []
    },
    "dependencies": {
      "managerOutOfScope": "SetNull",
      "groupMemberOutOfScope": "SkipMember"
    }
  }
}
```

**Then**: Manually filter users after export to only those in MyApp groups.

### Scenario 3: Test Subset (Small Clone)

Create a small representative subset for testing.

```json
{
  "scope": {
    "baseDNs": [
      "OU=TestUsers,OU=Corp,DC=domain,DC=com"
    ],
    "includeOUPatterns": [".*"],
    "excludeOUPatterns": [],
    "includeObjectTypes": ["OU", "User", "Group"],
    "users": {
      "includeByOU": true,
      "excludeDisabled": true,
      "excludeByNamePatterns": []
    },
    "groups": {
      "includeByOU": false,
      "includeByNamePatterns": [
        "^TestGroup.*"
      ],
      "excludeByNamePatterns": []
    },
    "dependencies": {
      "managerOutOfScope": "SetNull",
      "groupMemberOutOfScope": "SkipMember"
    }
  }
}
```

### Scenario 4: Full Clone Excluding Sensitive OUs

Clone entire domain except sensitive areas.

```json
{
  "scope": {
    "baseDNs": [
      "DC=domain,DC=com"
    ],
    "includeOUPatterns": [".*"],
    "excludeOUPatterns": [
      "OU=Executives,.*",
      "OU=Finance,.*",
      "OU=Legal,.*",
      "OU=HumanResources,.*"
    ],
    "includeObjectTypes": ["OU", "User", "Group"],
    "users": {
      "includeByOU": true,
      "excludeDisabled": false,
      "excludeByNamePatterns": ["^admin.*", "^svc.*"]
    },
    "groups": {
      "includeByOU": true,
      "excludeByNamePatterns": [
        "^Domain Admins$",
        "^Enterprise Admins$",
        "^Schema Admins$"
      ]
    },
    "dependencies": {
      "managerOutOfScope": "SetNull",
      "groupMemberOutOfScope": "SkipMember"
    }
  }
}
```

## Testing Your Scope

### 1. Dry Run Export

Always test your scope with a dry run first:

```powershell
.\Export-Prod.ps1 -ConfigPath ..\config.json -DryRun
```

### 2. Review Counts

Check the export summary:

```powershell
$export = Get-Content data/export/<RunId>/export.json | ConvertFrom-Json

Write-Host "OUs: $($export.OUs.Count)"
Write-Host "Users: $($export.Users.Count)"
Write-Host "Groups: $($export.Groups.Count)"

# Sample OUs
$export.OUs | Select-Object -First 10 | Format-Table DistinguishedName

# Sample users
$export.Users | Select-Object -First 10 | Format-Table samAccountName, DistinguishedName
```

### 3. Verify Expected Objects

```powershell
# Check if specific OU is included
$export.OUs | Where-Object { $_.DistinguishedName -like "*Engineering*" }

# Check if specific user is included
$export.Users | Where-Object { $_.samAccountName -eq "john.doe" }

# Check if privileged groups were excluded
$export.Groups | Where-Object { $_.samAccountName -like "*admin*" }
```

### 4. Adjust and Re-test

If counts are unexpected:
1. Review your patterns (test regex at https://regex101.com/)
2. Check for typos in DNs
3. Verify includeByOU vs pattern-based filtering
4. Update config and re-run dry run

## Best Practices

1. **Start small**: Begin with a single OU, then expand scope
2. **Use excludes wisely**: It's easier to exclude specific OUs than to include many
3. **Test patterns**: Verify regex patterns match what you expect
4. **Document scope**: Add comments to your config explaining why specific OUs are included/excluded
5. **Regular review**: Periodically review scope as AD structure changes
6. **Dependency strategy**: Understand the impact of SetNull vs PullIntoScope
7. **Version control**: Keep multiple config files for different scenarios

## Troubleshooting

**Q: Why are no objects exported?**
- Check that baseDNs are correct and exist
- Verify includeOUPatterns aren't too restrictive
- Ensure excludeOUPatterns aren't excluding everything

**Q: Why are too many objects exported?**
- Check excludeOUPatterns - they should be specific
- Review includeByOU settings (false may include all users)
- Verify includeByNamePatterns aren't too broad

**Q: Why are expected users missing?**
- Check if they're in an excluded OU
- Verify they match includeByFilter
- Check excludeByNamePatterns
- Review excludeDisabled setting

**Q: Why are group memberships incomplete?**
- Review groupMemberOutOfScope setting
- Check if members are in scope
- Consider using PullIntoScope for dependencies

---

**Document Version**: 1.0  
**Last Updated**: 2024-12-16
