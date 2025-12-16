#Requires -Modules Pester

BeforeAll {
    Import-Module "$PSScriptRoot/../src/Common.psm1" -Force
    Import-Module "$PSScriptRoot/../src/AdImport.psm1" -Force
}

Describe "AdImport Module Tests" {
    
    Context "Safety Checks" {
        It "Should pass safety checks for allowed domain" {
            # Note: Test-ImportSafety requires DC connectivity, so we test the allowlist function directly
            $result = Test-TargetDomainAllowed -TargetDomain "dev.domain.com" -Allowlist @("dev.domain.com", "test.domain.com")
            $result | Should -Be $true
        }
        
        It "Should fail safety checks for disallowed domain" {
            $result = Test-TargetDomainAllowed -TargetDomain "prod.domain.com" -Allowlist @("dev.domain.com", "test.domain.com")
            $result | Should -Be $false
        }
    }
    
    Context "Password Generation" {
        It "Should generate password of correct length" {
            $password = New-RandomPassword -Length 24
            $password.Length | Should -Be 24
        }
        
        It "Should generate different passwords" {
            $pass1 = New-RandomPassword -Length 20
            $pass2 = New-RandomPassword -Length 20
            $pass1 | Should -Not -Be $pass2
        }
        
        It "Should generate password with complexity" {
            $password = New-RandomPassword -Length 24
            
            # Check for at least one of each type
            $password | Should -Match '[a-z]'  # lowercase
            $password | Should -Match '[A-Z]'  # uppercase
            $password | Should -Match '[0-9]'  # number
            $password | Should -Match '[!@#$%^&*]'  # special
        }
        
        It "Should handle different lengths" {
            $lengths = @(8, 16, 32, 64)
            foreach ($length in $lengths) {
                $password = New-RandomPassword -Length $length
                $password.Length | Should -Be $length
            }
        }
    }
}
