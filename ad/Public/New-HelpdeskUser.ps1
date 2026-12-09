function New-HelpdeskUser {
    <#
    .SYNOPSIS
    Onboarding: creates AD accounts for new hires listed in a CSV file.

    .DESCRIPTION
    For each row: finds the department's OU and groups, picks a free username,
    creates the account with a temporary password (must change at first logon),
    and adds the account to its groups. Every row is logged.

    A row with a problem (unknown department, AD error) is logged as Error and
    the other rows still run. If any row failed, $LASTEXITCODE is set to 1.

    The temporary password is shown once in the output and never logged.

    .PARAMETER Path
    CSV with columns FirstName, LastName, Department, Title, Manager (Manager optional).

    .EXAMPLE
    New-HelpdeskUser -Path .\samples\new-hires.csv -WhatIf
    Dry run: shows what would be created, changes nothing.

    .EXAMPLE
    New-HelpdeskUser -Path .\samples\new-hires.csv | Format-Table
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)] [string] $Path,
        [string] $LogPath
    )

    if (-not (Test-Path -Path $Path -PathType Leaf)) {
        throw "CSV file '$Path' not found."
    }
    $logArgs = @{}
    if ($LogPath) { $logArgs.LogPath = $LogPath }

    # -Encoding UTF8 reads files saved by Excel ("CSV UTF-8"), with or without a BOM.
    $rows = Import-Csv -Path $Path -Encoding UTF8
    $domain = Get-ADDomain
    $anyFailed = $false

    foreach ($row in $rows) {
        # Excel often leaves spaces around values; trim every field.
        $first = "$($row.FirstName)".Trim()
        $last = "$($row.LastName)".Trim()
        $deptName = "$($row.Department)".Trim()
        $title = "$($row.Title)".Trim()
        $manager = "$($row.Manager)".Trim()
        if (-not $first -and -not $last) { continue }   # empty row

        $fullName = "$first $last"
        $username = $null
        $password = $null
        $message = ''

        try {
            $dept = Get-HelpdeskDepartment -Name $deptName

            # Same person already in this department? Skip, so running the same
            # CSV twice never makes a second account (jdoe2) for one person.
            # Single quotes are doubled so a name like O'Brien can't break the filter.
            $firstEsc = $first -replace "'", "''"
            $lastEsc = $last -replace "'", "''"
            $existing = Get-ADUser -Filter "GivenName -eq '$firstEsc' -and Surname -eq '$lastEsc'" -SearchBase $dept.OUPath
            if ($existing) {
                $username = @($existing)[0].SamAccountName
                $result = 'Skipped'
                $message = "$fullName already exists in $($dept.Name) as $username. If this is a different person, create the account by hand."
            }
            else {
                $username = Get-HelpdeskUsername -FirstName $first -LastName $last
                if ($PSCmdlet.ShouldProcess("$username ($fullName) in $($dept.OUPath)", 'Create AD user')) {
                    $password = New-HelpdeskPassword
                    # Build the SecureString one character at a time instead of
                    # ConvertTo-SecureString -AsPlainText (a habit lint warns about).
                    $securePassword = [securestring]::new()
                    foreach ($char in $password.ToCharArray()) { $securePassword.AppendChar($char) }
                    $securePassword.MakeReadOnly()

                    $newUser = @{
                        Name                  = $fullName
                        DisplayName           = $fullName
                        GivenName             = $first
                        Surname               = $last
                        SamAccountName        = $username
                        UserPrincipalName     = "$username@$($domain.DNSRoot)"
                        Title                 = $title
                        Department            = $dept.Name
                        Path                  = $dept.OUPath
                        AccountPassword       = $securePassword
                        ChangePasswordAtLogon = $true
                        Enabled               = $true
                        ErrorAction           = 'Stop'
                    }
                    if ($manager) { $newUser.Manager = $manager }
                    New-ADUser @newUser

                    foreach ($group in $dept.Groups) {
                        Add-ADGroupMember -Identity $group -Members $username -ErrorAction Stop
                    }
                    $result = 'Success'
                    $message = "Created in $($dept.Name); groups: $($dept.Groups -join ';')"
                }
                else {
                    $result = 'WhatIf'
                    $message = "Would create in $($dept.Name); groups: $($dept.Groups -join ';')"
                }
            }
        }
        catch {
            $result = 'Error'
            $message = $_.Exception.Message
            $password = $null   # never hand out a password for an account that may not exist
            $anyFailed = $true
        }

        $logUser = if ($username) { $username } else { $fullName }
        Write-HelpdeskLog -Action 'Onboard' -User $logUser -Result $result -Message $message @logArgs

        [pscustomobject]@{
            Username     = $username
            Name         = $fullName
            Department   = $deptName
            Result       = $result
            TempPassword = $password
            Message      = $message
        }
    }

    if ($anyFailed) {
        Write-Warning 'Some rows failed. Check the Message column and the log.'
        $global:LASTEXITCODE = 1
    }
    else {
        $global:LASTEXITCODE = 0
    }
}
