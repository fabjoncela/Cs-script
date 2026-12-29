
#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
# Source and disposable coordination fixture only. No installed owner state.
$m=Import-Module (Join-Path $PSScriptRoot 'CafeCenterDurableInstalledStatusReview.psm1') -PassThru -Force -DisableNameChecking
function Need($ok,$label){if(-not $ok){throw $label}}
Need ($m.ExportedFunctions.Count -eq 0) 'Durable status has an unexpected public entry.'
$source=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'CafeCenterDurableInstalledStatusReview.psm1'))
$tokens=$null;$errors=$null;$a=[Management.Automation.Language.Parser]::ParseInput($source,[ref]$tokens,[ref]$errors)
Need ($errors.Count -eq 0) 'Durable source does not parse.'
# The new private lane uses only read-only canonical functions; no status
# process, Latest, installer, candidate staging, state writes or commands.
foreach($name in @('Read-CafeGitHubHomeBootReceipt','Read-CafeHomeSignInJournal','Get-CafeHomeSignInPosition','Read-CafeGitHubHomeDesktopSelection','Open-CafePublishedGitHubRuntimeSlot','Resolve-CafeImmutableGitHubRuntime')){
    Need ($source.Contains($name)) ('Required exact proof seam missing: '+$name)
}
foreach($name in @('Find-CafeGitHubHomeUpdate','Save-CafeGitHubUpdateCandidate','Update-CafeGitHubHomeSelection','Invoke-CafeManagedHomeStatus','Start-Process','WriteAllText','OpenOrCreate')){
    Need (-not $source.Contains($name)) ('Prohibited durable status side effect: '+$name)
}
Need ($source.Contains('$activity.Dispose();$activity=$null') -and $source.IndexOf('$activity.Dispose();$activity=$null') -lt $source.IndexOf('Resolve-CafeImmutableGitHubRuntime')) 'Network proof must occur outside activity fence.'
$base=[pscustomobject]@{Status='DurableSelectionReviewOnly';Version='2026.12.28.5';Source=('a'*40);Floor='2026.12.26.6';Snapshot=('c'*64)}
$changed=$base|Select-Object *;$changed.Snapshot='d'*64
$wrong=$base|Select-Object *;$wrong.Version='2026.13.28.5'
$floor=$base|Select-Object *;$floor.Floor=$base.Version
Need (& $m {param($b,$changed,$wrong,$floor) (Test-CafeDurableSelectionShape $b) -and (Test-CafeDurableSameSelection $b $b) -and -not (Test-CafeDurableSameSelection $b $changed) -and -not (Test-CafeDurableSelectionShape $wrong) -and -not (Test-CafeDurableSelectionShape $floor)} $base $changed $wrong $floor) 'Version/floor/selection race shape fixture failed.'
# Inert files for native sharing/refusal, not cryptographic evidence.
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeCenterDurableReview-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($root)
$path=Join-Path $root 'activity.lock'
$f=[IO.FileStream]::new($path,'CreateNew','Write','None');$f.Dispose()
try{
    $lease=& $m {param($p) Open-CafeDurableActivityFence $p {$true}} $path
    try{Need ($lease -is [IO.FileStream] -and $lease.CanRead -and $lease.CanWrite) 'Actual existing file lock not held.'}finally{$lease.Dispose()}
    $refused=$false;try{$null=& $m {param($p) Open-CafeDurableActivityFence $p {'true'}} $path}catch{$refused=$true}
    Need $refused 'Nonboolean eligibility accepted.'
    $refused=$false;try{$null=& $m {param($p) Open-CafeDurableActivityFence $p {$true}} (Join-Path $root 'missing.lock')}catch{$refused=$true}
    Need ($refused -and -not [IO.File]::Exists((Join-Path $root 'missing.lock'))) 'Missing lock was created.'
    $held=[IO.FileStream]::new($path,'Open','ReadWrite','None')
    try{
        $clock=[Diagnostics.Stopwatch]::StartNew();$refused=$false
        try{$null=& $m {param($p) Open-CafeDurableActivityFence $p {$true}} $path}catch{$refused=$true}
        Need ($refused -and $clock.ElapsedMilliseconds -ge 2200 -and $clock.ElapsedMilliseconds -lt 4000) 'Sharing-only deadline failed.'
    }finally{$held.Dispose()}
}finally{[IO.File]::Delete($path);[IO.Directory]::Delete($root,$false)}
# The absent future trust/host must refuse before touching owner state.
Need ((& $m {Invoke-CafeCenterDurableInstalledStatusReview $null $null $null ([object]) '' '' '' '2026.12.26.6' {$false} {throw 'Not eligible'}}) -ceq 'OwnerScope') 'Unadmitted source entry did not refuse.'
'PASS: private dynamic selection source, semantic floor and exact snapshot refusal, real bounded existing lock, no installed authority.'
