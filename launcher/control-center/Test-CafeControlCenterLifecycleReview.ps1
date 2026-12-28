#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$m=Import-Module (Join-Path $PSScriptRoot 'CafeControlCenterLifecycleReview.psm1') -PassThru -DisableNameChecking
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeCenterUpdateReview-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($root)
$c=& $m {param($r) Get-ReviewLifecycle $r} $root
$lock=$null;$p=$null
function Check($ok,[string]$message){if(-not $ok){throw $message}}
function Hash($x){& $m {param($x) Get-ReviewFileHash $x} $x}
function Store([string]$Version,[string]$Family,[string]$Source){
    $b=[Text.UTF8Encoding]::new($false).GetBytes($Source)
    $sha=([BitConverter]::ToString(([Security.Cryptography.SHA256]::Create()).ComputeHash($b))).Replace('-','').ToLowerInvariant()
    $folder=Join-Path $c.Assets $sha;$null=[IO.Directory]::CreateDirectory($folder)
    $file=Join-Path $folder 'CafeControlCenter.ps1';$proof=Join-Path $folder 'control-center-proof.jsonl'
    [IO.File]::WriteAllBytes($file,$b);[IO.File]::WriteAllText($proof,'Disposable inert proof '+$Version)
    return [ordered]@{family=$Family;version=$Version;source=('a'*40);companion=(Hash $file);proof=(Hash $proof)}
}
function Read-State{& $m {param($c,$l) Read-ReviewLifecycleState $c $l} $c $lock}
function Transition($op,$ev){& $m {param($c,$l,$o,$e) Invoke-ReviewLifecycleTransition $c $l $o $e} $c $lock $op $ev}
function Set-Link([bool]$Restore){& $m {param($c,$l,$r) Set-ReviewLifecycleLink $c $l $r} $c $lock $Restore}
function Launch-NativeReview($Pending){
    $p=$null;$health=$null
    $shell=New-Object -ComObject WScript.Shell
    $link=$shell.CreateShortcut($c.StageLink)
    try{
        $info=[Diagnostics.ProcessStartInfo]::new($link.TargetPath,$link.Arguments)
        $info.WorkingDirectory=$link.WorkingDirectory;$info.UseShellExecute=$false;$info.CreateNoWindow=$true
        $p=[Diagnostics.Process]::Start($info)
    }finally{
        [void][Runtime.InteropServices.Marshal]::ReleaseComObject($link)
        [void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell)
    }
    $until=[DateTime]::UtcNow.AddSeconds(10);$health=$null
    do{
        Start-Sleep -Milliseconds 80
        $health=& $m {param($p,$f,$n) Get-ReviewNativeHealth $p $f $n} $p $marker $Pending.nonce
    }until($health -or $p.HasExited -or [DateTime]::UtcNow -gt $until)

    return @($p,$health)
}
try{
    foreach($dir in @($c.Profile,$c.Programs,$c.Stage,$c.Assets)){$null=[IO.Directory]::CreateDirectory($dir)}
    [IO.File]::WriteAllText((Join-Path $c.Profile 'DeviceSettings.json'),'{"Environment":"InternetCafe"}')
    $source=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'CafeControlCenter.ps1'))
    $old=Store '2026.12.24.17' 'Core' $source
    $marker=Join-Path $root 'shown.txt';$close=Join-Path $root 'close.txt';$challenge=Join-Path $root 'challenge.txt'
    $oldRoot="    "+'$root=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)) ''CafeLauncher'''
    $oldEntry='    try{[void]$view.Form.ShowDialog()}finally{$view.Form.Dispose()}'
    Check ($source.Contains($oldRoot) -and $source.Contains($oldEntry)) 'Actual UI startup pattern not found.'
    # Real WinForms Shown pathway, but invisible and auto-close bounded:
    # never flash a visible window on the owner's desktop.
    $fixture=@"
    `$view.Form.Opacity=0
    `$view.Form.ShowInTaskbar=`$false
    `$view.Form.Add_Shown({
        [IO.File]::WriteAllText('$marker',([IO.File]::ReadAllText('$challenge')+'|'+`$PID+'|'+`$view.Cards.Count+'|'+`$view.Cards.cafe.Title.Text))
    })
    `$clock=[Diagnostics.Stopwatch]::StartNew()
    `$timer=[Windows.Forms.Timer]::new();`$timer.Interval=100
    `$timer.Add_Tick({if([IO.File]::Exists('$close') -or `$clock.Elapsed.TotalSeconds -gt 15){`$view.Form.Close()}})
    `$timer.Start()
"@
    # In the disposable child only, route unexpected native event exceptions
    # into the failing child process rather than a modal JIT dialog on the desktop.
    # Exact Shown witness is still required; no exception is treated as success.
    $fixtureRoot="    Add-Type -AssemblyName System.Windows.Forms"+[Environment]::NewLine+
        "    [Windows.Forms.Application]::SetUnhandledExceptionMode([Windows.Forms.UnhandledExceptionMode]::ThrowException)"+[Environment]::NewLine+
        ('    $root='''+$c.Profile+'''' )
    $candidateSource=$source.Replace($oldRoot,$fixtureRoot).Replace($oldEntry,($fixture+[Environment]::NewLine+$oldEntry))
    $candidate=Store '2026.12.25.1' 'ControlCenter' $candidateSource
    $baseBytes=[IO.File]::ReadAllBytes((Join-Path (Join-Path $c.Assets $old.companion) 'CafeControlCenter.ps1'))
    $install=& $m {$script:Install}
    Check ((& $install {param($r,$p,$b,$h) Install-CenterAt $r $p $b $h} $c.Profile $c.Programs $baseBytes $old.companion) -ceq 'Installed') 'Disposable baseline install failed.'
    $oldLink=Hash $c.Link
    $selection=& $m {$script:Selection};$lock=[IO.FileStream]::new($c.Journal.Lock,'CreateNew','ReadWrite','None')
    $null=& $selection {param($c,$l,$o,$h) New-CenterReviewSelection $c $l $o Core ('1'*64) ('2'*64) '' $h} $c.Journal $lock $old $oldLink
    $prepared=& $m {param($c,$l,$o) New-ReviewLifecycleCandidate $c $l $o} $c $lock $candidate
    $pending=$prepared.State.pending
    Check ((Hash $c.Link) -ceq $oldLink -and $pending.phase -ceq 'Prepared') 'Preparing switched the working shortcut.'
    Check ((Set-Link $false) -ceq 'RecoveryRequired') 'Selection allowed before native launch.'
    $stageHash=Hash $c.StageLink
    [IO.File]::WriteAllText($challenge,$pending.nonce)
    $p,$health=Launch-NativeReview $pending
    Check ($null -ne $health) 'Native invisible Shown witness not observed.'
    $evidence=@{binding='';id=$pending.id;observedShortcut=$oldLink;nonce=$pending.nonce;candidate=$candidate;observedExactReady=$true;health=$health}
    $ready=Transition VerifyHealth $evidence
    Check ($ready.State.pending.phase -ceq 'HealthyReview') 'Real launch did not advance journal.'
    Check ((Set-Link $false) -ceq 'Selected' -and (Hash $c.Link) -ceq $stageHash) 'Exact staged link failed to select.'
    Check ((Set-Link $true) -ceq 'RecoveryRequired') 'Restored while candidate still running.'
    # interruption after actual atomic link switch, before commit: retained
    # old bytes, authenticated pending state and exact closed child allow restore.
    [IO.File]::WriteAllText($close,'close')
    Check ($p.WaitForExit(5000) -and $p.ExitCode -eq 0) 'Native child did not close normally.'
    $p.Dispose();$p=$null
    $lock.Dispose();$lock=[IO.FileStream]::new($c.Journal.Lock,'Open','ReadWrite','None')
    Check ((Read-State).State.pending.id -ceq $pending.id) 'Interrupted journal lost transaction.'
    $saved=[IO.File]::ReadAllBytes($c.Link);[IO.File]::WriteAllText($c.Link,'unrelated')
    Check ((Set-Link $true) -ceq 'RecoveryRequired' -and [IO.File]::ReadAllText($c.Link) -ceq 'unrelated') 'Foreign shortcut overwritten.'
    [IO.File]::WriteAllBytes($c.Link,$saved)
    Check ((Set-Link $true) -ceq 'Restored' -and (Hash $c.Link) -ceq $oldLink) 'Exact original shortcut not restored.'
    $r=& $m {param($c,$l) Complete-ReviewLifecycle $c $l $null '' $true} $c $lock
    Check (-not $r.State.pending -and $r.State.high -ceq $candidate.version -and $r.State.active.companion -ceq $old.companion) 'Rollback did not retain prior proof/high-water.'
    Check ((& $m {param($c,$l,$o) New-ReviewLifecycleCandidate $c $l $o} $c $lock $candidate) -ceq 'VersionRejected') 'Interrupted candidate replayed.'
    # A genuinely newer candidate can complete with the same live process.
    [IO.File]::Delete($marker);[IO.File]::Delete($close)
    $candidate2=Store '2026.12.25.2' 'ControlCenter' ($candidateSource+[Environment]::NewLine+'# next exact release')
    $prep2=& $m {param($c,$l,$o) New-ReviewLifecycleCandidate $c $l $o} $c $lock $candidate2
    $pending2=$prep2.State.pending
    [IO.File]::WriteAllText($challenge,$pending2.nonce)
    $p,$health=Launch-NativeReview $pending2
    Check ($null -ne $health) 'Second real launch did not report Shown.'
    $ready2=Transition VerifyHealth @{binding='';id=$pending2.id;observedShortcut=$oldLink;nonce=$pending2.nonce;candidate=$candidate2;observedExactReady=$true;health=$health}
    Check ($ready2.State.pending.phase -ceq 'HealthyReview') 'Second native launch not accepted.'
    $proof2=Join-Path (Join-Path $c.Assets $candidate2.companion) 'control-center-proof.jsonl'
    $savedProof=[IO.File]::ReadAllBytes($proof2);[IO.File]::AppendAllText($proof2,'changed')
    $rejected=$false
    try{$null=Set-Link $false}catch{$rejected=$true}finally{[IO.File]::WriteAllBytes($proof2,$savedProof)}
    Check ($rejected -and (Hash $c.Link) -ceq $oldLink) 'Changed candidate proof could select.'
    Check ((Set-Link $false) -ceq 'Selected') 'Second native candidate link not selected.'
    $done=& $m {param($c,$l,$p,$f) Complete-ReviewLifecycle $c $l $p $f $false} $c $lock $p $marker
    Check (-not $done.State.pending -and $done.State.active.companion -ceq $candidate2.companion -and $done.State.previous.companion -ceq $old.companion) 'Native health-verified commit failed.'
    [IO.File]::WriteAllText($close,'close')
    Check ($p.WaitForExit(5000) -and $p.ExitCode -eq 0) 'Second native child failed graceful exit.'
    $p.Dispose();$p=$null
    Check (-not [IO.Directory]::Exists((Join-Path $c.Profile 'HomeRemote')) -and -not [IO.Directory]::Exists((Join-Path $c.Profile 'Managed'))) 'Core fixture touched Home files.'
    'PASS: native staged slot and exact shortcut, invisible actual WinForms Shown witness, interrupted selection recovery, foreign-link refusal, original link restore and no replay.'
}finally{
    if($p){[IO.File]::WriteAllText($close,'close');$null=$p.WaitForExit(16000);$p.Dispose()}
    if($lock){$lock.Dispose()}
    $actual=(Resolve-Path -LiteralPath $root).ProviderPath
    if([IO.Path]::GetDirectoryName($actual) -ine [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\') -or [IO.Path]::GetFileName($actual) -cnotmatch '\ACafeCenterUpdateReview-[a-f0-9]{32}\z'){throw 'Refuse unrelated cleanup.'}
    Remove-Item -LiteralPath $actual -Recurse -Force
}
