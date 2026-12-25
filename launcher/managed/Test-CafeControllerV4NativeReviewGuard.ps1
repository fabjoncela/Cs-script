#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$module=Import-Module (Join-Path $PSScriptRoot '../../home-remote/managed/CafeManagedGitHubHomeSignIn.psm1') -DisableNameChecking -PassThru
$result=& $module {
    $fake=@{Root=(Join-Path ([IO.Path]::GetTempPath()) 'CafeV4NativeNonCanonicalFixture')}
    Invoke-CafeControllerV4NativeOneUseStage $fake $null $null @{} @{} @{} @{} @{} @{} 'fixture route' {$true}
}
if($result -cne 'V4NativeNotAuthorized'){throw 'Noncanonical review invocation did not fail before task or proof access.'}
'PASS: V4 private native adapter refuses foreign root before installed-state/proof/claim/task access.'

$root=Join-Path ([IO.Path]::GetTempPath()) ('CafeV4PendingFixture-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($root)
$file=Join-Path $root 'github-home-controller-rebind.v4'
try{
    if((& $module {param($r) Test-CafeControllerV4Pending $r} $root) -ne $false){throw 'Empty exact fixture root incorrectly blocked.'}
    [IO.File]::WriteAllText($file,'inert unknown review')
    if((& $module {param($r) Test-CafeControllerV4Pending $r} $root) -ne $true){throw 'Unknown pending V4 was ignored.'}
    [IO.File]::Delete($file);$null=[IO.Directory]::CreateDirectory($file)
    if((& $module {param($r) Test-CafeControllerV4Pending $r} $root) -ne $true){throw 'Unsafe pending V4 directory ignored.'}
    'PASS: pending/unknown V4 file or directory blocks future Starter/local routes.'
}finally{
    if([IO.File]::Exists($file)){[IO.File]::Delete($file)}
    if([IO.Directory]::Exists($file)){[IO.Directory]::Delete($file,$false)}
    [IO.Directory]::Delete($root,$false)
}