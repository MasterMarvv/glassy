# Applies a .theme file without opening Settings, through the theme manager that Settings itself uses.
# That interface is undocumented, so Set-WindowsTheme runs this script in a separate hidden process and
# checks the result: a crash, a hang or a silent failure in here cannot harm the installer.
param([Parameter(Mandatory = $true)][string]$Path)

$ErrorActionPreference = 'Stop'
try {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace Glassy {
    // Only AddAndSelectTheme is called. The methods before it are listed because their order defines the layout.
    [ComImport, Guid("c1e8c83e-845d-4d95-81db-e283fdffc000"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IThemeManager2 {
        void Init(int flags);
        void InitAsync(IntPtr window, int unknown);
        void Refresh();
        void RefreshAsync(IntPtr window, int unknown);
        void RefreshComplete();
        void GetThemeCount(out int count);
        void GetTheme(int index, out IntPtr theme);
        void IsThemeDisabled(int index, out int disabled);
        void GetCurrentTheme(out int index);
        void SetCurrentTheme(IntPtr window, int index, int applyNow, int applyFlags, int packFlags);
        void GetCustomTheme(out int index);
        void GetDefaultTheme(out int index);
        void CreateThemePack(IntPtr window, IntPtr path, int packFlags);
        void CloneAndSetCurrentTheme(IntPtr window, IntPtr path, out IntPtr result);
        void InstallThemePack(IntPtr window, IntPtr path, int unknown, int packFlags, out IntPtr name, out IntPtr theme);
        void DeleteTheme(IntPtr path);
        void OpenTheme(IntPtr window, IntPtr path, int packFlags);
        void AddAndSelectTheme(IntPtr window, [MarshalAs(UnmanagedType.BStr)] string path, int applyFlags, int packFlags);
    }
    public static class ThemeManager {
        const int NoHourglass = 0x100, Silent = 0x4;
        public static void Apply(string path) {
            Type type = Type.GetTypeFromCLSID(new Guid("9324da94-50ec-4a14-a770-e90ca03e7c8f"), true);
            IThemeManager2 manager = (IThemeManager2)Activator.CreateInstance(type);
            try {
                manager.Init(0);
                manager.AddAndSelectTheme(IntPtr.Zero, path, NoHourglass, Silent);
            } finally { Marshal.FinalReleaseComObject(manager); }
        }
    }
}
'@
    [Glassy.ThemeManager]::Apply($Path)
    Start-Sleep -Seconds 2      # parts of the switch finish in the background
    exit 0
} catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
}
