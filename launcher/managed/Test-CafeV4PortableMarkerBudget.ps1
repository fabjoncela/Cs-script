#Requires -Version 5.1
# Disposable, no real installed path, no launch or registry access.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$src=[IO.File]::ReadAllText((Join-Path $repo 'cafe.bat'))
$prefix=[regex]::Match($src,'(?ms)^# BEGIN CAFE PORTABLE MANAGED REDIRECT\r?\n(.*?)^# END CAFE PORTABLE MANAGED REDIRECT')
if(!$prefix.Success){throw 'Missing redirect block'}
. ([scriptblock]::Create($prefix.Groups[1].Value))
# Extract exact lifecycle function without parsing the BAT prefix. The production function checks the real user root; only its actual foreach/try body is extracted.
$match=[regex]::Match($src,'(?ms)^function Test-CafeManagedHomeLifecycleGuard \{.*?(?=^function Open-CafeHomeRemoteSettings)')
if(!$match.Success){throw 'Missing lifecycle guard'}
$err=$null;$life=[Management.Automation.Language.Parser]::ParseInput($match.Value,[ref]$null,[ref]$err)
if($err){throw 'Lifecycle guard parse failure'}
$loop=$life.Find({param($n) $n -is [Management.Automation.Language.ForEachStatementAst]},$true)
if(!$loop){throw 'Missing actual loop'}
$lifeLoop=[scriptblock]::Create($loop.Extent.Text+';return $false')
$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeV4GuardFixture-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($root)
$owner=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
try{
    $r=$root
    if((Get-CafeInstalledRedirect $root $owner) -or (& $lifeLoop)){throw 'Empty root incorrectly blocked'}
    foreach($n in @('github-home-controller-rebind.v2','github-home-controller-rebind.v3','github-home-controller-rebind.v4')){
        $p=Join-Path $root $n
        [IO.File]::WriteAllText($p,'inert')
        try{
            $blocked=$false;try{$null=Get-CafeInstalledRedirect $root $owner}catch{$blocked=$_.Exception.Message -eq 'Cafe managed maintenance or recovery is pending.'}
            if(!$blocked -or !(& $lifeLoop)){throw 'Exact recovery marker ignored'}
        }finally{[IO.File]::Delete($p)}
        $null=[IO.Directory]::CreateDirectory($p)
        try{
            $blocked=$false;try{$null=Get-CafeInstalledRedirect $root $owner}catch{$blocked=$true}
            if(!$blocked -or !(& $lifeLoop)){throw 'Directory recovery marker ignored'}
        }finally{[IO.Directory]::Delete($p)}
    }
    if((Get-CafeInstalledRedirect $root $owner) -or (& $lifeLoop)){throw 'Empty root incorrectly blocked after fixture'}
    'PASS fixed v2/v3/v4 native portable redirect and lifecycle file/directory fences, no real task or launch'
}finally{[IO.Directory]::Delete($root)}
