// Source-only native qualification, no production removal entry point.
// Only a fresh random TEMP directory and corresponding HKCU review key.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Security.Principal;
using System.Text;
using Microsoft.Win32;
using Microsoft.Win32.SafeHandles;

internal static class StandaloneUninstallFenceFixture {
    const string Leaf = "CafeLauncherControlCenter";
    const string Receipt = "CafeStandaloneReceipt";
    const string OwnerValue = "a123b456c789d012e345f678a901b234";
    const int KeyAccess = 0x10000 | 0x0001 | 0x0002 | 0x0008 | 0x0100; // DELETE, query/set/enum, 64-bit
    [DllImport("KtmW32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
    static extern SafeFileHandle CreateTransaction(IntPtr attrs,IntPtr unit,uint options,uint level,uint flags,uint timeout,string description);
    [DllImport("KtmW32.dll", SetLastError=true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    static extern bool CommitTransaction(SafeFileHandle transaction);
    [DllImport("KtmW32.dll", SetLastError=true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    static extern bool RollbackTransaction(SafeFileHandle transaction);
    [DllImport("advapi32.dll", CharSet=CharSet.Unicode)]
    static extern int RegOpenKeyTransacted(SafeRegistryHandle parent,string name,uint options,int access,out SafeRegistryHandle result,SafeFileHandle transaction,IntPtr extended);
    [DllImport("advapi32.dll", CharSet=CharSet.Unicode)]
    static extern int RegCreateKeyEx(SafeRegistryHandle parent,string name,int reserved,string cls,int options,int access,IntPtr security,out SafeRegistryHandle result,out int disposition);
    // These are test-only nontransacted foreign writer attempts; the actual
    // candidate delete continues to use only the exact transacted handle.
    [DllImport("advapi32.dll", CharSet=CharSet.Unicode)]
    static extern int RegSetValueEx(SafeRegistryHandle key,string name,int reserved,uint type,byte[] bytes,uint count);
    [DllImport("advapi32.dll", CharSet=CharSet.Unicode)]
    static extern int RegDeleteKeyEx(SafeRegistryHandle parent,string name,int access,int reserved);
    [DllImport("ntdll.dll")]
    static extern int NtDeleteKey(SafeRegistryHandle key);

    static void Need(bool ok,string message){if(!ok)throw new InvalidOperationException(message);}
    static string Hash(byte[] bytes){using(var sha=SHA256.Create())return BitConverter.ToString(sha.ComputeHash(bytes)).Replace("-","").ToLowerInvariant();}
    static readonly UTF8Encoding Utf8 = new UTF8Encoding(false,true);
    static Dictionary<string,object> Values(){
        return new Dictionary<string,object>(StringComparer.Ordinal){
            {"DisplayName","Cafe Control Center fixture"},{"DisplayVersion","2026.12.27.1"},{"Publisher","CafeLauncher"},
            {"InstallLocation","Disposable review only"},{"UninstallString","No production helper"},
            {"NoModify",1},{"NoRepair",1},{Receipt,OwnerValue}
        };
    }
    static bool ExactValues(RegistryKey key,string expectedReceipt,int expectedSubkeys) {
        try{
            if(key==null||key.SubKeyCount!=expectedSubkeys)return false;
            var expected=Values();expected[Receipt]=expectedReceipt;var names=new HashSet<string>(key.GetValueNames(),StringComparer.Ordinal);
            if(names.Count!=expected.Count)return false;
            foreach(var pair in expected){
                if(!names.Remove(pair.Key))return false;
                var kind=pair.Value is int?RegistryValueKind.DWord:RegistryValueKind.String;
                if(key.GetValueKind(pair.Key)!=kind || !Object.Equals(key.GetValue(pair.Key,null,RegistryValueOptions.DoNotExpandEnvironmentNames),pair.Value))return false;
            }
            return names.Count==0;
        }catch{return false;}
    }
    static bool Exact(RegistryKey key){return ExactValues(key,OwnerValue,0);}
    // Private exact held key transaction. No name-based delete is used here.
    // Native Windows fixture must establish that NtDeleteKey participates in
    // this transaction; rollback and peer visibility tests below prove it.
    sealed class Tx : IDisposable {
        SafeFileHandle transaction;
        RegistryKey key;
        bool staged,committed;
        internal int StageStatus = Int32.MinValue; // no native call
        internal int CommitError = Int32.MinValue;

        internal Tx(RegistryKey parent){
            transaction=CreateTransaction(IntPtr.Zero,IntPtr.Zero,0,0,0,3000,"Cafe disposable registry proof");
            if(transaction==null||transaction.IsInvalid)throw new InvalidOperationException("Registry transactions unavailable.");
            SafeRegistryHandle held;
            int result=RegOpenKeyTransacted(parent.Handle,Leaf,0,KeyAccess,out held,transaction,IntPtr.Zero);
            if(result!=0||held==null||held.IsInvalid){if(held!=null)held.Dispose();transaction.Dispose();throw new InvalidOperationException("Exact transacted leaf open failed.");}
            key=RegistryKey.FromHandle(held,RegistryView.Registry64);
        }
        internal bool Fence(){
            // Exact read, then same-value transacted write to establish a
            // write-intent isolation fence. It never changes visible metadata.
            if(!Exact(key))return false;
            try{key.SetValue(Receipt,OwnerValue,RegistryValueKind.String);return Exact(key);}catch{return false;}
        }
        internal bool Stage(){
            if(staged||!Exact(key))return false;
            return StageHeldAfterCheckForFixture();
        }
        // Test-only split exposes the otherwise immediate compare/delete
        // boundary inside this private fixture class, never a real helper.
        internal bool CheckExactForFixture(){return !staged&&Exact(key);}
        internal bool StageHeldAfterCheckForFixture(){
            if(staged)return false;
            try{
                // Delete only the actual read/fenced handle, not whichever
                // other leaf might now happen to have the same name.
                StageStatus=NtDeleteKey(key.Handle);staged=StageStatus==0;
                return staged;
            }catch{return false;}
        }
        internal bool Commit(){
            if(!staged||committed)return false;
            // Close the deleted transacted key before a transaction commit.
            if(key!=null){key.Dispose();key=null;}
            committed=CommitTransaction(transaction);
            CommitError=committed?0:Marshal.GetLastWin32Error();
            return committed;
        }
        public void Dispose(){
            if(key!=null){key.Dispose();key=null;}
            if(transaction!=null){
                if(!committed)RollbackTransaction(transaction);
                transaction.Dispose();transaction=null;
            }
        }
    }
    static void CreateOwned(RegistryKey parent){
        using(var key=parent.CreateSubKey(Leaf)){
            Need(key!=null,"Fixture leaf creation failed.");
            foreach(var p in Values())key.SetValue(p.Key,p.Value,p.Value is int?RegistryValueKind.DWord:RegistryValueKind.String);
        }
    }
    static bool IsExact(RegistryKey parent){using(var key=parent.OpenSubKey(Leaf,false))return Exact(key);}
    static bool Exists(RegistryKey parent){using(var key=parent.OpenSubKey(Leaf,false))return key!=null;}
    static void Reset(RegistryKey parent){if(Exists(parent))parent.DeleteSubKeyTree(Leaf,false);CreateOwned(parent);}
    static RegistryKey CreateNewRoot(RegistryKey parent,string name){
        SafeRegistryHandle held;int disposition;
        int result=RegCreateKeyEx(parent.Handle,name,0,null,0,0x2011F,IntPtr.Zero,out held,out disposition);
        if(result!=0||held==null||held.IsInvalid||disposition!=1){
            if(held!=null)held.Dispose();
            throw new InvalidOperationException("Fixture registry root not freshly created.");
        }
        return RegistryKey.FromHandle(held,RegistryView.Registry64);
    }
    static int SetForeignValue(SafeRegistryHandle handle,string value){
        byte[] data=Encoding.Unicode.GetBytes(value+"\0");
        return RegSetValueEx(handle,Receipt,0,1,data,(uint)data.Length); // REG_SZ
    }
    static bool ExpectedConflict(int code){return code==6800||code==6701||code==6704||code==1018;}
    static void ReportRace(string label,int external,int stage,int commit,long ms){
        Console.WriteLine(label+": externalWin32="+external+" stageNt=0x"+unchecked((uint)stage).ToString("x8")+" commitWin32="+commit+" elapsedMs="+ms);
    }
    // A positive native test of the final check/deletion and staged-delete
    // commit gaps, where no second Exact() can hide a broken native identity
    // fence. This routine is reachable only from the random inert fixture.
    static void FinalWriterBoundary(RegistryKey parent,bool afterStage){
        Reset(parent);
        int code,stage,commit;long elapsed;bool deleted;
        using(var writer=parent.OpenSubKey(Leaf,true))
        using(var tx=new Tx(parent)){
            Need(writer!=null&&tx.Fence()&&tx.CheckExactForFixture(),"Final boundary setup failed.");
            if(afterStage)Need(tx.StageHeldAfterCheckForFixture(),"Could not stage exact held deletion before competing write.");
            var clock=Stopwatch.StartNew();
            code=SetForeignValue(writer.Handle,"foreign-final-boundary");
            // Deliberately DO NOT re-read after the external attempt.
            deleted=(afterStage||tx.StageHeldAfterCheckForFixture())&&tx.Commit();
            stage=tx.StageStatus;commit=tx.CommitError;elapsed=clock.ElapsedMilliseconds;
        }
        ReportRace(afterStage?"Post-stage before-commit writer":"Post-compare before-delete writer",code,stage,commit,elapsed);
        Need(elapsed<6000,"Final boundary deadline inconclusive.");
        if(code==0){
            Need(!deleted,"Foreign final-boundary value deleted.");
            using(var key=parent.OpenSubKey(Leaf,false))Need(ExactValues(key,"foreign-final-boundary",0),"Exact foreign final-boundary state not preserved.");
        }else{
            Need(ExpectedConflict(code),"Unknown final-boundary competing writer result.");
            if(deleted)Need(!Exists(parent),"Own final-boundary commit did not remove exact original.");
            else Need(IsExact(parent),"Final-boundary refusal changed original metadata.");
        }
        Console.WriteLine("PASS: final native boundary exact state ("+(afterStage?"post-stage":"post-compare")+").");
    }

    static void FinalReplacementBoundary(RegistryKey parent){
        Reset(parent);
        int external,create=Int32.MinValue,write=Int32.MinValue,disposition=0,stage,commit;
        long elapsed;bool deleted;
        using(var tx=new Tx(parent)){
            Need(tx.Fence()&&tx.CheckExactForFixture(),"Final replacement boundary setup failed.");
            var clock=Stopwatch.StartNew();
            external=RegDeleteKeyEx(parent.Handle,Leaf,0x0100,0);
            if(external==0){
                SafeRegistryHandle replacement;
                create=RegCreateKeyEx(parent.Handle,Leaf,0,null,0,0x2011F,IntPtr.Zero,out replacement,out disposition);
                if(create==0&&replacement!=null&&!replacement.IsInvalid){
                    using(replacement){if(disposition==1)write=SetForeignValue(replacement,"foreign-final-name");}
                }else if(replacement!=null)replacement.Dispose();
            }
            // No second read: exact previously checked key handle is the
            // only target, so a new leaf at the old name cannot be removed.
            deleted=tx.StageHeldAfterCheckForFixture()&&tx.Commit();
            stage=tx.StageStatus;commit=tx.CommitError;elapsed=clock.ElapsedMilliseconds;
        }
        ReportRace("Post-compare before-delete replacement",external,stage,commit,elapsed);
        Console.WriteLine("Final name replacement: createWin32="+create+" disposition="+disposition+" writeWin32="+write);
        Need(elapsed<6000,"Final name replacement deadline inconclusive.");
        if(external==0){
            Need(!deleted&&create==0&&disposition==1&&write==0,"Final name replacement partial or original transaction committed.");
            using(var key=parent.OpenSubKey(Leaf,false))Need(key!=null&&key.SubKeyCount==0&&key.ValueCount==1&&key.GetValueNames()[0]==Receipt&&key.GetValueKind(Receipt)==RegistryValueKind.String&&Object.Equals(key.GetValue(Receipt),"foreign-final-name"),"Exact foreign final name not preserved.");
        }else{
            Need(ExpectedConflict(external)&&create==Int32.MinValue&&write==Int32.MinValue,"Unknown final name conflict.");
            if(deleted)Need(!Exists(parent),"Final name original commit unconfirmed.");
            else Need(IsExact(parent),"Final name refusal changed original.");
        }
        Console.WriteLine("PASS: final name-boundary exact held identity.");
    }

    static void RegistryFixture(string name){
        using(var hkcu=RegistryKey.OpenBaseKey(RegistryHive.CurrentUser,RegistryView.Registry64))
        using(var software=hkcu.OpenSubKey("Software",true)){
            Need(software!=null,"HKCU Software unavailable.");
            using(var old=software.OpenSubKey(name,false))Need(old==null,"Fixture registry root collision.");
            using(var parent=CreateNewRoot(software,name)){
                Need(parent!=null,"Fixture registry parent unavailable.");
                try{
                    CreateOwned(parent);
                    using(var tx=new Tx(parent)){
                        Need(tx.Fence(),"Exact transacted write-intent fence failed.");
                        Need(tx.Stage(),"Exact held leaf deletion failed.");
                        // A peer must see the unchanged registry until commit.
                        Need(IsExact(parent),"Held deletion escaped transaction before commit.");
                    }
                    Need(IsExact(parent),"Rollback did not preserve exact owned leaf.");
                    Console.WriteLine("PASS: exact held NtDeleteKey rollback/peer visibility.");
                    using(var tx=new Tx(parent)){Need(tx.Fence()&&tx.Stage()&&tx.Commit(),"Exact transacted delete/commit failed.");}
                    Need(!Exists(parent),"Committed exact registry leaf still present.");
                    Console.WriteLine("PASS: exact held registry leaf commit.");

                    CreateOwned(parent);
                    // Pre-existing nontransacted writer competes after fence.
                    bool deleted=false;int writerCode,stage,commit;long elapsed;
                    using(var writer=parent.OpenSubKey(Leaf,true))
                    using(var tx=new Tx(parent)){
                        Need(writer!=null&&tx.Fence(),"Writer race fixture setup failed.");
                        var clock=Stopwatch.StartNew();
                        writerCode=SetForeignValue(writer.Handle,"foreign-receipt");
                        deleted=tx.Stage()&&tx.Commit();
                        stage=tx.StageStatus;commit=tx.CommitError;elapsed=clock.ElapsedMilliseconds;
                    }
                    ReportRace("Same-leaf race",writerCode,stage,commit,elapsed);
                    Need(elapsed<6000,"Same-leaf deadline inconclusive.");
                    if(writerCode==0){
                        Need(!deleted,"Concurrent foreign value was deleted.");
                        using(var key=parent.OpenSubKey(Leaf,false))Need(ExactValues(key,"foreign-receipt",0),"Exact foreign value poststate did not survive.");
                    }else{
                        Need(ExpectedConflict(writerCode),"Unknown competing writer error; inconclusive.");
                        // A blocked writer must either allow the exact own
                        // commit or positively preserve the exact old key.
                        if(deleted)Need(!Exists(parent),"Own commit did not remove exact key.");
                        else Need(IsExact(parent),"Both operations failed with changed registry state.");
                    }
                    Console.WriteLine("PASS: same-leaf race exact outcome characterized.");

                    Reset(parent);
                    int deleteCode,createCode=Int32.MinValue,writeCode=Int32.MinValue,disposition=0;
                    deleted=false;
                    using(var tx=new Tx(parent)){
                        Need(tx.Fence(),"Replacement race fixture setup failed.");
                        var clock=Stopwatch.StartNew();
                        deleteCode=RegDeleteKeyEx(parent.Handle,Leaf,0x0100,0);
                        if(deleteCode==0){
                            SafeRegistryHandle replacement;
                            createCode=RegCreateKeyEx(parent.Handle,Leaf,0,null,0,0x2011F,IntPtr.Zero,out replacement,out disposition);
                            if(createCode==0&&replacement!=null&&!replacement.IsInvalid){
                                using(replacement){if(disposition==1)writeCode=SetForeignValue(replacement,"foreign-replacement");}
                            }else if(replacement!=null)replacement.Dispose();
                        }
                        deleted=tx.Stage()&&tx.Commit();
                        stage=tx.StageStatus;commit=tx.CommitError;elapsed=clock.ElapsedMilliseconds;
                    }
                    ReportRace("Name replacement race",deleteCode,stage,commit,elapsed);
                    Console.WriteLine("Name replacement: createWin32="+createCode+" disposition="+disposition+" writeWin32="+writeCode);
                    Need(elapsed<6000,"Name replacement deadline inconclusive.");
                    if(deleteCode==0){
                        // Original removal is an intermediate mutation, even
                        // if recreating the name later fails. Never classify
                        // this partial external change as a passing refusal.
                        Need(!deleted,"Transaction committed after external original deletion.");
                        Need(createCode==0&&disposition==1&&writeCode==0,"External original deleted but foreign replacement incomplete; inconclusive.");
                        using(var key=parent.OpenSubKey(Leaf,false)){
                            Need(key!=null&&key.SubKeyCount==0&&key.ValueCount==1&&key.GetValueNames()[0]==Receipt&&key.GetValueKind(Receipt)==RegistryValueKind.String&&Object.Equals(key.GetValue(Receipt),"foreign-replacement"),"Exact foreign replacement did not survive.");
                        }
                    }else{
                        Need(ExpectedConflict(deleteCode),"Unknown competing deletion error; inconclusive.");
                        Need(createCode==Int32.MinValue&&writeCode==Int32.MinValue,"Unexpected replacement attempt after failed deletion.");
                        if(deleted)Need(!Exists(parent),"Own exact commit did not remove original.");
                        else Need(IsExact(parent),"Both operations failed with changed registry state.");
                    }
                    Console.WriteLine("PASS: registry name race exact outcome characterized.");

                    Reset(parent);
                    int childCreate,childWrite=Int32.MinValue,childDisposition=0;deleted=false;
                    using(var writer=parent.OpenSubKey(Leaf,true))
                    using(var tx=new Tx(parent)){
                        Need(writer!=null&&tx.Fence(),"Subkey race fixture setup failed.");
                        var clock=Stopwatch.StartNew();
                        SafeRegistryHandle foreignChild;
                        childCreate=RegCreateKeyEx(writer.Handle,"ForeignChild",0,null,0,0x2011F,IntPtr.Zero,out foreignChild,out childDisposition);
                        if(childCreate==0&&foreignChild!=null&&!foreignChild.IsInvalid){
                            using(foreignChild){if(childDisposition==1)childWrite=SetForeignValue(foreignChild,"foreign-child");}
                        }else if(foreignChild!=null)foreignChild.Dispose();
                        deleted=tx.Stage()&&tx.Commit();
                        stage=tx.StageStatus;commit=tx.CommitError;elapsed=clock.ElapsedMilliseconds;
                    }
                    ReportRace("Foreign subkey race",childCreate,stage,commit,elapsed);
                    Console.WriteLine("Foreign subkey: disposition="+childDisposition+" writeWin32="+childWrite);
                    Need(elapsed<6000,"Foreign subkey deadline inconclusive.");
                    if(childCreate==0){
                        Need(!deleted&&childDisposition==1&&childWrite==0,"Created foreign subkey changed or was incompletely observed.");
                        using(var key=parent.OpenSubKey(Leaf,false)){
                            Need(ExactValues(key,OwnerValue,1),"Exact original metadata with foreign subkey not preserved.");
                            using(var child=key.OpenSubKey("ForeignChild",false))Need(child!=null&&child.SubKeyCount==0&&child.ValueCount==1&&child.GetValueNames()[0]==Receipt&&child.GetValueKind(Receipt)==RegistryValueKind.String&&Object.Equals(child.GetValue(Receipt),"foreign-child"),"Exact foreign subkey not preserved.");
                        }
                    }else{
                        Need(ExpectedConflict(childCreate)&&childWrite==Int32.MinValue,"Unknown competing subkey error; inconclusive.");
                        if(deleted)Need(!Exists(parent),"Own exact commit did not remove original.");
                        else Need(IsExact(parent),"Competing subkey refusal changed registry.");
                    }
                    Console.WriteLine("PASS: foreign subkey race exact outcome characterized.");

                    FinalWriterBoundary(parent,false);
                    FinalReplacementBoundary(parent);
                    FinalWriterBoundary(parent,true);

                    Reset(parent);
                    using(var key=parent.OpenSubKey(Leaf,true))
                    using(var sub=key.CreateSubKey("ForeignChild"))sub.SetValue("Keep","yes");
                    using(var tx=new Tx(parent))Need(!tx.Fence()&&!tx.Stage(),"Foreign subkey admitted.");
                    using(var key=parent.OpenSubKey(Leaf,false))
                    using(var sub=key.OpenSubKey("ForeignChild",false))Need(sub!=null&&Object.Equals(sub.GetValue("Keep"),"yes"),"Foreign subkey removed.");
                    Console.WriteLine("PASS: no subtree deletion.");
                }finally{
                    // Only the uniquely created isolated fixture root; never
                    // the real Installed Apps path or any parent subtree.
                    if(Exists(parent))parent.DeleteSubKeyTree(Leaf,false);
                }
            }
            software.DeleteSubKey(name,false);
        }
    }

    [StructLayout(LayoutKind.Sequential)]
    struct FileInfoNative {
        public uint Attributes;
        public System.Runtime.InteropServices.ComTypes.FILETIME Creation,Access,Write;
        public uint Volume,SizeHigh,SizeLow,Links,IndexHigh,IndexLow;
    }
    [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)]
    static extern SafeFileHandle CreateFile(string path,uint access,uint share,IntPtr security,uint disposition,uint flags,IntPtr template);
    [DllImport("kernel32.dll",SetLastError=true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    static extern bool GetFileInformationByHandle(SafeFileHandle handle,out FileInfoNative info);
    [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)]
    static extern uint GetFinalPathNameByHandle(SafeFileHandle handle,StringBuilder path,uint size,uint flags);
    static string VerifyHandle(SafeFileHandle handle,string expected,bool directory){
        FileInfoNative info=new FileInfoNative();
        Need(handle!=null&&!handle.IsInvalid&&GetFileInformationByHandle(handle,out info),"Held file metadata unavailable.");
        Need((info.Attributes&0x400)==0&&((info.Attributes&0x10)!=0)==directory&&(directory||info.Links==1),"Wrong/reparse/hard-linked object type.");
        var path=new StringBuilder(32768);
        uint count=GetFinalPathNameByHandle(handle,path,(uint)path.Capacity,0);
        Need(count>0&&count<path.Capacity&&String.Equals(path.ToString(),@"\\?\"+expected,StringComparison.OrdinalIgnoreCase),"Held native path differs.");
        return info.Volume.ToString("x8")+":"+info.IndexHigh.ToString("x8")+info.IndexLow.ToString("x8");
    }
    static SafeFileHandle HoldDirectory(string path,out string identity){
        // OPEN_REPARSE_POINT + BACKUP_SEMANTICS, no FILE_SHARE_DELETE.
        var held=CreateFile(path,0x80,3,IntPtr.Zero,3,0x02200000,IntPtr.Zero);
        try{identity=VerifyHandle(held,path,true);return held;}catch{if(held!=null)held.Dispose();throw;}
    }
    static FileStream HoldProof(string path,string expectedDigest){
        var held=CreateFile(path,0x80000000,1,IntPtr.Zero,3,0x00200000,IntPtr.Zero);
        try{
            VerifyHandle(held,path,false);
            var stream=new FileStream(held,FileAccess.Read);
            try{
                Need(stream.Length>0&&stream.Length<=131072,"Held proof size differs.");
                byte[] b=new byte[(int)stream.Length];int done=0;
                while(done<b.Length){int n=stream.Read(b,done,b.Length-done);Need(n>0,"Held proof truncated.");done+=n;}
                Need(Hash(b)==expectedDigest&&stream.ReadByte()==-1,"Held proof digest differs.");
                stream.Position=0;
                return stream; // stream owns held handle
            }catch{stream.Dispose();throw;}
        }catch{if(held!=null)held.Dispose();throw;}
    }
    static bool Blocked(Action action){
        try{action();return false;}catch(IOException){return true;}catch(UnauthorizedAccessException){return true;}
    }
    static byte[] Phase(string state,string owner,string rootId,string registration,string previous){
        // Fixed inert canonical shape only; no production state parser.
        return Utf8.GetBytes("StandaloneUninstallFenceReview-v1|"+state+"|"+owner+"|"+rootId+"|"+registration+"|"+previous);
    }
    static string AppendPhase(string path,byte[] clear,byte[] entropy){
        byte[] sealedBytes=ProtectedData.Protect(clear,entropy,DataProtectionScope.CurrentUser);
        using(var stream=new FileStream(path,FileMode.CreateNew,FileAccess.Write,FileShare.None)){
            stream.Write(sealedBytes,0,sealedBytes.Length);stream.Flush(true);
        }
        return Hash(sealedBytes);
    }
    static bool ExactPhase(string path,byte[] expected,byte[] entropy,string expectedSealedSha){
        try{
            using(var held=CreateFile(path,0x80000000,1,IntPtr.Zero,3,0x00200000,IntPtr.Zero)){
                VerifyHandle(held,path,false);
                using(var stream=new FileStream(held,FileAccess.Read)){
                    if(stream.Length<1||stream.Length>65536)return false;
                    byte[] bytes=new byte[(int)stream.Length];int done=0;
                    while(done<bytes.Length){int n=stream.Read(bytes,done,bytes.Length-done);if(n<=0)return false;done+=n;}
                    if(stream.ReadByte()!=-1||Hash(bytes)!=expectedSealedSha)return false;
                    var clear=ProtectedData.Unprotect(bytes,entropy,DataProtectionScope.CurrentUser);
                    return Hash(clear)==Hash(expected);
                }
            }
        }catch{return false;}
    }
    static void FileFixture(string dir){
        Directory.CreateDirectory(dir);
        string center=Path.Combine(dir,"Center");Directory.CreateDirectory(center);
        string helper=Path.Combine(center,"helper.ps1"), companion=Path.Combine(center,"companion.ps1");
        byte[] h=Utf8.GetBytes("# inert helper; never execute"), c=Utf8.GetBytes("# inert companion; never execute");
        File.WriteAllBytes(helper,h);File.WriteAllBytes(companion,c);
        string rootId,centerId;
        using(var root=HoldDirectory(dir,out rootId))
        using(var owned=HoldDirectory(center,out centerId))
        using(var holdHelper=HoldProof(helper,Hash(h)))
        using(var holdCompanion=HoldProof(companion,Hash(c))){
            Need(Blocked(()=>File.Move(helper,helper+".foreign")),"Held helper pathname could be swapped.");
            Need(Blocked(()=>File.Move(companion,companion+".foreign")),"Held companion pathname could be swapped.");
            Need(Blocked(()=>Directory.Move(center,center+".foreign")),"Held Center ancestry could be swapped.");
            Need(Blocked(()=>Directory.Move(dir,dir+".foreign")),"Held root ancestry could be swapped.");
            Console.WriteLine("PASS: native held proof paths and ancestor rename refusal.");
            string owner;using(var actor=WindowsIdentity.GetCurrent())owner=actor.User.Value;
            string registration=Guid.NewGuid().ToString("N");
            byte[] entropy=Utf8.GetBytes(dir.ToUpperInvariant()+"|"+owner+"|"+rootId+"|"+centerId);
            string first=Path.Combine(center,"registering.v1"), second=Path.Combine(center,"registered.v1");
            byte[] one=Phase("Registering",owner,rootId,registration,new string('0',64));
            string prior=AppendPhase(first,one,entropy);
            Need(ExactPhase(first,one,entropy,prior),"DPAPI rooted register record mismatch.");
            Need(Blocked(()=>AppendPhase(first,one,entropy)),"Create-only journal phase overwritten.");
            byte[] two=Phase("Registered",owner,rootId,registration,prior);
            string secondPin=AppendPhase(second,two,entropy);
            Need(ExactPhase(second,two,entropy,secondPin),"DPAPI append-only next phase mismatch.");
            Need(!ExactPhase(second,Phase("Registered",owner,rootId,registration,new string('f',64)),entropy,secondPin),"Mismatched prior journal identity accepted.");
            Need(!ExactPhase(second,two,Utf8.GetBytes("wrong-root-owner-identity"),secondPin),"Wrong root/owner DPAPI entropy accepted.");
            // DPAPI may accept appended bytes; the held sealed outer pin
            // must reject those even if the decrypted canonical text matches.
            using(var append=new FileStream(second,FileMode.Append,FileAccess.Write,FileShare.None)){append.WriteByte(99);append.Flush(true);}
            Need(!ExactPhase(second,two,entropy,secondPin),"Appended sealed envelope accepted.");
            string torn=Path.Combine(center,"removing.v1");byte[] shortBytes=new byte[]{1,2,3};File.WriteAllBytes(torn,shortBytes);
            Need(!ExactPhase(torn,Phase("Removing",owner,rootId,registration,secondPin),entropy,Hash(shortBytes)),"Torn phase accepted.");
            Console.WriteLine("PASS: append-only DPAPI phase collision, prior/root identity and torn record refusal.");
            Need(Hash(File.ReadAllBytes(helper))==Hash(h)&&Hash(File.ReadAllBytes(companion))==Hash(c),"Shared inert proof bytes changed.");
        }
    }
    static int Main(string[] args){
        if(args.Length!=0)return 64;
        string name="CafeCenterUninstallTxReview-"+Guid.NewGuid().ToString("N"), dir=Path.Combine(Path.GetTempPath(),name);
        if(Directory.Exists(dir)||File.Exists(dir))return 65;
        try{RegistryFixture(name);FileFixture(dir);Console.WriteLine("PASS: disarmed native uninstall fence qualification only.");return 0;}
        catch(Exception e){Console.Error.WriteLine(e.GetType().Name+": "+e.Message);return 1;}
        // The hosted fixture directory is ephemeral. Deliberately do not
        // chase a path that might have moved during an unexpected race.

    }
}
