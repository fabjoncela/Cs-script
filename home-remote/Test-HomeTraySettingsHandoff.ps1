#Requires -Version 5.1
$ErrorActionPreference='Stop';Set-StrictMode -Version Latest
$source=Join-Path $PSScriptRoot 'HomeRemote.ps1';$errors=$null;$ast=[Management.Automation.Language.Parser]::ParseFile($source,[ref]$null,[ref]$errors)
if($errors.Count){throw 'Agent parser.'}
$fn=$ast.Find({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Invoke-HomeVerifiedTraySettingsHandoff'},$true)
. ([scriptblock]::Create($fn.Extent.Text))
$show=$ast.Find({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Show-HomeRemoteSettings'},$true).Extent.Text
if($show.LastIndexOf('$dialogLock.Dispose()') -ge $show.LastIndexOf('$request=Request-CafeGitHubHomeTraySettings') -or -not $show.Contains('$handoff.Requested=$true;$form.Close()')){throw 'Desktop signalled before closing modal.'}
$path=Join-Path ([IO.Path]::GetTempPath()) ('CafeSettingsFence-'+[guid]::NewGuid().ToString('N'));[IO.File]::WriteAllText($path,'')
$sid='fixture-'+[guid]::NewGuid().ToString('N');$script:idle=$true;$script:cs2=$false;$script:held=$false;$script:clicks=0;$script:proof=$true
function Test-HomeUnlockedDesktop{return $script:idle}
function Test-HomeAgentCS2Session{return $script:cs2}
function Test-HomeGitHubAgentDispatch($Managed){return $script:proof}
function Enter-HomeManagedActivity($Managed){return [IO.FileStream]::new($path,'Open','ReadWrite','None')}
function Test-HomeGitHubLauncherFence($Managed,$Handle){return $Handle.CanWrite -and $script:proof}
$item=[pscustomobject]@{Enabled=$true};$item|Add-Member ScriptMethod PerformClick {$script:clicks++;$h=[IO.FileStream]::new($path,'Open','ReadWrite','None');$h.Dispose()}
$state=@{Quitting=$false;ManagedInFlight=$false;AdvancedBusy=$false}
$managed=@{GitHubStartupOnly=$true;GitHubBoot=[pscustomobject]@{SettingsHandoff=@{Poll={param($eligible) if((& $eligible 'Request') -and (& $eligible 'Commit')){return 'Accepted'};return 'Rejected'}}}}
try{
    Invoke-HomeVerifiedTraySettingsHandoff $managed $state $item $sid
    if($script:clicks -ne 1){throw 'Verified tray handler did not open exact Settings callback.'}
    $script:cs2=$true;Invoke-HomeVerifiedTraySettingsHandoff $managed $state $item $sid
    $script:cs2=$false;$state.AdvancedBusy=$true;Invoke-HomeVerifiedTraySettingsHandoff $managed $state $item $sid
    $state.AdvancedBusy=$false;$script:proof=$false;Invoke-HomeVerifiedTraySettingsHandoff $managed $state $item $sid
    if($script:clicks -ne 1){throw 'Rejected busy/CS2/proof request opened Settings.'}
    'PASS: actual tray Settings callback under existing activity/modal guards, no blocking activity lease while modal callback opens, CS2/busy/unverified refusal, Desktop request after modal mutex release.'
}finally{[IO.File]::Delete($path)}
