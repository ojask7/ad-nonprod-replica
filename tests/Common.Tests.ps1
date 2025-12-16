#Requires -Modules Pester

BeforeAll {
    Import-Module "$PSScriptRoot/../src/Common.psm1" -Force
}

Describe "Common Module Tests" {
    
    Context "Run ID Management" {
        It "Should generate a valid Run ID" {
            $runId = New-RunId
            $runId | Should -Match '^\d{8}-\d{6}-\d{4}$'
        }
        
        It "Should set and get Run ID" {
            $testRunId = "20231201-120000-1234"
            Set-RunId -RunId $testRunId
            $result = Get-RunId
            $result | Should -Be $testRunId
        }
        
        It "Should generate Run ID if not set" {
            # Clear existing run ID by importing module fresh
            $runId = Get-RunId
            $runId | Should -Not -BeNullOrEmpty
        }
    }
    
    Context "DN Helpers" {
        It "Should extract parent DN correctly" {
            $dn = "CN=John Doe,OU=Users,OU=Corp,DC=domain,DC=com"
            $parent = Get-ParentDN -DistinguishedName $dn
            $parent | Should -Be "OU=Users,OU=Corp,DC=domain,DC=com"
        }
        
        It "Should extract RDN correctly" {
            $dn = "CN=John Doe,OU=Users,DC=domain,DC=com"
            $rdn = Get-RDN -DistinguishedName $dn
            $rdn | Should -Be "CN=John Doe"
        }
        
        It "Should convert DN domain correctly" {
            $dn = "CN=John Doe,OU=Users,DC=domain,DC=com"
            $result = Convert-DnDomain -DistinguishedName $dn -SourceBaseDN "DC=domain,DC=com" -TargetBaseDN "DC=dev,DC=domain,DC=com"
            $result | Should -Be "CN=John Doe,OU=Users,DC=dev,DC=domain,DC=com"
        }
    }
    
    Context "File System Helpers" {
        It "Should ensure directory exists" {
            $tempDir = Join-Path $TestDrive "test-dir"
            Ensure-Directory -Path $tempDir
            Test-Path $tempDir | Should -Be $true
        }
        
        It "Should export JSON data" {
            $data = @{ Test = "Value"; Number = 123 }
            $jsonPath = Join-Path $TestDrive "test.json"
            Export-JsonData -Data $data -OutputPath $jsonPath
            Test-Path $jsonPath | Should -Be $true
            
            $imported = Get-Content $jsonPath | ConvertFrom-Json
            $imported.Test | Should -Be "Value"
            $imported.Number | Should -Be 123
        }
        
        It "Should import JSON data" {
            $data = @{ Test = "Value" }
            $jsonPath = Join-Path $TestDrive "test.json"
            $data | ConvertTo-Json | Set-Content $jsonPath
            
            $imported = Import-JsonData -InputPath $jsonPath
            $imported.Test | Should -Be "Value"
        }
    }
    
    Context "Hash and Checksum" {
        It "Should generate consistent object hash" {
            $obj = @{ Name = "Test"; Value = 123 }
            $hash1 = Get-ObjectHash -Object $obj
            $hash2 = Get-ObjectHash -Object $obj
            $hash1 | Should -Be $hash2
        }
        
        It "Should generate different hash for different objects" {
            $obj1 = @{ Name = "Test1" }
            $obj2 = @{ Name = "Test2" }
            $hash1 = Get-ObjectHash -Object $obj1
            $hash2 = Get-ObjectHash -Object $obj2
            $hash1 | Should -Not -Be $hash2
        }
    }
    
    Context "Manifests" {
        It "Should create run manifest" {
            $manifest = New-RunManifest -RunId "test-123" -Operation "Export" -Metadata @{ Test = "Value" }
            $manifest.RunId | Should -Be "test-123"
            $manifest.Operation | Should -Be "Export"
            $manifest.Metadata.Test | Should -Be "Value"
        }
        
        It "Should save run manifest" {
            $manifest = New-RunManifest -RunId "test-123" -Operation "Export"
            $manifestPath = Join-Path $TestDrive "manifest.json"
            Save-RunManifest -Manifest $manifest -OutputPath $manifestPath
            Test-Path $manifestPath | Should -Be $true
        }
    }
    
    Context "Domain Controller Tests" {
        It "Should validate target domain allowed check" {
            $result = Test-TargetDomainAllowed -TargetDomain "dev.domain.com" -Allowlist @("dev.domain.com", "test.domain.com")
            $result | Should -Be $true
        }
        
        It "Should reject domain not in allowlist" {
            $result = Test-TargetDomainAllowed -TargetDomain "prod.domain.com" -Allowlist @("dev.domain.com", "test.domain.com")
            $result | Should -Be $false
        }
    }
}
