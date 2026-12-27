#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$m=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubStarterServeEnrollment.psm1') -PassThru -Force
$setup=& $m {Get-Command Invoke-CafeManagedStarterServeExchange}
$token=[Security.SecureString]::new()
foreach($c in ('A'*43).ToCharArray()){$token.AppendChar($c)}
$token.MakeReadOnly()
$origin='https://fixture.fixture-tailnet.ts.net:9443'
try{
    foreach($case in @('Declined','WrongPair','WrongOrigin','Replay','Funnel','Unrecognized','Allowed')){
        $c=@{Checks=0;Calls=0;Enrolled=0;Nonce=''}
        $fresh={$c.Checks++;return ($case -cne 'Declined' -and -not ($case -ceq 'WrongPair' -and $c.Checks -gt 1))}.GetNewClosure()
        $transport={
            param($e,$credential)
            $c.Calls++
            if(-not [object]::ReferenceEquals($credential,$token)){throw 'An unrelated credential was used.'}
            $body=[Text.Encoding]::ASCII.GetString($e.Body)|ConvertFrom-Json
            if($e.Endpoint.AbsoluteUri -ceq ($origin+'/device/starter/serve-check')){
                $c.Nonce=$body.nonce
                $answer=@{nonce=$(if($case -ceq 'Replay'){'0'*64}else{$body.nonce});
                    origin=$(if($case -ceq 'WrongOrigin'){'https://other.test.ts.net'}else{$origin});
                    private_serve=($case -cne 'Funnel')}
                if($case -ceq 'Unrecognized'){$answer.details='not allowed'}
                return ,[Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $answer -Compress))
            }
            if($e.Endpoint.AbsoluteUri -cne ($origin+'/device/starter/enroll') -or
               $body.opt_in -isnot [bool] -or -not $body.opt_in -or $body.private_nonce -cne $c.Nonce){throw 'Unexpected enrollment transport.'}
            $c.Enrolled++
            return ,[Text.Encoding]::ASCII.GetBytes(('{"token":"'+('T'*43)+'"}'))
        }.GetNewClosure()
        $answer=& $setup $origin 'S-1-5-21-1-2-3-1001' $token $fresh $transport
        try{
            if($case -ceq 'Allowed'){
                if(-not $answer -or $answer.Status -cne 'Enrolled' -or $c.Enrolled -ne 1 -or -not $answer.ScopedToken.IsReadOnly()){
                    throw 'Managed setup did not bind one enrollment to authenticated fresh Serve proof.'
                }
            }elseif($answer -or $c.Enrolled -or ($case -ceq 'Declined' -and $c.Calls)){
                throw "Unsafe enrollment on $case."
            }
        }finally{if($answer -and $answer.ScopedToken){$answer.ScopedToken.Dispose()}}
    }
    # Diagnostics are optional, private fixed-code metadata only; neither
    # the request/response token nor an arbitrary exception may escape.
    foreach($pair in @(@(200,'Http200'),@(302,'Http3xx'),@(401,'Http401'),@(403,'Http403'),@(409,'Http409'),@(418,'Http4xx'),@(503,'Http5xx'),@(0,'HttpOther'))){
        if((& $m {param($code) Get-CafeStarterDiagnosticHttpClass $code} $pair[0]) -cne $pair[1]){throw 'HTTP diagnostic class not bounded.'}
    }
    # Closed backend rejection hint, never a retry/retirement authorization.
    $expectedTriples=@(
        @('ChallengeTransport',400,'challenge_shape'),@('ChallengeTransport',403,'challenge_owner_route'),@('ChallengeTransport',409,'challenge_topology'),
        @('CommitTransport',400,'commit_shape'),@('CommitTransport',403,'commit_owner_route'),@('CommitTransport',409,'commit_approval'),
        @('CommitTransport',409,'commit_topology'),@('CommitTransport',409,'commit_registration')
    )
    foreach($triple in $expectedTriples){
        $headers=[Net.WebHeaderCollection]::new()
        $headers.Add('X-Cafe-Starter-Rejection',$triple[2])
        $observed=& $m {param($p,$s,$h) Get-CafeStarterDiagnosticRejection $p $s $h} $triple[0] $triple[1] $headers
        if($observed -cne $triple[2]){throw 'Exact rejection category not preserved.'}
        $wrongPhase=if($triple[0] -ceq 'ChallengeTransport'){'CommitTransport'}else{'ChallengeTransport'}
        foreach($negative in @(@($wrongPhase,$triple[1]),@($triple[0],200),@($triple[0],401),@($triple[0],500),@('Retirement',$triple[1]))){
            if(& $m {param($p,$s,$h) Get-CafeStarterDiagnosticRejection $p $s $h} $negative[0] $negative[1] $headers){throw 'Mismatched rejection category escaped.'}
        }
    }
    foreach($badValue in @('commit_approval,commit_approval','COMMIT_APPROVAL','commit_other','commit_approval private sentinel',('commit_'+[char]0xAD+'approval'))){
        $headers=[Net.WebHeaderCollection]::new()
        $headers.Add('X-Cafe-Starter-Rejection',$badValue)
        if(& $m {param($h) Get-CafeStarterDiagnosticRejection 'CommitTransport' 409 $h} $headers){throw 'Unrecognized or composite rejection escaped.'}
    }
    $headers=[Net.WebHeaderCollection]::new()
    $headers.Add('X-Cafe-Starter-Rejection','commit_approval')
    $headers.Add('X-Cafe-Starter-Rejection','commit_approval')
    if(& $m {param($h) Get-CafeStarterDiagnosticRejection 'CommitTransport' 409 $h} $headers){throw 'Duplicate rejection escaped.'}
    if(& $m {Get-CafeStarterDiagnosticRejection 'CommitTransport' 409 ([Net.WebHeaderCollection]::new())}){throw 'Absent rejection escaped.'}
    # Exercise the actual managed Wait-CafeManagedStarterEnrollmentIO deadline branch,
    # not just a fake sender that reports Timeout. This disposable module
    # instance changes only its fixture-local budget; no network is opened.
    $expired=& $m {
        $before=$script:EnrollmentTransportBudget;$trace=@{HttpClass='NotObserved'};$threw=$false
        try{
            $script:EnrollmentTransportBudget=0
            try{Wait-CafeManagedStarterEnrollmentIO $null ([Diagnostics.Stopwatch]::StartNew()) $trace}catch{$threw=$true}
            return ($threw -and $trace.HttpClass -ceq 'Timeout')
        }finally{$script:EnrollmentTransportBudget=$before}
    }
    if($expired -isnot [bool] -or -not $expired){throw 'Actual expired I/O deadline did not report Timeout.'}
    $pendingTimeout=& $m {
        $before=$script:EnrollmentTransportBudget;$trace=@{HttpClass='NotObserved'};$threw=$false
        $pending=[Threading.Tasks.TaskCompletionSource[object]]::new()
        try{
            $script:EnrollmentTransportBudget=5
            try{Wait-CafeManagedStarterEnrollmentIO $pending.Task ([Diagnostics.Stopwatch]::StartNew()) $trace}catch{$threw=$true}
            return ($threw -and $trace.HttpClass -ceq 'Timeout')
        }finally{$script:EnrollmentTransportBudget=$before;$null=$pending.TrySetCanceled()}
    }
    if($pendingTimeout -isnot [bool] -or -not $pendingTimeout){throw 'Actual pending I/O deadline did not report Timeout.'}
    foreach($case in @('ChallengeForbidden','WrongProof','CommitConflict','LostCommit','Allowed')){
        $trace=@{};$c=@{Calls=0;Commits=0;Nonce=''}
        $send={
            param($e,$credential,$diag)
            $c.Calls++
            $expectedPhase=if($e.Endpoint.AbsoluteUri -ceq ($origin+'/device/starter/serve-check')){'ChallengeTransport'}else{'CommitTransport'}
            if($e.EnrollmentDiagnosticPhase -cne $expectedPhase){throw 'Managed enrollment diagnostic phase absent.'}
            if($e.Endpoint.AbsoluteUri -ceq ($origin+'/device/starter/serve-check')){
                $data=[Text.Encoding]::ASCII.GetString($e.Body)|ConvertFrom-Json
                $c.Nonce=$data.nonce
                if($case -ceq 'ChallengeForbidden'){$diag.Transport='ResponseWait';$diag.HttpClass='Http403';throw 'PRIVATE-SENTINEL-HTTP-BODY'}
                $diag.Transport='ResponseComplete';$diag.HttpClass='Http200'
                return ,[Text.Encoding]::UTF8.GetBytes((ConvertTo-Json @{nonce=$c.Nonce;origin=$origin;private_serve=($case -cne 'WrongProof')} -Compress))
            }
            $c.Commits++
            if($case -ceq 'CommitConflict'){$diag.Transport='ResponseWait';$diag.HttpClass='Http409';throw 'PRIVATE-SENTINEL-HTTP-BODY'}
            if($case -ceq 'LostCommit'){$diag.Transport='ResponseWait';$diag.HttpClass='Timeout';throw 'PRIVATE-SENTINEL-HTTP-BODY'}
            $diag.Transport='ResponseComplete';$diag.HttpClass='Http200'
            return ,[Text.Encoding]::ASCII.GetBytes(('{"token":"'+('T'*43)+'"}'))
        }.GetNewClosure()
        $answer=& $setup $origin 'S-1-5-21-1-2-3-1001' $token {$true} $send -Trace $trace
        try{
            $expected=@{
                ChallengeForbidden=@('ChallengeTransport','TransportUnavailable','ResponseWait','Http403',1,0)
                WrongProof=@('ChallengeProof','FreshPrivateProofRejected','ResponseComplete','Http200',1,0)
                CommitConflict=@('CommitTransport','TransportUnavailable','ResponseWait','Http409',2,1)
                LostCommit=@('CommitTransport','TransportUnavailable','ResponseWait','Timeout',2,1)
                Allowed=@('CommitReply','Accepted','ResponseComplete','Http200',2,1)
            }[$case]
            if(($trace.Phase,$trace.Reason,$trace.Transport,$trace.HttpClass,$c.Calls,$c.Commits -join '|') -cne ($expected -join '|') -or
               [bool]$answer -ne ($case -ceq 'Allowed') -or (ConvertTo-Json $trace -Compress).Contains('PRIVATE-SENTINEL')){throw ('Unsafe or incorrect bounded enrollment trace: '+$case)}
        }finally{if($answer -and $answer.ScopedToken){$answer.ScopedToken.Dispose()}}
    }
    foreach($case in @('OwnerDeclined','WrongProofIntent','WrongOrigin','PairChanged','LostRetirementReply','Allowed')){
        $c=@{Checks=0;Calls=0;Retires=0;Nonce=''}
        $fresh={$c.Checks++;return ($case -cne 'OwnerDeclined' -and -not ($case -ceq 'PairChanged' -and $c.Checks -gt 1))}.GetNewClosure()
        $send={
            param($e,$credential)
            $c.Calls++
            if(-not [object]::ReferenceEquals($credential,$token)){throw 'An unrelated credential was used.'}
            if($e.PSObject.Properties['EnrollmentDiagnosticPhase']){throw 'Retirement unexpectedly opted into enrollment diagnostics.'}
            $body=[Text.Encoding]::ASCII.GetString($e.Body)|ConvertFrom-Json
            if($e.Endpoint.AbsoluteUri -ceq ($origin+'/device/starter/serve-check')){
                if($body.intent -cne 'retire-unclaimed'){throw 'Missing exact retirement intent'}
                $c.Nonce=$body.nonce
                $response=@{nonce=$body.nonce;origin=$(if($case -ceq 'WrongOrigin'){'https://other.test.ts.net'}else{$origin});
                    private_serve=$true;intent=$(if($case -ceq 'WrongProofIntent'){'enroll'}else{'retire-unclaimed'})}
                return ,[Text.Encoding]::UTF8.GetBytes((ConvertTo-Json $response -Compress))
            }
            if($e.Endpoint.AbsoluteUri -cne ($origin+'/device/starter/retire-unclaimed') -or
               $body.confirm_retire_unclaimed -isnot [bool] -or -not $body.confirm_retire_unclaimed -or $body.private_nonce -cne $c.Nonce){throw 'Unsafe recovery transport'}
            $c.Retires++
            if($case -cne 'LostRetirementReply'){return ,[Text.Encoding]::ASCII.GetBytes('{"retired":true}')}
        }.GetNewClosure()
        $answer=& $setup $origin 'S-1-5-21-1-2-3-1001' $token $fresh $send -RetireUnclaimed
        if($case -ceq 'Allowed'){
            if(-not $answer -or $answer.Status -cne 'UnusedRegistrationRetired' -or $c.Retires -ne 1 -or $c.Calls -ne 2){throw 'Unused retirement was not verified exactly once'}
        }elseif($answer -or ($case -ceq 'OwnerDeclined' -and $c.Calls) -or
                ($case -cne 'LostRetirementReply' -and $c.Retires) -or $c.Retires -gt 1){
            throw "Unsafe retirement on $case"
        }
    }

    # Execute the exact production logger declarations with an inert sink,
    # never the real on-disk context. Only canonical fixed literals escape.
    $astTokens=$null;$astErrors=$null
    $ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot 'CafeManagedGitHubHomeSignIn.psm1'),[ref]$astTokens,[ref]$astErrors)
    if($astErrors.Count){throw 'Production trace source did not parse.'}
    $decl=@(foreach($name in @('Select-CafeStarterEnrollmentTraceCode','Write-CafeStarterEnrollmentTrace')){
        $defs=@($ast.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq $name})
        if($defs.Count -ne 1){throw 'Trace declaration not exact'}
        $defs[0].Extent.Text
    })
    $traceModule=New-Module -ArgumentList (,$decl) -ScriptBlock {
        param($defs)
        function Write-CafeHomeControllerMaintenanceDiagnostic($Context,$Operation,$Step,$Code){return ($Step+'|'+$Code)}
        foreach($def in $defs){. ([scriptblock]::Create($def))}
    }
    $good=@(& $traceModule {Write-CafeStarterEnrollmentTrace @{} 'StarterTrial' @{Phase='ChallengeTransport';Reason='TransportUnavailable';Transport='ResponseWait';HttpClass='Http403'}})
    if(($good -join ',') -cne 'EnrollmentChallengeTransport|TransportUnavailable,EnrollmentResponseWait|Http403'){throw 'Fixed trace was not emitted exactly.'}
    $hint=@(& $traceModule {Write-CafeStarterEnrollmentTrace @{} 'StarterTrial' @{Phase='CommitTransport';Reason='commit_approval';Transport='ResponseWait';HttpClass='Http409'}})
    if(($hint -join ',') -cne 'EnrollmentCommitTransport|commit_approval,EnrollmentResponseWait|Http409'){throw 'Closed backend hint not emitted exactly.'}
    $bad=@(& $traceModule {Write-CafeStarterEnrollmentTrace @{} 'StarterTrial' @{Phase='Challenge'+[char]0xAD+'Transport';Reason='private token SENTINEL';Transport=@('ResponseWait');HttpClass='Http403'+[char]0}})
    if(($bad -join ',') -cne 'EnrollmentUnclassified|Unclassified,EnrollmentUnclassified|Unclassified'){throw 'Nonliteral or hostile trace field escaped.'}
    $modern=& $m {Get-Command Invoke-CafeManagedStarterRetirementExchange}
    $scoped=[Security.SecureString]::new()
    foreach($ch in ('S'*43).ToCharArray()){$scoped.AppendChar($ch)}
    $scoped.MakeReadOnly()
    try{
        foreach($case in @('Declined','PairChanged','WrongProof','WrongOrigin','LostSuccess','Busy','Allowed','Recovered')){
            $c=@{Checks=0;Calls=0;Commit=0;Nonce=''}
            $digest='d'*64
            $fresh={
                $c.Checks++
                return ($case -cne 'Declined' -and -not ($case -ceq 'PairChanged' -and $c.Checks -gt 1))
            }.GetNewClosure()
            $send={
                param($exchange,$credential)
                $c.Calls++
                if(-not [object]::ReferenceEquals($credential,$token)){throw 'Wrong full bearer.'}
                $input=[Text.Encoding]::ASCII.GetString($exchange.Body)|ConvertFrom-Json
                if($input.starter_token -cne ('S'*43) -or $input.retirement_digest -cne $digest){throw 'Wrong scoped proof.'}
                if($exchange.Endpoint.AbsoluteUri -ceq ($origin+'/device/starter/serve-check')){
                    $c.Nonce=$input.nonce
                    if($input.intent -cne 'retire-active'){throw 'Wrong intent.'}
                    $out=@{nonce=$c.Nonce;origin=$(if($case -ceq 'WrongOrigin'){'https://other.test.ts.net'}else{$origin})
                        private_serve=$true;intent=$(if($case -ceq 'WrongProof'){'retire-unclaimed'}else{'retire-active'})}
                    return ,[Text.Encoding]::ASCII.GetBytes((ConvertTo-Json $out -Compress))
                }
                if($exchange.Endpoint.AbsoluteUri -cne ($origin+'/device/starter/retire-active') -or
                   $input.private_nonce -cne $c.Nonce -or $input.confirm_retire_active -isnot [bool] -or -not $input.confirm_retire_active){throw 'Unsafe active retirement request.'}
                $c.Commit++
                if($case -ceq 'LostSuccess'){return}
                if($case -ceq 'Busy'){throw 'Transport refused busy scope.'}
                return ,[Text.Encoding]::ASCII.GetBytes((ConvertTo-Json @{retired=$true;already_retired=($case -ceq 'Recovered')} -Compress))
            }.GetNewClosure()
            $answer=& $modern $origin $token $scoped $digest $fresh $send
            if($case -cin @('Allowed','Recovered')){
                if($answer -cne 'Acknowledged' -or $c.Calls -ne 2 -or $c.Commit -ne 1){throw 'Retirement did not acknowledge exactly once.'}
            }elseif($answer -or $c.Commit -gt 1 -or ($case -cnotin @('LostSuccess','Busy') -and $c.Commit) -or ($case -ceq 'Declined' -and $c.Calls)){
                throw ('Unsafe active retirement: '+$case)
            }
        }
    }finally{$scoped.Dispose()}
    'PASS first-use proof transport: consent, current pairing, exact origin, fresh one-shot nonce and no enrollment after rejection'
}finally{$token.Dispose()}
