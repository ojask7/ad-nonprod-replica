#Requires -Modules Pester

BeforeAll {
    Import-Module "$PSScriptRoot/../src/Common.psm1" -Force
    Import-Module "$PSScriptRoot/../src/AdExport.psm1" -Force
}

Describe "AdExport Module Tests" {
    
    Context "OU Scope Testing" {
        It "Should include OU matching include pattern" {
            $dn = "OU=Engineering,OU=Corp,DC=domain,DC=com"
            $result = Test-OUInScope -DistinguishedName $dn -IncludePatterns @("OU=Engineering,.*")
            $result | Should -Be $true
        }
        
        It "Should exclude OU matching exclude pattern" {
            $dn = "OU=Deprecated,OU=Corp,DC=domain,DC=com"
            $result = Test-OUInScope -DistinguishedName $dn -IncludePatterns @(".*") -ExcludePatterns @("OU=Deprecated,.*")
            $result | Should -Be $false
        }
        
        It "Should prioritize exclude over include" {
            $dn = "OU=Test,DC=domain,DC=com"
            $result = Test-OUInScope -DistinguishedName $dn -IncludePatterns @("OU=Test,.*") -ExcludePatterns @("OU=Test,.*")
            $result | Should -Be $false
        }
        
        It "Should include all with wildcard pattern" {
            $dn = "OU=Anything,DC=domain,DC=com"
            $result = Test-OUInScope -DistinguishedName $dn -IncludePatterns @(".*")
            $result | Should -Be $true
        }
    }
    
    Context "Group Scope Testing" {
        It "Should include group by name pattern" {
            $group = @{
                samAccountName = "APP-Engineering"
                DistinguishedName = "CN=APP-Engineering,OU=Groups,DC=domain,DC=com"
            }
            
            $result = Test-GroupInScope -Group $group -InScopeOUDNs @() -IncludeNamePatterns @("^APP-.*")
            $result | Should -Be $true
        }
        
        It "Should exclude group by name pattern" {
            $group = @{
                samAccountName = "Domain Admins"
                DistinguishedName = "CN=Domain Admins,CN=Users,DC=domain,DC=com"
            }
            
            $result = Test-GroupInScope -Group $group -InScopeOUDNs @() -ExcludeNamePatterns @("^Domain Admins$")
            $result | Should -Be $false
        }
        
        It "Should include group by OU when IncludeByOU is set" {
            $group = @{
                samAccountName = "TestGroup"
                DistinguishedName = "CN=TestGroup,OU=InScope,DC=domain,DC=com"
            }
            
            $result = Test-GroupInScope -Group $group -InScopeOUDNs @("OU=InScope,DC=domain,DC=com") -IncludeByOU
            $result | Should -Be $true
        }
        
        It "Should exclude group not in scope OU when IncludeByOU is set" {
            $group = @{
                samAccountName = "TestGroup"
                DistinguishedName = "CN=TestGroup,OU=OutOfScope,DC=domain,DC=com"
            }
            
            $result = Test-GroupInScope -Group $group -InScopeOUDNs @("OU=InScope,DC=domain,DC=com") -IncludeByOU
            $result | Should -Be $false
        }
    }
    
    Context "User Scope Testing" {
        It "Should include enabled user when not excluding disabled" {
            $user = @{
                samAccountName = "jdoe"
                DistinguishedName = "CN=John Doe,OU=Users,DC=domain,DC=com"
                Enabled = $true
            }
            
            $result = Test-UserInScope -User $user -InScopeOUDNs @("OU=Users,DC=domain,DC=com") -IncludeByOU
            $result | Should -Be $true
        }
        
        It "Should exclude disabled user when ExcludeDisabled is set" {
            $user = @{
                samAccountName = "jdoe"
                DistinguishedName = "CN=John Doe,OU=Users,DC=domain,DC=com"
                Enabled = $false
            }
            
            $result = Test-UserInScope -User $user -InScopeOUDNs @("OU=Users,DC=domain,DC=com") -ExcludeDisabled
            $result | Should -Be $false
        }
        
        It "Should exclude user matching exclude pattern" {
            $user = @{
                samAccountName = "admin-jdoe"
                DistinguishedName = "CN=Admin John,OU=Users,DC=domain,DC=com"
                Enabled = $true
            }
            
            $result = Test-UserInScope -User $user -InScopeOUDNs @("OU=Users,DC=domain,DC=com") -ExcludeNamePatterns @("^admin.*")
            $result | Should -Be $false
        }
        
        It "Should include user in scope OU" {
            $user = @{
                samAccountName = "jdoe"
                DistinguishedName = "CN=John Doe,OU=Engineering,OU=Corp,DC=domain,DC=com"
                Enabled = $true
            }
            
            $result = Test-UserInScope -User $user -InScopeOUDNs @("OU=Engineering,OU=Corp,DC=domain,DC=com") -IncludeByOU
            $result | Should -Be $true
        }
    }
    
    Context "Manager Relationships Export" {
        It "Should extract manager relationships from users" {
            $users = @(
                @{
                    DistinguishedName = "CN=User1,DC=domain,DC=com"
                    manager = "CN=Manager1,DC=domain,DC=com"
                },
                @{
                    DistinguishedName = "CN=User2,DC=domain,DC=com"
                    manager = "CN=Manager1,DC=domain,DC=com"
                }
            )
            
            $relationships = Export-ManagerRelationships -Users $users
            
            $relationships.Count | Should -Be 2
            $relationships[0].UserDN | Should -Be "CN=User1,DC=domain,DC=com"
            $relationships[0].ManagerDN | Should -Be "CN=Manager1,DC=domain,DC=com"
        }
        
        It "Should ignore users without managers" {
            $users = @(
                @{
                    DistinguishedName = "CN=User1,DC=domain,DC=com"
                    manager = $null
                },
                @{
                    DistinguishedName = "CN=User2,DC=domain,DC=com"
                    manager = "CN=Manager1,DC=domain,DC=com"
                }
            )
            
            $relationships = Export-ManagerRelationships -Users $users
            
            $relationships.Count | Should -Be 1
        }
    }
    
    Context "Group Member Dependency Resolution" {
        It "Should skip out-of-scope members with SkipMember strategy" {
            $users = @(
                @{ DistinguishedName = "CN=User1,DC=domain,DC=com" }
            )
            
            $groups = @(
                @{ DistinguishedName = "CN=Group1,DC=domain,DC=com" }
            )
            
            $memberships = @(
                @{
                    GroupDN = "CN=Group1,DC=domain,DC=com"
                    Members = @("CN=User1,DC=domain,DC=com", "CN=OutOfScope,DC=domain,DC=com")
                }
            )
            
            $result = Resolve-GroupMemberDependencies -Users $users -Groups $groups -Memberships $memberships -Strategy "SkipMember"
            
            $result.ModifiedMemberships.Count | Should -Be 1
            $result.ModifiedMemberships[0].Members.Count | Should -Be 1
            $result.ModifiedMemberships[0].Members[0] | Should -Be "CN=User1,DC=domain,DC=com"
            $result.SkippedMembersCount | Should -Be 1
        }
        
        It "Should skip group with SkipGroup strategy" {
            $users = @(
                @{ DistinguishedName = "CN=User1,DC=domain,DC=com" }
            )
            
            $groups = @(
                @{ DistinguishedName = "CN=Group1,DC=domain,DC=com" }
            )
            
            $memberships = @(
                @{
                    GroupDN = "CN=Group1,DC=domain,DC=com"
                    Members = @("CN=User1,DC=domain,DC=com", "CN=OutOfScope,DC=domain,DC=com")
                }
            )
            
            $result = Resolve-GroupMemberDependencies -Users $users -Groups $groups -Memberships $memberships -Strategy "SkipGroup"
            
            $result.ModifiedMemberships.Count | Should -Be 0
            $result.SkippedGroups.Count | Should -Be 1
        }
    }
}
