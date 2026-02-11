#Requires -Version 5.1
#Requires -Modules ActiveDirectory

<#
.SYNOPSIS
    Export module for AD Sanitized Clone - exports OUs, Users, Groups, Contacts with scope control.

.DESCRIPTION
    Exports Active Directory objects from a source domain with advanced filtering and scope control.
    Handles relationships (manager, group membership) and supports dependency resolution.
#>

Import-Module "$PSScriptRoot/Common.psm1" -Force

#region Scope Filtering

<#
.SYNOPSIS
    Tests if an OU matches the include/exclude patterns.
#>
function Test-OUInScope {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$DistinguishedName,
        
        [string[]]$IncludePatterns = @('.*'),
        
        [string[]]$ExcludePatterns = @()
    )
    
    # Check exclude patterns first
    foreach ($pattern in $ExcludePatterns) {
        if ($DistinguishedName -match $pattern) {
            Write-Verbose "OU excluded by pattern '$pattern': $DistinguishedName"
            return $false
        }
    }
    
    # Check include patterns
    foreach ($pattern in $IncludePatterns) {
        if ($DistinguishedName -match $pattern) {
            Write-Verbose "OU included by pattern '$pattern': $DistinguishedName"
            return $true
        }
    }
    
    Write-Verbose "OU not matched by any include pattern: $DistinguishedName"
    return $false
}

<#
.SYNOPSIS
    Tests if a group matches the filtering criteria.
#>
function Test-GroupInScope {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$Group,
        
        [string[]]$InScopeOUDNs,
        
        [switch]$IncludeByOU,
        
        [string[]]$IncludeNamePatterns = @(),
        
        [string[]]$ExcludeNamePatterns = @()
    )
    
    $samAccountName = $Group.samAccountName
    
    # Check exclude patterns first
    foreach ($pattern in $ExcludeNamePatterns) {
        if ($samAccountName -match $pattern) {
            Write-Verbose "Group excluded by name pattern '$pattern': $samAccountName"
            return $false
        }
    }
    
    # Check if in-scope by OU
    if ($IncludeByOU) {
        $parentDN = Get-ParentDN -DistinguishedName $Group.DistinguishedName
        $inScopeOU = $false
        
        foreach ($ouDN in $InScopeOUDNs) {
            if ($parentDN -eq $ouDN -or $parentDN -like "*,$ouDN") {
                $inScopeOU = $true
                break
            }
        }
        
        if ($inScopeOU) {
            return $true
        }
    }
    
    # Check include name patterns
    if ($IncludeNamePatterns.Count -gt 0) {
        foreach ($pattern in $IncludeNamePatterns) {
            if ($samAccountName -match $pattern) {
                Write-Verbose "Group included by name pattern '$pattern': $samAccountName"
                return $true
            }
        }
    }
    else {
        # If no patterns specified and IncludeByOU is false, include all
        return $true
    }
    
    return $false
}

<#
.SYNOPSIS
    Tests if a user matches the filtering criteria.
#>
function Test-UserInScope {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [object]$User,
        
        [string[]]$InScopeOUDNs,
        
        [switch]$IncludeByOU,
        
        [string]$IncludeByFilter,
        
        [switch]$ExcludeDisabled,
        
        [string[]]$ExcludeNamePatterns = @()
    )
    
    $samAccountName = $User.samAccountName
    
    # Check exclude patterns
    foreach ($pattern in $ExcludeNamePatterns) {
        if ($samAccountName -match $pattern) {
            Write-Verbose "User excluded by name pattern '$pattern': $samAccountName"
            return $false
        }
    }
    
    # Check disabled exclusion
    if ($ExcludeDisabled -and -not $User.Enabled) {
        Write-Verbose "User excluded (disabled): $samAccountName"
        return $false
    }
    
    # Check if in-scope by OU
    if ($IncludeByOU) {
        $parentDN = Get-ParentDN -DistinguishedName $User.DistinguishedName
        $inScopeOU = $false
        
        foreach ($ouDN in $InScopeOUDNs) {
            if ($parentDN -eq $ouDN -or $parentDN -like "*,$ouDN") {
                $inScopeOU = $true
                break
            }
        }
        
        return $inScopeOU
    }
    
    # If not filtering by OU, include
    return $true
}

#endregion

#region Export Functions

<#
.SYNOPSIS
    Exports Organizational Units from AD.
#>
function Export-ADOrganizationalUnits {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Server,
        
        [string[]]$BaseDNs,
        
        [string[]]$IncludeOUPatterns = @('.*'),
        
        [string[]]$ExcludeOUPatterns = @(),
        
        [System.Management.Automation.PSCredential]$Credential
    )
    
    Write-Log "Exporting Organizational Units..." -Level Information
    
    $allOUs = @()
    $adParams = @{
        Server = $Server
        Filter = '*'
        Properties = @('DistinguishedName', 'Name', 'Description', 'ProtectedFromAccidentalDeletion')
    }
    
    if ($Credential) {
        $adParams['Credential'] = $Credential
    }
    
    foreach ($baseDN in $BaseDNs) {
        Write-Log "Scanning OU tree: $baseDN" -Level Information
        
        try {
            $adParams['SearchBase'] = $baseDN
            $ous = Get-ADOrganizationalUnit @adParams
            
            foreach ($ou in $ous) {
                if (Test-OUInScope -DistinguishedName $ou.DistinguishedName -IncludePatterns $IncludeOUPatterns -ExcludePatterns $ExcludeOUPatterns) {
                    $allOUs += @{
                        DistinguishedName = $ou.DistinguishedName
                        Name = $ou.Name
                        Description = $ou.Description
                        ParentDN = Get-ParentDN -DistinguishedName $ou.DistinguishedName
                    }
                }
            }
        }
        catch {
            Write-Log "Error exporting OUs from $baseDN : $_" -Level Error
        }
    }
    
    # Sort by DN depth (parents first)
    $sorted = $allOUs | Sort-Object { ($_.DistinguishedName -split ',').Count }
    
    Write-Log "Exported $($sorted.Count) OUs" -Level Information
    return $sorted
}

<#
.SYNOPSIS
    Exports users from AD with scope control.
#>
function Export-ADUsers {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Server,
        
        [string[]]$BaseDNs,
        
        [string[]]$InScopeOUDNs,
        
        [string[]]$AttributesToExport,
        
        [switch]$IncludeByOU,
        
        [string]$IncludeByFilter = "(&(objectClass=user)(objectCategory=person))",
        
        [switch]$ExcludeDisabled,
        
        [string[]]$ExcludeNamePatterns = @(),
        
        [System.Management.Automation.PSCredential]$Credential
    )
    
    Write-Log "Exporting Users..." -Level Information
    
    $allUsers = @()
    $adParams = @{
        Server = $Server
        LDAPFilter = $IncludeByFilter
        Properties = $AttributesToExport
    }
    
    if ($Credential) {
        $adParams['Credential'] = $Credential
    }
    
    foreach ($baseDN in $BaseDNs) {
        Write-Log "Scanning users in: $baseDN" -Level Information
        
        try {
            $adParams['SearchBase'] = $baseDN
            $users = Get-ADUser @adParams
            
            Write-Verbose "Found $($users.Count) users in $baseDN"
            
            foreach ($user in $users) {
                if (Test-UserInScope -User $user -InScopeOUDNs $InScopeOUDNs -IncludeByOU:$IncludeByOU -IncludeByFilter $IncludeByFilter -ExcludeDisabled:$ExcludeDisabled -ExcludeNamePatterns $ExcludeNamePatterns) {
                    
                    $userObj = @{
                        DistinguishedName = $user.DistinguishedName
                        samAccountName = $user.samAccountName
                        ParentDN = Get-ParentDN -DistinguishedName $user.DistinguishedName
                    }
                    
                    # Add all exported attributes
                    foreach ($attr in $AttributesToExport) {
                        if ($user.PSObject.Properties.Name -contains $attr) {
                            $userObj[$attr] = $user.$attr
                        }
                    }
                    
                    $allUsers += $userObj
                }
            }
        }
        catch {
            Write-Log "Error exporting users from $baseDN : $_" -Level Error
        }
    }
    
    Write-Log "Exported $($allUsers.Count) users" -Level Information
    return $allUsers
}

<#
.SYNOPSIS
    Exports groups from AD with scope control.
#>
function Export-ADGroups {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Server,
        
        [string[]]$BaseDNs,
        
        [string[]]$InScopeOUDNs,
        
        [string[]]$AttributesToExport,
        
        [switch]$IncludeByOU,
        
        [string[]]$IncludeNamePatterns = @(),
        
        [string[]]$ExcludeNamePatterns = @(),
        
        [System.Management.Automation.PSCredential]$Credential
    )
    
    Write-Log "Exporting Groups..." -Level Information
    
    $allGroups = @()
    $adParams = @{
        Server = $Server
        Filter = '*'
        Properties = $AttributesToExport
    }
    
    if ($Credential) {
        $adParams['Credential'] = $Credential
    }
    
    foreach ($baseDN in $BaseDNs) {
        Write-Log "Scanning groups in: $baseDN" -Level Information
        
        try {
            $adParams['SearchBase'] = $baseDN
            $groups = Get-ADGroup @adParams
            
            Write-Verbose "Found $($groups.Count) groups in $baseDN"
            
            foreach ($group in $groups) {
                if (Test-GroupInScope -Group $group -InScopeOUDNs $InScopeOUDNs -IncludeByOU:$IncludeByOU -IncludeNamePatterns $IncludeNamePatterns -ExcludeNamePatterns $ExcludeNamePatterns) {
                    
                    $groupObj = @{
                        DistinguishedName = $group.DistinguishedName
                        samAccountName = $group.samAccountName
                        ParentDN = Get-ParentDN -DistinguishedName $group.DistinguishedName
                    }
                    
                    # Add all exported attributes
                    foreach ($attr in $AttributesToExport) {
                        if ($group.PSObject.Properties.Name -contains $attr) {
                            $groupObj[$attr] = $group.$attr
                        }
                    }
                    
                    $allGroups += $groupObj
                }
            }
        }
        catch {
            Write-Log "Error exporting groups from $baseDN : $_" -Level Error
        }
    }
    
    Write-Log "Exported $($allGroups.Count) groups" -Level Information
    return $allGroups
}

<#
.SYNOPSIS
    Exports contacts from AD.
#>
function Export-ADContacts {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Server,
        
        [string[]]$BaseDNs,
        
        [string[]]$AttributesToExport,
        
        [System.Management.Automation.PSCredential]$Credential
    )
    
    Write-Log "Exporting Contacts..." -Level Information
    
    $allContacts = @()
    $adParams = @{
        Server = $Server
        LDAPFilter = "(objectClass=contact)"
        Properties = $AttributesToExport
    }
    
    if ($Credential) {
        $adParams['Credential'] = $Credential
    }
    
    foreach ($baseDN in $BaseDNs) {
        try {
            $adParams['SearchBase'] = $baseDN
            $contacts = Get-ADObject @adParams
            
            foreach ($contact in $contacts) {
                $contactObj = @{
                    DistinguishedName = $contact.DistinguishedName
                    Name = $contact.Name
                    ParentDN = Get-ParentDN -DistinguishedName $contact.DistinguishedName
                }
                
                foreach ($attr in $AttributesToExport) {
                    if ($contact.PSObject.Properties.Name -contains $attr) {
                        $contactObj[$attr] = $contact.$attr
                    }
                }
                
                $allContacts += $contactObj
            }
        }
        catch {
            Write-Log "Error exporting contacts from $baseDN : $_" -Level Error
        }
    }
    
    Write-Log "Exported $($allContacts.Count) contacts" -Level Information
    return $allContacts
}

#endregion

#region Relationship Export

<#
.SYNOPSIS
    Builds a manager relationship map.
#>
function Export-ManagerRelationships {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [array]$Users
    )
    
    Write-Log "Building manager relationships..." -Level Information
    
    $relationships = @()
    
    foreach ($user in $Users) {
        if ($user.manager) {
            $relationships += @{
                UserDN = $user.DistinguishedName
                ManagerDN = $user.manager
            }
        }
    }
    
    Write-Log "Found $($relationships.Count) manager relationships" -Level Information
    return $relationships
}

<#
.SYNOPSIS
    Exports group membership relationships.
#>
function Export-GroupMembership {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [array]$Groups,
        
        [Parameter(Mandatory)]
        [string]$Server,
        
        [System.Management.Automation.PSCredential]$Credential
    )
    
    Write-Log "Exporting group memberships..." -Level Information
    
    $memberships = @()
    $processed = 0
    
    foreach ($group in $Groups) {
        $processed++
        
        if ($processed % 50 -eq 0) {
            Write-Progress -Activity "Exporting Group Memberships" -Status "Processing group $processed of $($Groups.Count)" -PercentComplete (($processed / $Groups.Count) * 100)
        }
        
        try {
            $adParams = @{
                Identity = $group.DistinguishedName
                Server = $Server
            }
            
            if ($Credential) {
                $adParams['Credential'] = $Credential
            }
            
            $adGroup = Get-ADGroup @adParams -Properties member
            
            if ($adGroup.member) {
                $memberships += @{
                    GroupDN = $group.DistinguishedName
                    Members = @($adGroup.member)
                }
            }
        }
        catch {
            Write-Log "Error getting members for group $($group.DistinguishedName): $_" -Level Warning
        }
    }
    
    Write-Progress -Activity "Exporting Group Memberships" -Completed
    Write-Log "Exported memberships for $($memberships.Count) groups" -Level Information
    return $memberships
}

#endregion

#region Dependency Resolution

<#
.SYNOPSIS
    Resolves out-of-scope manager dependencies.
#>
function Resolve-ManagerDependencies {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [array]$Users,
        
        [Parameter(Mandatory)]
        [array]$ManagerRelationships,
        
        [Parameter(Mandatory)]
        [ValidateSet('SetNull', 'PullIntoScope', 'Skip')]
        [string]$Strategy,
        
        [Parameter(Mandatory)]
        [string]$Server,
        
        [string[]]$AttributesToExport,
        
        [System.Management.Automation.PSCredential]$Credential
    )
    
    Write-Log "Resolving manager dependencies (Strategy: $Strategy)..." -Level Information
    
    $inScopeUserDNs = $Users | ForEach-Object { $_.DistinguishedName }
    $outOfScopeManagers = @()
    $nulledManagers = @()
    $additionalUsers = @()
    
    foreach ($rel in $ManagerRelationships) {
        if ($rel.ManagerDN -notin $inScopeUserDNs) {
            $outOfScopeManagers += $rel
        }
    }
    
    Write-Log "Found $($outOfScopeManagers.Count) out-of-scope managers" -Level Information
    
    if ($outOfScopeManagers.Count -eq 0) {
        return @{
            ModifiedRelationships = $ManagerRelationships
            AdditionalUsers = @()
            NulledCount = 0
        }
    }
    
    switch ($Strategy) {
        'SetNull' {
            $modifiedRelationships = $ManagerRelationships | Where-Object { $_.ManagerDN -in $inScopeUserDNs }
            $nulledManagers = $ManagerRelationships | Where-Object { $_.ManagerDN -notin $inScopeUserDNs }
            
            Write-Log "Set $($nulledManagers.Count) manager references to null" -Level Information
            
            return @{
                ModifiedRelationships = $modifiedRelationships
                AdditionalUsers = @()
                NulledCount = $nulledManagers.Count
            }
        }
        
        'PullIntoScope' {
            $uniqueManagerDNs = $outOfScopeManagers | Select-Object -ExpandProperty ManagerDN -Unique
            
            Write-Log "Pulling $($uniqueManagerDNs.Count) managers into scope..." -Level Information
            
            foreach ($managerDN in $uniqueManagerDNs) {
                try {
                    $adParams = @{
                        Identity = $managerDN
                        Server = $Server
                        Properties = $AttributesToExport
                    }
                    
                    if ($Credential) {
                        $adParams['Credential'] = $Credential
                    }
                    
                    $manager = Get-ADUser @adParams
                    
                    $userObj = @{
                        DistinguishedName = $manager.DistinguishedName
                        samAccountName = $manager.samAccountName
                        ParentDN = Get-ParentDN -DistinguishedName $manager.DistinguishedName
                        _PulledForDependency = $true
                    }
                    
                    foreach ($attr in $AttributesToExport) {
                        if ($manager.PSObject.Properties.Name -contains $attr) {
                            $userObj[$attr] = $manager.$attr
                        }
                    }
                    
                    $additionalUsers += $userObj
                }
                catch {
                    Write-Log "Failed to pull manager $managerDN : $_" -Level Warning
                }
            }
            
            Write-Log "Pulled $($additionalUsers.Count) additional users into scope" -Level Information
            
            return @{
                ModifiedRelationships = $ManagerRelationships
                AdditionalUsers = $additionalUsers
                NulledCount = 0
            }
        }
        
        'Skip' {
            Write-Log "Skipping manager dependency resolution" -Level Information
            
            return @{
                ModifiedRelationships = $ManagerRelationships
                AdditionalUsers = @()
                NulledCount = 0
            }
        }
    }
}

<#
.SYNOPSIS
    Resolves out-of-scope group member dependencies.
#>
function Resolve-GroupMemberDependencies {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [array]$Users,
        
        [Parameter(Mandatory)]
        [array]$Groups,
        
        [Parameter(Mandatory)]
        [array]$Memberships,
        
        [Parameter(Mandatory)]
        [ValidateSet('SkipMember', 'SkipGroup', 'PullIntoScope')]
        [string]$Strategy
    )
    
    Write-Log "Resolving group member dependencies (Strategy: $Strategy)..." -Level Information
    
    $inScopeObjectDNs = @()
    $inScopeObjectDNs += $Users | ForEach-Object { $_.DistinguishedName }
    $inScopeObjectDNs += $Groups | ForEach-Object { $_.DistinguishedName }
    
    $modifiedMemberships = @()
    $skippedGroups = @()
    $skippedMembers = 0
    
    foreach ($membership in $Memberships) {
        $inScopeMembers = @()
        $outOfScopeMembers = @()
        
        foreach ($member in $membership.Members) {
            if ($member -in $inScopeObjectDNs) {
                $inScopeMembers += $member
            }
            else {
                $outOfScopeMembers += $member
            }
        }
        
        if ($outOfScopeMembers.Count -gt 0) {
            Write-Verbose "Group $($membership.GroupDN) has $($outOfScopeMembers.Count) out-of-scope members"
        }
        
        switch ($Strategy) {
            'SkipMember' {
                if ($inScopeMembers.Count -gt 0) {
                    $modifiedMemberships += @{
                        GroupDN = $membership.GroupDN
                        Members = $inScopeMembers
                        SkippedMembers = $outOfScopeMembers.Count
                    }
                }
                $skippedMembers += $outOfScopeMembers.Count
            }
            
            'SkipGroup' {
                if ($outOfScopeMembers.Count -eq 0) {
                    $modifiedMemberships += $membership
                }
                else {
                    $skippedGroups += $membership.GroupDN
                }
            }
            
            'PullIntoScope' {
                # This would require additional AD queries - not implemented in this version
                # For now, treat as SkipMember
                if ($inScopeMembers.Count -gt 0) {
                    $modifiedMemberships += @{
                        GroupDN = $membership.GroupDN
                        Members = $inScopeMembers
                        SkippedMembers = $outOfScopeMembers.Count
                    }
                }
                $skippedMembers += $outOfScopeMembers.Count
            }
        }
    }
    
    Write-Log "Skipped $skippedMembers out-of-scope members" -Level Information
    if ($skippedGroups.Count -gt 0) {
        Write-Log "Skipped $($skippedGroups.Count) groups due to out-of-scope members" -Level Information
    }
    
    return @{
        ModifiedMemberships = $modifiedMemberships
        SkippedGroups = $skippedGroups
        SkippedMembersCount = $skippedMembers
    }
}

#endregion

# Export module members
Export-ModuleMember -Function @(
    'Test-OUInScope',
    'Test-GroupInScope',
    'Test-UserInScope',
    'Export-ADOrganizationalUnits',
    'Export-ADUsers',
    'Export-ADGroups',
    'Export-ADContacts',
    'Export-ManagerRelationships',
    'Export-GroupMembership',
    'Resolve-ManagerDependencies',
    'Resolve-GroupMemberDependencies'
)
