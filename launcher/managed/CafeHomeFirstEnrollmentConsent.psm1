#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'

function Convert-CafeHomeFirstSwitchDecision($Choice) {
    # No, closing the window, or any unexpected result is a denial. This is
    # only a local UI decision, never a release/trust/ownership authorization.
    $yes=$Choice -is [Windows.Forms.DialogResult] -and $Choice -eq [Windows.Forms.DialogResult]::Yes
    return [pscustomobject]@{ExplicitConsent=[bool]$yes;AllowAutomaticHomeUpdates=[bool]$yes}
}
function Request-CafeHomeFirstSwitchConsent {
    [CmdletBinding()]
    param()
    # The future independently authenticated, eligible setup calls this
    # AFTER exact artifact/owner/route verification. Never use it to introduce
    # trust or to make a build-only review copy executable.
    Add-Type -AssemblyName System.Windows.Forms
    if(-not [Environment]::UserInteractive -or [Diagnostics.Process]::GetCurrentProcess().SessionId -eq 0){
        return Convert-CafeHomeFirstSwitchDecision ([Windows.Forms.DialogResult]::None)
    }
    $message='Set up the official managed Cafe and Home Agent for this Windows account? Your existing pairing is preserved. Verified automatic Home updates will be enabled. If the switch fails, the previous working route is restored. Choosing No leaves the current setup unchanged.'
    $choice=[Windows.Forms.MessageBox]::Show($message,'Switch to Managed Home Cafe',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question,[Windows.Forms.MessageBoxDefaultButton]::Button2)
    return Convert-CafeHomeFirstSwitchDecision $choice
}
Export-ModuleMember -Function Request-CafeHomeFirstSwitchConsent
