// Inert native multi-key owner-anchor qualification only. Not a production
// Installed Apps, owner consent or standalone removal route.
using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.Principal;
using System.Text;
using Microsoft.Win32;
using Microsoft.Win32.SafeHandles;
using Presence=CafeLauncher.CenterStandalone.OwnerAnchorNative.Presence;
namespace CafeLauncher.CenterStandalone {
    internal static class StandaloneRemovalOwnerAnchorFixture {
        const string Anchor=OwnerAnchorNative.Anchor;
        const string Install=OwnerAnchorNative.Install;
        const string Scope="StandaloneCenterOwnerAnchorReviewOnly";
        static readonly string[] PhaseNames={"Registered","Removing","Removed"};
        static readonly UTF8Encoding Utf8=new UTF8Encoding(false,true);
        [DllImport("advapi32.dll",CharSet=CharSet.Unicode)]
        static extern int RegCreateKeyEx(SafeRegistryHandle parent,string name,int reserved,string cls,int options,int access,IntPtr sec,out SafeRegistryHandle result,out int disposition);
        [DllImport("advapi32.dll",CharSet=CharSet.Unicode)]
        static extern int RegSetValueEx(SafeRegistryHandle key,string name,int reserved,uint type,byte[] bytes,uint size);
        static void Need(bool ok,string text){if(!ok)throw new InvalidOperationException(text);}
        static bool Hex(string x){return System.Text.RegularExpressions.Regex.IsMatch(x??"",@"\A[a-f0-9]{64}\z");}
        static RegistryKey FreshRoot(RegistryKey parent,string name){
            SafeRegistryHandle h;int disp;
            int code=RegCreateKeyEx(parent.Handle,name,0,null,0,0x2011F,IntPtr.Zero,out h,out disp);
            if(code!=0||h==null||h.IsInvalid||disp!=1){if(h!=null)h.Dispose();throw new InvalidOperationException("Fixture root not new.");}
            return RegistryKey.FromHandle(h,RegistryView.Registry64);
        }
        static Dictionary<string,object> Map(params object[] pairs){
            var map=new Dictionary<string,object>(StringComparer.Ordinal);
            for(int i=0;i<pairs.Length;i+=2)map.Add((string)pairs[i],pairs[i+1]);
            return map;
        }
        static bool Exists(RegistryKey parent,string name){return OwnerAnchorNative.RegistryPresence(parent,name)==Presence.Present;}
        sealed class Context : IDisposable {
            internal readonly RegistryKey Parent;
            internal readonly string Dir,Reg,Owner,RootId,Genesis,Link,LinkId,LinkSha,Helper,Companion;
            internal readonly byte[] Entropy;
            internal readonly Dictionary<string,object> AnchorValues,InstallValues;
            readonly ExactFileLease root;
            internal Context(RegistryKey parent,string dir){
                Parent=parent;Dir=dir;Directory.CreateDirectory(dir);
                root=ExactFileLease.Directory(dir);RootId=root.Identity;
                using(var id=WindowsIdentity.GetCurrent())Owner=id.User.Value;
                Reg=Guid.NewGuid().ToString("N");
                Helper=ExactFileLease.Sha(Utf8.GetBytes("inert helper proof"));
                Companion=ExactFileLease.Sha(Utf8.GetBytes("inert companion proof"));
                Entropy=Utf8.GetBytes(Scope+"|"+Owner+"|"+RootId+"|"+Reg);
                Link=Path.Combine(Dir,"OwnedFixture.lnk");byte[] b=Utf8.GetBytes("inert standalone link");
                using(var f=new FileStream(Link,FileMode.CreateNew,FileAccess.Write,FileShare.None)){f.Write(b,0,b.Length);f.Flush(true);}
                LinkSha=ExactFileLease.Sha(b);
                using(var f=ExactFileLease.ReadProof(Link,LinkSha,65536))LinkId=f.Identity;
                Genesis=SealedPhaseReview.AppendNew(FileFor("Registering"),Clear("Registering",new string('0',64)),Entropy);
                AnchorValues=Map("Schema",1,"Scope",Scope,"Owner",Owner,"RootId",RootId,"Registration",Reg,"HelperSha256",Helper,"CompanionSha256",Companion,"GenesisSha256",Genesis);
                InstallValues=Map("DisplayName","Cafe Control Center","DisplayVersion","2026.12.24.19","Publisher","CafeLauncher","InstallLocation",Dir,"UninstallString","Inert owner anchor fixture","NoModify",1,"NoRepair",1,"CafeStandaloneReceipt",Reg+":"+Genesis);
            }
            internal string FileFor(string phase){return Path.Combine(Dir,phase.ToLowerInvariant()+".v1");}
            internal byte[] Clear(string phase,string prior){return Utf8.GetBytes("1|"+Scope+"|"+Owner+"|"+RootId+"|"+Reg+"|"+Helper+"|"+Companion+"|"+LinkId+"|"+LinkSha+"|"+phase+"|"+prior);}
            internal Dictionary<string,object> PhaseValues(string phase,string prior,string sha){
                return Map("Schema",1,"Scope",Scope,"Registration",Reg,"Phase",phase,"PreviousSha256",prior,"SealedSha256",sha);
            }
            internal bool ExactInstall(){using(var k=Parent.OpenSubKey(Install,false))return OwnerAnchorNative.ValuesExact(k,InstallValues)&&k.SubKeyCount==0;}
            internal bool ExactLink(){try{using(var f=ExactFileLease.ReadProof(Link,LinkSha,65536))return f.Identity==LinkId;}catch{return false;}}
            internal void CreateBoth(bool commit){
                using(var tx=new RetainedOwnerAnchorTransaction()){
                    var a=tx.Create(Parent,Anchor);tx.Populate(a,AnchorValues);
                    var i=tx.Create(Parent,Install);tx.Populate(i,InstallValues);
                    if(commit)Need(tx.Commit(),"Two-key atomic registration commit failed.");
                }
            }
            // Read persisted external pin and exact DPAPI phase. Never rely
            // on a self-reported clear phase or accept an unanchored file.
            internal string Chain(out string prior){
                prior=Genesis;
                try{
                    using(var a=Parent.OpenSubKey(Anchor,false)){
                        if(!OwnerAnchorNative.ValuesExact(a,AnchorValues)||!CheckPhaseFile("Registering",new string('0',64),Genesis))return "UnknownAuthority";
                        var names=new HashSet<string>(a.GetSubKeyNames(),StringComparer.Ordinal);
                        string latest="Registering";bool missing=false;
                        foreach(string phase in PhaseNames){
                            bool hasKey=names.Remove(phase);Presence presence=OwnerAnchorNative.FilePresence(FileFor(phase));
                            if(presence==Presence.Unknown)return "UnknownPhasePresence";
                            bool hasFile=presence==Presence.Present;
                            if(hasKey!=hasFile)return "UnknownUnanchoredPhase";
                            if(!hasKey){missing=true;continue;}
                            if(missing)return "UnknownPhaseGap";
                            using(var key=a.OpenSubKey(phase,false)){
                                string sha=key==null?null:key.GetValue("SealedSha256") as string;
                                if(!Hex(sha)||key.SubKeyCount!=0||!OwnerAnchorNative.ValuesExact(key,PhaseValues(phase,prior,sha))||!CheckPhaseFile(phase,prior,sha))return "UnknownAuthority";
                                prior=sha;latest=phase;
                            }
                        }
                        if(names.Count!=0)return "UnknownForeignPhase";
                        return latest;
                    }
                }catch{return "UnknownAuthority";}
            }
            bool CheckPhaseFile(string phase,string prior,string sha){
                try{
                    using(var lease=ExactFileLease.ReadProof(FileFor(phase),sha,131072))
                        return SealedPhaseReview.IsExact(File.ReadAllBytes(FileFor(phase)),sha,Clear(phase,prior),Entropy);
                }catch{return false;}
            }
            void HoldPhase(string phase,string prior,string sha,List<ExactFileLease> leases){
                var lease=ExactFileLease.ReadProof(FileFor(phase),sha,131072);leases.Add(lease);
                Need(SealedPhaseReview.IsExact(File.ReadAllBytes(FileFor(phase)),sha,Clear(phase,prior),Entropy),"Held sealed phase changed.");
            }
            RegistryKey HoldTransactedChain(RetainedOwnerAnchorTransaction tx,RegistryKey a,string expectedPhase,string expectedPin,List<ExactFileLease> leases,string allowedNewPhase=null){
                Need(OwnerAnchorNative.ValuesExact(a,AnchorValues),"Exact retained anchor root changed.");
                HoldPhase("Registering",new string('0',64),Genesis,leases);
                string prior=Genesis;var names=new HashSet<string>(a.GetSubKeyNames(),StringComparer.Ordinal);
                RegistryKey last=null;string latest="Registering";
                if(expectedPhase!="Registering"){
                    foreach(string phase in PhaseNames){
                        Need(names.Remove(phase),"Transacted phase missing.");
                        var key=tx.Open(a,phase);string sha=key.GetValue("SealedSha256") as string;
                        Need(Hex(sha)&&key.SubKeyCount==0&&OwnerAnchorNative.ValuesExact(key,PhaseValues(phase,prior,sha)),"Exact transacted phase changed.");
                        HoldPhase(phase,prior,sha,leases);prior=sha;last=key;latest=phase;
                        if(phase==expectedPhase)break;
                    }
                }
                Need(names.Count==0&&latest==expectedPhase&&prior==expectedPin,"Exact transacted phase inventory/pin changed.");
                bool later=expectedPhase=="Registering";
                foreach(string phase in PhaseNames){
                    if(later&&phase!=allowedNewPhase)Need(OwnerAnchorNative.FilePresence(FileFor(phase))==Presence.Absent,"Unexpected or inaccessible future sealed phase.");
                    if(phase==expectedPhase)later=true;
                }
                return last;
            }
            bool ExactAbsent(){return OwnerAnchorNative.RegistryPresence(Parent,Install)==Presence.Absent&&OwnerAnchorNative.FilePresence(Link)==Presence.Absent;}
            bool ExactAbsent(RetainedOwnerAnchorTransaction tx){return tx.Probe(Parent,Install)==Presence.Absent&&OwnerAnchorNative.RegistryPresence(Parent,Install)==Presence.Absent&&OwnerAnchorNative.FilePresence(Link)==Presence.Absent;}
            internal string Append(string phase,string expectedPriorPhase){return AppendCore(phase,expectedPriorPhase,null);}
            // Private inert race injection only, never an externally exposed
            // helper operation or production admission.
            internal string AppendRemovedWithReappearanceForFixture(Action reappear){return AppendCore("Removed","Removing",reappear);}
            string AppendCore(string phase,string expectedPriorPhase,Action reappear){
                string required=phase=="Registered"?"Registering":(phase=="Removing"?"Registered":(phase=="Removed"?"RemovingAbsenceReviewOnly":"Invalid"));
                Need(State()==required,"Unexpected phase or operation state.");
                if(phase=="Removed")Need(ExactAbsent(),"Exact pre-append absence unavailable.");
                string previous;Need(Chain(out previous)==expectedPriorPhase,"Prior exact phase unavailable.");
                string sha=SealedPhaseReview.AppendNew(FileFor(phase),Clear(phase,previous),Entropy);
                var held=new List<ExactFileLease>();
                try{
                    using(var tx=new RetainedOwnerAnchorTransaction()){
                        var a=tx.Open(Parent,Anchor);
                        HoldTransactedChain(tx,a,expectedPriorPhase,previous,held,phase);
                        a.SetValue("GenesisSha256",Genesis,RegistryValueKind.String);
                        HoldTransactedChain(tx,a,expectedPriorPhase,previous,held,phase);
                        HoldPhase(phase,previous,sha,held);
                        if(phase=="Removed"){
                            Need(ExactAbsent(tx),"Exact transaction absence unavailable before append.");
                            if(reappear!=null)reappear(); // fixture only
                            Need(ExactAbsent(tx),"Owned name reappeared or absence uncertain; refuse phase.");
                        }
                        var p=tx.Create(a,phase);tx.Populate(p,PhaseValues(phase,previous,sha));
                        if(phase=="Removed")Need(ExactAbsent(tx),"Exact absence changed before commit.");
                        Need(tx.Commit(),"Create-only phase anchor commit failed.");
                    }
                }finally{foreach(var h in held)h.Dispose();}
                string after;Need(Chain(out after)==phase&&after==sha,"Persisted exact phase unavailable.");
                // Cross-resource absence is not atomic. A reappearance after
                // commit invalidates terminal status; never delete or replay.
                if(phase=="Removed")Need(ExactAbsent(),"Post-commit absence changed; Unknown.");
                return sha;
            }
            internal string State(){
                string pin;string phase=Chain(out pin);
                if(phase.StartsWith("Unknown",StringComparison.Ordinal))return phase;
                Presence registry=OwnerAnchorNative.RegistryPresence(Parent,Install),linkState=OwnerAnchorNative.FilePresence(Link);
                if(registry==Presence.Unknown||linkState==Presence.Unknown)return "UnknownPresence";
                bool installed=registry==Presence.Present,link=linkState==Presence.Present;
                if(phase=="Registered"||phase=="Registering")return installed&&link&&ExactInstall()&&ExactLink()?phase:"UnknownFreshOwnership";
                if(phase=="Removing"){
                    if(installed&&link&&ExactInstall()&&ExactLink())return "RemovingExactReview";
                    if(!installed&&!link)return "RemovingAbsenceReviewOnly";
                    return "UnknownPartial";
                }
                if(phase=="Removed")return !installed&&!link?"RemovedReviewOnly":"UnknownRemovedMismatch";
                return "UnknownAuthority";
            }
            internal bool RemoveOnce(bool raceAfterLink){
                Need(State()=="RemovingExactReview","Exact removing state unavailable.");
                string removingPin;Need(Chain(out removingPin)=="Removing","Removing anchor unavailable.");
                var held=new List<ExactFileLease>();
                try{
                    using(var writer=Parent.OpenSubKey(Anchor+"\\Removing",true))
                    using(var tx=new RetainedOwnerAnchorTransaction()){
                        var a=tx.Open(Parent,Anchor);var phase=HoldTransactedChain(tx,a,"Removing",removingPin,held);var i=tx.Open(Parent,Install);
                        Need(phase!=null&&OwnerAnchorNative.ValuesExact(i,InstallValues)&&i.SubKeyCount==0,"Exact held ownership changed.");
                        a.SetValue("GenesisSha256",Genesis,RegistryValueKind.String);
                        phase.SetValue("SealedSha256",removingPin,RegistryValueKind.String);
                        i.SetValue("CafeStandaloneReceipt",InstallValues["CafeStandaloneReceipt"],RegistryValueKind.String);
                        HoldTransactedChain(tx,a,"Removing",removingPin,held);
                        Need(OwnerAnchorNative.ValuesExact(i,InstallValues)&&i.SubKeyCount==0,"Exact held fence changed.");
                        Need(!tx.StageOwnedUninstall(a,AnchorValues)&&!tx.StageOwnedUninstall(phase,PhaseValues("Removing",new string('0',64),removingPin)),"Retained anchor/phase deletion route admitted.");
                        Need(tx.StageOwnedUninstall(i,InstallValues),"Exact held uninstall leaf stage failed.");
                        using(var link=ExactFileLease.DeleteOriginalLink(Link,LinkId,LinkSha))Need(link.MarkHeldDelete(),"Exact inert link delete failed.");
                        Need(OwnerAnchorNative.FilePresence(Link)==Presence.Absent,"Exact inert link absence unproved.");
                        if(raceAfterLink){
                            Need(writer!=null,"Foreign anchor writer unavailable.");
                            byte[] foreign=Encoding.Unicode.GetBytes(new string('f',64)+"\0");
                            int result=RegSetValueEx(writer.Handle,"SealedSha256",0,1,foreign,(uint)foreign.Length);
                            Need(result==0,"Foreign anchor race did not execute; inconclusive.");
                        }
                        return tx.Commit();
                    }
                }finally{foreach(var h in held)h.Dispose();}
            }
            public void Dispose(){root.Dispose();}
        }
        static void Cases(RegistryKey root,string temp){
            using(var parent=FreshRoot(root,"CollisionCase"))
            using(var c=new Context(parent,Path.Combine(temp,"Collision"))){
                using(var foreign=parent.CreateSubKey(Install))foreign.SetValue("Foreign","keep");
                bool rejected=false;try{c.CreateBoth(true);}catch(InvalidOperationException){rejected=true;}
                Need(rejected&&OwnerAnchorNative.RegistryPresence(parent,Anchor)==Presence.Absent,"Foreign second-key conflict left partial anchor.");
                using(var f=parent.OpenSubKey(Install,false))Need(f!=null&&f.ValueCount==1&&Object.Equals(f.GetValue("Foreign"),"keep"),"Foreign second key changed.");
                Need(c.State()=="UnknownAuthority","Unanchored genesis admitted.");
                Console.WriteLine("PASS: atomic two-key collision rollback, foreign key preserved.");
            }
            using(var parent=FreshRoot(root,"AnchorCollisionCase"))
            using(var c=new Context(parent,Path.Combine(temp,"AnchorCollision"))){
                using(var foreign=parent.CreateSubKey(Anchor))foreign.SetValue("Foreign","keep");
                bool rejected=false;try{c.CreateBoth(true);}catch(InvalidOperationException){rejected=true;}
                Need(rejected&&OwnerAnchorNative.RegistryPresence(parent,Install)==Presence.Absent,"Foreign first-key collision created uninstall leaf.");
                using(var f=parent.OpenSubKey(Anchor,false))Need(f!=null&&f.ValueCount==1&&Object.Equals(f.GetValue("Foreign"),"keep"),"Foreign first key changed.");
                Need(c.State()=="UnknownAuthority","Foreign anchor admitted.");
                Console.WriteLine("PASS: foreign retained anchor collision refused without registration.");
            }
            using(var parent=FreshRoot(root,"PartialCreateCase"))
            using(var c=new Context(parent,Path.Combine(temp,"PartialCreate"))){
                using(var tx=new RetainedOwnerAnchorTransaction()){
                    var a=tx.Create(parent,Anchor);tx.Populate(a,c.AnchorValues);
                    Need(!tx.Commit(),"Anchor-only transaction committed.");
                }
                Need(OwnerAnchorNative.RegistryPresence(parent,Anchor)==Presence.Absent&&OwnerAnchorNative.RegistryPresence(parent,Install)==Presence.Absent,"Anchor-only partial state visible.");
                using(var tx=new RetainedOwnerAnchorTransaction()){
                    var a=tx.Create(parent,Anchor);tx.Populate(a,c.AnchorValues);
                    tx.Create(parent,Install);
                    Need(!tx.Commit(),"Unpopulated second key committed.");
                }
                Need(OwnerAnchorNative.RegistryPresence(parent,Anchor)==Presence.Absent&&OwnerAnchorNative.RegistryPresence(parent,Install)==Presence.Absent,"Unpopulated second key or partial anchor visible.");
                Console.WriteLine("PASS: shared transaction core refuses partial two-key commit.");
            }
            using(var parent=FreshRoot(root,"UnanchoredCase"))
            using(var c=new Context(parent,Path.Combine(temp,"Unanchored"))){
                c.CreateBoth(false);Need(OwnerAnchorNative.RegistryPresence(parent,Anchor)==Presence.Absent&&OwnerAnchorNative.RegistryPresence(parent,Install)==Presence.Absent,"Abandoned dual creation visible.");
                c.CreateBoth(true);Need(c.State()=="Registering","Atomic dual registration unverified.");
                SealedPhaseReview.AppendNew(c.FileFor("Registered"),c.Clear("Registered",c.Genesis),c.Entropy);
                Need(c.State()=="UnknownUnanchoredPhase"&&c.ExactInstall()&&c.ExactLink(),"Unanchored created phase enabled mutation.");
                Console.WriteLine("PASS: atomic dual rollback/commit; crash before phase anchor stays Unknown and unchanged.");
            }
            using(var parent=FreshRoot(root,"TamperCase"))
            using(var c=new Context(parent,Path.Combine(temp,"Tamper"))){
                c.CreateBoth(true);c.Append("Registered","Registering");
                using(var f=new FileStream(c.FileFor("Registered"),FileMode.Append,FileAccess.Write,FileShare.None)){f.WriteByte(99);f.Flush(true);}
                Need(c.State()=="UnknownAuthority"&&c.ExactInstall()&&c.ExactLink(),"Appended sealed envelope admitted.");
                bool rejected=false;try{c.Append("Removing","Registered");}catch(InvalidOperationException){rejected=true;}
                Need(rejected&&OwnerAnchorNative.FilePresence(c.FileFor("Removing"))==Presence.Absent,"Tampered chain created Removing.");
                Console.WriteLine("PASS: independently retained outer pin rejects appended phase, no mutation.");
            }
            using(var parent=FreshRoot(root,"InaccessibleCase"))
            using(var c=new Context(parent,Path.Combine(temp,"Inaccessible"))){
                c.CreateBoth(true);c.Append("Registered","Registering");
                using(var exclusive=new FileStream(c.Link,FileMode.Open,FileAccess.Read,FileShare.None)){
                    Need(OwnerAnchorNative.FilePresence(c.Link)==Presence.Unknown&&c.State()=="UnknownPresence","Inaccessible held file called absent.");
                }
                Need(OwnerAnchorNative.FromNative(5)==Presence.Unknown&&OwnerAnchorNative.FromNative(3)==Presence.Unknown&&OwnerAnchorNative.FromNative(2)==Presence.Absent,"Native access-denied/path-not-found classification weakened.");
                Need(c.State()=="Registered"&&c.ExactInstall()&&c.ExactLink(),"Inaccessible fixture state changed.");
                Console.WriteLine("PASS: native inaccessible sharing denial and access-denied/path-not-found classify Unknown, not absence.");
            }
            using(var parent=FreshRoot(root,"RecoveryCase"))
            using(var c=new Context(parent,Path.Combine(temp,"Recovery"))){
                c.CreateBoth(true);c.Append("Registered","Registering");c.Append("Removing","Registered");
                Need(c.RemoveOnce(false),"Exact disposable registry commit failed.");
                Need(c.State()=="RemovingAbsenceReviewOnly"&&Exists(parent,Anchor)&&OwnerAnchorNative.RegistryPresence(parent,Install)==Presence.Absent,"Retained Removing anchor unavailable after exact absence.");
                c.Append("Removed","Removing");
                Need(c.State()=="RemovedReviewOnly"&&Exists(parent,Anchor)&&OwnerAnchorNative.RegistryPresence(parent,Install)==Presence.Absent&&OwnerAnchorNative.FilePresence(c.Link)==Presence.Absent,"Retained exact Removed state unverified.");
                // Later foreign reappearance cannot be interpreted as
                // completed; a durable Removed phase is not a deletion grant.
                byte[] foreign=Utf8.GetBytes("foreign later link");
                using(var f=new FileStream(c.Link,FileMode.CreateNew,FileAccess.Write,FileShare.None))f.Write(foreign,0,foreign.Length);
                Need(c.State()=="UnknownRemovedMismatch"&&ExactFileLease.Sha(File.ReadAllBytes(c.Link))==ExactFileLease.Sha(foreign),"Post-commit foreign reappearance hidden or removed.");
                Console.WriteLine("PASS: exact owner anchor survives removal; absence-only resume and later reappearance Unknown.");
            }
            using(var parent=FreshRoot(root,"ReappearanceLinkCase"))
            using(var c=new Context(parent,Path.Combine(temp,"ReappearanceLink"))){
                c.CreateBoth(true);c.Append("Registered","Registering");c.Append("Removing","Registered");
                Need(c.RemoveOnce(false)&&c.State()=="RemovingAbsenceReviewOnly","Link reappearance setup failed.");
                byte[] foreign=Utf8.GetBytes("foreign reappeared link");
                bool refused=false;
                try{c.AppendRemovedWithReappearanceForFixture(()=>{
                    using(var f=new FileStream(c.Link,FileMode.CreateNew,FileAccess.Write,FileShare.None))f.Write(foreign,0,foreign.Length);
                });}catch(InvalidOperationException){refused=true;}
                using(var a=parent.OpenSubKey(Anchor,false))Need(refused&&OwnerAnchorNative.RegistryPresence(a,"Removed")==Presence.Absent,"Foreign precommit link was falsely finalized.");
                Need(c.State()=="UnknownUnanchoredPhase"&&ExactFileLease.Sha(File.ReadAllBytes(c.Link))==ExactFileLease.Sha(foreign),"Foreign reappeared link not preserved.");
                Console.WriteLine("PASS: reappeared link between absent checks refuses phase, preserves foreign bytes, Unknown.");
            }
            using(var parent=FreshRoot(root,"ReappearanceRegistryCase"))
            using(var c=new Context(parent,Path.Combine(temp,"ReappearanceRegistry"))){
                c.CreateBoth(true);c.Append("Registered","Registering");c.Append("Removing","Registered");
                Need(c.RemoveOnce(false)&&c.State()=="RemovingAbsenceReviewOnly","Registry reappearance setup failed.");
                bool refused=false;
                try{c.AppendRemovedWithReappearanceForFixture(()=>{
                    using(var foreign=parent.CreateSubKey(Install))foreign.SetValue("Foreign","reappeared");
                });}catch(InvalidOperationException){refused=true;}
                using(var a=parent.OpenSubKey(Anchor,false))Need(refused&&OwnerAnchorNative.RegistryPresence(a,"Removed")==Presence.Absent,"Foreign precommit registry was falsely finalized.");
                using(var foreign=parent.OpenSubKey(Install,false))Need(c.State()=="UnknownUnanchoredPhase"&&foreign!=null&&foreign.ValueCount==1&&Object.Equals(foreign.GetValue("Foreign"),"reappeared"),"Foreign reappeared key not preserved.");
                Console.WriteLine("PASS: reappeared registry between absent checks refuses phase, preserves foreign key, Unknown.");
            }
            using(var parent=FreshRoot(root,"PartialCase"))
            using(var c=new Context(parent,Path.Combine(temp,"Partial"))){
                c.CreateBoth(true);c.Append("Registered","Registering");c.Append("Removing","Registered");
                Need(!c.RemoveOnce(true),"Foreign anchor mutation allowed registry commit.");
                Need(c.ExactInstall()&&OwnerAnchorNative.FilePresence(c.Link)==Presence.Absent&&Exists(parent,Anchor)&&c.State()=="UnknownAuthority","Partial commit failure not faithfully refused.");
                using(var anchor=parent.OpenSubKey(Anchor+"\\Removing",false))Need(anchor!=null&&Object.Equals(anchor.GetValue("SealedSha256"),new string('f',64)),"Foreign anchor change not preserved.");
                Need(OwnerAnchorNative.FilePresence(c.FileFor("Removed"))==Presence.Absent,"Partial failure fabricated Removed phase.");
                Console.WriteLine("PASS: actual foreign anchor race after link deletion rolls back registry, partial remains Unknown, no retry or fabricated completion.");
            }
        }
        static int Main(string[] args){
            if(args.Length!=0)return 64;
            string name="CafeCenterOwnerAnchorReview-"+Guid.NewGuid().ToString("N"),dir=Path.Combine(Path.GetTempPath(),name);
            if(Directory.Exists(dir)||File.Exists(dir))return 65;
            try{
                Directory.CreateDirectory(dir);
                using(var hkcu=RegistryKey.OpenBaseKey(RegistryHive.CurrentUser,RegistryView.Registry64))
                using(var software=hkcu.OpenSubKey("Software",true))
                using(var root=FreshRoot(software,name))Cases(root,dir);
                Console.WriteLine("PASS: disarmed exact two-key retained owner-anchor fixture only.");return 0;
            }catch(Exception e){Console.Error.WriteLine(e.GetType().Name+": "+e.Message);return 1;}
        }
    }
}
