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
    param([Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z')][string]$PairedOwnerSid,[Parameter(Mandatory)][scriptblock]$RecheckEligibility)
    # The future independently authenticated, eligible setup calls this
    # AFTER exact artifact/owner/route verification. Never use it to introduce
    # trust or to make a build-only review copy executable.
    Add-Type -AssemblyName System.Windows.Forms
    function Test-CurrentEligibility {
        $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
        $process=[Diagnostics.Process]::GetCurrentProcess()
        try{
            $principal=[Security.Principal.WindowsPrincipal]::new($identity)
            if(-not [Environment]::UserInteractive -or $process.SessionId -eq 0 -or -not $identity.IsAuthenticated -or
               $identity.IsSystem -or $identity.User.Value -cne $PairedOwnerSid -or $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){return $false}
            $same=& $RecheckEligibility
            return ($same -is [bool] -and $same)
        }catch{return $false}finally{$identity.Dispose();$process.Dispose()}
    }
    if(-not (Test-CurrentEligibility)){return Convert-CafeHomeFirstSwitchDecision ([Windows.Forms.DialogResult]::None)}
    $message='Set up the official managed Cafe and Home Agent for this Windows account? Your existing pairing is preserved. Verified automatic Home updates will be enabled. If the switch fails, the previous working route is restored. Choosing No leaves the current setup unchanged.'
    $choice=[Windows.Forms.MessageBox]::Show($message,'Switch to Managed Home Cafe',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question,[Windows.Forms.MessageBoxDefaultButton]::Button2)
    if($choice -eq [Windows.Forms.DialogResult]::Yes -and -not (Test-CurrentEligibility)){return Convert-CafeHomeFirstSwitchDecision ([Windows.Forms.DialogResult]::None)}
    return Convert-CafeHomeFirstSwitchDecision $choice
}
Export-ModuleMember -Function Request-CafeHomeFirstSwitchConsent
