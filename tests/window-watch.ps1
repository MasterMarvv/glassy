# Notices every window that shows up while something runs, however short. Dot-sourced by the other tests.
Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
namespace GlassyTest {
    public static class WindowWatch {
        delegate bool Visit(IntPtr window, IntPtr data);
        [DllImport("user32.dll")] static extern bool EnumWindows(Visit visit, IntPtr data);
        [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr window);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr window, StringBuilder text, int size);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr window, StringBuilder text, int size);
        [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window, out uint process);
        static readonly HashSet<IntPtr> known = new HashSet<IntPtr>();
        static readonly List<string> seen = new List<string>();
        static volatile bool on;
        static Thread thread;

        static void Look(bool report) {
            EnumWindows(delegate(IntPtr w, IntPtr d) {
                if (!IsWindowVisible(w) || !known.Add(w) || !report) return true;
                StringBuilder type = new StringBuilder(256), title = new StringBuilder(256);
                GetClassName(w, type, 256); GetWindowText(w, title, 256);
                uint id; GetWindowThreadProcessId(w, out id);
                string name = "?";
                try { name = Process.GetProcessById((int)id).ProcessName; } catch (Exception) { }
                seen.Add(type + " | " + name + " | " + title);
                return true;
            }, IntPtr.Zero);
        }
        public static void Start() {
            known.Clear(); seen.Clear(); Look(false); on = true;
            thread = new Thread(delegate() { while (on) { Look(true); Thread.Sleep(5); } });
            thread.IsBackground = true;
            thread.Start();
        }
        public static string[] Stop() { on = false; thread.Join(); return seen.ToArray(); }
    }
}
'@

# Console windows, no matter whether the old console or Windows Terminal shows them, and windows of Windhawk.
function Select-Console([string[]]$Windows) { return @($Windows | Where-Object { $_ -match '^(ConsoleWindowClass|CASCADIA_HOSTING_WINDOW_CLASS) \||\| windhawk \|' }) }
function Start-WindowWatch { [GlassyTest.WindowWatch]::Start() }
function Assert-NoConsole([string]$What) {
    $all = @([GlassyTest.WindowWatch]::Stop())
    $all | Select-Object -Unique | ForEach-Object { Write-Host "        window: $_" }
    Assert-Equal ((Select-Console $all) -join '; ') '' $What
}
