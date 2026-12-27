#Requires -Version 5.1
# DISARMED review only. No exports or production route.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)

function Get-ReviewDigest([byte[]]$Bytes){
    $sha=[Security.Cryptography.SHA256]::Create()
    try{return ([BitConverter]::ToString($sha.ComputeHash($Bytes))).Replace('-','').ToLowerInvariant()}
    finally{$sha.Dispose()}
}
# This module has *only* a trusted disposable fixture seam. It does
# not attest an arbitrary production/native activity handle.
$script:FixtureRoot=$null
$script:FixtureFence=$null
function Assert-ReviewFixturePath([string]$Root){
    $temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
    if([IO.Path]::GetFullPath($Root) -cne $Root -or
       [IO.Path]::GetDirectoryName($Root) -ine $temp -or
       [IO.Path]::GetFileName($Root) -cnotmatch '\ACafeHomeBootNonceReview-[a-f0-9]{32}\z'){throw 'Not the bounded fixture root.'}
    $d=[IO.DirectoryInfo]::new($Root)
    while($null -ne $d){
        $attributes=[IO.File]::GetAttributes($d.FullName)
        if(($attributes -band [IO.FileAttributes]::Directory) -eq 0 -or
           ($attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'Invalid fixture directory chain.'}
        $d=$d.Parent
    }
}
function New-ReviewFixtureFence {
    if($null -ne $script:FixtureFence){throw 'Fixture already created; no second lease.'}
    $r=Join-Path ([IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')) ('CafeHomeBootNonceReview-'+[guid]::NewGuid().ToString('N'))
    if([IO.Directory]::Exists($r) -or [IO.File]::Exists($r)){throw 'Fixture already exists.'}
    $null=[IO.Directory]::CreateDirectory($r)
    Assert-ReviewFixturePath $r
    $f=[IO.FileStream]::new((Join-Path $r 'activity.lock'),'CreateNew','ReadWrite','None')
    # Exclusive create-only open denies ordinary rename/delete while held.
    # The fixture does not accept any external handle or claim a link proof.
    $script:FixtureRoot=$r
    $script:FixtureFence=$f
    [pscustomobject]@{Root=$r;Fence=$f}
}
function Assert-ReviewFence([string]$Root,[IO.FileStream]$Fence) {
    if($null -eq $script:FixtureFence -or $Root -cne $script:FixtureRoot -or
       -not [object]::ReferenceEquals($Fence,$script:FixtureFence)){throw 'Not the exact privately created fixture lease.'}
    Assert-ReviewFixturePath $Root
    $p=Join-Path $Root 'activity.lock'
    if(-not $Fence.CanWrite -or $Fence.SafeFileHandle.IsClosed -or $Fence.Name -ine $p){throw 'Invalid fixture lease.'}
    $attributes=[IO.File]::GetAttributes($p)
    if(($attributes -band ([IO.FileAttributes]::Directory -bor [IO.FileAttributes]::ReparsePoint)) -ne 0){throw 'Not a regular fixture lock file.'}
    try{
        $other=[IO.FileStream]::new($p,'Open','Read','ReadWrite')
        $other.Dispose()
        throw 'Fixture lease not exclusive.'
    }catch [IO.IOException]{if(($_.Exception.HResult -band 65535) -ne 32){throw}}
}
function ConvertTo-ReviewSchema4([Collections.IDictionary]$Legacy,[string]$Owner,[string]$Controller,[string]$Nonce){
    # This helper may only receive an already independently validated legacy
    # canonical record and nonce from the future committed-boot authority.
    # It does not verify that authority or create a nonce.
    $fields=@('schema','owner','controller','version','legacy','minimumVersion','source','verifierPath','rootPath','verifier','root')
    if($Legacy.schema -isnot [int] -or $Legacy.schema -notin @(2,3)){throw 'Unsupported base receipt schema.'}
    if($Legacy.schema -eq 3){$fields+= 'autoUpdates'}
    if($Legacy.Count -ne $fields.Count){throw 'Unknown base receipt fields.'}
    foreach($f in $fields){if($f -cnotin @($Legacy.Keys)){throw 'Missing base receipt field.'}}
    if($Owner -cnotmatch '\AS-1-5-21-(?:[0-9]+-){3}[0-9]+\z' -or $Legacy.owner -isnot [string] -or $Legacy.owner -cne $Owner -or
       $Controller -cnotmatch '\A[a-f0-9]{64}\z' -or $Legacy.controller -isnot [string] -or $Legacy.controller -cne $Controller -or
       $Nonce -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Invalid committed owner/controller/nonce shape.'}
    foreach($f in @('legacy','verifier','root')){
        if($Legacy[$f] -isnot [string] -or $Legacy[$f] -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Invalid committed trust digest.'}
    }
    if($Legacy.source -isnot [string] -or $Legacy.source -cnotmatch '\A[a-f0-9]{40}\z'){throw 'Invalid committed release source.'}
    foreach($f in @('version','minimumVersion','verifierPath','rootPath')){
        if($Legacy[$f] -isnot [string] -or [string]::IsNullOrEmpty($Legacy[$f])){throw 'Invalid committed base field.'}
    }
    if($Legacy.schema -eq 3 -and ($Legacy.autoUpdates -isnot [bool] -or -not $Legacy.autoUpdates)){throw 'Invalid auto-update consent.'}
    $record=[ordered]@{}
    foreach($f in $fields){$record[$f]=$Legacy[$f]}
    $record.schema=4
    $record.acceptanceNonce=$Nonce
    return $record
}
function Protect-ReviewRecord([string]$Root,[Collections.IDictionary]$Record){
    Add-Type -AssemblyName System.Security
    $clear=$script:Utf8.GetBytes((ConvertTo-Json -InputObject $Record -Compress))
    $entropy=$script:Utf8.GetBytes('CafeGithubHomeBoot-v1|'+$Root.ToUpperInvariant())
    try{return ,([Security.Cryptography.ProtectedData]::Protect($clear,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser))}
    finally{[Array]::Clear($clear,0,$clear.Length)}
}
function New-ReviewSealedBootReceipt([string]$Root,[IO.FileStream]$Fence,[Collections.IDictionary]$Legacy,[string]$Owner,[string]$Controller,[string]$Nonce){
    Assert-ReviewFence $Root $Fence
    # Writer returns bytes only. The actual create-only commit and independent
    # monotonic anchor publication cannot be implemented by this helper.
    $record=ConvertTo-ReviewSchema4 $Legacy $Owner $Controller $Nonce
    return ,(Protect-ReviewRecord $Root $record)
}
function Read-ReviewSealedBootReceipt([string]$Root,[IO.FileStream]$Fence,[byte[]]$Bytes,[Collections.IDictionary]$Legacy,[string]$Owner,[string]$Controller,[string]$Nonce,[string]$IndependentCommittedBootSha256){
    Assert-ReviewFence $Root $Fence
    # The expected digest MUST come from a distinct independently committed
    # authority, never the receipt, matching DPAPI local anchor or local hash.
    if($IndependentCommittedBootSha256 -cnotmatch '\A[a-f0-9]{64}\z' -or $Bytes.Length -gt 12KB -or
       (Get-ReviewDigest $Bytes) -cne $IndependentCommittedBootSha256){throw 'Wrong independently committed boot receipt.'}
    $canonical=ConvertTo-ReviewSchema4 $Legacy $Owner $Controller $Nonce
    Add-Type -AssemblyName System.Security
    $entropy=$script:Utf8.GetBytes('CafeGithubHomeBoot-v1|'+$Root.ToUpperInvariant())
    $clear=[Security.Cryptography.ProtectedData]::Unprotect($Bytes,$entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)
    try{
       if($script:Utf8.GetString($clear) -cne (ConvertTo-Json -InputObject $canonical -Compress)){throw 'Wrong canonical committed schema4 receipt.'}
       return $canonical
    }finally{[Array]::Clear($clear,0,$clear.Length)}
}
Export-ModuleMember -Function @()
