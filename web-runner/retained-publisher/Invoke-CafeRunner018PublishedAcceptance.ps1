#Requires -Version 5.1
# Owner-dispatched, hosted disposable acceptance only. No release or backend write.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$fixed=@{GITHUB_ACTIONS='true';RUNNER_ENVIRONMENT='github-hosted';GITHUB_REPOSITORY='fabjoncela/Cs-script';
    GITHUB_REF='refs/heads/main';GITHUB_EVENT_NAME='workflow_dispatch';GITHUB_ACTOR='fabjoncela';GITHUB_ACTOR_ID='99296979';
    GITHUB_TRIGGERING_ACTOR='fabjoncela';GITHUB_RUN_ATTEMPT='1';
    GITHUB_WORKFLOW_REF='fabjoncela/Cs-script/.github/workflows/web-runner-published-018-acceptance.yml@refs/heads/main'}
foreach($key in $fixed.Keys){if([Environment]::GetEnvironmentVariable($key,'Process') -cne $fixed[$key]){throw 'Exact owner hosted Runner acceptance prerequisites unavailable.'}}
if($env:GITHUB_SHA -cnotmatch '\A[a-f0-9]{40}\z' -or $env:GITHUB_SHA -cne $env:CAFE_RUNNER_ACCEPTANCE_SOURCE -or
   $env:CAFE_RUNNER_ACCEPTANCE_RELEASE_ID -cnotmatch '\A[1-9][0-9]{0,18}\z' -or
   $env:CAFE_RUNNER_ACCEPTANCE_RECEIPT_SHA -cnotmatch '\A[a-f0-9]{64}\z' -or -not $env:GH_TOKEN){throw 'Exact owner acceptance release/receipt unavailable.'}
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$head=& git -C $repo rev-parse HEAD
if($LASTEXITCODE -or $head -cne $env:GITHUB_SHA -or (& git -C $repo status --porcelain)){throw 'Exact acceptance checkout differs.'}
$base=[IO.Path]::GetFullPath($env:RUNNER_TEMP).TrimEnd('\')
if($base -cne $env:RUNNER_TEMP.TrimEnd('\') -or $base -cnotmatch '\A[A-Za-z]:\\' -or -not [IO.Directory]::Exists($base)){throw 'Hosted scratch root refused.'}
for($p=$base;$p;$p=[IO.Path]::GetDirectoryName($p)){if([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::ReparsePoint){throw 'Hosted scratch ancestor redirected.'}}
$scratch=Join-Path $base ('CafeRunner018Acceptance-'+[guid]::NewGuid().ToString('N'))
if(Test-Path -LiteralPath $scratch){throw 'Acceptance scratch exists.'}
$identity=[Security.Principal.WindowsIdentity]::GetCurrent();try{$sid=$identity.User}finally{$identity.Dispose()}
$acl=[Security.AccessControl.DirectorySecurity]::new();$acl.SetOwner($sid);$acl.SetAccessRuleProtection($true,$false)
$acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($sid,'FullControl','ContainerInherit,ObjectInherit','None','Allow'))
$null=[IO.Directory]::CreateDirectory($scratch,$acl)
$actualAcl=[IO.Directory]::GetAccessControl($scratch);$rules=@($actualAcl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier]))
if(-not $actualAcl.AreAccessRulesProtected -or $actualAcl.GetOwner([Security.Principal.SecurityIdentifier]).Value -cne $sid.Value -or
   $rules.Count -ne 1 -or $rules[0].IdentityReference.Value -cne $sid.Value -or $rules[0].AccessControlType -ne 'Allow' -or
   $rules[0].FileSystemRights -ne 'FullControl' -or $rules[0].IsInherited){throw 'Acceptance scratch ACL differs.'}
$trust=Join-Path $scratch 'trust';$candidate=Join-Path $scratch 'candidate'
$null=[IO.Directory]::CreateDirectory($trust);$null=[IO.Directory]::CreateDirectory($candidate)
$known=@{'gh.exe'=@(42445624,'0f91a3524706cd8dd4842ba269d972952683e5380dbf73c86330195e7a6e8cab');'trusted-root.jsonl'=@(39441,'5c2561eca7f9788cc64936d823f42674c793ffabd41a345ef78dfad111881940')}
$curl=Join-Path ([Environment]::SystemDirectory) 'curl.exe'
foreach($name in $known.Keys){
    $path=Join-Path $trust $name
    & $curl --disable --fail --silent --show-error --location --max-redirs 3 --proto '=https' --proto-redir '=https' --connect-timeout 15 --max-time 180 --max-filesize $known[$name][0] --output $path ('https://github.com/fabjoncela/Cs-script/releases/download/cafe-managed-setup-v2026.12.19.15/'+$name)
    if($LASTEXITCODE -or (Get-Item -LiteralPath $path).Length -ne $known[$name][0] -or (Get-FileHash -LiteralPath $path).Hash.ToLowerInvariant() -cne $known[$name][1]){throw 'Independent acceptance verifier/root differs.'}
}
Add-Type -Path (Join-Path $repo 'launcher\control-center\native\InstalledSelectionPathFence.cs')
$trustFence=$null;$candidateFence=$null;$scratchFence=$null;$holds=@();$bundle=$null;$module=$null
try{
    $trustFence=[CafeLauncher.CenterNative.InstalledSelectionPathFence]::Hold($trust)
    foreach($name in $known.Keys){
        $path=Join-Path $trust $name;$stream=[IO.FileStream]::new($path,'Open','Read','Read');$holds+=@($stream)
        if(-not $trustFence.ExactFile($stream,$path) -or $stream.Length -ne $known[$name][0] -or (Get-FileHash -LiteralPath $path).Hash.ToLowerInvariant() -cne $known[$name][1]){throw 'Held acceptance trust differs.'}
    }
    $gh=Join-Path $trust 'gh.exe';$root=Join-Path $trust 'trusted-root.jsonl'
    $sig=Get-AuthenticodeSignature -LiteralPath $gh
    if($sig.Status -ne 'Valid' -or $sig.SignatureType -ne 'Authenticode' -or -not $sig.SignerCertificate){throw 'Hosted acceptance CLI signature refused.'}
    $python=(Get-Command python.exe -CommandType Application -ErrorAction Stop|Select-Object -First 1).Source
    & $python -B (Join-Path $repo 'tools\cafe_runner_published_acceptance_receipt.py') $scratch
    if($LASTEXITCODE){throw 'Exact public acceptance receipt/retained acquisition refused.'}
    $scratchFence=[CafeLauncher.CenterNative.InstalledSelectionPathFence]::Hold($scratch)
    $candidateFence=[CafeLauncher.CenterNative.InstalledSelectionPathFence]::Hold($candidate)
    foreach($name in @('numeric.zip','receipt.json','published-receipt.json')){
        $path=Join-Path $scratch $name;$stream=[IO.FileStream]::new($path,'Open','Read','Read');$holds+=@($stream)
        if(-not $scratchFence.ExactFile($stream,$path)){throw 'Held acceptance receipt/archive differs.'}
    }
    $reviewReceipt=Join-Path $scratch 'receipt.json';$publishedReceipt=Join-Path $scratch 'published-receipt.json'
    $archive=Join-Path $scratch 'numeric.zip'
    if((Get-Item -LiteralPath $archive).Length -ne 35932 -or (Get-FileHash -LiteralPath $archive).Hash.ToLowerInvariant() -cne 'b5a4d858806f2ffd38298bd1dfec5ff53d68b097eca84b65eb530670bc160a56' -or
       (Get-FileHash -LiteralPath $reviewReceipt).Hash.ToLowerInvariant() -cne 'e89b4c5b87b37d2ab6eebc0e11ee2a0b96252b3aba9a60118951b7016893a8dd' -or
       (Get-FileHash -LiteralPath $publishedReceipt).Hash.ToLowerInvariant() -cne $env:CAFE_RUNNER_ACCEPTANCE_RECEIPT_SHA){throw 'Exact acceptance receipt/archive bytes differ.'}
    $module=Import-Module (Join-Path $PSScriptRoot 'CafeRunnerNativePublisherReview.psm1') -PassThru -DisableNameChecking
    $bundle=& $module {param($d,$b) Open-CafeRunnerRetainedReviewBundle $d $b 'e89b4c5b87b37d2ab6eebc0e11ee2a0b96252b3aba9a60118951b7016893a8dd'} $candidate ([IO.File]::ReadAllBytes($reviewReceipt))
    foreach($name in $bundle.Files.Keys){if(-not $candidateFence.ExactFile($bundle.Files[$name].Stream,(Join-Path $candidate $name))){throw 'Held acceptance candidate differs.'}}
    foreach($name in @('CafeLauncherWebRunner.exe','CafeLauncherWebRunner.exe.sha256','CafeLauncherWebRunner.release.json')){
        $argv=@(& $module {param($b,$n,$r) Get-CafeRunnerRetainedProofArgumentReview $b $n $r} $bundle $name $root)
        & $gh @argv 2>$null|Out-Null
        if($LASTEXITCODE -or -not $trustFence.Matches() -or -not $candidateFence.Matches() -or -not $scratchFence.Matches()){throw 'Independent held published acceptance proof refused.'}
    }
    # Only the owner dispatch and exact published receipt preflight authorize
    # the existing disposable standard source test. Never on a gaming PC.
    $env:CAFE_RUNNER18_DISPOSABLE_ACCEPTANCE_APPROVED='true'
    & (Join-Path $repo 'tools\Test-WebRunnerPublished18AcceptanceReview.ps1') -RetainedCandidateDirectory $candidate -ApprovedReceiptPath $publishedReceipt -ExpectedReceiptSha256 $env:CAFE_RUNNER_ACCEPTANCE_RECEIPT_SHA -TrustedGhPath $gh -TrustedRootPath $root
    if(-not $?){throw 'Actual disposable Runner acceptance refused.'}
}finally{
    [Environment]::SetEnvironmentVariable('CAFE_RUNNER18_DISPOSABLE_ACCEPTANCE_APPROVED',$null,'Process')
    if($bundle){foreach($f in $bundle.Files.Values){$f.Stream.Dispose()}};foreach($stream in $holds){$stream.Dispose()}
    if($candidateFence){$candidateFence.Dispose()};if($scratchFence){$scratchFence.Dispose()};if($trustFence){$trustFence.Dispose()}
    if($module){Remove-Module $module -ErrorAction SilentlyContinue}
    # Ephemeral hosted account only; no user PC or release/backend cleanup.
}
