// Two things around the taskbar that Windhawk has no setting for.
//
// 1. Brings a hidden taskbar back along the whole screen edge.
// "Click-through taskbar" in the Windows 11 Taskbar Styler cuts the taskbar window down to the visible bar. That also
// removes the empty parts of the thin strip that stays on screen while the taskbar is hidden, so the mouse only brought
// it back in the middle of the edge. This program adds the strip again while the taskbar is hidden. As soon as the
// taskbar slides in, it drops its region and the styler cuts the window as before.
// Windows also puts the taskbar behind a full-screen window, and sometimes behind one that is only maximized. Then the
// strip is covered. For a maximized window this program puts the taskbar back on top. Real full screen is left alone.
//
// 2. Puts the start menu and its search at the bottom of the screen, beside the taskbar.
// Windows ends their windows at the top of the taskbar and cuts off whatever a style moves below that. So the windows
// themselves move down by the height of the taskbar. If the bar is so wide that it reaches the start menu, or the start
// menu opens in the middle, they stay above it.
//
// Compiled on the user's PC by Install-TaskbarEdge in common.ps1, with the C# 5 compiler that is part of Windows.
//   GlassyTaskbarEdge.exe          runs in the background, without a window
//   GlassyTaskbarEdge.exe -stop    ends the running one and puts the taskbar back
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using Microsoft.Win32;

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
    struct POINT { public int X, Y; }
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
    [DllImport("user32.dll")] static extern IntPtr WindowFromPoint(POINT point);
    [DllImport("user32.dll")] static extern IntPtr GetAncestor(IntPtr window, uint which);
    [DllImport("user32.dll")] static extern int GetWindowLong(IntPtr window, int index);
    [DllImport("user32.dll")] static extern uint GetDpiForWindow(IntPtr window);
    [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr window, IntPtr after, int x, int y, int width, int height, uint flags);
    [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
    [DllImport("gdi32.dll")] static extern IntPtr CreateRectRgn(int left, int top, int right, int bottom);
    [DllImport("gdi32.dll")] static extern int CombineRgn(IntPtr target, IntPtr a, IntPtr b, int mode);
    [DllImport("gdi32.dll")] static extern int GetRgnBox(IntPtr region, out RECT box);
    [DllImport("gdi32.dll")] static extern bool DeleteObject(IntPtr handle);

    const uint EVENT_OBJECT_LOCATIONCHANGE = 0x800B, EVENT_OBJECT_UNCLOAKED = 0x8018, WM_QUIT = 0x12, WM_TIMER = 0x113;
    const uint SWP_NOSIZE = 1, SWP_NOMOVE = 2, SWP_NOZORDER = 4, SWP_NOACTIVATE = 0x10;
    const int RGN_AND = 1, RGN_OR = 2;
    const int GWL_STYLE = -16, GWL_EXSTYLE = -20, WS_MAXIMIZE = 0x1000000, WS_CAPTION = 0xC00000, WS_EX_TOPMOST = 8;
    const int MenuWidth = 480;      // the start menu with its margin, at 100 % scaling

    static readonly string[] Classes = { "Shell_TrayWnd", "Shell_SecondaryTrayWnd" };
    static readonly HashSet<IntPtr> Widened = new HashSet<IntPtr>();
    static readonly WinEventProc OnMove = Moved;      // a field, so that it is never collected
    static IntPtr hook;
    static uint hookedThread;

    static readonly Dictionary<IntPtr, int> BarStart = new Dictionary<IntPtr, int>();       // taskbar: where the visible bar begins
    static readonly Dictionary<IntPtr, uint> Menus = new Dictionary<IntPtr, uint>();        // start menu and search: their process
    static readonly HashSet<IntPtr> Lowered = new HashSet<IntPtr>();      // moved down by this program
    static readonly Dictionary<uint, IntPtr> MenuHooks = new Dictionary<uint, IntPtr>();
    static readonly WinEventProc OnMenu = MenuMoved;
    static int moves;      // since the last check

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

    static void Raise(IntPtr taskbar, RECT size, RECT strip) {
        if ((GetWindowLong(taskbar, GWL_EXSTYLE) & WS_EX_TOPMOST) != 0) return;
        POINT middle;
        middle.X = size.Left + (strip.Left + strip.Right) / 2;
        middle.Y = size.Top + (strip.Top + strip.Bottom) / 2;
        IntPtr cover = GetAncestor(WindowFromPoint(middle), 2);
        // A browser in full screen keeps the style for maximized, but has no caption.
        int style = GetWindowLong(cover, GWL_STYLE);
        if ((style & WS_MAXIMIZE) == 0 || (style & WS_CAPTION) != WS_CAPTION) return;
        SetWindowPos(taskbar, (IntPtr)(-1), 0, 0, 0, 0, SWP_NOSIZE | SWP_NOMOVE | SWP_NOACTIVATE);
    }

    static void Update(IntPtr window, bool stopping) {
        RECT size, strip, box;
        bool hidden = GetStrip(window, out size, out strip);
        IntPtr region = CreateRectRgn(0, 0, 0, 0);
        try {
            bool cut = GetBox(window, region, out box);
            if (cut && !Widened.Contains(window)) BarStart[window] = box.Left;
            else if (!cut) BarStart.Remove(window);      // the bar is as wide as the screen, or about to be cut
            if (!hidden || stopping) {
                // The styler takes over again once there is no region.
                if (Widened.Remove(window) && cut) SetWindowRgn(window, IntPtr.Zero, true);
                return;
            }
            Raise(window, size, strip);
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

    static bool IsLeftAligned() {
        object value = Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced", "TaskbarAl", 1);
        return value is int && (int)value == 0;
    }

    static bool GetMonitor(IntPtr window, out IntPtr monitor, out RECT area) {
        MONITORINFO info = new MONITORINFO();
        info.Size = Marshal.SizeOf(typeof(MONITORINFO));
        monitor = MonitorFromWindow(window, 2);
        bool found = GetMonitorInfo(monitor, ref info);
        area = info.Monitor;
        return found;
    }

    // Moves the start menu or search down beside the bar, or back up if there is no room for it any more.
    static void Place(IntPtr window, bool stopping) {
        RECT rect, area, bar;
        IntPtr monitor;
        if (!GetWindowRect(window, out rect) || !GetMonitor(window, out monitor, out area)) return;
        foreach (IntPtr taskbar in FindTaskbars()) {
            // A hidden taskbar can lie mostly on the monitor below, so go by the note of Explorer first.
            IntPtr home = GetProp(taskbar, "TaskbarMonitor");
            if ((home == IntPtr.Zero ? MonitorFromWindow(taskbar, 2) : home) != monitor || !GetWindowRect(taskbar, out bar)) continue;
            if (bar.Width < bar.Height || bar.Top < area.Top + area.Height / 2) return;      // not at the bottom

            int start;
            bool room = !stopping && BarStart.TryGetValue(taskbar, out start)
                && (bar.Left + start - area.Left) * 96L >= MenuWidth * (long)GetDpiForWindow(taskbar) && IsLeftAligned();
            // Search opened on its own is centred and already reaches the bottom. That one is not touched.
            bool lowered = Lowered.Contains(window) && rect.Left == area.Left && rect.Bottom == area.Bottom;
            int by = 0;
            if (room && rect.Left == area.Left && Math.Abs(area.Bottom - bar.Height - rect.Bottom) <= 1) by = area.Bottom - rect.Bottom;
            else if (!room && lowered) by = -bar.Height;
            if (by == 0 || ++moves > 10) return;      // never argue with Windows about the position
            SetWindowPos(window, IntPtr.Zero, rect.Left, rect.Top + by, 0, 0, SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
            if (by > 0) Lowered.Add(window); else Lowered.Remove(window);
            return;
        }
    }

    static void MenuMoved(IntPtr source, uint evt, IntPtr window, int obj, int child, uint thread, uint time) {
        if (obj == 0 && child == 0 && (evt == EVENT_OBJECT_LOCATIONCHANGE || evt == EVENT_OBJECT_UNCLOAKED) && Menus.ContainsKey(window)) Place(window, false);
    }

    static void FindMenus() {
        HashSet<IntPtr> seen = new HashSet<IntPtr>();
        HashSet<uint> processes = new HashSet<uint>();
        IntPtr window = IntPtr.Zero;
        while ((window = FindWindowEx(IntPtr.Zero, window, "Windows.UI.Core.CoreWindow", null)) != IntPtr.Zero) {
            uint process, known;
            GetWindowThreadProcessId(window, out process);
            if (!Menus.TryGetValue(window, out known) || known != process) {
                string name = "";
                try { using (Process p = Process.GetProcessById((int)process)) name = p.ProcessName; }
                catch (ArgumentException) { }              // has just ended
                catch (InvalidOperationException) { }
                if (name != "StartMenuExperienceHost" && name != "SearchHost") continue;
                Menus[window] = process;
            }
            seen.Add(window);
            processes.Add(process);
        }
        foreach (IntPtr gone in new List<IntPtr>(Menus.Keys)) if (!seen.Contains(gone)) { Menus.Remove(gone); Lowered.Remove(gone); }
        foreach (uint gone in new List<uint>(MenuHooks.Keys)) if (!processes.Contains(gone)) { UnhookWinEvent(MenuHooks[gone]); MenuHooks.Remove(gone); }
        foreach (uint process in processes) {
            if (MenuHooks.ContainsKey(process)) continue;
            IntPtr added = SetWinEventHook(EVENT_OBJECT_LOCATIONCHANGE, EVENT_OBJECT_UNCLOAKED, IntPtr.Zero, OnMenu, process, 0, 0);
            if (added != IntPtr.Zero) MenuHooks[process] = added;
        }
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
        foreach (IntPtr gone in new List<IntPtr>(BarStart.Keys)) if (!taskbars.Contains(gone)) BarStart.Remove(gone);
        moves = 0;
        FindMenus();
        foreach (IntPtr window in Menus.Keys) Place(window, false);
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
                moves = 0;
                foreach (IntPtr window in Menus.Keys) Place(window, true);
                foreach (IntPtr window in FindTaskbars()) Update(window, true);
            }
            running.ReleaseMutex();
        }
        return 0;
    }
}
