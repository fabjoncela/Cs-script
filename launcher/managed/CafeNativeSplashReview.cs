// Disposable native HWND fixture. Compiles exact managed helper alongside this source.
using System;
using System.Diagnostics;
using System.Drawing;
using System.Windows.Forms;
using System.Threading;
using System.Runtime.InteropServices;
using System.Text;
using System.Reflection;
static class N {
 [StructLayout(LayoutKind.Sequential,CharSet=CharSet.Unicode)] public struct STARTUPINFO {public int cb;public string reserved,desktop,title;public int x,y,xSize,ySize,xChars,yChars,fill,flags;public short show,r2;public IntPtr reserved2,input,output,error;}
 [StructLayout(LayoutKind.Sequential)] public struct PI {public IntPtr process,thread;public uint pid,tid;}
 [DllImport("user32.dll",CharSet=CharSet.Unicode,SetLastError=true)] public static extern IntPtr CreateDesktop(string name,IntPtr device,IntPtr devmode,uint flags,uint access,IntPtr sec);
 [DllImport("user32.dll")] public static extern bool CloseDesktop(IntPtr d);
 [DllImport("user32.dll",CharSet=CharSet.Unicode,SetLastError=true)] public static extern bool GetUserObjectInformation(IntPtr h,int index,StringBuilder b,uint len,out uint need);
 [DllImport("user32.dll")] public static extern IntPtr GetThreadDesktop(uint id);
 [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
 [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)] public static extern bool CreateProcess(string app,StringBuilder cmd,IntPtr a,IntPtr b,bool inherit,uint flags,IntPtr env,string cwd,ref STARTUPINFO s,out PI p);
 [DllImport("kernel32.dll")] public static extern uint WaitForSingleObject(IntPtr h,uint ms);
 [DllImport("kernel32.dll")] public static extern bool GetExitCodeProcess(IntPtr h,out uint code);
 [DllImport("kernel32.dll")] public static extern bool CloseHandle(IntPtr h);
 [DllImport("kernel32.dll")] public static extern bool TerminateProcess(IntPtr h,uint code);
 [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] public static extern IntPtr GetWindow(IntPtr h,uint cmd);
 [DllImport("user32.dll",EntryPoint="GetWindowLongW")] public static extern int GetWindowLong(IntPtr h,int idx);
#if CAFE_EARLY_SPLASH_FIXTURE
 private delegate bool EnumWindowProc(IntPtr hwnd,IntPtr data);
 [DllImport("user32.dll")] static extern bool EnumWindows(EnumWindowProc callback,IntPtr data);
 [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hwnd,out uint pid);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr hwnd,StringBuilder text,int size);
 public static bool VisibleTitleForPid(uint pid,string expected){
   bool found=false;
   EnumWindowProc cb=delegate(IntPtr hwnd,IntPtr ignored){
     uint actual;if(!IsWindowVisible(hwnd)||GetWindowThreadProcessId(hwnd,out actual)==0||actual!=pid)return true;
     var title=new StringBuilder(96);GetWindowText(hwnd,title,title.Capacity);
     if(title.ToString()==expected){found=true;return false;}return true;
   };
   EnumWindows(cb,IntPtr.Zero);GC.KeepAlive(cb);return found;
 }
#endif
 public static string DesktopName(){var b=new StringBuilder(128);uint needed;if(!GetUserObjectInformation(GetThreadDesktop(GetCurrentThreadId()),2,b,256,out needed))throw new Exception("desktop identity unavailable");return b.ToString();}
}
static class ExactHelperFixture {
    static void Need(bool ok,string description){if(!ok)throw new Exception(description);}
    static T Field<T>(string name){return (T)typeof(CafeManagedFcSplash).GetField(name,BindingFlags.Static|BindingFlags.NonPublic).GetValue(null);}
    static IntPtr MainHandle(){using(var p=Process.GetCurrentProcess()){p.Refresh();return p.MainWindowHandle;}}
    static bool Until(Func<bool> predicate,int limit){var clock=Stopwatch.StartNew();do{if(predicate())return true;Thread.Sleep(5);}while(clock.ElapsedMilliseconds<limit);return predicate();}
    [DllImport("user32.dll")] static extern bool IsWindow(IntPtr hwnd);
    static void WaitForPaint(Stopwatch timer){
      Need(Until(delegate{return Field<int>("paintCount")>0||Field<bool>("finished");},3500),"native paint did not complete");
      Need(Field<int>("paintCount")>0,"helper paint unavailable; clip="+Field<int>("clipKind"));
      Need(Field<int>("clipKind")>=2,"helper paint DC clip empty");
      var owner=Field<IntPtr>("owner");var window=Field<IntPtr>("window");
      Need(N.IsWindowVisible(window)&&N.GetWindow(window,4)==owner&&!N.IsWindowVisible(owner),"window visibility or exact hidden owner changed");
      int ex=N.GetWindowLong(window,-20);Need((ex&(0x80|0x08000000|0x20|0x80000))==(0x80|0x08000000|0x20|0x80000),"window extended flags changed");
      Need((N.GetWindowLong(window,-16)&0x08000000)!=0,"window not disabled");
      Need(MainHandle()==IntPtr.Zero,"splash became process main-window identity");
      CafeManagedFcSplash.Start();Need(Field<int>("started")==1&&Field<IntPtr>("window")==window,"second Start changed exact helper");
      Console.WriteLine("Exact helper actual private-desktop WM_PAINT/count {0}, nonempty clip {1}, elapsed {2}ms",Field<int>("paintCount"),Field<int>("clipKind"),timer.ElapsedMilliseconds);
    }
    static void CheckDismiss(){
      Need(Until(delegate{return Field<bool>("finished");},6500),"helper failed to finish");
      Need(!IsWindow(Field<IntPtr>("window"))&&!IsWindow(Field<IntPtr>("owner")),"helper or owner HWND leaked");
    }
    static int Child(string mode){
      Application.EnableVisualStyles();
      var clock=Stopwatch.StartNew();CafeManagedFcSplash.Start();
      Need(clock.ElapsedMilliseconds<100,"Start blocked main");
      if(mode=="quick"){
        CafeManagedFcSplash.Cancel();CheckDismiss();
        Need(Field<int>("paintCount")==0,"quick path displayed splash");Console.WriteLine("PASS exact helper quick cancel, no paint");return 0;
      }
      WaitForPaint(clock);
      if(mode=="watchdog"){
        CheckDismiss();Need(clock.ElapsedMilliseconds<6500,"watchdog exceeded bound");Console.WriteLine("PASS exact helper watchdog elapsed {0}ms",clock.ElapsedMilliseconds);return 0;
      }
      if(mode=="failure"){
        try{throw new Exception("inert main construction failure");}catch{}finally{CafeManagedFcSplash.Cancel();}
        CheckDismiss();Console.WriteLine("PASS exact helper failure cancellation");return 0;
      }
      Need(mode=="main","unexpected mode");
      using(var main=new Form{Text="Cafe isolated exact managed helper review",ClientSize=new Size(300,160)})
      using(var timer=new System.Windows.Forms.Timer{Interval=25}){
        bool painted=false;Exception err=null;
        main.Paint+=delegate{if(painted)return;painted=true;
          try{Need(N.GetWindow(main.Handle,4)==IntPtr.Zero,"main modal acquired owner");Need(MainHandle()==main.Handle,"main HWND identity changed");}
          catch(Exception e){err=e;}finally{CafeManagedFcSplash.Cancel();}};
        main.Shown+=delegate{main.Refresh();};
        timer.Tick+=delegate{if(Field<bool>("finished")||clock.ElapsedMilliseconds>4000)main.Close();};
        timer.Start();main.ShowDialog();Need(painted&&err==null,"actual modal paint/identity failed "+err);
        CheckDismiss();Console.WriteLine("PASS exact helper first main paint canceled; elapsed {0}ms",clock.ElapsedMilliseconds);
      }
      return 0;
    }
#if CAFE_EARLY_SPLASH_FIXTURE
    static int EarlyChildWindow(string mode) {
      Application.EnableVisualStyles();
      if(mode=="exit-child"){Thread.Sleep(220);return 0;}
      if(mode=="long-exit-child"){Thread.Sleep(900);return 0;}
      if(mode=="legacy-splash-child"){
        CafeManagedFcSplash.Start();
        Need(Until(delegate{return Field<int>("paintCount")>0;},3000),"legacy child art missing");
        Thread.Sleep(350);CafeManagedFcSplash.Cancel();CheckDismiss();return 0;
      }
      Need(mode=="window-child","unexpected early child");
      Thread.Sleep(200);
      using(var form=new Form{Text="CafeLauncher | CS2 Setup Center",ClientSize=new Size(300,160)})
      using(var timer=new System.Windows.Forms.Timer{Interval=450}){
        bool painted=false;
        form.Paint+=delegate{painted=true;Need(N.GetWindow(form.Handle,4)==IntPtr.Zero,"early child main acquired owner");};
        timer.Tick+=delegate{form.Close();};
        timer.Start();form.ShowDialog();Need(painted,"early child main did not paint");
      }
      return 0;
    }
    static int EarlyPath(string mode){
      var clock=Stopwatch.StartNew();
      CafeLauncher.HomeController.CafeHomeNativeEarlySplash.Start();
      Need(clock.ElapsedMilliseconds<100,"early Start blocked entry");
      // The status is already painted before any held child/entry staging
      // or verification simulation; the real controller does not wait.
      WaitForPaint( clock );
      long artMs=clock.ElapsedMilliseconds;
      Thread.Sleep(180);
      string desktop=N.DesktopName(),exe=Assembly.GetExecutingAssembly().Location;
      string childMode=mode=="early-main"?"window-child":mode=="early-handoff"?"legacy-splash-child":mode=="early-unrelated"?"long-exit-child":"exit-child";
      long dismissalMs=-1;
      N.PI pi=default(N.PI),unrelated=default(N.PI);
      var si=new N.STARTUPINFO{cb=Marshal.SizeOf(typeof(N.STARTUPINFO)),desktop=desktop};
      try{
        if(mode=="early-unrelated"){
          Need(N.CreateProcess(exe,new StringBuilder("\""+exe+"\" "+desktop+" window-child"),IntPtr.Zero,IntPtr.Zero,true,0,IntPtr.Zero,null,ref si,out unrelated),"unrelated child create failed");
          Need(Until(delegate{return N.VisibleTitleForPid(unrelated.pid,"CafeLauncher | CS2 Setup Center");},3000),"unrelated visible window absent");
        }
        Need(N.CreateProcess(exe,new StringBuilder("\""+exe+"\" "+desktop+" "+childMode),IntPtr.Zero,IntPtr.Zero,true,0,IntPtr.Zero,null,ref si,out pi),"exact child creation failed");
        using(var child=Process.GetProcessById((int)pi.pid)){
          CafeLauncher.HomeController.CafeHomeNativeEarlySplash.BindChild(child);
          if(mode=="early-unrelated"){
            Thread.Sleep(80);
            Need(N.VisibleTitleForPid(unrelated.pid,"CafeLauncher | CS2 Setup Center")&&!Field<bool>("finished"),
                 "unrelated same-build visible window caused early dismissal");
          }
          CheckDismiss();
          dismissalMs=clock.ElapsedMilliseconds;
          if(mode=="early-main"||mode=="early-handoff"){
            Need(!child.HasExited,"parent art did not hand over until child exited");
            Need(N.VisibleTitleForPid(pi.pid,mode=="early-main"?"CafeLauncher | CS2 Setup Center":"FC"),
                 "parent dismissed before exact visible child handoff");
          }
          Need(N.WaitForSingleObject(pi.process,5000)==0,"inert exact child did not exit");
          uint code;Need(N.GetExitCodeProcess(pi.process,out code)&&code==0,"inert exact child failed");
        }
        Console.WriteLine("PASS trusted native early art {0} painted {1}ms, exact child dismissal {2}ms",mode,artMs,dismissalMs);
        return 0;
      }finally{
        CafeLauncher.HomeController.CafeHomeNativeEarlySplash.Cancel();
        if(pi.process!=IntPtr.Zero){if(N.WaitForSingleObject(pi.process,0)!=0)N.TerminateProcess(pi.process,1);N.CloseHandle(pi.process);}
        if(pi.thread!=IntPtr.Zero)N.CloseHandle(pi.thread);
        if(unrelated.process!=IntPtr.Zero){if(N.WaitForSingleObject(unrelated.process,0)!=0)N.TerminateProcess(unrelated.process,1);N.CloseHandle(unrelated.process);}
        if(unrelated.thread!=IntPtr.Zero)N.CloseHandle(unrelated.thread);
      }
    }
#endif
    [STAThread] static int Main(string[] args){
      if(args.Length==0){
        foreach(string mode in new[]{"quick","main","failure","watchdog"})if(Parent(mode)!=0)return 1;
#if CAFE_EARLY_SPLASH_FIXTURE
        foreach(string mode in new[]{"early-main","early-handoff","early-exit","early-unrelated"})if(Parent(mode)!=0)return 1;
#endif
        return 0;
      }
      if(args.Length!=2||!args[0].StartsWith("CafeFcExactReview-",StringComparison.Ordinal)||N.DesktopName()!=args[0])return 2;
      try{
#if CAFE_EARLY_SPLASH_FIXTURE
        if(args[1].StartsWith("early-",StringComparison.Ordinal))return EarlyPath(args[1]);
        if(args[1].EndsWith("-child",StringComparison.Ordinal))return EarlyChildWindow(args[1]);
#endif
        return Child(args[1]);
      }catch(Exception e){Console.WriteLine("REFUSED "+e);return 1;}
    }
    static int Parent(string mode){
      string name="CafeFcExactReview-"+Guid.NewGuid().ToString("n");var d=N.CreateDesktop(name,IntPtr.Zero,IntPtr.Zero,0,0x000F01FF,IntPtr.Zero);
      if(d==IntPtr.Zero){Console.WriteLine("desktop unavailable");return 1;}
      N.PI p=default(N.PI);
      try{
        string exe=Assembly.GetExecutingAssembly().Location;var si=new N.STARTUPINFO{cb=Marshal.SizeOf(typeof(N.STARTUPINFO)),desktop=name};
        if(!N.CreateProcess(exe,new StringBuilder("\""+exe+"\" "+name+" "+mode),IntPtr.Zero,IntPtr.Zero,true,0,IntPtr.Zero,null,ref si,out p))throw new Exception("CreateProcess");
        if(N.WaitForSingleObject(p.process,12000)!=0){N.TerminateProcess(p.process,1);return 1;}
        uint code;return N.GetExitCodeProcess(p.process,out code)?(int)code:1;
      }finally{if(p.process!=IntPtr.Zero)N.CloseHandle(p.process);if(p.thread!=IntPtr.Zero)N.CloseHandle(p.thread);N.CloseDesktop(d);}
    }
}