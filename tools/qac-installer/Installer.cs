// Guard & Guide: "Install Guard and Guide <version>.exe", the double-click that installs the
// app. It carries every file it installs inside itself (built in by build.ps1), so this one file
// is all it needs: copied alone to another computer, it still works. It asks for administrator
// permission, unpacks those files into a new folder that only Administrators and SYSTEM can
// change, starts the installer window from there (qac\install\Install-QacWindows.ps1, with no
// console window), and removes the folder afterwards. The folder it was started from is passed on
// as -From, where the installer looks for the Windows 11 files.
// The same source, built with no files inside, is "Uninstall Guard and Guide.exe" in the install
// folder (started with --uninstall by Windows' list of installed apps). It copies the uninstall scripts
// into such a folder, starts the uninstaller window from there and ends, so that the install folder
// can be removed. That window removes its folder itself (Remove-QacTempCopy).
// Built with the .NET Framework 4 compiler that Windows 10 and 11 include: run build.ps1. The
// messages and the "starting" window are in tools\qac-launcher\Dialogs.cs.
// With QAC_NO_ELEVATE=1 (development and tests) it does not ask for permission, and passes its
// other arguments on to the script. That is honoured only when the program is NOT elevated: an
// environment variable of a standard user can reach an elevated process, so it is ignored there.
using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Security.AccessControl;
using System.Security.Principal;
using System.Text;
using System.Windows.Forms;

[assembly: AssemblyTitle("Guard & Guide setup")]
[assembly: AssemblyDescription("Guard & Guide setup")]
[assembly: AssemblyProduct("Guard & Guide")]
[assembly: AssemblyCompany("Craft and Logic Studio")]
[assembly: AssemblyCopyright("Copyright (c) 2026 Craft and Logic Studio. MIT License.")]
[assembly: AssemblyVersion("2.8.4.0")]
[assembly: AssemblyFileVersion("2.8.4.0")]

internal static class Installer
{
    private static bool uninstall;
    private static string Name { get { return uninstall ? "The uninstaller" : "The installer"; } }

    [STAThread]
    private static int Main(string[] args)
    {
        try { return Run(args); }
        catch (Exception ex)
        {
            int why = ex.HResult & 0xFFFF;
            Dialogs.Say(Name + " could not start.", why == 112 || why == 39   // the disk is full
                ? "There is not enough room on this computer" + (uninstall ? "" : ": Guard & Guide needs about 50 MB") + ". Free up some space, then try again."
                : "Restart the computer, then try again.");
            return 1;
        }
    }

    private static int Run(string[] args)
    {
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        string self = Assembly.GetExecutingAssembly().Location;
        string dir = Path.GetDirectoryName(self);
        bool test = Environment.GetEnvironmentVariable("QAC_NO_ELEVATE") == "1" && !IsAdmin();
        // A copy named "Uninstall ..." is the uninstaller, however it was started.
        uninstall = Path.GetFileName(self).StartsWith("Uninstall", StringComparison.OrdinalIgnoreCase);
        bool asked = false;
        StringBuilder rest = new StringBuilder();
        foreach (string a in args)
        {
            if (a == "--uninstall") { uninstall = true; }
            else if (a == "--elevated") { asked = true; }
            else if (test) { rest.Append(' ').Append(Quote(a)); }
        }

        // Installing uses the files inside this program; uninstalling uses the installed ones.
        bool packed = !uninstall && HasPayload();
        string scriptName = uninstall ? "Uninstall-QacWindows.ps1" : "Install-QacWindows.ps1";
        string script = Path.Combine(dir, @"qac\install\" + scriptName);
        if (!packed && (!File.Exists(script) || !File.Exists(Path.Combine(Path.GetDirectoryName(script), "QacInstallCommon.ps1"))))
        {
            Dialogs.Say(uninstall ? "Some of the program's files are missing, so it cannot be removed yet." : "Some of the installer's files are missing, so it cannot start.",
                uninstall ? "Run the installer again, then remove it." : "Download the installer again.");
            return 2;
        }
        if (!uninstall && (Environment.OSVersion.Version.Major < 10 || !Environment.Is64BitOperatingSystem))
        {
            Dialogs.Say("It could not be installed", "Guard & Guide needs Windows 10 or 11 (64-bit). This computer has an older kind of Windows, so it cannot be installed here.");
            return 2;
        }

        // One at a time: a second start brings the window that is open already to the front.
        string title = (uninstall ? "Remove " : "Install ") + Dialogs.Title;
        if (!test && Dialogs.Focus(title)) { return 0; }
        if (!test && !asked && !IsAdmin())
        {
            return Dialogs.StartAsAdmin(self, "--elevated" + (uninstall ? " --uninstall" : ""), @"Local\GuardAndGuide.Setup.Asking", delegate { return Dialogs.IsOpen(title); },
                uninstall ? "Removing Guard & Guide needs administrator permission, because it takes a program off this computer." : "Installing Guard & Guide needs administrator permission, because it adds a program to this computer.",
                Name + " could not start.");
        }

        string temp = null, unpacked = null;
        int code;
        // (a test run passes arguments on to the script, and those may never show a window)
        using (Form starting = rest.Length == 0 ? Dialogs.MakeStarting(title) : null)
        {
            if (starting != null) { starting.Show(); Application.DoEvents(); }
            try
            {
                // A new folder, made in one step with its final permissions (nobody else may add or
                // swap a file in it before the elevated PowerShell runs them).
                if (uninstall)
                {
                    temp = Path.Combine(TempRoot(), UninstallPrefix + Guid.NewGuid().ToString("N"));
                    if (Directory.Exists(temp) || File.Exists(temp)) { throw new IOException("temp folder exists"); }
                    Directory.CreateDirectory(temp, LockedDown());
                    CopyScripts(dir, temp);
                    script = Path.Combine(temp, @"qac\install\" + scriptName);
                }
                else if (packed)
                {
                    unpacked = Path.Combine(TempRoot(), InstallPrefix + Guid.NewGuid().ToString("N"));
                    if (Directory.Exists(unpacked) || File.Exists(unpacked)) { throw new IOException("temp folder exists"); }
                    Directory.CreateDirectory(unpacked, LockedDown());
                    Unpack(unpacked);
                    script = Path.Combine(unpacked, @"qac\install\" + scriptName);
                }

                ProcessStartInfo psi = new ProcessStartInfo();
                psi.FileName = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
                StringBuilder a2 = new StringBuilder("-NoProfile -STA -ExecutionPolicy RemoteSigned -File ");
                a2.Append(Quote(script));
                if (packed) { a2.Append(" -From ").Append(Quote(dir)); }
                a2.Append(rest);
                psi.Arguments = a2.ToString();
                psi.UseShellExecute = false;
                psi.CreateNoWindow = true;
                psi.WorkingDirectory = Environment.SystemDirectory;
                if (IsAdmin()) { CleanEnvironment(psi); }

                using (Process p = Process.Start(psi))
                {
                    if (starting != null && !Dialogs.ShowStarting(starting, p, Name)) { return 0; }
                    // The uninstaller's window goes on by itself: this program is in the folder it removes.
                    if (uninstall && !p.HasExited) { temp = null; return 0; }
                    p.WaitForExit();
                    code = p.ExitCode;
                }
            }
            finally
            {
                if (unpacked != null) { RemoveQuietly(unpacked); }
                if (temp != null) { RemoveQuietly(temp); }
            }
        }
        // The script shows its own window and exits with 0 (done), 2 (cancelled) or 3 (failed, and it
        // said why). Anything else means that the window itself could not open.
        if (code != 0 && code != 2 && code != 3)
        {
            Dialogs.Say(Name + " window could not open.", "Restart the computer, then try again.\n\nIf this is a work or school computer, it may not allow programs to be installed.");
            return 1;
        }
        return code == 3 ? 1 : 0;
    }

    private const string UninstallPrefix = "GuardAndGuide-uninstall-";
    private const string InstallPrefix = "GuardAndGuide-install-";
    private const string PayloadPrefix = "payload/";

    // What the uninstaller window needs: the install scripts, the logo and the shared window parts.
    private static void CopyScripts(string from, string to)
    {
        Directory.CreateDirectory(Path.Combine(to, @"qac\install"));
        Directory.CreateDirectory(Path.Combine(to, "collect"));
        foreach (string f in Directory.GetFiles(Path.Combine(from, @"qac\install"), "*.ps1")) { File.Copy(f, Path.Combine(to, @"qac\install\" + Path.GetFileName(f))); }
        foreach (string f in new string[] { "qac.ico", @"collect\WindowParts.ps1" })
        {
            if (File.Exists(Path.Combine(from, f))) { File.Copy(Path.Combine(from, f), Path.Combine(to, f)); }
        }
    }

    // The files to install, built into this program by build.ps1 as resources named payload/<path>.
    private static bool HasPayload()
    {
        foreach (string n in Assembly.GetExecutingAssembly().GetManifestResourceNames())
        {
            if (n.StartsWith(PayloadPrefix, StringComparison.Ordinal)) { return true; }
        }
        return false;
    }

    // Writes every payload/<path> resource to <root>\<path>. A name that would land outside root
    // stops it; files are only ever created, never overwritten.
    private static void Unpack(string root)
    {
        Assembly me = Assembly.GetExecutingAssembly();
        string top = Path.GetFullPath(root).TrimEnd('\\') + "\\";
        foreach (string n in me.GetManifestResourceNames())
        {
            if (!n.StartsWith(PayloadPrefix, StringComparison.Ordinal)) { continue; }
            string rel = n.Substring(PayloadPrefix.Length).Replace('/', '\\');
            if (rel.Length == 0 || Path.IsPathRooted(rel) || rel.Contains(":")) { throw new IOException("bad payload name"); }
            string to = Path.GetFullPath(Path.Combine(top, rel));
            if (!to.StartsWith(top, StringComparison.OrdinalIgnoreCase)) { throw new IOException("bad payload name"); }
            Directory.CreateDirectory(Path.GetDirectoryName(to));
            using (Stream s = me.GetManifestResourceStream(n))
            using (FileStream f = new FileStream(to, FileMode.CreateNew, FileAccess.Write))
            {
                s.CopyTo(f);
            }
            Application.DoEvents();   // the "starting" window goes on moving
        }
    }

    private static void RemoveQuietly(string folder)
    {
        try { Directory.Delete(folder, true); } catch (Exception) { }
    }

    // An elevated PowerShell must not trust the environment it was started from: an ordinary user
    // can set variables that reach it. The folders it relies on are set from Windows itself, and
    // anything that could redirect it (every QAC_ test setting, .NET and PowerShell switches) is dropped.
    private static void CleanEnvironment(ProcessStartInfo psi)
    {
        var env = psi.EnvironmentVariables;
        foreach (string k in new System.Collections.Generic.List<string>(new System.Collections.Generic.List<string>(Keys(env))))
        {
            string u = k.ToUpperInvariant();
            if (u.StartsWith("QAC_") || u.StartsWith("COR_") || u.StartsWith("COMPLUS_") || u.StartsWith("DOTNET_") || u.StartsWith("PSMODULEPATH")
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
        // Windows' own modules first. When this is word for word what Windows has (Program Files first),
        // PowerShell puts the person's Documents folder in front, where any program can write.
        env["PSModulePath"] = Path.Combine(sys, @"WindowsPowerShell\v1.0\Modules") + ";" + Path.Combine(pf, @"WindowsPowerShell\Modules");
        env["TEMP"] = TempRoot();
        env["TMP"] = TempRoot();
    }

    private static System.Collections.Generic.IEnumerable<string> Keys(System.Collections.Specialized.StringDictionary d)
    {
        foreach (string k in d.Keys) { yield return k; }
    }

    // C:\Windows\Temp, never a user's own temp folder.
    private static string TempRoot()
    {
        return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "Temp");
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
}
