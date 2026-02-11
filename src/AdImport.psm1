#Requires -Version 5.1
#Requires -Modules ActiveDirectory

<#
.SYNOPSIS
    Import module for AD Sanitized Clone - safely imports sanitized data into DEV domain.

.DESCRIPTION
    Imports OUs, Users, Groups into target domain with strong safety guardrails.
    Never runs against production. Requires explicit allowlist confirmation.
#>

Import-Module "$PSScriptRoot/Common.psm1" -Force

#region Safety Checks

<#
.SYNOPSIS
    Performs comprehensive safety checks before import.
#>
function Test-ImportSafety {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$TargetDomain,
        
        [Parameter(Mandatory)]
        [string]$TargetServer,
        
        [Parameter(Mandatory)]
        [string[]]$Allowlist,
        
        [switch]$Force
    )
    
    Write-Log "=== SAFETY CHECK ===" -Level Information
    Write-Log "Target Domain: $TargetDomain" -Level Information
    Write-Log "Target Server: $TargetServer" -Level Information
    Write-Log "Allowlist: $($Allowlist -join ', ')" -Level Information
    
    # Check 1: Domain allowlist
    if (-not (Test-TargetDomainAllowed -TargetDomain $TargetDomain -Allowlist $Allowlist)) {
        Write-Log "SAFETY CHECK FAILED: Target domain not in allowlist" -Level Error
        return $false
    }
    
    # Check 2: DC connectivity
    if (-not (Test-DomainController -Server $TargetServer)) {
        Write-Log "SAFETY CHECK FAILED: Cannot connect to target DC" -Level Error
        return $false
    }
    
    # Check 3: Verify we're not pointing at production
    $productionIndicators = @('domain.com', 'prod', 'production')
    foreach ($indicator in $productionIndicators) {
        if ($TargetDomain -like "*$indicator*" -and $TargetDomain -notlike "*dev*" -and $TargetDomain -notlike "*test*") {
            Write-Log "SAFETY CHECK WARNING: Domain name contains '$indicator' - possible production domain!" -Level Warning
            if (-not $Force) {
                Write-Log "SAFETY CHECK FAILED: Use -Force to override (NOT RECOMMENDED)" -Level Error
                return $false
            }
        }
    }
    
    Write-Log "=== SAFETY CHECK PASSED ===" -Level Information
    return $true
}

<#
.SYNOPSIS
    Prompts for confirmation before import.
#>
function Confirm-ImportOperation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$TargetDomain,
        
        [Parameter(Mandatory)]
        [object]$ImportData,
        
        [switch]$NoConfirm
    )
    
    if ($NoConfirm) {
        Write-Log "Skipping confirmation (NoConfirm flag set)" -Level Warning
        return $true
    }
    
    Write-Host "`n============================================" -ForegroundColor Yellow
    Write-Host "  IMPORT CONFIRMATION REQUIRED" -ForegroundColor Yellow
    Write-Host "============================================" -ForegroundColor Yellow
    Write-Host "Target Domain: $TargetDomain" -ForegroundColor Cyan
    Write-Host "OUs to create: $($ImportData.OUs.Count)" -ForegroundColor Cyan
    Write-Host "Users to create: $($ImportData.Users.Count)" -ForegroundColor Cyan
    Write-Host "Groups to create: $($ImportData.Groups.Count)" -ForegroundColor Cyan
    Write-Host "============================================`n" -ForegroundColor Yellow
    
    $response = Read-Host "Type 'YES' to proceed with import"
    
    if ($response -ne 'YES') {
        Write-Log "Import cancelled by user" -Level Warning
        return $false
    }
    
    Write-Log "Import confirmed by user" -Level Information
    return $true
}

#endregion

#region OU Import

<#
.SYNOPSIS
    Imports Organizational Units into target domain.
#>
function Import-ADOrganizationalUnits {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [array]$OUs,
        
        [Parameter(Mandatory)]
        [string]$Server,
        
        [switch]$DryRun,
        
        [System.Management.Automation.PSCredential]$Credential
    )
    
    Write-Log "Importing $($OUs.Count) Organizational Units..." -Level Information
    
    $created = 0
    $skipped = 0
    $errors = 0
    
    # Sort by depth (create parents first)
    $sorted = $OUs | Sort-Object { ($_.DistinguishedName -split ',').Count }
    
    foreach ($ou in $sorted) {
        try {
            # Check if OU already exists
            $adParams = @{
                Server = $Server
                Filter = "DistinguishedName -eq '$($ou.DistinguishedName)'"
                ErrorAction = 'SilentlyContinue'
            }
            
            if ($Credential) {
                $adParams['Credential'] = $Credential
            }
            
            $existing = Get-ADOrganizationalUnit @adParams
            
            if ($existing) {
                Write-Verbose "OU already exists: $($ou.DistinguishedName)"
                $skipped++
                continue
            }
            
            if ($DryRun) {
                Write-Host "[DRY RUN] Would create OU: $($ou.DistinguishedName)" -ForegroundColor Yellow
                $created++
            }
            else {
                $newOuParams = @{
                    Name = $ou.Name
                    Path = $ou.ParentDN
                    Server = $Server
                    ErrorAction = 'Stop'
                }
                
                if ($ou.Description) {
                    $newOuParams['Description'] = $ou.Description
                }
                
                if ($Credential) {
                    $newOuParams['Credential'] = $Credential
                }
                
                New-ADOrganizationalUnit @newOuParams
                Write-Verbose "Created OU: $($ou.DistinguishedName)"
                $created++
            }
        }
        catch {
            Write-Log "Error creating OU $($ou.DistinguishedName): $_" -Level Error
            $errors++
        }
    }
    
    Write-Log "OU Import: $created created, $skipped skipped, $errors errors" -Level Information
    
    return @{
        Created = $created
        Skipped = $skipped
        Errors = $errors
    }
}

#endregion

#region User Import

<#
.SYNOPSIS
    Generates a secure random password.
#>
function New-RandomPassword {
    [CmdletBinding()]
    param(
        [int]$Length = 24
    )
    
    $lowercase = 'abcdefghijklmnopqrstuvwxyz'
    $uppercase = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'
    $numbers = '0123456789'
    $special = '!@#$%^&*'
    
    $all = $lowercase + $uppercase + $numbers + $special
    
    $password = ''
    $random = New-Object System.Random
    
    # Ensure at least one of each type
    $password += $lowercase[$random.Next(0, $lowercase.Length)]
    $password += $uppercase[$random.Next(0, $uppercase.Length)]
    $password += $numbers[$random.Next(0, $numbers.Length)]
    $password += $special[$random.Next(0, $special.Length)]
    
    # Fill the rest randomly
    for ($i = 4; $i -lt $Length; $i++) {
        $password += $all[$random.Next(0, $all.Length)]
    }
    
    # Shuffle
    $passwordArray = $password.ToCharArray()
    $n = $passwordArray.Length
    while ($n -gt 1) {
        $n--
        $k = $random.Next($n + 1)
        $temp = $passwordArray[$k]
        $passwordArray[$k] = $passwordArray[$n]
        $passwordArray[$n] = $temp
    }
    
    return -join $passwordArray
}

<#
.SYNOPSIS
    Imports users into target domain.
#>
function Import-ADUsers {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [array]$Users,
        
        [Parameter(Mandatory)]
        [string]$Server,
        
        [Parameter(Mandatory)]
        [string]$TargetBaseDN,
        
        [int]$PasswordLength = 24,
        
        [switch]$DryRun,
        
        [System.Management.Automation.PSCredential]$Credential
    )
    
    Write-Log "Importing $($Users.Count) Users..." -Level Information
    
    $created = 0
    $skipped = 0
    $errors = 0
    
    foreach ($user in $Users) {
        try {
            # Check if user already exists
            $adParams = @{
                Server = $Server
                Filter = "samAccountName -eq '$($user.samAccountName)'"
                ErrorAction = 'SilentlyContinue'
            }
            
            if ($Credential) {
                $adParams['Credential'] = $Credential
            }
            
            $existing = Get-ADUser @adParams
            
            if ($existing) {
                Write-Verbose "User already exists: $($user.samAccountName)"
                $skipped++
                continue
            }
            
            if ($DryRun) {
                Write-Host "[DRY RUN] Would create user: $($user.samAccountName) in $($user.ParentDN)" -ForegroundColor Yellow
                $created++
            }
            else {
                # Generate random password
                $password = New-RandomPassword -Length $PasswordLength
                $securePassword = ConvertTo-SecureString $password -AsPlainText -Force
                
                # Build user parameters
                $newUserParams = @{
                    Name = $user.displayName
                    SamAccountName = $user.samAccountName
                    UserPrincipalName = $user.userPrincipalName
                    GivenName = $user.givenName
                    Surname = $user.sn
                    DisplayName = $user.displayName
                    Path = $user.ParentDN
                    Server = $Server
                    AccountPassword = $securePassword
                    Enabled = if ($null -ne $user.enabled) { $user.enabled } else { $true }
                    ChangePasswordAtLogon = $true
                    ErrorAction = 'Stop'
                }
                
                # Add optional attributes
                if ($user.mail) { $newUserParams['EmailAddress'] = $user.mail }
                if ($user.department) { $newUserParams['Department'] = $user.department }
                if ($user.title) { $newUserParams['Title'] = $user.title }
                if ($user.company) { $newUserParams['Company'] = $user.company }
                if ($user.office) { $newUserParams['Office'] = $user.office }
                if ($user.employeeId) { $newUserParams['EmployeeID'] = $user.employeeId }
                
                if ($Credential) {
                    $newUserParams['Credential'] = $Credential
                }
                
                New-ADUser @newUserParams
                
                # Set additional attributes that can't be set on creation
                $setParams = @{
                    Identity = $user.samAccountName
                    Server = $Server
                    ErrorAction = 'Stop'
                }
                
                if ($Credential) {
                    $setParams['Credential'] = $Credential
                }
                
                $replaceHash = @{}
                
                if ($user.proxyAddresses) {
                    $replaceHash['proxyAddresses'] = $user.proxyAddresses
                }
                
                # Extension attributes
                for ($i = 1; $i -le 15; $i++) {
                    $attrName = "extensionAttribute$i"
                    if ($user.ContainsKey($attrName) -and $user[$attrName]) {
                        $replaceHash[$attrName] = $user[$attrName]
                    }
                }
                
                if ($replaceHash.Count -gt 0) {
                    $setParams['Replace'] = $replaceHash
                    Set-ADUser @setParams
                }
                
                Write-Verbose "Created user: $($user.samAccountName)"
                $created++
            }
        }
        catch {
            Write-Log "Error creating user $($user.samAccountName): $_" -Level Error
            $errors++
        }
    }
    
    Write-Log "User Import: $created created, $skipped skipped, $errors errors" -Level Information
    
    return @{
        Created = $created
        Skipped = $skipped
        Errors = $errors
    }
}

#endregion

#region Group Import

<#
.SYNOPSIS
    Imports groups into target domain.
#>
function Import-ADGroups {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [array]$Groups,
        
        [Parameter(Mandatory)]
        [string]$Server,
        
        [switch]$DryRun,
        
        [System.Management.Automation.PSCredential]$Credential
    )
    
    Write-Log "Importing $($Groups.Count) Groups..." -Level Information
    
    $created = 0
    $skipped = 0
    $errors = 0
    
    foreach ($group in $Groups) {
        try {
            # Check if group already exists
            $adParams = @{
                Server = $Server
                Filter = "samAccountName -eq '$($group.samAccountName)'"
                ErrorAction = 'SilentlyContinue'
            }
            
            if ($Credential) {
                $adParams['Credential'] = $Credential
            }
            
            $existing = Get-ADGroup @adParams
            
            if ($existing) {
                Write-Verbose "Group already exists: $($group.samAccountName)"
                $skipped++
                continue
            }
            
            if ($DryRun) {
                Write-Host "[DRY RUN] Would create group: $($group.samAccountName) in $($group.ParentDN)" -ForegroundColor Yellow
                $created++
            }
            else {
                $newGroupParams = @{
                    Name = $group.samAccountName
                    SamAccountName = $group.samAccountName
                    GroupScope = if ($group.groupScope) { $group.groupScope } else { 'Global' }
                    GroupCategory = if ($group.groupCategory) { $group.groupCategory } else { 'Security' }
                    Path = $group.ParentDN
                    Server = $Server
                    ErrorAction = 'Stop'
                }
                
                if ($group.description) {
                    $newGroupParams['Description'] = $group.description
                }
                
                if ($Credential) {
                    $newGroupParams['Credential'] = $Credential
                }
                
                New-ADGroup @newGroupParams
                
                # Set mail if present
                if ($group.mail) {
                    $setParams = @{
                        Identity = $group.samAccountName
                        Server = $Server
                        Replace = @{ mail = $group.mail }
                        ErrorAction = 'Stop'
                    }
                    
                    if ($Credential) {
                        $setParams['Credential'] = $Credential
                    }
                    
                    Set-ADGroup @setParams
                }
                
                Write-Verbose "Created group: $($group.samAccountName)"
                $created++
            }
        }
        catch {
            Write-Log "Error creating group $($group.samAccountName): $_" -Level Error
            $errors++
        }
    }
    
    Write-Log "Group Import: $created created, $skipped skipped, $errors errors" -Level Information
    
    return @{
        Created = $created
        Skipped = $skipped
        Errors = $errors
    }
}

#endregion

#region Membership Import

<#
.SYNOPSIS
    Imports group memberships.
#>
function Import-GroupMemberships {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [array]$Memberships,
        
        [Parameter(Mandatory)]
        [string]$Server,
        
        [int]$BatchSize = 100,
        
        [int]$RetryAttempts = 3,
        
        [int]$RetryDelaySeconds = 5,
        
        [switch]$DryRun,
        
        [System.Management.Automation.PSCredential]$Credential
    )
    
    Write-Log "Importing memberships for $($Memberships.Count) groups..." -Level Information
    
    $successful = 0
    $errors = 0
    $processed = 0
    
    foreach ($membership in $Memberships) {
        $processed++
        
        if ($processed % 10 -eq 0) {
            Write-Progress -Activity "Importing Group Memberships" -Status "Processing group $processed of $($Memberships.Count)" -PercentComplete (($processed / $Memberships.Count) * 100)
        }
        
        if ($DryRun) {
            Write-Host "[DRY RUN] Would add $($membership.Members.Count) members to group: $($membership.GroupDN)" -ForegroundColor Yellow
            $successful++
            continue
        }
        
        # Process in batches
        $batches = @()
        for ($i = 0; $i -lt $membership.Members.Count; $i += $BatchSize) {
            $end = [Math]::Min($i + $BatchSize, $membership.Members.Count)
            $batches += ,@($membership.Members[$i..($end-1)])
        }
        
        $groupSuccess = $true
        
        foreach ($batch in $batches) {
            $attempt = 0
            $batchSuccess = $false
            
            while ($attempt -lt $RetryAttempts -and -not $batchSuccess) {
                $attempt++
                
                try {
                    $addParams = @{
                        Identity = $membership.GroupDN
                        Members = $batch
                        Server = $Server
                        ErrorAction = 'Stop'
                    }
                    
                    if ($Credential) {
                        $addParams['Credential'] = $Credential
                    }
                    
                    Add-ADGroupMember @addParams
                    $batchSuccess = $true
                    Write-Verbose "Added batch of $($batch.Count) members to $($membership.GroupDN)"
                }
                catch {
                    if ($attempt -lt $RetryAttempts) {
                        Write-Log "Retry $attempt/$RetryAttempts for group $($membership.GroupDN): $_" -Level Warning
                        Start-Sleep -Seconds $RetryDelaySeconds
                    }
                    else {
                        Write-Log "Failed to add members to group $($membership.GroupDN) after $RetryAttempts attempts: $_" -Level Error
                        $groupSuccess = $false
                    }
                }
            }
        }
        
        if ($groupSuccess) {
            $successful++
        }
        else {
            $errors++
        }
    }
    
    Write-Progress -Activity "Importing Group Memberships" -Completed
    Write-Log "Membership Import: $successful successful, $errors errors" -Level Information
    
    return @{
        Successful = $successful
        Errors = $errors
    }
}

#endregion

#region Manager Import

<#
.SYNOPSIS
    Imports manager relationships.
#>
function Import-ManagerRelationships {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [array]$ManagerRelationships,
        
        [Parameter(Mandatory)]
        [string]$Server,
        
        [switch]$DryRun,
        
        [System.Management.Automation.PSCredential]$Credential
    )
    
    Write-Log "Importing $($ManagerRelationships.Count) manager relationships..." -Level Information
    
    $successful = 0
    $errors = 0
    
    foreach ($rel in $ManagerRelationships) {
        try {
            if ($DryRun) {
                Write-Host "[DRY RUN] Would set manager for $($rel.UserDN) to $($rel.ManagerDN)" -ForegroundColor Yellow
                $successful++
            }
            else {
                $setParams = @{
                    Identity = $rel.UserDN
                    Manager = $rel.ManagerDN
                    Server = $Server
                    ErrorAction = 'Stop'
                }
                
                if ($Credential) {
                    $setParams['Credential'] = $Credential
                }
                
                Set-ADUser @setParams
                Write-Verbose "Set manager for $($rel.UserDN)"
                $successful++
            }
        }
        catch {
            Write-Log "Error setting manager for $($rel.UserDN): $_" -Level Error
            $errors++
        }
    }
    
    Write-Log "Manager Import: $successful successful, $errors errors" -Level Information
    
    return @{
        Successful = $successful
        Errors = $errors
    }
}

#endregion

# Export module members
Export-ModuleMember -Function @(
    'Test-ImportSafety',
    'Confirm-ImportOperation',
    'Import-ADOrganizationalUnits',
    'Import-ADUsers',
    'Import-ADGroups',
    'Import-GroupMemberships',
    'Import-ManagerRelationships',
    'New-RandomPassword'
)
