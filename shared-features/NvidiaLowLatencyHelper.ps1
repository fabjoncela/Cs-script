param([Parameter(Mandatory=$true)][string]$ResultPath)
$ErrorActionPreference='Stop'
try {
    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;

public static class CafeLowLatencyNvApi {
    [DllImport("nvapi64.dll", EntryPoint="nvapi_QueryInterface", CallingConvention=CallingConvention.Cdecl)]
    private static extern IntPtr QueryInterface(uint id);

    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int InitializeFn();
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int UnloadFn();
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int CreateSessionFn(out IntPtr session);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int LoadSettingsFn(IntPtr session);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int SaveSettingsFn(IntPtr session);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int DestroySessionFn(IntPtr session);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int FindApplicationFn(IntPtr session, [MarshalAs(UnmanagedType.LPWStr)] string appName, out IntPtr profile, ref DrsApplicationV4 app);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int SetSettingNewFn(IntPtr session, IntPtr profile, IntPtr setting, uint reserved1, uint reserved2);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int SetSettingLegacyFn(IntPtr session, IntPtr profile, IntPtr setting);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int GetSettingNewFn(IntPtr session, IntPtr profile, uint settingId, IntPtr setting, ref uint reserved);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int GetSettingLegacyFn(IntPtr session, IntPtr profile, uint settingId, IntPtr setting);

    [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode, Pack=4)]
    private struct DrsApplicationV4 {
        public uint version;
        public uint isPredefined;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst=2048)] public string appName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst=2048)] public string userFriendlyName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst=2048)] public string launcher;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst=2048)] public string fileInFolder;
        public uint flags;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst=2048)] public string commandLine;
    }

    private const int SettingSize=12320;
    private const int SettingIdOffset=4100;
    private const int SettingTypeOffset=4104;
    private const int SettingValueOffset=8220;
    private const uint PreRenderedFramesId=0x007BA09E;
    private const uint UltraLowLatencyEnableId=0x10835000;
    private const uint UltraLowLatencyModeId=0x0005F543;

    private static T Resolve<T>(uint id) where T:class {
        IntPtr pointer=QueryInterface(id);
        if(pointer==IntPtr.Zero) throw new Exception("NVAPI function 0x"+id.ToString("X8")+" is unavailable.");
        return (T)(object)Marshal.GetDelegateForFunctionPointer(pointer,typeof(T));
    }

    private static IntPtr NewSetting(uint id, uint value) {
        IntPtr p=Marshal.AllocHGlobal(SettingSize);
        Marshal.Copy(new byte[SettingSize],0,p,SettingSize);
        Marshal.WriteInt32(p,0,SettingSize | (1 << 16));
        Marshal.WriteInt32(p,SettingIdOffset,unchecked((int)id));
        Marshal.WriteInt32(p,SettingTypeOffset,0);
        Marshal.WriteInt32(p,SettingValueOffset,unchecked((int)value));
        return p;
    }

    private static int Set(IntPtr session, IntPtr profile, uint id, uint value) {
        IntPtr p=NewSetting(id,value);
        try {
            IntPtr newer=QueryInterface(0x8A2CF5F5);
            if(newer!=IntPtr.Zero) return ((SetSettingNewFn)Marshal.GetDelegateForFunctionPointer(newer,typeof(SetSettingNewFn)))(session,profile,p,0,0);
            return Resolve<SetSettingLegacyFn>(0x577DD202)(session,profile,p);
        } finally { Marshal.FreeHGlobal(p); }
    }

    private static uint Read(IntPtr session, IntPtr profile, uint id) {
        IntPtr p=NewSetting(id,0);
        try {
            IntPtr newer=QueryInterface(0xEA99498D);
            int status;
            if(newer!=IntPtr.Zero) {
                uint reserved=0;
                status=((GetSettingNewFn)Marshal.GetDelegateForFunctionPointer(newer,typeof(GetSettingNewFn)))(session,profile,id,p,ref reserved);
            } else {
                status=Resolve<GetSettingLegacyFn>(0x73BF8338)(session,profile,id,p);
            }
            if(status!=0) throw new Exception("DRS_GetSetting(0x"+id.ToString("X8")+") returned NVAPI status "+status+".");
            return unchecked((uint)Marshal.ReadInt32(p,SettingValueOffset));
        } finally { Marshal.FreeHGlobal(p); }
    }

    private static IntPtr FindCs2Profile(IntPtr session) {
        DrsApplicationV4 app=new DrsApplicationV4();
        app.version=(uint)(Marshal.SizeOf(typeof(DrsApplicationV4)) | (4 << 16));
        app.appName="cs2.exe";
        app.userFriendlyName=""; app.launcher=""; app.fileInFolder=""; app.commandLine="";
        IntPtr profile;
        int status=Resolve<FindApplicationFn>(0xEEE566B2)(session,"cs2.exe",out profile,ref app);
        if(status!=0 || profile==IntPtr.Zero) throw new Exception("Could not find the NVIDIA driver profile associated with cs2.exe (NVAPI status "+status+").");
        return profile;
    }

    private static IntPtr OpenLoadedSession(out DestroySessionFn destroy) {
        IntPtr session=IntPtr.Zero;
        CreateSessionFn create=Resolve<CreateSessionFn>(0x0694D52E);
        destroy=Resolve<DestroySessionFn>(0xDAD9CFF8);
        int status=create(out session);
        if(status!=0 || session==IntPtr.Zero) throw new Exception("DRS_CreateSession returned NVAPI status "+status+".");
        status=Resolve<LoadSettingsFn>(0x375DBD6B)(session);
        if(status!=0) { destroy(session); throw new Exception("DRS_LoadSettings returned NVAPI status "+status+"."); }
        return session;
    }

    public static string ApplyUltraAndVerify() {
        UnloadFn unload=null;
        bool initialized=false;
        IntPtr session=IntPtr.Zero;
        DestroySessionFn destroy=null;
        try {
            int status=Resolve<InitializeFn>(0x0150E828)();
            if(status!=0) throw new Exception("NvAPI_Initialize returned status "+status+".");
            initialized=true;
            unload=Resolve<UnloadFn>(0xD22BDD7E);
            session=OpenLoadedSession(out destroy);
            IntPtr profile=FindCs2Profile(session);
            uint[] ids={PreRenderedFramesId,UltraLowLatencyEnableId,UltraLowLatencyModeId};
            uint[] values={1,1,2};
            bool anyChanged=false;
            for(int i=0;i<ids.Length;i++) {
                try {
                    if(Read(session,profile,ids[i])==values[i]) continue;
                } catch {}
                status=Set(session,profile,ids[i],values[i]);
                if(status!=0) throw new Exception("DRS_SetSetting(0x"+ids[i].ToString("X8")+") returned NVAPI status "+status+".");
                anyChanged=true;
            }
            if(anyChanged) {
                status=Resolve<SaveSettingsFn>(0xFCBC7E14)(session);
                if(status!=0) throw new Exception("DRS_SaveSettings returned NVAPI status "+status+".");
            }
            destroy(session); session=IntPtr.Zero;
            session=OpenLoadedSession(out destroy);
            profile=FindCs2Profile(session);
            for(int i=0;i<ids.Length;i++) {
                uint actual=Read(session,profile,ids[i]);
                if(actual!=values[i]) throw new Exception("Saved setting 0x"+ids[i].ToString("X8")+" read back as "+actual+", expected "+values[i]+".");
            }
            return anyChanged
                ? "CS2 NVIDIA driver profile Low Latency Mode Ultra values were updated and persisted values were verified (pre-rendered frames=1, Ultra Low Latency enabled=1, mode=2)."
                : "Already matched: CS2 NVIDIA driver profile Low Latency Mode Ultra was already set; no driver writes or profile save were needed (pre-rendered frames=1, Ultra Low Latency enabled=1, mode=2).";
        } finally {
            if(session!=IntPtr.Zero && destroy!=null) { try { destroy(session); } catch {} }
            if(initialized && unload!=null) { try { unload(); } catch {} }
        }
    }
}
"@ -ErrorAction Stop
    $result=[CafeLowLatencyNvApi]::ApplyUltraAndVerify()
    [IO.File]::WriteAllText($ResultPath,"APPLIED`r`n$result",[Text.Encoding]::UTF8)
    exit 0
} catch {
    [IO.File]::WriteAllText($ResultPath,"FAILED`r`n$($_.Exception.Message)",[Text.Encoding]::UTF8)
    exit 1
}