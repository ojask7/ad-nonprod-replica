#Requires -Modules Pester

BeforeAll {
    Import-Module "$PSScriptRoot/../src/Common.psm1" -Force
    Import-Module "$PSScriptRoot/../src/AdValidate.psm1" -Force
}

Describe "AdValidate Module Tests" {
    
    Context "Module Loads" {
        It "Should load AdValidate module" {
            Get-Module AdValidate | Should -Not -BeNullOrEmpty
        }
        
        It "Should export validation functions" {
            $functions = @(
                'Test-NoProductionEmails',
                'Test-NoPhoneNumbers',
                'Test-NoPhotos',
                'Test-OUHierarchy',
                'Test-ManagerRelationships',
                'Test-GroupMemberships',
                'Invoke-FullValidation'
            )
            
            $module = Get-Module AdValidate
            foreach ($func in $functions) {
                $module.ExportedFunctions.Keys | Should -Contain $func
            }
        }
    }
    
    # Note: Full validation tests require AD connectivity
    # These tests verify module structure and exports
}
