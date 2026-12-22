#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$m=Import-Module (Join-Path $PSScriptRoot 'CafeManagedGitHubHomeControllerInstall.psm1') -PassThru -DisableNameChecking
$dir=Join-Path ([IO.Path]::GetTempPath()) ('CafeHomeControllerInstall-'+[guid]::NewGuid().ToString('N'))
$entry=Join-Path $dir 'entry'
$file=Join-Path $entry 'CafeManagedUpdateHost.exe'
try{
    & $m {
        param($folder,$target)
        $source='1'*40
        $policy=Get-CafeHomeControllerProofPolicy '2026.12.22.2' $source
        if($policy.sourceRef -cne 'refs/tags/cafe-github-home-v2026.12.22.2' -or
           $policy.workflow -cne '.github/workflows/cafe-managed-github-release.yml' -or
           $policy.repository -cne 'fabjoncela/Cs-script' -or $policy.sourceSha -cne $source -or
           $policy.signerSha -cne $source){throw 'Unpinned Home proof policy.'}
        $image=[byte[]]::new(64);$image[0]=77;$image[1]=90
        if((Install-CafeVerifiedHomeControllerBytes $folder $image).Status -cne 'ControllerStagedNotActivated'){
            throw 'Could not stage a verified fixture without activation.'
        }
        if((Install-CafeVerifiedHomeControllerBytes $folder $image).Status -cne 'ControllerAlreadyStaged'){
            throw 'Exact staged controller was not treated idempotently.'
        }
        $image[2]=1
        $rejected=$false
        try{$null=Install-CafeVerifiedHomeControllerBytes $folder $image}catch{$rejected=$true}
        if(-not $rejected -or [IO.File]::ReadAllBytes($target)[2] -ne 0 -or
           @(Get-ChildItem -LiteralPath $folder -Force).Count -ne 1){throw 'Conflicting controller replaced existing bytes or left a temp file.'}
    } $entry $file
    'PASS: Home controller proof identity and create-only staging; no startup or agent changed.'
}finally{
    if([IO.File]::Exists($file)){[IO.File]::Delete($file)}
    if([IO.Directory]::Exists($entry)){[IO.Directory]::Delete($entry,$false)}
    if([IO.Directory]::Exists($dir)){[IO.Directory]::Delete($dir,$false)}
}
