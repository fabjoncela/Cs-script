# Inert, source-only prototype for in-memory strict typed draft staging.
#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'

function Stop-CafeReviewDraft([string]$Reason){throw [ArgumentException]::new($Reason)}
function Test-CafeReviewOrdinal($Left,$Right){return ($Left -is [string] -and $Right -is [string] -and [string]::Equals($Left,$Right,[StringComparison]::Ordinal))}
function Test-CafeReviewOrdinalMember($Value,$Fields){foreach($field in $Fields){if(Test-CafeReviewOrdinal $Value $field){return $true}};return $false}
function Test-CafeReviewInteger($Value){return ($Value -is [int] -or $Value -is [long])}
function ConvertTo-CafeReviewDraftMap($Value){
    if($Value -isnot [System.Collections.IDictionary] -and $Value -isnot [pscustomobject]){Stop-CafeReviewDraft 'invalid-request'}
    $m=[Collections.Specialized.OrderedDictionary]::new([StringComparer]::Ordinal)
    if($Value -is [System.Collections.IDictionary]){
        foreach($k in $Value.Keys){if($k -isnot [string] -or $m.Contains($k)){Stop-CafeReviewDraft 'invalid-request'};$m.Add($k,$Value[$k])}
    }else{
        foreach($p in $Value.PSObject.Properties){if($p.MemberType -ne 'NoteProperty' -or $m.Contains($p.Name)){Stop-CafeReviewDraft 'invalid-request'};$m.Add($p.Name,$p.Value)}
    }
    return ,$m
}
function Copy-CafeReviewDraftObject($Value){
    if($null -eq $Value){return $null}
    if($Value -is [System.Collections.IDictionary] -or $Value -is [pscustomobject]){
        $m=ConvertTo-CafeReviewDraftMap $Value
        foreach($k in @($m.Keys)){$m[$k]=Copy-CafeReviewDraftObject $m[$k]}
        return ,$m
        return
    }
    if($Value -is [array]){
        $list=[Collections.Generic.List[object]]::new();foreach($item in $Value){$list.Add((Copy-CafeReviewDraftObject $item))};return ,$list.ToArray()
    }
    if($Value -is [string] -or $Value -is [bool] -or (Test-CafeReviewInteger $Value) -or $Value -is [double] -or $Value -is [decimal]){return $Value}
    Stop-CafeReviewDraft 'invalid-request'
}
function Assert-CafeReviewFields($Value,[string[]]$Fields,[string]$Reason,[switch]$Subset){
    if($Value -isnot [System.Collections.IDictionary]){Stop-CafeReviewDraft $Reason}
    foreach($key in $Value.Keys){if(-not (Test-CafeReviewOrdinalMember $key $Fields)){Stop-CafeReviewDraft $Reason}}
    if(-not $Subset -and $Value.Count -ne $Fields.Count){Stop-CafeReviewDraft $Reason}
}
function ConvertTo-CafeReviewJsonString([string]$Value){
    try{[void][Text.UTF8Encoding]::new($false,$true).GetByteCount($Value)}catch{Stop-CafeReviewDraft 'invalid-snapshot'}
    $sb=[Text.StringBuilder]::new()
    [void]$sb.Append('"')
    foreach($ch in $Value.ToCharArray()){
        switch([int]$ch){
            34{[void]$sb.Append('\"')}
            92{[void]$sb.Append('\\')}
            8{[void]$sb.Append('\b')}
            12{[void]$sb.Append('\f')}
            10{[void]$sb.Append('\n')}
            13{[void]$sb.Append('\r')}
            9{[void]$sb.Append('\t')}
            default{
                if([int]$ch -lt 32){[void]$sb.Append(('\u{0:x4}' -f [int]$ch))}
                else{[void]$sb.Append($ch)}
            }
        }
    }
    [void]$sb.Append('"')
    return $sb.ToString()
}
function ConvertTo-CafeReviewCanonicalJson($Value){
    if($null -eq $Value){return 'null'}
    if($Value -is [bool]){if($Value){return 'true'}else{return 'false'}}
    if($Value -is [string]){return (ConvertTo-CafeReviewJsonString $Value)}
    if(Test-CafeReviewInteger $Value){return ([long]$Value).ToString([Globalization.CultureInfo]::InvariantCulture)}
    if($Value -is [System.Collections.IDictionary]){
        [string[]]$keys=@($Value.Keys)
        [Array]::Sort($keys,[StringComparer]::Ordinal)
        $parts=[Collections.Generic.List[string]]::new()
        foreach($key in $keys){$parts.Add((ConvertTo-CafeReviewJsonString $key)+':'+(ConvertTo-CafeReviewCanonicalJson $Value[$key]))}
        return ('{'+[string]::Join(',',$parts)+'}')
    }
    Stop-CafeReviewDraft 'invalid-snapshot'
}
function Get-CafeReviewHash([string]$Text){
    try{$bytes=[Text.UTF8Encoding]::new($false,$true).GetBytes($Text)}catch{Stop-CafeReviewDraft 'invalid-snapshot'}
    $sha=[Security.Cryptography.SHA256]::Create()
    try{return ([BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
}
function Get-CafeReviewBundleHashes($Bundle){
    [ordered]@{profile=Get-CafeReviewHash (ConvertTo-CafeReviewCanonicalJson $Bundle.profile);graphics=Get-CafeReviewHash (ConvertTo-CafeReviewCanonicalJson $Bundle.graphics);cfg=Get-CafeReviewHash $Bundle.cfg}
}
function Assert-CafeReviewNumber($Value,$Rule,[switch]$Enum){
    if(-not (Test-CafeReviewInteger $Value)){Stop-CafeReviewDraft 'invalid-draft'}
    if($Enum){if($Value -notin @($Rule)){Stop-CafeReviewDraft 'invalid-draft'}}
    elseif($Value -lt $Rule[0] -or $Value -gt $Rule[1]){Stop-CafeReviewDraft 'invalid-draft'}
}
function Assert-CafeReviewProfile($Profile,[string]$Name,$Catalogue){
    Assert-CafeReviewFields $Profile $Catalogue.profileFields 'invalid-draft'
    if(-not (Test-CafeReviewInteger $Profile.SchemaVersion) -or $Profile.SchemaVersion -ne 1 -or $Profile.ProfileName -isnot [string] -or -not (Test-CafeReviewOrdinal $Profile.ProfileName $Name)){Stop-CafeReviewDraft 'invalid-draft'}
    $rules=ConvertTo-CafeReviewDraftMap $Catalogue.profileNumericRules
    foreach($key in $rules.Keys){Assert-CafeReviewNumber $Profile[$key] $rules[$key] -Enum:(Test-CafeReviewOrdinal $key 'ScalingMode')}
    foreach($key in $Catalogue.profileBooleanFields){if($Profile[$key] -isnot [bool]){Stop-CafeReviewDraft 'invalid-draft'}}
    if($Profile.VoicePushToTalkKey -isnot [string] -or ($Profile.VoicePushToTalkKey -and $Profile.VoicePushToTalkKey -cnotmatch '\A(?:[A-Z]|[0-9]|F(?:[1-9]|1[0-2])|MOUSE[1-5]|CAPSLOCK|ALT|SHIFT|CTRL|SPACE|TAB)\z')){Stop-CafeReviewDraft 'invalid-draft'}
    $names=ConvertTo-CafeReviewDraftMap $Catalogue.profileCfgFiles
    if($Profile.CfgDownloadUrl -isnot [string] -or -not (Test-CafeReviewOrdinal $Profile.CfgDownloadUrl ('/v1/cfg/'+$names[$Name]))){Stop-CafeReviewDraft 'invalid-draft'}
    # Website URL is opaque and uneditable. Native prototype admits only the
    # exact canonical subset also recognized by .NET; no URL is opened.
    $u=$Profile.LaunchWebsiteUrl;$uri=$null
    # Backend canonical quote-safe URL bytes are ASCII. Reject raw controls,
    # non-ASCII/ignorable characters, unsafe punctuation and empty delimiters.
    if($u -isnot [string] -or $u.Length -gt 2048 -or $u -match '[^\x21-\x7e]'){Stop-CafeReviewDraft 'invalid-snapshot'}
    $parts=[regex]::Match($u,'\A(?<scheme>https?)://(?<authority>[^/?#]+)(?<path>/[^?#]*)(?:\?(?<query>[^#]*))?(?:#(?<fragment>.*))?\z')
    if(-not $parts.Success -or $parts.Groups['authority'].Value.Contains('@')){Stop-CafeReviewDraft 'invalid-snapshot'}
    if($parts.Groups['path'].Value -cnotmatch '\A[A-Za-z0-9/%:@\-._~!$&''()*+,;=]*\z'){Stop-CafeReviewDraft 'invalid-snapshot'}
    foreach($part in @('query','fragment')){
        $group=$parts.Groups[$part]
        if($group.Success -and ($group.Value.Length -eq 0 -or $group.Value -cnotmatch '\A[A-Za-z0-9/?%:@\-._~!$&''()*+,;=]*\z')){Stop-CafeReviewDraft 'invalid-snapshot'}
    }
    if(-not [Uri]::TryCreate($u,[UriKind]::Absolute,[ref]$uri) -or -not (Test-CafeReviewOrdinalMember $uri.Scheme @('https','http')) -or $uri.UserInfo -or -not $uri.Host -or -not (Test-CafeReviewOrdinal $uri.AbsoluteUri $u)){Stop-CafeReviewDraft 'invalid-snapshot'}
}
function Assert-CafeReviewGraphics($Graphics,[string]$Name,$Catalogue){
    Assert-CafeReviewFields $Graphics @('SchemaVersion','ProfileName','DisplayPolicy','RefreshPolicy','ScalingMode','Settings') 'invalid-draft'
    if(-not (Test-CafeReviewInteger $Graphics.SchemaVersion) -or $Graphics.SchemaVersion -ne 1 -or $Graphics.ProfileName -isnot [string] -or -not (Test-CafeReviewOrdinal $Graphics.ProfileName $Name)){Stop-CafeReviewDraft 'invalid-draft'}
    if($Graphics.DisplayPolicy -isnot [string] -or -not (Test-CafeReviewOrdinal $Graphics.DisplayPolicy 'ApplyPreset')){Stop-CafeReviewDraft 'invalid-snapshot'}
    if($Graphics.RefreshPolicy -isnot [string] -or -not (Test-CafeReviewOrdinalMember $Graphics.RefreshPolicy @('Highest','Exact'))){Stop-CafeReviewDraft 'invalid-draft'}
    Assert-CafeReviewNumber $Graphics.ScalingMode @(2,3,5) -Enum
    $rules=ConvertTo-CafeReviewDraftMap $Catalogue.graphicsRules
    Assert-CafeReviewFields $Graphics.Settings @($rules.Keys) 'invalid-draft' -Subset
    foreach($key in @($Graphics.Settings.Keys)){
        $rule=$rules[$key]
        if((Test-CafeReviewOrdinal $rule[0] 'enum')){Assert-CafeReviewNumber $Graphics.Settings[$key] $rule[1] -Enum}
        else{Assert-CafeReviewNumber $Graphics.Settings[$key] @($rule[1],$rule[2])}
    }
    foreach($key in @($Catalogue.requiredGraphicsSettings)){if(-not $Graphics.Settings.Contains($key)){Stop-CafeReviewDraft 'invalid-draft'}}
    if($Graphics.Settings.Contains('Width') -xor $Graphics.Settings.Contains('Height')){Stop-CafeReviewDraft 'invalid-draft'}
    if(-not $Graphics.Settings.Contains('Width')){Stop-CafeReviewDraft 'invalid-snapshot'}
    if((Test-CafeReviewOrdinal $Graphics.RefreshPolicy 'Exact') -and -not $Graphics.Settings.Contains('RefreshHz')){Stop-CafeReviewDraft 'invalid-draft'}
}
function Assert-CafeReviewSensitivity([string]$Value){
    if($Value.Length -gt 32 -or $Value -cnotmatch '\A[0-9]+(?:\.[0-9]+)?\z'){Stop-CafeReviewDraft 'invalid-draft'}
    $n=0.0
    if(-not [double]::TryParse($Value,[Globalization.NumberStyles]::AllowDecimalPoint,[Globalization.CultureInfo]::InvariantCulture,[ref]$n) -or [double]::IsNaN($n) -or [double]::IsInfinity($n) -or $n -le 0 -or $n -gt 20){Stop-CafeReviewDraft 'invalid-draft'}
}
function Get-CafeReviewSensitivityMatch($Cfg){
    if($Cfg -isnot [string] -or $Cfg.Contains([char]0)){Stop-CafeReviewDraft 'invalid-draft'}
    try{$len=[Text.UTF8Encoding]::new($false,$true).GetByteCount($Cfg)}catch{Stop-CafeReviewDraft 'invalid-draft'}
    if($len -gt 2MB){Stop-CafeReviewDraft 'invalid-draft'}
    # Closed native prototype is CRLF/LF only, never rewrites unusual files.
    if($Cfg -match '\r(?!\n)|[\x0b\x0c\x1c-\x1e\x85\u2028\u2029]'){Stop-CafeReviewDraft 'invalid-snapshot'}
    $keyword='[sS\u017f][eE][nN][sS\u017f][iI\u0130\u0131][tT][iI\u0130\u0131][vV][iI\u0130\u0131][tT][yY]'
    $lines=[regex]::Matches($Cfg,('(?m)^[ \t]*'+$keyword+'(?![\p{L}\p{N}_])[^\r\n]*'))
    if($lines.Count -ne 1){Stop-CafeReviewDraft 'invalid-draft'}
    $pattern='(?m)^[ \t]*'+$keyword+'[ \t]+(?<value>"[^"\r\n]*"|[0-9]+(?:\.[0-9]+)?)[ \t]*(?://[^\r\n]*)?(?=\r?$)'
    $matches=[regex]::Matches($Cfg,$pattern)
    if($matches.Count -ne 1){Stop-CafeReviewDraft 'invalid-draft'}
    $value=$matches[0].Groups['value'].Value
    if($value.StartsWith('"')){$value=$value.Substring(1,$value.Length-2)}
    Assert-CafeReviewSensitivity $value
    return $matches[0]
}
function Invoke-CafeStrictDraftReview {
    param($Catalogue,$Snapshot,$Request)
    # No file, network, local account, process or device operation. Scope is
    # typed already-decoded objects, not an untrusted raw JSON parser.
    $s=Copy-CafeReviewDraftObject $Snapshot;$q=Copy-CafeReviewDraftObject $Request
    Assert-CafeReviewFields $s @('revision','profile','graphics','cfg') 'invalid-snapshot'
    Assert-CafeReviewFields $q @('contractVersion','profileId','baseRevision','baseHashes','patch') 'invalid-request'
    if(-not (Test-CafeReviewInteger $q.contractVersion) -or $q.contractVersion -ne 1){Stop-CafeReviewDraft 'unsupported-contract'}
    $name=$q.profileId
    $names=ConvertTo-CafeReviewDraftMap $Catalogue.profileCfgFiles
    if($name -isnot [string] -or -not $names.Contains($name)){Stop-CafeReviewDraft 'invalid-profile'}
    if(-not (Test-CafeReviewInteger $s.revision) -or $s.revision -lt 1 -or $s.revision -gt 9007199254740991L){Stop-CafeReviewDraft 'invalid-snapshot'}
    if(-not (Test-CafeReviewInteger $q.baseRevision) -or $q.baseRevision -ne $s.revision){Stop-CafeReviewDraft 'stale-base'}
    $base=ConvertTo-CafeReviewDraftMap ([ordered]@{profile=$s.profile;graphics=$s.graphics;cfg=$s.cfg})
    Assert-CafeReviewProfile $base.profile $name $Catalogue
    Assert-CafeReviewGraphics $base.graphics $name $Catalogue
    [void](Get-CafeReviewSensitivityMatch $base.cfg)
    Assert-CafeReviewFields $q.baseHashes @('profile','graphics','cfg') 'invalid-request'
    $actual=Get-CafeReviewBundleHashes $base
    foreach($key in $actual.Keys){
        if($q.baseHashes[$key] -isnot [string] -or $q.baseHashes[$key] -cnotmatch '\A[0-9a-f]{64}\z'){Stop-CafeReviewDraft 'invalid-request'}
        if(-not (Test-CafeReviewOrdinal $q.baseHashes[$key] $actual[$key])){Stop-CafeReviewDraft 'stale-base'}
    }
    $candidate=Copy-CafeReviewDraftObject $base
    Assert-CafeReviewFields $q.patch @('profile','graphics','cfg') 'unsupported-patch' -Subset
    if($q.patch.Contains('profile')){
        $allowed=@($Catalogue.profileFields|Where-Object{-not (Test-CafeReviewOrdinalMember $_ @('SchemaVersion','ProfileName','CfgDownloadUrl','VoicePushToTalkKey','LaunchWebsiteUrl'))})
        Assert-CafeReviewFields $q.patch.profile $allowed 'unsupported-patch' -Subset
        foreach($key in $q.patch.profile.Keys){$candidate.profile[$key]=$q.patch.profile[$key]}
    }
    if($q.patch.Contains('graphics')){
        $graphics=$q.patch.graphics
        Assert-CafeReviewFields $graphics @('RefreshPolicy','ScalingMode','Settings') 'unsupported-patch' -Subset
        foreach($key in @('RefreshPolicy','ScalingMode')){if($graphics.Contains($key)){$candidate.graphics[$key]=$graphics[$key]}}
        if($graphics.Contains('Settings')){
            $allowed=(ConvertTo-CafeReviewDraftMap $Catalogue.graphicsRules).Keys
            Assert-CafeReviewFields $graphics.Settings @($allowed) 'unsupported-patch' -Subset
            if($graphics.Settings.Contains('Width') -xor $graphics.Settings.Contains('Height')){Stop-CafeReviewDraft 'invalid-draft'}
            foreach($key in $graphics.Settings.Keys){$candidate.graphics.Settings[$key]=$graphics.Settings[$key]}
        }
    }
    if($q.patch.Contains('cfg')){
        Assert-CafeReviewFields $q.patch.cfg @('Sensitivity') 'unsupported-patch' -Subset
        if($q.patch.cfg.Contains('Sensitivity')){
            $v=$q.patch.cfg.Sensitivity
            if($v -isnot [string]){Stop-CafeReviewDraft 'invalid-draft'}
            Assert-CafeReviewSensitivity $v
            $m=Get-CafeReviewSensitivityMatch $candidate.cfg
            $token=$m.Groups['value'];$replacement=$v
            if($token.Value.StartsWith('"')){$replacement='"'+$v+'"'}
            $candidate.cfg=$candidate.cfg.Substring(0,$token.Index)+$replacement+$candidate.cfg.Substring($token.Index+$token.Length)
        }
    }
    Assert-CafeReviewProfile $candidate.profile $name $Catalogue
    Assert-CafeReviewGraphics $candidate.graphics $name $Catalogue
    [void](Get-CafeReviewSensitivityMatch $candidate.cfg)
    [ordered]@{reviewOnly=$true;status='DraftStaged';baseRevision=$s.revision;changed=(-not (Test-CafeReviewOrdinal (ConvertTo-CafeReviewCanonicalJson $base) (ConvertTo-CafeReviewCanonicalJson $candidate)));draft=$candidate}
}
Export-ModuleMember -Function Invoke-CafeStrictDraftReview,Get-CafeReviewBundleHashes,ConvertTo-CafeReviewCanonicalJson,Copy-CafeReviewDraftObject
