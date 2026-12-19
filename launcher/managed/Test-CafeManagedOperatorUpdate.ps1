#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$src=Join-Path $PSScriptRoot 'Invoke-CafeManagedCoreUpdate.ps1'
$t=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile($src,[ref]$t,[ref]$errors)
if($errors){throw 'Operator command does not parse.'}
foreach($n in $ast.EndBlock.Statements){
    if($n -is [Management.Automation.Language.FunctionDefinitionAst] -or
       ($n -is [Management.Automation.Language.AssignmentStatementAst] -and
        $n.Left.Extent.Text -cin @('$dependencies','$router'))){
        . ([scriptblock]::Create($n.Extent.Text))
    }
}
function Expect-Rejected([scriptblock]$Step,[string]$Pattern){
    try{& $Step}catch{if($_.Exception.Message -match $Pattern){return};throw}
    throw "Observer accepted a rejected fixture: $Pattern."
}
$version='2026.12.19.10'
$already={ [pscustomobject]@{Status='Active';Confirmed=$true;Version='2026.12.19.10'} }
$pending={ [pscustomobject]@{Status='Active';Confirmed=$false;Version='2026.12.19.10'} }
$never={ throw 'No update should run.' }
$r=Invoke-OperatorIntent $false $false $already $never
if($r.Status -cne 'Ready' -or $r.Version -cne $version -or $r.Changed){throw 'Readiness must be read-only.'}
$r=Invoke-OperatorIntent $true $false $already $never
if($r.Status -cne 'UpdateNotApproved' -or $r.Changed){throw 'Update must require approval.'}
$r=Invoke-OperatorIntent $true $true $pending $never
if($r.Status -cne 'RepairRequired' -or $r.Changed){throw 'Unconfirmed state must not update.'}
$r=Invoke-OperatorIntent $true $true $already { [pscustomobject]@{Status='DeferredBusy';Version='2026.12.19.10'} }
if($r.Status -cne 'DeferredBusy' -or $r.Changed){throw 'A busy update must remain unchanged.'}
$r=Invoke-OperatorIntent $true $true $already { [pscustomobject]@{Status='Updated';Version='2026.12.19.11'} }
if($r.Status -cne 'Updated' -or $r.Version -cne '2026.12.19.11' -or -not $r.Changed){throw 'Update result mismatch.'}
$r=New-OperatorResult 'unexpected-value' 'C:\Private\Folder'
if($r.Status -cne 'InvalidUpdateResult' -or $r.Version){throw 'Do not expose arbitrary values.'}

$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$data=Read-OperatorDependencies $repo $dependencies
if($data.Count -ne 3){throw 'Unexpected dependency inventory.'}
$bad=[ordered]@{}
foreach($name in $dependencies.Keys){$bad[$name]=$dependencies[$name]}
$bad['launcher\managed\CafeManagedCoreUpdate.psm1']='0'*64
Expect-Rejected {Read-OperatorDependencies $repo $bad} 'did not match'

$base=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$fixture=Join-Path $base ('CafeOperatorFixture-'+[guid]::NewGuid().ToString('N'))
$profile=Join-Path $fixture 'CafeLauncher'
$root=Join-Path $profile 'Managed'
$entry=Join-Path $root 'entry'
$boot=Join-Path $root 'shared-bootstrap'
$utf8=[Text.UTF8Encoding]::new($false,$true)
try{
    [void][IO.Directory]::CreateDirectory($entry)
    [void][IO.Directory]::CreateDirectory($boot)
    $p=[Text.Encoding]::UTF8.GetBytes('Inert public key fixture.')
    $b=[Text.Encoding]::UTF8.GetBytes('Inert launcher fixture.')
    $v=[Text.Encoding]::UTF8.GetBytes('Inert resolver fixture.')
    $publisher=Get-OperatorDigest $p
    $resolver=Get-OperatorDigest $v
    $entrySha=Get-OperatorDigest $b
    [IO.File]::WriteAllBytes((Join-Path $root 'publisher-key.xml'),$p)
    [IO.File]::WriteAllBytes((Join-Path $entry 'verified-cafe.bat'),$b)
    [IO.File]::WriteAllText((Join-Path $entry 'cafe.bat'),$router,$utf8)
    [IO.File]::WriteAllBytes((Join-Path $boot ($resolver+'.ps1')),$v)
    $core='home-remote\managed\CafeManagedCore.psm1'
    [IO.File]::WriteAllBytes((Join-Path $boot ($dependencies[$core]+'.psm1')),$data[$core])
    [IO.File]::WriteAllText((Join-Path $root 'shared-launch.json'),
        ('{"schema":1,"distribution":"InternetCafe","publisherKeySha256":"'+$publisher+'"}'),$utf8)
    Assert-OperatorStore $root $publisher $resolver $entrySha
    Expect-Rejected {Assert-OperatorStore $root ('0'*64) $resolver $entrySha} 'publisher'
    Expect-Rejected {Assert-OperatorStore $root $publisher $resolver ('0'*64)} 'entry'
    $remote=Join-Path $profile 'HomeRemote'
    [void][IO.Directory]::CreateDirectory($remote)
    Expect-Rejected {Assert-OperatorStore $root $publisher $resolver $entrySha} 'Home Mode'
    [IO.Directory]::Delete($remote)
    [IO.File]::WriteAllText((Join-Path $profile 'DeviceSettings.json'),'{"Environment":"HomePC"}',$utf8)
    Expect-Rejected {Assert-OperatorStore $root $publisher $resolver $entrySha} 'not in Internet Cafe'
    [IO.File]::WriteAllText((Join-Path $profile 'DeviceSettings.json'),'{"Environment":"InternetCafe"}',$utf8)
    Assert-OperatorStore $root $publisher $resolver $entrySha
    [IO.File]::WriteAllText((Join-Path $boot ($resolver+'.ps1')),'Tampered',$utf8)
    Expect-Rejected {Assert-OperatorStore $root $publisher $resolver $entrySha} 'stable verified'
    # The real wrapper admission check exits before profile I/O in launcher test mode.
    $saved=$env:CAFE_LAUNCHER_TEST_MODE
    try{
        $env:CAFE_LAUNCHER_TEST_MODE='1'
        $denied=& $src -Update -Confirm:$false
        if($denied.Status -cne 'WrongUserContext' -or $denied.Changed){throw 'Test mode must not update.'}
    }finally{$env:CAFE_LAUNCHER_TEST_MODE=$saved}
    'PASS: exact dependency pins, wrong mode/publisher/entry/resolver and test mode rejection, confirmation gating, read-only readiness and update result.'
}finally{
    if([IO.Directory]::Exists($fixture)){
        $item=Get-Item -LiteralPath $fixture -Force
        if($item.Parent.FullName -ine $base -or $item.Name -cnotmatch '^CafeOperatorFixture-[a-f0-9]{32}$' -or
            ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Refusing cleanup outside fixture.'}
        Remove-Item -LiteralPath $item.FullName -Recurse -Force
    }
}
