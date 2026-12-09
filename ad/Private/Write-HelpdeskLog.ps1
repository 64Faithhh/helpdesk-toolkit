function Write-HelpdeskLog {
    <#
    .SYNOPSIS
    Adds one row to the run log (a CSV file you can open in Excel).
    Never pass a password in -Message: the log is plain text.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $Action,
        [Parameter(Mandatory)] [string] $User,
        [Parameter(Mandatory)] [ValidateSet('Success', 'Skipped', 'Error', 'WhatIf')] [string] $Result,
        [string] $Message = '',
        [string] $LogPath = (Join-Path (Split-Path $script:ModuleRoot -Parent) "logs\helpdesk-$(Get-Date -Format yyyy-MM-dd).csv")
    )

    $folder = Split-Path $LogPath -Parent
    if ($folder -and -not (Test-Path $folder)) {
        New-Item -ItemType Directory -Path $folder -Force | Out-Null
    }

    [pscustomobject][ordered]@{
        Time    = Get-Date -Format 'yyyy-MM-ddTHH:mm:ss'
        RunBy   = "$env:USERDOMAIN\$env:USERNAME"
        Action  = $Action
        User    = $User
        Result  = $Result
        Message = $Message
    } | Export-Csv -Path $LogPath -Append -NoTypeInformation -Encoding UTF8
}
