// Guard & Guide: "Guard and Guide.exe", the program that opens the app on Windows.
// It asks for administrator permission (checking and updating need it), starts the app window
// (qac\windows\QacApp.ps1 when installed, in PowerShell) with no console window, and shows plain messages:
// when permission is refused (Try again / Close), when the app's files are missing, and the
// reminder notice (--reminder, which runs WITHOUT administrator rights and only opens
// the app, through this same program, when the person presses Check now).
// While PowerShell loads the app (a few seconds), a small "starting" window shows, so opening the
// app never looks as if nothing happened; it closes once the app's own window is on screen. A second
// copy brings the app's window to the front. The messages are in Dialogs.cs.
// Built with the .NET Framework 4 compiler that Windows 10 and 11 include: run build.ps1.
// Development and tests: QAC_NO_ELEVATE=1 does not ask for permission and passes its own
// arguments on to the app (only when it is not already running as administrator).
using System;
using System.Collections;
using System.Collections.Generic;
using System.Collections.Specialized;
using System.Diagnostics;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.Principal;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows.Forms;

[assembly: AssemblyTitle("Guard & Guide")]
[assembly: AssemblyDescription("Guard & Guide")]
[assembly: AssemblyProduct("Guard & Guide")]
[assembly: AssemblyCompany("Craft and Logic Studio")]
[assembly: AssemblyCopyright("Copyright (c) 2026 Craft and Logic Studio. MIT License.")]
[assembly: AssemblyVersion("2.8.4.0")]
[assembly: AssemblyFileVersion("2.8.4.0")]
[assembly: AssemblyInformationalVersion("2.8.4")]

internal static class QacLauncher
{
    private const string AppId = "QAC.ComputerUpdater";
    private const string MutexName = @"Local\QAC.ComputerUpdater.Window";
    private const string ShowEvent = @"Local\QAC.ComputerUpdater.Show";      // set by a second copy
    private const string AskingName = @"Local\QAC.ComputerUpdater.Asking";   // while Windows asks for permission
    private const string NoStart = "Guard & Guide could not start.";
    private const string FilesMissing = "Some of the app's files are missing, so it cannot start.";
    private const string AdminWhy = "Guard & Guide needs administrator permission, because checking and updating use protected parts of Windows.";
    private const int ReminderDaysMonth = 25;   // Every month: quiet while the last check is under 25 days old
    private const int ReminderDaysWeek = 6;     // Every week: under 6 days; every day: checked today
    private static int minute = 60000;          // (tests make it shorter)

    [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
    private static extern int SetCurrentProcessExplicitAppUserModelID(string id);

    [STAThread]
    private static int Main(string[] args)
    {
        try { return Run(args); }
        catch (Exception)
        {
            Dialogs.Say(NoStart, "Restart the computer, then try again.");
            return 1;
        }
    }

    private static int Run(string[] args)
    {
        try { SetCurrentProcessExplicitAppUserModelID(AppId); } catch (Exception) { }
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);

        string self = Assembly.GetExecutingAssembly().Location;
        if (args.Length >= 3 && args[0] == "--preview") { return Preview(args[1], args[2]); }

        string root = FindRoot(self);
        if (root == null)
        {
            Dialogs.Say(FilesMissing, "Install Guard & Guide again, then open it from the Start menu.");
            return 2;
        }
        if (Has(args, "--reminder")) { return Reminder(self, root, args); }

        // Development only: not for a copy installed in Program Files, which always asks for permission.
        bool test = Environment.GetEnvironmentVariable("QAC_NO_ELEVATE") == "1" && !UnderProgramFiles(root);
        bool admin = IsAdmin();
        // Development and tests only (never elevated): write the clean environment this program would give the app.
        if (test && !admin && args.Length >= 2 && args[0] == "--print-env") { return PrintEnvironment(args[1]); }
        if (!admin && !test)
        {
            if (Dialogs.AlreadyRunning(MutexName)) { Dialogs.AskToShow(ShowEvent, Dialogs.Title); return 0; }
            int asked = Dialogs.StartAsAdmin(self, "--elevated", AskingName, delegate { return Dialogs.AlreadyRunning(MutexName); }, AdminWhy, NoStart);
            return asked == 2 ? 0 : asked;
        }

        Mutex mutex = null;
        if (!test)
        {
            bool created;
            mutex = new Mutex(true, MutexName, out created);
            if (!created) { Dialogs.AskToShow(ShowEvent, Dialogs.Title); return 0; }
        }
        try
        {
            ProcessStartInfo psi = new ProcessStartInfo();
            psi.FileName = PowerShellPath();
            StringBuilder a = new StringBuilder("-NoProfile -NoLogo -ExecutionPolicy RemoteSigned -File ");
            a.Append(Quote(AppScript(self, root)));
            // Only a development run (not as administrator) passes arguments on.
            if (test && !admin) { foreach (string x in args) { a.Append(' ').Append(Quote(x)); } }
            psi.Arguments = a.ToString();
            psi.UseShellExecute = false;
            psi.CreateNoWindow = true;
            psi.WorkingDirectory = Environment.SystemDirectory;
            // Elevated, the app gets a clean environment. An elevation by the same account passes the
            // caller's variables on, and the app's code finds programs through SystemRoot, Path,
            // ProgramFiles and so on: none of those may come from a variable the user could have set.
            // A development run keeps its own, except with QAC_CLEAN_ENV=1 (to try the clean one).
            if (!test) { CleanEnvironment(psi.EnvironmentVariables, false); }
            else if (Environment.GetEnvironmentVariable("QAC_CLEAN_ENV") == "1") { CleanEnvironment(psi.EnvironmentVariables, true); }
            using (Process p = Process.Start(psi))
            {
                if (!test) { Dialogs.ShowWhenAsked(ShowEvent, p.Id); }
                // (not for a development run that passes arguments on: those may never show a window)
                if (!test || args.Length == 0)
                {
                    using (Form f = Dialogs.MakeStarting(Dialogs.Title)) { if (!Dialogs.ShowStarting(f, p, Dialogs.Title)) { return 0; } }
                }
                p.WaitForExit();
                if (p.ExitCode != 0)
                {
                    Dialogs.Say("Guard & Guide closed unexpectedly.", "Open it again. If this keeps happening, restart the computer first.\n\nIf this is a work or school computer, it may not allow the app to run.");
                    return 1;
                }
            }
        }
        finally { if (mutex != null) { mutex.Dispose(); } }
        return 0;
    }

    // ---------------------------------------------------------------- places --

    // The install folder: next to this program. The only other place is the repository's development
    // checkout, three levels up from apps\windows\bin, and only when this program sits in exactly
    // that folder, outside Program Files, and the checkout is a real one (it holds .git and the
    // launcher's source). Anywhere else a missing script means "install again": a folder an
    // ordinary user can create (such as C:\qac) is never used to run an elevated script.
    private static string FindRoot(string self)
    {
        string dir = Path.GetDirectoryName(self);
        if (File.Exists(Path.Combine(dir, @"qac\windows\QacApp.ps1"))) { return dir; }
        if (!dir.TrimEnd('\\').EndsWith(@"\apps\windows\bin", StringComparison.OrdinalIgnoreCase) || UnderProgramFiles(dir)) { return null; }
        string repo = Path.GetFullPath(Path.Combine(dir, @"..\..\.."));
        string[] needed = { @".git", @"tools\qac-launcher\QacLauncher.cs", @"apps\windows\QacApp.ps1" };
        foreach (string n in needed)
        {
            string p = Path.Combine(repo, n);
            if (!File.Exists(p) && !Directory.Exists(p)) { return null; }
        }
        return repo;
    }

    // The app's script: qac\windows in the install folder (FindRoot gave this program's own folder),
    // apps\windows in the development checkout.
    private static string AppScript(string self, string root)
    {
        bool installed = string.Equals(root.TrimEnd('\\'), Path.GetDirectoryName(self).TrimEnd('\\'), StringComparison.OrdinalIgnoreCase);
        return Path.Combine(root, installed ? @"qac\windows\QacApp.ps1" : @"apps\windows\QacApp.ps1");
    }

    private static bool UnderProgramFiles(string path)
    {
        // The folders Windows names, never an environment variable (a user can set those).
        foreach (string pf in new string[] {
            Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles),
            Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86) })
        {
            if (!string.IsNullOrEmpty(pf) && path.StartsWith(pf.TrimEnd('\\') + "\\", StringComparison.OrdinalIgnoreCase)) { return true; }
        }
        return false;
    }

    // C:\ProgramData\Guard and Guide. QAC_DATA_DIR changes it for tests, but never for a
    // copy installed in Program Files (that one runs as administrator).
    private static string DataDir(string root)
    {
        string over = Environment.GetEnvironmentVariable("QAC_DATA_DIR");
        if (!string.IsNullOrEmpty(over) && !UnderProgramFiles(root)) { return over; }
        return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData), "Guard and Guide");
    }

    private static string PowerShellPath()
    {
        string win = Environment.GetFolderPath(Environment.SpecialFolder.Windows);
        string sys = Path.Combine(win, "System32");
        // A 32-bit process must reach the 64-bit PowerShell, which the app runs in.
        if (IntPtr.Size == 4 && Directory.Exists(Path.Combine(win, "Sysnative"))) { sys = Path.Combine(win, "Sysnative"); }
        return Path.Combine(sys, @"WindowsPowerShell\v1.0\powershell.exe");
    }

    // ---------------------------------------------------------------- environment --

    private static void Put(StringDictionary env, string name, string value) { env[name] = value; }

    // Replaces the whole environment: every folder comes from Windows (known folders and the
    // system directory), the person's own folders from their profile, and nothing else is kept except
    // a few plain facts about the computer. Every QAC_ variable goes (keepTestVars keeps them for a test run).
    private static void CleanEnvironment(StringDictionary env, bool keepTestVars)
    {
        Dictionary<string, string> keep = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        string[] plain = { "PROCESSOR_ARCHITECTURE", "PROCESSOR_ARCHITEW6432", "PROCESSOR_IDENTIFIER", "PROCESSOR_LEVEL", "PROCESSOR_REVISION", "LOGONSERVER", "SESSIONNAME" };
        foreach (DictionaryEntry e in env)
        {
            string k = (string)e.Key; string v = (string)e.Value;
            if (v == null) { continue; }
            if (keepTestVars && k.StartsWith("QAC_", StringComparison.OrdinalIgnoreCase)) { keep[k] = v; }
            foreach (string p in plain) { if (string.Equals(k, p, StringComparison.OrdinalIgnoreCase) && v.IndexOf(';') < 0 && v.IndexOf('\\') < 0) { keep[p] = v; } }
        }
        env.Clear();
        foreach (KeyValuePair<string, string> kv in keep) { Put(env, kv.Key, kv.Value); }

        string win = Environment.GetFolderPath(Environment.SpecialFolder.Windows);
        string sys = Path.Combine(win, "System32");
        string drive = Path.GetPathRoot(win).TrimEnd('\\');
        bool wow = Environment.Is64BitOperatingSystem && IntPtr.Size == 4;
        string pf64 = wow ? Path.Combine(drive + "\\", "Program Files") : Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles);
        string pf86 = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86);
        if (string.IsNullOrEmpty(pf86)) { pf86 = pf64; }
        string cf64 = wow ? Path.Combine(pf64, "Common Files") : Environment.GetFolderPath(Environment.SpecialFolder.CommonProgramFiles);
        string cf86 = Environment.GetFolderPath(Environment.SpecialFolder.CommonProgramFilesX86);
        if (string.IsNullOrEmpty(cf86)) { cf86 = cf64; }
        string data = Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData);
        string profile = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        string local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
        string temp = Path.Combine(local, "Temp");

        Put(env, "SystemRoot", win); Put(env, "windir", win); Put(env, "SystemDrive", drive);
        Put(env, "ProgramFiles", pf64); Put(env, "ProgramW6432", pf64); Put(env, "ProgramFiles(x86)", pf86);
        Put(env, "CommonProgramFiles", cf64); Put(env, "CommonProgramW6432", cf64); Put(env, "CommonProgramFiles(x86)", cf86);
        Put(env, "ProgramData", data); Put(env, "ALLUSERSPROFILE", data);
        Put(env, "Path", sys + ";" + win + ";" + Path.Combine(sys, "Wbem") + ";" + Path.Combine(sys, @"WindowsPowerShell\v1.0") + "\\");
        // Windows' own modules first. When this is word for word what Windows has (Program Files first),
        // PowerShell puts the person's Documents folder in front, where any program can write.
        Put(env, "PSModulePath", Path.Combine(sys, @"WindowsPowerShell\v1.0\Modules") + ";" + Path.Combine(pf64, @"WindowsPowerShell\Modules"));
        Put(env, "ComSpec", Path.Combine(sys, "cmd.exe"));
        Put(env, "PATHEXT", ".COM;.EXE;.BAT;.CMD;.VBS;.VBE;.JS;.JSE;.WSF;.WSH;.MSC");
        Put(env, "OS", "Windows_NT");
        Put(env, "NUMBER_OF_PROCESSORS", Environment.ProcessorCount.ToString(CultureInfo.InvariantCulture));
        Put(env, "USERNAME", Environment.UserName); Put(env, "USERDOMAIN", Environment.UserDomainName); Put(env, "COMPUTERNAME", Environment.MachineName);
        Put(env, "USERPROFILE", profile);
        Put(env, "HOMEDRIVE", Path.GetPathRoot(profile).TrimEnd('\\'));
        Put(env, "HOMEPATH", profile.Substring(Path.GetPathRoot(profile).TrimEnd('\\').Length));
        Put(env, "APPDATA", Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData));
        Put(env, "LOCALAPPDATA", local);
        Put(env, "TEMP", temp); Put(env, "TMP", temp);
        if (!env.ContainsKey("PROCESSOR_ARCHITECTURE")) { Put(env, "PROCESSOR_ARCHITECTURE", Environment.Is64BitOperatingSystem ? "AMD64" : "x86"); }
    }

    // --print-env <file>: what the app would be given, one NAME=value per line (tests).
    private static int PrintEnvironment(string file)
    {
        ProcessStartInfo psi = new ProcessStartInfo();
        CleanEnvironment(psi.EnvironmentVariables, false);
        StringBuilder sb = new StringBuilder();
        foreach (DictionaryEntry e in psi.EnvironmentVariables) { sb.Append((string)e.Key).Append('=').Append((string)e.Value).Append("\r\n"); }
        File.WriteAllText(file, sb.ToString(), new UTF8Encoding(false));
        return 0;
    }

    // ---------------------------------------------------------------- helpers --

    private static bool Has(string[] args, string name)
    {
        foreach (string a in args) { if (string.Equals(a, name, StringComparison.OrdinalIgnoreCase)) { return true; } }
        return false;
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

    // ---------------------------------------------------------------- reminder --

    // The newest check: the newest folder in checks\ named yyyy-MM-dd HHmmss that holds scan.json. A name that
    // cannot be right (in another calendar), or is later than its file (another time zone), gives way to the
    // file's own time, and one still ahead does not count (as Get-QacCheckList in QacCommon.ps1).
    private static DateTime? LastCheck(string data)
    {
        DateTime? best = null;
        try
        {
            string checks = Path.Combine(data, "checks");
            if (!Directory.Exists(checks)) { return null; }
            foreach (string d in Directory.GetDirectories(checks))
            {
                string name = Path.GetFileName(d);
                string f = Path.Combine(d, "scan.json");
                DateTime t;
                if (name.Length >= 17 && DateTime.TryParseExact(name.Substring(0, 17), "yyyy-MM-dd HHmmss", CultureInfo.InvariantCulture, DateTimeStyles.None, out t)
                    && File.Exists(f))
                {
                    DateTime saved = File.GetLastWriteTime(f);
                    if (t.Year < 2020 || saved < t) { t = saved; }
                    if (t <= DateTime.Now && (!best.HasValue || t > best.Value)) { best = t; }
                }
            }
        }
        catch (Exception) { }
        return best;
    }

    private static string ReadSettings(string data)
    {
        try
        {
            string f = Path.Combine(data, "settings.json");
            return File.Exists(f) ? File.ReadAllText(f) : "";
        }
        catch (Exception) { return ""; }
    }

    private static bool ReminderOff(string settings)
    {
        return Regex.IsMatch(settings, "\"reminder\"\\s*:\\s*false");
    }

    // How often (settings.json "reminderEvery"): day, week or month (when missing or unknown).
    private static string ReminderEvery(string settings)
    {
        Match m = Regex.Match(settings, "\"reminderEvery\"\\s*:\\s*\"(day|week|month)\"");
        return m.Success ? m.Groups[1].Value : "month";
    }

    // How many days ago the last check was (int.MaxValue: never), or -1 when it is too early for a reminder.
    private static int DaysWhenDue(string data)
    {
        string settings = ReadSettings(data);
        if (ReminderOff(settings)) { return -1; }
        DateTime? last = LastCheck(data);
        if (!last.HasValue) { return int.MaxValue; }
        int days = (DateTime.Today - last.Value.Date).Days;
        string every = ReminderEvery(settings);
        if (every == "day") { return days < 1 ? -1 : days; }
        return (DateTime.Now - last.Value).TotalDays < (every == "week" ? ReminderDaysWeek : ReminderDaysMonth) ? -1 : days;
    }

    private static string ReminderText(int days)
    {
        return "It takes a few minutes. Checking does not change your programs, files or settings.\n\n"
            + (days == int.MaxValue ? "Your computer has not been checked yet."
                : days == 1 ? "Your last check was yesterday." : "Your last check was " + days + " days ago.")
            + "\n\nTo change or turn off this reminder, open Settings in the app.";
    }

    // Exit 0 normally. With --check-only (tests): 10 when the notice would be shown, else 0.
    private static int Reminder(string self, string root, string[] args)
    {
        string data = DataDir(root);
        int days = DaysWhenDue(data);
        if (Has(args, "--check-only")) { return days < 0 ? 0 : 10; }
        // While the app is open the person may be checking already: wait until it closes, two hours at most.
        for (int i = 0; i < 120 && days >= 0 && Dialogs.AlreadyRunning(MutexName); i++)
        {
            Thread.Sleep(minute);
            days = DaysWhenDue(data);
        }
        if (days < 0) { return 0; }
        bool check;
        using (Form f = Dialogs.MakeDialog("Time to check your computer", ReminderText(days), "Check now", "Not now", true))
        using (System.Windows.Forms.Timer look = new System.Windows.Forms.Timer())
        {
            // It can stay open for days. Once a minute it looks again: when the computer was checked, or the
            // reminder turned off, it closes; when another day has passed, its words say so.
            look.Interval = minute;
            look.Tick += delegate
            {
                int now = DaysWhenDue(data);
                if (now < 0) { f.Close(); return; }
                foreach (Control c in f.Controls) { if (c.Text == ReminderText(days)) { c.Text = ReminderText(now); } }
                days = now;
            };
            look.Start();
            check = f.ShowDialog() == DialogResult.OK;
        }
        if (check)
        {
            ProcessStartInfo go = new ProcessStartInfo(self);
            go.UseShellExecute = true;
            go.WorkingDirectory = Environment.SystemDirectory;
            Process.Start(go);   // This program asks for permission itself.
        }
        return 0;
    }

    // --preview reminder|permission|missing|starting <png>: a picture of one message, for development.
    private static int Preview(string which, string png)
    {
        Form f;
        if (which == "starting") { f = Dialogs.MakeStarting(Dialogs.Title); }
        else if (which == "reminder") { f = Dialogs.MakeDialog("Time to check your computer", ReminderText(31), "Check now", "Not now", true); }
        else if (which == "permission") { f = Dialogs.MakeDialog("Permission needed", Dialogs.PermissionText(AdminWhy), "Try again", "Close", false); }
        else { f = Dialogs.MakeDialog(FilesMissing, "Install Guard & Guide again, then open it from the Start menu.", "OK", null, false); }
        using (f)
        {
            f.Show();
            for (int i = 0; i < 20; i++) { Application.DoEvents(); Thread.Sleep(50); }
            using (Bitmap bmp = new Bitmap(f.ClientSize.Width, f.ClientSize.Height))
            {
                f.DrawToBitmap(bmp, new Rectangle(Point.Empty, f.ClientSize));
                bmp.Save(png, System.Drawing.Imaging.ImageFormat.Png);
            }
        }
        return 0;
    }
}
