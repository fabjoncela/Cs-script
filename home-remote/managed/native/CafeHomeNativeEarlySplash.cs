using System;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;

namespace CafeLauncher.HomeController {
    // Optional artwork from the independently trusted native desktop entry.
    // This has no launch/update/enrollment authority and never activates UI.
    internal static class CafeHomeNativeEarlySplash {
        private static volatile Process child;
        private static bool visualGateChecked;
        private const int Tool = 0x80, NoActivate = 0x08000000, Disabled = 0x08000000, ArtMask=0x80|0x08000000|0x20|0x80000;
        [StructLayout(LayoutKind.Sequential)]
        private struct HighContrast { public int size, flags; public IntPtr scheme; }
        [StructLayout(LayoutKind.Sequential)] private struct Rect { public int l,t,r,b; }
        private delegate bool EnumProc(IntPtr hwnd, IntPtr parameter);
        [DllImport("user32.dll", CharSet=CharSet.Unicode)]
        private static extern bool SystemParametersInfo(int action,int size,ref HighContrast state,int flags);
        [DllImport("user32.dll")] private static extern bool EnumWindows(EnumProc proc,IntPtr parameter);
        [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr hwnd);
        [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr hwnd,out uint pid);
        [DllImport("user32.dll")] private static extern IntPtr GetWindow(IntPtr hwnd,uint command);
        [DllImport("user32.dll",EntryPoint="GetWindowLongW")] private static extern int GetWindowLong(IntPtr hwnd,int index);
        [DllImport("user32.dll",CharSet=CharSet.Unicode)] private static extern int GetClassName(IntPtr hwnd,StringBuilder text,int size);
        [DllImport("user32.dll",CharSet=CharSet.Unicode)] private static extern int GetWindowText(IntPtr hwnd,StringBuilder text,int size);
        [DllImport("user32.dll")] private static extern bool GetWindowRect(IntPtr hwnd,out Rect rect);
        [DllImport("user32.dll")] private static extern IntPtr MonitorFromWindow(IntPtr hwnd,uint flags);
        [DllImport("dwmapi.dll")] private static extern int DwmGetWindowAttribute(IntPtr hwnd,uint attr,out int value,uint size);

        internal static void Start() {
            try { CafeManagedFcSplash.StartEarly(ShouldDismiss); } catch { }
        }
        internal static void BindChild(Process exactChild) {
            try { child=exactChild; if(exactChild==null)Cancel(); } catch { Cancel(); }
        }
        internal static void Cancel() {
            try { CafeManagedFcSplash.Cancel(); } catch { }
        }
        private static bool ShouldDismiss() {
            try {
                // All optional checks run on the existing art worker, not
                // the launch path. Unknown visual state suppresses artwork.
                if(!visualGateChecked) {
                    var contrast=new HighContrast { size=Marshal.SizeOf(typeof(HighContrast)) };
                    if(!Environment.UserInteractive || !SystemParametersInfo(0x42,contrast.size,ref contrast,0) || (contrast.flags&1)!=0)return true;
                    Process[] games=Process.GetProcessesByName("cs2");
                    try { if(games.Length!=0)return true; }
                    finally { foreach(Process game in games)game.Dispose(); }
                    visualGateChecked=true;
                }
                Process p=child;
                if(p==null)return false;
                if(p.HasExited)return true;
                uint id=(uint)p.Id;
                bool ready=false;int seen=0,matched=0;
                EnumProc visit=delegate(IntPtr h,IntPtr ignored) {
                    if(++seen>2048)return false;
                    uint ownerPid;
                    if(!IsWindowVisible(h) || GetWindowThreadProcessId(h,out ownerPid)==0 || ownerPid!=id)return true;
                    if(++matched>8)return false;
                    Rect rect;int cloak;
                    if(!GetWindowRect(h,out rect)||rect.r<=rect.l||rect.b<=rect.t||MonitorFromWindow(h,0)==IntPtr.Zero||
                       DwmGetWindowAttribute(h,14,out cloak,4)!=0||cloak!=0)return true;
                    int style=GetWindowLong(h,-16),ex=GetWindowLong(h,-20);
                    // Ordinary visible ownerless child window, including an
                    // early refusal dialog. Never rely on MainWindowHandle.
                    if(GetWindow(h,4)==IntPtr.Zero && (style&Disabled)==0 && (ex&(Tool|NoActivate))==0) {
                        ready=true;return false;
                    }
                    // Old runtimes still use their late fallback artwork.
                    // Hand over only after its exact visible native class
                    // appears; no environment flag suppresses that fallback.
                    IntPtr owner=GetWindow(h,4);uint ownerProcess;
                    if((style&Disabled)!=0 && (ex&ArtMask)==ArtMask && owner!=IntPtr.Zero && !IsWindowVisible(owner) &&
                       GetWindowThreadProcessId(owner,out ownerProcess)!=0 && ownerProcess==id && rect.r-rect.l<=512 && rect.b-rect.t<=512) {
                        var cls=new StringBuilder(64);var title=new StringBuilder(8);
                        if(GetClassName(h,cls,cls.Capacity)==44 && GetWindowText(h,title,title.Capacity)==2 &&
                           title.ToString()=="FC" && ExactArtworkClass(cls.ToString())) {
                            ready=true;return false;
                        }
                    }
                    return true;
                };
                bool enumerated=EnumWindows(visit,IntPtr.Zero);
                GC.KeepAlive(visit);
                return ready || !enumerated || p.HasExited;
            } catch { return true; }
        }
        private static bool ExactArtworkClass(string value) {
            const string prefix="CafeFcSplash";
            if(value==null || value.Length!=prefix.Length+32 || !value.StartsWith(prefix,StringComparison.Ordinal))return false;
            for(int i=prefix.Length;i<value.Length;i++) {
                char c=value[i];if(!((c>='0'&&c<='9')||(c>='a'&&c<='f')))return false;
            }
            return true;
        }
    }
}
