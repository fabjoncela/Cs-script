function Get-CafeFixtureExit([string]$Operation) {
    # CAFEFIXTURE_INERT_PAYLOAD_EXACT_BYTES
    switch -CaseSensitive ($Operation) {
        'HomeMigrate' { 21 }
        'HomeSignIn' { 22 }
        'HomeStarter' { 25 }
        'HomeDesktop' { 23 }
        'Scheduled' { 24 }
        default { 59 }
    }
}
Export-ModuleMember -Function Get-CafeFixtureExit
