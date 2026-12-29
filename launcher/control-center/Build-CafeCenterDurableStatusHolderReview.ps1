#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'CafeCenterDurableStatusHolderInputsReview.ps1')
. (Join-Path $PSScriptRoot 'CafeCenterDurableStatusHolderHostedContextReview.ps1')
Assert-CafeDurableHolderHostedContext $false
if($PSVersionTable.PSEdition -cne 'Desktop'){throw 'Windows PowerShell 5.1 holder build required.'}
if($env:GH_TOKEN -or $env:GITHUB_TOKEN){throw 'Unexpected credential in durable holder generator.'}
$folder=Join-Path $env:RUNNER_TEMP 'CafeCenterDurableHolderInputs'
$planPath=Join-Path $folder 'approved-input.json'
if((Get-Item -LiteralPath $planPath).Length -lt 1 -or (Get-Item -LiteralPath $planPath).Length -gt 4096){throw 'Bounded holder input plan unavailable.'}
$planText=[Text.UTF8Encoding]::new($false,$true).GetString([IO.File]::ReadAllBytes($planPath))
$null=ConvertFrom-CafeDurableHolderPlanReview $planText $env:APPROVED_NATIVE_PLAN_SHA
if($planText -cne $env:CAFE_DURABLE_NATIVE_PLAN){throw 'Exact independently reviewed input plan changed.'}
$target=Join-Path ([IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')) ('CafeCenterDurableHolderBuild-'+[guid]::NewGuid().ToString('N'))
$result=& (Join-Path $PSScriptRoot 'New-CafeCenterDurableStatusHolder.ps1') -ApprovedPlanPath $planPath -ExpectedApprovedPlanSha256 $env:APPROVED_NATIVE_PLAN_SHA -HostArchivePath (Join-Path $folder 'native.zip') -HostDirectory (Join-Path $folder 'host') -CompanionDirectory (Join-Path $folder 'companion') -TrustDirectory (Join-Path $folder 'trust') -OutputDirectory $target
if($result.Status -cne 'NeedsSeparateIndependentHolderAttestationAndOwnerAdmission' -or $result.Authority -cne 'None' -or
   -not (Test-CafeDurableHolderInputHash $result.Sha256 64) -or -not (Test-CafeDurableHolderInputNumber $result.Bytes 1 256KB) -or
   @([IO.Directory]::EnumerateFileSystemEntries($target)).Count -ne 1){throw 'Exact durable holder build output refused.'}
$path=Join-Path $target 'CafeControlCenterDurableStatusHolder.ps1'
if((Get-Item -LiteralPath $path).Length -ne $result.Bytes -or (Get-FileHash -LiteralPath $path).Hash.ToLowerInvariant() -cne $result.Sha256){throw 'Exact durable holder build output differs.'}
$utf=[Text.UTF8Encoding]::new($false)
[IO.File]::AppendAllText($env:GITHUB_OUTPUT,('holder_dir='+$target+[char]10+'holder_sha='+$result.Sha256+[char]10+'holder_bytes='+$result.Bytes+[char]10),$utf)
'PASS: exact durable status-only holder source generated after independent host and companion verification; no activation or installation.'
