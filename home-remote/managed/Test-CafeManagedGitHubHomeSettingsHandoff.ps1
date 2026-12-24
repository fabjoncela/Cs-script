#Requires -Version 5.1
$ErrorActionPreference='Stop';Set-StrictMode -Version Latest
$path=Join-Path $PSScriptRoot 'CafeManagedGitHubHomeSignIn.psm1';$module=Import-Module $path -PassThru -DisableNameChecking
$p=[Diagnostics.Process]::GetCurrentProcess();$identity=[Security.Principal.WindowsIdentity]::GetCurrent()
try{$owner=$identity.User.Value;$session=$p.SessionId;$started=$p.StartTime.ToUniversalTime().Ticks}finally{$p.Dispose();$identity.Dispose()}
if($session -eq 0){throw 'This native fixture needs a signed-in Windows session.'}
function New-Facts($controller){& $module {param($o,$c,$s,$st) New-CafeSettingsHandoffIdentity $o $c ('b'*64) '2026.12.24.18' ('c'*40) $s $PID $st} $owner $controller $session $started}
function Invoke-Fixture([bool]$Allow,[bool]$Wrong=$false,[bool]$ViaDesktop=$false,[bool]$RejectCommit=$false){
    $context=New-Facts ('a'*64);$listener=& $module {param($c) Open-CafeSettingsHandoffListener $c} $context
    if(-not $listener){throw 'Listener could not create owner pipe.'}
    $power=[PowerShell]::Create();$clientContext=if($Wrong){New-Facts ('d'*64)}else{$context}
    try{
        if($ViaDesktop){
            $null=$power.AddScript({param($module,$ctx)
                $ErrorActionPreference='Stop';$m=Import-Module $module -PassThru -DisableNameChecking
                $root=Join-Path ([IO.Path]::GetTempPath()) ('CafeSettingsBridgeFixture-'+[guid]::NewGuid().ToString('N'));$null=[IO.Directory]::CreateDirectory($root)
                $launcher=Join-Path $root 'cafe.bat';$lock=Join-Path $root 'desktop-session.lock';$held=$null;$desktop=$null
                try{
                    [IO.File]::WriteAllText($launcher,'inert');$held=[IO.FileStream]::new($launcher,'Open','Read','Read');$desktop=[IO.FileStream]::new($lock,'CreateNew','ReadWrite','None')
                    $payload='if((Request-CafeGitHubHomeTraySettings) -cne ''Accepted''){throw ''Verified Desktop callback did not get acceptance.''}'
                    & $m {param($p,$h,$l,$d,$f,$c) Invoke-CafeVerifiedDesktopRunspace $p $h $l $d $f @{PairTag=('b'*64);Origin='inert'} -SettingsHandoff $c} $payload $held $launcher $desktop $lock $ctx
                }finally{if($desktop){$desktop.Dispose()};if($held){$held.Dispose()};[IO.File]::Delete($launcher);[IO.File]::Delete($lock);[IO.Directory]::Delete($root,$false)}
            }.ToString()).AddArgument($path).AddArgument($clientContext)
        }else{
            $null=$power.AddScript({param($module,$ctx) $m=Import-Module $module -PassThru -DisableNameChecking; & $m {param($c) Request-CafeSettingsHandoff $c {$true}} $ctx}.ToString()).AddArgument($path).AddArgument($clientContext)
        }
        $async=$power.BeginInvoke();$clock=[Diagnostics.Stopwatch]::StartNew();$accepted=0
        do{
            $result=& $module {param($l,$allow,$reject) Poll-CafeSettingsHandoffListener $l {param($phase) ($allow -and (-not $reject -or $phase -cne 'Commit'))}} $listener $Allow $RejectCommit
            if($result -ceq 'Accepted'){$accepted++}
            Start-Sleep -Milliseconds 30
        }while(-not $async.IsCompleted -and $clock.ElapsedMilliseconds -lt 7000)
        if(-not $async.IsCompleted){throw 'Client did not finish.'}
        $answer=@($power.EndInvoke($async))
        if($power.HadErrors -or $answer.Count -ne 1){throw 'Client failed.'}
        if($Allow -and -not $Wrong -and -not $RejectCommit){if(($ViaDesktop -and $answer[0] -cne 'Closed') -or (-not $ViaDesktop -and $answer[0] -cne 'Accepted') -or $accepted -ne 1){throw ('Exact handoff failed: '+$answer[0]+' '+$result+' accepted='+$accepted)}}
        elseif($answer[0] -ceq 'Accepted' -or $accepted){throw 'Rejected request opened settings.'}
        if((& $module {param($l) Poll-CafeSettingsHandoffListener $l {$true}} $listener) -ceq 'Accepted'){throw 'Replayed request accepted.'}
    }finally{$power.Dispose();& $module {param($l) Close-CafeSettingsHandoffListener $l} $listener}
}
Invoke-Fixture $true
Invoke-Fixture $false
Invoke-Fixture $true $true
Invoke-Fixture $true $false $true
Invoke-Fixture $true $false $false $true
'PASS: real owner-pinned named pipe Settings handshake, local process/session check, rejected guard/wrong identity, one-shot no replay; no GUI, command or live tray changes.'
