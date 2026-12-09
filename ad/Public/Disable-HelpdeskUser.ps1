function Disable-HelpdeskUser {
    <#
    .SYNOPSIS
    Offboarding: locks a leaver's account without deleting it.

    .DESCRIPTION
    For each username, in this order:
      1. disable the account
      2. remove it from its groups (except Domain Users), recording them in the log
      3. reset the password to a random one nobody knows
      4. set the description to "Disabled <date> by helpdesk-toolkit <ticket>"
      5. move it to the Disabled Users OU

    Nothing is deleted, so the account can be restored: the log lists the groups
    to add back. An account that is already disabled is skipped.

    .EXAMPLE
    Disable-HelpdeskUser -Identity jdoe -Ticket INC0010001 -WhatIf
    Dry run: shows what would change, changes nothing.

    .EXAMPLE
    'jdoe', 'alee' | Disable-HelpdeskUser -Ticket INC0010002
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory, ValueFromPipeline)] [string[]] $Identity,
        [string] $Ticket,
        [string] $LogPath
    )

    begin {
        $logArgs = @{}
        if ($LogPath) { $logArgs.LogPath = $LogPath }

        $config = Get-HelpdeskConfig
        $disabledOU = "$($config.DisabledOU),$((Get-ADDomain).DistinguishedName)"
        $description = "Disabled $(Get-Date -Format yyyy-MM-dd) by helpdesk-toolkit"
        if ($Ticket) { $description += " $($Ticket.Trim())" }
        $anyFailed = $false
    }

    process {
        foreach ($name in $Identity) {
            $name = $name.Trim()
            $removed = @()
            $message = ''

            try {
                $user = Get-ADUser -Identity $name -ErrorAction Stop

                if ($user.Enabled -eq $false) {
                    $result = 'Skipped'
                    $message = 'Already disabled; nothing changed.'
                }
                else {
                    $removed = @(Get-ADPrincipalGroupMembership -Identity $name -ErrorAction Stop |
                            Where-Object { $_.Name -ne 'Domain Users' } |
                            ForEach-Object { $_.Name })
                    $groupText = $removed -join ';'

                    if ($PSCmdlet.ShouldProcess($name, "Disable, remove groups [$groupText], move to $disabledOU")) {
                        Disable-ADAccount -Identity $name -ErrorAction Stop
                        foreach ($group in $removed) {
                            Remove-ADGroupMember -Identity $group -Members $name -Confirm:$false -ErrorAction Stop
                        }
                        $newPassword = ConvertTo-HelpdeskSecureString -Text (New-HelpdeskPassword)
                        Set-ADAccountPassword -Identity $name -Reset -NewPassword $newPassword -ErrorAction Stop
                        Set-ADUser -Identity $name -Description $description -ErrorAction Stop
                        Move-ADObject -Identity $user.DistinguishedName -TargetPath $disabledOU -ErrorAction Stop
                        $result = 'Success'
                        $message = "Disabled and moved. Removed groups: $groupText"
                    }
                    else {
                        $result = 'WhatIf'
                        $message = "Would disable and move. Would remove groups: $groupText"
                    }
                }
            }
            catch {
                $result = 'Error'
                $message = $_.Exception.Message
                $anyFailed = $true
            }

            Write-HelpdeskLog -Action 'Offboard' -User $name -Result $result -Message $message @logArgs

            [pscustomobject]@{
                Username      = $name
                Result        = $result
                RemovedGroups = $removed
                Message       = $message
            }
        }
    }

    end {
        if ($anyFailed) {
            Write-Warning 'Some users failed. Check the Message column and the log.'
            $global:LASTEXITCODE = 1
        }
        else {
            $global:LASTEXITCODE = 0
        }
    }
}
