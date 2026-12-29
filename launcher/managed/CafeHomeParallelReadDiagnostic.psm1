#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
# Separate instrumented copy of the native worker. Production publisher/helper
# deliberately unchanged. Only fixed stage keys leave this diagnostic.
function Assert-CafeHomeDiagnosticCommands([string]$Gh,[Collections.IDictionary]$Commands){
    $allowed=@('Run','Artifact','Jobs','Listed','Comparison','ManifestProof','ZipProof')
    if(-not $Gh -or $Commands.Count -lt 1 -or $Commands.Count -gt 5){throw 'Diagnostic command set rejected.'}
    foreach($key in $Commands.Keys){
        $a=[string[]]$Commands[$key]
        if($key -cnotin $allowed){throw 'Diagnostic stage rejected.'}
        $paths=@{
            Run='actions/runs/[1-9][0-9]*'
            Artifact='actions/artifacts/[1-9][0-9]*'
            Jobs='actions/runs/[1-9][0-9]*/attempts/[1-9][0-9]*/jobs'
            Listed='actions/runs/[1-9][0-9]*/artifacts\?name=cafe-github-runtime-review-not-for-install'
            Comparison='compare/[a-f0-9]{40}\.\.\.[a-f0-9]{40}'
        }
        $api=$key -cin $allowed[0..4] -and $a.Count -eq 4 -and $a[0] -ceq 'api' -and $a[1] -ceq '--hostname' -and $a[2] -ceq 'github.com' -and $a[3] -cmatch ('\Arepos/fabjoncela/Cs-script/'+$paths[$key]+'\z')
        $proof=$key -cin $allowed[5..6] -and $a.Count -eq 22 -and $a[0] -ceq 'attestation' -and $a[1] -ceq 'verify' -and $a[3] -ceq '--bundle' -and $a[5] -ceq '--repo' -and $a[6] -ceq 'fabjoncela/Cs-script' -and $a[7] -ceq '--signer-workflow' -and $a[8] -ceq 'fabjoncela/Cs-script/.github/workflows/cafe-managed-github-release.yml' -and $a[9] -ceq '--signer-digest' -and $a[10] -cmatch '\A[a-f0-9]{40}\z' -and $a[11] -ceq '--source-ref' -and $a[12] -cmatch '\Arefs/tags/cafe-github-home-v[0-9.]+\z' -and $a[13] -ceq '--source-digest' -and $a[14] -ceq $a[10] -and $a[15] -ceq '--cert-oidc-issuer' -and $a[16] -ceq 'https://token.actions.githubusercontent.com' -and $a[17] -ceq '--predicate-type' -and $a[18] -ceq 'https://slsa.dev/provenance/v1' -and $a[19] -ceq '--deny-self-hosted-runners' -and $a[20] -ceq '--hostname' -and $a[21] -ceq 'github.com'
        if($proof){$expected=if($key -ceq 'ManifestProof'){'cafe-home-runtime.manifest.json'}else{'cafe-home-runtime.zip'}; $proof=([IO.Path]::GetFileName($a[2]) -ceq $expected -and [IO.Path]::GetFileName($a[4]) -ceq 'runtime-proof.jsonl' -and [IO.Path]::GetDirectoryName($a[2]) -ceq [IO.Path]::GetDirectoryName($a[4]))}
        if(-not ($api -or $proof)){throw 'Diagnostic command rejected.'}
    }
}
function Invoke-CafeHomeDiagnosticReads([string]$Gh,[Collections.IDictionary]$Commands,[switch]$Serial){
    Assert-CafeHomeDiagnosticCommands $Gh $Commands
    # Native calls in the current parent runspace, synchronously. Redirect
    # stderr into memory (never print it); WinPS can represent benign native
    # stderr as ErrorRecords when redirected, so classify those separately
    # rather than applying the child Stop-on-stream semantics.
    if($Serial){
        $answer=@{}
        foreach($key in $Commands.Keys){
            $watch=[Diagnostics.Stopwatch]::StartNew()
            $status='InvocationError';$output=@()
            try{
                $saved=$ErrorActionPreference
                $ErrorActionPreference='Continue'
                $priorVar=Get-Variable LASTEXITCODE -Scope Global -ErrorAction SilentlyContinue;$hadPrior=$null -ne $priorVar;$priorExit=if($hadPrior){$priorVar.Value}else{$null}
                $global:LASTEXITCODE=$null
                try{$a=[string[]]$Commands[$key];$captured=@(& $Gh @a 2>&1)}
                finally{$exit=$global:LASTEXITCODE;$ErrorActionPreference=$saved;if($hadPrior){$global:LASTEXITCODE=$priorExit}else{Remove-Variable LASTEXITCODE -Scope Global -ErrorAction SilentlyContinue}}
                $errors=@($captured | Where-Object {$_ -is [Management.Automation.ErrorRecord]})
                $ordinary=@($captured | Where-Object {$_ -isnot [Management.Automation.ErrorRecord]})
                if($null -eq $exit -or @($errors | Where-Object {$_.FullyQualifiedErrorId -notmatch '^NativeCommandError'}).Count -or @($ordinary | Where-Object {$_ -isnot [string]}).Count){$status='InvocationError'}
                elseif($exit -ne 0){$status='NativeExitNonzero'}
                else{$output=$ordinary;$status=if($errors.Count){'SuccessWithStderr'}else{'Success'}}
            }catch{$status='InvocationError';$output=@()}
            finally{$watch.Stop()}
            $answer[$key]=[pscustomobject]@{Status=$status;Milliseconds=[int][math]::Min(300000,$watch.ElapsedMilliseconds);Output=$output}
        }
        return $answer
    }
    $worker={
        param([string]$Exe,[string[]]$Arguments)
        $ErrorActionPreference='Stop'
        $watch=[Diagnostics.Stopwatch]::StartNew()
        $output=@();$label='InvocationError'
        try{
            $output=@(& $Exe @Arguments)
            $label=if($LASTEXITCODE -eq 0){'Success'}else{'NativeExitNonzero'}
        }catch{
            $label=if($_.FullyQualifiedErrorId -match 'NativeCommandError'){ 'NativeStderrOrStreamError' }else{'InvocationError'}
        }finally{$watch.Stop()}
        if($label -cne 'Success'){$output=@()}
        [pscustomobject]@{Status=$label;Output=$output;Milliseconds=[int][math]::Min(300000,$watch.ElapsedMilliseconds)}
    }
    $active=[Collections.Generic.List[object]]::new()
    $answer=@{}
    function Finish-Slot($slot){
        $status='InvocationError';$output=@();$duration=$null
        try{
            if($null -eq $slot.Invocation){$status='LaunchRefused'}
            elseif(-not $slot.Invocation.AsyncWaitHandle.WaitOne(45000)){$status='DeadlineObserved';$slot.Shell.Stop()}
            else{
                $result=@($slot.Shell.EndInvoke($slot.Invocation))
                if($slot.Shell.HadErrors){$status='NativeStderrOrStreamError'}
                elseif($result.Count -ne 1 -or $null -eq $result[0].PSObject.Properties['Status'] -or $null -eq $result[0].PSObject.Properties['Output'] -or $null -eq $result[0].PSObject.Properties['Milliseconds'] -or $result[0].Milliseconds -isnot [int] -or $result[0].Milliseconds -lt 0 -or $result[0].Milliseconds -gt 300000){$status='OutputShapeRejected'}
                elseif($result[0].Status -cnotin @('Success','NativeExitNonzero','NativeStderrOrStreamError','InvocationError')){$status='OutputShapeRejected'}
                else{$status=$result[0].Status;$duration=$result[0].Milliseconds;if($status -ceq 'Success'){$output=@($result[0].Output)}}
            }
        }catch{if($status -cne 'DeadlineObserved'){$status='InvocationError'}}
        finally{$slot.Watch.Stop();$slot.Shell.Dispose();$slot.Disposed=$true}
        if($null -eq $duration){$duration=[int][math]::Min(300000,$slot.Watch.ElapsedMilliseconds)}
        $answer[$slot.Key]=[pscustomobject]@{Status=$status;Milliseconds=$duration;Output=$output}
    }
    try{
        foreach($key in $Commands.Keys){
            $ps=[PowerShell]::Create()
            $slot=[pscustomobject]@{Key=$key;Shell=$ps;Invocation=$null;Watch=[Diagnostics.Stopwatch]::StartNew();Disposed=$false}
            $active.Add($slot)
            try{
                $null=$ps.AddScript($worker.ToString()).AddArgument($Gh).AddArgument([string[]]$Commands[$key])
                $slot.Invocation=$ps.BeginInvoke()
            }catch{}

        }
        foreach($slot in $active){Finish-Slot $slot}
        return $answer
    }finally{
        foreach($slot in $active){if(-not $slot.Disposed){Finish-Slot $slot}}
    }
}
Export-ModuleMember -Function Invoke-CafeHomeDiagnosticReads,Assert-CafeHomeDiagnosticCommands
