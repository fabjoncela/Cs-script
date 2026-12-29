#Requires -Version 5.1
# Fixed reviewed hosted wrapper. No arbitrary source, artifact, release or
# environment inputs; no local/paired mode. Actual mutation is owned by the
# separately reviewed native transaction behind genuine protected approval.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$receiptSha='e89b4c5b87b37d2ab6eebc0e11ee2a0b96252b3aba9a60118951b7016893a8dd'
$fixed=@{
    GITHUB_ACTIONS='true';RUNNER_ENVIRONMENT='github-hosted';GITHUB_REPOSITORY='fabjoncela/Cs-script';
    GITHUB_REF='refs/heads/main';GITHUB_EVENT_NAME='workflow_dispatch';GITHUB_ACTOR='github-actions[bot]';
    GITHUB_ACTOR_ID='41898282';GITHUB_TRIGGERING_ACTOR='github-actions[bot]';GITHUB_RUN_ATTEMPT='1';
    GITHUB_WORKFLOW_REF='fabjoncela/Cs-script/.github/workflows/web-runner-retained-publish.yml@refs/heads/main';
    CAFE_RUNNER_PUBLISH_ENABLED='true';CAFE_RUNNER_APPROVED_RECEIPT_SHA256=$receiptSha;CAFE_RUNNER_DISPATCH_RECEIPT=$receiptSha
}
foreach($key in $fixed.Keys){if([Environment]::GetEnvironmentVariable($key,'Process') -cne $fixed[$key]){throw 'Exact protected hosted Runner prerequisites unavailable.'}}
if($env:GITHUB_SHA -cnotmatch '\A[a-f0-9]{40}\z' -or $env:GITHUB_SHA -cne $env:CAFE_RUNNER_EXPECTED_SOURCE -or
   $env:GITHUB_RUN_ID -cnotmatch '\A[1-9][0-9]{0,18}\z' -or -not $env:GH_TOKEN -or -not $env:CAFE_RUNNER_POLICY_READ_TOKEN -or
   $env:GH_TOKEN -ceq $env:CAFE_RUNNER_POLICY_READ_TOKEN){throw 'Exact protected Runner source/token prerequisites unavailable.'}
$continuation=[string]$env:CAFE_RUNNER_CONTINUATION_FAILED_PUBLISH_RUN
if($continuation -cnotin @('','52413818344')){throw 'Exact Runner continuation input refused.'}
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$source=& git -C $repo rev-parse HEAD
if($LASTEXITCODE -or $source -cne $env:GITHUB_SHA -or (& git -C $repo status --porcelain)){throw 'Exact protected Runner checkout differs.'}
# Hold a private per-run namespace, not a user install or Home trust directory.
$base=[IO.Path]::GetFullPath($env:RUNNER_TEMP).TrimEnd('\')
if($base -cne $env:RUNNER_TEMP.TrimEnd('\') -or $base -cnotmatch '\A[A-Za-z]:\\' -or [IO.Directory]::Exists($base) -eq $false){throw 'Hosted Runner temp path refused.'}
for($p=$base;$p;$p=[IO.Path]::GetDirectoryName($p)){if([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::ReparsePoint){throw 'Hosted temp ancestor redirected.'}}
$scratch=Join-Path $base ('CafeRunner018Protected-'+[guid]::NewGuid().ToString('N'))
if([IO.Directory]::Exists($scratch) -or [IO.File]::Exists($scratch)){throw 'Hosted Runner scratch already exists.'}
$identity=[Security.Principal.WindowsIdentity]::GetCurrent();try{$sid=$identity.User}finally{$identity.Dispose()}
$acl=[Security.AccessControl.DirectorySecurity]::new();$acl.SetOwner($sid);$acl.SetAccessRuleProtection($true,$false)
$rule=[Security.AccessControl.FileSystemAccessRule]::new($sid,'FullControl','ContainerInherit,ObjectInherit','None','Allow');$acl.AddAccessRule($rule)
$null=[IO.Directory]::CreateDirectory($scratch,$acl)
$actualAcl=[IO.Directory]::GetAccessControl($scratch);$rules=@($actualAcl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier]))
if(-not $actualAcl.AreAccessRulesProtected -or $actualAcl.GetOwner([Security.Principal.SecurityIdentifier]).Value -cne $sid.Value -or $rules.Count -ne 1 -or
   $rules[0].IdentityReference.Value -cne $sid.Value -or $rules[0].AccessControlType -ne 'Allow' -or $rules[0].FileSystemRights -ne 'FullControl' -or $rules[0].IsInherited){throw 'Hosted Runner scratch ACL differs.'}
$trust=Join-Path $scratch 'trust';$candidate=Join-Path $scratch 'candidate'
$null=[IO.Directory]::CreateDirectory($trust);$null=[IO.Directory]::CreateDirectory($candidate)
$known=@{'gh.exe'=@(42445624,'0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab');'trusted-root.jsonl'=@(39441,'5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940')}
$curl=Join-Path ([Environment]::SystemDirectory) 'curl.exe'
foreach($name in $known.Keys){
    $url='https://github.com/fabjoncela/Cs-script/releases/download/cafe-managed-setup-v2026.12.19.15/'+$name
    $path=Join-Path $trust $name
    & $curl --disable --fail --silent --show-error --location --max-redirs 3 --proto '=https' --proto-redir '=https' --connect-timeout 15 --max-time 180 --max-filesize $known[$name][0] --output $path $url
    if($LASTEXITCODE -or (Get-Item -LiteralPath $path).Length -ne $known[$name][0] -or (Get-FileHash -LiteralPath $path).Hash.ToLowerInvariant() -cne $known[$name][1]){throw 'Independent public Runner verifier/root differs.'}
}
# Reuse the reviewed native read-only pathname/unique hardlink fence. It
# provides actual directory and leaf leases rather than a stale path check.
Add-Type -Path (Join-Path $repo 'launcher\control-center\native\InstalledSelectionPathFence.cs')
$trustFence=$null;$candidateFence=$null;$scratchFence=$null;$bundle=$null;$module=$null;$trustHolds=@();$receiptHold=$null;$archiveHold=$null
try{
    $trustFence=[CafeLauncher.CenterNative.InstalledSelectionPathFence]::Hold($trust)
    $held=@{}
    foreach($name in $known.Keys){
        $path=Join-Path $trust $name;$stream=[IO.FileStream]::new($path,'Open','Read','Read');$trustHolds+=@($stream);$held[$name]=$stream
        if(-not $trustFence.ExactFile($stream,$path) -or $stream.Length -ne $known[$name][0] -or (Get-FileHash -LiteralPath $path).Hash.ToLowerInvariant() -cne $known[$name][1]){throw 'Independent trust identity differs.'}
    }
    $gh=$held['gh.exe'].Name;$root=$held['trusted-root.jsonl'].Name
    $sig=Get-AuthenticodeSignature -LiteralPath $gh
    if($sig.Status -ne 'Valid' -or $sig.SignatureType -ne 'Authenticode' -or -not $sig.SignerCertificate){throw 'Independent hosted Runner CLI signature refused.'}
    $python=(Get-Command python.exe -CommandType Application -ErrorAction Stop|Select-Object -First 1).Source
    if(-not $python){throw 'Hosted Python unavailable.'}
    # Native proof and mutation process retains the same trust files. Python
    # only downloads and materializes; it does not see the policy credential.
    $policy=$env:CAFE_RUNNER_POLICY_READ_TOKEN;[Environment]::SetEnvironmentVariable('CAFE_RUNNER_POLICY_READ_TOKEN',$null,'Process')
    & $python -B (Join-Path $repo 'tools\cafe_runner_hosted_materialize.py') $scratch
    if($LASTEXITCODE){throw 'Exact retained Runner acquisition refused.'}
    $scratchFence=[CafeLauncher.CenterNative.InstalledSelectionPathFence]::Hold($scratch)
    $candidateFence=[CafeLauncher.CenterNative.InstalledSelectionPathFence]::Hold($candidate)
    $receipt=Join-Path $scratch 'receipt.json';$archive=Join-Path $scratch 'numeric.zip'
    $receiptHold=[IO.FileStream]::new($receipt,'Open','Read','Read');$archiveHold=[IO.FileStream]::new($archive,'Open','Read','Read')
    if(-not $scratchFence.ExactFile($receiptHold,$receipt) -or -not $scratchFence.ExactFile($archiveHold,$archive) -or $archiveHold.Length -ne 35932 -or
       (Get-FileHash -LiteralPath $archive).Hash.ToLowerInvariant() -cne 'b5a4d858806f2ffd38298bd1dfec5ff53d68b097eca84b65eb530670bc160a56' -or
       $receiptHold.Length -lt 1 -or $receiptHold.Length -gt 16384 -or (Get-FileHash -LiteralPath $receipt).Hash.ToLowerInvariant() -cne $receiptSha){throw 'Exact held numeric archive/receipt differs.'}
    $receiptBytes=[IO.File]::ReadAllBytes($receipt)
    $module=Import-Module (Join-Path $PSScriptRoot 'CafeRunnerNativePublisherReview.psm1') -PassThru -DisableNameChecking
    $bundle=& $module {param($d,$b,$h) Open-CafeRunnerRetainedReviewBundle $d $b $h} $candidate $receiptBytes $receiptSha
    foreach($name in $bundle.Files.Keys){if(-not $candidateFence.ExactFile($bundle.Files[$name].Stream,(Join-Path $candidate $name))){throw 'Candidate held identity differs.'}}
    foreach($name in @('CafeLauncherWebRunner.exe','CafeLauncherWebRunner.exe.sha256','CafeLauncherWebRunner.release.json')){
        $argv=@(& $module {param($b,$n,$r) Get-CafeRunnerRetainedProofArgumentReview $b $n $r} $bundle $name $root)
        & $gh @argv 2>$null | Out-Null
        if($LASTEXITCODE -or -not $trustFence.Matches() -or -not $candidateFence.Matches() -or -not $scratchFence.Matches()){throw 'Independent held Runner proof refused.'}
    }
    # No write occurs before the native transaction independently re-reads
    # exact protected provider gate, actual owner review, immutable prior and
    # target absence. One invocation; no retry or recovery here.
    $result=& $module {param($b,$run,$source,$read,$write,$continuation) Invoke-CafeRunner018ProtectedTransaction $b $run $source $read $write $continuation} $bundle ([long]$env:GITHUB_RUN_ID) $env:GITHUB_SHA $policy $env:GH_TOKEN $continuation
    if(-not $result -or $result.Status -cne 'ImmutableRunnerLatestReadbackVerified' -or
       ($result.ReleaseId -isnot [int] -and $result.ReleaseId -isnot [long]) -or $result.ReleaseId -le 0 -or
       $result.Source -cne '2df77962b8e6b7b1b349ca9014953e39a7f3c773' -or -not $result.Assets -or $result.Assets.Count -ne 3){throw 'Protected Runner transaction receipt unavailable.'}
    $ids=@()
    foreach($name in @('CafeLauncherWebRunner.exe','CafeLauncherWebRunner.exe.sha256','CafeLauncherWebRunner.release.json')){
        $asset=$result.Assets[$name];$pin=$bundle.Files[$name]
        if(-not $asset -or ($asset.Id -isnot [int] -and $asset.Id -isnot [long]) -or $asset.Id -le 0 -or
           $asset.Size -ne $pin.Size -or $asset.Hash -cne $pin.Hash){throw 'Protected Runner transaction asset receipt differs.'}
        $ids+=@($asset.Id)
    }
    if(@($ids|Select-Object -Unique).Count -ne 3){throw 'Protected Runner transaction asset IDs differ.'}
    $result
}finally{
    if($bundle){foreach($f in $bundle.Files.Values){$f.Stream.Dispose()}}
    if($receiptHold){$receiptHold.Dispose()};if($archiveHold){$archiveHold.Dispose()}
    foreach($stream in $trustHolds){$stream.Dispose()}
    if($candidateFence){$candidateFence.Dispose()};if($scratchFence){$scratchFence.Dispose()};if($trustFence){$trustFence.Dispose()}
    if($module){Remove-Module $module -ErrorAction SilentlyContinue}
    # Retain disposable scratch until hosted runner disposal. No by-name
    # recursive cleanup, no rollback/replay; no token or path printed.
}
