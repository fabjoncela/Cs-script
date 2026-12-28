#Requires -Version 5.1
# Pure argument construction, not an installer or admission proof.
function New-CafeCenterHolderEntryArgumentsReview([string]$Path,[string]$Digest){
 if($Digest -cne '534687a1711c6c6c5c42b709f03d1b377e3c00bc771181746cf92543d0205875'){throw 'Exact reviewed holder digest required.'}
 New-CafeCenterHolderEntryArgumentsCoreReview $Path $Digest 26301
}
function New-CafeCenterLastVerifiedHolderEntryArgumentsReview([string]$Path,[string]$Digest){
 if($Digest -cne '981217abbd5a73ff688a1de8f3e91843ca56f43f986ef037e5e4eae35efabab1'){throw 'Exact reviewed last-verified holder digest required.'}
 New-CafeCenterHolderEntryArgumentsCoreReview $Path $Digest 29763
}
function New-CafeCenterHolderEntryArgumentsCoreReview([string]$Path,[string]$Digest,[int]$Length){
 $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
 $expected=Join-Path $local ('CafeLauncher\ControlCenter\StatusOnlyHolder\'+$Digest+'\CafeControlCenterStatusOnlyHolder.ps1')
 if($Path -ine $expected -or [IO.Path]::GetFullPath($Path) -ine $Path){throw 'Exact separately admitted holder path required.'}
 # Compact verifier executes exactly hashed bytes and passes their verified
 # file coordinates, unlike the canonical companion shortcut's no-arg call.
 $body='try{$ErrorActionPreference=''Stop'';$p=''ENTRY_PATH'';for($d=$p;$d;$d=[IO.Path]::GetDirectoryName($d)){if([IO.File]::GetAttributes($d)-band 1024){exit 3}};$f=[IO.File]::OpenRead($p);try{if($f.Length -ne ENTRY_LENGTH){exit 3};$b=[IO.File]::ReadAllBytes($p)}finally{$f.Dispose()};$s=[Security.Cryptography.SHA256]::Create();try{$h=[BitConverter]::ToString($s.ComputeHash($b)).Replace(''-'','''').ToLowerInvariant()}finally{$s.Dispose()};if($h -cne ''ENTRY_DIGEST''){exit 3};& ([scriptblock]::Create([Text.UTF8Encoding]::new($false,$true).GetString($b))) -VerifiedHolderEntryPath $p -VerifiedHolderDigest $h}catch{exit 3}'
 $body=$body.Replace('ENTRY_PATH',$Path.Replace("'","''")).Replace('ENTRY_DIGEST',$Digest).Replace('ENTRY_LENGTH',[string]$Length)
 return '-NoProfile -STA -WindowStyle Hidden -Command "'+$body+'"'
}
