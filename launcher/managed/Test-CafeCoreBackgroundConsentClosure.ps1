#Requires -Version 5.1
# Native nested timer/click regression; no visible form or real action.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$source=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'CafeManagedGitHubCoreFirstInstall.psm1'))
$start=$source.IndexOf('        function Request-CafeGitHubCoreUpdateNow {')
$end=$source.IndexOf('        # Match the portable',$start)
if($start -lt 0 -or $end -le $start){throw 'Expected exact native desktop callback source.'}
$callbacks=$source.Substring($start,$end-$start)
$modal='if\(\[Windows\.Forms\.MessageBox\]::Show\(\$(?:Window|targetWindow),\$msg,''Verified Cafe Update'',''YesNo'',''Question'',''Button2''\) -ne ''Yes''\)\{return\}'
$game='\(Get-Process -Name cs2 -ErrorAction SilentlyContinue\)'
if([regex]::Matches($callbacks,$modal).Count -ne 1 -or [regex]::Matches($callbacks,$game).Count -ne 1){throw 'Unexpected fixture substitution boundary.'}
$parent=[IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$root=Join-Path $parent ('CafeCoreConsentClosureTest-'+[Guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($root)
try{
    foreach($case in 'Accept','Decline','Mismatch'){
        $directory=Join-Path $root $case;$null=[IO.Directory]::CreateDirectory($directory)
        $fixture=Join-Path $directory 'callback.ps1'
        $choice=if($case -ceq 'Decline'){'No'}else{'Yes'}
        # Only the consent modal and game observation are substituted. The
        # actual timer, nested click, proof-context gate and close remain exact.
        $body=[regex]::Replace($callbacks,$modal,("if('"+$choice+"' -ne 'Yes'){return}"))
        $body=[regex]::Replace($body,$game,'$false')
        $head=@'
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$fixture=$PSScriptRoot
$payload=Join-Path $fixture 'inert-body';$lock=Join-Path $fixture 'inert-lock'
[IO.File]::WriteAllText($payload,'inert')
'@
        $tail=@'
$h=[IO.FileStream]::new($payload,'Open','Read','Read');$lease=[IO.FileStream]::new($lock,'CreateNew','ReadWrite','None')
try{
    $env:CAFE_MANAGED_LAUNCH='1';$env:CAFE_SCRIPT=$payload
    $script:CafeCoreManualUpdateRequested=$false;$script:CafeCoreBackgroundAccepted=$false
    $script:CafeCoreVerifiedUpdateContext=@{File=$h;Lease=$lease;Path=$payload;Lock=$lock;Allowed=$true}
    $script:CafeCoreBackgroundOffer=$null
    $script:CafeCoreBackgroundRead=[Threading.Tasks.Task]::FromResult('Available|2026.12.24.8|'+('a'*40))
    $form=[Windows.Forms.Form]::new();$label=[Windows.Forms.Label]::new();$form.Controls.Add($label);$label.Text='fixture'
    try{
        Start-CafeGitHubCoreBackgroundUpdateBanner $form $label
        $clock=[Diagnostics.Stopwatch]::StartNew()
        while($label.Text -notlike 'Verified Cafe update*' -and $clock.ElapsedMilliseconds -lt 3000){[Windows.Forms.Application]::DoEvents();Start-Sleep -Milliseconds 25}
        if($label.Text -cne 'Verified Cafe update 2026.12.24.8 available - click to update'){throw 'Inert timer did not show the exact verified version.'}
        if('__CASE__' -ceq 'Mismatch'){$script:CafeCoreBackgroundOffer.Source=('b'*40)}
        $click=$label.GetType().GetMethod('OnClick',[Reflection.BindingFlags]'Instance, NonPublic')
        # The real CLR event propagates an exception to the test, not a JIT modal.
        $null=$click.Invoke($label,@([EventArgs]::Empty))
        if('__CASE__' -ceq 'Accept'){
            if(-not $script:CafeCoreBackgroundAccepted -or -not $script:CafeCoreManualUpdateRequested -or -not $form.IsDisposed){throw 'Real Yes callback did not close and request exact handoff.'}
        }else{
            if($script:CafeCoreBackgroundAccepted -or $script:CafeCoreManualUpdateRequested -or $form.IsDisposed){throw 'Declined/mismatched offer changed the current window.'}
            $form.Close()
            if(-not $form.IsDisposed){throw 'Inert form cleanup did not close.'}
        }
        'PASS: nested native timer and click __CASE__'
    }finally{if(-not $form.IsDisposed){$form.Dispose()}}
}finally{$h.Dispose();$lease.Dispose()}
'@
        $tail=$tail.Replace('__CASE__',$case)
        [IO.File]::WriteAllText($fixture,$head+[Environment]::NewLine+$body+[Environment]::NewLine+$tail,[Text.UTF8Encoding]::new($true))
        $exe=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
        $rows=@(& $exe -NoProfile -NonInteractive -STA -File $fixture)
        if($LASTEXITCODE -or $rows -cnotcontains ('PASS: nested native timer and click '+$case)){throw ('Native nested click fixture failed: '+$case)}
        $rows|Where-Object {$_ -ceq ('PASS: nested native timer and click '+$case)}
    }
}finally{
    if([IO.Path]::GetFullPath($root).StartsWith($parent,[StringComparison]::OrdinalIgnoreCase) -and [IO.Path]::GetFileName($root) -like 'CafeCoreConsentClosureTest-*'){Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue}
}
