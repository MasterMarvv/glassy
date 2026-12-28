// Brings a hidden taskbar back along the whole screen edge.
//
// "Click-through taskbar" in the Windows 11 Taskbar Styler cuts the taskbar window down to the visible bar. That also
// removes the empty parts of the thin strip that stays on screen while the taskbar is hidden, so the mouse only brought
// it back in the middle of the edge. This program adds the strip again while the taskbar is hidden. As soon as the
// taskbar slides in, it drops its region and the styler cuts the window as before.
//
// Compiled on the user's PC by Install-TaskbarEdge in common.ps1, with the C# 5 compiler that is part of Windows.
//   GlassyTaskbarEdge.exe          runs in the background, without a window
//   GlassyTaskbarEdge.exe -stop    ends the running one and puts the taskbar back
using System;
using System.Collections.Generic;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

[assembly: AssemblyTitle("Glassy taskbar edge")]
[assembly: AssemblyProduct("Glassy")]
[assembly: AssemblyCompany("MasterMarvv")]

static class TaskbarEdge {
    [StructLayout(LayoutKind.Sequential)]
    struct RECT {
        public int Left, Top, Right, Bottom;
        public int Width { get { return Right - Left; } }
        public int Height { get { return Bottom - Top; } }
    }
    [StructLayout(LayoutKind.Sequential)]
    struct MONITORINFO { public int Size; public RECT Monitor, Work; public uint Flags; }
    [StructLayout(LayoutKind.Sequential)]
    struct MSG { public IntPtr Window; public uint Message; public IntPtr WParam, LParam; public uint Time; public int X, Y; }

    delegate void WinEventProc(IntPtr hook, uint evt, IntPtr window, int obj, int child, uint thread, uint time);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr FindWindowEx(IntPtr parent, IntPtr after, string cls, string title);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr window, StringBuilder name, int length);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr GetProp(IntPtr window, string name);
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr window, out RECT rect);
    [DllImport("user32.dll")] static extern IntPtr MonitorFromWindow(IntPtr window, uint flags);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool GetMonitorInfo(IntPtr monitor, ref MONITORINFO info);
    [DllImport("user32.dll")] static extern int GetWindowRgn(IntPtr window, IntPtr region);
    [DllImport("user32.dll")] static extern int SetWindowRgn(IntPtr window, IntPtr region, bool redraw);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window, out uint process);
    [DllImport("user32.dll")] static extern IntPtr SetWinEventHook(uint first, uint last, IntPtr module, WinEventProc proc, uint process, uint thread, uint flags);
    [DllImport("user32.dll")] static extern bool UnhookWinEvent(IntPtr hook);
    [DllImport("user32.dll")] static extern int GetMessage(out MSG message, IntPtr window, uint first, uint last);
    [DllImport("user32.dll")] static extern IntPtr DispatchMessage(ref MSG message);
    [DllImport("user32.dll")] static extern bool PostThreadMessage(uint thread, uint message, IntPtr wParam, IntPtr lParam);
    [DllImport("user32.dll")] static extern IntPtr SetTimer(IntPtr window, IntPtr id, uint milliseconds, IntPtr proc);
    [DllImport("user32.dll")] static extern bool SetProcessDpiAwarenessContext(IntPtr context);
    [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
    [DllImport("gdi32.dll")] static extern IntPtr CreateRectRgn(int left, int top, int right, int bottom);
    [DllImport("gdi32.dll")] static extern int CombineRgn(IntPtr target, IntPtr a, IntPtr b, int mode);
    [DllImport("gdi32.dll")] static extern int GetRgnBox(IntPtr region, out RECT box);
    [DllImport("gdi32.dll")] static extern bool DeleteObject(IntPtr handle);

    const uint EVENT_OBJECT_LOCATIONCHANGE = 0x800B, WM_QUIT = 0x12, WM_TIMER = 0x113;
    const int RGN_AND = 1, RGN_OR = 2;

    static readonly string[] Classes = { "Shell_TrayWnd", "Shell_SecondaryTrayWnd" };
    static readonly HashSet<IntPtr> Widened = new HashSet<IntPtr>();
    static readonly WinEventProc OnMove = Moved;      // a field, so that it is never collected
    static IntPtr hook;
    static uint hookedThread;

    static List<IntPtr> FindTaskbars() {
        List<IntPtr> found = new List<IntPtr>();
        foreach (string cls in Classes) {
            IntPtr window = IntPtr.Zero;
            while ((window = FindWindowEx(IntPtr.Zero, window, cls, null)) != IntPtr.Zero) found.Add(window);
        }
        return found;
    }

    // The part of the taskbar that is on its monitor, in window coordinates. Returns whether the taskbar is hidden.
    static bool GetStrip(IntPtr window, out RECT size, out RECT strip) {
        strip = new RECT();
        if (!GetWindowRect(window, out size)) return false;
        MONITORINFO info = new MONITORINFO();
        info.Size = Marshal.SizeOf(typeof(MONITORINFO));
        // Explorer notes the monitor on the window. A hidden taskbar can lie mostly on the monitor below.
        IntPtr monitor = GetProp(window, "TaskbarMonitor");
        if (monitor == IntPtr.Zero || !GetMonitorInfo(monitor, ref info)) {
            if (!GetMonitorInfo(MonitorFromWindow(window, 2), ref info)) return false;
        }
        strip.Left = Math.Max(size.Left, info.Monitor.Left) - size.Left;
        strip.Top = Math.Max(size.Top, info.Monitor.Top) - size.Top;
        strip.Right = Math.Min(size.Right, info.Monitor.Right) - size.Left;
        strip.Bottom = Math.Min(size.Bottom, info.Monitor.Bottom) - size.Top;
        if (strip.Width <= 0 || strip.Height <= 0) return false;
        return size.Width >= size.Height ? strip.Height * 8 <= size.Height : strip.Width * 8 <= size.Width;
    }

    static bool GetBox(IntPtr window, IntPtr region, out RECT box) {
        box = new RECT();
        return GetWindowRgn(window, region) != 0 && GetRgnBox(region, out box) != 0;
    }

    static void Update(IntPtr window, bool stopping) {
        RECT size, strip, box;
        bool hidden = GetStrip(window, out size, out strip);
        IntPtr region = CreateRectRgn(0, 0, 0, 0);
        try {
            bool cut = GetBox(window, region, out box);
            if (!hidden || stopping) {
                // The styler takes over again once there is no region.
                if (Widened.Remove(window) && cut) SetWindowRgn(window, IntPtr.Zero, true);
                return;
            }
            // Without a region the whole strip already reacts to the mouse.
            if (!cut || (box.Left <= strip.Left && box.Top <= strip.Top && box.Right >= strip.Right && box.Bottom >= strip.Bottom)) return;

            // The visible bar stays part of the region: if this program ever ends unexpectedly, the taskbar still works.
            // The styler replaces a region that spans the whole window, so leave out the row that is farthest off screen.
            bool flat = size.Width >= size.Height;
            bool fromEnd = flat ? strip.Top > 0 : strip.Left > 0;      // taskbar at the top or left
            IntPtr add = CreateRectRgn(strip.Left, strip.Top, strip.Right, strip.Bottom);
            IntPtr keep = CreateRectRgn(!flat && fromEnd ? 1 : 0, flat && fromEnd ? 1 : 0,
                size.Width - (!flat && !fromEnd ? 1 : 0), size.Height - (flat && !fromEnd ? 1 : 0));
            CombineRgn(region, region, add, RGN_OR);
            CombineRgn(region, region, keep, RGN_AND);
            DeleteObject(add);
            DeleteObject(keep);
            if (SetWindowRgn(window, region, true) != 0) {
                region = IntPtr.Zero;      // now belongs to Windows
                Widened.Add(window);
            }
        } finally { if (region != IntPtr.Zero) DeleteObject(region); }
    }

    static void Moved(IntPtr source, uint evt, IntPtr window, int obj, int child, uint thread, uint time) {
        if (obj != 0 || child != 0 || window == IntPtr.Zero) return;
        StringBuilder name = new StringBuilder(64);
        GetClassName(window, name, name.Capacity);
        if (Array.IndexOf(Classes, name.ToString()) >= 0) Update(window, false);
    }

    // Once a second: notices a restarted Explorer, new monitors and a region that changed without a move.
    static void Check() {
        List<IntPtr> taskbars = FindTaskbars();
        Widened.IntersectWith(taskbars);
        uint process = 0, thread = taskbars.Count > 0 ? GetWindowThreadProcessId(taskbars[0], out process) : 0;
        if (thread != hookedThread) {
            if (hook != IntPtr.Zero) UnhookWinEvent(hook);
            hook = thread == 0 ? IntPtr.Zero : SetWinEventHook(EVENT_OBJECT_LOCATIONCHANGE, EVENT_OBJECT_LOCATIONCHANGE, IntPtr.Zero, OnMove, process, thread, 0);
            hookedThread = hook == IntPtr.Zero ? 0 : thread;
        }
        foreach (IntPtr window in taskbars) Update(window, false);
    }

    static int Stop() {
        EventWaitHandle stop;
        if (!EventWaitHandle.TryOpenExisting(@"Local\GlassyTaskbarEdgeStop", out stop)) return 0;
        stop.Set();
        using (Mutex running = new Mutex(false, @"Local\GlassyTaskbarEdge")) {
            try { return running.WaitOne(5000) ? 0 : 1; }
            catch (AbandonedMutexException) { return 0; }
        }
    }

    static int Main(string[] args) {
        if (args.Length == 1 && args[0] == "-stop") return Stop();
        using (Mutex running = new Mutex(false, @"Local\GlassyTaskbarEdge")) {
            try { if (!running.WaitOne(0)) return 0; }
            catch (AbandonedMutexException) { }
            SetProcessDpiAwarenessContext((IntPtr)(-4));      // real pixels on every monitor
            uint main = GetCurrentThreadId();
            using (EventWaitHandle stop = new EventWaitHandle(false, EventResetMode.AutoReset, @"Local\GlassyTaskbarEdgeStop")) {
                Thread waiter = new Thread(delegate() { stop.WaitOne(); PostThreadMessage(main, WM_QUIT, IntPtr.Zero, IntPtr.Zero); });
                waiter.IsBackground = true;
                SetTimer(IntPtr.Zero, IntPtr.Zero, 1000, IntPtr.Zero);      // also creates the message queue
                waiter.Start();
                Check();
                MSG message;
                while (GetMessage(out message, IntPtr.Zero, 0, 0) > 0) {
                    if (message.Message == WM_TIMER) Check();
                    else DispatchMessage(ref message);
                }
                foreach (IntPtr window in FindTaskbars()) Update(window, true);
            }
            running.ReleaseMutex();
        }
        return 0;
    }
}
