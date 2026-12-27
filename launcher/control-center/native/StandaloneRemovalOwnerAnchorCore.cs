// Shared native retained-owner-anchor primitives. This is operation data and
// exact transaction mechanics, not an owner/registration admission. No CLI,
// current-user root resolver or production binding constructor exists.
using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using Microsoft.Win32;
using Microsoft.Win32.SafeHandles;

namespace CafeLauncher.CenterStandalone {
    internal static class OwnerAnchorNative {
        // Exact logical names only. The current host remains disarmed and
        // cannot supply a production parent registry handle.
        internal const string Anchor="StandaloneOwnerAnchorReview";
        internal const string Install="CafeLauncherControlCenter";
        internal static bool FixedName(string name){
            return name==Anchor||name==Install||name=="Registered"||name=="Removing"||name=="Removed";
        }
        internal enum Presence { Present, Absent, Unknown }
        [DllImport("advapi32.dll",CharSet=CharSet.Unicode)]
        static extern int RegOpenKeyEx(SafeRegistryHandle parent,string name,uint options,int access,out SafeRegistryHandle result);
        [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)]
        static extern SafeFileHandle CreateFile(string path,uint access,uint share,IntPtr security,uint disposition,uint flags,IntPtr template);
        internal static Presence FromNative(int code){return code==0?Presence.Present:(code==2?Presence.Absent:Presence.Unknown);}
        internal static Presence FilePresence(string fixedPath){
            // Caller must already hold the exact canonical parent directory.
            // Open reparse point itself; only native FILE_NOT_FOUND is absent.
            var h=CreateFile(fixedPath,0x80000000,7,IntPtr.Zero,3,0x00200000,IntPtr.Zero);
            if(h!=null&&!h.IsInvalid){h.Dispose();return Presence.Present;}
            int code=Marshal.GetLastWin32Error();if(h!=null)h.Dispose();return code==2?Presence.Absent:Presence.Unknown;
        }
        internal static Presence RegistryPresence(RegistryKey ownedParent,string name){
            if(ownedParent==null||!FixedName(name))return Presence.Unknown;
            SafeRegistryHandle h;int code=RegOpenKeyEx(ownedParent.Handle,name,0,0x0101,out h);
            bool valid=h!=null&&!h.IsInvalid;if(h!=null)h.Dispose();
            if(code==0)return valid?Presence.Present:Presence.Unknown;
            return code==2&&!valid?Presence.Absent:Presence.Unknown;
        }
        internal static bool ValuesExact(RegistryKey key,Dictionary<string,object> expected){
            try{
                if(key==null||expected==null||key.ValueCount!=expected.Count)return false;
                var names=new HashSet<string>(key.GetValueNames(),StringComparer.Ordinal);
                foreach(var row in expected)if(!names.Remove(row.Key)||key.GetValueKind(row.Key)!=(row.Value is int?RegistryValueKind.DWord:RegistryValueKind.String)||
                    !Object.Equals(key.GetValue(row.Key,null,RegistryValueOptions.DoNotExpandEnvironmentNames),row.Value))return false;
                return names.Count==0;
            }catch{return false;}
        }
        internal static void PopulateFresh(RegistryKey key,Dictionary<string,object> values){
            if(key==null||values==null||key.ValueCount!=0||key.SubKeyCount!=0)throw new InvalidOperationException("Transacted target not fresh.");
            foreach(var row in values)key.SetValue(row.Key,row.Value,row.Value is int?RegistryValueKind.DWord:RegistryValueKind.String);
            if(!ValuesExact(key,values))throw new InvalidOperationException("Transacted values differ.");
        }
    }

    internal sealed class RetainedOwnerAnchorTransaction : IDisposable {
        const int Access=0x10000|0x0001|0x0002|0x0004|0x0008|0x0100;
        [DllImport("KtmW32.dll",CharSet=CharSet.Unicode,SetLastError=true)]
        static extern SafeFileHandle CreateTransaction(IntPtr a,IntPtr u,uint o,uint l,uint f,uint t,string d);
        [DllImport("KtmW32.dll",SetLastError=true)]
        [return:MarshalAs(UnmanagedType.Bool)] static extern bool CommitTransaction(SafeFileHandle tx);
        [DllImport("KtmW32.dll",SetLastError=true)]
        [return:MarshalAs(UnmanagedType.Bool)] static extern bool RollbackTransaction(SafeFileHandle tx);
        [DllImport("advapi32.dll",CharSet=CharSet.Unicode)]
        static extern int RegCreateKeyTransacted(SafeRegistryHandle parent,string name,int reserved,string cls,int options,int access,IntPtr sec,out SafeRegistryHandle result,out int disposition,SafeFileHandle tx,IntPtr extended);
        [DllImport("advapi32.dll",CharSet=CharSet.Unicode)]
        static extern int RegOpenKeyTransacted(SafeRegistryHandle parent,string name,uint options,int access,out SafeRegistryHandle result,SafeFileHandle tx,IntPtr extended);
        [DllImport("ntdll.dll")] static extern int NtDeleteKey(SafeRegistryHandle key);
        SafeFileHandle tx;
        readonly List<RegistryKey> held=new List<RegistryKey>();
        readonly Dictionary<RegistryKey,string> heldNames=new Dictionary<RegistryKey,string>();
        readonly HashSet<RegistryKey> created=new HashSet<RegistryKey>();
        readonly Dictionary<RegistryKey,Dictionary<string,object>> populated=new Dictionary<RegistryKey,Dictionary<string,object>>();
        RegistryKey exactOwnerParent;
        bool completed,attempted,stageAttempted,stageSucceeded;
        internal RetainedOwnerAnchorTransaction(){
            tx=CreateTransaction(IntPtr.Zero,IntPtr.Zero,0,0,0,4000,"Cafe retained owner anchor review");
            if(tx==null||tx.IsInvalid)throw new InvalidOperationException("Anchor transaction unavailable.");
        }
        void RequireTarget(RegistryKey parent,string name){
            if(attempted||parent==null||!OwnerAnchorNative.FixedName(name))throw new InvalidOperationException("Fixed transacted target unavailable.");
            // An anchor child name must be relative to this exact transaction's
            // held anchor; top-level Anchor/Install use admitted parent only.
            string heldName;
            bool hasHeldParent=heldNames.TryGetValue(parent,out heldName);
            if(name==OwnerAnchorNative.Anchor||name==OwnerAnchorNative.Install){
                if(hasHeldParent)throw new InvalidOperationException("Fixed owner parent required.");
                if(exactOwnerParent==null)exactOwnerParent=parent;
                else if(!Object.ReferenceEquals(exactOwnerParent,parent))throw new InvalidOperationException("Mixed owner parent refused.");
            }else if(!hasHeldParent||heldName!=OwnerAnchorNative.Anchor)throw new InvalidOperationException("Exact held anchor parent required.");
        }
        RegistryKey Keep(SafeRegistryHandle h,string name){
            var key=RegistryKey.FromHandle(h,RegistryView.Registry64);held.Add(key);heldNames.Add(key,name);return key;
        }
        internal RegistryKey Create(RegistryKey parent,string name){
            RequireTarget(parent,name);
            SafeRegistryHandle h;int disp;
            int code=RegCreateKeyTransacted(parent.Handle,name,0,null,0,Access,IntPtr.Zero,out h,out disp,tx,IntPtr.Zero);
            if(code!=0||h==null||h.IsInvalid||disp!=1){if(h!=null)h.Dispose();throw new InvalidOperationException("Create-only anchor collision.");}
            var key=Keep(h,name);created.Add(key);return key;
        }
        internal void Populate(RegistryKey exactFresh,Dictionary<string,object> values){
            if(attempted||!created.Contains(exactFresh)||populated.ContainsKey(exactFresh))throw new InvalidOperationException("Exact unpopulated created key required.");
            var ownedValues=new Dictionary<string,object>(values,StringComparer.Ordinal);
            OwnerAnchorNative.PopulateFresh(exactFresh,ownedValues);
            populated.Add(exactFresh,ownedValues);
        }
        internal RegistryKey Open(RegistryKey parent,string name){
            RequireTarget(parent,name);
            SafeRegistryHandle h;
            int code=RegOpenKeyTransacted(parent.Handle,name,0,Access,out h,tx,IntPtr.Zero);
            if(code!=0||h==null||h.IsInvalid){if(h!=null)h.Dispose();throw new InvalidOperationException("Exact transacted anchor unavailable.");}
            return Keep(h,name);
        }
        internal OwnerAnchorNative.Presence Probe(RegistryKey parent,string name){
            try{RequireTarget(parent,name);}catch{return OwnerAnchorNative.Presence.Unknown;}
            SafeRegistryHandle h;int code=RegOpenKeyTransacted(parent.Handle,name,0,0x0101,out h,tx,IntPtr.Zero);
            bool valid=h!=null&&!h.IsInvalid;if(h!=null)h.Dispose();
            if(code==0)return valid?OwnerAnchorNative.Presence.Present:OwnerAnchorNative.Presence.Unknown;
            return code==2&&!valid?OwnerAnchorNative.Presence.Absent:OwnerAnchorNative.Presence.Unknown;
        }
        internal bool StageOwnedUninstall(RegistryKey exactHeldKey,Dictionary<string,object> exactValues){
            string name;
            // No held anchor/phase key can be deleted through this core.
            if(attempted||stageAttempted||created.Count!=0||exactHeldKey==null||!heldNames.TryGetValue(exactHeldKey,out name)||name!=OwnerAnchorNative.Install||
                !heldNames.ContainsValue(OwnerAnchorNative.Anchor)||!heldNames.ContainsValue("Removing"))return false;
            stageAttempted=true;
            try{
                stageSucceeded=exactHeldKey.SubKeyCount==0&&OwnerAnchorNative.ValuesExact(exactHeldKey,exactValues)&&NtDeleteKey(exactHeldKey.Handle)==0;
                return stageSucceeded;
            }catch{return false;}
        }
        internal bool Commit(){
            if(attempted)return false;attempted=true;
            if(stageAttempted){
                if(!stageSucceeded||created.Count!=0)return false;
            }else{
                // Commit either the two-key registration or a single fully
                // populated phase creation, never a partial/mixed operation.
                if(created.Count!=populated.Count||created.Count==0)return false;
                bool hasAnchor=false,hasInstall=false;int phases=0;
                foreach(var key in created){
                    string name=heldNames[key];
                    if(key.SubKeyCount!=0||!OwnerAnchorNative.ValuesExact(key,populated[key]))return false;
                    if(name==OwnerAnchorNative.Anchor)hasAnchor=true;
                    else if(name==OwnerAnchorNative.Install)hasInstall=true;
                    else phases++;
                }
                if(!((hasAnchor&&hasInstall&&phases==0&&created.Count==2)||(!hasAnchor&&!hasInstall&&phases==1&&created.Count==1)))return false;
            }
            foreach(var k in held)k.Dispose();held.Clear();heldNames.Clear();created.Clear();populated.Clear();
            completed=CommitTransaction(tx);return completed;
        }
        public void Dispose(){
            foreach(var k in held)k.Dispose();held.Clear();heldNames.Clear();created.Clear();populated.Clear();
            if(tx!=null){if(!completed)RollbackTransaction(tx);tx.Dispose();tx=null;}
        }
    }
}
