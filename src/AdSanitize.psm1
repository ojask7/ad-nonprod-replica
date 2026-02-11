#Requires -Version 5.1

<#
.SYNOPSIS
    Sanitization module for AD Sanitized Clone - deterministic PII anonymization.

.DESCRIPTION
    Sanitizes exported AD data by replacing PII with realistic fake data using
    deterministic generation (seeded random). Maintains referential integrity.
#>

Import-Module "$PSScriptRoot/Common.psm1" -Force

# Module-level variables
$script:FirstNames = $null
$script:LastNames = $null
$script:RandomGenerator = $null
$script:EmployeeIdCounter = 100000

#region Name Generation

<#
.SYNOPSIS
    Loads name dictionaries from files.
#>
function Initialize-NameDictionaries {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$FirstNamesFile,
        
        [Parameter(Mandatory)]
        [string]$LastNamesFile
    )
    
    if (-not (Test-Path $FirstNamesFile)) {
        throw "First names file not found: $FirstNamesFile"
    }
    
    if (-not (Test-Path $LastNamesFile)) {
        throw "Last names file not found: $LastNamesFile"
    }
    
    $script:FirstNames = Get-Content $FirstNamesFile | Where-Object { $_.Trim() -ne '' }
    $script:LastNames = Get-Content $LastNamesFile | Where-Object { $_.Trim() -ne '' }
    
    Write-Log "Loaded $($script:FirstNames.Count) first names and $($script:LastNames.Count) last names" -Level Information
}

<#
.SYNOPSIS
    Initializes the random generator with a seed for deterministic output.
#>
function Initialize-RandomGenerator {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [int]$Seed
    )
    
    $script:RandomGenerator = New-Object System.Random($Seed)
    Write-Log "Initialized random generator with seed: $Seed" -Level Information
}

<#
.SYNOPSIS
    Generates a deterministic fake name based on the original DN.
#>
function Get-DeterministicName {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$OriginalDN,
        
        [Parameter(Mandatory)]
        [ValidateSet('FirstName', 'LastName', 'FullName')]
        [string]$NameType
    )
    
    if (-not $script:RandomGenerator) {
        throw "Random generator not initialized. Call Initialize-RandomGenerator first."
    }
    
    # Create a hash of the DN to ensure determinism
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($OriginalDN)
    $hash = [System.Security.Cryptography.SHA256]::Create().ComputeHash($bytes)
    $hashInt = [BitConverter]::ToInt32($hash, 0)
    
    # Use the hash to seed a temporary random for this specific name
    $tempRandom = New-Object System.Random([Math]::Abs($hashInt))
    
    switch ($NameType) {
        'FirstName' {
            $index = $tempRandom.Next(0, $script:FirstNames.Count)
            return $script:FirstNames[$index]
        }
        'LastName' {
            $index = $tempRandom.Next(0, $script:LastNames.Count)
            return $script:LastNames[$index]
        }
        'FullName' {
            $firstIndex = $tempRandom.Next(0, $script:FirstNames.Count)
            $lastIndex = $tempRandom.Next(0, $script:LastNames.Count)
            return "$($script:FirstNames[$firstIndex]) $($script:LastNames[$lastIndex])"
        }
    }
}

#endregion

#region DN and SamAccountName Mapping

<#
.SYNOPSIS
    Creates a mapping of original DNs to sanitized DNs.
#>
function New-DNMapping {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [array]$Objects,
        
        [Parameter(Mandatory)]
        [string]$SourceBaseDN,
        
        [Parameter(Mandatory)]
        [string]$TargetBaseDN,
        
        [switch]$IsUser
    )
    
    Write-Log "Creating DN mappings for $($Objects.Count) objects..." -Level Information
    
    $mapping = @{}
    
    foreach ($obj in $Objects) {
        $originalDN = $obj.DistinguishedName
        
        # Replace base DN
        $newDN = Convert-DnDomain -DistinguishedName $originalDN -SourceBaseDN $SourceBaseDN -TargetBaseDN $TargetBaseDN
        
        # For users, also sanitize the CN
        if ($IsUser -and $originalDN -match '^CN=([^,]+),(.+)$') {
            $firstName = Get-DeterministicName -OriginalDN $originalDN -NameType FirstName
            $lastName = Get-DeterministicName -OriginalDN $originalDN -NameType LastName
            $newCN = "$firstName $lastName"
            
            $newDN = "CN=$newCN," + $Matches[2]
            $newDN = Convert-DnDomain -DistinguishedName $newDN -SourceBaseDN $SourceBaseDN -TargetBaseDN $TargetBaseDN
        }
        
        $mapping[$originalDN] = $newDN
    }
    
    Write-Log "Created $($mapping.Count) DN mappings" -Level Information
    return $mapping
}

<#
.SYNOPSIS
    Creates a mapping of original samAccountNames to sanitized ones.
#>
function New-SamAccountNameMapping {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [array]$Objects,
        
        [switch]$IsUser
    )
    
    Write-Log "Creating samAccountName mappings for $($Objects.Count) objects..." -Level Information
    
    $mapping = @{}
    $usedNames = @{}
    
    foreach ($obj in $Objects) {
        $originalSam = $obj.samAccountName
        
        if ($IsUser) {
            $firstName = Get-DeterministicName -OriginalDN $obj.DistinguishedName -NameType FirstName
            $lastName = Get-DeterministicName -OriginalDN $obj.DistinguishedName -NameType LastName
            
            # Create sam as firstname.lastname
            $baseSam = "$($firstName.ToLower()).$($lastName.ToLower())"
            $newSam = $baseSam
            $counter = 1
            
            # Handle collisions
            while ($usedNames.ContainsKey($newSam)) {
                $newSam = "$baseSam$counter"
                $counter++
            }
            
            $usedNames[$newSam] = $true
            $mapping[$originalSam] = $newSam
        }
        else {
            # For groups, keep the same name but could add prefix
            $mapping[$originalSam] = $originalSam
        }
    }
    
    Write-Log "Created $($mapping.Count) samAccountName mappings" -Level Information
    return $mapping
}

#endregion

#region User Sanitization

<#
.SYNOPSIS
    Sanitizes user attributes.
#>
function Invoke-UserSanitization {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [array]$Users,
        
        [Parameter(Mandatory)]
        [hashtable]$DNMapping,
        
        [Parameter(Mandatory)]
        [hashtable]$SamMapping,
        
        [Parameter(Mandatory)]
        [object]$Config
    )
    
    Write-Log "Sanitizing $($Users.Count) users..." -Level Information
    
    $sanitized = @()
    $employeeIdFormat = $Config.sanitization.employeeId.format
    $employeeIdStart = $Config.sanitization.employeeId.startNumber
    $targetDomain = $Config.sanitization.email.targetDomain
    $preserveAttributes = $Config.attributes.user.preserve
    
    $counter = 0
    
    foreach ($user in $Users) {
        $counter++
        
        $originalDN = $user.DistinguishedName
        $firstName = Get-DeterministicName -OriginalDN $originalDN -NameType FirstName
        $lastName = Get-DeterministicName -OriginalDN $originalDN -NameType LastName
        $displayName = "$firstName $lastName"
        
        $sanitizedUser = @{
            OriginalDN = $originalDN
            DistinguishedName = $DNMapping[$originalDN]
            samAccountName = $SamMapping[$user.samAccountName]
            givenName = $firstName
            sn = $lastName
            displayName = $displayName
            ParentDN = $user.ParentDN
        }
        
        # Email and UPN
        $emailLocalPart = "$($firstName.ToLower()).$($lastName.ToLower())"
        $sanitizedUser['mail'] = "$emailLocalPart@$targetDomain"
        $sanitizedUser['userPrincipalName'] = "$emailLocalPart@$targetDomain"
        
        # Employee ID
        $sanitizedUser['employeeId'] = $employeeIdFormat -f ($employeeIdStart + $counter)
        
        # Preserve safe attributes
        foreach ($attr in $preserveAttributes) {
            if ($user -is [hashtable]) {
                if ($user.ContainsKey($attr)) {
                    $value = $user[$attr]
                    if ($null -ne $value) {
                        $sanitizedUser[$attr] = $value
                    }
                }
            }
            else {
                if ($user.PSObject.Properties.Name -contains $attr) {
                    $value = $user.$attr
                    if ($null -ne $value) {
                        $sanitizedUser[$attr] = $value
                    }
                }
            }
        }
        
        # Scrub sensitive attributes
        $sanitizedUser['description'] = $null
        $sanitizedUser['info'] = $null
        $sanitizedUser['streetAddress'] = $null
        $sanitizedUser['telephoneNumber'] = $null
        $sanitizedUser['mobile'] = $null
        $sanitizedUser['ipPhone'] = $null
        $sanitizedUser['officePhone'] = $null
        $sanitizedUser['thumbnailPhoto'] = $null
        
        # ProxyAddresses
        $sanitizedUser['proxyAddresses'] = @("SMTP:$emailLocalPart@$targetDomain")
        
        # Manager (will be updated later)
        if ($user.manager) {
            $sanitizedUser['manager'] = $user.manager  # Original, will be remapped
        }
        
        $sanitized += $sanitizedUser
    }
    
    Write-Log "Sanitized $($sanitized.Count) users" -Level Information
    return $sanitized
}

#endregion

#region Group Sanitization

<#
.SYNOPSIS
    Sanitizes group attributes.
#>
function Invoke-GroupSanitization {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [array]$Groups,
        
        [Parameter(Mandatory)]
        [hashtable]$DNMapping,
        
        [Parameter(Mandatory)]
        [hashtable]$SamMapping,
        
        [Parameter(Mandatory)]
        [object]$Config
    )
    
    Write-Log "Sanitizing $($Groups.Count) groups..." -Level Information
    
    $sanitized = @()
    $targetDomain = $Config.sanitization.email.targetDomain
    $preserveAttributes = $Config.attributes.group.preserve
    
    foreach ($group in $Groups) {
        $originalDN = $group.DistinguishedName
        
        $sanitizedGroup = @{
            OriginalDN = $originalDN
            DistinguishedName = $DNMapping[$originalDN]
            samAccountName = $SamMapping[$group.samAccountName]
            ParentDN = $group.ParentDN
        }
        
        # Preserve attributes
        foreach ($attr in $preserveAttributes) {
            if ($group -is [hashtable]) {
                if ($group.ContainsKey($attr)) {
                    $value = $group[$attr]
                    if ($null -ne $value) {
                        $sanitizedGroup[$attr] = $value
                    }
                }
            }
            else {
                if ($group.PSObject.Properties.Name -contains $attr) {
                    $value = $group.$attr
                    if ($null -ne $value) {
                        $sanitizedGroup[$attr] = $value
                    }
                }
            }
        }
        
        # Sanitize mail if present
        if ($group.mail) {
            $sanitizedGroup['mail'] = "$($group.samAccountName.ToLower())@$targetDomain"
        }
        
        # Scrub description
        $sanitizedGroup['description'] = $null
        $sanitizedGroup['info'] = $null
        
        $sanitized += $sanitizedGroup
    }
    
    Write-Log "Sanitized $($sanitized.Count) groups" -Level Information
    return $sanitized
}

#endregion

#region OU Sanitization

<#
.SYNOPSIS
    Sanitizes OU DNs.
#>
function Invoke-OUSanitization {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [array]$OUs,
        
        [Parameter(Mandatory)]
        [string]$SourceBaseDN,
        
        [Parameter(Mandatory)]
        [string]$TargetBaseDN
    )
    
    Write-Log "Sanitizing $($OUs.Count) OUs..." -Level Information
    
    $sanitized = @()
    
    foreach ($ou in $OUs) {
        $originalDN = $ou.DistinguishedName
        $newDN = Convert-DnDomain -DistinguishedName $originalDN -SourceBaseDN $SourceBaseDN -TargetBaseDN $TargetBaseDN
        
        $sanitizedOU = @{
            OriginalDN = $originalDN
            DistinguishedName = $newDN
            Name = $ou.Name
            Description = $ou.Description
            ParentDN = if ($ou.ParentDN) { 
                Convert-DnDomain -DistinguishedName $ou.ParentDN -SourceBaseDN $SourceBaseDN -TargetBaseDN $TargetBaseDN 
            } else { 
                $null 
            }
        }
        
        $sanitized += $sanitizedOU
    }
    
    Write-Log "Sanitized $($OUs.Count) OUs" -Level Information
    return $sanitized
}

#endregion

#region Relationship Sanitization

<#
.SYNOPSIS
    Updates manager relationships with sanitized DNs.
#>
function Update-ManagerRelationships {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [array]$ManagerRelationships,
        
        [Parameter(Mandatory)]
        [hashtable]$DNMapping
    )
    
    Write-Log "Updating $($ManagerRelationships.Count) manager relationships..." -Level Information
    
    $updated = @()
    
    foreach ($rel in $ManagerRelationships) {
        if ($DNMapping.ContainsKey($rel.UserDN) -and $DNMapping.ContainsKey($rel.ManagerDN)) {
            $updated += @{
                UserDN = $DNMapping[$rel.UserDN]
                ManagerDN = $DNMapping[$rel.ManagerDN]
                OriginalUserDN = $rel.UserDN
                OriginalManagerDN = $rel.ManagerDN
            }
        }
        else {
            Write-Verbose "Skipping manager relationship: User or Manager not in DN mapping"
        }
    }
    
    Write-Log "Updated $($updated.Count) manager relationships" -Level Information
    return $updated
}

<#
.SYNOPSIS
    Updates group memberships with sanitized DNs.
#>
function Update-GroupMemberships {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [array]$Memberships,
        
        [Parameter(Mandatory)]
        [hashtable]$DNMapping
    )
    
    Write-Log "Updating group memberships..." -Level Information
    
    $updated = @()
    
    foreach ($membership in $Memberships) {
        if (-not $DNMapping.ContainsKey($membership.GroupDN)) {
            Write-Verbose "Group DN not in mapping: $($membership.GroupDN)"
            continue
        }
        
        $newMembers = @()
        $skippedCount = 0
        
        foreach ($memberDN in $membership.Members) {
            if ($DNMapping.ContainsKey($memberDN)) {
                $newMembers += $DNMapping[$memberDN]
            }
            else {
                $skippedCount++
                Write-Verbose "Member DN not in mapping: $memberDN"
            }
        }
        
        if ($newMembers.Count -gt 0) {
            $updated += @{
                GroupDN = $DNMapping[$membership.GroupDN]
                Members = $newMembers
                OriginalGroupDN = $membership.GroupDN
                SkippedMembers = $skippedCount
            }
        }
    }
    
    Write-Log "Updated $($updated.Count) group memberships" -Level Information
    return $updated
}

#endregion

#region Full Sanitization Orchestration

<#
.SYNOPSIS
    Performs full sanitization of exported AD data.
#>
function Invoke-FullSanitization {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$ExportData,
        
        [Parameter(Mandatory)]
        [object]$Config
    )
    
    Write-Log "=== Starting Full Sanitization ===" -Level Information
    
    # Initialize
    Initialize-RandomGenerator -Seed $Config.sanitization.seed
    
    $firstNamesFile = Join-Path $PSScriptRoot ".." $Config.sanitization.names.firstNamesFile
    $lastNamesFile = Join-Path $PSScriptRoot ".." $Config.sanitization.names.lastNamesFile
    
    Initialize-NameDictionaries -FirstNamesFile $firstNamesFile -LastNamesFile $lastNamesFile
    
    # Create mappings
    Write-Log "Creating DN and samAccountName mappings..." -Level Information
    
    $sourceBaseDN = $Config.domains.source.baseDN
    $targetBaseDN = $Config.domains.target.baseDN
    
    $allObjects = @()
    $allObjects += $ExportData.Users
    $allObjects += $ExportData.Groups
    
    $dnMapping = @{}
    $samMapping = @{}
    
    # Map OUs first
    $ouMapping = New-DNMapping -Objects $ExportData.OUs -SourceBaseDN $sourceBaseDN -TargetBaseDN $targetBaseDN
    $dnMapping += $ouMapping
    
    # Map Users
    $userDNMapping = New-DNMapping -Objects $ExportData.Users -SourceBaseDN $sourceBaseDN -TargetBaseDN $targetBaseDN -IsUser
    $dnMapping += $userDNMapping
    
    $userSamMapping = New-SamAccountNameMapping -Objects $ExportData.Users -IsUser
    $samMapping += $userSamMapping
    
    # Map Groups
    $groupDNMapping = New-DNMapping -Objects $ExportData.Groups -SourceBaseDN $sourceBaseDN -TargetBaseDN $targetBaseDN
    $dnMapping += $groupDNMapping
    
    $groupSamMapping = New-SamAccountNameMapping -Objects $ExportData.Groups
    $samMapping += $groupSamMapping
    
    # Sanitize objects
    $sanitizedOUs = Invoke-OUSanitization -OUs $ExportData.OUs -SourceBaseDN $sourceBaseDN -TargetBaseDN $targetBaseDN
    $sanitizedUsers = Invoke-UserSanitization -Users $ExportData.Users -DNMapping $dnMapping -SamMapping $samMapping -Config $Config
    $sanitizedGroups = Invoke-GroupSanitization -Groups $ExportData.Groups -DNMapping $dnMapping -SamMapping $samMapping -Config $Config
    
    # Update relationships
    $sanitizedManagers = Update-ManagerRelationships -ManagerRelationships $ExportData.ManagerRelationships -DNMapping $dnMapping
    $sanitizedMemberships = Update-GroupMemberships -Memberships $ExportData.GroupMemberships -DNMapping $dnMapping
    
    # Build result
    $result = @{
        OUs = $sanitizedOUs
        Users = $sanitizedUsers
        Groups = $sanitizedGroups
        ManagerRelationships = $sanitizedManagers
        GroupMemberships = $sanitizedMemberships
        Mappings = @{
            DN = $dnMapping
            SamAccountName = $samMapping
        }
        Metadata = @{
            Seed = $Config.sanitization.seed
            SanitizedDate = Get-Date -Format "o"
            SourceBaseDN = $sourceBaseDN
            TargetBaseDN = $targetBaseDN
            Counts = @{
                OUs = $sanitizedOUs.Count
                Users = $sanitizedUsers.Count
                Groups = $sanitizedGroups.Count
                ManagerRelationships = $sanitizedManagers.Count
                GroupMemberships = $sanitizedMemberships.Count
            }
        }
    }
    
    Write-Log "=== Sanitization Complete ===" -Level Information
    Write-Log "Sanitized: $($sanitizedOUs.Count) OUs, $($sanitizedUsers.Count) Users, $($sanitizedGroups.Count) Groups" -Level Information
    
    return $result
}

#endregion

# Export module members
Export-ModuleMember -Function @(
    'Initialize-NameDictionaries',
    'Initialize-RandomGenerator',
    'Get-DeterministicName',
    'New-DNMapping',
    'New-SamAccountNameMapping',
    'Invoke-UserSanitization',
    'Invoke-GroupSanitization',
    'Invoke-OUSanitization',
    'Update-ManagerRelationships',
    'Update-GroupMemberships',
    'Invoke-FullSanitization'
)
