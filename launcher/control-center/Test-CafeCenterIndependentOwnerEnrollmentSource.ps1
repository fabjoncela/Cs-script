#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$path=Join-Path $PSScriptRoot 'Invoke-CafeCenterIndependentOwnerEnrollmentReview.ps1'
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile($path,[ref]$tokens,[ref]$errors)
if($errors.Count){throw 'Owner review source parse failed.'}
$text=[IO.File]::ReadAllText($path)
foreach($required in @(
    '[string]$Mode=''VerifyOnly''',
    'MessageBoxDefaultButton]::Button2',
    'if($answer -ne [Windows.Forms.DialogResult]::Yes){return ''NotAuthorized''}',
    "'--home-status'",
    'ProductionActivation=$false',
    "'LocalOwnerReviewReceiptPreparedNotActivated'",
    'previous=$old;previousShortcut=$linkDigest',
    'Open-CafeCenterBindingCommitHandoff',
    '782ff8488096a288de4ccdaf4135ab2a235254200120ef72e842793e6e8cfd25',
    '22321657d01ba731c5543786e7ab84b884ac9c0e5021c3561bd302fa66df97fb',
    'ba2692c3a5adfa59a74988b7bc21dd4e8aca9850d09d09373288169223feb6dc',
    '0b29c300fcb7b0da41c27694c6a1e20f9ba98de26401a2cff22d040898fd7acf',
    '4dc1f9fdcd441fec67ab34a82ed2642954d73d3144f738605773bc93f7b6f466'
)){if(-not $text.Contains($required)){throw 'Exact owner review boundary missing.'}}
# Execute only the two private receipt helpers, not the real review script:
# no installed paths, controller process, actual consent or current binding.
foreach($name in @('DigestBytes','Read-ExactBoundCapabilities','New-ReviewReceipt','Open-ExactReviewSource')){
    $function=@($ast.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$false))
    if($function.Count -ne 1){throw 'Exact private review helper missing.'}
    . ([scriptblock]::Create($function[0].Extent.Text))
}
$actor=[Security.Principal.WindowsIdentity]::GetCurrent()
$utf=[Text.UTF8Encoding]::new($false,$true)
$center=Join-Path ([IO.Path]::GetTempPath()) ('CafeCenterReviewInert-'+[guid]::NewGuid().ToString('N'))
$new=[ordered]@{version='2026.12.24.20'}
$receipt=$null;$boundFixture=$null
try{
    # Exact module source is held through import and rejects changed bytes.
    $moduleFixture=Join-Path ([IO.Path]::GetTempPath()) ('CafeCenterSourceReview-'+[guid]::NewGuid().ToString('N')+'.psm1')
    try{
        [IO.File]::WriteAllText($moduleFixture,'# inert fixture',$utf)
        $pin=(Get-FileHash -LiteralPath $moduleFixture).Hash.ToLowerInvariant()
        $sourceLease=Open-ExactReviewSource $moduleFixture $pin
        try{
            $denied=$false;try{[IO.File]::WriteAllText($moduleFixture,'# changed',$utf)}catch{$denied=$true}
            if(-not $denied){throw 'Held exact review source permitted mutation.'}
        }finally{$sourceLease.Dispose()}
        [IO.File]::WriteAllText($moduleFixture,'# changed',$utf)
        $denied=$false;try{$wrong=Open-ExactReviewSource $moduleFixture $pin;$wrong.Dispose()}catch{$denied=$true}
        if(-not $denied){throw 'Changed review source accepted.'}
    }finally{if([IO.File]::Exists($moduleFixture)){[IO.File]::Delete($moduleFixture)}}
    # Native protected schema5 fixture preserves exact order and denies
    # changed owner/pair/controller or added capabilities.
    $boundFixture=Join-Path ([IO.Path]::GetTempPath()) ('CafeCenterBoundReview-'+[guid]::NewGuid().ToString('N')+'.bin')
    $cap='Open,Start,Quit,Pause,Resume,MaintenanceEnable,MaintenanceDisable,StartupEnable,StartupDisable,CheckUpdate'
    $ctr='a'*64;$pair='b'*64;$ent=$utf.GetBytes('Disposable exact binding fixture')
    Add-Type -AssemblyName System.Security
    $row=[ordered]@{schema=5;owner=$actor.User.Value;scope='verified-local-home-controls';controller=$ctr;pair=$pair;capabilities=$cap}
    $sealedBinding=[Security.Cryptography.ProtectedData]::Protect($utf.GetBytes((ConvertTo-Json $row -Compress)),$ent,[Security.Cryptography.DataProtectionScope]::CurrentUser)
    [IO.File]::WriteAllBytes($boundFixture,$sealedBinding)
    $f=[IO.FileStream]::new($boundFixture,'Open','Read','Read')
    try{
        if((Read-ExactBoundCapabilities $f $ent $actor.User.Value $ctr $pair) -cne $cap){throw 'Exact scope not preserved.'}
        $denied=$false;try{$null=Read-ExactBoundCapabilities $f $ent $actor.User.Value $ctr ('c'*64)}catch{$denied=$true}
        if(-not $denied){throw 'Changed pair authorized.'}
    }finally{$f.Dispose()}
    $row.capabilities+=',Remove'
    [IO.File]::WriteAllBytes($boundFixture,[Security.Cryptography.ProtectedData]::Protect($utf.GetBytes((ConvertTo-Json $row -Compress)),$ent,[Security.Cryptography.DataProtectionScope]::CurrentUser))
    $f=[IO.FileStream]::new($boundFixture,'Open','Read','Read')
    try{$denied=$false;try{$null=Read-ExactBoundCapabilities $f $ent $actor.User.Value $ctr $pair}catch{$denied=$true};if(-not $denied){throw 'Expanded scope accepted.'}}finally{$f.Dispose()}
    $model=[ordered]@{schema=1;scope='CafeControlCenterIndependentOwnerEnrollmentReview';owner=$actor.User.Value;consent='DisposableSyntheticOnly';selectionPreview=[ordered]@{previous=[ordered]@{family='Home';proof=('1'*64)};active=[ordered]@{family='ControlCenter';proof=('2'*64)};shortcut=('3'*64);previousShortcut=('3'*64)}}
    $receipt=New-ReviewReceipt $model
    if($receipt.Status -cne 'LocalOwnerReviewReceiptPreparedNotActivated' -or $receipt.ProductionActivation -or $receipt.ReceiptSha256 -cne (Get-FileHash -LiteralPath $receipt.ReceiptPath).Hash.ToLowerInvariant()){throw 'Protected review-only fixture result mismatch.'}
    $sealed=[IO.File]::ReadAllBytes($receipt.ReceiptPath)
    $entropy=$utf.GetBytes('CafeControlCenterIndependentOwnerEnrollmentReview-v1|'+$center.ToUpperInvariant()+'|'+$actor.User.Value)
    $clear=[Security.Cryptography.ProtectedData]::Unprotect($sealed,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
    try{if($utf.GetString($clear) -cne (ConvertTo-Json $model -Compress -Depth 8)){throw 'Protected local review receipt not exact.'}}finally{[Array]::Clear($clear,0,$clear.Length)}
    $bad=$false
    try{$null=[Security.Cryptography.ProtectedData]::Unprotect($sealed,$utf.GetBytes('foreign-domain'),[Security.Cryptography.DataProtectionScope]::CurrentUser)}catch{$bad=$true}
    if(-not $bad -or [IO.Directory]::Exists($center)){throw 'Review receipt used unrelated production domain or path.'}
    'PASS: exact read-only owner review source and disposable protected receipt/previous proof preview; no real owner consent or activation.'
}finally{
    if($receipt){
        $dir=[IO.Path]::GetDirectoryName($receipt.ReceiptPath)
        if([IO.Path]::GetDirectoryName($dir) -ine [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\') -or [IO.Path]::GetFileName($dir) -cnotmatch '\ACafeCenterOwnerReview-[a-f0-9]{32}\z'){throw 'Refusing unrelated receipt cleanup.'}
        Remove-Item -LiteralPath $dir -Recurse -Force
    }
    if($boundFixture -and [IO.File]::Exists($boundFixture)){[IO.File]::Delete($boundFixture)}
    $actor.Dispose()
}
