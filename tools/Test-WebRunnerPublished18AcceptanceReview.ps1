#Requires -Version 5.1
# Exact owner-approved hosted disposable post-publication acceptance. Never run on a user PC.
# The exact approved receipt must come from independently verified retained
# candidate and protected immutable publication, not from a live API alone.
param(
    [Parameter(Mandatory=$true)][string]$RetainedCandidateDirectory,
    [Parameter(Mandatory=$true)][string]$ApprovedReceiptPath,
    [Parameter(Mandatory=$true)][string]$ExpectedReceiptSha256,
    [Parameter(Mandatory=$true)][string]$TrustedGhPath,
    [Parameter(Mandatory=$true)][string]$TrustedRootPath
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or
   $env:GITHUB_REPOSITORY -cne 'fabjoncela/Cs-script' -or $env:GITHUB_REF -cne 'refs/heads/main' -or $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or
   $env:GITHUB_ACTOR -cne 'fabjoncela' -or $env:GITHUB_ACTOR_ID -cne '99296979' -or $env:GITHUB_TRIGGERING_ACTOR -cne 'fabjoncela' -or
   $env:GITHUB_WORKFLOW_REF -cne 'fabjoncela/Cs-script/.github/workflows/web-runner-published-018-acceptance.yml@refs/heads/main' -or
   $env:GITHUB_SHA -cne $env:CAFE_RUNNER_ACCEPTANCE_SOURCE -or $env:CAFE_RUNNER_ACCEPTANCE_RECEIPT_SHA -cne $ExpectedReceiptSha256 -or
   $env:GITHUB_RUN_ATTEMPT -cne '1' -or $env:CAFE_RUNNER18_DISPOSABLE_ACCEPTANCE_APPROVED -cne 'true'){
    throw 'Not the explicitly approved disposable hosted post-publication review.'
}
$root=Join-Path $env:LOCALAPPDATA 'CafeLauncher\Runner'
$actionKey='HKCU:\Software\Classes\cafelauncher'
$checkKey='HKCU:\Software\Classes\cafelauncher-check'
$names=@('CafeLauncherWebRunner.exe','CafeLauncherWebRunner.exe.sha256','CafeLauncherWebRunner.release.json')
$oldPins=[ordered]@{
    'CafeLauncherWebRunner.exe'=@{id=948624211L;size=73216L;sha256='ff826c1f3b2fe65e3f4e62078d46e2226115a787f5155c585c745e15ec06bc6c'}
    'CafeLauncherWebRunner.exe.sha256'=@{id=948624204L;size=91L;sha256='45ba4c45c0121d4e7c93d964a701cf69b32c2c304f7f5357c5b463a35d93031d'}
    'CafeLauncherWebRunner.release.json'=@{id=948624203L;size=109L;sha256='8eb87922306a64f4fda03514142a5376e2a3687734a687f11d4578f87111730b'}
}
function Assert-Shape($Object,[string[]]$Expected){
    $actual=@($Object.PSObject.Properties.Name)
    if($actual.Count -ne $Expected.Count -or @($actual|Where-Object {$_ -cnotin $Expected}).Count){throw 'Approved receipt/manifest has unexpected fields.'}
}
function Assert-TempInput([string]$Path,[bool]$Directory){
    $resolved=[IO.Path]::GetFullPath($Path)
    $temp=[IO.Path]::GetFullPath($env:RUNNER_TEMP).TrimEnd('\')+'\'
    if(-not $resolved.StartsWith($temp,[StringComparison]::OrdinalIgnoreCase)){throw 'Review input outside hosted temporary root.'}
    $p=$resolved
    while($p.StartsWith($temp,[StringComparison]::OrdinalIgnoreCase)){
        $item=Get-Item -LiteralPath $p -Force
        if($item.Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'Review input redirected.'}
        $p=Split-Path -Parent $p
    }
    $actual=Get-Item -LiteralPath $resolved -Force
    if($actual.PSIsContainer -ne $Directory){throw 'Review input type differs.'}
    return $resolved
}
function Hash([string]$Path){return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()}
$trustedGh=Assert-TempInput $TrustedGhPath $false
$trustedRoot=Assert-TempInput $TrustedRootPath $false
if((Get-Item -LiteralPath $trustedGh).Length -ne 42445624 -or (Hash $trustedGh) -cne '0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab' -or
   (Get-Item -LiteralPath $trustedRoot).Length -ne 39441 -or (Hash $trustedRoot) -cne '5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940' -or -not $env:GH_TOKEN){throw 'Independent acceptance trust or read credential differs.'}
if((Get-AuthenticodeSignature -LiteralPath $trustedGh).Status -ne 'Valid'){throw 'Independent CLI signature differs.'}
$receiptPath=Assert-TempInput $ApprovedReceiptPath $false
$candidate=Assert-TempInput $RetainedCandidateDirectory $true
if($ExpectedReceiptSha256 -cnotmatch '\A[a-f0-9]{64}\z' -or (Hash $receiptPath) -cne $ExpectedReceiptSha256){throw 'Exact independently approved receipt differs.'}
$receipt=Get-Content -Raw -LiteralPath $receiptPath|ConvertFrom-Json
Assert-Shape $receipt @('schema','version','source','releaseId','assets','proofSha256')
if(($receipt.schema -isnot [int] -and $receipt.schema -isnot [long]) -or $receipt.schema -ne 1 -or $receipt.version -cne '0.7.18' -or
   $receipt.source -cnotmatch '\A[a-f0-9]{40}\z' -or ($receipt.releaseId -isnot [long] -and $receipt.releaseId -isnot [int]) -or
   $receipt.releaseId -le 0 -or [string]$receipt.releaseId -cne $env:CAFE_RUNNER_ACCEPTANCE_RELEASE_ID -or $receipt.proofSha256 -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Unexpected approved receipt coordinates.'}
Assert-Shape $receipt.assets $names
$pins=[ordered]@{}
foreach($name in $names){
    $row=$receipt.assets.PSObject.Properties[$name].Value
    Assert-Shape $row @('id','size','sha256')
    if(($row.id -isnot [long] -and $row.id -isnot [int]) -or $row.id -le 0 -or
       ($row.size -isnot [long] -and $row.size -isnot [int]) -or $row.size -lt 1 -or $row.size -gt 8MB -or
       $row.sha256 -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Unexpected exact approved asset coordinates.'}
    if($name -ceq 'CafeLauncherWebRunner.exe' -and ($row.size -lt 10000 -or $row.size -gt 4MB)){throw 'Exact candidate executable size differs.'}
    $pins[$name]=$row
}
$inventory=@(Get-ChildItem -LiteralPath $candidate -Force)
if($inventory.Count -ne 4 -or @($inventory|Where-Object {$_.PSIsContainer -or $_.Name -cnotin ($names+@('runner-proof.jsonl'))}).Count){throw 'Retained candidate inventory differs.'}
$proof=Assert-TempInput (Join-Path $candidate 'runner-proof.jsonl') $false
if((Hash $proof) -cne $receipt.proofSha256){throw 'Retained proof hash differs.'}
foreach($name in $names){
    $asset=Assert-TempInput (Join-Path $candidate $name) $false
    if((Get-Item -LiteralPath $asset).Length -ne $pins[$name].size -or (Hash $asset) -cne $pins[$name].sha256){throw 'Retained candidate asset differs from approved release receipt.'}
    & $trustedGh attestation verify $asset --bundle $proof --repo fabjoncela/Cs-script --signer-workflow 'fabjoncela/Cs-script/.github/workflows/web-runner-build-only-review.yml' --signer-digest $receipt.source --source-ref 'refs/heads/main' --source-digest $receipt.source --cert-oidc-issuer 'https://token.actions.githubusercontent.com' --predicate-type 'https://slsa.dev/provenance/v1' --deny-self-hosted-runners --hostname github.com --custom-trusted-root $trustedRoot
    if($LASTEXITCODE){throw 'Retained independent proof verification failed.'}
}
$headers=@{'User-Agent'='CafeLauncher-WebRunner-Hosted-Review';'Accept'='application/vnd.github+json'}
$apiHeaders=@{'User-Agent'='CafeLauncher-WebRunner-Hosted-Review';'Accept'='application/vnd.github+json';'Authorization'=('Bearer '+$env:GH_TOKEN);'X-GitHub-Api-Version'='2022-11-28'}
function Clear-CafeRunnerWarmupCredential {
    # Actual GitHub proof verification already finished; only the in-memory
    # read-only API headers remain. Never inherit a token into Runner children.
    foreach($name in @('GH_TOKEN','GITHUB_TOKEN')){
        [Environment]::SetEnvironmentVariable($name,$null,'Process')
        if($null -ne [Environment]::GetEnvironmentVariable($name,'Process')){throw 'Runner child credential scrub failed.'}
    }
}
Clear-CafeRunnerWarmupCredential
function Get-ExactRelease([string]$Version,[long]$Id,$Pins,[bool]$Latest=$false){
    $tag="cafelauncher-web-runner-v$Version"
    $route=if($Latest){'latest'}else{"tags/$tag"}
    $release=Invoke-RestMethod -Headers $apiHeaders -Uri "https://api.github.com/repos/fabjoncela/Cs-script/releases/$route" -TimeoutSec 20
    if($release.id -ne $Id -or $release.tag_name -cne $tag -or $release.immutable -isnot [bool] -or -not $release.immutable -or
       $release.draft -isnot [bool] -or $release.draft -or $release.prerelease -isnot [bool] -or $release.prerelease -or
       @($release.assets).Count -ne $names.Count){throw 'Published immutable release identity differs.'}
    $assets=[ordered]@{}
    foreach($name in $names){
        $a=@($release.assets|Where-Object {$_.name -ceq $name})
        if($a.Count -ne 1 -or $a[0].id -ne $Pins[$name].id -or $a[0].size -ne $Pins[$name].size -or
           $a[0].state -cne 'uploaded' -or $a[0].digest -cne "sha256:$($Pins[$name].sha256)" -or
           $a[0].browser_download_url -cne "https://github.com/fabjoncela/Cs-script/releases/download/$tag/$name"){throw 'Published asset differs from exact approved pins.'}
        $assets[$name]=$a[0]
    }
    return $assets
}
function Assert-TargetTagSource(){
    $tag='cafelauncher-web-runner-v0.7.18'
    $ref=Invoke-RestMethod -Headers $apiHeaders -Uri "https://api.github.com/repos/fabjoncela/Cs-script/git/ref/tags/$tag" -TimeoutSec 20
    if($ref.ref -cne "refs/tags/$tag" -or $ref.object.sha -cnotmatch '\A[a-f0-9]{40}\z'){throw 'Exact published target tag differs.'}
    if($ref.object.type -ceq 'commit'){$source=$ref.object.sha}
    elseif($ref.object.type -ceq 'tag'){
        $annotation=Invoke-RestMethod -Headers $apiHeaders -Uri "https://api.github.com/repos/fabjoncela/Cs-script/git/tags/$($ref.object.sha)" -TimeoutSec 20
        if($annotation.sha -cne $ref.object.sha -or $annotation.tag -cne $tag -or $annotation.object.type -cne 'commit'){throw 'Target annotation does not peel exactly one hop.'}
        $source=$annotation.object.sha
    }else{throw 'Unexpected target tag type.'}
    if($source -cne $receipt.source){throw 'Published target tag source differs from exact approved candidate.'}
}
function Assert-Latest(){
    $null=Get-ExactRelease '0.7.18' $receipt.releaseId $pins $true
    Assert-TargetTagSource
    $latest=Invoke-RestMethod -Headers $headers -Uri 'https://github.com/fabjoncela/Cs-script/releases/latest/download/CafeLauncherWebRunner.release.json' -TimeoutSec 20
    Assert-Shape $latest @('version','sha256','size')
    if($latest.version -cne '0.7.18' -or $latest.sha256 -cne $pins['CafeLauncherWebRunner.exe'].sha256 -or $latest.size -ne $pins['CafeLauncherWebRunner.exe'].size){throw 'Latest no longer selects exact approved 0.7.18.'}
}
$oldAssets=Get-ExactRelease '0.7.17' 498859513 $oldPins
$newAssets=Get-ExactRelease '0.7.18' $receipt.releaseId $pins
Assert-Latest
# Independently read both versioned public metadata assets and compare their
# exact bytes to the approved retained candidate before running any binary.
$metadataDir=Join-Path $env:RUNNER_TEMP ('CafeRunner18Metadata-'+[guid]::NewGuid().ToString('N'))
if(Test-Path -LiteralPath $metadataDir){throw 'Metadata fixture path collision.'}
$null=New-Item -ItemType Directory -Path $metadataDir
foreach($name in @('CafeLauncherWebRunner.exe.sha256','CafeLauncherWebRunner.release.json')){
    $path=Join-Path $metadataDir $name
    Invoke-WebRequest -UseBasicParsing -Headers $headers -Uri $newAssets[$name].browser_download_url -OutFile $path -TimeoutSec 20
    if((Get-Item -LiteralPath $path).Length -ne $pins[$name].size -or (Hash $path) -cne $pins[$name].sha256){throw 'Published versioned metadata bytes differ from approved candidate.'}
}
$shaLine=Get-Content -Raw -LiteralPath (Join-Path $metadataDir 'CafeLauncherWebRunner.exe.sha256')
if($shaLine -cne ($pins['CafeLauncherWebRunner.exe'].sha256+'  CafeLauncherWebRunner.exe')){throw 'Published SHA-list differs.'}
$manifest=Get-Content -Raw -LiteralPath (Join-Path $metadataDir 'CafeLauncherWebRunner.release.json')|ConvertFrom-Json
Assert-Shape $manifest @('version','sha256','size')
if($manifest.version -cne '0.7.18' -or $manifest.sha256 -cne $pins['CafeLauncherWebRunner.exe'].sha256 -or $manifest.size -ne $pins['CafeLauncherWebRunner.exe'].size){throw 'Published versioned manifest differs.'}
# All code/proof/immutable release preflights precede any synthetic registry/file write.
if((Test-Path -LiteralPath $root) -or (Test-Path -LiteralPath $actionKey) -or (Test-Path -LiteralPath $checkKey)){throw 'Hosted account is not clean.'}
foreach($view in @([Microsoft.Win32.RegistryView]::Registry32,[Microsoft.Win32.RegistryView]::Registry64)){
    foreach($hive in @([Microsoft.Win32.RegistryHive]::CurrentUser,[Microsoft.Win32.RegistryHive]::LocalMachine,[Microsoft.Win32.RegistryHive]::ClassesRoot)){
        $base=[Microsoft.Win32.RegistryKey]::OpenBaseKey($hive,$view)
        try{
            $prefix=if($hive -eq [Microsoft.Win32.RegistryHive]::ClassesRoot){''}else{'Software\Classes\'}
            foreach($scheme in @('cafelauncher','cafelauncher-check')){
                $present=$base.OpenSubKey($prefix+$scheme)
                if($present){$present.Dispose();throw 'Hosted protocol namespace is not clean in both views.'}
            }
        }finally{$base.Dispose()}
    }
}
$oldDir=Join-Path $root 'releases\0.7.17'
$oldPath=Join-Path $oldDir 'CafeLauncherWebRunner.exe'
$newPath=Join-Path $root 'releases\0.7.18\CafeLauncherWebRunner.exe'
$null=New-Item -ItemType Directory -Path $oldDir
Invoke-WebRequest -UseBasicParsing -Headers $headers -Uri $oldAssets['CafeLauncherWebRunner.exe'].browser_download_url -OutFile $oldPath -TimeoutSec 30
if((Get-Item -LiteralPath $oldPath).Length -ne $oldPins['CafeLauncherWebRunner.exe'].size -or (Hash $oldPath) -cne $oldPins['CafeLauncherWebRunner.exe'].sha256 -or
   [Diagnostics.FileVersionInfo]::GetVersionInfo($oldPath).FileVersion -cne '0.7.17.0'){throw 'Prior exact immutable image differs.'}
$oldBytes=[IO.File]::ReadAllBytes($oldPath)
function Write-InitialKey([string]$Path,[bool]$Readiness,[string]$Image){
    if(Test-Path -LiteralPath $Path){throw 'Synthetic initial key collision.'}
    $key=New-Item -Path $Path
    try{
        $key.SetValue('',$(if($Readiness){'URL:CafeLauncher Connection Check'}else{'URL:CafeLauncher Protocol'}),[Microsoft.Win32.RegistryValueKind]::String)
        $key.SetValue('URL Protocol','',[Microsoft.Win32.RegistryValueKind]::String)
        if($Readiness){$key.SetValue('CafeLauncherReadinessProtocol','1',[Microsoft.Win32.RegistryValueKind]::String)}
        $command=New-Item -Path "$Path\shell\open\command" -Force
        try{$command.SetValue('',('"{0}" "%1"' -f $Image),[Microsoft.Win32.RegistryValueKind]::String)}
        finally{$command.Dispose()}
    }finally{$key.Dispose()}
}
function Assert-KeyShape($Key,[string[]]$Values,[string[]]$Subkeys){
    if(-not $Key){throw 'Expected registry key missing.'}
    $v=@($Key.GetValueNames());$k=@($Key.GetSubKeyNames())
    if($v.Count -ne $Values.Count -or @($v|Where-Object {$_ -cnotin $Values}).Count -or
       $k.Count -ne $Subkeys.Count -or @($k|Where-Object {$_ -cnotin $Subkeys}).Count){throw 'Closed registry key shape differs.'}
}
function Assert-StringValue($Key,[string]$Name,[string]$Expected){
    if($Key.GetValueKind($Name) -ne [Microsoft.Win32.RegistryValueKind]::String -or
       $Key.GetValue($Name,$null,[Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames) -cne $Expected){throw 'Fixed registry string differs.'}
}
function Assert-BothViews([string]$Image,[string]$CheckCommand,[bool]$Partial=$false){
    $expected='"{0}" "%1"' -f $Image
    foreach($view in @([Microsoft.Win32.RegistryView]::Registry32,[Microsoft.Win32.RegistryView]::Registry64)){
        $user=[Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::CurrentUser,$view)
        $machine=[Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine,$view)
        $merged=[Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::ClassesRoot,$view)
        try{
            foreach($scheme in @('cafelauncher','cafelauncher-check')){
                $u=$user.OpenSubKey("Software\Classes\$scheme");$m=$machine.OpenSubKey("Software\Classes\$scheme");$h=$merged.OpenSubKey($scheme)
                try{
                    if(-not $u -or $m -or -not $h){throw 'Current/effective handler ownership differs.'}
                    $want=if($scheme -ceq 'cafelauncher-check'){$CheckCommand}else{$expected}
                    foreach($k in @($u,$h)){
                        $values=@('','URL Protocol')
                        $readiness=$scheme -ceq 'cafelauncher-check'
                        if($readiness){$values+=@('CafeLauncherReadinessProtocol');if($Partial){$values+=@('ForeignFixtureValue')}}
                        Assert-KeyShape $k $values @('shell')
                        Assert-StringValue $k '' $(if($readiness){'URL:CafeLauncher Connection Check'}else{'URL:CafeLauncher Protocol'})
                        Assert-StringValue $k 'URL Protocol' ''
                        if($readiness){Assert-StringValue $k 'CafeLauncherReadinessProtocol' '1';if($Partial){Assert-StringValue $k 'ForeignFixtureValue' 'retain'}}
                        $shell=$k.OpenSubKey('shell');$open=$null;$cmd=$null
                        try{
                            Assert-KeyShape $shell @() @('open')
                            $open=$shell.OpenSubKey('open');Assert-KeyShape $open @() @('command')
                            $cmd=$open.OpenSubKey('command');Assert-KeyShape $cmd @('') @()
                            Assert-StringValue $cmd '' $want
                        }finally{foreach($child in @($cmd,$open,$shell)){if($child){$child.Dispose()}}}
                    }
                }finally{foreach($k in @($u,$m,$h)){if($k){$k.Dispose()}}}
            }
        }finally{$user.Dispose();$machine.Dispose();$merged.Dispose()}
    }
}
# Only the explicitly created hosted fixture may be mutated. A Registry
# provider Get-Item key can be read-only; never alter ACLs to make it writable.
function Set-CafeRunnerAcceptanceFixtureValue([Microsoft.Win32.RegistryKey]$FixtureRoot,
        [ValidateSet('Command','ForeignMetadata')][string]$Slot,[AllowNull()][object]$Expected,[string]$Value){
    $key=$FixtureRoot;$name='ForeignFixtureValue'
    if($Slot -ceq 'Command'){
        $key=$FixtureRoot.OpenSubKey('shell\open\command',$true);$name=''
        if(-not $key){throw 'Owned fixture command unavailable.'}
    }
    try{
        $present=$name -cin @($key.GetValueNames())
        if($null -eq $Expected){
            if($present){throw 'Synthetic foreign metadata already exists.'}
        }elseif(-not $present -or $Expected -isnot [string] -or
            $key.GetValueKind($name) -ne [Microsoft.Win32.RegistryValueKind]::String -or
            $key.GetValue($name) -cne $Expected){throw 'Synthetic fixture prior value differs.'}
        $key.SetValue($name,$Value,[Microsoft.Win32.RegistryValueKind]::String)
        if($key.GetValueKind($name) -ne [Microsoft.Win32.RegistryValueKind]::String -or
            $key.GetValue($name) -cne $Value){throw 'Synthetic writable fixture readback differs.'}
    }finally{if($Slot -ceq 'Command'){$key.Dispose()}}
}
function Set-CafeRunnerCheckFixtureValue([ValidateSet('Command','ForeignMetadata')][string]$Slot,
        [AllowNull()][object]$Expected,[string]$Value){
    # Fixed HKCU 64-bit view for the disposable account; no real PC, HKLM,
    # merged HKCR, ACL changes, generic path or override is admitted here.
    $base=[Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::CurrentUser,[Microsoft.Win32.RegistryView]::Registry64)
    try{
        $owned=$base.OpenSubKey('Software\Classes\cafelauncher-check',$true)
        if(-not $owned){throw 'Owned synthetic check fixture unavailable.'}
        try{Set-CafeRunnerAcceptanceFixtureValue $owned $Slot $Expected $Value}finally{$owned.Dispose()}
    }finally{$base.Dispose()}
}
function Invoke-Warmup([string]$Image,[bool]$AfterUpdate=$true){
    foreach($name in @('GH_TOKEN','GITHUB_TOKEN')){
        if($null -ne [Environment]::GetEnvironmentVariable($name,'Process')){throw 'Runner child credential process environment not clean.'}
    }
    # Fixed no-action warmup only; never issue any real ticket, URI check,
    # hardware inspection, profile apply, or browser connection. Follow-up
    # scenarios suppress update discovery; this flag grants no repair authority.
    $arguments=@('"cafelauncher://v1/warmup"');if($AfterUpdate){$arguments+=@('--after-update')}
    $p=Start-Process -FilePath $Image -ArgumentList $arguments -PassThru -Wait -WindowStyle Hidden
    if($p.ExitCode -ne 0){throw 'Normal Runner warmup did not complete.'}
}
Write-InitialKey $actionKey $false $oldPath
Write-InitialKey $checkKey $true $oldPath
$oldCommand='"{0}" "%1"' -f $oldPath
Assert-BothViews $oldPath $oldCommand
# The protected owner review must retain exclusive Runner release sequencing:
# .17's genuine updater consumes Latest, not caller-pinned detached bytes.
Assert-Latest
Invoke-Warmup $oldPath $false
$clock=[Diagnostics.Stopwatch]::StartNew()
do{Start-Sleep -Milliseconds 500;if((Test-Path -LiteralPath $newPath) -and (Test-Path -LiteralPath "$checkKey\shell\open\command") -and (Get-Item -LiteralPath "$checkKey\shell\open\command").GetValue('') -ceq ('"{0}" "%1"' -f $newPath)){break}}while($clock.Elapsed.TotalSeconds -lt 60)
if(-not (Test-Path -LiteralPath $newPath) -or (Get-Item -LiteralPath $newPath).Length -ne $pins['CafeLauncherWebRunner.exe'].size -or
   (Hash $newPath) -cne $pins['CafeLauncherWebRunner.exe'].sha256 -or [Diagnostics.FileVersionInfo]::GetVersionInfo($newPath).FileVersion -cne '0.7.18.0'){throw 'Actual updater did not install exact protected-published 0.7.18.'}
$newCommand='"{0}" "%1"' -f $newPath
Assert-BothViews $newPath $newCommand
Write-Host 'PASS: published .17 normal warmup adopted exact .18 and independently reconciled previous owned check registration.'
# Only the exact synthetic check key was created by this disposable test.
Remove-Item -LiteralPath $checkKey -Recurse -Force
Invoke-Warmup $newPath
Assert-BothViews $newPath $newCommand
Write-Host 'PASS: missing check key repaired after normal action-free warmup.'
# Test a previous canonical path whose independently pinned image no longer matches.
Set-CafeRunnerCheckFixtureValue Command $newCommand $oldCommand
[IO.File]::WriteAllBytes($oldPath,([byte[]]($oldBytes+[byte]99)))
Invoke-Warmup $newPath
Assert-BothViews $newPath $oldCommand
[IO.File]::WriteAllBytes($oldPath,$oldBytes)
if((Hash $oldPath) -cne $oldPins['CafeLauncherWebRunner.exe'].sha256){throw 'Synthetic prior bytes failed restore.'}
Invoke-Warmup $newPath
Assert-BothViews $newPath $newCommand
Write-Host 'PASS: tampered previous image refused; verified prior image allowed owned repair.'
$foreign='"C:\ForeignFixture\Other.exe" "%1"'
Set-CafeRunnerCheckFixtureValue Command $newCommand $foreign
Invoke-Warmup $newPath
Assert-BothViews $newPath $foreign
Write-Host 'PASS: foreign check route preserved; action registration unchanged.'
Set-CafeRunnerCheckFixtureValue Command $foreign $oldCommand
Set-CafeRunnerCheckFixtureValue ForeignMetadata $null 'retain'
Invoke-Warmup $newPath
Assert-BothViews $newPath $oldCommand $true
if((Get-Item -LiteralPath $checkKey).GetValue('ForeignFixtureValue') -cne 'retain'){throw 'Partial/foreign metadata was overwritten.'}
Assert-Latest
$null=Get-ExactRelease '0.7.18' $receipt.releaseId $pins
Write-Host 'PASS: actual disposable .17 to .18 update and exact owned/foreign/partial/tampered check registration characterization only.'
# The GitHub-hosted account is ephemeral; do not use generic cleanup or touch any real PC.
