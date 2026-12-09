# Fake stand-ins for the ActiveDirectory module's commands.
# CI runners (and Windows 11 Home) don't have that module, and Pester can
# only mock a command that exists. These empty functions give Pester
# something to mock. They are only created when the real module is missing.

if (-not (Get-Module -ListAvailable -Name ActiveDirectory)) {
    $stubNames = @(
        'Get-ADUser', 'New-ADUser', 'Set-ADUser', 'Get-ADDomain', 'Get-ADGroup',
        'Add-ADGroupMember', 'Remove-ADGroupMember', 'Get-ADPrincipalGroupMembership',
        'Disable-ADAccount', 'Set-ADAccountPassword', 'Move-ADObject'
    )
    foreach ($name in $stubNames) {
        # [CmdletBinding()] + an open param list lets callers pass any parameter.
        $body = '[CmdletBinding()] param([Parameter(ValueFromRemainingArguments)] $Rest) throw "AD stub $($MyInvocation.MyCommand.Name) was called without a Mock"'
        Set-Item -Path "function:global:$name" -Value ([scriptblock]::Create($body))
    }
}
