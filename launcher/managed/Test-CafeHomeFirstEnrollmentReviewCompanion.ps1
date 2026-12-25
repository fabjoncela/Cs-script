#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$sha=git -C $repo rev-parse HEAD
if($LASTEXITCODE){throw 'Expected clean reviewed checkout.'}
$base=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$dir=Join-Path $base ('CafeHomeFirstReviewCompanionFixture-'+[Guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($dir)
$companion=Join-Path $dir 'Review-Managed-Home.cmd'
function Reject([scriptblock]$Action,[string]$Label){$rejected=$false;try{$null=& $Action}catch{$rejected=$true};if(-not $rejected){throw ('Accepted '+$Label)}}
try{
    $plan=@{setupVersion='2026.12.24.4';setupSourceSha=('a'*40);runtimeVersion='2026.12.24.20';runtimeSourceSha=('b'*40);minimumRuntimeVersion='2026.12.24.17'
       runtimeManifestSha256=('1'*64);runtimeZipSha256=('2'*64);runtimeProofSha256=('3'*64);controllerSha256=('4'*64);controllerProofSha256=('5'*64)}
    $params=@{OutputPath=$companion;ApprovedPlan=$plan;ApprovedReviewerSourceSha=$sha;ApprovedWorkflowSha=('a'*40);IndependentVerifierSha256=('6'*64);IndependentRootSha256=('7'*64);ApprovedArchiveSha256=('8'*64);ApprovedProofSha256=('9'*64)}
    $builder=Join-Path $PSScriptRoot 'New-CafeHomeFirstEnrollmentReviewCompanion.ps1'
    $built=& $builder @params
    if($built.Status -cne 'HomeIndependentReviewCompanionBuiltNotAuthorized' -or $built.ActivationAuthorized -or $built.ReviewerSourceSha -cne $sha){throw 'Unexpected companion authority.'}
    $lines=[IO.File]::ReadAllLines($companion)
    $idx=[Array]::IndexOf($lines,'# CAFE_HOME_REVIEW_PAYLOAD')
    if($idx -lt 1){throw 'Missing companion payload.'}
    $body=$lines[($idx+1)..($lines.Length-1)] -join [Environment]::NewLine
    $tokens=$null;$errors=$null;$ast=[Management.Automation.Language.Parser]::ParseInput($body,[ref]$tokens,[ref]$errors)
    if($errors.Count){throw 'Generated payload did not parse.'}
    $assignment=$ast.Find({param($n) $n -is [Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -ceq '$encodedReview'},$true)
    if(-not $assignment){throw 'Missing embedded review data.'}
    $json=$assignment.Right.Extent.Text.Trim("'")|ConvertFrom-Json
    if($json.activationAuthorized -isnot [bool] -or $json.activationAuthorized -or $json.scope -cne 'CafeHomeIndependentDeliveryReviewOnly' -or @($json.sourceLeaves).Count -ne 7){throw 'Generated data is not a closed disarmed review.'}
    foreach($leaf in $json.sourceLeaves){
        $tree=@(git --no-replace-objects -C $repo ls-tree $sha -- $leaf.name)
        if($LASTEXITCODE -or $tree.Count -ne 1 -or $tree[0] -cnotmatch '\A100(?:644|755) blob ([a-f0-9]{40})\t'){throw 'Expected committed fixture leaf.'}
        $expectedOid=$Matches[1]
        $bytes=[Convert]::FromBase64String($leaf.base64)
        $header=[Text.Encoding]::ASCII.GetBytes(('blob '+$bytes.Length.ToString([Globalization.CultureInfo]::InvariantCulture)+[char]0))
        $hash=[Security.Cryptography.SHA1]::Create()
        try{$actualOid=[BitConverter]::ToString($hash.ComputeHash([byte[]]($header+$bytes))).Replace('-','').ToLowerInvariant()}finally{$hash.Dispose()}
        if($actualOid -cne $expectedOid){throw 'Generated embedded source does not match exact ordinary blob OID.'}
    }
    $prev=[Environment]::GetEnvironmentVariable('GIT_DIR','Process')
    try{
        [Environment]::SetEnvironmentVariable('GIT_DIR',(Join-Path $dir 'fake-git-dir'),'Process')
        Reject {& $builder @params} 'redirected reviewer Git environment'
    }finally{[Environment]::SetEnvironmentVariable('GIT_DIR',$prev,'Process')}
    $functions=@($ast.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst]},$true)|Where-Object Name -ceq 'Invoke-CafeHomeEnrollmentReviewCompanion')
    if($functions.Count -ne 1){throw 'Missing reviewed payload function.'}
    # Evaluate only the builder-generated function under controlled fixture
    # conditions, not a downloaded archive or the CMD launch entry.
    $reviewFunction=[scriptblock]::Create($functions[0].Extent.Text)
    . $reviewFunction
    $broken=@($json.sourceLeaves|Select-Object -First 6)
    Reject {Invoke-CafeHomeEnrollmentReviewCompanion $plan $json.pins $broken $dir} 'incomplete embedded reviewer closure'
    $bad=$json.sourceLeaves[0];$original=$bad.sha256;$bad.sha256=('f'*64)
    Reject {Invoke-CafeHomeEnrollmentReviewCompanion $plan $json.pins $json.sourceLeaves $dir} 'changed embedded reviewer leaf'
    $bad.sha256=$original
    Reject {Invoke-CafeHomeEnrollmentReviewCompanion $plan $json.pins $json.sourceLeaves $dir} 'missing trusted verifier or delivery files'
    # Also exercise the real generated CMD entry in a fresh native PowerShell
    # process without any delivery assets. It must fail before any action and
    # return a bounded generic review error, not display an install prompt.
    $info=[Diagnostics.ProcessStartInfo]::new((Join-Path $env:WINDIR 'System32\cmd.exe'),('/d /c ""'+$companion+'""'))
    $info.UseShellExecute=$false;$info.CreateNoWindow=$true
    $info.RedirectStandardOutput=$true;$info.RedirectStandardError=$true
    $process=[Diagnostics.Process]::Start($info)
    try{
        $out=$process.StandardOutput.ReadToEndAsync();$err=$process.StandardError.ReadToEndAsync()
        if(-not $process.WaitForExit(30000) -or -not $out.Wait(1000) -or -not $err.Wait(1000)){throw 'Review companion did not terminate.'}
        if($process.ExitCode -eq 0 -or $out.Result -notmatch 'cannot install or activate'){throw 'Generated companion did not fail closed.'}
    }finally{
        if(-not $process.HasExited){$process.Kill();$null=$process.WaitForExit(3000)}
        $process.Dispose()
    }
    $wrong=$params.Clone();$wrong.ApprovedReviewerSourceSha=('0'*40)
    Reject {& $builder @wrong} 'wrong reviewed source SHA'
    $wrong=$params.Clone();$wrong.ApprovedPlan=$plan.Clone();$wrong.ApprovedPlan.minimumRuntimeVersion=$plan.runtimeVersion
    Reject {& $builder @wrong} 'equal runtime floor'
    Reject {& $builder @params} 'overwrite existing companion'

    Add-Type -AssemblyName System.Windows.Forms
    $consent=Import-Module (Join-Path $PSScriptRoot 'CafeHomeFirstEnrollmentConsent.psm1') -PassThru -DisableNameChecking
    foreach($value in @([Windows.Forms.DialogResult]::No,[Windows.Forms.DialogResult]::None,[Windows.Forms.DialogResult]::Cancel,'Yes',$true)){
        $decision=& $consent {param($v) Convert-CafeHomeFirstSwitchDecision $v} $value
        if($decision.ExplicitConsent -or $decision.AllowAutomaticHomeUpdates){throw 'A non-Yes native decision authorized the setup.'}
    }
    $decision=& $consent {Convert-CafeHomeFirstSwitchDecision ([Windows.Forms.DialogResult]::Yes)}
    if(-not $decision.ExplicitConsent -or -not $decision.AllowAutomaticHomeUpdates){throw 'Exact native Yes did not enable the described preference.'}
    $blocked=Request-CafeHomeFirstSwitchConsent -PairedOwnerSid 'S-1-5-21-1-2-3-1001' -RecheckEligibility {throw 'wrong owner reached gate'}
    if($blocked.ExplicitConsent -or $blocked.AllowAutomaticHomeUpdates){throw 'Wrong owner granted setup consent.'}
    $consentScript=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'CafeHomeFirstEnrollmentConsent.psm1'))
    if($consentScript -notmatch '\[Windows.Forms.MessageBoxDefaultButton\]::Button2'){throw 'Local confirmation is not default-No.'}
    'PASS: closed independent Home review companion, malformed inputs refused, default-No typed consent contract. No setup or activation attempted.'
}finally{
    if([IO.Directory]::Exists($dir) -and [IO.Path]::GetDirectoryName($dir) -ieq $base -and [IO.Path]::GetFileName($dir) -cmatch '\ACafeHomeFirstReviewCompanionFixture-[a-f0-9]{32}\z' -and ([IO.File]::GetAttributes($dir)-band [IO.FileAttributes]::ReparsePoint) -eq 0){
        [IO.File]::Delete($companion)
        [IO.Directory]::Delete($dir,$false)
    }
}
