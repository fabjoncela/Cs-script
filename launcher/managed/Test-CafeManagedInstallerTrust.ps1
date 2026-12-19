#Requires -Version 5.1
# Policy fixture only. No root certificate enrollment, signing identity or process launch.
$ErrorActionPreference='Stop'
$m=Import-Module (Join-Path $PSScriptRoot 'CafeManagedInstallerTrust.psm1') -DisableNameChecking -PassThru -Force
& $m {
    $bytes=[byte[]](1..32)
    $pin=Get-CafeInstallerDigest $bytes
    $wrong='0'*64
    $valid=[pscustomobject]@{Status='Valid';SignatureType='Authenticode';SignerCertificate=[pscustomobject]@{RawData=$bytes}}
    if(-not (Test-CafeInstallerSignature $valid $pin)){throw 'Expected one valid pinned signature.'}
    if(Test-CafeInstallerSignature $valid $wrong){throw 'Unapproved publisher was accepted.'}
    $valid.SignatureType='Catalog'
    if(Test-CafeInstallerSignature $valid $pin){throw 'A catalog replaced the required embedded signature.'}
    $valid.SignatureType='Authenticode'
    foreach($status in @('NotSigned','NotTrusted','HashMismatch','UnknownError')){
        $valid.Status=$status
        if(Test-CafeInstallerSignature $valid $pin){throw 'Invalid signature was accepted.'}
    }
    $valid.Status='Valid'
    $valid.SignerCertificate=$null
    if(Test-CafeInstallerSignature $valid $pin){throw 'Missing signer was accepted.'}
}
# Exercise the real Windows API on an inert unsigned file. The fixture cannot
# start: it contains text, not a Windows executable.
$temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$name='CafeTrustFixture-'+[guid]::NewGuid().ToString('N')
$folder=Join-Path $temp $name
[void][IO.Directory]::CreateDirectory($folder)
$payload=Join-Path $folder 'CafeManagedSetup.exe'
try{
    [IO.File]::WriteAllText($payload,'fixture: not an executable')
    $digest=(Get-FileHash -LiteralPath $payload -Algorithm SHA256).Hash.ToLowerInvariant()
    foreach($case in @(@{Digest=('0'*64);Note='*bytes did not match*'},@{Digest=$digest;Note='*publisher signature*'})){
        $note=''
        try{
            $null=& $m {
                param($path,$artifact)
                Invoke-CafeVerifiedInstaller -InstallerPath $path -IndependentSignerSha256 ('a'*64) `
                    -AuthenticatedArtifactSha256 $artifact -Confirm:$false
            } $payload $case.Digest
        }catch{$note=$_.Exception.Message}
        if($note -notlike $case.Note){throw ('Unexpected native installer gate result: '+$note)}
    }
}finally{
    [IO.File]::Delete($payload)
    [IO.Directory]::Delete($folder,$false)
}
'PASS: exact valid signer policy; wrong signer/catalog, tampered bytes and unsigned installer rejected.'
