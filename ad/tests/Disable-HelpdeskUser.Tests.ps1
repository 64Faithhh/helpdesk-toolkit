BeforeAll {
    . (Join-Path $PSScriptRoot 'ADStubs.ps1')
    Import-Module (Join-Path $PSScriptRoot '..\HelpdeskAD.psd1') -Force
    $script:today = Get-Date -Format 'yyyy-MM-dd'
}

Describe 'Disable-HelpdeskUser' {
    BeforeEach {
        $script:log = Join-Path $TestDrive "log-$([guid]::NewGuid()).csv"
        Mock -ModuleName HelpdeskAD Get-ADDomain { [pscustomobject]@{ DistinguishedName = 'DC=corp,DC=lab'; DNSRoot = 'corp.lab' } }
        Mock -ModuleName HelpdeskAD Get-ADUser {
            [pscustomobject]@{ SamAccountName = $Identity; Enabled = $true; DistinguishedName = "CN=$Identity,OU=Sales,OU=Users,OU=Corp,DC=corp,DC=lab" }
        }
        Mock -ModuleName HelpdeskAD Get-ADPrincipalGroupMembership {
            @('Domain Users', 'GG-Sales', 'VPN-Users') | ForEach-Object { [pscustomobject]@{ Name = $_ } }
        }
        Mock -ModuleName HelpdeskAD Disable-ADAccount { }
        Mock -ModuleName HelpdeskAD Remove-ADGroupMember { }
        Mock -ModuleName HelpdeskAD Set-ADAccountPassword { }
        Mock -ModuleName HelpdeskAD Set-ADUser { }
        Mock -ModuleName HelpdeskAD Move-ADObject { }
    }

    It 'disables, strips groups except Domain Users, moves to Disabled Users' {
        $result = Disable-HelpdeskUser -Identity 'jdoe' -LogPath $log

        $result.Result | Should -Be 'Success'
        Should -Invoke -ModuleName HelpdeskAD Disable-ADAccount -Times 1 -Exactly -ParameterFilter { $Identity -eq 'jdoe' }
        Should -Invoke -ModuleName HelpdeskAD Remove-ADGroupMember -Times 2 -Exactly
        Should -Invoke -ModuleName HelpdeskAD Remove-ADGroupMember -Times 0 -Exactly -ParameterFilter { $Identity -eq 'Domain Users' }
        Should -Invoke -ModuleName HelpdeskAD Move-ADObject -Times 1 -Exactly -ParameterFilter {
            $Identity -eq 'CN=jdoe,OU=Sales,OU=Users,OU=Corp,DC=corp,DC=lab' -and
            $TargetPath -eq 'OU=Disabled Users,OU=Corp,DC=corp,DC=lab'
        }
    }

    It 'resets the password' {
        Disable-HelpdeskUser -Identity 'jdoe' -LogPath $log | Out-Null
        Should -Invoke -ModuleName HelpdeskAD Set-ADAccountPassword -Times 1 -Exactly -ParameterFilter {
            $Reset -and $NewPassword -is [securestring]
        }
    }

    It 'sets description with date and ticket' {
        Disable-HelpdeskUser -Identity 'jdoe' -Ticket 'INC0010001' -LogPath $log | Out-Null
        Should -Invoke -ModuleName HelpdeskAD Set-ADUser -Times 1 -Exactly -ParameterFilter {
            $Description -eq "Disabled $today by helpdesk-toolkit INC0010001"
        }
    }

    It 'description without ticket has no trailing space' {
        Disable-HelpdeskUser -Identity 'jdoe' -LogPath $log | Out-Null
        Should -Invoke -ModuleName HelpdeskAD Set-ADUser -Times 1 -Exactly -ParameterFilter {
            $Description -ceq "Disabled $today by helpdesk-toolkit"
        }
    }

    It 'returns the removed groups' {
        $result = Disable-HelpdeskUser -Identity 'jdoe' -LogPath $log
        $result.RemovedGroups | Should -Be @('GG-Sales', 'VPN-Users')
    }

    It 'log records removed groups' {
        Disable-HelpdeskUser -Identity 'jdoe' -LogPath $log | Out-Null
        (Import-Csv $log).Message | Should -BeLike '*GG-Sales;VPN-Users*'
    }

    It 'already disabled is Skipped' {
        Mock -ModuleName HelpdeskAD Get-ADUser { [pscustomobject]@{ SamAccountName = 'jdoe'; Enabled = $false; DistinguishedName = 'CN=jdoe,DC=corp,DC=lab' } }
        $result = Disable-HelpdeskUser -Identity 'jdoe' -LogPath $log

        $result.Result | Should -Be 'Skipped'
        Should -Invoke -ModuleName HelpdeskAD Disable-ADAccount -Times 0 -Exactly
        Should -Invoke -ModuleName HelpdeskAD Move-ADObject -Times 0 -Exactly
    }

    It 'missing user is Error and others still run' {
        Mock -ModuleName HelpdeskAD Get-ADUser { throw "Cannot find an object with identity: 'ghost'" } -ParameterFilter { $Identity -eq 'ghost' }
        $result = Disable-HelpdeskUser -Identity 'ghost', 'jdoe' -LogPath $log -WarningAction SilentlyContinue

        $result.Result | Should -Be @('Error', 'Success')
        $result[0].Message | Should -BeLike "*ghost*"
        Should -Invoke -ModuleName HelpdeskAD Disable-ADAccount -Times 1 -Exactly -ParameterFilter { $Identity -eq 'jdoe' }
        $global:LASTEXITCODE | Should -Be 1
    }

    It 'sets exit code 0 when every user works' {
        Disable-HelpdeskUser -Identity 'jdoe' -LogPath $log | Out-Null
        $global:LASTEXITCODE | Should -Be 0
    }

    It 'takes usernames from the pipeline' {
        $result = 'jdoe', 'alee' | Disable-HelpdeskUser -LogPath $log
        $result.Username | Should -Be @('jdoe', 'alee')
        Should -Invoke -ModuleName HelpdeskAD Disable-ADAccount -Times 2 -Exactly
    }

    It '-WhatIf changes nothing but still logs' {
        $result = Disable-HelpdeskUser -Identity 'jdoe' -LogPath $log -WhatIf

        $result.Result | Should -Be 'WhatIf'
        Should -Invoke -ModuleName HelpdeskAD Disable-ADAccount -Times 0 -Exactly
        Should -Invoke -ModuleName HelpdeskAD Remove-ADGroupMember -Times 0 -Exactly
        Should -Invoke -ModuleName HelpdeskAD Set-ADAccountPassword -Times 0 -Exactly
        Should -Invoke -ModuleName HelpdeskAD Set-ADUser -Times 0 -Exactly
        Should -Invoke -ModuleName HelpdeskAD Move-ADObject -Times 0 -Exactly
        (Import-Csv $log).Result | Should -Be 'WhatIf'
    }
}
