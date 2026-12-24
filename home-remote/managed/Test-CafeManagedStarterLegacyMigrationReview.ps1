#Requires -Version 5.1
$ErrorActionPreference='Stop';Set-StrictMode -Version Latest
$module=Import-Module (Join-Path $PSScriptRoot 'CafeManagedStarterLegacyMigrationReview.psm1') -PassThru -DisableNameChecking
$base=Join-Path ([IO.Path]::GetTempPath()) ('CafeLegacyMigrationFixture-'+[guid]::NewGuid().ToString('N'))
$managed=Join-Path $base 'Managed';$remote=Join-Path $base 'HomeRemote';$legacy=Join-Path $remote 'StartBroker'
$null=[IO.Directory]::CreateDirectory($managed);$null=[IO.Directory]::CreateDirectory($remote)
$names=@('starter-publisher.xml','starter-settings.json','starter-settings.sig','starter-capability.json','starter-capability.sig')
$held=[Collections.Generic.List[IO.FileStream]]::new();$u=[Text.UTF8Encoding]::new($false)
function Eq($Actual,$Expected,[string]$Label){if($Actual -cne $Expected){throw "$Label expected $Expected, got $Actual"}}
try{
    $pairFile=Join-Path $remote 'Device.json';[IO.File]::WriteAllText($pairFile,'inert fixture pairing; no credential',$u)
    [IO.File]::WriteAllText((Join-Path $managed 'activity.lock'),'',$u)
    $pair=(Get-FileHash -LiteralPath $pairFile).Hash.ToLowerInvariant()
    $owner='S-1-5-21-100-200-300-1001';$controller='a'*64
    $context=& $module {param($m,$r,$o,$p,$c) Get-CafeStarterMigrationIdentity $m $r $o $p $c} $managed $remote $owner $pair $controller
    Eq (& $module {param($c) Get-CafeStarterMigrationEnrollmentGate $c} $context) 'NoLegacy' 'clean first enrollment'
    $null=[IO.Directory]::CreateDirectory($legacy)
    foreach($n in $names){$p=Join-Path $legacy $n;[IO.File]::WriteAllText($p,('inert verified fixture '+$n),$u);$held.Add([IO.FileStream]::new($p,'Open','Read','Read'))}
    Eq (& $module {param($c) Get-CafeStarterMigrationEnrollmentGate $c} $context) 'LegacyRemovalRequired' 'no Off marker'
    [IO.File]::WriteAllText((Join-Path $legacy 'StarterOff'),'Disabled locally.',$u)
    $exe=Join-Path $legacy 'CafeHomeStartBroker.exe';[IO.File]::WriteAllText($exe,'inert exe fixture',$u)
    Eq (& $module {param($c) Get-CafeStarterMigrationEnrollmentGate $c} $context) 'LegacyRemovalRequired' 'leftover executable'
    [IO.File]::Delete($exe)
    Eq (& $module {param($c) Get-CafeStarterMigrationEnrollmentGate $c} $context) 'HistoricalRetiredNeedsReview' 'Off and absence alone not approval'
    $authority=@{Historical=$true;Root=$legacy;Home=$remote;Owner=$owner;PairTag=$pair;Files=$held.ToArray()}
    $owns={$true};$inspect={param($a)'HistoricRemovedLocalOnly'}
    Eq (& $module {param($c,$a,$o,$i) New-CafeStarterMigrationReceipt $c $a $false $o $i} $context $authority $owns $inspect) 'NotAuthorized' 'decline'
    Eq (& $module {param($c,$a,$o) New-CafeStarterMigrationReceipt $c $a $true $o {param($a)'HistoricOffRemovalPending'}} $context $authority $owns) 'ReviewRequired' 'incomplete proof'
    if([IO.File]::Exists($context.File)){throw 'Decline or incomplete review wrote receipt.'}
    Eq (& $module {param($c,$a,$o,$i) New-CafeStarterMigrationReceipt $c $a $true $o $i} $context $authority $owns $inspect) 'ReviewedNotEnrolled' 'existing consent records review'
    Eq (& $module {param($c) Get-CafeStarterMigrationEnrollmentGate $c} $context) 'HistoricalRetiredReviewed' 'verified current receipt'
    Eq (& $module {param($c,$a,$o,$i) New-CafeStarterMigrationReceipt $c $a $true $o $i} $context $authority $owns $inspect) 'AlreadyReviewed' 'idempotent retry'
    $newController=& $module {param($m,$r,$o,$p) Get-CafeStarterMigrationIdentity $m $r $o $p ('b'*64)} $managed $remote $owner $pair
    Eq (& $module {param($c) Get-CafeStarterMigrationEnrollmentGate $c} $newController) 'HistoricalRetiredNeedsReview' 'old controller cannot authorize new one'
    $receiptHash=(Get-FileHash -LiteralPath $context.File).Hash
    Eq (& $module {param($c,$a,$o,$i) New-CafeStarterMigrationReceipt $c $a $true $o $i} $newController $authority $owns $inspect) 'ExistingReviewNeedsRecovery' 'unrecognized receipt not replaced'
    Eq (Get-FileHash -LiteralPath $context.File).Hash $receiptHash 'existing review receipt preserved'
    [IO.File]::WriteAllText($exe,'returned inert exe',$u)
    Eq (& $module {param($c) Get-CafeStarterMigrationEnrollmentGate $c} $context) 'LegacyRemovalRequired' 'later legacy executable blocks'
    [IO.File]::Delete($exe)
    foreach($h in $held){$h.Dispose()};$held.Clear()
    [IO.File]::WriteAllText((Join-Path $legacy 'starter-settings.json'),'changed fixture proof',$u)
    Eq (& $module {param($c) Get-CafeStarterMigrationEnrollmentGate $c} $context) 'HistoricalRetiredNeedsReview' 'changed proof blocked'
    [IO.File]::WriteAllText($pairFile,'different inert pairing',$u)
    Eq (& $module {param($c) Get-CafeStarterMigrationEnrollmentGate $c} $context) 'PairChanged' 'changed current pair blocked'
    if(-not [IO.File]::Exists($context.File) -or -not [IO.File]::Exists((Join-Path $legacy 'starter-settings.sig'))){throw 'Historical or receipt evidence unexpectedly deleted.'}
    'PASS: native DPAPI historical retirement review, decline, incomplete proof, legacy return, idempotence, controller/pair/proof drift, retained evidence; no enrollment or live operation.'
}finally{
    foreach($h in $held){$h.Dispose()}
    foreach($n in $names+@('StarterOff','CafeHomeStartBroker.exe')){[IO.File]::Delete((Join-Path $legacy $n))}
    foreach($n in @('activity.lock','home-starter-legacy-migration.v1')){[IO.File]::Delete((Join-Path $managed $n))}
    [IO.File]::Delete((Join-Path $remote 'Device.json'))
    foreach($p in @($legacy,$remote,$managed,$base)){if([IO.Directory]::Exists($p)){[IO.Directory]::Delete($p,$false)}}
    Remove-Module $module -Force
}
