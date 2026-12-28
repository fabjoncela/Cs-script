// Disposable-only same native core, never actual Installed Apps or a helper launch.
using System;
using System.IO;
using System.Collections.Generic;
using System.Text;
using System.Security.Principal;
using System.Runtime.InteropServices;
using Microsoft.Win32;
using Microsoft.Win32.SafeHandles;
namespace CafeLauncher.CenterStandalone {
    internal static class StandaloneRemovalIntegrationFixture {
        [DllImport("advapi32.dll",CharSet=CharSet.Unicode)]
        static extern int RegCreateKeyEx(SafeRegistryHandle parent,string name,int reserved,string cls,int options,int access,IntPtr security,out SafeRegistryHandle result,out int disposition);
        static void Need(bool ok,string message){if(!ok)throw new InvalidOperationException(message);}
        static readonly UTF8Encoding Utf8=new UTF8Encoding(false,true);
        static RegistryKey NewFixtureRoot(RegistryKey parent,string name){
            SafeRegistryHandle h;int disposition;
            int code=RegCreateKeyEx(parent.Handle,name,0,null,0,0x2011F,IntPtr.Zero,out h,out disposition);
            if(code!=0||h==null||h.IsInvalid||disposition!=1){if(h!=null)h.Dispose();throw new InvalidOperationException("Fixture root must be new.");}
            return RegistryKey.FromHandle(h,RegistryView.Registry64);
        }
        static bool Exact(RegistryKey parent,Dictionary<string,object> values){
            using(var key=parent.OpenSubKey(ExactRegistryLeafTransaction.Leaf,false))return ExactRegistryLeafTransaction.Exact(key,values);
        }
        static bool Exists(RegistryKey parent){using(var key=parent.OpenSubKey(ExactRegistryLeafTransaction.Leaf,false))return key!=null;}
        static bool Rejected(Action action){try{action();return false;}catch(InvalidOperationException){return true;}catch(InvalidDataException){return true;}}
        static Dictionary<string,object> Values(string center,string receipt){
            return new Dictionary<string,object>(StringComparer.Ordinal){
                {"DisplayName","Cafe Control Center"},{"DisplayVersion","2026.12.24.19"},{"Publisher","CafeLauncher"},
                {"InstallLocation",center},{"UninstallString","Inert fixture; never execute"},{"NoModify",1},{"NoRepair",1},
                {ExactRegistryLeafTransaction.Receipt,receipt}
            };
        }
        static string FileOf(string root,string name,byte[] bytes){
            string path=Path.Combine(root,name);
            using(var f=new FileStream(path,FileMode.CreateNew,FileAccess.Write,FileShare.None)){f.Write(bytes,0,bytes.Length);f.Flush(true);}
            return path;
        }
        static void Run(RegistryKey parent,string dir){
            string shared=Path.Combine(dir,"Center");Directory.CreateDirectory(shared);
            string programs=Path.Combine(dir,"Programs");Directory.CreateDirectory(programs);
            var companionBytes=Utf8.GetBytes("# inert exact companion");
            var helperBytes=Utf8.GetBytes("# inert exact helper");
            var linkBytes=Utf8.GetBytes("inert standalone shortcut bytes; never open");
            var sentinel=Utf8.GetBytes("shared base, slot, rollback and pairing preserved");
            string companion=FileOf(shared,"CafeControlCenter.ps1",companionBytes),helper=FileOf(shared,"StandaloneHelper.inert",helperBytes);
            string baseFile=FileOf(shared,"Base.inert",sentinel),slot=FileOf(shared,"Slot.inert",sentinel),rollback=FileOf(shared,"Rollback.inert",sentinel),pair=FileOf(shared,"Pair.inert",sentinel);
            string link=FileOf(programs,"Cafe Control Center.lnk",linkBytes);
            using(var root=ExactFileLease.Directory(dir))
            using(var center=ExactFileLease.Directory(shared))
            using(var start=ExactFileLease.Directory(programs))
            using(var companionProof=ExactFileLease.ReadProof(companion,ExactFileLease.Sha(companionBytes),131072))
            using(var helperProof=ExactFileLease.ReadProof(helper,ExactFileLease.Sha(helperBytes),131072)){
                string linkId;
                using(var old=ExactFileLease.ReadProof(link,ExactFileLease.Sha(linkBytes),65536))linkId=old.Identity;
                string owner;using(var actor=WindowsIdentity.GetCurrent())owner=actor.User.Value;
                byte[] entropy=Utf8.GetBytes("DisposableStandaloneRemovalReview|"+owner+"|"+root.Identity+"|"+center.Identity+"|"+start.Identity);
                string reg=Guid.NewGuid().ToString("N");
                byte[] one=Utf8.GetBytes("Registering|"+reg+"|"+linkId+"|"+ExactFileLease.Sha(linkBytes));
                string registering=Path.Combine(shared,"registering.v1");
                string genesis=SealedPhaseReview.AppendNew(registering,one,entropy);
                byte[] heldGenesis=File.ReadAllBytes(registering);
                Need(SealedPhaseReview.IsExact(heldGenesis,genesis,one,entropy),"Exact synthetic genesis refused.");
                // The test alone retains this digest; production's persistent
                // independently anchored genesis/phase binding is unavailable.
                var values=Values(shared,reg+":"+genesis);
                // Separate exact disposable collision parent. Never adopt or
                // delete genuinely unrelated leaf contents in registration.
                using(var collisionParent=parent.CreateSubKey("ForeignCollision")){
                    using(var foreign=collisionParent.CreateSubKey(ExactRegistryLeafTransaction.Leaf))foreign.SetValue("Foreign","keep",RegistryValueKind.String);
                    Need(Rejected(()=>{using(var collision=ExactRegistryLeafTransaction.CreateOnly(collisionParent,values)){} }),"Foreign registry entry adopted.");
                    using(var foreign=collisionParent.OpenSubKey(ExactRegistryLeafTransaction.Leaf,false))
                        Need(foreign!=null&&foreign.SubKeyCount==0&&foreign.ValueCount==1&&Object.Equals(foreign.GetValue("Foreign"),"keep"),"Foreign registry entry changed.");
                }
                string replacement=FileOf(programs,"SameBytes.inert",linkBytes);
                Need(Rejected(()=>{using(var wrong=ExactFileLease.DeleteOriginalLink(replacement,linkId,ExactFileLease.Sha(linkBytes))){} }),"Same-byte different link identity admitted.");
                Need(File.Exists(replacement)&&File.Exists(link),"Foreign same-byte link changed.");
                Console.WriteLine("PASS: foreign registry collision and same-byte replacement refusal.");

                using(var abandoned=ExactRegistryLeafTransaction.CreateOnly(parent,values))Need(abandoned.PopulateNew(),"Inert register prepare failed.");
                Need(!Exists(parent),"Interrupted registration escaped rollback.");
                Console.WriteLine("PASS: create-only exact registration rollback invisible.");

                using(var registration=ExactRegistryLeafTransaction.CreateOnly(parent,values)){
                    Need(registration.PopulateNew()&&registration.CommitOnce(),"Exact create-only registration failed.");
                    Need(!registration.CommitOnce(),"Repeated registry commit accepted.");
                }
                Need(Exact(parent,values),"Exact registration not committed.");
                Need(Rejected(()=>{using(var collision=ExactRegistryLeafTransaction.CreateOnly(parent,values)){} }),"Existing registry key adopted.");
                Need(Exact(parent,values),"Existing own/foreign collision mutated metadata.");
                Console.WriteLine("PASS: exact fresh registration, duplicate create refusal.");
                byte[] two=Utf8.GetBytes("Registered|"+reg+"|"+genesis);
                string registered=Path.Combine(shared,"registered.v1");
                string registeredSha=SealedPhaseReview.AppendNew(registered,two,entropy);
                byte[] heldRegistered=File.ReadAllBytes(registered);
                Need(SealedPhaseReview.IsExact(heldRegistered,registeredSha,two,entropy),"Exact registered phase refused.");

                byte[] three=Utf8.GetBytes("Removing|"+reg+"|"+registeredSha);
                string removing=Path.Combine(shared,"removing.v1");
                string removingSha=SealedPhaseReview.AppendNew(removing,three,entropy);
                Need(SealedPhaseReview.IsExact(File.ReadAllBytes(removing),removingSha,three,entropy),"Durable removing phase refused.");
                var wrongValues=new Dictionary<string,object>(values,StringComparer.Ordinal);
                wrongValues[ExactRegistryLeafTransaction.Receipt]=new string('f',32)+":"+genesis;
                using(var foreign=ExactRegistryLeafTransaction.OpenOwned(parent,wrongValues))Need(!foreign.FenceOwned()&&!foreign.StageHeldDelete(),"Foreign receipt marked for deletion.");
                Need(Exact(parent,values),"Wrong receipt attempt changed registry.");
                // Durable Removing precedes native stage. Simulated link
                // failure causes disposal/rollback; exact phase survives.
                using(var abandoned=ExactRegistryLeafTransaction.OpenOwned(parent,values))
                    Need(abandoned.FenceOwned()&&abandoned.StageHeldDelete(),"Inert removal rollback setup failed.");
                Need(Exact(parent,values)&&File.Exists(link)&&SealedPhaseReview.IsExact(File.ReadAllBytes(removing),removingSha,three,entropy),"Abandoned registry stage or retained phase changed.");
                Console.WriteLine("PASS: staged registry removal rollback preserves exact link, key and durable phase.");
                // Separate explicit fixture recovery of the same preserved
                // Removing phase; no replacement of its trusted outer pin.
                using(var actual=ExactRegistryLeafTransaction.OpenOwned(parent,values)){
                    Need(actual.FenceOwned()&&actual.StageHeldDelete(),"Native exact registry stage failed.");
                    // Exact original native link handle; read proof holders and
                    // roots remain alive through this one mutation/commit.
                    using(var original=ExactFileLease.DeleteOriginalLink(link,linkId,ExactFileLease.Sha(linkBytes))){
                        Need(original.MarkHeldDelete(),"Exact native link delete refused.");
                        Need(!original.MarkHeldDelete(),"Repeated native file delete accepted.");
                    }
                    Need(!File.Exists(link),"Exact disposable link not absent.");
                    Need(actual.CommitOnce(),"Native exact registry commit withheld.");
                }
                Need(!Exists(parent),"Owned disposable registration not absent.");
                byte[] four=Utf8.GetBytes("Removed|"+reg+"|"+removingSha);
                string removed=Path.Combine(shared,"removed.v1");
                string removedSha=SealedPhaseReview.AppendNew(removed,four,entropy);
                Need(SealedPhaseReview.IsExact(File.ReadAllBytes(removed),removedSha,four,entropy),"Exact removed phase refused.");
                byte[] appended=File.ReadAllBytes(removed);Array.Resize(ref appended,appended.Length+1);
                Need(!SealedPhaseReview.IsExact(appended,removedSha,four,entropy),"Appended sealed phase accepted.");
                foreach(string p in new[]{baseFile,slot,rollback,pair})Need(ExactFileLease.Sha(File.ReadAllBytes(p))==ExactFileLease.Sha(sentinel),"Shared state changed.");
                Need(File.Exists(companion)&&File.Exists(helper)&&ExactFileLease.Sha(File.ReadAllBytes(companion))==ExactFileLease.Sha(companionBytes)&&ExactFileLease.Sha(File.ReadAllBytes(helper))==ExactFileLease.Sha(helperBytes)&&File.Exists(replacement)&&ExactFileLease.Sha(File.ReadAllBytes(replacement))==ExactFileLease.Sha(linkBytes),"Shared proof or foreign link payload changed.");
                Console.WriteLine("PASS: one exact disposable standalone link/key removal, shared base/slot/rollback/pair preserved.");
            }
        }
        static int Main(string[] args){
            if(args.Length!=0)return 64;
            string name="CafeStandaloneRemovalCoreReview-"+Guid.NewGuid().ToString("N");
            string dir=Path.Combine(Path.GetTempPath(),name);
            if(Directory.Exists(dir)||File.Exists(dir))return 65;
            try{
                Directory.CreateDirectory(dir);
                using(var hkcu=RegistryKey.OpenBaseKey(RegistryHive.CurrentUser,RegistryView.Registry64))
                using(var software=hkcu.OpenSubKey("Software",true))
                using(var parent=NewFixtureRoot(software,name)){Run(parent,dir);}
                // No chase-delete of fixture paths/names if unexpected state.
                // Hosted ephemeral runner owns cleanup.
                Console.WriteLine("PASS: disarmed same-core registration/removal fixture only.");return 0;
            }catch(Exception e){Console.Error.WriteLine(e.GetType().Name+": "+e.Message);return 1;}
        }
    }
}
