#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'

# Bounded independent read-only CLI calls. Callers validate the whole result
# before downloading or publishing. No worker changes process environment,
# writes the repository or survives the batch. Mutable publication/policy checks
# remain synchronous in the caller.
function Invoke-CafePromotionReadBatch([string]$Gh,[Collections.IDictionary]$Commands){
    if(-not $Gh -or $Commands.Count -lt 1 -or $Commands.Count -gt 5){
        throw 'Invalid bounded promotion read batch.'
    }
    # Validate the entire batch before launch, even though callers supply only
    # fixed internal arguments, never dynamic CLI input from a response.
    foreach($key in $Commands.Keys){
        $commandArgs=[string[]]$Commands[$key]
        if($key -cnotmatch '\A[a-zA-Z][a-zA-Z0-9.-]{0,63}\z' -or $commandArgs.Count -lt 2){throw 'Invalid promotion read command.'}
        $api=$commandArgs.Count -eq 4 -and $commandArgs[0] -ceq 'api' -and $commandArgs[1] -ceq '--hostname' -and
            $commandArgs[2] -ceq 'github.com' -and $commandArgs[3] -cmatch '\Arepos/fabjoncela/Cs-script/(?:actions/runs/[1-9][0-9]*(?:/(?:jobs|attempts/[1-9][0-9]*/jobs|artifacts\?name=cafe-github-(?:runtime-review-not-for-install|core-setup-not-activated)))?|actions/artifacts/[1-9][0-9]*|compare/[a-f0-9]{40}\.\.\.[a-f0-9]{40})\z'
        $proof=$commandArgs.Count -gt 4 -and $commandArgs[0] -ceq 'attestation' -and $commandArgs[1] -ceq 'verify'
        if(-not ($api -or $proof)){throw 'Only fixed read-only promotion commands are allowed.'}
    }
    $worker={
        param([string]$Exe,[string[]]$Arguments)
        $ErrorActionPreference='Stop'
        $output=@(& $Exe @Arguments)
        if($LASTEXITCODE -ne 0){throw 'Read command failed.'}
        [pscustomobject]@{Output=$output}
    }
    $active=[Collections.Generic.List[object]]::new()
    try{
        foreach($key in $Commands.Keys){
            $ps=[PowerShell]::Create()
            $slot=[pscustomobject]@{Key=$key;Shell=$ps;Invocation=$null}
            $active.Add($slot)
            $null=$ps.AddScript($worker.ToString()).AddArgument($Gh).AddArgument([string[]]$Commands[$key])
            $slot.Invocation=$ps.BeginInvoke()
        }
        $answer=@{}
        $failed=$false
        foreach($slot in $active){
            try{
                $result=@($slot.Shell.EndInvoke($slot.Invocation))
                if($slot.Shell.HadErrors -or $result.Count -ne 1 -or $null -eq $result[0].PSObject.Properties['Output']){
                    throw 'Read batch returned an unexpected response.'
                }
                # Wrapper always keeps the output array (including zero lines).
                $answer[$slot.Key]=@($result[0].Output)
            }catch{$failed=$true}
        }
        # Even on one failure, join every already-started read before returning
        # to the caller. In particular no worker may see a later GH_TOKEN switch.
        if($failed){throw 'Independent promotion read failed; no publication is authorized.'}
        return $answer
    }finally{
        foreach($slot in $active){
            # Also drain all already-started reads if creating a sibling
            # pipeline failed. Never leave a process running into later stages.
            try{
                if($null -ne $slot.Invocation -and -not $slot.Invocation.IsCompleted){
                    try{$null=$slot.Shell.EndInvoke($slot.Invocation)}catch{}
                }
            }finally{$slot.Shell.Dispose()}
        }
    }
}
Export-ModuleMember -Function Invoke-CafePromotionReadBatch
