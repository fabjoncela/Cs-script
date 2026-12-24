#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$m=Import-Module (Join-Path $PSScriptRoot 'CafeControlCenterEnrollmentReview.psm1') -PassThru -DisableNameChecking
$selection=& $m {$script:Selection}
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeCenterUpdateReview-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($root)
$c=& $m {param($r) Get-EnrollmentReviewContext $r} $root
$j=& $selection {param($r) Get-CenterReviewContext $r} $root
$lock=[IO.FileStream]::new($c.Lock,'CreateNew','ReadWrite','None')
function Check($condition,[string]$message){if(-not $condition){throw $message}}
function Adopt($candidate,$yes,$shortcut,$evidence){
    & $m {param($c,$l,$a,$i,$s,$y) Adopt-EnrollmentReviewSameBytes $c $l $a $i $s $y} $c $lock $evidence $candidate $shortcut $yes
}
try{
    $original=[ordered]@{family='Home';version='2026.12.24.19';source=('a'*40);companion=('b'*64);proof=('c'*64)}
    $candidate=[ordered]@{family='ControlCenter';version='2026.12.24.20';source=('d'*40);companion=('b'*64);proof=('e'*64)}
    # Model the already-selected same exact script and link, with genuine
    # DPAPI receipts but synthetic proof/authority. No actual slot is touched.
    $path=Join-Path $root 'selected-link.fixture'
    [IO.File]::WriteAllText($path,'Existing selected standalone shortcut')
    $shortcut=(Get-FileHash -LiteralPath $path).Hash.ToLowerInvariant()
    $anchor=[ordered]@{mode='Home';baseline=$original;shortcut=$shortcut;verifier=('1'*64);root=('2'*64);binding=('3'*64);pair=('4'*64);controller=('5'*64);capabilities=('6'*64);host=('7'*64)}
    $null=& $selection {param($j,$l,$a) New-CenterReviewSelection $j $l $a.baseline $a.mode $a.verifier $a.root $a.binding $a.shortcut} $j $lock $anchor
    $initial=& $m {param($c,$l,$a) New-EnrollmentReview $c $l $a $true} $c $lock $anchor
    Check ((Adopt $candidate $false $shortcut $anchor) -ceq 'EnrollmentNotCurrent') 'Default-No allowed same bytes adoption.'
    $bad=ConvertFrom-Json (ConvertTo-Json $candidate);$bad.companion='0'*64
    Check ((Adopt $bad $true $shortcut $anchor) -ceq 'ExactSameBytesProofRequired') 'Different companion treated as same bytes.'
    $bad=ConvertFrom-Json (ConvertTo-Json $candidate);$bad.proof=$original.proof
    Check ((Adopt $bad $true $shortcut $anchor) -ceq 'ExactSameBytesProofRequired') 'Old family proof relabeled independent.'
    $drift=ConvertFrom-Json (ConvertTo-Json $anchor -Depth 8);$drift.binding='0'*64
    Check ((Adopt $candidate $true $shortcut $drift) -ceq 'EnrollmentNotCurrent') 'Changed authority accepted.'
    Check ((Adopt $candidate $true ('0'*64) $anchor) -ceq 'EnrollmentNotCurrent') 'Changed shortcut accepted.'
    $adopted=Adopt $candidate $true $shortcut $anchor
    Check ($adopted.State.active.family -ceq 'ControlCenter' -and $adopted.State.active.version -ceq $candidate.version -and
        $adopted.State.active.companion -ceq $original.companion -and $adopted.State.shortcut -ceq $shortcut -and
        $adopted.State.binding -ceq $anchor.binding -and -not $adopted.State.previous -and -not $adopted.State.pending) 'Independent proof adoption changed selected payload or authority.'
    $lock.Dispose();$lock=[IO.FileStream]::new($c.Lock,'Open','ReadWrite','None')
    Check ((Adopt $candidate $true $shortcut $anchor) -ceq 'AlreadyAdopted') 'Same bytes adoption not idempotent after reopen.'
    $prior=& $m {param($c,$l) Read-EnrollmentReview $c $l} $c $lock
    Check ($prior.Digest -ceq $initial.Digest -and $prior.State.anchor.baseline.proof -ceq $original.proof -and $prior.State.anchor.pair -ceq $anchor.pair -and
        (Get-FileHash -LiteralPath $path).Hash.ToLowerInvariant() -ceq $shortcut) 'Original proof/consent or selected link changed.'
    'PASS: synthetic original-family and independent same-bytes enrollment adoption, unchanged shortcut/authority, original proof retained, incorrect proof rejected and idempotent recovery.'
}finally{
    $lock.Dispose()
    $actual=(Resolve-Path -LiteralPath $root).ProviderPath
    if([IO.Path]::GetDirectoryName($actual) -ine [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\') -or [IO.Path]::GetFileName($actual) -cnotmatch '\ACafeCenterUpdateReview-[a-f0-9]{32}\z'){throw 'Refusing unrelated cleanup.'}
    Remove-Item -LiteralPath $actual -Recurse -Force
}
