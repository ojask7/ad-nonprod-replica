#Requires -Modules Pester

BeforeAll {
    Import-Module "$PSScriptRoot/../src/Common.psm1" -Force
    Import-Module "$PSScriptRoot/../src/AdReport.psm1" -Force
}

Describe "AdReport Module Tests" {
    
    Context "Export Summary Report" {
        It "Should generate export summary from data" {
            $exportData = @{
                OUs = @(
                    @{ DistinguishedName = "OU=Test1,DC=domain,DC=com" },
                    @{ DistinguishedName = "OU=Test2,DC=domain,DC=com" }
                )
                Users = @(
                    @{ samAccountName = "user1"; enabled = $true },
                    @{ samAccountName = "user2"; enabled = $true },
                    @{ samAccountName = "user3"; enabled = $false }
                )
                Groups = @(
                    @{ samAccountName = "group1"; groupCategory = "Security" },
                    @{ samAccountName = "group2"; groupCategory = "Distribution" }
                )
                ManagerRelationships = @(
                    @{ UserDN = "CN=User1"; ManagerDN = "CN=Manager1" }
                )
                GroupMemberships = @(
                    @{ GroupDN = "CN=Group1"; Members = @("CN=User1", "CN=User2") }
                )
                Metadata = @{ ExportDate = "2024-01-01" }
            }
            
            $report = New-ExportSummaryReport -ExportData $exportData
            
            $report.Summary.TotalOUs | Should -Be 2
            $report.Summary.TotalUsers | Should -Be 3
            $report.Summary.TotalGroups | Should -Be 2
            $report.Details.UsersByStatus.Enabled | Should -Be 2
            $report.Details.UsersByStatus.Disabled | Should -Be 1
            $report.Details.GroupsByType.Security | Should -Be 1
            $report.Details.GroupsByType.Distribution | Should -Be 1
        }
    }
    
    Context "Import Summary Report" {
        It "Should generate import summary from results" {
            $importResults = @{
                OUs = @{ Created = 10; Skipped = 2; Errors = 0 }
                Users = @{ Created = 100; Skipped = 5; Errors = 1 }
                Groups = @{ Created = 20; Skipped = 0; Errors = 0 }
                Memberships = @{ Successful = 20; Errors = 0 }
                Managers = @{ Successful = 95; Errors = 5 }
                Metadata = @{ ImportDate = "2024-01-01" }
            }
            
            $report = New-ImportSummaryReport -ImportResults $importResults
            
            $report.Summary.OUsCreated | Should -Be 10
            $report.Summary.UsersCreated | Should -Be 100
            $report.Summary.GroupsCreated | Should -Be 20
            $report.SuccessRates.OUs | Should -Be 100
            $report.SuccessRates.Users | Should -BeGreaterThan 99
        }
    }
    
    Context "Reconciliation Report" {
        It "Should detect matching counts" {
            $exportData = @{
                OUs = @(1, 2, 3)
                Users = @(1, 2, 3, 4, 5)
                Groups = @(1, 2)
                ManagerRelationships = @()
                GroupMemberships = @()
            }
            
            $sanitizedData = @{
                OUs = @(1, 2, 3)
                Users = @(1, 2, 3, 4, 5)
                Groups = @(1, 2)
            }
            
            $importResults = @{
                OUs = @{ Created = 3 }
                Users = @{ Created = 5 }
                Groups = @{ Created = 2 }
            }
            
            $report = New-ReconciliationReport -ExportData $exportData -SanitizedData $sanitizedData -ImportResults $importResults
            
            $report.Comparison.OUs.Match | Should -Be $true
            $report.Comparison.Users.Match | Should -Be $true
            $report.Comparison.Groups.Match | Should -Be $true
            $report.OverallMatch | Should -Be $true
        }
        
        It "Should detect count discrepancies" {
            $exportData = @{
                OUs = @(1, 2, 3)
                Users = @(1, 2, 3, 4, 5)
                Groups = @(1, 2)
                ManagerRelationships = @()
                GroupMemberships = @()
            }
            
            $sanitizedData = @{
                OUs = @(1, 2, 3)
                Users = @(1, 2, 3, 4, 5)
                Groups = @(1, 2)
            }
            
            $importResults = @{
                OUs = @{ Created = 3 }
                Users = @{ Created = 4 }  # Mismatch!
                Groups = @{ Created = 2 }
            }
            
            $report = New-ReconciliationReport -ExportData $exportData -SanitizedData $sanitizedData -ImportResults $importResults
            
            $report.Comparison.Users.Match | Should -Be $false
            $report.OverallMatch | Should -Be $false
            $report.Discrepancies.Count | Should -BeGreaterThan 0
        }
    }
    
    Context "Report Formatting" {
        It "Should convert report to HTML" {
            $report = @{
                Title = "Test Report"
                Summary = @{
                    TotalObjects = 100
                    Errors = 0
                }
            }
            
            $html = ConvertTo-HtmlReport -Report $report -Title "Test Report"
            
            $html | Should -Match '<!DOCTYPE html>'
            $html | Should -Match '<title>Test Report</title>'
            $html | Should -Match 'TotalObjects'
            $html | Should -Match '100'
        }
        
        It "Should convert report to Markdown" {
            $report = @{
                Title = "Test Report"
                Summary = @{
                    TotalObjects = 100
                    Errors = 0
                }
            }
            
            $md = ConvertTo-MarkdownReport -Report $report -Title "Test Report"
            
            $md | Should -Match '# Test Report'
            $md | Should -Match '## Summary'
            $md | Should -Match 'TotalObjects'
            $md | Should -Match '100'
        }
    }
}
