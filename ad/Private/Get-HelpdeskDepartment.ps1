function Get-HelpdeskConfig {
    # Reads config/departments.psd1 (a PowerShell data file: settings, no code).
    [CmdletBinding()]
    param()
    Import-PowerShellDataFile -Path (Join-Path $script:ModuleRoot 'config\departments.psd1')
}

function Get-HelpdeskDepartment {
    <#
    .SYNOPSIS
    Looks up a department's full OU path and groups.
    .EXAMPLE
    Get-HelpdeskDepartment -Name Sales
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string] $Name
    )

    $config = Get-HelpdeskConfig
    # Hashtable keys ignore case, so 'sales' finds 'Sales'.
    $key = $config.Departments.Keys | Where-Object { $_ -eq $Name } | Select-Object -First 1
    if (-not $key) {
        throw "Unknown department '$Name'. Known: $(($config.Departments.Keys | Sort-Object) -join ', ')"
    }

    $entry = $config.Departments[$key]
    $domainDN = (Get-ADDomain).DistinguishedName
    [pscustomobject]@{
        Name   = $key
        OUPath = "$($entry.OU),$domainDN"
        Groups = @($entry.Groups)
    }
}
