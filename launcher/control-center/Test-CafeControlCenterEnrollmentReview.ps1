#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$m=Import-Module (Join-Path $PSScriptRoot 'CafeControlCenterEnrollmentReview.psm1') -PassThru -DisableNameChecking
$selection=& $m {$script:Selection}
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeCenterUpdateReview-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($root)
$c=& $m {param($r) Get-EnrollmentReviewContext $r} $root
$j=& $selection {param($r) Get-CenterReviewContext $r} $root
$lock=[IO.FileStream]::new($c.Lock,'CreateNew','ReadWrite','None')
$p=$null
function Check($ok,$message){if(-not $ok){throw $message}}
function Read-Consent{& $m {param($c,$l) Read-EnrollmentReview $c $l} $c $lock}
function Invoke-Gate($action,$txn,$proc=$null,$yes=$false,$evidence=$anchor){
    & $m {param($c,$l,$a,$e,$id,$n,$h,$p,$y) Invoke-EnrollmentReviewGate $c $l $a $e $id $n $h $p $y} $c $lock $action $evidence $txn.id $txn.nonce $txn.candidate.companion $proc $yes
}
function Prepare([string]$Version,[string]$Hash){
    $candidate=[ordered]@{family='ControlCenter';version=$Version;source=('2'*40);companion=($Hash*64);proof=('e'*64)}
    $e=@{binding=$anchor.binding;observedShortcut=$anchor.shortcut;candidateShortcut=('f'*64);candidate=$candidate}
    (& $selection {param($c,$l,$e) Invoke-CenterReviewTransition $c $l Prepare $e} $j $lock $e).State.pending
}
function Reserve{& $m {param($c,$l,$a) Reserve-EnrollmentReviewLaunch $c $l $a} $c $lock $anchor}
function Restore($txn){
    & $selection {param($c,$l,$e) Invoke-CenterReviewTransition $c $l Restore $e} $j $lock @{binding=$anchor.binding;id=$txn.id;observedShortcut=$anchor.shortcut;active=$anchor.baseline;candidateAbsent=$true}
}
try{
    $base=[ordered]@{family='Home';version='2026.12.24.17';source=('1'*40);companion=('2'*64);proof=('3'*64)}
    $anchor=[ordered]@{mode='Home';baseline=$base;shortcut=('4'*64);verifier=('5'*64);root=('6'*64);binding=('7'*64);pair=('8'*64);controller=('9'*64);capabilities=('a'*64);host=('b'*64)}
    $null=& $selection {param($j,$l,$a) New-CenterReviewSelection $j $l $a.baseline $a.mode $a.verifier $a.root $a.binding $a.shortcut} $j $lock $anchor
    foreach($deny in @($false,'true')){
        Check ((& $m {param($c,$l,$a,$y) New-EnrollmentReview $c $l $a $y} $c $lock $anchor $deny) -ceq 'NotAuthorized' -and -not [IO.File]::Exists($c.File)) 'Default-No/non-Boolean approval touched enrollment.'
    }
    $core=(ConvertFrom-Json (ConvertTo-Json $anchor -Depth 8));$core.mode='Core';$core.baseline=(ConvertFrom-Json (ConvertTo-Json $base -Depth 8));$core.baseline.family='Core'
    $rejected=$false;try{$null=& $m {param($c,$l,$a) New-EnrollmentReview $c $l $a $true} $c $lock $core}catch{$rejected=$true}
    Check ($rejected -and -not [IO.File]::Exists($c.File)) 'Core imported Home binding.'
    $receipt=& $m {param($c,$l,$a) New-EnrollmentReview $c $l $a $true} $c $lock $anchor
    Check ($receipt.State.allowed -and $receipt.State.anchor.controller -ceq $anchor.controller) 'Exact standing opt-in not retained.'
    $txn=Prepare '2026.12.25.1' c
    $wrong=(ConvertFrom-Json (ConvertTo-Json $anchor -Depth 8));$wrong.controller='d'*64
    Check ((& $m {param($c,$l,$a) Reserve-EnrollmentReviewLaunch $c $l $a} $c $lock $wrong) -ceq 'EnrollmentNotCurrent') 'Changed controller automatically re-enrolled.'
    Check ((Reserve).State.launch.phase -ceq 'Reserved') 'Reservation not durable before spawn.'
    $lock.Dispose();$lock=[IO.FileStream]::new($c.Lock,'Open','ReadWrite','None')
    Check ((Read-Consent).State.launch.phase -ceq 'Reserved') 'Interrupted pre-spawn reservation lost.'
    Check ((Invoke-Gate Disable $txn $null $true) -ceq 'RecoveryRequired') 'Off erased pending launch.'
    Check ((Invoke-Gate Cancel $txn).State.launch.phase -ceq 'Cancelled') 'Unclaimed launch not revoked.'
    $current=[Diagnostics.Process]::GetCurrentProcess()
    try{Check ((Invoke-Gate Claim $txn $current) -ceq 'ClaimRejected') 'Delayed candidate claimed cancelled launch.'}finally{$current.Dispose()}
    Check (-not (Restore $txn).State.pending) 'Known pre-witness cancellation did not restore old selection.'
    $txn2=Prepare '2026.12.25.2' d
    Check ((Reserve).State.launch.phase -ceq 'Reserved') 'New exact candidate was not reserved.'
    $info=[Diagnostics.ProcessStartInfo]::new((Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'),'-NoProfile -NonInteractive -Command "Start-Sleep -Seconds 3"')
    $info.UseShellExecute=$false;$info.CreateNoWindow=$true
    $p=[Diagnostics.Process]::Start($info)
    Check ((Invoke-Gate Claim $txn2 $p).State.launch.pid -eq $p.Id) 'Actual process identity not captured before health.'
    $lock.Dispose();$lock=[IO.FileStream]::new($c.Lock,'Open','ReadWrite','None')
    Check ((Invoke-Gate Cancel $txn2) -ceq 'RecoveryRequired' -and (Invoke-Gate Exit $txn2) -ceq 'RecoveryRequired') 'Claimed child ignored during interruption.'
    Check ($p.WaitForExit(6000)) 'Disposable child did not exit naturally.'
    $p.Dispose();$p=$null
    Check ((Invoke-Gate Exit $txn2).State.launch.phase -ceq 'Exited') 'Closed pre-witness child not recognized.'
    Check (-not (Restore $txn2).State.pending) 'Exited pre-witness selection not restored.'
    $txn3=Prepare '2026.12.25.3' e
    Check ((Reserve).State.launch.phase -ceq 'Reserved') 'New release not reserved.'
    $current=[Diagnostics.Process]::GetCurrentProcess()
    try{
        $claimed=Invoke-Gate Claim $txn3 $current
        Check ((Invoke-Gate Finalize $txn3) -ceq 'RecoveryRequired') 'Finalization before protected selection committed.'
        $health=@{pid=$current.Id;started=$current.StartTime.ToUniversalTime().Ticks;observed=[DateTime]::UtcNow.Ticks}
        $e=@{binding=$anchor.binding;id=$txn3.id;observedShortcut=$anchor.shortcut;nonce=$txn3.nonce;candidate=$txn3.candidate;observedExactReady=$true;health=$health}
        $null=& $selection {param($j,$l,$e) Invoke-CenterReviewTransition $j $l VerifyHealth $e} $j $lock $e
        $e.observedShortcut=$txn3.candidateShortcut
        $committed=& $selection {param($j,$l,$e) Invoke-CenterReviewTransition $j $l Commit $e} $j $lock $e
        Check (-not $committed.State.pending) 'Review selection did not commit.'
        $lock.Dispose();$lock=[IO.FileStream]::new($c.Lock,'Open','ReadWrite','None')
        Check ((Invoke-Gate Finalize $txn3).State.launch.phase -ceq 'Finalized') 'Post-commit interruption not reconciled.'
    }finally{$current.Dispose()}
    Check ((Invoke-Gate Disable $txn3 $null $false) -ceq 'NotAuthorized') 'Disable without consent.'
    Check (-not (Invoke-Gate Disable $txn3 $null $true).State.allowed) 'Off did not retain durable denied state.'
    Check ((Reserve) -ceq 'EnrollmentNotCurrent') 'Off allowed another update.'
    Check ((Read-Consent).State.anchor.pair -ceq $anchor.pair -and (Read-Consent).State.id -ceq $receipt.State.id) 'Off lost proof history or changed pair.'
    'PASS: default-No exact standing enrollment, unchanged scope, pre-witness durable launch reservation/cancel/claim, child exit, post-commit recovery and Off; private synthetic authority only.'
}finally{
    if($p){$null=$p.WaitForExit(6000);$p.Dispose()}
    $lock.Dispose()
    $actual=(Resolve-Path -LiteralPath $root).ProviderPath
    if([IO.Path]::GetDirectoryName($actual) -ine [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\') -or [IO.Path]::GetFileName($actual) -cnotmatch '\ACafeCenterUpdateReview-[a-f0-9]{32}\z'){throw 'Refusing unrelated cleanup.'}
    Remove-Item -LiteralPath $actual -Recurse -Force
}
