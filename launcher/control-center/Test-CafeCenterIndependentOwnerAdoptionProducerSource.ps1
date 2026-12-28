#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$p=Join-Path $PSScriptRoot 'CafeControlCenterIndependentOwnerAdoptionProducer.psm1'
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile($p,[ref]$tokens,[ref]$errors)
if($errors.Count){throw 'Producer source failed to parse.'}
# Loading definitions only must not perform a preflight, prompt, write or
# export an operating command. Do not invoke the private producer on CI.
$m=Import-Module $p -PassThru -DisableNameChecking
try{if($m.ExportedFunctions.Count -ne 0 -or $m.ExportedCmdlets.Count -ne 0){throw 'Unexpected producer entry point.'}}
finally{Remove-Module $m}
$body=[IO.File]::ReadAllText($p)
foreach($required in @(
    'Test-CafeCenterIndependentReleaseProof',
    'Read-CenterVerifiedAsset Home',
    'Invoke-CafeAttestationVerifier',
    'Read-ExactBoundCapabilities',
    'Read-ExactHomeStatus',
    'Test-ProducerParked',
    'HomeSignIn ControllerResult VerifiedTrayClosed',
    'CafeCenterProducerDesktop]::IsOnlyActiveUnlocked',
    '[Windows.Forms.MessageBoxDefaultButton]::Button2',
    '$answer -isnot [Windows.Forms.DialogResult] -or $answer -ne [Windows.Forms.DialogResult]::Yes',
    'Open-CafeCenterBindingCommitHandoff',
    "'activity.lock'",
    "'install.lock'",
    "'desktop-session.lock'",
    '$consentClock.Elapsed.TotalSeconds -gt 30',
    'independent-enrollment.pending.v1',
    'CafeControlCenterIndependentSelection-v1|',
    'CafeControlCenterIndependentEnrollmentPending-v1|',
    'sealedSelection=[Convert]::ToBase64String($selectionBytes)',
    'ExplicitLocalSameByteStagingOnly',
    'OwnerSelectionStagedPendingIndependentFinalization',
    'ProductionActivation=$false',
    'Export-ModuleMember -Function @()'
)){
    if(-not $body.Contains($required)){throw 'Required private producer guard absent.'}
}
# Do not recreate the output artifact or production selection from a mock
# consent. Assert only source ordering and absence of any activation/finalize route.
$markers=@(
    '$answer=[Windows.Forms.MessageBox]::Show',
    'if($answer -isnot [Windows.Forms.DialogResult]',
    '$fresh=Read-ExactHomeStatus $entry',
    '$handoff=& $install',
    '$journalHeld=Write-CreateOnly $journalPath $journalBytes',
    '$priorHeld=Write-CreateOnly $anchorPath $priorBytes',
    '$independentHeld=Write-CreateOnly $independentPath $independentBytes',
    '$selectedHeld=Write-CreateOnly $selectionPath $selectionBytes',
    "Status='OwnerSelectionStagedPendingIndependentFinalization'"
)
$previous=-1
foreach($marker in $markers){
    $index=$body.IndexOf($marker,[StringComparison]::Ordinal)
    if($index -le $previous){throw 'Owner consent/held journal stage order changed.'}
    $previous=$index
}
if($body -match '\[IO\.File\]::(?:Delete|Replace|Move)\(' -or $body -match '(?im)^\s*Remove-Item\b' -or
   $body -match '(?im)^\s*(Start-ScheduledTask|Set-ScheduledTask|Register-ScheduledTask|Unregister-ScheduledTask|Set-ItemProperty)\b' -or
   $body -match 'ProductionActivation\s*=\s*\$true' -or $body -match '(?im)^\s*Export-ModuleMember\s+-Function\s+Invoke-'){
    throw 'Unexpected activation, overwrite, deletion or task operation.'
}
# Exercise only the exact byte/DPAPI codec helpers, never the producer
# operation, proof/owner logic, native prompt or actual path. Distinct fixture
# scope and entropy cannot be accepted by any production selection reader.
$names=@('DigestBytes','DigestHeld','Check-Hash','Read-HeldExactBytes','Protect-ExactJson','Assert-ProtectedRecord')
foreach($name in $names){
    $nodes=@($ast.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true))
    if($nodes.Count -ne 1){throw 'Unexpected exact byte-codec helper count.'}
    . ([scriptblock]::Create($nodes[0].Extent.Text))
}
$utf=[Text.UTF8Encoding]::new($false,$true)
$fixture=[ordered]@{scope='ProducerCodecFixtureOnly';data='isolated test; no owner authority'}
$entropy=$utf.GetBytes('CafeCenterProducerCodecFixture-v1|'+[guid]::NewGuid().ToString('N'))
$sealed=Protect-ExactJson $fixture $entropy
if($sealed -isnot [byte[]] -or $sealed.Length -lt 1){throw 'Protected fixture array invalid.'}
$file=Join-Path ([IO.Path]::GetFullPath([IO.Path]::GetTempPath())) ('CafeCenterProducerCodec-'+[guid]::NewGuid().ToString('N')+'.bin')
$held=$null
try{
    $writer=[IO.FileStream]::new($file,'CreateNew','Write','None')
    try{$writer.Write($sealed,0,$sealed.Length);$writer.Flush($true)}finally{$writer.Dispose()}
    $held=[IO.FileStream]::new($file,'Open','Read','Read')
    Assert-ProtectedRecord $held $sealed $entropy $fixture
    $rejected=$false
    try{Assert-ProtectedRecord $held $sealed $utf.GetBytes('WrongFixtureEntropy') $fixture}catch{$rejected=$true}
    if(-not $rejected){throw 'Different scope could read exact sealed fixture.'}
    $changed=[ordered]@{scope='ProducerCodecFixtureOnly';data='different'}
    $rejected=$false
    try{Assert-ProtectedRecord $held $sealed $entropy $changed}catch{$rejected=$true}
    if(-not $rejected){throw 'Changed canonical fixture accepted.'}
}finally{
    if($held){$held.Dispose()}
    if([IO.File]::Exists($file) -and (Get-FileHash -LiteralPath $file).Hash.ToLowerInvariant() -ceq (DigestBytes $sealed)){[IO.File]::Delete($file)}
}
'PASS: private producer has no public operation; typed consent, exact proof and pending journal order present; real isolated DPAPI codec rejected different entropy/record. No production or mock owner receipt created.'
