// QAC Computer Updater: "Install QAC Computer Updater.exe", the double-click that installs the
// app from the USB stick. It asks for administrator permission and starts the installer window
// (qac\install\Install-QacWindows.ps1), with no console window. The copy of this program that
// the installer puts in the install folder as "Uninstall QAC Computer Updater.exe" (started with
// --uninstall by Apps & features) runs the uninstaller the same way, from a temporary copy of
// itself so that the install folder can be removed.
// Built with the .NET Framework 4 compiler that Windows 10 and 11 include: run build.ps1.
// With QAC_NO_ELEVATE=1 (development and tests) it does not ask for permission, and passes its
// other arguments on to the script. That is honoured only when the program is NOT elevated: an
// environment variable of a standard user can reach an elevated process, so it is ignored there.
using System;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Security.AccessControl;
using System.Security.Principal;
using System.Text;
using System.Windows.Forms;

[assembly: AssemblyTitle("QAC Computer Updater setup")]
[assembly: AssemblyDescription("QAC Computer Updater setup")]
[assembly: AssemblyProduct("QAC Computer Updater")]
[assembly: AssemblyVersion("1.0.0.0")]
[assembly: AssemblyFileVersion("1.0.0.0")]

internal static class Installer
{
    private const string Title = "QAC Computer Updater";

    [STAThread]
    private static int Main(string[] args)
    {
        try { return Run(args); }
        catch (Exception)
        {
            Say("The installer could not start. Restart the computer and try again.");
            return 1;
        }
    }

    private static int Run(string[] args)
    {
        string self = Assembly.GetExecutingAssembly().Location;
        string dir = Path.GetDirectoryName(self);
        bool test = Environment.GetEnvironmentVariable("QAC_NO_ELEVATE") == "1" && !IsAdmin();
        // A copy named "Uninstall ..." is the uninstaller, however it was started.
        bool uninstall = Path.GetFileName(self).StartsWith("Uninstall", StringComparison.OrdinalIgnoreCase);
        bool fromTemp = false, asked = false;
        StringBuilder rest = new StringBuilder();
        foreach (string a in args)
        {
            if (a == "--uninstall") { uninstall = true; }
            else if (a == "--from-temp") { fromTemp = IsOurTempCopy(dir); }
            else if (a == "--elevated") { asked = true; }
            else if (test) { rest.Append(' ').Append(Quote(a)); }
        }

        string scriptName = uninstall ? "Uninstall-QacWindows.ps1" : "Install-QacWindows.ps1";
        string script = Path.Combine(dir, @"qac\install\" + scriptName);
        if (!File.Exists(script)) { script = Path.Combine(dir, scriptName); }
        if (!File.Exists(script) || !File.Exists(Path.Combine(Path.GetDirectoryName(script), "QacInstallCommon.ps1")))
        {
            Say(uninstall
                ? "Some of the program's files are missing, so it cannot be removed here.\n\nOpen Apps and features in Settings and remove QAC Computer Updater from there, or run the installer from the USB stick again first."
                : "Some of the installer's files are missing, so it cannot start.\n\nCopy the whole QAC Computer Updater folder onto the USB stick again, then open the installer from there.");
            return 2;
        }

        if (!test && !asked && !IsAdmin())
        {
            while (true)
            {
                try
                {
                    ProcessStartInfo up = new ProcessStartInfo(self, "--elevated" + (uninstall ? " --uninstall" : ""));
                    up.UseShellExecute = true;
                    up.Verb = "runas";
                    up.WorkingDirectory = Environment.SystemDirectory;
                    Process.Start(up);
                    return 0;
                }
                catch (Win32Exception)
                {
                    DialogResult r = MessageBox.Show(
                        (uninstall ? "Removing QAC Computer Updater" : "Installing QAC Computer Updater") + " needs permission to change this computer.\n\nChoose Try again, then choose Yes when Windows asks.",
                        Title, MessageBoxButtons.RetryCancel, MessageBoxIcon.Information);
                    if (r != DialogResult.Retry) { return 2; }
                }
            }
        }

        if (uninstall && !fromTemp)
        {
            // The install folder cannot be removed while this program runs from it: carry on
            // from a copy in a folder that only Administrators and SYSTEM can change (the
            // uninstaller runs with administrator rights, so nobody else may swap its files).
            string temp = Path.Combine(TempRoot(), TempPrefix + Guid.NewGuid().ToString("N").Substring(0, 8));
            if (Directory.Exists(temp) || File.Exists(temp)) { throw new IOException("temp folder exists"); }
            Directory.CreateDirectory(temp, LockedDown());
            Directory.CreateDirectory(Path.Combine(temp, @"qac\install"));
            File.Copy(self, Path.Combine(temp, Path.GetFileName(self)), true);
            string srcDir = Path.GetDirectoryName(script);
            foreach (string f in Directory.GetFiles(srcDir, "*.ps1"))
            {
                File.Copy(f, Path.Combine(temp, @"qac\install\" + Path.GetFileName(f)), true);
            }
            string win = Path.Combine(dir, "qac.ico");
            if (File.Exists(win)) { File.Copy(win, Path.Combine(temp, "qac.ico"), true); }
            ProcessStartInfo again = new ProcessStartInfo(Path.Combine(temp, Path.GetFileName(self)), "--uninstall --from-temp" + (asked ? " --elevated" : "") + rest);
            again.UseShellExecute = false;
            again.WorkingDirectory = Environment.SystemDirectory;
            if (IsAdmin()) { CleanEnvironment(again); }
            if (test) { again.EnvironmentVariables["QAC_NO_ELEVATE"] = "1"; }
            Process.Start(again);
            return 0;
        }

        ProcessStartInfo psi = new ProcessStartInfo();
        psi.FileName = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
        StringBuilder a2 = new StringBuilder("-NoProfile -STA -ExecutionPolicy Bypass -File ");
        a2.Append(Quote(script)).Append(rest);
        psi.Arguments = a2.ToString();
        psi.UseShellExecute = false;
        psi.CreateNoWindow = true;
        psi.WorkingDirectory = Environment.SystemDirectory;
        if (IsAdmin()) { CleanEnvironment(psi); }

        int code;
        using (Process p = Process.Start(psi))
        {
            // The script shows its own window and exits with 0 (done), 2 (cancelled) or 3
            // (failed, and it said why). Anything else, or a quick exit, means the window itself
            // could not open, which would otherwise show nothing at all.
            p.WaitForExit();
            code = p.ExitCode;
        }
        if (fromTemp)
        {
            try
            {
                ProcessStartInfo clean = new ProcessStartInfo(Path.Combine(Environment.SystemDirectory, "cmd.exe"),
                    "/c ping -n 4 127.0.0.1 >nul & rd /s /q " + Quote(dir));
                clean.UseShellExecute = false;
                clean.CreateNoWindow = true;
                clean.WorkingDirectory = Environment.SystemDirectory;
                Process.Start(clean);
            }
            catch (Exception) { }
        }
        if (code != 0 && code != 2 && code != 3)
        {
            Say((uninstall ? "The uninstaller window" : "The installer window") + " could not open. Restart the computer and try again.\n\nIf this is a work or school computer, it may not allow programs to be installed.");
            return 1;
        }
        return code == 3 ? 1 : 0;
    }

    private const string TempPrefix = "qac-uninstall-";

    // Where the uninstaller's working copy goes: C:\Windows\Temp, never a user's own temp folder.
    // An elevated PowerShell must not trust the environment it was started from: an ordinary user
    // can set variables that reach it. The folders it relies on are set from Windows itself, and
    // anything that could redirect it (every QAC_ test setting, .NET and PowerShell switches) is dropped.
    private static void CleanEnvironment(ProcessStartInfo psi)
    {
        var env = psi.EnvironmentVariables;
        foreach (string k in new System.Collections.Generic.List<string>(new System.Collections.Generic.List<string>(Keys(env))))
        {
            string u = k.ToUpperInvariant();
            if (u.StartsWith("QAC_") || u.StartsWith("COMPLUS_") || u.StartsWith("DOTNET_") || u.StartsWith("PSMODULEPATH")
                || u == "PSEXECUTIONPOLICYPREFERENCE" || u == "__PSLOCKDOWNPOLICY") { env.Remove(k); }
        }
        string win = Environment.GetFolderPath(Environment.SpecialFolder.Windows);
        string sys = Environment.SystemDirectory;
        string pf = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles);
        if (Environment.Is64BitOperatingSystem && !Environment.Is64BitProcess) { pf = Path.Combine(Path.GetPathRoot(win), "Program Files"); }
        string pfx = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86);
        string pd = Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData);
        env["SystemRoot"] = win;
        env["windir"] = win;
        env["SystemDrive"] = Path.GetPathRoot(win).TrimEnd('\\');
        env["ProgramFiles"] = pf;
        env["ProgramW6432"] = pf;
        env["ProgramFiles(x86)"] = pfx;
        env["ProgramData"] = pd;
        env["ALLUSERSPROFILE"] = pd;
        env["ComSpec"] = Path.Combine(sys, "cmd.exe");
        env["Path"] = sys + ";" + win + ";" + Path.Combine(sys, "Wbem") + ";" + Path.Combine(sys, @"WindowsPowerShell\v1.0");
        env["PSModulePath"] = Path.Combine(pf, @"WindowsPowerShell\Modules") + ";" + Path.Combine(sys, @"WindowsPowerShell\v1.0\Modules");
        env["TEMP"] = TempRoot();
        env["TMP"] = TempRoot();
    }

    private static System.Collections.Generic.IEnumerable<string> Keys(System.Collections.Specialized.StringDictionary d)
    {
        foreach (string k in d.Keys) { yield return k; }
    }

    private static string TempRoot()
    {
        return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "Temp");
    }

    // --from-temp is believed only when this program really sits in such a folder: otherwise
    // typing it by hand would make the clean-up delete whatever folder the program is in.
    private static bool IsOurTempCopy(string dir)
    {
        string full = Path.GetFullPath(dir).TrimEnd('\\');
        string parent = Path.GetDirectoryName(full);
        return parent != null
            && string.Equals(parent.TrimEnd('\\'), Path.GetFullPath(TempRoot()).TrimEnd('\\'), StringComparison.OrdinalIgnoreCase)
            && Path.GetFileName(full).StartsWith(TempPrefix, StringComparison.OrdinalIgnoreCase);
    }

    // Administrators and SYSTEM full control (and, in a test, the person running it), owner
    // Administrators, no inherited permissions.
    private static DirectorySecurity LockedDown()
    {
        DirectorySecurity sec = new DirectorySecurity();
        SecurityIdentifier admins = new SecurityIdentifier(WellKnownSidType.BuiltinAdministratorsSid, null);
        SecurityIdentifier system = new SecurityIdentifier(WellKnownSidType.LocalSystemSid, null);
        bool admin = IsAdmin();
        if (admin) { sec.SetOwner(admins); }
        sec.SetAccessRuleProtection(true, false);
        InheritanceFlags both = InheritanceFlags.ContainerInherit | InheritanceFlags.ObjectInherit;
        sec.AddAccessRule(new FileSystemAccessRule(admins, FileSystemRights.FullControl, both, PropagationFlags.None, AccessControlType.Allow));
        sec.AddAccessRule(new FileSystemAccessRule(system, FileSystemRights.FullControl, both, PropagationFlags.None, AccessControlType.Allow));
        if (!admin)
        {
            sec.AddAccessRule(new FileSystemAccessRule(WindowsIdentity.GetCurrent().User, FileSystemRights.FullControl, both, PropagationFlags.None, AccessControlType.Allow));
        }
        return sec;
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
