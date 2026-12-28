#Requires -Version 7.4
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'CafeCenterHostedArchiveJoin.psm1') -Force
$expected=@('home17','home19','independent20')
# The same bounded parallel-job join is exercised, with synthetic source-only
# results. No archive, network, credential, cryptographic assertion or owner
# information is consumed by this fixture.
foreach($case in 'complete','throw','nonterminating','missing','duplicate','wrong','extra','missing-child'){
    $inputs=if($case -ceq 'missing-child'){@('home17','home19')}else{$expected}
    $workers=$inputs|ForEach-Object -Parallel {
        $kind=$using:case
        if($_ -ceq 'independent20'){
            switch($kind){
                'throw' { throw 'fixture rejected' }
                'nonterminating' { Write-Error 'fixture error' -ErrorAction Continue }
                'missing' { return }
                'duplicate' { 'home19'; return }
                'wrong' { 'Independent20'; return }
                'extra' { 'unknown' }
            }
        }
        $_
    } -ThrottleLimit 3 -AsJob
    try {
        $accepted=$false
        try { Wait-CafeCenterHostedArchiveJoin -Job $workers; $accepted=$true } catch {}
        if($accepted -ne ($case -ceq 'complete')){throw ('Unexpected archive join result: '+$case)}
    } finally {
        Remove-Job -Job $workers -Force
    }
}
# The actual hosted entry guard must still refuse this local process, before
# scratch or workers can be created. No imitation of hosted environment.
$refused=$false
try{& (Join-Path $PSScriptRoot 'Prepare-CafeCenterHostedSameBytesFixture.ps1')}catch{
    $refused=$_.Exception.Message -ceq 'Hosted exact disposable acceptance preparation only.'
}
if(-not $refused){throw 'Local entry must fail closed.'}
'PASS: exact three-worker join, missing/extra/duplicate/error refusal, local hosted-entry refusal.'
