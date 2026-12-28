// glassy-<version>-setup.exe: carries the ZIP of the release, unpacks it to a temporary folder and starts
// the Glassy window in setup mode. With arguments (-Mode Light -Skip Widgets) it installs without a window.
// Built by setup/build.ps1 with the compiler that is part of Windows, so only C# 5.
using System;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows.Forms;

static class Setup {
    static int Main(string[] args) {
        foreach (string arg in args) {
            if (!Regex.IsMatch(arg, "^-?[A-Za-z,]+$")) return 2;      // everything install.ps1 accepts looks like this
        }
        string folder = Path.Combine(Path.GetTempPath(), "glassy-setup-" + Guid.NewGuid().ToString("N"));
        int code = 1;
        string problem = "";
        try {
            using (Stream zip = Assembly.GetExecutingAssembly().GetManifestResourceStream("glassy.zip"))
            using (ZipArchive archive = new ZipArchive(zip)) archive.ExtractToDirectory(folder);
            string root = Path.Combine(folder, "glassy");
            code = args.Length == 0
                ? Run("-Sta", Path.Combine(root, "app", "Glassy.ps1"), "-Setup")
                : Run("", Path.Combine(root, "install.ps1"), string.Join(" ", args));
        } catch (Exception e) { problem = "\n\n" + e.Message; }
        Remove(folder);
        if (code != 0 && args.Length == 0) {
            bool german = CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "de";
            MessageBox.Show((german
                ? "Das Setup konnte nicht starten. Lade stattdessen das ZIP herunter, entpacke es und starte Install.cmd."
                : "The setup could not start. Download the ZIP instead, extract it and run Install.cmd.") + problem,
                "Glassy Setup", MessageBoxButtons.OK, MessageBoxIcon.Error);
        }
        return code;
    }

    static int Run(string options, string script, string arguments) {
        ProcessStartInfo start = new ProcessStartInfo();
        start.FileName = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
        start.Arguments = string.Format("-NoProfile {0} -ExecutionPolicy Bypass -File \"{1}\" {2}", options, script, arguments);
        start.WorkingDirectory = Path.GetTempPath();      // not the folder that gets removed
        start.UseShellExecute = false;
        start.CreateNoWindow = true;
        using (Process process = Process.Start(start)) {
            process.WaitForExit();
            return process.ExitCode;
        }
    }

    // A virus scanner may hold on to a file for a moment, so try more than once.
    static void Remove(string folder) {
        for (int i = 0; i < 10 && Directory.Exists(folder); i++) {
            try { Directory.Delete(folder, true); }
            catch (IOException) { Thread.Sleep(300); }
            catch (UnauthorizedAccessException) { Thread.Sleep(300); }
        }
    }
}
