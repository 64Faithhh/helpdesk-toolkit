# Which OU and groups each department gets.
# OU paths are relative: the module adds the domain part (e.g. DC=corp,DC=lab).
@{
    Departments = @{
        Sales   = @{ OU = 'OU=Sales,OU=Users,OU=Corp';   Groups = @('GG-Sales') }
        IT      = @{ OU = 'OU=IT,OU=Users,OU=Corp';      Groups = @('GG-IT') }
        HR      = @{ OU = 'OU=HR,OU=Users,OU=Corp';      Groups = @('GG-HR') }
        Finance = @{ OU = 'OU=Finance,OU=Users,OU=Corp'; Groups = @('GG-Finance') }
    }
    DisabledOU = 'OU=Disabled Users,OU=Corp'
}
