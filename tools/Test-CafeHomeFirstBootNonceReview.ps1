#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$review=Import-Module (Join-Path $PSScriptRoot 'CafeHomeFirstBootNonceReview.psm1') -Force -PassThru
if($review.ExportedFunctions.Count -ne 0){throw 'Unexpected live authority export.'}
$lease=& $review { New-ReviewFixtureFence }
$root=$lease.Root
$fence=$lease.Fence
try {
  & $review {
    param($r,$f)
    function Reject([scriptblock]$action,[string]$label){
      $failed=$false
      try{$null=& $action}catch{$failed=$true}
      if(-not $failed){throw "Unexpected acceptance: $label"}
    }
    $owner='S-1-5-21-1-2-3-1001';$controller='a'*64;$nonce='1'*64;$newNonce='2'*64
    $legacy=[ordered]@{schema=2;owner=$owner;controller=$controller;version='2026.12.26.6';legacy=('b'*64);minimumVersion='2026.12.26.6';source=('c'*40);verifierPath='fixture-gh.exe';rootPath='fixture-root.jsonl';verifier=('d'*64);root=('e'*64)}
    foreach($schema in @(2,3)){
      $base=[ordered]@{};foreach($key in $legacy.Keys){$base[$key]=$legacy[$key]}
      $base.schema=$schema
      if($schema -eq 3){$base.autoUpdates=$true}
      $original=ConvertTo-Json $base -Compress
      $sealed=New-ReviewSealedBootReceipt $r $f $base $owner $controller $nonce
      # Synthetic expected values model *externally supplied* commitments only
      # for this disposable negative fixture; never a trust issuer.
      $digest=Get-ReviewDigest $sealed
      $actual=Read-ReviewSealedBootReceipt $r $f $sealed $base $owner $controller $nonce $digest
      if($actual.schema -ne 4 -or $actual.acceptanceNonce -cne $nonce -or
         $actual.Contains('autoUpdates') -ne ($schema -eq 3) -or (ConvertTo-Json $base -Compress) -cne $original){throw 'Consent/base record changed.'}
      if($schema -eq 3 -and $actual.autoUpdates -ne $true){throw 'Lost existing consent.'}
      $next=New-ReviewSealedBootReceipt $r $f $base $owner $controller $newNonce
      $nextDigest=Get-ReviewDigest $next
      $null=Read-ReviewSealedBootReceipt $r $f $next $base $owner $controller $newNonce $nextDigest
      Reject {Read-ReviewSealedBootReceipt $r $f $sealed $base $owner $controller $newNonce $nextDigest} 'old committed receipt replay'
      Reject {Read-ReviewSealedBootReceipt $r $f $sealed $base $owner $controller $newNonce $digest} 'stale nonce with digest'
      Reject {Read-ReviewSealedBootReceipt $r $f $sealed $base $owner $controller $nonce ''} 'missing independent commitment'
      Reject {Read-ReviewSealedBootReceipt $r $f $sealed $base 'S-1-5-21-1-2-3-1002' $controller $nonce $digest} 'wrong owner'
      Reject {Read-ReviewSealedBootReceipt $r $f $sealed $base $owner ('f'*64) $nonce $digest} 'wrong controller'
      $old=Protect-ReviewRecord $r $base
      Reject {Read-ReviewSealedBootReceipt $r $f $old $base $owner $controller $nonce (Get-ReviewDigest $old)} 'schema downgrade'
      $changed=[byte[]]$sealed.Clone();$changed[0]=$changed[0] -bxor 1
      Reject {Read-ReviewSealedBootReceipt $r $f $changed $base $owner $controller $nonce $digest} 'modified sealed bytes'
      $appended=[byte[]]($sealed+[byte]0)
      Reject {Read-ReviewSealedBootReceipt $r $f $appended $base $owner $controller $nonce $digest} 'appended outer byte'
      Reject {Read-ReviewSealedBootReceipt $r $f $sealed $base $owner $controller $nonce ('0'*64)} 'wrong independent commitment'
      $bad=[ordered]@{};foreach($key in $base.Keys){$bad[$key]=$base[$key]}
      $bad.extra='no'
      Reject {New-ReviewSealedBootReceipt $r $f $bad $owner $controller $nonce} 'unknown base field'
    }
    Reject {New-ReviewSealedBootReceipt ([IO.Path]::GetDirectoryName($r)) $f $legacy $owner $controller $nonce} 'wrong root'
    $otherPath=Join-Path $r 'other.lock'
    $renamedPath=Join-Path $r 'renamed.lock'
    $wrong=[IO.FileStream]::new($otherPath,'CreateNew','ReadWrite','ReadWrite,Delete')
    try{
      Reject {New-ReviewSealedBootReceipt $r $wrong $legacy $owner $controller $nonce} 'foreign shared handle'
      [IO.File]::Move($otherPath,$renamedPath)
      Reject {New-ReviewSealedBootReceipt $r $wrong $legacy $owner $controller $nonce} 'renamed foreign handle'
    }finally{$wrong.Dispose();[IO.File]::Delete($otherPath);[IO.File]::Delete($renamedPath)}
    Reject { [IO.File]::Move((Join-Path $r 'activity.lock'),(Join-Path $r 'moved.lock')) } 'rename own exclusive fixture lease'
    $f.Dispose()
    Reject {New-ReviewSealedBootReceipt $r $f $legacy $owner $controller $nonce} 'closed activity fence'
  } $root $fence
}finally{
  $fence.Dispose()
  [IO.File]::Delete((Join-Path $root 'activity.lock'))
  [IO.Directory]::Delete($root)
}
'Disarmed schema4 boot nonce/commitment shape fixtures passed.'
