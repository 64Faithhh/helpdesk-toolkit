BeforeAll {
    . (Join-Path $PSScriptRoot 'ADStubs.ps1')
    Import-Module (Join-Path $PSScriptRoot '..\HelpdeskAD.psd1') -Force
}

Describe 'ConvertTo-HelpdeskUsernameBase' {
    It 'makes <expected> from <first> <last>' -ForEach @(
        @{ first = 'Jane'; last = 'Doe'; expected = 'jdoe' }
        @{ first = 'Sean'; last = "O'Brien"; expected = 'sobrien' }
        @{ first = 'José'; last = 'Núñez'; expected = 'jnunez' }
        @{ first = 'Mary-Jane'; last = 'Smith-Jones'; expected = 'msmithjones' }
        @{ first = ' Ann '; last = ' Lee '; expected = 'alee' }
    ) {
        InModuleScope HelpdeskAD -Parameters $_ {
            ConvertTo-HelpdeskUsernameBase -FirstName $first -LastName $last | Should -BeExactly $expected
        }
    }

    It 'throws when the name has no usable letters' {
        InModuleScope HelpdeskAD {
            { ConvertTo-HelpdeskUsernameBase -FirstName '!' -LastName '123' } | Should -Throw '*no letters*'
        }
    }
}

Describe 'Get-HelpdeskUsername' {
    It 'adds a number when the name is taken' {
        Mock -ModuleName HelpdeskAD Get-ADUser { $null }
        Mock -ModuleName HelpdeskAD Get-ADUser { [pscustomobject]@{ SamAccountName = 'jdoe' } } -ParameterFilter { $Filter -eq "SamAccountName -eq 'jdoe'" }
        InModuleScope HelpdeskAD {
            Get-HelpdeskUsername -FirstName 'Jane' -LastName 'Doe' | Should -BeExactly 'jdoe2'
        }
    }

    It 'uses the plain name when it is free' {
        Mock -ModuleName HelpdeskAD Get-ADUser { $null }
        InModuleScope HelpdeskAD {
            Get-HelpdeskUsername -FirstName 'Jane' -LastName 'Doe' | Should -BeExactly 'jdoe'
        }
    }
}

Describe 'New-HelpdeskPassword' {
    BeforeAll {
        $script:passwords = InModuleScope HelpdeskAD { 1..20 | ForEach-Object { New-HelpdeskPassword } }
    }

    It 'is 16 characters long' {
        $passwords | ForEach-Object { $_.Length | Should -Be 16 }
    }

    It 'has upper, lower, digit and symbol' {
        foreach ($p in $passwords) {
            $p | Should -MatchExactly '[A-Z]'
            $p | Should -MatchExactly '[a-z]'
            $p | Should -Match '[0-9]'
            $p | Should -Match '[!@#$%*\-_+=?]'
        }
    }

    It 'never uses look-alike characters' {
        $passwords | ForEach-Object { $_ | Should -Not -MatchExactly '[0OlI1]' }
    }

    It 'is different every time' {
        ($passwords | Sort-Object -Unique).Count | Should -Be 20
    }
}

Describe 'Write-HelpdeskLog' {
    It 'appends rows with the exact columns' {
        $log = Join-Path $TestDrive 'log.csv'
        InModuleScope HelpdeskAD -Parameters @{ log = $log } {
            Write-HelpdeskLog -Action 'Onboard' -User 'jdoe' -Result 'Success' -Message 'created' -LogPath $log
            Write-HelpdeskLog -Action 'Onboard' -User 'asmith' -Result 'Error' -Message 'bad dept' -LogPath $log
        }
        $rows = @(Import-Csv $log)
        $rows.Count | Should -Be 2
        ($rows[0].PSObject.Properties.Name -join ',') | Should -BeExactly 'Time,RunBy,Action,User,Result,Message'
        $rows[1].User | Should -Be 'asmith'
        $rows[1].RunBy | Should -Be "$env:USERDOMAIN\$env:USERNAME"
    }

    It 'creates the log folder if missing' {
        $log = Join-Path $TestDrive 'new\folder\log.csv'
        InModuleScope HelpdeskAD -Parameters @{ log = $log } {
            Write-HelpdeskLog -Action 'Offboard' -User 'jdoe' -Result 'Skipped' -LogPath $log
        }
        Test-Path $log | Should -BeTrue
    }

    It 'rejects an unknown result value' {
        InModuleScope HelpdeskAD -Parameters @{ log = (Join-Path $TestDrive 'x.csv') } {
            { Write-HelpdeskLog -Action 'Onboard' -User 'jdoe' -Result 'Maybe' -LogPath $log } | Should -Throw
        }
    }
}
