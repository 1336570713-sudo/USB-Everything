// USB Everything - native .NET Framework launcher (no console window, with search icon).
//
// Build (on a Windows runner with the .NET Framework 4.x C# compiler):
//   csc /nologo /target:winexe /optimize+ /out:USB-Everything.exe
//       /r:System.Windows.Forms.dll
//       /win32icon:assets\app.ico
//       /resource:USB-Everything.ps1,USB-Everything.ps1
//       Launcher.cs
//
// USB-Everything.ps1 is embedded as a managed resource. At runtime the launcher
// extracts it to a temp folder and starts Windows PowerShell 5.1, injecting the
// REAL exe directory so that the index cache and settings live on the U disk,
// never in the temporary extraction folder.

using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Windows.Forms;

[assembly: AssemblyTitle("USB Everything")]
[assembly: AssemblyProduct("USB Everything")]
[assembly: AssemblyDescription("Portable U-disk file search")]
[assembly: AssemblyVersion("1.0.0.0")]
[assembly: AssemblyFileVersion("1.0.0.0")]

internal static class Launcher
{
    [STAThread]
    private static int Main()
    {
        try
        {
            string exe  = Process.GetCurrentProcess().MainModule.FileName;
            string root = Path.GetDirectoryName(exe);

            Assembly asm = Assembly.GetExecutingAssembly();
            string resName = null;
            foreach (string n in asm.GetManifestResourceNames())
            {
                if (n.EndsWith("USB-Everything.ps1", StringComparison.OrdinalIgnoreCase)) { resName = n; break; }
            }
            if (resName == null) throw new InvalidOperationException("Embedded USB-Everything.ps1 is missing.");

            string dir = Path.Combine(Path.GetTempPath(), "USB-Everything", "launcher");
            Directory.CreateDirectory(dir);
            string script = Path.Combine(dir, "USB-Everything.ps1");

            byte[] data;
            using (Stream s = asm.GetManifestResourceStream(resName))
            using (MemoryStream ms = new MemoryStream())
            {
                s.CopyTo(ms);
                data = ms.ToArray();
            }

            // Windows PowerShell 5.1 reads BOM-less UTF-8 as the system ANSI code page,
            // which garbles Chinese UI text. Enforce a UTF-8 BOM on the extracted script.
            bool hasBom = (data.Length >= 3 && data[0] == 0xEF && data[1] == 0xBB && data[2] == 0xBF);
            using (FileStream f = new FileStream(script, FileMode.Create, FileAccess.Write, FileShare.Read))
            {
                if (!hasBom) f.Write(new byte[] { 0xEF, 0xBB, 0xBF }, 0, 3);
                f.Write(data, 0, data.Length);
            }

            string win = Environment.GetEnvironmentVariable("WINDIR");
            if (string.IsNullOrEmpty(win)) win = Environment.GetFolderPath(Environment.SpecialFolder.Windows);
            string ps = Path.Combine(win, "System32", "WindowsPowerShell", "v1.0", "powershell.exe");
            if (!File.Exists(ps)) throw new FileNotFoundException("Windows PowerShell 5.1 not found.", ps);

            ProcessStartInfo psi = new ProcessStartInfo();
            psi.FileName  = ps;
            psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File \"" + script + "\"";
            psi.UseShellExecute = false;
            psi.CreateNoWindow  = true;
            psi.WindowStyle     = ProcessWindowStyle.Hidden;
            psi.EnvironmentVariables["USBEVERYTHING_ROOT"] = root;
            psi.EnvironmentVariables["USBEVERYTHING_EXE"]  = exe;

            using (Process p = Process.Start(psi))
            {
                if (p != null) p.WaitForExit();
            }
            return 0;
        }
        catch (Exception ex)
        {
            MessageBox.Show("USB Everything failed to start:\n" + ex.Message,
                            "USB Everything", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }
}
