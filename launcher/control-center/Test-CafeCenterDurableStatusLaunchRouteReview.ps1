#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
Import-Module (Join-Path $PSScriptRoot 'CafeCenterDurableStatusLaunchTransformReview.psm1') -Force
$utf=[Text.UTF8Encoding]::new($false,$true)
$template=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'CafeCenterDurableStatusLaunchReview.Template.ps1'),$utf)
$bat=[IO.File]::ReadAllBytes((Join-Path $repo 'cafe.bat'));$agent=[IO.File]::ReadAllBytes((Join-Path $repo 'home-remote/HomeRemote.ps1'))
function Sha([byte[]]$Bytes){$h=[Security.Cryptography.SHA256]::Create();try{return [BitConverter]::ToString($h.ComputeHash($Bytes)).Replace('-','').ToLowerInvariant()}finally{$h.Dispose()}}
function Reject([scriptblock]$Action,[string]$Label){$failed=$false;try{& $Action}catch{$failed=$true};if(-not $failed){throw ('Expected refusal: '+$Label)}}
# Use the actual environment preparation from each transformed route, not
# a test reconstruction. The only child is an inert native pipeline probe;
# no synthetic holder, owner admission, or live route is invoked.
function Test-NativeCleanChild([string]$Text){
    $block=[regex]::Matches($Text,'(?ms)^# CAFE_ATTESTED_DURABLE_CENTER_ROUTE_V1\r?\n.*?^# END_CAFE_ATTESTED_DURABLE_CENTER_ROUTE_V1\r?$')
    if($block.Count -ne 1){throw 'Exact managed route helper missing.'}
    $tok=$null;$err=$null;$ast=[Management.Automation.Language.Parser]::ParseInput($block[0].Value,[ref]$tok,[ref]$err)
    if($err.Count){throw 'Managed route helper does not parse.'}
    $fn=$ast.FindAll({param($node)$node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq 'Open-CafeCenterDurableStatusHolderReview'},$true)
    if($fn.Count -ne 1){throw 'Exact managed route function missing.'}
    $try=$fn[0].Body.EndBlock.Statements | Where-Object {$_ -is [Management.Automation.Language.TryStatementAst]}
    $envStatements=@($try.Body.Statements | Where-Object {$_.Extent.Text -match '^\$system=|^\$windows=|^\$programs=|^\$temp=|^Assert-CafeCenterDurableLaunchPathReview \$temp |^\$start\.EnvironmentVariables\.Clear\(\)|^foreach\(\$item in \(\[ordered\]@\{SystemRoot='})
    if($envStatements.Count -ne 7){throw 'Exact clean child preparation statement count differs.'}
    $envCode=[scriptblock]::Create(($envStatements.Extent.Text -join "`n"))
    $local=[Environment]::GetFolderPath('LocalApplicationData');$profile=[Environment]::GetFolderPath('UserProfile')
    $ps=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
    $probe=@'
$ErrorActionPreference='Stop'
if($env:CAFE_WEB_ACTION -or $env:CAFE_HOME_ACTION -or $env:CAFE_LAUNCHER_TEST_MODE -or $env:CAFE_FAKE_SYNC_TOKEN){exit 91}
# Windows PowerShell may append its own .CPL suffix during engine startup.
$hasExecutable=($env:PATHEXT -cin @('.EXE','.EXE;.CPL'))
if(-not $hasExecutable -and $env:PATHEXT -and $env:PATHEXT -cne '.CPL' -and $env:PATHEXT -cne ';.CPL'){exit 92}
try{
    $null=& (Join-Path ([Environment]::SystemDirectory) 'where.exe') '/?' | Out-String
    if($LASTEXITCODE -ne 0 -or -not $hasExecutable){exit 93}
    exit 0
}catch{
    if(-not $hasExecutable -and $_.FullyQualifiedErrorId -ceq 'CantActivateDocumentInPipeline'){exit 23}
    exit 94
}
'@
    $encoded=[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($probe))
    $start=[Diagnostics.ProcessStartInfo]::new($ps,('-NoProfile -NonInteractive -EncodedCommand '+$encoded));$start.UseShellExecute=$false;$start.CreateNoWindow=$true
    $start.EnvironmentVariables['PATHEXT']='.PS1;.BAT;.CMD;.EXE';foreach($key in 'CAFE_WEB_ACTION','CAFE_HOME_ACTION','CAFE_LAUNCHER_TEST_MODE','CAFE_FAKE_SYNC_TOKEN'){$start.EnvironmentVariables[$key]='fixture-not-a-secret'}
    . $envCode
    $expectedNames=@('APPDATA','LOCALAPPDATA','PATH','PATHEXT','ProgramData','ProgramFiles','PSModulePath','SystemDrive','SystemRoot','TEMP','TMP','USERPROFILE','WINDIR')
    if($start.EnvironmentVariables['PATHEXT'] -cne '.EXE' -or $start.EnvironmentVariables.Count -ne $expectedNames.Count -or
       @($start.EnvironmentVariables.Keys | Where-Object {$_ -notin $expectedNames}).Count){throw 'Unexpected sanitized native child environment inventory.'}
    foreach($case in 'Fixed','MissingExtension'){
        if($case -ceq 'MissingExtension'){$start.EnvironmentVariables.Remove('PATHEXT')}
        $proc=[Diagnostics.Process]::Start($start)
        try{
            if(-not $proc.WaitForExit(10000)){throw 'Inert native child timed out.'}
            $expected=if($case -ceq 'Fixed'){0}else{23}
            if($proc.ExitCode -ne $expected){throw ('Native clean-child regression '+$case+' returned '+$proc.ExitCode)}
        }finally{if(-not $proc.HasExited){$proc.Kill()};$proc.Dispose()}
    }
}
$disabled='{"schema":1,"status":"DisabledPendingIndependentAdmission"}'
$off=Add-CafeCenterDurableRouteTransformationReview $bat $agent $disabled $template
if($off.Applied -or (Sha $off.Bat) -cne (Sha $bat) -or (Sha $off.Agent) -cne (Sha $agent)){throw 'Disarmed transform modified raw source.'}
. ([scriptblock]::Create($template.Replace('__ADMITTED_HOLDER_POLICY_JSON__',$disabled)))
if(Open-CafeCenterDurableStatusHolderReview){throw 'Disarmed normal route invoked a process.'}
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeDurableLaunchRouteReview-'+[guid]::NewGuid().ToString('N'))
$dirs=[Collections.Generic.List[string]]::new();$files=[Collections.Generic.List[string]]::new()
try{
    # Inert synthetic files exercise only the private route plan and exact
    # two-member opening. No actual installed files, child or holder execute.
    $holderBytes=$utf.GetBytes('throw ''SYNTHETIC HOLDER MUST NEVER EXECUTE''')
    $proofBytes=$utf.GetBytes('SYNTHETIC NON-AUTHORITY FIXTURE')
    $policy=[ordered]@{schema=1;status='IndependentHolderAdmitted';holderSha256=(Sha $holderBytes);holderBytes=[int]$holderBytes.Length;holderSource=('a'*40);proofSha256=(Sha $proofBytes);proofBytes=[int]$proofBytes.Length}
    $json=ConvertTo-Json -InputObject $policy -Compress
    $built=Add-CafeCenterDurableRouteTransformationReview $bat $agent $json $template
    if(-not $built.Applied -or -not (Test-CafeCenterDurableRouteRoundTripReview $bat $agent $built.Bat $built.Agent $json $template)){throw 'Exact dual managed transformation differs.'}
    $old='362244c3f5ee7b4d4c5432bdcb377d335bbcbd05e4de36e88e06fefdc2fb16be'
    foreach($text in @($utf.GetString($built.Bat),$utf.GetString($built.Agent))){
        if([regex]::Matches($text,[regex]::Escape('if(Open-CafeCenterDurableStatusHolderReview){return}')).Count -ne 1 -or -not $text.Contains($old)){throw 'Normal route or old .19 fallback changed.'}
        Test-NativeCleanChild $text
    }
    'PASS: real WinPS5.1 sanitized child native pipeline from both generated routes; missing extension reproduces exact refusal; no inherited action/auth/test input.'
    $agentPin="    return '"+(Sha $built.Agent)+"'"
    if(-not $utf.GetString($built.Bat).Contains($agentPin)){throw 'Exact transformed Home Agent pin missing.'}
    $bad=[byte[]]$built.Agent.Clone();$bad[$bad.Length-1]=$bad[$bad.Length-1] -bxor 1
    if(Test-CafeCenterDurableRouteRoundTripReview $bat $agent $built.Bat $bad $json $template){throw 'Changed transformed Agent accepted.'}
    $badBat=$utf.GetBytes($utf.GetString($built.Bat).Replace('if(Open-CafeCenterDurableStatusHolderReview){return}','if(Open-CafeCenterDurableStatusHolderReview){throw ''wrong''}'))
    if(Test-CafeCenterDurableRouteRoundTripReview $bat $agent $badBat $built.Agent $json $template){throw 'Changed fallback hook accepted.'}
    Reject {Add-CafeCenterDurableRouteTransformationReview $bat $agent ($json.Replace('IndependentHolderAdmitted','AdmittedByLocalFile')) $template} 'local marker policy'
    Reject {Add-CafeCenterDurableRouteTransformationReview $bat $agent ($json+' ') $template} 'noncanonical policy bytes'
    $generated=$template.Replace('__ADMITTED_HOLDER_POLICY_JSON__',$json)
    . ([scriptblock]::Create($generated))
    $p=Get-CafeCenterDurableLaunchPolicyReview
    if(-not (Test-CafeCenterDurableLaunchPolicyReview $p)){throw 'Strict route policy shape differs.'}
    foreach($rel in @('','CafeLauncher','CafeLauncher\ControlCenter','CafeLauncher\ControlCenter\DurableStatusHolder',('CafeLauncher\ControlCenter\DurableStatusHolder\'+$p.holderSha256),'CafeLauncher\ControlCenter\DurableStatusHolderProofs',('CafeLauncher\ControlCenter\DurableStatusHolderProofs\'+$p.holderSha256))){
        $path=if($rel){Join-Path $root $rel}else{$root};$null=[IO.Directory]::CreateDirectory($path);$dirs.Add($path)
    }
    $settings=Join-Path $root 'CafeLauncher\DeviceSettings.json';$files.Add($settings)
    [IO.File]::WriteAllText($settings,'{"Environment":"HomePC"}',$utf)
    if(-not (Test-CafeCenterDurableLaunchHomeModeReview $root)){throw 'Exact Home mode fixture refused.'}
    foreach($badMode in '{"Environment":"CafePC"}','{"Environment":"HomePC","Environment":"HomePC"}','{"environment":"HomePC"}','{"Environm\u0065nt":"HomePC"}'){
        [IO.File]::WriteAllText($settings,$badMode,$utf);if(Test-CafeCenterDurableLaunchHomeModeReview $root){throw 'Unexpected noncanonical Home mode accepted.'}
    }
    $slot=Join-Path $root ('CafeLauncher\ControlCenter\DurableStatusHolder\'+$p.holderSha256)
    $proofSlot=Join-Path $root ('CafeLauncher\ControlCenter\DurableStatusHolderProofs\'+$p.holderSha256)
    $hp=Join-Path $slot 'CafeControlCenterDurableStatusHolder.ps1';$pp=Join-Path $proofSlot 'durable-holder-proof.jsonl'
    foreach($n in @('CafeControlCenter.ps1','control-center-proof.jsonl','CafeControlCenterDurableInstalledProof.exe','durable-installed.review.json','durable-host-proof.jsonl')){$f=Join-Path $slot $n;[IO.File]::WriteAllBytes($f,[byte[]]@(1));$files.Add($f)}
    [IO.File]::WriteAllBytes($hp,$holderBytes);$files.Add($hp);[IO.File]::WriteAllBytes($pp,$proofBytes);$files.Add($pp)
    $programs=Join-Path $root 'Programs';[void][IO.Directory]::CreateDirectory($programs);$dirs.Add($programs)
    $link=Join-Path $programs 'Cafe Control Center - Durable verified status.lnk';$files.Add($link)
    if(Open-CafeCenterDurableAdmissionLinkReview $programs $root $p){throw 'Partial stage without separate admission link accepted.'}
    $exe=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
    $exactArgs=New-CafeCenterDurableAdmissionArgumentsReview $p
    $shell=New-Object -ComObject WScript.Shell
    try{
        foreach($change in 'Description','Arguments','WorkingDirectory','TargetPath','WindowStyle','Exact'){
            $l=$shell.CreateShortcut($link)
            try{$l.TargetPath=if($change -ceq 'TargetPath'){Join-Path ([Environment]::SystemDirectory) 'cmd.exe'}else{$exe};$l.Arguments=if($change -ceq 'Arguments'){$exactArgs+'x'}else{$exactArgs};$l.WorkingDirectory=if($change -ceq 'WorkingDirectory'){$root}else{$slot};$l.Description=if($change -ceq 'Description'){'Cafe Control Center (verified installed status only)'}else{'Cafe Control Center (verified)'};$l.WindowStyle=if($change -ceq 'WindowStyle'){3}else{1};$l.Hotkey='';$l.Save()}finally{[void][Runtime.InteropServices.Marshal]::ReleaseComObject($l)}
            $held=Open-CafeCenterDurableAdmissionLinkReview $programs $root $p
            if($change -ceq 'Exact'){
                if(-not $held){throw 'Exact separate inert admission shortcut refused.'}
                try{Reject {$f=[IO.FileStream]::new($link,'Open','Write','Read');$f.Dispose()} 'mutate held separate admission link'}finally{$held.Dispose()}
            }elseif($held){$held.Dispose();throw ('Mismatched separate admission shortcut accepted: '+$change)}
        }
    }finally{[void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell)}
    $plan=New-CafeCenterDurableLaunchPlanReview $root $p
    try{
        if($plan.Directory -cne $slot -or $plan.Holder.Name -cne $hp -or $plan.Proof.Name -cne $pp){throw 'Exact holder route coordinates differ.'}
        $encoded=($plan.Arguments -split ' ')[-1];$child=[Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($encoded))
        $t=$null;$e=$null;[void][Management.Automation.Language.Parser]::ParseInput($child,[ref]$t,[ref]$e)
        if($e.Count -or -not $child.Contains('-VerifiedHolderBuildSource') -or -not $child.Contains('-VerifiedHolderProofSha256') -or $child -match '__[A-Z_]+__'){throw 'Exact child route contract differs.'}
        Reject {$f=[IO.FileStream]::new($hp,'Open','Write','Read');$f.Dispose()} 'mutate held holder'
    }finally{$plan.Proof.Dispose();$plan.Holder.Dispose()}
    [IO.File]::AppendAllText($pp,'changed');Reject {New-CafeCenterDurableLaunchPlanReview $root $p} 'changed self proof'
    [IO.File]::WriteAllBytes($pp,$proofBytes)
    $extra=Join-Path $slot 'extra';[IO.File]::WriteAllBytes($extra,[byte[]]@(1));$files.Add($extra)
    Reject {New-CafeCenterDurableLaunchPlanReview $root $p} 'unexpected holder slot member'
    [IO.File]::Delete($extra)
    'PASS: disarmed no-op, exact managed Home dual transform/Agent pin, retained old fallback, strict held separate admission link and holder route/child contract, tampering refusal. No holder or owner invocation.'
}finally{foreach($f in $files){if([IO.File]::Exists($f)){[IO.File]::Delete($f)}};for($i=$dirs.Count-1;$i -ge 0;$i--){if([IO.Directory]::Exists($dirs[$i])){[IO.Directory]::Delete($dirs[$i],$false)}}}
