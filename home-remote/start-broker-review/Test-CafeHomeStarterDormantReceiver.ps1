#Requires -Version 5.1
param([string]$ExactLegacySourceForFixture)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$module=Import-Module (Join-Path $PSScriptRoot 'CafeHomeStarterDormantReceiver.psm1') -PassThru -DisableNameChecking
$start=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$id='CafeDormantReceiverFixture-'+[guid]::NewGuid().ToString('N')
$fixture=Join-Path $start $id
function Assert-True([bool]$v,[string]$m){if(-not $v){throw $m}}
$null=[IO.Directory]::CreateDirectory($fixture)
try{
    # The normal public entry refuses test mode before any profile or COM work.
    $prior=$env:CAFE_LAUNCHER_TEST_MODE
    try{
        $env:CAFE_LAUNCHER_TEST_MODE='1'
        $result=Install-CafeHomeStarterDormantPilot -SignedOfflinePackage 'not used' -NewOfflineVerificationDirectory 'not used' `
            -IndependentExecutableSha256 ('1'*64) -Version '2000.01.01.42' -ExpectedOwnerSid 'S-1-5-21-1-2-3-1001' `
            -ExpectedPairTag ('2'*64) -ApprovedLegacyActionSha256 ('3'*64) -ApprovedEntireTaskSnapshotSha256 ('4'*64) `
            -IndependentlyVerifiedPrivateServeOrigin 'https://fixture.tail-example.ts.net:9443' -ExplicitlyApprovedDormantInstall
        Assert-True ($result -ceq 'NotEligible') 'Native entry must not operate in test mode.'
    }finally{$env:CAFE_LAUNCHER_TEST_MODE=$prior}
    & $module {
        param($f,$review,$legacyFile,$assert)
        $owner='S-1-5-21-1-2-3-1001'
        $origin='https://fixture.tail-example.ts.net:9443'
        $version='2000.01.01.42'

        # Native Windows defaults without reading or registering a task. Build
        # an unregistered definition, remove only the exported level from the
        # synthetic XML, then ask Windows to parse the omitted-level definition.
        $service=New-Object -ComObject 'Schedule.Service'
        $service.Connect()
        $definition=$service.NewTask(0)
        $definition.Principal.UserId=$owner
        $definition.Principal.LogonType=3
        $definition.RegistrationInfo.URI='\CafeLauncherHomeRemote'
        $trigger=$definition.Triggers.Create(9)
        $trigger.UserId=$owner
        $action=$definition.Actions.Create(0)
        $exe=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
        $argsText='-NoProfile -STA -WindowStyle Hidden -EncodedCommand ZgA='
        $action.Path=$exe
        $action.Arguments=$argsText
        $policy=@{OwnerSid=$owner;LegacyArgumentsSha256=(Get-CafeDormantSha $script:Utf8.GetBytes($argsText));ControllerPath='';PowerShellPath=$exe}
        $sddl="O:$($owner)G:$($owner)D:(A;;FA;;;SY)(A;;FA;;;$owner)"
        $xmlExplicit=[string]$definition.XmlText
        $xmlMissing=$xmlExplicit -creplace '<RunLevel>LeastPrivilege</RunLevel>',''
        & $assert ($xmlMissing -cne $xmlExplicit -and $xmlMissing -cnotmatch 'RunLevel') 'Unregistered fixture must omit only RunLevel.'
        $nativeDefault=$service.NewTask(0)
        $nativeDefault.XmlText=$xmlMissing
        & $assert ($nativeDefault.Principal.RunLevel -is [int] -and $nativeDefault.Principal.RunLevel -eq 0) 'Native Windows omission did not resolve to integer LeastPrivilege.'
        $omitted=& $script:Routes {param($x,$s) ConvertTo-CafeRouteSnapshot $x $s} $xmlMissing $sddl
        $explicit=& $script:Routes {param($x,$s) ConvertTo-CafeRouteSnapshot $x $s} $xmlExplicit $sddl
        $accepted=Read-CafeDormantLegacyTaskView $omitted $policy $nativeDefault.Principal
        $explicitView=Read-CafeDormantLegacyTaskView $explicit $policy $definition.Principal
        & $assert ($accepted.Arguments -ceq $argsText -and $accepted.Snapshot -ceq $omitted -and $explicitView.Snapshot -ceq $explicit -and
            (Get-CafeDormantSha $script:Utf8.GetBytes($accepted.Snapshot)) -cne (Get-CafeDormantSha $script:Utf8.GetBytes($explicitView.Snapshot))) 'Default verification must not change the raw task binding.'
        $cases=@(
            @{Xml=($xmlExplicit -creplace 'LeastPrivilege','HighestAvailable');Native=$nativeDefault.Principal}
            @{Xml=($xmlExplicit -creplace 'LeastPrivilege','Unknown');Native=$nativeDefault.Principal}
            @{Xml=($xmlExplicit -creplace '</RunLevel>','</RunLevel><RunLevel>LeastPrivilege</RunLevel>');Native=$nativeDefault.Principal}
            @{Xml=($xmlExplicit -creplace '<RunLevel>','<RunLevel xmlns="urn:foreign">');Native=$nativeDefault.Principal}
            @{Xml=($xmlExplicit -creplace 'RunLevel','runLevel');Native=$nativeDefault.Principal}
            @{Xml=($xmlMissing -creplace '<Exec>','<Exec><RunLevel>LeastPrivilege</RunLevel>');Native=$nativeDefault.Principal}
            @{Xml=($xmlMissing -creplace 'InteractiveToken','Password');Native=$nativeDefault.Principal}
            @{Xml=($xmlMissing -creplace 'ZgA=','ZwA=');Native=$nativeDefault.Principal}
            @{Xml=$xmlMissing;Native=@{UserId=$owner;RunLevel=1;LogonType=3}}
            @{Xml=$xmlMissing;Native=@{UserId=$owner;RunLevel=$null;LogonType=3}}
            @{Xml=$xmlMissing;Native=@{UserId=$owner;RunLevel='0';LogonType=3}}
            @{Xml=$xmlMissing;Native=@{UserId=$owner;RunLevel=0;LogonType=1}}
            @{Xml=$xmlMissing;Native=@{UserId='S-1-5-21-1-2-3-1002';RunLevel=0;LogonType=3}}
        )
        foreach($case in $cases){
            $bad=& $script:Routes {param($x,$s) ConvertTo-CafeRouteSnapshot $x $s} $case.Xml $sddl
            $refused=$false
            try{$null=Read-CafeDormantLegacyTaskView $bad $policy $case.Native}catch{$refused=$true}
            & $assert $refused 'Unknown, duplicate, privileged, foreign or disagreed legacy route was accepted.'
        }
        $foreign=& $script:Routes {param($x,$s) ConvertTo-CafeRouteSnapshot $x $s} $xmlMissing 'O:SYG:SYD:(A;;FA;;;SY)'
        $refused=$false
        try{$null=Read-CafeDormantLegacyTaskView $foreign $policy $nativeDefault.Principal}catch{$refused=$true}
        & $assert $refused 'Missing default must not weaken the actual task owner/DACL check.'

        $legacyOriginal=$script:Legacy
        if($legacyFile){
            $p=& $script:Package {param($p) Get-PilotOfflinePath $p $false} $legacyFile
            $legacyBytes=Read-CafeDormantBytes $p 1MB
            & $assert ((Get-CafeDormantSha $legacyBytes) -ceq $legacyOriginal) 'Optional prior source is not the exact approved legacy bytes.'
        }else{
            $legacyBytes=$script:Utf8.GetBytes('# inert synthetic legacy add-on; do not run')
            # Only this private module-scope fixture substitutes its inert
            # bytes. The real entry has no digest override/test root input.
            $script:Legacy=Get-CafeDormantSha $legacyBytes
        }
        $cp=New-Object Security.Cryptography.CspParameters(24)
        $cp.Flags=[Security.Cryptography.CspProviderFlags]::CreateEphemeralKey
        $rsa=New-Object Security.Cryptography.RSACryptoServiceProvider(3072,$cp)
        try{
            $public=Join-Path $f 'fixture-public.xml'
            [IO.File]::WriteAllText($public,$rsa.ToXmlString($false),$script:Utf8)
            $issuer=Get-CafeDormantSha ([IO.File]::ReadAllBytes($public))
            $agent=Join-Path (Split-Path -Parent $review) 'HomeRemote.ps1'
            $native=& (Join-Path $review 'native\Build-CafeHomeStartBroker.ps1') -OutputDirectory (Join-Path $f 'Build') `
                -IndependentPublisherPin $issuer -ReviewedAgentDigest $script:Pilot -StarterVersion $version
            & $assert ($native.Status -ceq 'UnsignedReview') 'Inert compiled package was not prepared.'
            $exePin=Get-CafeDormantSha ([IO.File]::ReadAllBytes($native.Executable))
            $prepared=Join-Path $f 'Prepared'
            $null=& $script:Package {param($p) New-PilotPackageAtRoot $p} @{
                Agent=$agent;AgentPin=$script:Pilot;Exe=$native.Executable;ExePin=$exePin
                Publisher=$public;PublisherPin=$issuer;Version=$version;Output=$prepared
            }
            $a='Z'*43
            $token=ConvertTo-SecureString $a -AsPlainText -Force
            try{$encrypted=ConvertFrom-SecureString $token}finally{$token.Dispose()}
            $pair=$script:Utf8.GetBytes((@{origin=$origin;secret=$encrypted;launcher='C:\fixture\cafe.bat';allowed=@('open-cafe')}|ConvertTo-Json -Compress))
            $tag=Get-CafeDormantSha $pair
            $stage=Join-Path $f 'Verified'
            $broker=Join-Path $prepared 'StartBroker'
            $cap=[IO.File]::ReadAllBytes((Join-Path $broker 'starter-capability.json'))
            $params=[ordered]@{schema=1;scope='CafeHomeStarterSettings';ownerSid=$owner;pairTag=$tag;origin=$origin;version=$version
                agentSha256=$script:Pilot;starterSha256=$exePin}
            $settings=$script:Utf8.GetBytes(($params|ConvertTo-Json -Compress))
            $sha256=[Security.Cryptography.CryptoConfig]::MapNameToOID('SHA256')
            [IO.File]::WriteAllBytes((Join-Path $broker 'starter-capability.sig'),$rsa.SignData($cap,$sha256))
            [IO.File]::WriteAllBytes((Join-Path $broker 'starter-settings.json'),$settings)
            [IO.File]::WriteAllBytes((Join-Path $broker 'starter-settings.sig'),$rsa.SignData($settings,$sha256))
            $approved=& $script:Package {param($p) Confirm-PilotPackageAtRoot $p} @{
                Input=$prepared;Output=$stage;AgentPin=$script:Pilot;ExePin=$exePin;PublisherPin=$issuer;Version=$version
                Owner=$owner;PairTag=$tag;Origin=$origin
            }
            & $assert ($approved.Status -ceq 'VerifiedStagedNotInstalled') 'Cryptographic offline fixture must be verified.'
            $plan=@{Owner=$owner;PairTag=$tag;Publisher=$issuer;Origin=$origin;Version=$version;ExePin=$exePin;TaskPin=('4'*64)}
            $oldName='HomeRemote-'+$script:Legacy+'.ps1'
            $newName='HomeRemote-'+$script:Pilot+'.ps1'
            foreach($scenario in @('Busy','WrongPair','BadApproval','Occupied','ConflictAtJournal','LostAfterAgent','BrokerCollision','Success')){
                $r=Join-Path $f ($scenario+'\HomeRemote')
                $null=[IO.Directory]::CreateDirectory($r)
                $legacy=Join-Path $r $oldName
                $current=Join-Path $r 'Device.json'
                [IO.File]::WriteAllBytes($legacy,$legacyBytes)
                [IO.File]::WriteAllBytes($current,$pair)
                $testPlan=$plan.Clone()
                if($scenario -ceq 'WrongPair'){$testPlan.PairTag='e'*64}
                if($scenario -ceq 'BadApproval'){$testPlan.ExePin='f'*64}
                if($scenario -ceq 'Occupied'){[void][IO.Directory]::CreateDirectory((Join-Path $r 'StartBroker'))}
                $marks=@{Probe=0;PairLocked=$false}
                $check={
                    $marks.Probe++
                    if($scenario -ceq 'Busy'){return 'ActiveCS2OrUnknownTask'}
                    if($marks.Probe -eq 4){
                        # Same-name pairing replacement must be denied by the real held pair.
                        $tryWrite=$null
                        try{$tryWrite=[IO.FileStream]::new($current,'Open','Write','ReadWrite')}
                        catch [IO.IOException]{$marks.PairLocked=$true}
                        finally{if($tryWrite){$tryWrite.Dispose()}}
                        if($scenario -ceq 'ConflictAtJournal'){return 'UnknownTask'}
                    }
                    if($marks.Probe -eq 5){
                        if($scenario -ceq 'LostAfterAgent'){return 'UnknownTask'}
                        if($scenario -ceq 'BrokerCollision'){
                            $foreign=Join-Path $r 'StartBroker'
                            [void][IO.Directory]::CreateDirectory($foreign)
                            [IO.File]::WriteAllText((Join-Path $foreign 'unowned.txt'),'untouched')
                        }
                    }
                    return 'ApprovedIdleExactTask'
                }
                $outcome=Publish-CafeDormantPilotAtRoot $r $stage $testPlan $check
                & $assert ((Get-CafeDormantSha ([IO.File]::ReadAllBytes($legacy))) -ceq $script:Legacy -and
                    (Get-CafeDormantSha ([IO.File]::ReadAllBytes($current))) -ceq $tag) 'Legacy or pairing bytes were modified.'
                $new=Join-Path $r $newName
                $record=Join-Path $r 'starter-pilot-provision.json'
                $target=Join-Path $r 'StartBroker'
                switch -CaseSensitive ($scenario){
                    'Success' {
                        & $assert ($outcome -ceq 'ProvisionedDormantNoTaskChange' -and $marks.PairLocked -and
                            [IO.File]::Exists($new) -and [IO.File]::Exists($record) -and
                            [IO.File]::Exists((Join-Path $target 'starter-settings.sig')) -and
                            -not [IO.File]::Exists((Join-Path $target 'starter-consent.bin')) -and
                            -not [IO.File]::Exists((Join-Path $target 'starter-lifecycle.bin')) -and
                            -not ([IO.Directory]::EnumerateFileSystemEntries((Join-Path $target 'UsedRequests'))|Select-Object -First 1)) 'Successful native structured dormant install incorrect.'
                    }
                    'ConflictAtJournal' {
                        & $assert ($outcome -ceq 'RecoveryRequiredNoTaskChange' -and $marks.PairLocked -and
                            [IO.File]::Exists($record) -and -not [IO.File]::Exists($new) -and -not [IO.Directory]::Exists($target)) ('Changed task at commit must leave no installed payload. '+$outcome+' probes='+$marks.Probe+' locked='+$marks.PairLocked)
                    }
                    'LostAfterAgent' {
                        & $assert ($outcome -ceq 'RecoveryRequiredNoTaskChange' -and $marks.PairLocked -and
                            [IO.File]::Exists($record) -and -not [IO.File]::Exists($new) -and -not [IO.Directory]::Exists($target)) 'Verified unpublished intermediate agent was not exactly rolled back.'
                    }
                    'BrokerCollision' {
                        & $assert ($outcome -ceq 'RecoveryRequiredNoTaskChange' -and
                            [IO.File]::ReadAllText((Join-Path $target 'unowned.txt')) -ceq 'untouched') 'Concurrent foreign broker was overwritten or deleted.'
                    }
                    default {
                        & $assert ($outcome -cne 'ProvisionedDormantNoTaskChange' -and
                            -not [IO.File]::Exists($record) -and -not [IO.File]::Exists($new)) ('Refusal wrote final names: '+$scenario)
                    }
                }
                & $assert (-not (Get-ChildItem -LiteralPath $r -Filter '.starter-pilot-stage-*' -Force)) ('Owned scratch cleanup failed: '+$scenario)
            }
            'PASS: disposable signed pilot, actual dormant create-only publication and pair lease, untouched legacy, no task/consent, exact intermediate rollback, no clobber on broker collision.'
        }finally{$rsa.Dispose();$script:Legacy=$legacyOriginal}
    } $fixture $PSScriptRoot $ExactLegacySourceForFixture ${function:Assert-True}
}finally{
    $dir=Get-Item -LiteralPath $fixture -ErrorAction SilentlyContinue
    if($dir -and $dir.Parent.FullName.TrimEnd('\') -ieq $start -and $dir.Name -ceq $id -and -not ($dir.Attributes -band [IO.FileAttributes]::ReparsePoint)){
        Remove-Item -LiteralPath $dir.FullName -Recurse -Force
    }
}
