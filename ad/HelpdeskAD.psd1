@{
    RootModule        = 'HelpdeskAD.psm1'
    ModuleVersion     = '0.1.0'
    GUID              = '6f3b2c1e-8a4d-4f7b-9c2e-5d1a0b7e3f91'
    Author            = 'Faith (64Faithhh)'
    Description       = 'Help desk Active Directory onboarding and offboarding, with dry run and logging.'
    PowerShellVersion = '5.1'
    # The commands users can run. Add each new Public/ command here.
    FunctionsToExport = @('New-HelpdeskUser', 'Disable-HelpdeskUser')
    CmdletsToExport   = @()
    VariablesToExport = @()
    AliasesToExport   = @()
}
