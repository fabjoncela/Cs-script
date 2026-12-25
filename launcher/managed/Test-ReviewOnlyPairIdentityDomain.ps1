# Inert review-only fixture. Never reads installed Device.json or writes receipts.
$ErrorActionPreference='Stop'
function Get-ReviewIdentity([string]$Root,[string]$Owner,$Model){
    $expected=@('origin','secret','launcher','allowed')
    $keys=@($Model.Keys)
    if($keys.Count -ne $expected.Count -or @($keys|Where-Object{$_ -cnotin $expected}).Count){throw 'Closed schema required'}
    foreach($k in @('origin','secret','launcher')){if($Model[$k] -isnot [string] -or [string]::IsNullOrWhiteSpace($Model[$k])){throw 'Invalid fixture shape'}}
    $actions=@($Model.allowed)
    if(@($actions|Where-Object{$_ -cnotin @('open-steam','check-steam')}).Count -or @($actions|Sort-Object -Unique).Count -ne $actions.Count){throw 'Invalid fixture action'}
    $stream=[IO.MemoryStream]::new(); $writer=[IO.BinaryWriter]::new($stream,[Text.UTF8Encoding]::new($false,$true),$true)
    try{foreach($value in @('CafePairIdentity-REVIEW-v1',$Root,$Owner,$Model.origin,$Model.secret,$Model.launcher)){$writer.Write([string]$value)};$writer.Flush();$sha=[Security.Cryptography.SHA256]::Create();try{[BitConverter]::ToString($sha.ComputeHash($stream.ToArray())).Replace('-','')}finally{$sha.Dispose()}}finally{$writer.Dispose();$stream.Dispose()}
}
function Get-ReviewConfigDigest($Model){$sha=[Security.Cryptography.SHA256]::Create();try{[BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes(($Model|ConvertTo-Json -Compress))))}finally{$sha.Dispose()}}
$r='C:\fixture\CafeLauncher';$o='S-1-5-21-100-200-300-1001'
$m=[ordered]@{origin='https://example.invalid.ts.net';secret='inert-protected-representation';launcher='C:\fixture\cafe.bat';allowed=@('open-steam')}
$old=Get-ReviewIdentity $r $o $m; $full=Get-ReviewConfigDigest $m
$m.allowed=@('open-steam','check-steam')
if((Get-ReviewIdentity $r $o $m) -cne $old -or (Get-ReviewConfigDigest $m) -ceq $full){throw 'Allowlist separation failed'}
foreach($k in @('origin','secret','launcher')){$before=$m[$k];$m[$k]+='changed';if((Get-ReviewIdentity $r $o $m) -ceq $old){throw 'Pair field collision'};$m[$k]=$before}
if((Get-ReviewIdentity ($r+'x') $o $m) -ceq $old -or (Get-ReviewIdentity $r ($o+'x') $m) -ceq $old){throw 'Pair owner/root collision'}
$m.allowed=@('unknown');try{$null=Get-ReviewIdentity $r $o $m;throw 'Unexpected acceptance'}catch{if($_.Exception.Message -eq 'Unexpected acceptance'){throw}}
$m.allowed=@('open-steam');$m.extra='invalid';try{$null=Get-ReviewIdentity $r $o $m;throw 'Unexpected acceptance'}catch{if($_.Exception.Message -eq 'Unexpected acceptance'){throw}}
'PASS: inert identity domain separation and closed model; no receipt, config or pairing mutation.'
