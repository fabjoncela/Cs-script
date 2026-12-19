#Requires -Version 5.1
# Trusted release workstation only. This generator never starts setup,
# modifies a source BAT or release, or changes any Windows Cafe state.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)
$script:CRLF=[string][char]13+[char]10
$script:Layout=[ordered]@{
    Installer=@('CafeManagedSetup.exe',32MB);Signer=@('setup-policy.json',8192)
    Publisher=@('publisher-key.xml',8192);Bridge=@('CafeManagedUpdateBridge.psm1',64KB)
    Verifier=@('CafeManagedInstallerAttestation.psm1',64KB);Gh=@('gh.exe',128MB)
    Root=@('trusted-root.jsonl',2MB);Proof=@('setup-proof.jsonl',4MB)
}
$script:Runtime14Layout=[ordered]@{
    Manifest=@('runtime','cafe-core-runtime.manifest.json',8192)
    Signature=@('runtime','cafe-core-runtime.manifest.sig',512)
    Package=@('runtime','cafe-core-runtime.zip',8MB)
    Publisher=@('runtime','publisher-key.xml',8192)
    SharedManifest=@('generation','cafe-bootstrap.manifest.json',8192)
    SharedSignature=@('generation','cafe-bootstrap.manifest.sig',512)
    SharedCore=@('generation','CafeManagedCore.psm1',256KB)
    SharedResolver=@('generation','Resolve-CafeSharedEntry.ps1',256KB)
    RuntimeRelease=@('runtime','github-release.json',256KB)
    SharedEntryRelease=@('generation','github-release.json',256KB)
}
$script:Runtime14InstallerMetadata=@{}

function Get-TransitionSafePath([string]$Path,[bool]$Directory,[switch]$AllowAbsent){
    $p=[IO.Path]::GetFullPath($Path)
    if($p -cnotmatch '\A[A-Za-z]:\\[^:\r\n<>|*?"]+\z' -or
        ([IO.DriveInfo]::new([IO.Path]::GetPathRoot($p))).DriveType -ne [IO.DriveType]::Fixed){throw 'Expected fixed local release path.'}
    for($part=$p;$part;$part=[IO.Path]::GetDirectoryName($part)){
        try{$a=[IO.File]::GetAttributes($part)}
        catch [IO.FileNotFoundException]{if($AllowAbsent -and $part -ceq $p){continue};throw}
        if(($a -band [IO.FileAttributes]::ReparsePoint) -or
            ([bool]($a -band [IO.FileAttributes]::Directory) -ne ($Directory -or $part -ine $p))){throw 'Redirected or unexpected release item.'}
    }
    return $p
}
function Get-TransitionDigest($InputObject){
    $sha=[Security.Cryptography.SHA256]::Create()
    try{return [BitConverter]::ToString($sha.ComputeHash($InputObject)).Replace('-','').ToLowerInvariant()}
    finally{$sha.Dispose()}
}
function Hold-TransitionInput([string]$Path,[long]$Limit,[string]$Pin,$Handles){
    if($Pin -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Missing independently approved SHA-256.'}
    $full=Get-TransitionSafePath $Path $false
    $h=[IO.FileStream]::new($full,'Open','Read','Read')
    $Handles.Add($h)
    if($h.Length -lt 1 -or $h.Length -gt $Limit -or (Get-TransitionDigest $h) -cne $Pin){
        throw ('Release input differs from independently approved bytes: '+[IO.Path]::GetFileName($full))
    }
    $h.Position=0
    return $h
}
function Read-TransitionText([IO.FileStream]$Handle){
    $Handle.Position=0
    $r=[IO.StreamReader]::new($Handle,$script:Utf8,$false,4096,$true)
    try{return $r.ReadToEnd()}finally{$r.Dispose();$Handle.Position=0}
}
function Assert-TransitionVersion([string]$Version){
    if($Version -cnotmatch '\A\d{4}\.\d{2}\.\d{2}\.[1-9]\d{0,8}\z'){throw 'Invalid approved version.'}
    $null=[DateTime]::ParseExact($Version.Substring(0,10),'yyyy.MM.dd',[Globalization.CultureInfo]::InvariantCulture)
}
function Get-TransitionBatAst([string]$Text,[string]$Version){
    if($Text -notmatch '\r\n' -or $Text -match '(?<!\r)\n|\r(?!\n)|\x00' -or -not $Text.StartsWith('@echo off'+$script:CRLF,[StringComparison]::Ordinal)){
        throw 'Template must be an exact Windows CRLF BAT.'
    }
    $release=[regex]::Matches($Text,'(?m)^# CAFE_RELEASE=([0-9.]+)\r$')
    $split=[regex]::Matches($Text,'(?m)^# POWERSHELL_GUI\r\n')
    $head=@(($Text -split '\r\n')|Select-Object -First 32)
    if($release.Count -ne 1 -or $release[0].Groups[1].Value -cne $Version -or $split.Count -ne 1 -or
       ('# CAFE_RELEASE='+$Version) -cnotin $head -or '# CAFE_UPDATE_MANAGED_PROMPT_V1' -cnotin $head -or
       '# CAFE_SHARED_MANAGED_V1' -cnotin $head){throw 'Template version or managed setup markers do not match.'}
    $offset=$split[0].Index+$split[0].Length
    $tokens=$null;$errors=$null
    $ast=[Management.Automation.Language.Parser]::ParseInput($Text.Substring($offset),[ref]$tokens,[ref]$errors)
    if($errors.Count){throw 'Portable launcher embedded PowerShell did not parse.'}
    $catalog=@($ast.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Get-CafeManagedSetupPins'},$true))
    if($catalog.Count -ne 1){throw 'Expected a single reviewed setup catalog.'}
    return @{Offset=$offset;Catalog=$catalog[0]}
}
function Write-TransitionPins([string]$Text,[string]$TemplateVersion,[string]$TargetVersion,[Collections.IDictionary]$Pins){
    $where=Get-TransitionBatAst $Text $TemplateVersion
    $f=$where.Catalog
    if($f.Extent.Text -cnotmatch '\Afunction Get-CafeManagedSetupPins\(\[string\]\$Version\) \{\r\n(?:[ \t]*#[^\r\n]*\r\n)*[ \t]*return \$null\r\n\}\z'){
        throw 'Template already has a policy or an unrecognized catalog shape.'
    }
    $lines=[Collections.Generic.List[string]]::new()
    $lines.Add('function Get-CafeManagedSetupPins([string]$Version) {')
    $lines.Add(('    if($Version -cne ''{0}''){{return}}' -f $TargetVersion))
    $lines.Add('    return @{')
    $lines.Add("        Scheme='GitHubAttestation'")
    foreach($field in $script:Layout.Keys){$lines.Add(("        {0}='{1}'" -f $field,$Pins[$field]))}
    $lines.Add('    }')
    $lines.Add('}')
    $begin=$where.Offset+$f.Extent.StartOffset
    $end=$where.Offset+$f.Extent.EndOffset
    $result=$Text.Substring(0,$begin)+($lines -join $script:CRLF)+$Text.Substring($end)
    $null=Get-TransitionBatAst $result $TemplateVersion
    if($script:Utf8.GetByteCount($result) -gt 1000000){throw 'Portable BAT exceeds the existing Contents API updater limit.'}
    return $result
}
# Bind the approved replacement bytes only in the independently delivered
# seed. The replacement itself never attempts to embed its own digest.
function Write-TransitionSeedTargetPin([string]$Seed,[string]$SeedVersion,[string]$TargetVersion,[string]$TargetSha256){
    if($TargetSha256 -cnotmatch '\A[a-f0-9]{64}\z'){throw 'Missing exact target SHA-256.'}
    Assert-TransitionVersion $TargetVersion
    $insertBefore='            [IO.File]::WriteAllText($temp,$windowsText,(New-Object System.Text.UTF8Encoding($false)))'
    if([regex]::Matches($Seed,[regex]::Escape($insertBefore)).Count -ne 1 -or $Seed.Contains('CAFE_TRANSITION_EXACT_TARGET_V1')){
        throw 'Seed updater structure changed or already has a target pin.'
    }
    $lines=@(
        '            # CAFE_TRANSITION_EXACT_TARGET_V1',
        ('            if($remoteMatch.Groups[1].Value -ceq ''{0}''){{' -f $TargetVersion),
        '                $exactTransitionSha=Get-CafeSetupSha (([Text.UTF8Encoding]::new($false)).GetBytes($windowsText))',
        ('                if($exactTransitionSha -cne ''{0}''){{throw ''Managed Cafe update does not match the independently approved replacement.''}}' -f $TargetSha256),
        '            }'
    )
    $result=$Seed.Replace($insertBefore,($lines -join $script:CRLF)+$script:CRLF+$insertBefore)
    $offerBefore='        $remoteRelease=[version]::Parse($remoteMatch.Groups[1].Value)'
    if([regex]::Matches($result,[regex]::Escape($offerBefore)).Count -ne 1){throw 'Seed offer structure changed.'}
    $offerCheck=@(
        ('        if($remoteMatch.Groups[1].Value -cne ''{0}''){{return}}' -f $TargetVersion),
        '        $exactOfferBytes=([Text.UTF8Encoding]::new($false)).GetBytes($remoteText.Replace("`r`n","`n").Replace("`r","`n").Replace("`n","`r`n"))',
        ('        if((Get-CafeSetupSha $exactOfferBytes) -cne ''{0}''){{throw ''Managed Cafe update does not match the independently approved replacement.''}}' -f $TargetSha256)
    )
    $result=$result.Replace($offerBefore,($offerCheck -join $script:CRLF)+$script:CRLF+$offerBefore)
    $null=Get-TransitionBatAst $result $SeedVersion
    if($script:Utf8.GetByteCount($result) -gt 1000000){throw 'Pinned portable seed exceeds the updater limit.'}
    return $result
}


function Get-TransitionPublicKey([string]$Text){
    # Enforce only a public key. Never accept or export a private key.
    $m=[regex]::Match($Text,'\A<RSAKeyValue>\s*<Modulus>([A-Za-z0-9+/=\s]+)</Modulus>\s*<Exponent>AQAB</Exponent>\s*</RSAKeyValue>\s*\z')
    if(-not $m.Success){return $false}
    try{$b=[Convert]::FromBase64String($m.Groups[1].Value)}catch{return $false}
    return ($b.Length -in @(256,384,512) -and $b[0] -ge 128 -and ($b[-1] -band 1) -eq 1)
}
function Test-TransitionGithubProof([string]$AssetDirectory,$Files,$Plan){
    # Import only the exact previously held/hashed attestation verifier. Call
    # its verification-only blocks, never Invoke-CafeAttestedInstaller or Start.
    $verify=Import-Module (Join-Path $AssetDirectory 'CafeManagedInstallerAttestation.psm1') -DisableNameChecking -PassThru -Force
    $temp=Get-TransitionSafePath ([IO.Path]::GetTempPath().TrimEnd('\')) $true
    $scratch=Join-Path $temp ('CafeTransitionProof-'+[guid]::NewGuid().ToString('N'))
    $created=$false
    try{
        if([IO.Directory]::Exists($scratch)){throw 'Unexpected proof scratch directory.'}
        [void][IO.Directory]::CreateDirectory($scratch)
        $created=$true
        $null=Get-TransitionSafePath $scratch $true
        return (& $verify {
            param($p,$files,$folder,$work)
            $policy=Read-CafeAttestationPolicy $files.Signer $p.To $p.Pins.Installer $p.Pins.Publisher
            if($policy.sourceSha -cne $p.Source -or $policy.signerSha -cne $p.Signer -or
               $policy.verifierSha -cne $p.Pins.Gh -or $policy.rootSha -cne $p.Pins.Root -or $policy.proofSha -cne $p.Pins.Proof){
                return $false
            }
            $gh=Join-Path $folder 'gh.exe'
            $signature=Get-AuthenticodeSignature -LiteralPath $gh
            if($signature.Status -ne 'Valid' -or $signature.SignatureType -ne 'Authenticode' -or -not $signature.SignerCertificate -or
               $signature.SignerCertificate.GetNameInfo([Security.Cryptography.X509Certificates.X509NameType]::SimpleName,$false) -cne 'GitHub, Inc.'){
                return $false
            }
            $args=Get-CafeAttestationArguments $policy (Join-Path $folder 'CafeManagedSetup.exe') (Join-Path $folder 'trusted-root.jsonl') (Join-Path $folder 'setup-proof.jsonl')
            return (Invoke-CafeAttestationVerifier $gh $args $work)
        } $Plan $Files $AssetDirectory $scratch)
    }finally{
        Remove-Module -ModuleInfo $verify -Force
        if($created){
            $item=Get-Item -LiteralPath $scratch -Force
            if($item.Parent.FullName -ine $temp -or $item.Name -cnotmatch '^CafeTransitionProof-[a-f0-9]{32}$' -or
                ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Refusing cleanup outside proof scratch.'}
            Remove-Item -LiteralPath $item.FullName -Recurse -Force
        }
    }
}
function Assert-TransitionRuntimePublished([IO.FileStream]$Evidence,[string]$Tag,[long]$ReleaseId,[string[]]$Names,$RuntimeFiles,$Pins){
    # The release owner must pin these previously authenticated API responses
    # independently of the local artifact directory. A JSON file cannot prove
    # the provenance of itself. These checks compare its exact release inventory.
    $record=Read-TransitionText $Evidence | ConvertFrom-Json -ErrorAction Stop
    if($record -isnot [pscustomobject] -or $record.tag_name -cne $Tag -or
       ($record.id -isnot [int] -and $record.id -isnot [long]) -or $record.id -ne $ReleaseId -or
       $record.url -cne ('https://api.github.com/repos/fabjoncela/Cs-script/releases/'+$ReleaseId) -or
       $record.immutable -isnot [bool] -or -not $record.immutable -or
       $record.draft -isnot [bool] -or $record.draft -or
       $record.prerelease -isnot [bool] -or $record.prerelease -or
       $record.assets -isnot [array] -or $record.assets.Count -ne $Names.Count){
        throw 'Expected the independently approved immutable published .14 release.'
    }
    foreach($name in $Names){
        $key=$script:Runtime14Layout[$name][1]
        $asset=@($record.assets | Where-Object {$_.name -ceq $key})
        if($asset.Count -ne 1 -or $asset[0].state -cne 'uploaded' -or
           ($asset[0].size -isnot [int] -and $asset[0].size -isnot [long]) -or
           $asset[0].size -ne $RuntimeFiles[$name].Length -or $asset[0].digest -cne ('sha256:'+$Pins[$name])){
            throw 'Published .14 asset inventory does not match the independently approved bytes.'
        }
    }
    return $record.id
}

function Get-TransitionRuntime14($Plan,$Handles){
    $reuse=$Plan.Runtime14
    $pins=$reuse.Pins
    if($Plan.From -cne '2026.12.19.14' -or $Plan.To -cne '2026.12.19.15' -or
       $pins.Count -ne $script:Runtime14Layout.Count){throw 'This setup path is only for .15 with the approved .14 core runtime.'}
    foreach($name in $script:Runtime14Layout.Keys){
        if($name -cnotin $pins.Keys -or $pins[$name] -isnot [string] -or $pins[$name] -cnotmatch '\A[a-f0-9]{64}\z'){
            throw 'Missing independently approved .14 runtime or shared-entry input.'
        }
    }
    if($pins.Publisher -cne $Plan.Pins.Publisher){throw 'Setup and reused .14 runtime must have the same independently approved publisher.'}
    $runtime=Get-TransitionSafePath $reuse.RuntimeDirectory $true
    $shared=Get-TransitionSafePath $reuse.SharedEntryDirectory $true
    if($runtime -ieq $shared){throw 'Runtime and shared-entry must have separate approved release directories.'}
    $locked=@{}
    foreach($name in $script:Runtime14Layout.Keys){
        $spec=$script:Runtime14Layout[$name]
        $dir=if($spec[0] -ceq 'runtime'){$runtime}else{$shared}
        $path=switch -CaseSensitive ($name) {
            'RuntimeRelease' {$reuse.RuntimeReleaseEvidence}
            'SharedEntryRelease' {$reuse.SharedEntryReleaseEvidence}
            default {Join-Path $dir $spec[1]}
        }
        $locked[$name]=Hold-TransitionInput $path $spec[2] $pins[$name] $Handles
    }
    $runtimeTag='cafe-core-runtime-v2026.12.19.14'
    $sharedTag='cafe-shared-entry-v2026.12.19.14'
    $runtimeId=Assert-TransitionRuntimePublished $locked.RuntimeRelease $runtimeTag 489311513 @('Manifest','Signature','Package','Publisher') $locked $pins
    $sharedId=Assert-TransitionRuntimePublished $locked.SharedEntryRelease $sharedTag 489311602 @('SharedManifest','SharedSignature','SharedCore','SharedResolver') $locked $pins
    $managed=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..\home-remote\managed'))
    $public=Join-Path $runtime 'publisher-key.xml'
    $manifest=& (Join-Path $managed 'Release-Package.ps1') -CoreOnly -ReleaseDirectory $runtime -PublicKeyPath $public -ExpectedTag $runtimeTag
    if($manifest.version -cne '2026.12.19.14' -or $manifest.distribution -cne 'InternetCafe' -or
       $manifest.files.Count -ne 1 -or $manifest.files[0].name -cne 'cafe.bat'){
        throw 'Unexpected signed .14 core runtime.'
    }
    $profileVerifier=Import-Module (Join-Path $managed 'CafeManagedBootstrapProvision.psm1') -DisableNameChecking -PassThru
    $profile=& $profileVerifier {
        param($dir,$key,$pin)
        Test-CafeManagedBootstrapBundle -BundleDirectory $dir -PublicKeyPath $key -PublisherKeySha256 $pin
    } $shared $public $pins.Publisher
    if($profile.profile -cne 'shared-entry'){throw 'The .14 bootstrap does not have the signed shared-entry profile.'}
    # Match the runtime's pinned resolver to the verified .14 generation, just
    # as the fleet-bundle verifier does. Read the ZIP without extracting it.
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip=[IO.Compression.ZipFile]::OpenRead((Join-Path $runtime 'cafe-core-runtime.zip'))
    try{
        $entry=$zip.GetEntry('cafe.bat')
        if(-not $entry){throw 'Signed .14 launcher is missing.'}
        $reader=[IO.StreamReader]::new($entry.Open(),$script:Utf8)
        try{$header=for($n=0;$n -lt 32 -and -not $reader.EndOfStream;$n++){$reader.ReadLine()}}
        finally{$reader.Dispose()}
        if(-not ($header -cmatch ('\x24pin='''+$pins.SharedResolver+''''))){
            throw 'The signed .14 runtime and shared-entry resolver do not form one generation.'
        }
    }finally{$zip.Dispose()}
    return [ordered]@{
        version='2026.12.19.14';distribution='InternetCafe';profile='shared-entry'
        runtimeTag=$runtimeTag;runtimeReleaseId=$runtimeId;sharedEntryTag=$sharedTag;sharedEntryReleaseId=$sharedId
        launcherSha256=$manifest.files[0].sha256;approvedPins=$pins
    }
}

function Assert-TransitionInstallerRuntime14([IO.FileStream]$Installer,$Runtime){
    # This is an attested, pinned .NET Framework installer whose metadata alone
    # can be inspected. Never import by executable load or invoke a member.
    $Installer.Position=0
    $digest=Get-TransitionDigest $Installer
    $Installer.Position=0
    $assembly=$script:Runtime14InstallerMetadata[$digest]
    if(-not $assembly){
        $reader=[IO.BinaryReader]::new($Installer,$script:Utf8,$true)
        try{
            # .NET Framework won't load a different assembly bearing the same
            # identity in this reflection-only context. Reuse only metadata of
            # the exact same SHA; different candidates need a fresh process.
            $assembly=[Reflection.Assembly]::ReflectionOnlyLoad($reader.ReadBytes([int]$Installer.Length))
            $script:Runtime14InstallerMetadata[$digest]=$assembly
        }finally{$reader.Dispose();$Installer.Position=0}
    }
    $type=$assembly.GetType('SetupPayload',$true,$false)
    $flags=[Reflection.BindingFlags]'NonPublic,Static'
    if($type.GetField('Version',$flags).GetRawConstantValue() -cne $Runtime.version -or
       $type.GetField('Publisher',$flags).GetRawConstantValue() -cne $Runtime.approvedPins.Publisher -or
       $type.GetField('ProvisionForeground',$flags).GetRawConstantValue() -ne $true){
        throw 'The .15 installer was not built for the approved .14 foreground setup profile.'
    }
    # The reviewed installer numbers these fixed names in the same sorted order.
    $paths=@(
        'generation/cafe-bootstrap.manifest.json','generation/cafe-bootstrap.manifest.sig',
        'generation/CafeManagedCore.psm1','generation/Resolve-CafeSharedEntry.ps1',
        'home-remote/managed/CafeManagedBootstrapProvision.psm1','home-remote/managed/CafeManagedCore.psm1','home-remote/managed/CafeManagedGitHub.psm1',
        'launcher/managed/CafeManagedCoreLaunchProvision.psm1','launcher/managed/CafeManagedCoreLaunchUpdate.psm1','launcher/managed/CafeManagedCoreUpdate.psm1',
        'launcher/managed/CafeManagedFirstInstall.psm1','launcher/managed/CafeManagedShortcut.psm1','launcher/managed/Install-CafeFleetCore.ps1',
        'launcher/managed/Stage-CafeManagedCoreLaunchUpdate.ps1','launcher/managed/Update-CafeFleetCore.ps1','publisher-key.xml',
        'runtime/cafe-core-runtime.manifest.json','runtime/cafe-core-runtime.manifest.sig','runtime/cafe-core-runtime.zip'
    ) | Sort-Object
    $resourceNames=@($assembly.GetManifestResourceNames())
    if($resourceNames.Count -ne $paths.Count){throw 'Unexpected .15 installer embedded inventory.'}
    $matched=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    for($i=0;$i -lt $paths.Count;$i++){
        $name='Cafe.Bundle.'+$i
        if($name -cnotin $resourceNames -or
           $assembly.GetManifestResourceInfo($name).ResourceLocation -ne ([Reflection.ResourceLocation]'Embedded,ContainedInManifestFile')){
            throw 'Unexpected .15 installer embedded resource.'
        }
        $keys=@($script:Runtime14Layout.Keys | Where-Object {
            $spec=$script:Runtime14Layout[$_]
            $filename=if($_ -ceq 'Publisher'){$spec[1]}else{$spec[0]+'/'+$spec[1]}
            $paths[$i] -ceq $filename
        })
        $runtimeVerifier=$paths[$i] -ceq 'home-remote/managed/CafeManagedCore.psm1'
        if($keys.Count -ne 1 -and -not $runtimeVerifier){continue}
        $resource=$assembly.GetManifestResourceStream($name)
        if(-not $resource){throw 'Approved .14 installer resource was not embedded.'}
        try{
            if($runtimeVerifier){
                if($resource.Length -lt 1 -or $resource.Length -gt 256KB){throw 'Unexpected installed core verifier size.'}
                $text=[IO.StreamReader]::new($resource,$script:Utf8,$false,4096,$true)
                try{$normalized=$text.ReadToEnd().Replace(([string][char]13+[char]10),[string][char]10)}
                finally{$text.Dispose()}
                if((Get-TransitionDigest ($script:Utf8.GetBytes($normalized))) -cne $Runtime.approvedPins.SharedCore){
                    throw 'Installed core verifier does not match the signed .14 shared-entry verifier.'
                }
                continue
            }
            $key=$keys[0]
            if(-not $matched.Add($key)){throw 'Duplicate signed runtime/profile resource in setup.'}
            if($resource.Length -gt $script:Runtime14Layout[$key][2] -or
               (Get-TransitionDigest $resource) -cne $Runtime.approvedPins[$key]){
                throw 'The .15 installer does not embed the exact approved .14 runtime/profile bytes.'
            }
        }finally{$resource.Dispose()}
    }
    if($matched.Count -ne 8){throw 'The .15 installer is missing signed runtime/profile assets.'}
}
function Write-TransitionOutput([string]$Destination,[string]$Seed,[string]$Target,$Catalog){
    $parent=[IO.Path]::GetDirectoryName($Destination)
    $stage=Join-Path $parent ('.CafeTransition-'+[guid]::NewGuid().ToString('N'))
    $files=[Collections.Generic.List[string]]::new()
    $dirs=[Collections.Generic.List[string]]::new()
    $created=$false
    try{
        if([IO.Directory]::Exists($stage)){throw 'Unexpected transition stage.'}
        [void][IO.Directory]::CreateDirectory($stage)
        $created=$true
        $null=Get-TransitionSafePath $stage $true
        foreach($kind in @('seed','target')){
            $dir=Join-Path $stage $kind
            [void][IO.Directory]::CreateDirectory($dir)
            $dirs.Add($dir)
        }
        foreach($entry in @(@('seed\cafe.bat',$Seed),@('target\cafe.bat',$Target),@('catalog.json',($Catalog|ConvertTo-Json -Depth 6)))){
            $path=Join-Path $stage $entry[0]
            $f=[IO.FileStream]::new($path,'CreateNew','Write','None')
            $files.Add($path)
            try{$b=$script:Utf8.GetBytes($entry[1]);$f.Write($b,0,$b.Length);$f.Flush($true)}finally{$f.Dispose()}
        }
        [IO.Directory]::Move($stage,$Destination)
        $created=$false
    }finally{
        if($created){
            $null=Get-TransitionSafePath $stage $true
            foreach($path in $files){[IO.File]::Delete($path)}
            for($i=$dirs.Count-1;$i -ge 0;$i--){[IO.Directory]::Delete($dirs[$i],$false)}
            [IO.Directory]::Delete($stage,$false)
        }
    }
}
function Invoke-CafeTransitionBuild($Plan,[scriptblock]$Verify){
    Assert-TransitionVersion $Plan.From
    Assert-TransitionVersion $Plan.To
    if([Version]$Plan.From -ge [Version]$Plan.To){throw 'Target must be strictly newer than the seed.'}
    if($Plan.Pins.Count -ne $script:Layout.Count){throw 'Need exactly eight independently approved setup hashes.'}
    foreach($name in $script:Layout.Keys){
        if($name -cnotin $Plan.Pins.Keys -or $Plan.Pins[$name] -isnot [string] -or $Plan.Pins[$name] -cnotmatch '\A[a-f0-9]{64}\z'){
            throw 'Missing independently approved setup input.'
        }
    }
    if($Plan.Source -cnotmatch '\A[a-f0-9]{40}\z' -or $Plan.Signer -cnotmatch '\A[a-f0-9]{40}\z'){throw 'Need independently approved workflow commits.'}
    $destination=Get-TransitionSafePath $Plan.Output $true -AllowAbsent
    if([IO.Directory]::Exists($destination) -or [IO.File]::Exists($destination)){throw 'Choose a new output directory.'}
    $repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..')).TrimEnd('\')
    if($destination -ieq $repo -or $destination.StartsWith(($repo+'\'),[StringComparison]::OrdinalIgnoreCase)){
        throw 'Transition output must be outside the reviewed source checkout.'
    }
    $assets=Get-TransitionSafePath $Plan.Assets $true
    $held=[Collections.Generic.List[IO.FileStream]]::new()
    try{
        $files=@{}
        foreach($name in $script:Layout.Keys){
            $spec=$script:Layout[$name]
            $files[$name]=Hold-TransitionInput (Join-Path $assets $spec[0]) $spec[1] $Plan.Pins[$name] $held
        }
        if(-not (Get-TransitionPublicKey (Read-TransitionText $files.Publisher))){throw 'Expected public-only Cafe publisher bytes.'}
        $seedFile=Hold-TransitionInput $Plan.Seed 1000000 $Plan.SeedPin $held
        $targetFile=Hold-TransitionInput $Plan.Target 1000000 $Plan.TargetPin $held
        $seed=Write-TransitionPins (Read-TransitionText $seedFile) $Plan.From $Plan.To $Plan.Pins
        $target=Write-TransitionPins (Read-TransitionText $targetFile) $Plan.To $Plan.To $Plan.Pins
        $targetDigest=Get-TransitionDigest ($script:Utf8.GetBytes($target))
        $seed=Write-TransitionSeedTargetPin $seed $Plan.From $Plan.To $targetDigest
        $verified=& $Verify $assets $files $Plan
        if($verified -isnot [bool] -or -not $verified){throw 'Exact GitHub setup provenance did not verify.'}
        if($Plan.ContainsKey('Runtime14')){
            $runtime=Get-TransitionRuntime14 $Plan $held
            Assert-TransitionInstallerRuntime14 $files.Installer $runtime
            $catalog=[ordered]@{
                schema=2;scheme='GitHubAttestation';reviewOnly=$true;seedVersion=$Plan.From;targetVersion=$Plan.To
                setupTag=('cafe-managed-setup-v'+$Plan.To);workflowSourceCommit=$Plan.Source;workflowSignerCommit=$Plan.Signer
                seedTemplateSha256=$Plan.SeedPin;targetPortableTemplateSha256=$Plan.TargetPin;setupPins=$Plan.Pins
                reusedRuntime=$runtime
                portableSeedSha256=(Get-TransitionDigest ($script:Utf8.GetBytes($seed)))
                portableTargetSha256=$targetDigest
            }
            Write-TransitionOutput $destination $seed $target $catalog
            return [pscustomobject]@{Status='PreparedForReview';SeedVersion=$Plan.From;TargetVersion=$Plan.To;SignedRuntimeVersion=$runtime.version;
                PortableSeedSha256=$catalog.portableSeedSha256;PortableTargetSha256=$catalog.portableTargetSha256}
        }
        $catalog=[ordered]@{
            schema=1;scheme='GitHubAttestation';reviewOnly=$true;seedVersion=$Plan.From;targetVersion=$Plan.To
            setupTag=('cafe-managed-setup-v'+$Plan.To);workflowSourceCommit=$Plan.Source;workflowSignerCommit=$Plan.Signer
            seedTemplateSha256=$Plan.SeedPin;targetSignedRuntimeBatSha256=$Plan.TargetPin;setupPins=$Plan.Pins
            portableSeedSha256=(Get-TransitionDigest ($script:Utf8.GetBytes($seed)))
            portableTargetSha256=$targetDigest
        }
        Write-TransitionOutput $destination $seed $target $catalog
        [pscustomobject]@{Status='PreparedForReview';SeedVersion=$Plan.From;TargetVersion=$Plan.To;
            PortableSeedSha256=$catalog.portableSeedSha256;PortableTargetSha256=$catalog.portableTargetSha256}
    }finally{foreach($handle in $held){$handle.Dispose()}}
}
function New-CafeManagedTransitionRelease {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$SeedTemplate,
        [Parameter(Mandatory)][string]$SeedVersion,
        [Parameter(Mandatory)][string]$IndependentlyApprovedSeedTemplateSha256,
        [Parameter(Mandatory)][string]$TargetRuntimeBatTemplate,
        [Parameter(Mandatory)][string]$TargetVersion,
        [Parameter(Mandatory)][string]$ApprovedSignedRuntimeBatSha256,
        [Parameter(Mandatory)][string]$SetupAssetDirectory,
        [Parameter(Mandatory)][hashtable]$IndependentlyApprovedSetupPins,
        [Parameter(Mandatory)][string]$ApprovedSourceCommit,
        [Parameter(Mandatory)][string]$ApprovedSignerCommit,
        [Parameter(Mandatory)][string]$OutputDirectory,
        [Parameter(Mandatory)][switch]$ReleaseInputsIndependentlyApproved
    )
    if(-not $ReleaseInputsIndependentlyApproved){throw 'Independent release owner approval is required.'}
    $plan=@{Seed=$SeedTemplate;From=$SeedVersion;SeedPin=$IndependentlyApprovedSeedTemplateSha256;
        Target=$TargetRuntimeBatTemplate;To=$TargetVersion;TargetPin=$ApprovedSignedRuntimeBatSha256;
        Assets=$SetupAssetDirectory;Pins=$IndependentlyApprovedSetupPins;Source=$ApprovedSourceCommit;Signer=$ApprovedSignerCommit;Output=$OutputDirectory}
    return (Invoke-CafeTransitionBuild $plan (Get-Item Function:Test-TransitionGithubProof).ScriptBlock)
}

function New-CafeManagedTransitionReleaseWithRuntime14 {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$SeedTemplate,
        [Parameter(Mandatory)][string]$IndependentlyApprovedSeedTemplateSha256,
        [Parameter(Mandatory)][string]$TargetPortableTemplate,
        [Parameter(Mandatory)][string]$IndependentlyApprovedTargetPortableTemplateSha256,
        [Parameter(Mandatory)][string]$SetupAssetDirectory,
        [Parameter(Mandatory)][hashtable]$IndependentlyApprovedSetupPins,
        [Parameter(Mandatory)][string]$ApprovedSourceCommit,
        [Parameter(Mandatory)][string]$ApprovedSignerCommit,
        [Parameter(Mandatory)][string]$RuntimeAssetDirectory,
        [Parameter(Mandatory)][string]$SharedEntryAssetDirectory,
        [Parameter(Mandatory)][string]$RuntimeReleaseEvidencePath,
        [Parameter(Mandatory)][string]$SharedEntryReleaseEvidencePath,
        [Parameter(Mandatory)][hashtable]$IndependentlyApprovedRuntimePins,
        [Parameter(Mandatory)][string]$OutputDirectory,
        [Parameter(Mandatory)][switch]$ReleaseInputsIndependentlyApproved
    )
    if(-not $ReleaseInputsIndependentlyApproved){throw 'Independent release owner approval is required.'}
    $plan=@{Seed=$SeedTemplate;From='2026.12.19.14';SeedPin=$IndependentlyApprovedSeedTemplateSha256;
        Target=$TargetPortableTemplate;To='2026.12.19.15';TargetPin=$IndependentlyApprovedTargetPortableTemplateSha256;
        Assets=$SetupAssetDirectory;Pins=$IndependentlyApprovedSetupPins;Source=$ApprovedSourceCommit;Signer=$ApprovedSignerCommit;Output=$OutputDirectory
        Runtime14=@{RuntimeDirectory=$RuntimeAssetDirectory;SharedEntryDirectory=$SharedEntryAssetDirectory;
            RuntimeReleaseEvidence=$RuntimeReleaseEvidencePath;SharedEntryReleaseEvidence=$SharedEntryReleaseEvidencePath;Pins=$IndependentlyApprovedRuntimePins}}
    return (Invoke-CafeTransitionBuild $plan (Get-Item Function:Test-TransitionGithubProof).ScriptBlock)
}
Export-ModuleMember -Function New-CafeManagedTransitionRelease,New-CafeManagedTransitionReleaseWithRuntime14
