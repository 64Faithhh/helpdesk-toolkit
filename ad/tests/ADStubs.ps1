# Fake stand-ins for the ActiveDirectory module's commands.
# CI runners (and Windows 11 Home) don't have that module, and Pester can
# only mock a command that exists. These functions give Pester something to
# mock. They are only created when the real module is missing.
#
# Every stub shares one parameter list (the parameters our code uses), so
# tests can check values like $Filter or $Path inside -ParameterFilter.

if (-not (Get-Module -ListAvailable -Name ActiveDirectory)) {
    $stubParams = @'
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Position = 0, ValueFromPipeline)] $Identity,
    $Filter, $Properties, $SearchBase, $Server,
    $Name, $GivenName, $Surname, $DisplayName, $SamAccountName, $UserPrincipalName,
    $Title, $Department, $Manager, $Path, $AccountPassword, $ChangePasswordAtLogon, $Enabled,
    $Members, $Description, $TargetPath, [switch] $Reset, $NewPassword
)
throw "AD stub $($MyInvocation.MyCommand.Name) was called without a Mock"
'@
    $stubNames = @(
        'Get-ADUser', 'New-ADUser', 'Set-ADUser', 'Get-ADDomain', 'Get-ADGroup',
        'Add-ADGroupMember', 'Remove-ADGroupMember', 'Get-ADPrincipalGroupMembership',
        'Disable-ADAccount', 'Set-ADAccountPassword', 'Move-ADObject'
    )
    foreach ($name in $stubNames) {
        Set-Item -Path "function:global:$name" -Value ([scriptblock]::Create($stubParams))
    }
}
