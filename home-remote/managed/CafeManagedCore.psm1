# Offline staging and pointer storage. Never runs a BAT, restarts an agent, or contacts a server.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)
$script:PackageLimit=16MB
$script:FileLimits=@{'cafe.bat'=4MB;'HomeRemote.ps1'=2MB}

function New-CafeManagedResult {
    param([string]$Status,[string]$Version,$Release,[bool]$Confirmed=$false,[string]$HighWaterVersion)
    [pscustomobject]@{
        Status=$Status;Version=$Version;Confirmed=$Confirmed;HighWaterVersion=$HighWaterVersion
        LauncherPath=if($Release){$Release.LauncherPath}else{$null}
        LauncherSha256=if($Release){$Release.LauncherSha256}else{$null}
        AgentPath=if($Release){$Release.AgentPath}else{$null}
    }
}

function Get-CafeManagedVersion([string]$Version) {
    if($Version -cnotmatch '\A([0-9]{4}\.[0-9]{2}\.[0-9]{2})\.[1-9][0-9]{0,8}\z'){throw 'Invalid release version.'}
    $date=$Matches[1]
    $null=[datetime]::ParseExact($date,'yyyy.MM.dd',[Globalization.CultureInfo]::InvariantCulture)
    return [version]::Parse($Version)
}

function Get-CafeManagedLocalPath([string]$Path) {
    if($Path -cnotmatch '^[A-Za-z]:\\[^:\r\n<>|*?"]+$'){throw 'Expected a local drive-qualified path.'}
    $full=[IO.Path]::GetFullPath($Path)
    $anchor=[IO.Path]::GetPathRoot($full)
    if([IO.DriveInfo]::new($anchor).DriveType -ne [IO.DriveType]::Fixed){throw 'Expected a fixed local drive.'}
    if($full.TrimEnd('\') -ceq $anchor.TrimEnd('\')){throw 'A drive root is not a managed store.'}
    return $full.TrimEnd('\')
}

function Assert-CafeManagedPath([string]$Path,[switch]$Directory,[switch]$MayBeMissing) {
    # Reject redirects in the entire parent chain, not just the final name.
    $cursor=$Path
    while($cursor){
        $exists=$true
        try{$attributes=[IO.File]::GetAttributes($cursor)}
        catch [IO.FileNotFoundException] {$exists=$false}
        catch [IO.DirectoryNotFoundException] {$exists=$false}
        if(-not $exists){
            if(-not $MayBeMissing){throw 'Managed item missing.'}
        }else{
            if($attributes -band [IO.FileAttributes]::ReparsePoint){throw 'Redirected managed paths are not supported.'}
            $isDirectory=[bool]($attributes -band [IO.FileAttributes]::Directory)
            if($isDirectory -ne ($Directory.IsPresent -or $cursor -cne $Path)){throw 'Invalid managed item type.'}
        }
        $cursor=[IO.Path]::GetDirectoryName($cursor)
    }
}

function Get-CafeManagedRoot([string]$Root) {
    $full=Get-CafeManagedLocalPath $Root
    Assert-CafeManagedPath $full -Directory
    return $full
}

function Read-CafeManagedBytes([string]$Path,[long]$Maximum) {
    Assert-CafeManagedPath $Path
    $stream=[IO.FileStream]::new($Path,[IO.FileMode]::Open,[IO.FileAccess]::Read,([IO.FileShare]::Read -bor [IO.FileShare]::Delete))
    try{
        if($stream.Length -lt 1 -or $stream.Length -gt $Maximum){throw 'Invalid managed item length.'}
        return ,(Read-CafeManagedExactStream $stream ([int]$stream.Length))
    }finally{$stream.Dispose()}
}

function Read-CafeManagedExactStream($Stream,[int]$Length) {
    $result=[byte[]]::new($Length)
    $offset=0
    while($offset -lt $Length){
        $count=$Stream.Read($result,$offset,$Length-$offset)
        if($count -le 0){throw 'Truncated managed item.'}
        $offset+=$count
    }
    if($Stream.ReadByte() -ne -1){throw 'Managed item exceeds its declared length.'}
    return ,$result
}

function Get-CafeManagedSHA([byte[]]$Bytes) {
    $hash=[Security.Cryptography.SHA256]::Create()
    try{return [BitConverter]::ToString($hash.ComputeHash($Bytes)).Replace('-','').ToLowerInvariant()}
    finally{$hash.Dispose()}
}

function Test-CafeManagedFields($Object,[string[]]$Fields) {
    if($Object -isnot [pscustomobject]){return $false}
    $names=@($Object.PSObject.Properties.Name)
    if($names.Count -ne $Fields.Count){return $false}
    foreach($name in $Fields){if($name -cnotin $names){return $false}}
    return $true
}

function Test-CafeManagedInteger($Value,[long]$Min,[long]$Max) {
    return (($Value -is [int] -or $Value -is [long]) -and $Value -ge $Min -and $Value -le $Max)
}

function Get-CafeManagedPublicKey([string]$Root) {
    $bytes=Read-CafeManagedBytes (Join-Path $Root 'publisher-key.xml') 8KB
    $settings=[Xml.XmlReaderSettings]::new()
    $settings.DtdProcessing=[Xml.DtdProcessing]::Prohibit
    $settings.XmlResolver=$null
    $stream=[IO.MemoryStream]::new($bytes,$false)
    $reader=[Xml.XmlReader]::Create($stream,$settings)
    try{
        $document=[Xml.XmlDocument]::new()
        $document.XmlResolver=$null
        $document.Load($reader)
        $node=$document.DocumentElement
        $items=@($node.ChildNodes | Where-Object {$_.NodeType -eq [Xml.XmlNodeType]::Element})
        if($node.Name -cne 'RSAKeyValue' -or $node.Attributes.Count -ne 0 -or
           $items.Count -ne 2 -or $items[0].Name -cne 'Modulus' -or $items[1].Name -cne 'Exponent' -or
           $items[0].Attributes.Count -ne 0 -or $items[1].Attributes.Count -ne 0 -or
           $items[0].InnerXml -cne $items[0].InnerText -or $items[1].InnerText -cne 'AQAB' -or
           $items[1].InnerXml -cne 'AQAB'){throw 'Expected RSA public key XML.'}
        $modulus=[Convert]::FromBase64String($items[0].InnerText)
        if($modulus.Length -notin @(256,384,512) -or $modulus[0] -lt 128 -or
           ($modulus[$modulus.Length-1] -band 1) -ne 1){throw 'Unsupported RSA public key.'}
        $parameters=[Security.Cryptography.RSAParameters]::new()
        $parameters.Modulus=$modulus
        $parameters.Exponent=[byte[]]@(1,0,1)
        $key=[Security.Cryptography.RSA]::Create()
        try{$key.ImportParameters($parameters);return $key}
        catch{$key.Dispose();throw}
    }finally{$reader.Dispose();$stream.Dispose()}
}

function Assert-CafeManagedJsonKeys([string]$Raw,[hashtable]$Counts) {
    # ConvertFrom-Json on Windows PowerShell can collapse duplicate keys.
    # Manifest/pointer keys are simple ASCII tokens; reject duplicate or escaped names.
    $seen=@{}
    foreach($m in [regex]::Matches($Raw,'"(?:[^"\\]|\\.)*"\s*:',[Text.RegularExpressions.RegexOptions]::CultureInvariant)){
        $spelling=$m.Value.Substring(1,$m.Value.LastIndexOf('"')-1)
        if($spelling -cnotin $Counts.Keys){throw 'Unexpected managed field spelling.'}
        $seen[$spelling]=[int]$seen[$spelling]+1
    }
    foreach($name in $Counts.Keys){
        if([int]$seen[$name] -ne $Counts[$name]){throw 'Unexpected managed field count.'}
    }
}

function Read-CafeManagedManifest([byte[]]$Manifest,[byte[]]$Signature,$Key,[switch]$CoreOnly) {
    if($Signature.Length -ne ($Key.KeySize / 8) -or -not $Key.VerifyData($Manifest,$Signature,[Security.Cryptography.HashAlgorithmName]::SHA256,[Security.Cryptography.RSASignaturePadding]::Pkcs1)){
        throw 'Managed manifest signature does not verify.'
    }
    return (Read-CafeManagedManifestPayload $Manifest -CoreOnly:$CoreOnly)
}

# Internal parser only: callers must authenticate the manifest first.
function Read-CafeManagedManifestPayload([byte[]]$Manifest,[switch]$CoreOnly) {
    $raw=$script:Utf8.GetString($Manifest)
    $names=@(if($CoreOnly){'cafe.bat'}else{'cafe.bat';'HomeRemote.ps1'})
    $schema=if($CoreOnly){2}else{1}
    $fields=@('schema','version','packageSha256','packageBytes','files')
    $counts=@{schema=1;version=1;packageSha256=1;packageBytes=1;files=1;name=$names.Count;sha256=$names.Count;bytes=$names.Count}
    if($CoreOnly){$fields+='distribution';$counts.distribution=1}
    Assert-CafeManagedJsonKeys $raw $counts
    if(-not $raw.TrimStart().StartsWith('{')){throw 'Expected a managed manifest object.'}
    $metadata=ConvertFrom-Json -InputObject $raw -ErrorAction Stop
    if(-not (Test-CafeManagedFields $metadata $fields) -or
       -not (Test-CafeManagedInteger $metadata.schema $schema $schema) -or
       ($CoreOnly -and ($metadata.distribution -isnot [string] -or $metadata.distribution -cne 'InternetCafe')) -or $metadata.version -isnot [string] -or
       $metadata.packageSha256 -isnot [string] -or $metadata.packageSha256 -cnotmatch '^[a-f0-9]{64}$' -or
       -not (Test-CafeManagedInteger $metadata.packageBytes 1 $script:PackageLimit) -or
       $metadata.files -isnot [array] -or $metadata.files.Count -ne $names.Count){throw 'Invalid managed manifest.'}
    $null=Get-CafeManagedVersion $metadata.version
    $files=@{}
    foreach($entry in $metadata.files){
        if(-not (Test-CafeManagedFields $entry @('name','sha256','bytes')) -or
           $entry.name -isnot [string] -or $entry.name -cnotin $names -or
           $files.ContainsKey($entry.name) -or $entry.sha256 -isnot [string] -or
           $entry.sha256 -cnotmatch '^[a-f0-9]{64}$' -or
           -not (Test-CafeManagedInteger $entry.bytes 1 $script:FileLimits[$entry.name])){throw 'Invalid managed file record.'}
        $files[$entry.name]=$entry
    }
    return @{Version=$metadata.version;PackageBytes=$metadata.packageBytes;PackageSHA=$metadata.packageSha256;Files=$files;CoreOnly=[bool]$CoreOnly}
}

function Assert-CafeManagedPair($Metadata,$Files) {
    foreach($name in $Metadata.Files.Keys){
        if($Files[$name] -isnot [byte[]] -or $Files[$name].Length -ne $Metadata.Files[$name].bytes -or
           (Get-CafeManagedSHA $Files[$name]) -cne $Metadata.Files[$name].sha256){throw 'Managed pair hash mismatch.'}
    }
    $launcher=$script:Utf8.GetString($Files['cafe.bat'])
    if($launcher -match '(?<!\r)\n|\r(?!\n)'){throw 'Launcher must use Windows CRLF.'}
    $header=@(($launcher -split '\r\n') | Select-Object -First 32)
    if($header[0] -cne '@echo off' -or '# POWERSHELL_GUI' -cnotin $header -or '# CAFE_HOME_REMOTE_V1' -cnotin $header){
        throw 'Unexpected managed launcher header.'
    }
    $release=[regex]::Matches($launcher,'(?m)^# CAFE_RELEASE=([0-9.]+)\r$')
    $pin=[regex]::Matches($launcher,"(?m)^function Get-CafeHomeRemotePackageHash \{\r\n    return '([a-f0-9]{64})'\r\n\}\r$")
    if($release.Count -ne 1 -or ('# CAFE_RELEASE='+$Metadata.Version) -cnotin $header -or
       $release[0].Groups[1].Value -cne $Metadata.Version){throw 'Managed launcher version does not match.'}
    if($Metadata.CoreOnly){
        if('# CAFE_SHARED_MANAGED_V1' -cnotin $header){throw 'Core launcher lacks the managed entry.'}
    }elseif($pin.Count -ne 1 -or $pin[0].Groups[1].Value -cne $Metadata.Files['HomeRemote.ps1'].sha256){
        throw 'Managed launcher agent pin does not match.'
    }
}

function Read-CafeManagedPackage([byte[]]$Package,$Metadata) {
    if($Package.Length -ne $Metadata.PackageBytes -or (Get-CafeManagedSHA $Package) -cne $Metadata.PackageSHA){
        throw 'Managed package hash mismatch.'
    }
    Add-Type -AssemblyName System.IO.Compression
    $memory=[IO.MemoryStream]::new($Package,$false)
    $archive=$null
    try{
        $archive=[IO.Compression.ZipArchive]::new($memory,[IO.Compression.ZipArchiveMode]::Read,$false)
        if($archive.Entries.Count -ne $Metadata.Files.Count){throw 'Unexpected managed ZIP entry count.'}
        $files=@{}
        foreach($item in $archive.Entries){
            $name=$item.FullName
            $bits=$item.ExternalAttributes
            if($name -cnotin $Metadata.Files.Keys -or $files.ContainsKey($name) -or
               ($bits -band 0xf0000000) -notin @(0,(-2147483648)) -or ($bits -band 0x410) -ne 0 -or
               $item.Length -ne $Metadata.Files[$name].bytes){throw 'Unexpected managed ZIP entry.'}
            $stream=$item.Open()
            try{$files[$name]=Read-CafeManagedExactStream $stream ([int]$item.Length)}
            finally{$stream.Dispose()}
        }
        Assert-CafeManagedPair $Metadata $files
        return $files
    }finally{
        if($archive){$archive.Dispose()}
        $memory.Dispose()
    }
}

function Get-CafeManagedVerifiedRelease([string]$Root,[string]$Version,$Key,[switch]$CoreOnly) {
    $null=Get-CafeManagedVersion $Version
    $dir=Join-Path (Join-Path $Root 'versions') $Version
    Assert-CafeManagedPath $dir -Directory
    $manifest=Read-CafeManagedBytes (Join-Path $dir 'manifest.json') 8KB
    $signature=Read-CafeManagedBytes (Join-Path $dir 'manifest.sig') 512
    $metadata=Read-CafeManagedManifest $manifest $signature $Key -CoreOnly:$CoreOnly
    if($metadata.Version -cne $Version){throw 'Stored version mismatch.'}
    $launcher=Join-Path $dir 'cafe.bat'
    $agent=$null
    $pair=@{}
    foreach($name in $metadata.Files.Keys){$pair[$name]=Read-CafeManagedBytes (Join-Path $dir $name) $script:FileLimits[$name]}
    $agentFile=Join-Path $dir 'HomeRemote.ps1'
    if($CoreOnly){
        if(Test-CafeManagedExists $agentFile){throw 'Core-only release contains a Home Agent.'}
    }else{$agent=$agentFile}
    Assert-CafeManagedPair $metadata $pair
    return @{Version=$Version;LauncherPath=$launcher;LauncherSha256=$metadata.Files['cafe.bat'].sha256;AgentPath=$agent;PackageSHA=$metadata.PackageSHA}
}

function Enter-CafeManagedLock([string]$Root) {
    $path=Join-Path $Root 'update.lock'
    Assert-CafeManagedPath $path -MayBeMissing
    return [IO.FileStream]::new($path,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
}

function Test-CafeManagedExists([string]$Path) {
    try{$null=[IO.File]::GetAttributes($Path);return $true}
    catch [IO.FileNotFoundException] {return $false}
    catch [IO.DirectoryNotFoundException] {return $false}
}

function Read-CafeManagedPointer([string]$Root) {
    $path=Join-Path $Root 'current.json'
    if(-not (Test-CafeManagedExists $path)){return $null}
    $raw=$script:Utf8.GetString((Read-CafeManagedBytes $path 4096))
    Assert-CafeManagedJsonKeys $raw @{schema=1;version=1;previous=1;highWater=1;confirmed=1}
    if(-not $raw.TrimStart().StartsWith('{')){throw 'Expected a managed pointer object.'}
    $pointer=ConvertFrom-Json -InputObject $raw -ErrorAction Stop
    if(-not (Test-CafeManagedFields $pointer @('schema','version','previous','highWater','confirmed')) -or
       -not (Test-CafeManagedInteger $pointer.schema 1 1) -or
       $pointer.version -isnot [string] -or $pointer.highWater -isnot [string] -or
       $pointer.confirmed -isnot [bool]){throw 'Invalid managed pointer.'}
    $currentOrder=Get-CafeManagedVersion $pointer.version
    if((Get-CafeManagedVersion $pointer.highWater) -lt $currentOrder){throw 'Invalid managed high-water version.'}
    if($null -ne $pointer.previous -and ($pointer.previous -isnot [string] -or
       (Get-CafeManagedVersion $pointer.previous) -ge $currentOrder)){throw 'Invalid managed previous version.'}
    return $pointer
}

function Write-CafeManagedPointer([string]$Root,[hashtable]$Pointer) {
    $path=Join-Path $Root 'current.json'
    Assert-CafeManagedPath $path -MayBeMissing
    $temp=Join-Path $Root ('current.'+[guid]::NewGuid().ToString('N')+'.tmp')
    try{
        $serialized=$script:Utf8.GetBytes((ConvertTo-Json -InputObject $Pointer -Compress))
        $stream=[IO.FileStream]::new($temp,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        try{$stream.Write($serialized,0,$serialized.Length);$stream.Flush($true)}
        finally{$stream.Dispose()}
        if(Test-CafeManagedExists $path){[IO.File]::Replace($temp,$path,[NullString]::Value)}
        else{[IO.File]::Move($temp,$path)}
    }finally{if([IO.File]::Exists($temp)){[IO.File]::Delete($temp)}}
}

function Test-CafeManagedIdle([scriptblock]$IdleCheck) {
    try{
        $eligible=& $IdleCheck
        return ($eligible -is [bool] -and $eligible)
    }catch{return $false}
}

function Stage-CafeManagedRelease {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root,[Parameter(Mandatory)][string]$ManifestPath,
          [Parameter(Mandatory)][string]$SignaturePath,[Parameter(Mandatory)][string]$PackagePath,[switch]$CoreOnly)
    try{$Root=Get-CafeManagedRoot $Root}catch{return (New-CafeManagedResult 'InvalidRoot')}
    try{$key=Get-CafeManagedPublicKey $Root}catch{return (New-CafeManagedResult 'UntrustedPublisher')}
    try{
        try{
            $manifest=Read-CafeManagedBytes (Get-CafeManagedLocalPath $ManifestPath) 8KB
            $signature=Read-CafeManagedBytes (Get-CafeManagedLocalPath $SignaturePath) 512
            $metadata=Read-CafeManagedManifest $manifest $signature $key -CoreOnly:$CoreOnly
            $package=Read-CafeManagedBytes (Get-CafeManagedLocalPath $PackagePath) $script:PackageLimit
            $files=Read-CafeManagedPackage $package $metadata
        }catch{return (New-CafeManagedResult 'InvalidRelease')}
        try{$lock=Enter-CafeManagedLock $Root}catch [IO.IOException] {return (New-CafeManagedResult 'Busy' $metadata.Version)}
        catch{return (New-CafeManagedResult 'StageFailed' $metadata.Version)}
        $scratch=$null
        try{
            $versions=Join-Path $Root 'versions'
            Assert-CafeManagedPath $versions -Directory -MayBeMissing
            $null=[IO.Directory]::CreateDirectory($versions)
            $target=Join-Path $versions $metadata.Version
            if(Test-CafeManagedExists $target){
                $existing=Get-CafeManagedVerifiedRelease $Root $metadata.Version $key -CoreOnly:$CoreOnly
                if($existing.PackageSHA -cne $metadata.PackageSHA){
                    return (New-CafeManagedResult 'VersionConflict' $metadata.Version)
                }
                return (New-CafeManagedResult 'AlreadyStaged' $metadata.Version $existing)
            }
            $scratch=Join-Path $versions ('.stage-'+[guid]::NewGuid().ToString('N'))
            if(Test-CafeManagedExists $scratch){throw 'Managed staging path already exists.'}
            $null=[IO.Directory]::CreateDirectory($scratch)
            foreach($file in $metadata.Files.Keys){[IO.File]::WriteAllBytes((Join-Path $scratch $file),$files[$file])}
            [IO.File]::WriteAllBytes((Join-Path $scratch 'manifest.json'),$manifest)
            [IO.File]::WriteAllBytes((Join-Path $scratch 'manifest.sig'),$signature)
            $prepared=@{}
            foreach($file in $metadata.Files.Keys){$prepared[$file]=Read-CafeManagedBytes (Join-Path $scratch $file) $script:FileLimits[$file]}
            Assert-CafeManagedPair $metadata $prepared
            [IO.Directory]::Move($scratch,$target)
            $scratch=$null
            $staged=Get-CafeManagedVerifiedRelease $Root $metadata.Version $key -CoreOnly:$CoreOnly
            return (New-CafeManagedResult 'Staged' $metadata.Version $staged)
        }catch{return (New-CafeManagedResult 'StageFailed' $metadata.Version)}
        finally{
            if($scratch -and [IO.Directory]::Exists($scratch)){
                # Only these four names were ours; never recursively remove a tree.
                foreach($file in @('cafe.bat','HomeRemote.ps1','manifest.json','manifest.sig')){
                    try{
                        $item=Join-Path $scratch $file
                        Assert-CafeManagedPath $item -MayBeMissing
                        [IO.File]::Delete($item)
                    }catch{}
                }
                try{Assert-CafeManagedPath $scratch -Directory;[IO.Directory]::Delete($scratch,$false)}catch{}
            }
            $lock.Dispose()
        }
    }finally{$key.Dispose()}
}

function Get-CafeManagedCurrent {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root,[switch]$CoreOnly)
    $pointer=$null
    $key=$null
    try{
        $Root=Get-CafeManagedRoot $Root
        $pointer=Read-CafeManagedPointer $Root
        if(-not $pointer){return (New-CafeManagedResult 'NoCurrent')}
        $key=Get-CafeManagedPublicKey $Root
        $release=Get-CafeManagedVerifiedRelease $Root $pointer.version $key -CoreOnly:$CoreOnly
        return (New-CafeManagedResult 'Active' $pointer.version $release $pointer.confirmed $pointer.highWater)
    }catch{
        if($pointer){return (New-CafeManagedResult 'InvalidCurrent' $pointer.version $null $false $pointer.highWater)}
        return (New-CafeManagedResult 'InvalidCurrent')
    }finally{if($key){$key.Dispose()}}
}

function Switch-CafeManagedRelease {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root,[Parameter(Mandatory)][string]$Version,
          [Parameter(Mandatory)][scriptblock]$IdleCheck,[switch]$CoreOnly)
    try{$Root=Get-CafeManagedRoot $Root}catch{return (New-CafeManagedResult 'InvalidRoot')}
    try{$order=Get-CafeManagedVersion $Version}catch{return (New-CafeManagedResult 'InvalidRelease')}
    try{$lock=Enter-CafeManagedLock $Root}catch [IO.IOException] {return (New-CafeManagedResult 'Busy' $Version)}
    catch{return (New-CafeManagedResult 'SwitchFailed' $Version)}
    $key=$null
    try{
        try{$pointer=Read-CafeManagedPointer $Root}catch{return (New-CafeManagedResult 'InvalidCurrent')}
        try{$key=Get-CafeManagedPublicKey $Root}catch{return (New-CafeManagedResult 'UntrustedPublisher' $Version)}
        if($pointer){
            try{$current=Get-CafeManagedVerifiedRelease $Root $pointer.version $key -CoreOnly:$CoreOnly}
            catch{return (New-CafeManagedResult 'InvalidCurrent' $pointer.version $null $false $pointer.highWater)}
            if($pointer.version -ceq $Version){return (New-CafeManagedResult 'AlreadyCurrent' $Version $current $pointer.confirmed $pointer.highWater)}
            if($order -le (Get-CafeManagedVersion $pointer.highWater)){return (New-CafeManagedResult 'DowngradeRejected' $Version $null $false $pointer.highWater)}
            if(-not $pointer.confirmed){return (New-CafeManagedResult 'PendingHealth' $pointer.version $null $false $pointer.highWater)}
        }
        try{$release=Get-CafeManagedVerifiedRelease $Root $Version $key -CoreOnly:$CoreOnly}
        catch{return (New-CafeManagedResult 'InvalidRelease' $Version)}
        if(-not (Test-CafeManagedIdle $IdleCheck)){return (New-CafeManagedResult 'DeferredBusy' $Version)}
        $previous=if($pointer){$pointer.version}else{$null}
        Write-CafeManagedPointer $Root @{schema=1;version=$Version;previous=$previous;highWater=$Version;confirmed=$false}
        return (New-CafeManagedResult 'Activated' $Version $release $false $Version)
    }catch{return (New-CafeManagedResult 'SwitchFailed' $Version)}
    finally{if($key){$key.Dispose()};$lock.Dispose()}
}

function Confirm-CafeManagedRelease {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root,[Parameter(Mandatory)][string]$Version,[switch]$CoreOnly)
    try{$Root=Get-CafeManagedRoot $Root}catch{return (New-CafeManagedResult 'InvalidRoot')}
    try{$null=Get-CafeManagedVersion $Version}catch{return (New-CafeManagedResult 'InvalidRelease')}
    try{$lock=Enter-CafeManagedLock $Root}catch [IO.IOException] {return (New-CafeManagedResult 'Busy' $Version)}
    catch{return (New-CafeManagedResult 'ConfirmFailed' $Version)}
    $key=$null
    try{
        try{$pointer=Read-CafeManagedPointer $Root}catch{return (New-CafeManagedResult 'InvalidCurrent')}
        if(-not $pointer){return (New-CafeManagedResult 'NoCurrent')}
        if($pointer.version -cne $Version){return (New-CafeManagedResult 'UnexpectedCurrent' $pointer.version)}
        try{
            $key=Get-CafeManagedPublicKey $Root
            $release=Get-CafeManagedVerifiedRelease $Root $Version $key -CoreOnly:$CoreOnly
        }catch{return (New-CafeManagedResult 'InvalidCurrent' $Version $null $false $pointer.highWater)}
        if(-not $pointer.confirmed){
            Write-CafeManagedPointer $Root @{schema=1;version=$Version;previous=$pointer.previous;highWater=$pointer.highWater;confirmed=$true}
        }
        return (New-CafeManagedResult 'Confirmed' $Version $release $true $pointer.highWater)
    }catch{return (New-CafeManagedResult 'ConfirmFailed' $Version)}
    finally{if($key){$key.Dispose()};$lock.Dispose()}
}

function Rollback-CafeManagedRelease {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root,[Parameter(Mandatory)][scriptblock]$IdleCheck,[string]$ExpectedCurrentVersion,[switch]$CoreOnly)
    try{$Root=Get-CafeManagedRoot $Root}catch{return (New-CafeManagedResult 'InvalidRoot')}
    try{$lock=Enter-CafeManagedLock $Root}catch [IO.IOException] {return (New-CafeManagedResult 'Busy')}
    catch{return (New-CafeManagedResult 'RollbackFailed')}
    $key=$null
    try{
        try{$pointer=Read-CafeManagedPointer $Root}catch{return (New-CafeManagedResult 'InvalidCurrent')}
        if(-not $pointer){return (New-CafeManagedResult 'NoCurrent')}
        if($ExpectedCurrentVersion -and $pointer.version -cne $ExpectedCurrentVersion){
            return (New-CafeManagedResult 'UnexpectedCurrent' $pointer.version $null $false $pointer.highWater)
        }
        if(-not $pointer.previous){return (New-CafeManagedResult 'NoRollback' $pointer.version $null $false $pointer.highWater)}
        try{
            $key=Get-CafeManagedPublicKey $Root
            $fallback=Get-CafeManagedVerifiedRelease $Root $pointer.previous $key -CoreOnly:$CoreOnly
        }catch{return (New-CafeManagedResult 'InvalidRollback' $pointer.version $null $false $pointer.highWater)}
        if(-not (Test-CafeManagedIdle $IdleCheck)){return (New-CafeManagedResult 'DeferredBusy' $pointer.version $null $false $pointer.highWater)}
        Write-CafeManagedPointer $Root @{schema=1;version=$fallback.Version;previous=$null;highWater=$pointer.highWater;confirmed=$true}
        return (New-CafeManagedResult 'RolledBack' $fallback.Version $fallback $true $pointer.highWater)
    }catch{return (New-CafeManagedResult 'RollbackFailed')}
    finally{if($key){$key.Dispose()};$lock.Dispose()}
}

Export-ModuleMember -Function Stage-CafeManagedRelease,Get-CafeManagedCurrent,Switch-CafeManagedRelease,Confirm-CafeManagedRelease,Rollback-CafeManagedRelease
