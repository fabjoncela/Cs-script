#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$mod=Import-Module (Join-Path $PSScriptRoot 'CafeManagedHomeSessionObservation.psm1') -PassThru
& $mod {
    $current=@(@{Id=1;State=0},@{Id=0;State=4},@{Id=65536;State=6})
    if(-not (Test-CafeObservedInteractiveSession $current 1)){throw 'Console session plus listener should be observed.'}
    if(Test-CafeObservedInteractiveSession ($current+@(@{Id=4;State=4})) 1){throw 'A disconnected user desktop must block.'}
    if(Test-CafeObservedInteractiveSession ($current+@(@{Id=4;State=0})) 1){throw 'Another active desktop must block.'}
    if(Test-CafeObservedInteractiveSession ($current+@(@{Id=1;State=0})) 1){throw 'Duplicate session record must block.'}
    if(Test-CafeObservedInteractiveSession ($current+@(@{Id=9;State=99})) 1){throw 'Unknown session state must block.'}
    if(Test-CafeObservedInteractiveSession $current 2){throw 'Missing current desktop must block.'}
}
$native=Get-CafeObservedInteractiveSession
if($native -cnotin @('SingleObservedInteractiveSession','Unverified')){throw 'Unexpected native result.'}
'PASS: session observation model and live native read returned '+$native+'. No session or process was changed.'
