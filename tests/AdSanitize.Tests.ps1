#Requires -Modules Pester

BeforeAll {
    Import-Module "$PSScriptRoot/../src/Common.psm1" -Force
    Import-Module "$PSScriptRoot/../src/AdSanitize.psm1" -Force
    
    # Create temporary name files
    $script:firstNamesFile = Join-Path $TestDrive "first-names.txt"
    $script:lastNamesFile = Join-Path $TestDrive "last-names.txt"
    
    @("John", "Jane", "Bob", "Alice", "Charlie") | Set-Content $script:firstNamesFile
    @("Smith", "Doe", "Johnson", "Williams", "Brown") | Set-Content $script:lastNamesFile
}

Describe "AdSanitize Module Tests" {
    
    Context "Name Dictionary Initialization" {
        It "Should load name dictionaries" {
            { Initialize-NameDictionaries -FirstNamesFile $script:firstNamesFile -LastNamesFile $script:lastNamesFile } | Should -Not -Throw
        }
        
        It "Should throw if files not found" {
            { Initialize-NameDictionaries -FirstNamesFile "nonexistent.txt" -LastNamesFile $script:lastNamesFile } | Should -Throw
        }
    }
    
    Context "Random Generator Initialization" {
        It "Should initialize with seed" {
            { Initialize-RandomGenerator -Seed 12345 } | Should -Not -Throw
        }
    }
    
    Context "Deterministic Name Generation" {
        BeforeEach {
            Initialize-NameDictionaries -FirstNamesFile $script:firstNamesFile -LastNamesFile $script:lastNamesFile
            Initialize-RandomGenerator -Seed 12345
        }
        
        It "Should generate first name" {
            $name = Get-DeterministicName -OriginalDN "CN=Test,DC=domain,DC=com" -NameType FirstName
            $name | Should -BeIn @("John", "Jane", "Bob", "Alice", "Charlie")
        }
        
        It "Should generate last name" {
            $name = Get-DeterministicName -OriginalDN "CN=Test,DC=domain,DC=com" -NameType LastName
            $name | Should -BeIn @("Smith", "Doe", "Johnson", "Williams", "Brown")
        }
        
        It "Should generate full name" {
            $name = Get-DeterministicName -OriginalDN "CN=Test,DC=domain,DC=com" -NameType FullName
            $name | Should -Match '^\w+ \w+$'
        }
        
        It "Should be deterministic (same input = same output)" {
            $dn = "CN=Test User,OU=Users,DC=domain,DC=com"
            
            Initialize-RandomGenerator -Seed 12345
            $name1 = Get-DeterministicName -OriginalDN $dn -NameType FullName
            
            Initialize-RandomGenerator -Seed 12345
            $name2 = Get-DeterministicName -OriginalDN $dn -NameType FullName
            
            $name1 | Should -Be $name2
        }
        
        It "Should generate different names for different DNs" {
            $dn1 = "CN=User1,DC=domain,DC=com"
            $dn2 = "CN=User2,DC=domain,DC=com"
            
            $name1 = Get-DeterministicName -OriginalDN $dn1 -NameType FullName
            $name2 = Get-DeterministicName -OriginalDN $dn2 -NameType FullName
            
            # Very unlikely to be the same (5x5=25 combinations)
            $name1 | Should -Not -Be $name2
        }
    }
    
    Context "DN Mapping" {
        BeforeEach {
            Initialize-NameDictionaries -FirstNamesFile $script:firstNamesFile -LastNamesFile $script:lastNamesFile
            Initialize-RandomGenerator -Seed 12345
        }
        
        It "Should create OU DN mapping" {
            $ous = @(
                @{ DistinguishedName = "OU=Corp,DC=domain,DC=com"; Name = "Corp" }
                @{ DistinguishedName = "OU=Users,DC=domain,DC=com"; Name = "Users" }
            )
            
            $mapping = New-DNMapping -Objects $ous -SourceBaseDN "DC=domain,DC=com" -TargetBaseDN "DC=dev,DC=domain,DC=com"
            
            $mapping.Count | Should -Be 2
            $mapping["OU=Corp,DC=domain,DC=com"] | Should -Be "OU=Corp,DC=dev,DC=domain,DC=com"
        }
        
        It "Should create user DN mapping with sanitized CN" {
            $users = @(
                @{ DistinguishedName = "CN=John Doe,OU=Users,DC=domain,DC=com"; samAccountName = "jdoe" }
            )
            
            $mapping = New-DNMapping -Objects $users -SourceBaseDN "DC=domain,DC=com" -TargetBaseDN "DC=dev,DC=domain,DC=com" -IsUser
            
            $mapping.Count | Should -Be 1
            $mapping["CN=John Doe,OU=Users,DC=domain,DC=com"] | Should -Match "^CN=\w+ \w+,OU=Users,DC=dev,DC=domain,DC=com$"
        }
    }
    
    Context "SamAccountName Mapping" {
        BeforeEach {
            Initialize-NameDictionaries -FirstNamesFile $script:firstNamesFile -LastNamesFile $script:lastNamesFile
            Initialize-RandomGenerator -Seed 12345
        }
        
        It "Should create user samAccountName mapping" {
            $users = @(
                @{ DistinguishedName = "CN=John Doe,DC=domain,DC=com"; samAccountName = "jdoe" }
                @{ DistinguishedName = "CN=Jane Smith,DC=domain,DC=com"; samAccountName = "jsmith" }
            )
            
            $mapping = New-SamAccountNameMapping -Objects $users -IsUser
            
            $mapping.Count | Should -Be 2
            $mapping["jdoe"] | Should -Match '^\w+\.\w+$'
        }
        
        It "Should handle samAccountName collisions" {
            # Create users that might generate same name
            $users = @()
            for ($i = 1; $i -le 10; $i++) {
                $users += @{ DistinguishedName = "CN=User$i,DC=domain,DC=com"; samAccountName = "user$i" }
            }
            
            $mapping = New-SamAccountNameMapping -Objects $users -IsUser
            
            $mapping.Count | Should -Be 10
            # Check all values are unique
            $uniqueValues = $mapping.Values | Select-Object -Unique
            $uniqueValues.Count | Should -Be 10
        }
    }
    
    Context "User Sanitization" {
        BeforeEach {
            Initialize-NameDictionaries -FirstNamesFile $script:firstNamesFile -LastNamesFile $script:lastNamesFile
            Initialize-RandomGenerator -Seed 12345
            
            $script:testConfig = @{
                sanitization = @{
                    employeeId = @{
                        format = "DEV{0:D6}"
                        startNumber = 100000
                    }
                    email = @{
                        targetDomain = "dev.domain.com"
                    }
                }
                attributes = @{
                    user = @{
                        preserve = @("department", "title")
                    }
                }
            }
        }
        
        It "Should sanitize user attributes" {
            $users = @(
                @{
                    DistinguishedName = "CN=John Doe,OU=Users,DC=domain,DC=com"
                    samAccountName = "jdoe"
                    mail = "jdoe@domain.com"
                    department = "Engineering"
                    title = "Engineer"
                    ParentDN = "OU=Users,DC=domain,DC=com"
                }
            )
            
            $dnMapping = @{
                "CN=John Doe,OU=Users,DC=domain,DC=com" = "CN=Bob Smith,OU=Users,DC=dev,DC=domain,DC=com"
            }
            
            $samMapping = @{
                "jdoe" = "bob.smith"
            }
            
            $sanitized = Invoke-UserSanitization -Users $users -DNMapping $dnMapping -SamMapping $samMapping -Config $script:testConfig
            
            $sanitized.Count | Should -Be 1
            $sanitized[0].samAccountName | Should -Be "bob.smith"
            $sanitized[0].mail | Should -Be "bob.smith@dev.domain.com"
            $sanitized[0].department | Should -Be "Engineering"
            $sanitized[0].title | Should -Be "Engineer"
            $sanitized[0].employeeId | Should -Match "DEV\d{6}"
        }
    }
    
    Context "Relationship Sanitization" {
        It "Should update manager relationships with sanitized DNs" {
            $relationships = @(
                @{
                    UserDN = "CN=User1,DC=domain,DC=com"
                    ManagerDN = "CN=Manager1,DC=domain,DC=com"
                }
            )
            
            $dnMapping = @{
                "CN=User1,DC=domain,DC=com" = "CN=Bob Smith,DC=dev,DC=domain,DC=com"
                "CN=Manager1,DC=domain,DC=com" = "CN=Alice Johnson,DC=dev,DC=domain,DC=com"
            }
            
            $updated = Update-ManagerRelationships -ManagerRelationships $relationships -DNMapping $dnMapping
            
            $updated.Count | Should -Be 1
            $updated[0].UserDN | Should -Be "CN=Bob Smith,DC=dev,DC=domain,DC=com"
            $updated[0].ManagerDN | Should -Be "CN=Alice Johnson,DC=dev,DC=domain,DC=com"
        }
        
        It "Should skip relationships with unmapped DNs" {
            $relationships = @(
                @{
                    UserDN = "CN=User1,DC=domain,DC=com"
                    ManagerDN = "CN=OutOfScope,DC=domain,DC=com"
                }
            )
            
            $dnMapping = @{
                "CN=User1,DC=domain,DC=com" = "CN=Bob Smith,DC=dev,DC=domain,DC=com"
                # ManagerDN not in mapping
            }
            
            $updated = Update-ManagerRelationships -ManagerRelationships $relationships -DNMapping $dnMapping
            
            $updated.Count | Should -Be 0
        }
    }
}
