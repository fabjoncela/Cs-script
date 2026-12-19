#Requires -Version 5.1
# Offline preparation and installer-readiness verification. Never touches an installed profile.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Boot=Import-Module (Join-Path $PSScriptRoot '..\managed\CafeManagedBootstrapProvision.psm1') -DisableNameChecking -PassThru
$script:Capability=Import-Module (Join-Path $PSScriptRoot 'CafeHomeStartBrokerPackage.psm1') -DisableNameChecking -PassThru
$script:Approval=Import-Module (Join-Path $PSScriptRoot 'CafeHomeStartBrokerApproval.psm1') -DisableNameChecking -PassThru
$script:Settings=Import-Module (Join-Path $PSScriptRoot 'CafeHomeStarterSettingsNative.psm1') -DisableNameChecking -PassThru
$script:Publisher='150d98cfd26b6e5e0f99f8bb0bfebfcaf5b652620e41f1c741cc07f67cbeccba'
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)
$script:FixedFiles=@('CafeHomeStartBroker.exe','starter-publisher.xml','starter-capability.json')
$script:SignedFiles=@('starter-capability.sig','starter-settings.json','starter-settings.sig')
$script:NativeMetadata=@{}

function Get-PilotOfflinePath([string]$Path,[bool]$Directory,[bool]$Missing=$false){
    $full=& $script:Boot {param($x,$d,$m) Resolve-Artifact $x $d $m} $Path $Directory $Missing
    $local=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if(-not $local){throw 'Cannot determine the installed Cafe profile boundary.'}
    $live=[IO.Path]::GetFullPath((Join-Path $local 'CafeLauncher')).TrimEnd('\')
    if($full -ieq $live -or $full.StartsWith(($live+'\'),[StringComparison]::OrdinalIgnoreCase)){
        throw 'This tool cannot read or write an installed Cafe profile.'
    }
    return $full
}
function Read-PilotFile([string]$Path,[int]$Limit){
    return ,(& $script:Boot {param($x,$n) Read-Artifact $x $n} $Path $Limit)
}
function Get-PilotHash([byte[]]$Bytes){
    return (& $script:Boot {param([byte[]]$b) Get-ArtifactHash $b} $Bytes)
}
function Get-PilotCanonical([byte[]]$Bytes){
    return ,(& $script:Boot {param([byte[]]$b) ConvertTo-Canonical $b} $Bytes)
}
function Get-PilotAgentLayout([byte[]]$Bytes,[string]$ExpectedDigest){
    if((Get-PilotHash $Bytes) -cne $ExpectedDigest){throw 'HomeRemote does not match its independent release pin.'}
    $tokens=$null;$errors=$null
    $ast=[Management.Automation.Language.Parser]::ParseInput($script:Utf8.GetString($Bytes),[ref]$tokens,[ref]$errors)
    if($errors.Count){throw 'The pinned Windows HomeRemote file is not valid PowerShell.'}
    # Read only literal inventory ASTs. Never execute code from the package being verified.
    $names=@('Get-HomeStarterPinnedModuleSet','Get-HomeStarterSettingsClosurePins')
    $sets=@{}
    foreach($name in $names){
        $fn=@($ast.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq $name},$true))
        if($fn.Count -ne 1 -or @($fn[0].Body.EndBlock.Statements).Count -ne 1){
            throw 'Pinned HomeRemote does not declare one exact module inventory.'
        }
        $return=$fn[0].Body.EndBlock.Statements[0]
        if($return -isnot [Management.Automation.Language.ReturnStatementAst] -or
           $return.Pipeline -isnot [Management.Automation.Language.PipelineAst] -or
           @($return.Pipeline.PipelineElements).Count -ne 1 -or
           $return.Pipeline.PipelineElements[0] -isnot [Management.Automation.Language.CommandExpressionAst]){
            throw 'Pinned module inventory is not a static return.'
        }
        $expression=$return.Pipeline.PipelineElements[0].Expression
        $sets[$name]=[ordered]@{}
        if($name -ceq $names[0]){
            if($expression -isnot [Management.Automation.Language.ArrayExpressionAst]){throw 'Invalid literal lifecycle closure.'}
            foreach($row in $expression.SafeGetValue()){
                if($row -isnot [hashtable] -or $row.Count -ne 3 -or $row.Path -isnot [string]){throw 'Invalid literal lifecycle module.'}
                $sets[$name].Add($row.Path,$row.Sha256)
            }
        }else{
            if($expression -isnot [Management.Automation.Language.ConvertExpressionAst] -or $expression.Type.TypeName.FullName -cne 'ordered' -or
               $expression.Child -isnot [Management.Automation.Language.HashtableAst]){throw 'Invalid literal Settings closure.'}
            $literal=$expression.Child.SafeGetValue()
            foreach($key in @($literal.Keys|Sort-Object -CaseSensitive)){
                $sets[$name].Add($key,$literal[$key])
            }
        }
    }
    $layout=[ordered]@{}
    foreach($set in @('AgentLifecycle','Settings')){
        $pins=if($set -ceq 'Settings'){$sets[$names[1]]}else{$sets[$names[0]]}
        $expected=if($set -ceq 'Settings'){10}else{5}
        if($pins.Count -ne $expected){throw 'Pinned HomeRemote closure is incomplete.'}
        foreach($module in $pins.GetEnumerator()){
            if($module.Key -cnotmatch '\A(?:broker\\CafeHome[A-Za-z]+|managed\\CafeManaged(?:Core|BootstrapProvision))\.psm1\z' -or
               $module.Value -isnot [string] -or $module.Value -cnotmatch '\A[a-f0-9]{64}\z'){
                throw 'Pinned HomeRemote closure contains an unexpected path or digest.'
            }
            $layout.Add(($set+'\'+$module.Key),$module.Value)
        }
    }
    return $layout
}

function Assert-PilotNativeBinding([byte[]]$Executable,[string]$ExpectedDigest,[string]$Agent,[string]$Version,[string]$Publisher){
    if((Get-PilotHash $Executable) -cne $ExpectedDigest){throw 'Starter does not match its independent release pin.'}
    # Reflection-only reads literal build metadata without executing the host.
    if(-not $script:NativeMetadata.ContainsKey($ExpectedDigest)){
        $pe=[Reflection.Assembly]::ReflectionOnlyLoad($Executable)
        if($pe.GetName().Name -cne 'CafeHomeStartBroker'){throw 'This is not the fixed native Starter executable.'}
        $type=$pe.GetType('CafeLauncher.HomeStarter.StarterBundle',$true,$false)
        $fixed=@{}
        foreach($name in @('PublisherPin','AgentDigest','Version')){
            $field=$type.GetField($name,[Reflection.BindingFlags]'Static,NonPublic')
            if(-not $field -or -not $field.IsLiteral){throw 'Native Starter lacks exact literal build metadata.'}
            $fixed[$name]=$field.GetRawConstantValue()
        }
        $script:NativeMetadata.Add($ExpectedDigest,$fixed)
    }
    $fixed=$script:NativeMetadata[$ExpectedDigest]
    foreach($item in @{PublisherPin=$Publisher;AgentDigest=$Agent;Version=$Version}.GetEnumerator()){
        if($fixed[$item.Key] -isnot [string] -or $fixed[$item.Key] -cne $item.Value){
            throw 'Native Starter is not bound to this exact agent, issuer, and Starter version.'
        }
    }
}
function Get-PilotFreshOutput([string]$Path){
    $out=Get-PilotOfflinePath $Path $true $true
    if([IO.Directory]::Exists($out) -or [IO.File]::Exists($out)){throw 'Pilot output must be a fresh offline directory.'}
    return $out
}
function New-PilotTemp([string]$Out){
    $p=Join-Path ([IO.Path]::GetDirectoryName($Out)) ('CafeStarterPilotTemp-'+[guid]::NewGuid().ToString('N'))
    $candidate=Get-PilotFreshOutput $p
    return [IO.Directory]::CreateDirectory($candidate).FullName
}
function Remove-PilotTemp([string]$Stage,[string]$Out){
    if(-not [IO.Directory]::Exists($Stage)){return}
    if([IO.Path]::GetDirectoryName($Stage) -cne [IO.Path]::GetDirectoryName($Out) -or
       [IO.Path]::GetFileName($Stage) -cnotmatch '\ACafeStarterPilotTemp-[a-f0-9]{32}\z' -or
       (Get-PilotOfflinePath $Stage $true) -cne $Stage){throw 'Refusing to clean an unexpected pilot stage.'}
    Remove-Item -LiteralPath $Stage -Recurse -Force
}
function Write-PilotBytes([string]$Path,[byte[]]$Bytes){
    $parent=[IO.Path]::GetDirectoryName($Path)
    $null=[IO.Directory]::CreateDirectory($parent)
    $null=Get-PilotOfflinePath $parent $true
    $file=[IO.FileStream]::new($Path,'CreateNew','Write','None')
    try{$file.Write($Bytes,0,$Bytes.Length);$file.Flush($true)}finally{$file.Dispose()}
}
function Get-PilotLimit([string]$Name){
    switch -CaseSensitive ($Name) {
        'CafeHomeStartBroker.exe'{return 16MB}
        'starter-publisher.xml'{return 8192}
        'starter-capability.sig'{return 512}
        'starter-settings.sig'{return 512}
        default{return 4096}
    }
}
function Get-PilotNames($Layout,[string]$Agent,[bool]$Signed){
    $names=[ordered]@{}
    $names.Add(('HomeRemote-'+$Agent+'.ps1'),1MB)
    foreach($item in @($script:FixedFiles)+$(if($Signed){$script:SignedFiles})){if($item){$names.Add(('StartBroker\'+$item),(Get-PilotLimit $item))}}
    foreach($item in $Layout.Keys){$names.Add(('StartBroker\'+$item),2MB)}
    return $names
}
function Assert-PilotClosedTree([string]$Path,$Files){
    $dirs=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $null=$dirs.Add('StartBroker\UsedRequests')
    foreach($name in $Files.Keys){
        for($cursor=[IO.Path]::GetDirectoryName($name);$cursor;$cursor=[IO.Path]::GetDirectoryName($cursor)){$null=$dirs.Add($cursor)}
    }
    $seenFiles=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $seenDirs=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $walk={
        param($base,$prefix)
        foreach($entry in [IO.Directory]::EnumerateFileSystemEntries($base)){
            $rel=$prefix+[IO.Path]::GetFileName($entry)
            $attrs=[IO.File]::GetAttributes($entry)
            if($attrs -band [IO.FileAttributes]::ReparsePoint){throw 'Pilot artifact tree contains a redirected path.'}
            if($attrs -band [IO.FileAttributes]::Directory){
                if(-not $dirs.Contains($rel) -or -not $seenDirs.Add($rel)){throw 'Unexpected pilot directory.'}
                & $walk $entry ($rel+'\')
            }else{
                if(-not (@($Files.Keys) -ccontains $rel) -or -not $seenFiles.Add($rel)){throw 'Unexpected pilot artifact.'}
            }
        }
    }
    & $walk $Path ''
    if($seenFiles.Count -ne $Files.Count -or $seenDirs.Count -ne $dirs.Count){throw 'The pilot artifact tree is incomplete.'}
}
function New-PilotPackageAtRoot($Plan){
    $destination=Get-PilotFreshOutput $Plan.Output
    $agentPath=Get-PilotOfflinePath $Plan.Agent $false
    $exePath=Get-PilotOfflinePath $Plan.Exe $false
    $publisherPath=Get-PilotOfflinePath $Plan.Publisher $false
    $agent=Read-PilotFile $agentPath 1MB
    $layout=Get-PilotAgentLayout $agent $Plan.AgentPin
    Assert-PilotNativeBinding (Read-PilotFile $exePath 16MB) $Plan.ExePin $Plan.AgentPin $Plan.Version $Plan.PublisherPin
    $stage=New-PilotTemp $destination
    try{
        $broker=Join-Path $stage 'StartBroker'
        $null=& $script:Capability {param($p) New-StartBrokerPackageAtRoot $p} @{
            Executable=$exePath;ExePin=$Plan.ExePin;Publisher=$publisherPath;PublisherPin=$Plan.PublisherPin;Version=$Plan.Version;Output=$broker
        }
        Write-PilotBytes (Join-Path $stage ('HomeRemote-'+$Plan.AgentPin+'.ps1')) $agent
        foreach($entry in $layout.GetEnumerator()){
            $name=[IO.Path]::GetFileName($entry.Key)
            $source=if($entry.Key -cmatch '\\broker\\'){Join-Path $PSScriptRoot $name}
                else{Join-Path $PSScriptRoot ('..\managed\'+$name)}
            $payload=Get-PilotCanonical (Read-PilotFile (Get-PilotOfflinePath $source $false) 2MB)
            if((Get-PilotHash $payload) -cne $entry.Value){throw ('Local module closure differs from pinned HomeRemote: '+$entry.Key)}
            Write-PilotBytes (Join-Path $broker $entry.Key) $payload
        }
        $null=[IO.Directory]::CreateDirectory((Join-Path $broker 'UsedRequests'))
        Assert-PilotClosedTree $stage (Get-PilotNames $layout $Plan.AgentPin $false)
        [IO.Directory]::Move($stage,$destination)
        $stage=$null
        return [pscustomobject]@{Status='PreparedUnsigned';Directory=$destination;Version=$Plan.Version
            AgentSha256=$Plan.AgentPin;StarterSha256=$Plan.ExePin}
    }finally{if($stage){Remove-PilotTemp $stage $destination}}
}

function Confirm-PilotPackageAtRoot($Plan){
    $source=Get-PilotOfflinePath $Plan.Input $true
    $destination=Get-PilotFreshOutput $Plan.Output
    $agent=Read-PilotFile (Join-Path $source ('HomeRemote-'+$Plan.AgentPin+'.ps1')) 1MB
    $layout=Get-PilotAgentLayout $agent $Plan.AgentPin
    $files=Get-PilotNames $layout $Plan.AgentPin $true
    Assert-PilotClosedTree $source $files
    $stage=New-PilotTemp $destination
    try{
        foreach($entry in $files.GetEnumerator()){
            $bytes=Read-PilotFile (Join-Path $source $entry.Key) $entry.Value
            Write-PilotBytes (Join-Path $stage $entry.Key) $bytes
        }
        $broker=Join-Path $stage 'StartBroker'
        $null=[IO.Directory]::CreateDirectory((Join-Path $broker 'UsedRequests'))
        Assert-PilotClosedTree $stage $files
        # Validate the destination bytes, not earlier views of mutable inputs.
        $null=Get-PilotAgentLayout (Read-PilotFile (Join-Path $stage ('HomeRemote-'+$Plan.AgentPin+'.ps1')) 1MB) $Plan.AgentPin
        foreach($entry in $layout.GetEnumerator()){
            $bytes=Read-PilotFile (Join-Path $broker $entry.Key) 2MB
            if((Get-PilotHash $bytes) -cne $entry.Value){throw 'Staged pinned closure failed readback.'}
        }
        Assert-PilotNativeBinding (Read-PilotFile (Join-Path $broker 'CafeHomeStartBroker.exe') 16MB) $Plan.ExePin $Plan.AgentPin $Plan.Version $Plan.PublisherPin
        $approval=& $script:Approval {param($r,$p,$v) Open-CafeHomeStartBrokerApproval $r $p $v} $broker $Plan.PublisherPin $Plan.Version
        try{
            if($approval.Action -cne 'start-home-agent' -or $approval.Scope -cne 'CafeHomeStartBroker'){
                throw 'Fixed capability authority changed.'
            }
            $policy=& $script:Settings {param($r,$p,$o,$a) Read-CafeStarterSettingsPolicy $r $p $o $a} $broker $Plan.PublisherPin $Plan.Owner $Plan.AgentPin
            if($policy.version -cne $Plan.Version -or $policy.starterSha256 -cne $Plan.ExePin -or
               $policy.pairTag -cne $Plan.PairTag -or $policy.origin -cne $Plan.Origin){
                throw 'Signed Settings policy does not match the independently reviewed pilot.'
            }
        }finally{$approval.Lease.Dispose()}
        [IO.Directory]::Move($stage,$destination)
        $stage=$null
        return [pscustomobject]@{Status='VerifiedStagedNotInstalled';Directory=$destination;Version=$Plan.Version
            AgentSha256=$Plan.AgentPin;StarterSha256=$Plan.ExePin}
    }finally{if($stage){Remove-PilotTemp $stage $destination}}
}

function New-CafeHomeStarterPilotPackage {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ReviewedHomeAgent,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentAgentSha256,
        [Parameter(Mandatory)][string]$ReviewedExecutable,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentExecutableSha256,
        [Parameter(Mandatory)][string]$PublisherPublicKey,
        [Parameter(Mandatory)][ValidatePattern('\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z')][string]$Version,
        [Parameter(Mandatory)][string]$OutputDirectory,
        [Parameter(Mandatory)][switch]$IndependentlyReviewed
    )
    if(-not $IndependentlyReviewed){throw 'The exact agent and native host need independent review.'}
    return (New-PilotPackageAtRoot @{
        Agent=$ReviewedHomeAgent;AgentPin=$IndependentAgentSha256;Exe=$ReviewedExecutable;ExePin=$IndependentExecutableSha256
        Publisher=$PublisherPublicKey;PublisherPin=$script:Publisher;Version=$Version;Output=$OutputDirectory
    })
}
function Confirm-CafeHomeStarterPilotPackage {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$SignedOfflinePackage,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentAgentSha256,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentExecutableSha256,
        [Parameter(Mandatory)][ValidatePattern('\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z')][string]$Version,
        [Parameter(Mandatory)][ValidatePattern('\AS-1-5-21-(?:[0-9]{1,10}-){3}[0-9]{1,10}\z')][string]$ExpectedInteractiveOwnerSid,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$ExpectedPairTag,
        [Parameter(Mandatory)][string]$IndependentlyVerifiedPrivateServeOrigin,
        [Parameter(Mandatory)][string]$OutputDirectory,
        [Parameter(Mandatory)][switch]$IndependentlyReviewed
    )
    if(-not $IndependentlyReviewed){throw 'The exact receiving account, private Serve authority, and artifacts need independent review.'}
    return (Confirm-PilotPackageAtRoot @{
        Input=$SignedOfflinePackage;Output=$OutputDirectory;AgentPin=$IndependentAgentSha256;ExePin=$IndependentExecutableSha256
        PublisherPin=$script:Publisher;Version=$Version;Owner=$ExpectedInteractiveOwnerSid;PairTag=$ExpectedPairTag;Origin=$IndependentlyVerifiedPrivateServeOrigin
    })
}
Export-ModuleMember -Function New-CafeHomeStarterPilotPackage,Confirm-CafeHomeStarterPilotPackage
