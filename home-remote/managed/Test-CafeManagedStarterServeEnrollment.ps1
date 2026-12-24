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
    foreach($case in @('OwnerDeclined','WrongProofIntent','WrongOrigin','PairChanged','LostRetirementReply','Allowed')){
        $c=@{Checks=0;Calls=0;Retires=0;Nonce=''}
        $fresh={$c.Checks++;return ($case -cne 'OwnerDeclined' -and -not ($case -ceq 'PairChanged' -and $c.Checks -gt 1))}.GetNewClosure()
        $send={
            param($e,$credential)
            $c.Calls++
            if(-not [object]::ReferenceEquals($credential,$token)){throw 'An unrelated credential was used.'}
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
