#Requires -Version 5.1
param([string]$SyntheticOwnerSid,[string]$HostedVerifiedOutput)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$m=Import-Module (Join-Path $PSScriptRoot 'CafeHomeStarterPilotPackage.psm1') -DisableNameChecking -PassThru
$base=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$name='CafeStarterPilotFixture-'+[guid]::NewGuid().ToString('N')
$fixture=Join-Path $base $name
$null=[IO.Directory]::CreateDirectory($fixture)
$cp=New-Object Security.Cryptography.CspParameters(24)
$cp.Flags=[Security.Cryptography.CspProviderFlags]::CreateEphemeralKey
$rsa=New-Object Security.Cryptography.RSACryptoServiceProvider(3072,$cp)
$utf8=[Text.UTF8Encoding]::new($false)
function Assert([bool]$Okay,[string]$Why){if(-not $Okay){throw $Why}}
function Reject([scriptblock]$Call,[string]$Why){$denied=$false;try{$null=& $Call}catch{$denied=$true};Assert $denied $Why}
function Read-Inventory([string]$Path){
    return @(Get-ChildItem -LiteralPath $Path -File -Recurse|Sort-Object FullName|ForEach-Object {
        $_.FullName.Substring($Path.Length)+(Get-FileHash -LiteralPath $_.FullName).Hash
    })
}
function Check-ProtectedBindings([string]$Path){
    $tokens=$null;$errors=$null
    $ast=[Management.Automation.Language.Parser]::ParseFile($Path,[ref]$tokens,[ref]$errors)
    Assert ($errors.Count -eq 0) 'The actual packaging stack did not parse.'
    $protected=@('HOME','PID','Host','PSHOME','PSVersionTable','PSEdition','ExecutionContext','ShellId','PSCulture','PSUICulture',
        'PROFILE','PSCommandPath','PSScriptRoot','PSBoundParameters','MyInvocation','IsWindows','IsLinux','IsMacOS','IsCoreCLR',
        'Error','Matches','Input','Args','PSItem','NestedPromptLevel','StackTrace','This','null','true','false','_')
    $hits=@($ast.FindAll({param($n)
        ($n -is [Management.Automation.Language.ParameterAst] -and $n.Name.VariablePath.UserPath -in $protected) -or
        ($n -is [Management.Automation.Language.AssignmentStatementAst] -and $n.Left -is [Management.Automation.Language.VariableExpressionAst] -and
            $n.Left.VariablePath.UserPath -in $protected -and $n.Left.VariablePath.UserPath -cne 'null')
    },$true))
    if($hits.Count){throw ('Unexpected automatic variable binding: '+$hits[0].Extent.Text)}
}
try{
    foreach($file in @('CafeHomeStartBrokerApproval.psm1','CafeHomeStartBrokerPackage.psm1','CafeHomeStarterPilotPackage.psm1','native\Build-CafeHomeStartBroker.ps1')){
        Check-ProtectedBindings (Join-Path $PSScriptRoot $file)
    }
    if($HostedVerifiedOutput){
        Assert ($env:GITHUB_ACTIONS -ceq 'true' -and $env:RUNNER_ENVIRONMENT -ceq 'github-hosted' -and
            $env:GITHUB_REPOSITORY -ceq 'fabjoncela/Cs-script' -and $env:GITHUB_EVENT_NAME -ceq 'push' -and
            $env:GITHUB_REF -ceq 'refs/heads/dot/home-starter-opt-in-main-review' -and $env:CAFE_NATIVE_STARTER_FIXTURE -ceq '1' -and
            $HostedVerifiedOutput -cmatch '\\CafeStarterNativeFixture-[a-f0-9]{32}\\output\\VerifiedPilot\z' -and
            $SyntheticOwnerSid -cmatch '\AS-1-5-21-(?:[0-9]{1,10}-){3}[0-9]{1,10}\z') 'Hosted fixture transfer refused.'
    }else{
        Assert (-not $SyntheticOwnerSid) 'Do not supply an existing account to the offline fixture.'
        $SyntheticOwnerSid='S-1-5-21-1-2-3-1001'
    }
    $version='2000.01.01.17'
    $pub=Join-Path $fixture 'Public.xml'
    [IO.File]::WriteAllText($pub,$rsa.ToXmlString($false),$utf8)
    $issuer=(Get-FileHash -LiteralPath $pub).Hash.ToLowerInvariant()
    $agent=Join-Path $PSScriptRoot 'pilot-agent\HomeRemote.ps1'
    $agentPin=(Get-FileHash -LiteralPath $agent).Hash.ToLowerInvariant()
    Assert ($agentPin -ceq '15da56539c9d655946ed15b59358b16017a1b7678c3ae91330e3122a84594a9f') 'Frozen pilot agent bytes changed.'
    $native=& (Join-Path $PSScriptRoot 'native\Build-CafeHomeStartBroker.ps1') -OutputDirectory (Join-Path $fixture 'Build') -IndependentPublisherPin $issuer -ReviewedAgentDigest $agentPin -StarterVersion $version
    Assert ($native.Status -ceq 'UnsignedReview' -and $native.ModuleCount -eq 7) 'Exact production-shaped native host was not built.'
    $exePin=(Get-FileHash -LiteralPath $native.Executable).Hash.ToLowerInvariant()
    $prepared=Join-Path $fixture 'Prepared'
    $plan=@{Agent=$agent;AgentPin=$agentPin;Exe=$native.Executable;ExePin=$exePin;Publisher=$pub;PublisherPin=$issuer;Version=$version;Output=$prepared}
    function Prepare($p){return (& $m {param($plan) New-PilotPackageAtRoot $plan} $p)}
    function Confirm($p){return (& $m {param($plan) Confirm-PilotPackageAtRoot $plan} $p)}
    $wrong=$plan.Clone();$wrong.Version='2000.01.01.18'
    Reject {Prepare $wrong} 'Wrong embedded Starter version accepted.'
    Assert (-not [IO.Directory]::Exists($prepared)) 'Failed preparation produced a published stage.'
    Assert ((Prepare $plan).Status -ceq 'PreparedUnsigned') 'Missing unsigned package.'
    $second=$plan.Clone();$second.Output=Join-Path $fixture 'PreparedAnother'
    $null=Prepare $second
    Assert (@(Compare-Object (Read-Inventory $prepared) (Read-Inventory $second.Output)).Count -eq 0) 'Frozen build does not produce identical file bytes.'
    Reject {Prepare $plan} 'Existing package overwrite accepted.'
    $broker=Join-Path $prepared 'StartBroker'
    $signature=Join-Path $broker 'starter-capability.sig'
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$fixturePairTag=[BitConverter]::ToString($sha.ComputeHash($utf8.GetBytes('{"fixture":"non-token-placeholder"}'))).Replace('-','').ToLowerInvariant()}
    finally{$sha.Dispose()}
    $valid=@{Input=$prepared;Output=(Join-Path $fixture 'Verified');AgentPin=$agentPin;ExePin=$exePin;PublisherPin=$issuer
        Version=$version;Owner=$SyntheticOwnerSid;PairTag=$fixturePairTag;Origin='https://fixture.example-tail.ts.net:9443'}
    Reject {Confirm $valid} 'Unsigned package accepted.'
    [IO.File]::WriteAllBytes($signature,$rsa.SignData([IO.File]::ReadAllBytes((Join-Path $broker 'starter-capability.json')),[Security.Cryptography.CryptoConfig]::MapNameToOID('SHA256')))
    $body=[ordered]@{schema=1;scope='CafeHomeStarterSettings';ownerSid=$valid.Owner;pairTag=$valid.PairTag;origin=$valid.Origin
        version=$version;agentSha256=$agentPin;starterSha256=$exePin}
    $bytes=$utf8.GetBytes(($body|ConvertTo-Json -Compress))
    [IO.File]::WriteAllBytes((Join-Path $broker 'starter-settings.json'),$bytes)
    [IO.File]::WriteAllBytes((Join-Path $broker 'starter-settings.sig'),$rsa.SignData($bytes,[Security.Cryptography.CryptoConfig]::MapNameToOID('SHA256')))
    $wrong=$valid.Clone();$wrong.PairTag='b'*64
    Reject {Confirm $wrong} 'Valid signature with wrong independent pairing accepted.'
    $wrong=$valid.Clone();$wrong.Origin='https://different.example-tail.ts.net:9443'
    Reject {Confirm $wrong} 'Valid signature with wrong independent Serve authority accepted.'
    $wrong=$valid.Clone();$wrong.Owner='S-1-5-21-1-2-3-1002'
    Reject {Confirm $wrong} 'Valid signature with wrong independent owner accepted.'
    $receipt=Join-Path $broker (('UsedRequests\')+('c'*64)+'.used')
    [IO.File]::WriteAllText($receipt,'inert pre-existing receipt')
    Reject {Confirm $valid} 'Used replay ledger was accepted into a first-install artifact.'
    [IO.File]::Delete($receipt)
    $file=Join-Path $broker 'Settings\broker\CafeHomeStartBrokerApproval.psm1'
    $before=[IO.File]::ReadAllBytes($file)
    [IO.File]::AppendAllText($file,'# changed')
    Reject {Confirm $valid} 'Changed closure bytes accepted.'
    [IO.File]::WriteAllBytes($file,$before)
    Assert (-not [IO.Directory]::Exists($valid.Output)) 'A failed confirmation produced a published stage.'
    Assert ((Confirm $valid).Status -ceq 'VerifiedStagedNotInstalled') 'Missing verified artifact set.'
    Assert (@(Compare-Object (Read-Inventory $prepared) (Read-Inventory $valid.Output)).Count -eq 0) 'Verified readback bytes differ from signed reviewed input.'
    Reject {Confirm $valid} 'Existing verified output overwrite accepted.'
    if($HostedVerifiedOutput){
        $hosted=$valid.Clone();$hosted.Output=$HostedVerifiedOutput
        Assert ((Confirm $hosted).Status -ceq 'VerifiedStagedNotInstalled') 'Synthetic-only hosted transfer failed.'
        [IO.File]::WriteAllText((Join-Path (Split-Path -Parent $HostedVerifiedOutput) 'PilotPublicFingerprint.txt'),$issuer+$version,$utf8)
    }
    Write-Host 'PASS: exact native build (not launched), deterministic frozen bytes, independent signatures and identity, complete staged readback, ledger and tamper refusal; no live profile or endpoint.'
}finally{
    $rsa.Dispose()
    if([IO.Path]::GetFullPath($fixture) -ceq (Join-Path $base $name) -and [IO.Directory]::Exists($fixture)){
        Remove-Item -LiteralPath $fixture -Recurse -Force
    }
}
