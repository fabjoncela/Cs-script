#Requires -Version 5.1
# The release policy is intentionally disabled in the public BAT. Exercise its
# actual parsed hooks with dummy pinned assets and no network/installer launch.
$ErrorActionPreference='Stop'
$repo=Split-Path -Parent $PSScriptRoot
$bat=Join-Path $repo 'cafe.bat'
$lines=[IO.File]::ReadAllLines($bat)
$header=@($lines|Select-Object -First 32)
$marker=[Array]::IndexOf($lines,'# POWERSHELL_GUI')
if($marker -lt 0 -or $header -cnotcontains '# CAFE_UPDATE_MANAGED_PROMPT_V1'){throw 'Missing managed-aware launcher marker.'}
$errors=$null
$source=($lines[($marker+1)..($lines.Length-1)] -join "`n")
$ast=[Management.Automation.Language.Parser]::ParseInput($source,[ref]$null,[ref]$errors)
if($errors.Count){throw 'Launcher PowerShell did not parse.'}
# PowerShell names are case-insensitive and HOME is read-only on Windows.
# This check covers the offer path even on elevated CI runners where a
# valid production offer correctly returns before using the profile.
$offerAst=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Get-CafeManagedSetupOffer'},$true)
if(-not $offerAst){throw 'Missing managed setup offer function.'}
$homeWrites=@($offerAst.FindAll({param($n)
    $n -is [Management.Automation.Language.AssignmentStatementAst] -and
    $n.Left -is [Management.Automation.Language.VariableExpressionAst] -and
    $n.Left.VariablePath.UserPath -match '(?i)(?:^|:)home$'
},$true))
if($homeWrites.Count){throw 'Managed setup cannot assign the read-only PowerShell HOME variable.'}
function Find-Function([string]$Name){
    $f=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $Name},$true)
    if(-not $f){throw ('Missing launcher function: '+$Name)}
    return $f.Extent.Text
}
foreach($name in @('Get-CafeManagedSetupPins','Get-CafeManagedSetupOffer','Assert-CafeSetupAssetPath',
                     'Get-CafeSetupSha','Invoke-CafeManagedSetupHandoff','Start-CafeManagedSetupAfterUpdate')){
    . ([scriptblock]::Create((Find-Function $name)))
}
if(Get-CafeManagedSetupPins '2026.12.19.90'){throw 'Review BAT unexpectedly contains production setup pins.'}
foreach($mode in @('1',$null)){
    $script:CafeLauncherTestMode=[bool]$mode
    if(Get-CafeManagedSetupOffer '2026.12.19.90' ([IO.File]::ReadAllText($bat))){throw 'Untrusted managed offer was shown.'}
}
$update=Find-Function 'Check-CafeLauncherUpdates'
$accept=$update.IndexOf("User skipped CafeLauncher update.")
$replace=$update.IndexOf('[IO.File]::Replace(')
$handoff=$update.IndexOf('-AfterVerifiedReplacement')
$restart=$update.IndexOf('Restart-CafeLauncherAfterUpdate -Path $source',$replace)
if($accept -lt 0 -or $replace -le $accept -or $handoff -le $replace -or $restart -le $handoff -or
   $update -notmatch '\$setupOffer=Get-CafeManagedSetupOffer' -or $update -notmatch 'Update Cafe and set up the official copy and Desktop shortcut'){
    throw 'Actual update prompt or verified-write handoff is out of order.'
}
$startup=Find-Function 'Start-CafeLauncherUpdateCheckAsync'
if($startup.IndexOf('Start-CafeManagedSetupAfterUpdate') -lt $startup.IndexOf('CafeLauncherTestMode')){
    throw 'Startup can reach managed enrollment in test mode.'
}

$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeBridgeHookFixture-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($root)
$script:downloads=0
$script:warnings=0
$script:events=[Collections.Generic.List[string]]::new()
$envBefore=$env:CAFE_BRIDGE_HOOK_FIXTURE
$script:assetBytes=@{
    'CafeManagedUpdateBridge.psm1'=[Text.Encoding]::ASCII.GetBytes(@'
function Save-CafeManagedUpdateBridgeReceipt {
  param([string]$LauncherPath,[string]$ExpectedVersion,[string]$InstalledLauncherSha256,
        [string]$AuthenticatedInstallerSha256,[string]$IndependentSignerSha256,[string]$IndependentPublisherSha256,
        [switch]$ManagedSetupExplicitlyAccepted,[switch]$VerifiedUpdateReplaced,[switch]$UseGitHubAttestation)
  if(-not $ManagedSetupExplicitlyAccepted -or -not $VerifiedUpdateReplaced -or -not $InstalledLauncherSha256){throw 'Consent gates missing.'}
  $line=if($UseGitHubAttestation){'record-github'}else{'record'}
  [IO.File]::AppendAllText($env:CAFE_BRIDGE_HOOK_FIXTURE,$line+"`n")
  return @{Status='Recorded'}
}
function Invoke-CafeManagedUpdateBridge {
  param([string]$LauncherPath,[string]$ExpectedVersion,[string]$InstalledLauncherSha256,[string]$InstallerPath,
        [string]$AuthenticatedInstallerSha256,[string]$IndependentSignerSha256,[string]$PublisherPublicKeyPath,[string]$IndependentPublisherSha256,[switch]$UseGitHubAttestation)
  if(-not [IO.File]::Exists($InstallerPath) -or -not [IO.File]::Exists($PublisherPublicKeyPath)){throw 'Asset path missing.'}
  $line=if($UseGitHubAttestation){'startup-github'}else{'startup'}
  [IO.File]::AppendAllText($env:CAFE_BRIDGE_HOOK_FIXTURE,$line+"`n")
  return @{Status='InstallerStarted'}
}
Export-ModuleMember -Function Save-CafeManagedUpdateBridgeReceipt,Invoke-CafeManagedUpdateBridge
'@)
    'CafeManagedInstallerTrust.psm1'=[byte[]](2,4,6)
    'publisher-key.xml'=[byte[]](1,3,5)
    'CafeManagedSetup.exe'=[byte[]](8,10,12)
}
function Receive-CafeSetupAsset([string]$Version,[string]$Name,[string]$Temp,[long]$Max){
    $script:downloads++
    if($Version -cne '2026.12.19.90' -or -not $script:assetBytes.ContainsKey($Name)){throw 'Unexpected fixture asset.'}
    [IO.File]::WriteAllBytes($Temp,$script:assetBytes[$Name])
}
function Write-Log([string]$Message,[string]$Level){if($Message -like '*not applied*'){$script:warnings++}}
try{
    $env:CAFE_BRIDGE_HOOK_FIXTURE=Join-Path $root 'observations.txt'
    $launcher=Join-Path $root 'cafe (2).bat'
    [IO.File]::WriteAllText($launcher,'inert')
    $sha=(Get-FileHash -LiteralPath $launcher -Algorithm SHA256).Hash.ToLowerInvariant()
    $offer=@{Version='2026.12.19.90';Home=$root;Pins=@{
        Installer=(Get-CafeSetupSha $script:assetBytes['CafeManagedSetup.exe']);Signer=('5'*64);
        Publisher=(Get-CafeSetupSha $script:assetBytes['publisher-key.xml']);
        Bridge=(Get-CafeSetupSha $script:assetBytes['CafeManagedUpdateBridge.psm1']);
        Verifier=(Get-CafeSetupSha $script:assetBytes['CafeManagedInstallerTrust.psm1'])}}
    Invoke-CafeManagedSetupHandoff $offer $launcher
    Invoke-CafeManagedSetupHandoff $offer $launcher -VerifiedReplacementSha ('0'*64) -AfterVerifiedReplacement
    if($script:downloads -or (Test-Path $env:CAFE_BRIDGE_HOOK_FIXTURE)){throw 'No receipt or changed BAT should not fetch or record.'}
    Invoke-CafeManagedSetupHandoff $offer $launcher -VerifiedReplacementSha $sha -AfterVerifiedReplacement
    if($script:downloads -ne 4 -or ([IO.File]::ReadAllText($env:CAFE_BRIDGE_HOOK_FIXTURE)).Trim() -cne 'record'){
        throw 'Accepted verified replacement did not record exactly one managed consent.'
    }
    [void][IO.Directory]::CreateDirectory((Join-Path $root 'UpdateBridge'))
    [IO.File]::WriteAllText((Join-Path $root 'UpdateBridge\pending.json'),'fixture receipt')
    Invoke-CafeManagedSetupHandoff $offer $launcher
    if($script:downloads -ne 4 -or ([IO.File]::ReadAllLines($env:CAFE_BRIDGE_HOOK_FIXTURE) -join ',') -cne 'record,startup'){
        throw 'Startup did not hand off only using the verified local assets.'
    }
    $dir=Join-Path $root ('UpdateBridgeAssets\'+$offer.Version+'-'+$offer.Pins.Installer.Substring(0,16))
    [IO.File]::AppendAllText((Join-Path $dir 'CafeManagedUpdateBridge.psm1'),'tamper')
    Invoke-CafeManagedSetupHandoff $offer $launcher
    if($script:downloads -ne 4 -or ([IO.File]::ReadAllLines($env:CAFE_BRIDGE_HOOK_FIXTURE)).Count -ne 2 -or $script:warnings -ne 2){
        throw 'Modified cached code was loaded or fetched again.'
    }
    # Select independently pinned GitHub assets and require the same route
    # on both sides of the ordinary replacement and restart.
    $approved=@{'CafeManagedInstallerAttestation.psm1'='Verifier';'setup-policy.json'='Signer';'gh.exe'='Gh';'trusted-root.jsonl'='Root';'setup-proof.jsonl'='Proof'}
    $newDigest=$null
    foreach($name in $approved.Keys){
        $script:assetBytes[$name]=[Text.Encoding]::ASCII.GetBytes($name)
        $offer.Pins[$approved[$name]]=Get-CafeSetupSha $script:assetBytes[$name]
    }
    $offer.Pins.Scheme='GitHubAttestation'
    $script:assetBytes['CafeManagedSetup.exe']=[byte[]](22,23,24)
    $offer.Pins.Installer=Get-CafeSetupSha $script:assetBytes['CafeManagedSetup.exe']
    Invoke-CafeManagedSetupHandoff $offer $launcher -VerifiedReplacementSha $sha -AfterVerifiedReplacement
    Invoke-CafeManagedSetupHandoff $offer $launcher
    if($script:downloads -ne 12 -or ([IO.File]::ReadAllLines($env:CAFE_BRIDGE_HOOK_FIXTURE) -join ',') -cne 'record,startup,record-github,startup-github'){
        throw 'GitHub handoff did not carry the same proof mode and exact assets through update and restart.'
    }
    'PASS: actual BAT consent order, both trust routes, verified replacement binding, pinned assets, and portable fallback.'
}finally{
    $env:CAFE_BRIDGE_HOOK_FIXTURE=$envBefore
    $own=Get-Item -LiteralPath $root -ErrorAction SilentlyContinue
    if($own -and $own.Name -like 'CafeBridgeHookFixture-*' -and $own.Parent.FullName.TrimEnd('\') -ieq [IO.Path]::GetTempPath().TrimEnd('\') -and
       ($own.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0){Remove-Item -LiteralPath $root -Recurse -Force}
}
