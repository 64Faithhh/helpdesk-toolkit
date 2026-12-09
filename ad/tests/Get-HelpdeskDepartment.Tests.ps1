BeforeAll {
    . (Join-Path $PSScriptRoot 'ADStubs.ps1')
    Import-Module (Join-Path $PSScriptRoot '..\HelpdeskAD.psd1') -Force
}

Describe 'Get-HelpdeskDepartment' {
    BeforeAll {
        Mock -ModuleName HelpdeskAD Get-ADDomain { [pscustomobject]@{ DistinguishedName = 'DC=corp,DC=lab' } }
    }

    It 'returns OU path and groups for Sales' {
        InModuleScope HelpdeskAD {
            $dept = Get-HelpdeskDepartment -Name 'Sales'
            $dept.OUPath | Should -Be 'OU=Sales,OU=Users,OU=Corp,DC=corp,DC=lab'
            $dept.Groups | Should -Be @('GG-Sales')
            $dept.Name | Should -Be 'Sales'
        }
    }

    It 'is case-insensitive' {
        InModuleScope HelpdeskAD {
            (Get-HelpdeskDepartment -Name 'sales').OUPath | Should -Be 'OU=Sales,OU=Users,OU=Corp,DC=corp,DC=lab'
        }
    }

    It 'throws on unknown department' {
        InModuleScope HelpdeskAD {
            { Get-HelpdeskDepartment -Name 'Marketing' } | Should -Throw "*Unknown department 'Marketing'*"
        }
    }
}
