#Requires -Version 5.1
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$src=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'CafeControllerCompatibilityReview.cs'))
$fixture=@"
using System;
using R = CafeControllerCompatibilityReview;
public static class NativeCompatibilityReviewFixture {
    static R.Snapshot New() {
        return new R.Snapshot {
            Owner="S-1-5-21-1-2-3-1001", Pair=new string('1',64), Previous=new string('2',64),
            Binding=new string('3',64), Route=R.RouteDigest("fixture exact task route"), Selection=new string('4',64),
            Legacy=new string('5',64), Capabilities=R.Capabilities, ControllerVersion="2026.12.25.1",
            ControllerSource=new string('a',40), Controller=new string('6',64), ControllerProof=new string('7',64),
            InventoryProfile="Auto49", Inventory=new string('8',64), CompanionFamily="ControlCenter",
            CompanionVersion="2026.12.25.2", CompanionSource=new string('b',40), Companion=new string('9',64),
            CompanionProof=new string('a',64), OwnerEnrollmentReceipt=new string('b',64),
            SelectionEnvelope=new string('4',64), Producer=new string('c',64), ProducerProof=new string('d',64),
            Verifier=new string('e',64), Root=new string('f',64), StartupTask=new string('0',64),
            Runtime=new string('1',64), Agent=new string('2',64)
        };
    }
    public static void Run() {
        var a=New(); var b=New();
        if (!R.SameReviewContext(a,b,a.Inventory)) throw new Exception("Exact context refused.");
        foreach (var field in typeof(R.Snapshot).GetFields(System.Reflection.BindingFlags.Instance | System.Reflection.BindingFlags.NonPublic)) {
            b=New(); field.SetValue(b, "changed"); if(R.SameReviewContext(a,b,a.Inventory)) throw new Exception("Changed field accepted: "+field.Name);
        }
        b=New(); b.Route=R.RouteDigest("fixture exact task route "); if(R.SameReviewContext(a,b,a.Inventory)) throw new Exception("Changed route accepted.");
        b=New(); b.Capabilities += ",Uninstall"; if(R.SameReviewContext(b,b,a.Inventory)) throw new Exception("Broadened consent accepted.");
        b=New(); b.InventoryProfile="Legacy41"; if(R.SameReviewContext(b,b,a.Inventory)) throw new Exception("Wrong resource domain accepted.");
        b=New(); b.Controller=b.Previous; if(R.SameReviewContext(b,b,a.Inventory)) throw new Exception("No-op controller accepted.");
        b=New(); b.SelectionEnvelope=new string('e',64); if(R.SameReviewContext(b,b,a.Inventory)) throw new Exception("Different selection envelope accepted.");
        b=New(); b.CompanionFamily="Home"; if(R.SameReviewContext(b,b,a.Inventory)) throw new Exception("Wrong companion family accepted.");
    }
}
"@
# C# using directives must precede the source; fixture alias inserted there.
$fixture=$fixture.Replace('using System;','').Replace('using R = CafeControllerCompatibilityReview;','')
Add-Type -TypeDefinition ('using R = CafeControllerCompatibilityReview;'+[Environment]::NewLine+$src+[Environment]::NewLine+$fixture)
[NativeCompatibilityReviewFixture]::Run()
'PASS: exact native compatibility review snapshot; changed owner/pair/route/task/proof/family/selection/resource inventory/capabilities and all other fields rejected. No approval record or marker issued.'
