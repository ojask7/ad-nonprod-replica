#Requires -Version 5.1
#Requires -Modules ActiveDirectory

<#
.SYNOPSIS
    Validation module for AD Sanitized Clone - performs data hygiene and structural checks.

.DESCRIPTION
    Validates that imported data maintains structure integrity and contains no
    production PII (emails, phone numbers, etc.). Checks relationships and counts.
#>

Import-Module "$PSScriptRoot/Common.psm1" -Force

#region Hygiene Validation

<#
.SYNOPSIS
    Validates that no production email addresses exist in target domain.
#>
function Test-NoProductionEmails {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Server,
        
        [Parameter(Mandatory)]
        [string]$ProductionDomain,
        
        [Parameter(Mandatory)]
        [string]$SearchBase,
        
        [System.Management.Automation.PSCredential]$Credential
    )
    
    Write-Log "Checking for production email addresses (@$ProductionDomain)..." -Level Information
    
    $issues = @()
    
    try {
        $adParams = @{
            Server = $Server
            SearchBase = $SearchBase
            LDAPFilter = "(mail=*@$ProductionDomain)"
            Properties = @('mail', 'userPrincipalName', 'samAccountName')
            ErrorAction = 'Stop'
        }
        
        if ($Credential) {
            $adParams['Credential'] = $Credential
        }
        
        $usersWithProdEmail = Get-ADUser @adParams
        
        foreach ($user in $usersWithProdEmail) {
            $issues += @{
                Type = 'ProductionEmail'
                Object = $user.samAccountName
                DN = $user.DistinguishedName
                Attribute = 'mail'
                Value = $user.mail
            }
        }
        
        # Check proxyAddresses
        $adParams['LDAPFilter'] = "(proxyAddresses=*@$ProductionDomain)"
        $usersWithProdProxy = Get-ADUser @adParams -Properties proxyAddresses
        
        foreach ($user in $usersWithProdProxy) {
            $prodProxies = $user.proxyAddresses | Where-Object { $_ -like "*@$ProductionDomain" }
            foreach ($proxy in $prodProxies) {
                $issues += @{
                    Type = 'ProductionProxyAddress'
                    Object = $user.samAccountName
                    DN = $user.DistinguishedName
                    Attribute = 'proxyAddresses'
                    Value = $proxy
                }
            }
        }
        
        # Check groups
        $groupParams = @{
            Server = $Server
            SearchBase = $SearchBase
            Filter = "mail -like '*@$ProductionDomain'"
            Properties = @('mail', 'samAccountName')
            ErrorAction = 'Stop'
        }
        
        if ($Credential) {
            $groupParams['Credential'] = $Credential
        }
        
        $groupsWithProdEmail = Get-ADGroup @groupParams
        
        foreach ($group in $groupsWithProdEmail) {
            $issues += @{
                Type = 'ProductionEmail'
                Object = $group.samAccountName
                DN = $group.DistinguishedName
                Attribute = 'mail'
                Value = $group.mail
            }
        }
    }
    catch {
        Write-Log "Error checking for production emails: $_" -Level Error
    }
    
    if ($issues.Count -eq 0) {
        Write-Log "✓ No production email addresses found" -Level Information
    }
    else {
        Write-Log "✗ Found $($issues.Count) production email addresses" -Level Warning
    }
    
    return @{
        Passed = ($issues.Count -eq 0)
        Issues = $issues
    }
}

<#
.SYNOPSIS
    Validates that no phone numbers exist (should be scrubbed).
#>
function Test-NoPhoneNumbers {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Server,
        
        [Parameter(Mandatory)]
        [string]$SearchBase,
        
        [System.Management.Automation.PSCredential]$Credential
    )
    
    Write-Log "Checking for phone numbers..." -Level Information
    
    $issues = @()
    $phoneAttributes = @('telephoneNumber', 'mobile', 'ipPhone', 'otherTelephone', 'homePhone')
    
    try {
        foreach ($attr in $phoneAttributes) {
            $adParams = @{
                Server = $Server
                SearchBase = $SearchBase
                LDAPFilter = "($attr=*)"
                Properties = @($attr, 'samAccountName')
                ErrorAction = 'Stop'
            }
            
            if ($Credential) {
                $adParams['Credential'] = $Credential
            }
            
            $usersWithPhone = Get-ADUser @adParams
            
            foreach ($user in $usersWithPhone) {
                $phoneValue = $user.$attr
                if ($phoneValue -and $phoneValue -match '\d{3,}') {
                    $issues += @{
                        Type = 'PhoneNumber'
                        Object = $user.samAccountName
                        DN = $user.DistinguishedName
                        Attribute = $attr
                        Value = $phoneValue
                    }
                }
            }
        }
    }
    catch {
        Write-Log "Error checking for phone numbers: $_" -Level Error
    }
    
    if ($issues.Count -eq 0) {
        Write-Log "✓ No phone numbers found" -Level Information
    }
    else {
        Write-Log "✗ Found $($issues.Count) phone numbers" -Level Warning
    }
    
    return @{
        Passed = ($issues.Count -eq 0)
        Issues = $issues
    }
}

<#
.SYNOPSIS
    Validates that no photos exist (should be scrubbed).
#>
function Test-NoPhotos {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Server,
        
        [Parameter(Mandatory)]
        [string]$SearchBase,
        
        [System.Management.Automation.PSCredential]$Credential
    )
    
    Write-Log "Checking for thumbnail photos..." -Level Information
    
    $issues = @()
    
    try {
        $adParams = @{
            Server = $Server
            SearchBase = $SearchBase
            LDAPFilter = "(thumbnailPhoto=*)"
            Properties = @('thumbnailPhoto', 'samAccountName')
            ErrorAction = 'Stop'
        }
        
        if ($Credential) {
            $adParams['Credential'] = $Credential
        }
        
        $usersWithPhoto = Get-ADUser @adParams
        
        foreach ($user in $usersWithPhoto) {
            $issues += @{
                Type = 'ThumbnailPhoto'
                Object = $user.samAccountName
                DN = $user.DistinguishedName
                Attribute = 'thumbnailPhoto'
                Value = '[Photo Data Present]'
            }
        }
    }
    catch {
        Write-Log "Error checking for photos: $_" -Level Error
    }
    
    if ($issues.Count -eq 0) {
        Write-Log "✓ No thumbnail photos found" -Level Information
    }
    else {
        Write-Log "✗ Found $($issues.Count) thumbnail photos" -Level Warning
    }
    
    return @{
        Passed = ($issues.Count -eq 0)
        Issues = $issues
    }
}

#endregion

#region Structural Validation

<#
.SYNOPSIS
    Validates OU hierarchy integrity.
#>
function Test-OUHierarchy {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Server,
        
        [Parameter(Mandatory)]
        [string]$SearchBase,
        
        [System.Management.Automation.PSCredential]$Credential
    )
    
    Write-Log "Validating OU hierarchy..." -Level Information
    
    $issues = @()
    
    try {
        $adParams = @{
            Server = $Server
            SearchBase = $SearchBase
            Filter = '*'
            Properties = @('DistinguishedName')
            ErrorAction = 'Stop'
        }
        
        if ($Credential) {
            $adParams['Credential'] = $Credential
        }
        
        $ous = Get-ADOrganizationalUnit @adParams
        
        foreach ($ou in $ous) {
            $parentDN = Get-ParentDN -DistinguishedName $ou.DistinguishedName
            
            if ($parentDN -and $parentDN -ne $SearchBase) {
                # Check if parent exists
                $parentParams = @{
                    Server = $Server
                    Filter = "DistinguishedName -eq '$parentDN'"
                    ErrorAction = 'SilentlyContinue'
                }
                
                if ($Credential) {
                    $parentParams['Credential'] = $Credential
                }
                
                $parent = Get-ADOrganizationalUnit @parentParams
                
                if (-not $parent) {
                    # Check if it's the base DN
                    try {
                        $parentObj = Get-ADObject -Identity $parentDN -Server $Server -ErrorAction SilentlyContinue
                        if (-not $parentObj) {
                            $issues += @{
                                Type = 'OrphanedOU'
                                Object = $ou.DistinguishedName
                                Parent = $parentDN
                                Message = 'Parent OU does not exist'
                            }
                        }
                    }
                    catch {
                        $issues += @{
                            Type = 'OrphanedOU'
                            Object = $ou.DistinguishedName
                            Parent = $parentDN
                            Message = 'Cannot verify parent'
                        }
                    }
                }
            }
        }
    }
    catch {
        Write-Log "Error validating OU hierarchy: $_" -Level Error
    }
    
    if ($issues.Count -eq 0) {
        Write-Log "✓ OU hierarchy is valid" -Level Information
    }
    else {
        Write-Log "✗ Found $($issues.Count) OU hierarchy issues" -Level Warning
    }
    
    return @{
        Passed = ($issues.Count -eq 0)
        Issues = $issues
    }
}

<#
.SYNOPSIS
    Validates manager relationships.
#>
function Test-ManagerRelationships {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Server,
        
        [Parameter(Mandatory)]
        [string]$SearchBase,
        
        [System.Management.Automation.PSCredential]$Credential
    )
    
    Write-Log "Validating manager relationships..." -Level Information
    
    $issues = @()
    $total = 0
    $valid = 0
    
    try {
        $adParams = @{
            Server = $Server
            SearchBase = $SearchBase
            LDAPFilter = "(manager=*)"
            Properties = @('manager', 'samAccountName')
            ErrorAction = 'Stop'
        }
        
        if ($Credential) {
            $adParams['Credential'] = $Credential
        }
        
        $usersWithManager = Get-ADUser @adParams
        $total = $usersWithManager.Count
        
        foreach ($user in $usersWithManager) {
            $managerDN = $user.manager
            
            # Check if manager exists
            try {
                $managerParams = @{
                    Identity = $managerDN
                    Server = $Server
                    ErrorAction = 'Stop'
                }
                
                if ($Credential) {
                    $managerParams['Credential'] = $Credential
                }
                
                $manager = Get-ADUser @managerParams
                $valid++
            }
            catch {
                $issues += @{
                    Type = 'InvalidManager'
                    Object = $user.samAccountName
                    DN = $user.DistinguishedName
                    ManagerDN = $managerDN
                    Message = 'Manager does not exist'
                }
            }
        }
    }
    catch {
        Write-Log "Error validating manager relationships: $_" -Level Error
    }
    
    if ($issues.Count -eq 0 -and $total -gt 0) {
        Write-Log "✓ All $total manager relationships are valid" -Level Information
    }
    elseif ($total -eq 0) {
        Write-Log "⚠ No manager relationships found" -Level Warning
    }
    else {
        Write-Log "✗ Found $($issues.Count) invalid manager relationships out of $total" -Level Warning
    }
    
    return @{
        Passed = ($issues.Count -eq 0)
        Total = $total
        Valid = $valid
        Issues = $issues
    }
}

<#
.SYNOPSIS
    Validates group memberships.
#>
function Test-GroupMemberships {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Server,
        
        [Parameter(Mandatory)]
        [string]$SearchBase,
        
        [System.Management.Automation.PSCredential]$Credential
    )
    
    Write-Log "Validating group memberships..." -Level Information
    
    $issues = @()
    $totalGroups = 0
    $totalMembers = 0
    $invalidMembers = 0
    
    try {
        $adParams = @{
            Server = $Server
            SearchBase = $SearchBase
            Filter = '*'
            Properties = @('member', 'samAccountName')
            ErrorAction = 'Stop'
        }
        
        if ($Credential) {
            $adParams['Credential'] = $Credential
        }
        
        $groups = Get-ADGroup @adParams
        $totalGroups = $groups.Count
        
        foreach ($group in $groups) {
            if ($group.member) {
                foreach ($memberDN in $group.member) {
                    $totalMembers++
                    
                    # Check if member exists
                    try {
                        $memberParams = @{
                            Identity = $memberDN
                            Server = $Server
                            ErrorAction = 'Stop'
                        }
                        
                        if ($Credential) {
                            $memberParams['Credential'] = $Credential
                        }
                        
                        $member = Get-ADObject @memberParams
                    }
                    catch {
                        $invalidMembers++
                        $issues += @{
                            Type = 'InvalidGroupMember'
                            Group = $group.samAccountName
                            GroupDN = $group.DistinguishedName
                            MemberDN = $memberDN
                            Message = 'Member does not exist'
                        }
                    }
                }
            }
        }
    }
    catch {
        Write-Log "Error validating group memberships: $_" -Level Error
    }
    
    if ($issues.Count -eq 0) {
        Write-Log "✓ All $totalMembers group memberships in $totalGroups groups are valid" -Level Information
    }
    else {
        Write-Log "✗ Found $invalidMembers invalid members out of $totalMembers total" -Level Warning
    }
    
    return @{
        Passed = ($issues.Count -eq 0)
        TotalGroups = $totalGroups
        TotalMembers = $totalMembers
        InvalidMembers = $invalidMembers
        Issues = $issues
    }
}

#endregion

#region Full Validation

<#
.SYNOPSIS
    Performs comprehensive validation of target domain.
#>
function Invoke-FullValidation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Server,
        
        [Parameter(Mandatory)]
        [string]$SearchBase,
        
        [Parameter(Mandatory)]
        [string]$ProductionDomain,
        
        [System.Management.Automation.PSCredential]$Credential
    )
    
    Write-Log "=== Starting Full Validation ===" -Level Information
    
    $results = @{
        Timestamp = Get-Date -Format "o"
        Server = $Server
        SearchBase = $SearchBase
        Tests = @{}
        Summary = @{
            TotalTests = 0
            Passed = 0
            Failed = 0
        }
    }
    
    # Hygiene tests
    Write-Log "`n--- Data Hygiene Tests ---" -Level Information
    
    $results.Tests['NoProductionEmails'] = Test-NoProductionEmails -Server $Server -SearchBase $SearchBase -ProductionDomain $ProductionDomain -Credential $Credential
    $results.Summary.TotalTests++
    if ($results.Tests['NoProductionEmails'].Passed) { $results.Summary.Passed++ } else { $results.Summary.Failed++ }
    
    $results.Tests['NoPhoneNumbers'] = Test-NoPhoneNumbers -Server $Server -SearchBase $SearchBase -Credential $Credential
    $results.Summary.TotalTests++
    if ($results.Tests['NoPhoneNumbers'].Passed) { $results.Summary.Passed++ } else { $results.Summary.Failed++ }
    
    $results.Tests['NoPhotos'] = Test-NoPhotos -Server $Server -SearchBase $SearchBase -Credential $Credential
    $results.Summary.TotalTests++
    if ($results.Tests['NoPhotos'].Passed) { $results.Summary.Passed++ } else { $results.Summary.Failed++ }
    
    # Structural tests
    Write-Log "`n--- Structural Integrity Tests ---" -Level Information
    
    $results.Tests['OUHierarchy'] = Test-OUHierarchy -Server $Server -SearchBase $SearchBase -Credential $Credential
    $results.Summary.TotalTests++
    if ($results.Tests['OUHierarchy'].Passed) { $results.Summary.Passed++ } else { $results.Summary.Failed++ }
    
    $results.Tests['ManagerRelationships'] = Test-ManagerRelationships -Server $Server -SearchBase $SearchBase -Credential $Credential
    $results.Summary.TotalTests++
    if ($results.Tests['ManagerRelationships'].Passed) { $results.Summary.Passed++ } else { $results.Summary.Failed++ }
    
    $results.Tests['GroupMemberships'] = Test-GroupMemberships -Server $Server -SearchBase $SearchBase -Credential $Credential
    $results.Summary.TotalTests++
    if ($results.Tests['GroupMemberships'].Passed) { $results.Summary.Passed++ } else { $results.Summary.Failed++ }
    
    Write-Log "`n=== Validation Complete ===" -Level Information
    Write-Log "Total Tests: $($results.Summary.TotalTests), Passed: $($results.Summary.Passed), Failed: $($results.Summary.Failed)" -Level Information
    
    return $results
}

#endregion

# Export module members
Export-ModuleMember -Function @(
    'Test-NoProductionEmails',
    'Test-NoPhoneNumbers',
    'Test-NoPhotos',
    'Test-OUHierarchy',
    'Test-ManagerRelationships',
    'Test-GroupMemberships',
    'Invoke-FullValidation'
)
