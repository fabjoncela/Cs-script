#Requires -Version 5.1
# Source-only native disposable compatibility fixture. No live PC state.
[CmdletBinding()]
param([string]$Repository)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$commit='555e0cb0227683f16892f19279eb5c94f964e2f0'
$moduleLeaf='home-remote/managed/CafeManagedGitHubHomeSignIn.psm1'
$fixtureLeaf='home-remote/managed/Test-CafeManagedGitHubHomeSignIn.ps1'
$moduleBlob='331a30b1625606488f79c0cae28c0421ea4e7237'
$fixtureBlob='101463f2e24f31143578ab4bf16618b763c78859'
if(-not $Repository){$Repository=Split-Path -Parent $PSScriptRoot}
$repo=[IO.Path]::GetFullPath($Repository)
$base=[IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$scratch=Join-Path $base ('CafeDormantOldReaderFixture-'+[guid]::NewGuid().ToString('N'))
$zip=Join-Path $scratch 'old-source.zip';$source=Join-Path $scratch 'old-source'
$encoding=[Text.UTF8Encoding]::new($false,$true)
if((git --no-replace-objects -C $repo rev-parse ($commit+':'+$moduleLeaf)).Trim() -cne $moduleBlob -or
   (git --no-replace-objects -C $repo rev-parse ($commit+':'+$fixtureLeaf)).Trim() -cne $fixtureBlob){throw 'Exact old source not available; no fixture ran.'}
[void][IO.Directory]::CreateDirectory($scratch)
try{
    # Only exact tracked historical commit, not ambient working-tree scripts.
    git --no-replace-objects -C $repo archive --format=zip "--output=$zip" $commit
    if($LASTEXITCODE -ne 0){throw 'Exact old source archive failed.'}
    Expand-Archive -LiteralPath $zip -DestinationPath $source
    $module=Join-Path $source $moduleLeaf;$fixture=Join-Path $source $fixtureLeaf
    # git archive may apply Windows EOL conversion. Accept only strict UTF-8
    # canonical LF bytes matching the fixed historical Git blobs, no filters.
    foreach($item in @(@($module,$moduleBlob),@($fixture,$fixtureBlob))){
        $raw=$encoding.GetString([IO.File]::ReadAllBytes($item[0]))
        $canonical=$raw.Replace([string][char]13+[char]10,[string][char]10)
        [IO.File]::WriteAllText($item[0],$canonical,$encoding)
        if((git --no-replace-objects -C $repo hash-object --no-filters $item[0]).Trim() -cne $item[1]){throw 'Extracted exact source mismatch.'}
    }
    $text=[IO.File]::ReadAllText($fixture,$encoding)
    $anchor=@'
                if((Restore-CafeControllerRebindFileSet $rebindContext {$true} $oldRow.after $installed) -cne 'PreviousControllerRestored'){
                    throw 'Staged v2 did not restore.'
                }
'@
    $anchor=$anchor.Replace([string][char]13+[char]10,[string][char]10)
    if(([regex]::Matches($text,[regex]::Escape($anchor))).Count -ne 1){throw 'Historical fixture insertion site differs.'}
    $inert=@'
                # Test-only additional paths: inert, not actual receipts or migration.
                $dormantRoot=Join-Path $folder 'HomeStarter';$dormantSlots=Join-Path $dormantRoot 'slots'
                $dormantSlot=Join-Path $dormantSlots '2026.12.23.3'
                $pending=Join-Path $dormantRoot 'starter-first-pending.v1'
                $accepted=Join-Path $dormantSlot 'starter-accepted.v1'
                $sixJournal=Join-Path $folder 'github-home-starter-controller-migration.fixture'
                $foreignMarker=Join-Path $folder 'github-home-handoff.pending'
                if(@(@($dormantRoot,$sixJournal,$foreignMarker)|Where-Object {Test-Path -LiteralPath $_}).Count){throw 'Unexpected pre-existing disposable fixture path.'}
                [void][IO.Directory]::CreateDirectory($dormantSlot)
                [IO.File]::WriteAllText($pending,'inert pending receipt')
                [IO.File]::WriteAllText($accepted,'inert accepted receipt')
                [IO.File]::WriteAllText($sixJournal,'inert six-target journal')
                [IO.File]::WriteAllText($foreignMarker,('starter-dormant-controller-rebind:'+('a'*32)))
                $watch=@($targets)+@($pending,$accepted,$sixJournal,$foreignMarker,$v2,$v1)
                $beforeForeign=@(foreach($path in $watch){(Get-FileHash -LiteralPath $path).Hash})
                $originalV2=[IO.File]::ReadAllBytes($v2)
                try{
                    # Actual old Restore sees a valid pending v2 journal but
                    # different future marker; never restore four of six.
                    if((Restore-CafeControllerRebindFileSet $rebindContext {$true} $oldRow.after $installed) -cne 'RecoveryRequired'){throw 'Old Restore accepted distinct migration marker.'}
                    $afterForeign=@(foreach($path in $watch){(Get-FileHash -LiteralPath $path).Hash})
                    if(($afterForeign -join ',') -cne ($beforeForeign -join ',')){throw 'Old Restore changed migration marker/journal/targets.'}
                    # A disposable protected v2-shaped record with six entries
                    # must not be interpreted as a four-file restore either.
                    $fakeSix=Read-CafeControllerRebindRecovery $rebindContext $v2
                    $fakeSix.items=@($fakeSix.items)+@($fakeSix.items[0],$fakeSix.items[1])
                    [IO.File]::WriteAllBytes($v2,(Protect-CafeControllerRebindRecovery $rebindContext $fakeSix))
                    [IO.File]::WriteAllText($foreignMarker,('controller-rebind:'+$fakeSix.id))
                    $beforeSix=@(foreach($path in $watch){(Get-FileHash -LiteralPath $path).Hash})
                    if((Restore-CafeControllerRebindFileSet $rebindContext {$true} $oldRow.after $installed) -cne 'RecoveryRequired'){throw 'Old Restore accepted six-item v2-shaped fixture.'}
                    $afterSix=@(foreach($path in $watch){(Get-FileHash -LiteralPath $path).Hash})
                    if(($afterSix -join ',') -cne ($beforeSix -join ',')){throw 'Old Restore changed six-item incompatible fixture.'}
                }finally{
                    # Only reset fixture-owned bytes; original historical test
                    # proceeds with genuine four-target restore afterward.
                    [IO.File]::WriteAllBytes($v2,$originalV2)
                    foreach($path in @($foreignMarker,$sixJournal,$pending,$accepted)){[IO.File]::Delete($path)}
                    [IO.Directory]::Delete($dormantSlot,$false)
                    [IO.Directory]::Delete($dormantSlots,$false)
                    [IO.Directory]::Delete($dormantRoot,$false)
                }
                'PASS: exact old native Restore refused distinct dormant migration marker and wrong six-item journal; all six inert targets, marker and old journal untouched.'
'@
    $text=$text.Replace($anchor,$inert+[Environment]::NewLine+$anchor)
    [IO.File]::WriteAllText($fixture,$text,$encoding)
    $native=Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
    if(-not [IO.File]::Exists($native)){throw 'Native Windows PowerShell 5.1 is required.'}
    & $native -NoProfile -NonInteractive -STA -File $fixture
    if($LASTEXITCODE -ne 0){throw 'Exact old-controller compatibility fixture failed.'}
}finally{
    # Only the unique disposable archive tree created above; never live Home.
    $resolved=[IO.Path]::GetFullPath($scratch)
    if($resolved -ine $scratch -or [IO.Path]::GetDirectoryName($resolved) -ine $base.TrimEnd([IO.Path]::DirectorySeparatorChar) -or
       [IO.Path]::GetFileName($resolved) -cnotmatch '\ACafeDormantOldReaderFixture-[a-f0-9]{32}\z'){throw 'Refusing unexpected fixture cleanup path.'}
    if(Test-Path -LiteralPath $resolved){Remove-Item -LiteralPath $resolved -Recurse -Force}
}
