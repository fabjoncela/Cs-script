#Requires -Version 5.1
# Offline preparation only. Never signs, installs, launches, or writes Home state.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$script:Provision=Import-Module (Join-Path $PSScriptRoot '..\managed\CafeManagedBootstrapProvision.psm1') -DisableNameChecking -PassThru
$script:PublisherPin='150d98cfd26b6e5e0f99f8bb0bfebfcaf5b652620e41f1c741cc07f67cbeccba'
$script:Utf8=[Text.UTF8Encoding]::new($false,$true)

function New-StartBrokerPackageAtRoot($Plan) {
    $p=$script:Provision
    $pinned=& $p {
        param($r)
        $candidate=Resolve-Artifact $r.Executable $false
        if([IO.Path]::GetFileName($candidate) -cne 'CafeHomeStartBroker.exe'){throw 'Expected the independently reviewed CafeHomeStartBroker.exe.'}
        $directory=Resolve-Artifact $r.Output $true $true
        $localProfile=[Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        if(-not $localProfile){throw 'Cannot determine the live Cafe profile boundary.'}
        $live=[IO.Path]::GetFullPath((Join-Path $localProfile 'CafeLauncher')).TrimEnd('\')
        if($directory -ieq $live -or $directory.StartsWith(($live+'\'),[StringComparison]::OrdinalIgnoreCase)){
            throw 'Use an offline staging directory, not the installed Cafe profile.'
        }
        if([IO.Path]::GetFileName($directory) -cne 'StartBroker' -or (Test-ArtifactExists $directory)){
            throw 'Choose a new offline StartBroker directory; nothing is overwritten.'
        }
        [byte[]]$exe=Read-Artifact $candidate 16MB
        $digest=Get-ArtifactHash $exe
        if($digest -cne $r.ExePin -or $exe.Length -lt 128 -or $exe[0] -ne 0x4d -or $exe[1] -ne 0x5a){
            throw 'Executable does not match its independently reviewed SHA-256 and PE envelope.'
        }
        $offset=[BitConverter]::ToInt32($exe,0x3c)
        if($offset -lt 64 -or $offset -gt ($exe.Length-4) -or [BitConverter]::ToUInt32($exe,$offset) -ne 0x00004550){
            throw 'Invalid starter executable PE signature.'
        }
        [byte[]]$pub=Read-Artifact $r.Publisher 8192
        if((Get-ArtifactHash $pub) -cne $r.PublisherPin){throw 'Publisher is not the pinned public Home release key.'}
        $key=Read-PublisherKey $pub $false
        try{if($key.KeySize -lt 3072){throw 'Starter approvals require a 3072-bit or larger public publisher key.'}}
        finally{$key.Dispose()}
        return @{Directory=$directory;Exe=$exe;Publisher=$pub;Digest=$digest}
    } $Plan
    $date=[datetime]::MinValue
    if($Plan.Version -cnotmatch '\A[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[1-9][0-9]{0,8}\z' -or
       -not [datetime]::TryParseExact($Plan.Version.Substring(0,10),'yyyy.MM.dd',[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::None,[ref]$date)){
        throw 'The exact Home release version must contain a valid date and positive release number.'
    }
    $manifest=[ordered]@{schema=1;scope='CafeHomeStartBroker';action='start-home-agent';version=$Plan.Version;sha256=$pinned.Digest;bytes=$pinned.Exe.Length}
    [byte[]]$manifestBytes=$script:Utf8.GetBytes(($manifest|ConvertTo-Json -Compress))
    $parent=[IO.Path]::GetDirectoryName($pinned.Directory)
    $stage=Join-Path $parent ('.cafe-starter-stage-'+[guid]::NewGuid().ToString('N'))
    $items=@(
        @{Name='CafeHomeStartBroker.exe';Bytes=$pinned.Exe},
        @{Name='starter-publisher.xml';Bytes=$pinned.Publisher},
        @{Name='starter-capability.json';Bytes=$manifestBytes}
    )
    $created=[Collections.Generic.List[string]]::new()
    $moved=$false
    try{
        if(Test-Path -LiteralPath $stage){throw 'Unexpected starter staging collision.'}
        [void][IO.Directory]::CreateDirectory($stage)
        $check=& $p {param($x) Resolve-Artifact $x $true} $stage
        if($check -cne $stage){throw 'Starter stage path did not verify.'}
        foreach($item in $items){
            $path=Join-Path $check $item.Name
            $stream=[IO.FileStream]::new($path,'CreateNew','Write','None')
            $created.Add($path)
            try{$stream.Write($item.Bytes,0,$item.Bytes.Length);$stream.Flush($true)}finally{$stream.Dispose()}
        }
        [IO.Directory]::Move($check,$pinned.Directory)
        $moved=$true
    }finally{
        if(-not $moved -and [IO.Directory]::Exists($stage)){
            $check=& $p {param($x) Resolve-Artifact $x $true} $stage
            if($check -ceq $stage){
                foreach($file in $created){[IO.File]::Delete($file)}
                [IO.Directory]::Delete($check,$false)
            }
        }
    }
    return [pscustomobject]@{
        Status='PreparedUnsigned';Scope=$manifest.scope;Action=$manifest.action;Version=$Plan.Version
        ExecutableSha256=$pinned.Digest;PublisherSha256=$Plan.PublisherPin
        ManifestSha256=(& $p {param([byte[]]$b) Get-ArtifactHash $b} $manifestBytes)
        Directory=$pinned.Directory
    }
}

function New-CafeHomeStartBrokerPackage {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ReviewedExecutable,
        [Parameter(Mandatory)][ValidatePattern('\A[a-f0-9]{64}\z')][string]$IndependentExecutableSha256,
        [Parameter(Mandatory)][string]$PublisherPublicKey,
        [Parameter(Mandatory)][string]$Version,
        [Parameter(Mandatory)][string]$OutputDirectory,
        [Parameter(Mandatory)][switch]$IndependentlyReviewed
    )
    if(-not $IndependentlyReviewed){throw 'The release builder must review the exact starter binary independently.'}
    $plan=@{Executable=$ReviewedExecutable;ExePin=$IndependentExecutableSha256;Publisher=$PublisherPublicKey
        PublisherPin=$script:PublisherPin;Version=$Version;Output=$OutputDirectory}
    return (New-StartBrokerPackageAtRoot $plan)
}
Export-ModuleMember -Function New-CafeHomeStartBrokerPackage
