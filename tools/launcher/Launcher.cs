// Computer Check-Up Kit: "Start Check-Up (Windows).exe" in the stick's Computer Check-Up folder, the double-click
// on a Windows PC. The rest of the kit (collect, app) is one folder up, at the top of the stick.
// It asks for administrator permission (the prompt shows "Computer Check-Up"; with No it
// carries on with fewer checks) and starts the check-up window, with no console window.
// Built with the .NET Framework 4 compiler that Windows 10 and 11 include: run build.ps1.
// With CHECKUP_NO_ELEVATE=1 (development and tests) it does not ask for permission, and
// passes its own arguments on to the check-up.
using System;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Security.Principal;
using System.Text;
using System.Windows.Forms;

[assembly: AssemblyTitle("Computer Check-Up")]
[assembly: AssemblyDescription("Computer Check-Up")]
[assembly: AssemblyProduct("Computer Check-Up Kit")]
[assembly: AssemblyVersion("1.10.0.0")]
[assembly: AssemblyFileVersion("1.10.0.0")]

internal static class Launcher
{
    private const string Title = "Computer Check-Up";

    [STAThread]
    private static int Main(string[] args)
    {
        try { return Run(args); }
        catch (Exception)
        {
            Say("The check-up could not start. Restart the PC and try again.");
            return 1;
        }
    }

    private static int Run(string[] args)
    {
        string self = Assembly.GetExecutingAssembly().Location;
        string kit = Path.GetDirectoryName(Path.GetDirectoryName(self));
        string[] needed =
        {
            @"collect\Assess-Windows.ps1", @"collect\StartWindow.ps1", @"collect\WindowParts.ps1",
            @"collect\Update-Windows.ps1", @"collect\UpdateCore.ps1", @"collect\UpdateWindow.ps1",
            @"app\open-report.html", "Check-Up Reports.html"
        };
        foreach (string f in needed)
        {
            if (!File.Exists(Path.Combine(kit, f)))
            {
                Say("Some of the check-up's files are missing, so it cannot start.\n\nAsk the person who set up this USB stick to set it up again, then open this from there.");
                return 2;
            }
        }

        bool test = Environment.GetEnvironmentVariable("CHECKUP_NO_ELEVATE") == "1";
        bool asked = args.Length > 0 && args[0] == "--elevated";
        if (!test && !asked && !IsAdmin())
        {
            try
            {
                ProcessStartInfo up = new ProcessStartInfo(self, "--elevated");
                up.UseShellExecute = true;
                up.Verb = "runas";
                up.WorkingDirectory = Environment.SystemDirectory;
                Process.Start(up);
                return 0;
            }
            catch (Win32Exception) { }   // No at the prompt: carry on with fewer checks.
        }

        ProcessStartInfo psi = new ProcessStartInfo();
        psi.FileName = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
        StringBuilder a = new StringBuilder("-NoProfile -ExecutionPolicy Bypass -File ");
        a.Append(Quote(Path.Combine(kit, @"collect\Assess-Windows.ps1"))).Append(" -Start");
        if (test) { foreach (string x in args) { a.Append(' ').Append(Quote(x)); } }
        psi.Arguments = a.ToString();
        psi.UseShellExecute = false;
        psi.CreateNoWindow = true;
        psi.WorkingDirectory = Environment.SystemDirectory;

        using (Process p = Process.Start(psi))
        {
            // It normally runs as long as the window is open. An early failure would otherwise
            // show nothing at all.
            if (p.WaitForExit(20000) && p.ExitCode != 0)
            {
                Say("The check-up window could not open. Restart the PC and try again.\n\nIf this is a work or school computer, it may not allow the check-up to run.");
                return 1;
            }
        }
        return 0;
    }

    private static bool IsAdmin()
    {
        using (WindowsIdentity id = WindowsIdentity.GetCurrent())
        {
            return new WindowsPrincipal(id).IsInRole(WindowsBuiltInRole.Administrator);
        }
    }

    // One argument as Windows programs read a command line.
    private static string Quote(string s)
    {
        if (s.Length > 0 && s.IndexOfAny(new char[] { ' ', '\t', '"' }) < 0) { return s; }
        StringBuilder q = new StringBuilder("\"");
        int slashes = 0;
        foreach (char c in s)
        {
            if (c == '\\') { slashes++; continue; }
            if (c == '"') { q.Append('\\', slashes * 2 + 1); } else { q.Append('\\', slashes); }
            slashes = 0;
            q.Append(c);
        }
        q.Append('\\', slashes * 2).Append('"');
        return q.ToString();
    }

    private static void Say(string text)
    {
        MessageBox.Show(text, Title, MessageBoxButtons.OK, MessageBoxIcon.Information);
    }
}
