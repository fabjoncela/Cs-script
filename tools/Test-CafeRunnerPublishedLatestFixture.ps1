#Requires -Version 5.1
# Exact version-aware test selection only; no network, Runner or registry.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$source=Join-Path $PSScriptRoot 'Test-WebRunnerPublishedUpdate.ps1'
$tokens=$null;$errors=$null;$ast=[System.Management.Automation.Language.Parser]::ParseFile($source,[ref]$tokens,[ref]$errors)
if(@($errors).Count){throw 'Published update native parse refused.'}
$assignment=@($ast.FindAll({param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -ceq '$releasePins'},$true))
if($assignment.Count -ne 1){throw 'Exact release pins missing.'}
. ([scriptblock]::Create($assignment[0].Extent.Text))
foreach($name in @('Get-CafeRunnerPublishedFixtureAsset','Get-CafeRunnerPublishedFixtureLatest')){
    $f=@($ast.FindAll({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true))
    if($f.Count -ne 1){throw 'Exact selector function missing.'}
    . ([scriptblock]::Create($f[0].Extent.Text))
}
function Fixture($v){
    $p=$releasePins[$v]
    $r=[pscustomobject]@{id=$p.Id;tag_name="cafelauncher-web-runner-v$v";immutable=$true;draft=$false;prerelease=$false
        assets=@([pscustomobject]@{id=$p.ExeId;name='CafeLauncherWebRunner.exe';state='uploaded';size=$p.Size;digest=('sha256:'+$p.Hash);browser_download_url="https://github.com/fabjoncela/Cs-script/releases/download/cafelauncher-web-runner-v$v/CafeLauncherWebRunner.exe"})}
    $m=[pscustomobject]@{version=$v;size=$p.Size;sha256=$p.Hash}
    return @($r,$m)
}
foreach($v in @('0.7.17','0.7.18')){
    $r,$m=Fixture $v
    if((Get-CafeRunnerPublishedFixtureLatest $r $m $releasePins) -cne $v){throw 'Exact approved Latest not chosen.'}
    foreach($e in @('id','tag','immutable','draft','assetId','digest','size','version','manifestHash','url','duplicate')){
        $r,$m=Fixture $v
        switch($e){
            'id' {$r.id=1L}
            'tag' {$r.tag_name='unrelated'}
            'immutable' {$r.immutable=$false}
            'draft' {$r.draft=$true}
            'assetId' {$r.assets[0].id=7L}
            'digest' {$r.assets[0].digest='sha256:'+'a'*64}
            'size' {$m.size=0L}
            'version' {$m.version='0.7.19'}
            'manifestHash' {$m.sha256='b'*64}
            'url' {$r.assets[0].browser_download_url='https://example.invalid/'}
            'duplicate' {$r.assets+=@($r.assets[0])}
        }
        $refused=$false
        try{$null=Get-CafeRunnerPublishedFixtureLatest $r $m $releasePins}catch{$refused=$true}
        if(-not $refused){throw "Unexpected Latest $e admitted."}
    }
}
'PASS: native exact .17/.18 immutable Latest selection and eleven wrong/unknown variants refused.'
