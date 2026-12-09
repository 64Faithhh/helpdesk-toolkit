BeforeAll {
    . (Join-Path $PSScriptRoot 'ADStubs.ps1')
    Import-Module (Join-Path $PSScriptRoot '..\HelpdeskAD.psd1') -Force

    # Writes a small new-hire CSV into Pester's throwaway test folder.
    function Write-TestCsv {
        param([string[]] $Rows)
        $path = Join-Path $TestDrive "hires-$([guid]::NewGuid()).csv"
        @('FirstName,LastName,Department,Title,Manager') + $Rows | Set-Content -Path $path -Encoding UTF8
        $path
    }
}

Describe 'New-HelpdeskUser' {
    BeforeEach {
        $script:log = Join-Path $TestDrive "log-$([guid]::NewGuid()).csv"
        Mock -ModuleName HelpdeskAD Get-ADDomain { [pscustomobject]@{ DistinguishedName = 'DC=corp,DC=lab'; DNSRoot = 'corp.lab' } }
        Mock -ModuleName HelpdeskAD Get-ADUser { $null }
        Mock -ModuleName HelpdeskAD New-ADUser { }
        Mock -ModuleName HelpdeskAD Add-ADGroupMember { }
    }

    It 'creates a user in the department OU with change-at-logon' {
        $csv = Write-TestCsv 'Jane,Doe,Sales,Account Executive,'
        $result = New-HelpdeskUser -Path $csv -LogPath $log

        $result.Username | Should -Be 'jdoe'
        $result.Result | Should -Be 'Success'
        Should -Invoke -ModuleName HelpdeskAD New-ADUser -Times 1 -Exactly -ParameterFilter {
            $Path -eq 'OU=Sales,OU=Users,OU=Corp,DC=corp,DC=lab' -and
            $ChangePasswordAtLogon -eq $true -and $Enabled -eq $true -and
            $SamAccountName -eq 'jdoe' -and $UserPrincipalName -eq 'jdoe@corp.lab' -and
            $Name -eq 'Jane Doe' -and $Title -eq 'Account Executive' -and $Department -eq 'Sales'
        }
    }

    It 'adds department groups' {
        $csv = Write-TestCsv 'Jane,Doe,Sales,Account Executive,'
        New-HelpdeskUser -Path $csv -LogPath $log | Out-Null
        Should -Invoke -ModuleName HelpdeskAD Add-ADGroupMember -Times 1 -Exactly -ParameterFilter {
            $Identity -eq 'GG-Sales' -and $Members -eq 'jdoe'
        }
    }

    It 'sets the manager only when one is given' {
        $csv = Write-TestCsv 'Jane,Doe,Sales,Account Executive,bsmith', 'Sam,Lee,IT,Technician,'
        New-HelpdeskUser -Path $csv -LogPath $log | Out-Null
        Should -Invoke -ModuleName HelpdeskAD New-ADUser -Times 1 -Exactly -ParameterFilter { $Manager -eq 'bsmith' }
        Should -Invoke -ModuleName HelpdeskAD New-ADUser -Times 1 -Exactly -ParameterFilter { $null -eq $Manager }
    }

    It 'returns a temporary password once, for new users only' {
        $csv = Write-TestCsv 'Jane,Doe,Sales,Account Executive,'
        $result = New-HelpdeskUser -Path $csv -LogPath $log
        $result.TempPassword.Length | Should -Be 16
    }

    It '-WhatIf changes nothing' {
        $csv = Write-TestCsv 'Jane,Doe,Sales,Account Executive,'
        $result = New-HelpdeskUser -Path $csv -LogPath $log -WhatIf

        $result.Result | Should -Be 'WhatIf'
        $result.TempPassword | Should -BeNullOrEmpty
        Should -Invoke -ModuleName HelpdeskAD New-ADUser -Times 0 -Exactly
        Should -Invoke -ModuleName HelpdeskAD Add-ADGroupMember -Times 0 -Exactly
    }

    It '-WhatIf still writes the log' {
        $csv = Write-TestCsv 'Jane,Doe,Sales,Account Executive,'
        New-HelpdeskUser -Path $csv -LogPath $log -WhatIf | Out-Null
        (Import-Csv $log).Result | Should -Be 'WhatIf'
    }

    It 'unknown department errors that row and continues' {
        $csv = Write-TestCsv 'Pat,Kim,Marketing,Designer,', 'Jane,Doe,Sales,Account Executive,'
        $result = New-HelpdeskUser -Path $csv -LogPath $log -WarningAction SilentlyContinue

        $result.Result | Should -Be @('Error', 'Success')
        Should -Invoke -ModuleName HelpdeskAD New-ADUser -Times 1 -Exactly
        $global:LASTEXITCODE | Should -Be 1
    }

    It 'sets exit code 0 when every row works' {
        $csv = Write-TestCsv 'Jane,Doe,Sales,Account Executive,'
        New-HelpdeskUser -Path $csv -LogPath $log | Out-Null
        $global:LASTEXITCODE | Should -Be 0
    }

    It 'an AD failure on one row is logged and the run goes on' {
        Mock -ModuleName HelpdeskAD New-ADUser { throw 'Access is denied' } -ParameterFilter { $SamAccountName -eq 'jdoe' }
        $csv = Write-TestCsv 'Jane,Doe,Sales,Account Executive,', 'Sam,Lee,IT,Technician,'
        $result = New-HelpdeskUser -Path $csv -LogPath $log -WarningAction SilentlyContinue

        $result.Result | Should -Be @('Error', 'Success')
        $result[0].TempPassword | Should -BeNullOrEmpty
        (Import-Csv $log)[0].Message | Should -BeLike '*Access is denied*'
    }

    It 'skips a person already in that OU' {
        Mock -ModuleName HelpdeskAD Get-ADUser { [pscustomobject]@{ SamAccountName = 'jdoe' } } -ParameterFilter {
            $Filter -eq "GivenName -eq 'Jane' -and Surname -eq 'Doe'" -and $SearchBase -eq 'OU=Sales,OU=Users,OU=Corp,DC=corp,DC=lab'
        }
        $csv = Write-TestCsv 'Jane,Doe,Sales,Account Executive,'
        $result = New-HelpdeskUser -Path $csv -LogPath $log

        $result.Result | Should -Be 'Skipped'
        Should -Invoke -ModuleName HelpdeskAD New-ADUser -Times 0 -Exactly
    }

    It 'escapes apostrophes in the same-person check' {
        $csv = Write-TestCsv "Sean,O'Brien,IT,Technician,"
        $result = New-HelpdeskUser -Path $csv -LogPath $log
        $result.Username | Should -Be 'sobrien'
        Should -Invoke -ModuleName HelpdeskAD Get-ADUser -ParameterFilter { $Filter -eq "GivenName -eq 'Sean' -and Surname -eq 'O''Brien'" }
    }

    It 'reads an Excel CSV with BOM, extra spaces and blank rows' {
        $result = New-HelpdeskUser -Path (Join-Path $PSScriptRoot 'fixtures\excel-bom.csv') -LogPath $log

        @($result).Count | Should -Be 2
        $result.Username | Should -Be @('jdoe', 'alee')
        Should -Invoke -ModuleName HelpdeskAD New-ADUser -ParameterFilter { $Title -eq 'Account Executive' -and $Department -eq 'Sales' }
    }

    It 'never logs the password' {
        $csv = Write-TestCsv 'Jane,Doe,Sales,Account Executive,'
        $result = New-HelpdeskUser -Path $csv -LogPath $log
        Get-Content $log -Raw | Should -Not -BeLike "*$($result.TempPassword)*"
    }

    It 'throws a clear error when the CSV file is missing' {
        { New-HelpdeskUser -Path (Join-Path $TestDrive 'nope.csv') -LogPath $log } | Should -Throw '*not found*'
    }
}
