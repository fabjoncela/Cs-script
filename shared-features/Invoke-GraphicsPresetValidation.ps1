param([string]$ProfileName,$Preset,[type]$Validator)
if(-not $script:GamingProfiles.Contains($ProfileName) -or $null -eq $Preset -or $null -eq $Preset.Settings){
    throw 'Graphics preset profile/settings are missing.'
}
if($Preset.ProfileName -and $Preset.ProfileName -cne $ProfileName){throw 'Graphics preset profile name mismatch.'}

if($Validator){
    $settingsSource=$Preset.Settings
    $readSetting=[Func[string,object]]{
        param($field)
        if($settingsSource -is [Collections.IDictionary]){
            if(-not $settingsSource.Contains($field)){return $null}
            $rawValue=$settingsSource[$field]
        }else{
            $property=$settingsSource.PSObject.Properties[$field]
            if(-not $property){return $null}
            $rawValue=$property.Value
        }
        if($null -ne $rawValue){return [string]$rawValue}
        return $null
    }
    try{
        $settings=$Validator::NormalizeSettings($ProfileName,$readSetting)
        $refreshPolicy=if($Preset.PSObject.Properties['RefreshPolicy'] -and $Preset.RefreshPolicy){[string]$Preset.RefreshPolicy}else{'Highest'}
        $Validator::ValidateRefreshPolicy($refreshPolicy,$settings.Contains('RefreshHz'))
        $scaling=if($Preset.PSObject.Properties['ScalingMode'] -and $null -ne $Preset.ScalingMode){[int]$Preset.ScalingMode}else{[int]$script:GamingProfiles[$ProfileName].ScalingMode}
        $Validator::ValidateScalingMode($scaling)
    }catch [Management.Automation.MethodInvocationException]{throw $_.Exception.InnerException.Message}
    return [pscustomobject]@{SchemaVersion=1;ProfileName=$ProfileName;DisplayPolicy='ApplyPreset';RefreshPolicy=$refreshPolicy;ScalingMode=$scaling;Settings=$settings}
}

$rules=[ordered]@{
    Width=@{Min=640;Max=7680};Height=@{Min=480;Max=4320};RefreshHz=@{Min=24;Max=600}
    AspectRatioMode=@{Allowed=@(0,1,2)};Fullscreen=@{Allowed=@(0,1)};MSAASamples=@{Allowed=@(0,2,4,8,16)}
    ShadowQuality=@{Allowed=@(0,1,2,3)};DynamicShadows=@{Allowed=@(0,1)};TextureDetail=@{Allowed=@(0,1,2,3)}
    ShaderQuality=@{Allowed=@(0,1,2)};ParticleDetail=@{Allowed=@(0,1,2,3)};AmbientOcclusion=@{Allowed=@(0,1,2,3)}
    HDRDetail=@{Allowed=@(-1,0,1,2,3)};NvidiaReflex=@{Allowed=@(0,1,2)};TextureFiltering=@{Allowed=@(0,1,2,3,4,5)}
    FSRDetail=@{Allowed=@(0,1,2,3,4)};VSync=@{Allowed=@(0,1)};CMAA=@{Allowed=@(0,1)}
}
$settings=[ordered]@{}
$settingsSource=$Preset.Settings
foreach($field in $rules.Keys){
    if($settingsSource -is [System.Collections.IDictionary]){
        if(-not $settingsSource.Contains($field)){continue}
        $rawValue=$settingsSource[$field]
    }else{
        $property=$settingsSource.PSObject.Properties[$field]
        if(-not $property){continue}
        $rawValue=$property.Value
    }
    if($null -eq $rawValue){continue}
    $value=0
    if(-not [int]::TryParse([string]$rawValue,[ref]$value)){throw ('Invalid graphics value: '+$field)}
    $rule=$rules[$field]
    if(($rule.ContainsKey('Allowed') -and $value -notin $rule.Allowed) -or
       ($rule.ContainsKey('Min') -and $value -lt $rule.Min) -or
       ($rule.ContainsKey('Max') -and $value -gt $rule.Max)){throw ('Out-of-range graphics value: '+$field)}
    $settings[$field]=$value
}
if($settings.Contains('Width') -xor $settings.Contains('Height')){
    throw 'Graphics preset must specify both Width and Height, or neither.'
}
if(-not $settings.Contains('Width')){
    $settings['Width']=if($ProfileName -eq 'BrileMode'){1920}else{1280}
    $settings['Height']=if($ProfileName -eq 'BrileMode'){1080}else{960}
}
foreach($field in @('AspectRatioMode','Fullscreen','MSAASamples','ShadowQuality','DynamicShadows','TextureDetail','ShaderQuality','ParticleDetail','AmbientOcclusion','HDRDetail','NvidiaReflex','TextureFiltering','FSRDetail','VSync','CMAA')){
    if(-not $settings.Contains($field)){throw ('Graphics preset is missing '+$field+'.')}
}
$refreshPolicy=if($Preset.PSObject.Properties['RefreshPolicy'] -and $Preset.RefreshPolicy){[string]$Preset.RefreshPolicy}else{'Highest'}
if($refreshPolicy -notin @('Highest','Exact')){throw 'RefreshPolicy must be Highest or Exact.'}
if($refreshPolicy -eq 'Exact' -and -not $settings.Contains('RefreshHz')){throw 'Exact refresh policy requires RefreshHz.'}
$scaling=if($Preset.PSObject.Properties['ScalingMode'] -and $null -ne $Preset.ScalingMode){[int]$Preset.ScalingMode}else{[int]$script:GamingProfiles[$ProfileName].ScalingMode}
if($scaling -notin @(2,3,5)){throw 'ScalingMode must be 2, 3, or 5.'}
return [pscustomobject]@{SchemaVersion=1;ProfileName=$ProfileName;DisplayPolicy='ApplyPreset';RefreshPolicy=$refreshPolicy;ScalingMode=$scaling;Settings=$settings}
