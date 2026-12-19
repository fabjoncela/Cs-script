#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Security
$module=Import-Module (Join-Path $PSScriptRoot 'CafeHomeStartBrokerLocalConsent.psm1') -DisableNameChecking -PassThru
$iteration=Import-Module (Join-Path $PSScriptRoot 'CafeHomeStartBrokerIteration.psm1') -DisableNameChecking -PassThru
$temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\','/')
$name='CafeStarterConsentFixture-'+[guid]::NewGuid().ToString('N')
$fixture=Join-Path $temp $name
$root=Join-Path $fixture 'StartBroker'
[void][IO.Directory]::CreateDirectory($root)
$fixtureToken=ConvertTo-SecureString (('A'*42)+'_') -AsPlainText -Force
function Assert([bool]$Okay,[string]$Message){if(-not $Okay){throw $Message}}
function Reject([scriptblock]$Call,[string]$Message){$denied=$false;try{$null=& $Call}catch{$denied=$true};Assert $denied $Message}
function Save($p,$token){return (& $module {param($x,$s) Save-CafeStarterLocalOptInRecords $x $s} $p $token)}
try{
    $policy=@{Root=$root;Owner='S-1-5-21-1-2-3-1001';Origin='https://fixture.fixture.ts.net:9443';Version='2026.12.19.15'
        PairTag=('a'*64);AgentHash=('b'*64);ExplicitOptIn=$true}
    $bad=@{}+$policy;$bad.ExplicitOptIn=$false
    Reject {Save $bad $fixtureToken} 'No-consent records were accepted.'
    $bad=@{}+$policy;$bad.Origin='http://fixture.fixture.ts.net:9443'
    Reject {Save $bad $fixtureToken} 'Non-HTTPS origin was accepted.'
    Assert (@(Get-ChildItem -LiteralPath $root -Force).Count -eq 0) 'Rejected calls created local consent.'
    Assert ((Save $policy $fixtureToken) -ceq 'RecordsPreparedNotStarted') 'Could not produce scoped records.'
    Assert (@(Get-ChildItem -LiteralPath $root -Force).Count -eq 2) 'Producer made a startup witness or other state.'
    $credential=& $iteration {param($p) Open-CafeStarterScopedCredential $p.Root $p.Origin $p.PairTag $p.Owner} $policy
    try{Assert ($credential.Length -eq 43) 'Exact broker reader did not accept the scoped record.'}finally{$credential.Dispose()}
    $bad=@{}+$policy;$bad.PairTag='c'*64
    Reject {& $iteration {param($p) Open-CafeStarterScopedCredential $p.Root $p.Origin $p.PairTag $p.Owner} $bad} 'Replaced pair accepted.'
    $consent=Join-Path $root 'starter-consent.bin'
    $before=(Get-FileHash -LiteralPath $consent).Hash
    $utf8=[Text.UTF8Encoding]::new($false,$true)
    $entropy=$utf8.GetBytes('CafeHomeStarterLocal.1|consent|'+$policy.Owner+'|'+$policy.Version)
    $record=$utf8.GetString([Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes($consent),$entropy,
        [Security.Cryptography.DataProtectionScope]::CurrentUser))|ConvertFrom-Json
    Assert ($record.enabled -eq $true -and $record.scope -ceq 'CafeHomeStarterConsent' -and
       $record.agentSha256 -ceq $policy.AgentHash -and $record.pairTag -ceq $policy.PairTag -and
       $record.origin -ceq $policy.Origin -and $record.ownerSid -ceq $policy.Owner) 'Native consent record does not bind the exact identity.'
    Reject {Save $policy $fixtureToken} 'Existing local consent was overwritten.'
    Assert ((& $module {param($r) Set-CafeStarterLocalOffBarrier $r} $root) -ceq 'LocalOptOutRecorded') 'Local opt-out first write failed.'
    Assert ((& $module {param($r) Set-CafeStarterLocalOffBarrier $r} $root) -ceq 'LocalOptOutRecorded') 'Local opt-out was not idempotent.'
    Reject {Save $policy $fixtureToken} 'Opt-out barrier was bypassed by preparation.'
    Assert ((Get-FileHash -LiteralPath $consent).Hash -ceq $before) 'Local opt-out rewrote existing verified consent.'
    Write-Host 'PASS: native DPAPI scoped credential roundtrip and bound consent, first-run only, sticky opt-out, no existing consent overwrite.'
}finally{
    $fixtureToken.Dispose()
    $abs=[IO.Path]::GetFullPath($fixture)
    if($abs -ceq (Join-Path $temp $name) -and [IO.Directory]::Exists($abs) -and
       ((Get-Item -LiteralPath $abs).Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0){
        Remove-Item -LiteralPath $abs -Recurse -Force
    }
}
