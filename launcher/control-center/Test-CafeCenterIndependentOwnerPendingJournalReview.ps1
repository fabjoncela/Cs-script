#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$p=Join-Path $PSScriptRoot 'CafeCenterIndependentOwnerPendingJournalReview.psm1'
$m=Import-Module $p -PassThru -DisableNameChecking
try{
    if($m.ExportedFunctions.Count -or $m.ExportedCmdlets.Count){throw 'Unexpected operational recovery entry.'}
    # Only the codec is invoked. All data/scope/entropy are explicitly inert
    # fixture-only, never the historical wrapper, production mode or owner.
    & $m {
        Add-Type -AssemblyName System.Security
        $utf=[Text.UTF8Encoding]::new($false,$true);$fixture=[guid]::NewGuid().ToString('N')
        $je=$utf.GetBytes('PendingReaderFixtureOnly-Journal-v1|'+$fixture)
        $se=$utf.GetBytes('PendingReaderFixtureOnly-Selection-v1|'+$fixture)
        $scope=[ordered]@{schema=1;scope='PendingReaderFixtureOnly';owner='NotAnOwnerReceipt';mode='FixtureOnly';consent='NoOwnerConsent'
            producerSource=('1'*64);binding=('2'*64);pair=('3'*64);controller=('4'*64);capabilityDigest=('5'*64)
            routeSnapshotSha256=('6'*64);shortcut=('7'*64);companion=('8'*64);priorProof=('9'*64);independentProof=('a'*64)}
        $selection=[ordered]@{scope='PendingReaderSelectionFixtureOnly';nested=[ordered]@{marker='Not authority';pending=$null}}
        function Seal([string]$Text,[byte[]]$Entropy){return ,[Security.Cryptography.ProtectedData]::Protect($utf.GetBytes($Text),$Entropy,[Security.Cryptography.DataProtectionScope]::CurrentUser)}
        $selectionBytes=Seal (ConvertTo-Json $selection -Compress -Depth 10) $se
        $now=[DateTime]::UtcNow.Ticks
        function New-Fixture {
            [ordered]@{schema=1;scope=$scope.scope;owner=$scope.owner;mode=$scope.mode;transaction=$fixture;consent=$scope.consent;consentUtcTicks=($now-[TimeSpan]::FromDays(1).Ticks)
                producerSource=$scope.producerSource;binding=$scope.binding;pair=$scope.pair;controller=$scope.controller;capabilityDigest=$scope.capabilityDigest
                routeSnapshotSha256=$scope.routeSnapshotSha256;shortcut=$scope.shortcut;companion=$scope.companion;priorProof=$scope.priorProof;independentProof=$scope.independentProof
                selectionSha256=(Get-CafePendingRecoveryDigest $selectionBytes);sealedSelection=[Convert]::ToBase64String($selectionBytes)}
        }
        function Reject([byte[]]$Bytes,[byte[]]$JournalEntropy=$je,[byte[]]$SelectionEntropy=$se,$Stable=$scope,$ExpectedSelection=$selection){
            $refused=$false
            try{$null=Read-CafePendingRecoveryExactCodec $Bytes $JournalEntropy $SelectionEntropy $Stable $ExpectedSelection $now}catch{$refused=$true}
            if(-not $refused){throw ('Changed fixture unexpectedly accepted at caller line '+(Get-PSCallStack)[1].ScriptLineNumber)}
        }
        $row=New-Fixture;$raw=ConvertTo-Json $row -Compress -Depth 10;$bytes=Seal $raw $je
        $folder=Join-Path ([IO.Path]::GetTempPath()) ('CenterPendingReaderFixture-'+$fixture)
        if(Test-Path -LiteralPath $folder){throw 'Fixture folder collision.'}
        $null=[IO.Directory]::CreateDirectory($folder)
        $file=Join-Path $folder 'fixture-only.sealed';$held=$null
        try{
            $writer=[IO.FileStream]::new($file,'CreateNew','Write','None')
            try{$writer.Write($bytes,0,$bytes.Length);$writer.Flush($true)}finally{$writer.Dispose()}
            # New read-only handle after durable close; actual persisted bytes,
            # not serialized expected ciphertext handed to a recovery function.
            $held=[IO.FileStream]::new($file,'Open','Read','Read')
            $read=Read-CafePendingRecoveryHeldBytes $held
            $r=Read-CafePendingRecoveryExactCodec $read $je $se $scope $selection $now
            if($r.Status -cne 'PendingJournalExactReviewOnly' -or $r.CanFinalize -ne $false -or $r.ProductionActivation -ne $false -or
               $r.SelectionSha256 -cne $row.selectionSha256 -or $r.JournalSha256 -cne (Get-CafePendingRecoveryDigest $bytes) -or @($r.PSObject.Properties).Count -ne 5){throw 'Exact persisted fixture review invalid.'}
            $held.Dispose();$held=$null
            $held=[IO.FileStream]::new($file,'Open','Read','Read')
            $r2=Read-CafePendingRecoveryExactCodec (Read-CafePendingRecoveryHeldBytes $held) $je $se $scope $selection $now
            if((ConvertTo-Json $r -Compress) -cne (ConvertTo-Json $r2 -Compress)){throw 'Reopen did not preserve exact inspection.'}
            Reject $bytes $utf.GetBytes('wrong-journal')
            Reject $bytes $je $utf.GetBytes('wrong-selection')
            foreach($key in @('owner','mode','binding','pair','controller','capabilityDigest','routeSnapshotSha256','shortcut','companion','priorProof','independentProof','producerSource')){
                $bad=New-Fixture;$bad[$key]='b'*64;Reject (Seal (ConvertTo-Json $bad -Compress -Depth 10) $je)
            }
            $bad=New-Fixture;$bad.consentUtcTicks=$now+1;Reject (Seal (ConvertTo-Json $bad -Compress -Depth 10) $je)
            $bad=New-Fixture;$bad.sealedSelection=$(if($bad.sealedSelection[0] -ceq 'A'){'B'}else{'A'})+$bad.sealedSelection.Substring(1);Reject (Seal (ConvertTo-Json $bad -Compress -Depth 10) $je)
            $bad=New-Fixture;$bad.selectionSha256='b'*64;Reject (Seal (ConvertTo-Json $bad -Compress -Depth 10) $je)
            $bad=New-Fixture;$bad.Add('CanFinalize',$true);Reject (Seal (ConvertTo-Json $bad -Compress -Depth 10) $je)
            Reject (Seal ($raw.Insert(1,'"schema":1,')) $je)
            Reject (Seal ($raw.Replace('"scope"','"Scope"')) $je)
            # Valid nested DPAPI with recomputed hash but foreign selection
            # scope remains rejected. Old consent never supplies authority.
            $foreign=Seal '{"scope":"ForeignFixture"}' $se
            $bad=New-Fixture;$bad.sealedSelection=[Convert]::ToBase64String($foreign);$bad.selectionSha256=Get-CafePendingRecoveryDigest $foreign
            Reject (Seal (ConvertTo-Json $bad -Compress -Depth 10) $je)
            $badStable=[ordered]@{};foreach($key in $scope.Keys){$badStable[$key]=$scope[$key]};$badStable.binding='c'*64;Reject $bytes $je $se $badStable
            $badSelection=[ordered]@{scope='ForeignFixture'};Reject $bytes $je $se $scope $badSelection
            $tampered=[byte[]]$bytes.Clone();$tampered[$tampered.Length-1]=$tampered[$tampered.Length-1] -bxor 1;Reject $tampered
            Reject ([byte[]]::new(131073))
        }finally{
            if($held){$held.Dispose()}
            if([IO.File]::Exists($file) -and (Get-FileHash -LiteralPath $file).Hash.ToLowerInvariant() -ceq (Get-CafePendingRecoveryDigest $bytes)){[IO.File]::Delete($file)}
            if([IO.Directory]::Exists($folder) -and -not @([IO.Directory]::EnumerateFileSystemEntries($folder)).Count){[IO.Directory]::Delete($folder)}
        }
    }
}finally{Remove-Module $m}
$body=[IO.File]::ReadAllText($p)
if($body -match '\[IO\.File\]::(?:Delete|Replace|Move|Write)' -or $body -match '(?im)^\s*(New-Item|Remove-Item|Set-Content|Start-Process|Start-ScheduledTask)\b' -or $body -match 'ProductionActivation\s*=\s*\$true|CanFinalize\s*=\s*\$true'){throw 'Pending read review gained an operational action.'}
'PASS: exact durable fixture-only DPAPI journal reopened, nested selection digest/entropy/canonical scope checked, changed authorities rejected; no production owner record, write, native action or finalization.'
