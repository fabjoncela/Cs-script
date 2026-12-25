#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$csc=Join-Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::Windows)) 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$output=Join-Path ([IO.Path]::GetFullPath([IO.Path]::GetTempPath())) ('CafeCenterDisarmedSourceFixture-'+[guid]::NewGuid().ToString('N')+'.exe')
$sources=@('FirstAdoptionPlan.cs','ReviewResourceClosure.cs','FirstAdoptionJournalPlan.cs','DisposableProofJournal.cs','FixedOwnerReviewHost.cs')|ForEach-Object {Join-Path $PSScriptRoot $_}
try{
    # No proof resources and no disposable fixture macro: this compile
    # cannot claim an authorized native bundle or run the fixture route.
    & $csc /nologo /target:exe "/out:$output" @sources
    if($LASTEXITCODE){throw 'Disarmed source fixture compilation failed.'}
    if((& $output '--review') -cne 'OwnerReviewDeferredDisarmed' -or $LASTEXITCODE -ne 67){throw 'Disarmed native review activated unexpectedly.'}
    $null=& $output '--verify-fixed-bundle'
    if($LASTEXITCODE -ne 66){throw 'Missing exact proof closure accepted.'}
    foreach($operation in @('--fixture-journal-only','--activate','--home-sign-in','--scheduled')){
        $null=& $output $operation
        if($LASTEXITCODE -ne 64){throw 'Unexpected disarmed operation accepted.'}
    }
    $null=& $output '--review' '--activate'
    if($LASTEXITCODE -ne 64){throw 'Extra native arguments accepted.'}
    'PASS: disarmed native source fixture rejects missing proof, unexpected operations and disposable journal route.'
}finally{
    if([IO.File]::Exists($output)){[IO.File]::Delete($output)}
}
# Expected negative native exits have all been asserted; signal fixture success to CI.
exit 0
