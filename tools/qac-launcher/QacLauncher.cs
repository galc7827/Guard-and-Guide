// Guard & Guide: "Guard and Guide.exe", the program that opens the app on Windows.
// It asks for administrator permission (checking and updating need it), starts the app window
// (qac\windows\QacApp.ps1 when installed, in PowerShell) with no console window, and shows plain messages:
// when permission is refused (Try again / Close), when the app's files are missing, and the
// reminder notice (--reminder, which runs WITHOUT administrator rights and only opens
// the app, through this same program, when the person presses Check now).
// While PowerShell loads the app (a few seconds), a small "starting" window shows, so opening the
// app never looks as if nothing happened; it closes once the app's own window is on screen.
// Built with the .NET Framework 4 compiler that Windows 10 and 11 include: run build.ps1.
// Development and tests: QAC_NO_ELEVATE=1 does not ask for permission and passes its own
// arguments on to the app (only when it is not already running as administrator).
using System;
using System.ComponentModel;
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
[assembly: AssemblyVersion("2.7.0.0")]
[assembly: AssemblyFileVersion("2.7.0.0")]
[assembly: AssemblyInformationalVersion("2.7.0")]

internal static class QacLauncher
{
    private const string Title = "Guard & Guide";
    private const string AppId = "QAC.ComputerUpdater";
    private const string MutexName = @"Local\QAC.ComputerUpdater.Window";
    private const int ReminderDaysMonth = 25;   // Every month: quiet while the last check is under 25 days old
    private const int ReminderDaysWeek = 6;     // Every week: under 6 days; every day: checked today

    [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
    private static extern int SetCurrentProcessExplicitAppUserModelID(string id);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern IntPtr FindWindow(string cls, string title);
    [DllImport("user32.dll")]
    private static extern bool ShowWindow(IntPtr h, int cmd);
    [DllImport("user32.dll")]
    private static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")]
    private static extern bool AllowSetForegroundWindow(int pid);

    [STAThread]
    private static int Main(string[] args)
    {
        try { return Run(args); }
        catch (Exception)
        {
            Say("Guard & Guide could not start.", "Restart the computer and try again.");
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
            Say("Some of the app's files are missing, so it cannot start.", "Install Guard & Guide again, then open it from the Start menu.");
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
            if (AlreadyRunning()) { Focus(); return 0; }
            while (true)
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
                catch (Win32Exception ex)
                {
                    if (ex.NativeErrorCode != 1223)
                    {
                        Say("Guard & Guide could not start.", "Restart the computer and try again.");
                        return 1;
                    }
                    // No at the permission prompt.
                    if (!Ask("Permission needed",
                        "Guard & Guide needs your permission to check and update this computer.\n\nWhen Windows asks, choose Yes. Nothing is changed until you press a button.",
                        "Try again", "Close", false, null)) { return 0; }
                }
            }
        }

        Mutex mutex = null;
        if (!test)
        {
            bool created;
            mutex = new Mutex(true, MutexName, out created);
            if (!created) { Focus(); return 0; }
        }
        try
        {
            ProcessStartInfo psi = new ProcessStartInfo();
            psi.FileName = PowerShellPath();
            StringBuilder a = new StringBuilder("-NoProfile -NoLogo -ExecutionPolicy Bypass -File ");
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
                // (not for a development run that passes arguments on: those may never show a window)
                if (!test || args.Length == 0) { ShowStarting(p); }
                p.WaitForExit();
                if (p.ExitCode != 0)
                {
                    Say("Guard & Guide closed unexpectedly.", "Open it again. If this keeps happening, restart the computer first.\n\nIf this is a work or school computer, it may not allow the app to run.");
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
        Put(env, "PSModulePath", Path.Combine(pf64, @"WindowsPowerShell\Modules") + ";" + Path.Combine(sys, @"WindowsPowerShell\v1.0\Modules"));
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

    private static bool AlreadyRunning()
    {
        try { using (Mutex m = Mutex.OpenExisting(MutexName, System.Security.AccessControl.MutexRights.Synchronize)) { return true; } }
        catch (WaitHandleCannotBeOpenedException) { return false; }
        catch (UnauthorizedAccessException) { return true; }
        catch (Exception) { return false; }
    }

    private static void Focus()
    {
        try
        {
            IntPtr h = FindWindow(null, Title);
            if (h != IntPtr.Zero) { ShowWindow(h, 9); SetForegroundWindow(h); }
        }
        catch (Exception) { }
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

    // The newest check: the newest folder in checks\ named yyyy-MM-dd HHmmss that holds scan.json.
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
                DateTime t;
                if (name.Length >= 17 && DateTime.TryParseExact(name.Substring(0, 17), "yyyy-MM-dd HHmmss", CultureInfo.InvariantCulture, DateTimeStyles.None, out t)
                    && File.Exists(Path.Combine(d, "scan.json")))
                {
                    if (!best.HasValue || t > best.Value) { best = t; }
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

    private static string ReminderText(int days)
    {
        string body = "It takes a few minutes. Checking does not change your programs, files or settings.";
        if (days == int.MaxValue) { return body + "\n\nYour computer has not been checked yet."; }
        if (days <= 1) { return body + "\n\nYour last check was yesterday or today."; }
        return body + "\n\nYour last check was " + days + " days ago.";
    }

    // Exit 0 normally. With --check-only (tests): 10 when the notice would be shown, else 0.
    private static int Reminder(string self, string root, string[] args)
    {
        string data = DataDir(root);
        string settings = ReadSettings(data);
        if (ReminderOff(settings)) { return 0; }
        string every = ReminderEvery(settings);
        DateTime? last = LastCheck(data);
        int days = int.MaxValue;
        if (last.HasValue) { days = (int)Math.Floor((DateTime.Now - last.Value).TotalDays); }
        if (every == "day" && last.HasValue && last.Value.Date == DateTime.Today) { return 0; }
        if (every == "week" && days < ReminderDaysWeek) { return 0; }
        if (every == "month" && days < ReminderDaysMonth) { return 0; }
        if (Has(args, "--check-only")) { return 10; }
        if (Ask("Time to check your computer", ReminderText(days), "Check now", "Not now", true, null))
        {
            ProcessStartInfo go = new ProcessStartInfo(self);
            go.UseShellExecute = true;
            go.WorkingDirectory = Environment.SystemDirectory;
            Process.Start(go);   // This program asks for permission itself.
        }
        return 0;
    }

    // ---------------------------------------------------------------- messages --

    private static void Say(string heading, string text)
    {
        Ask(heading, text, "OK", null, false, null);
    }

    private static Icon AppIcon()
    {
        try { return Icon.ExtractAssociatedIcon(Assembly.GetExecutingAssembly().Location); } catch (Exception) { return null; }
    }

    // A small plain window: the app's icon, a heading, some words, and one or two buttons.
    // True when the first button was pressed. Corner: bottom right of the screen, like a notice.
    private static Form MakeDialog(string heading, string text, string yes, string no, bool corner)
    {
        Form f = new Form();
        f.Text = Title;
        f.FormBorderStyle = FormBorderStyle.FixedDialog;
        f.MaximizeBox = false;
        f.MinimizeBox = false;
        f.ShowInTaskbar = true;
        f.BackColor = Color.White;
        f.Font = new Font("Segoe UI", 10f);
        f.AutoScaleMode = AutoScaleMode.Dpi;
        Icon ico = AppIcon();
        if (ico != null) { f.Icon = ico; }

        int width = 340;
        PictureBox pic = new PictureBox();
        pic.SizeMode = PictureBoxSizeMode.Zoom;
        pic.Location = new Point(24, 24);
        pic.Size = new Size(48, 48);
        if (ico != null)
        {
            try { pic.Image = new Icon(ico, 48, 48).ToBitmap(); } catch (Exception) { pic.Image = ico.ToBitmap(); }
        }
        f.Controls.Add(pic);

        Label head = new Label();
        head.UseMnemonic = false;
        head.Text = heading;
        head.Font = new Font("Segoe UI Semibold", 13f);
        head.ForeColor = Color.FromArgb(16, 24, 40);
        head.AutoSize = true;
        head.MaximumSize = new Size(width, 0);
        head.Location = new Point(88, 24);
        f.Controls.Add(head);
        Size hs = head.PreferredSize;

        Label body = new Label();
        body.UseMnemonic = false;
        body.Text = text;
        body.ForeColor = Color.FromArgb(71, 84, 103);
        body.AutoSize = true;
        body.MaximumSize = new Size(width, 0);
        body.Location = new Point(88, 24 + hs.Height + 10);
        f.Controls.Add(body);
        Size bs = body.PreferredSize;

        int y = Math.Max(24 + hs.Height + 10 + bs.Height, 72) + 24;
        Button b1 = MakeButton(yes, true);
        Button b2 = no == null ? null : MakeButton(no, false);
        int right = 88 + width;
        b1.Location = new Point(right - b1.Width, y);
        b1.DialogResult = DialogResult.OK;
        f.Controls.Add(b1);
        f.AcceptButton = b1;
        if (b2 != null)
        {
            b2.Location = new Point(b1.Left - 10 - b2.Width, y);
            b2.DialogResult = DialogResult.Cancel;
            f.Controls.Add(b2);
            f.CancelButton = b2;
        }
        f.ClientSize = new Size(right + 24, y + b1.Height + 24);
        if (corner)
        {
            f.TopMost = true;
            f.StartPosition = FormStartPosition.Manual;
            Rectangle wa = Screen.PrimaryScreen.WorkingArea;
            f.Location = new Point(wa.Right - f.Width - 16, wa.Bottom - f.Height - 16);
        }
        else { f.StartPosition = FormStartPosition.CenterScreen; }
        return f;
    }

    private static Button MakeButton(string text, bool primary)
    {
        Button b = new Button();
        b.Text = text;
        b.FlatStyle = FlatStyle.Flat;
        b.Font = new Font("Segoe UI Semibold", 10f);
        b.Size = new Size(Math.Max(104, TextRenderer.MeasureText(text, b.Font).Width + 44), 38);
        b.UseVisualStyleBackColor = false;
        b.Cursor = Cursors.Hand;
        if (primary)
        {
            b.BackColor = Color.FromArgb(15, 118, 110);    // teal #0F766E, as in the app
            b.ForeColor = Color.White;
            b.FlatAppearance.BorderSize = 0;
            b.FlatAppearance.MouseOverBackColor = Color.FromArgb(17, 94, 89);   // deep teal #115E59
            b.FlatAppearance.MouseDownBackColor = Color.FromArgb(19, 78, 74);
        }
        else
        {
            b.BackColor = Color.White;
            b.ForeColor = Color.FromArgb(52, 64, 84);
            b.FlatAppearance.BorderColor = Color.FromArgb(208, 213, 221);
            b.FlatAppearance.MouseOverBackColor = Color.FromArgb(249, 250, 251);
        }
        return b;
    }

    private static bool Ask(string heading, string text, string yes, string no, bool corner, string unused)
    {
        using (Form f = MakeDialog(heading, text, yes, no, corner))
        {
            return f.ShowDialog() == DialogResult.OK;
        }
    }

    // ---------------------------------------------------------------- starting --

    // The "starting" window: the app's icon and name, "Starting", and a moving teal bar.
    private static Form MakeStarting()
    {
        Form f = new Form();
        f.Text = Title;
        f.FormBorderStyle = FormBorderStyle.None;
        f.ShowInTaskbar = true;
        f.BackColor = Color.White;
        f.Font = new Font("Segoe UI", 10f);
        f.AutoScaleMode = AutoScaleMode.Dpi;
        f.StartPosition = FormStartPosition.CenterScreen;
        Icon ico = AppIcon();
        if (ico != null) { f.Icon = ico; }

        PictureBox pic = new PictureBox();
        pic.SizeMode = PictureBoxSizeMode.Zoom;
        pic.Location = new Point(28, 28);
        pic.Size = new Size(48, 48);
        if (ico != null)
        {
            try { pic.Image = new Icon(ico, 48, 48).ToBitmap(); } catch (Exception) { pic.Image = ico.ToBitmap(); }
        }
        f.Controls.Add(pic);

        Label head = new Label();
        head.UseMnemonic = false;
        head.Text = Title;
        head.Font = new Font("Segoe UI Semibold", 13f);
        head.ForeColor = Color.FromArgb(16, 24, 40);
        head.AutoSize = true;
        head.Location = new Point(92, 28);
        f.Controls.Add(head);
        Size hs = head.PreferredSize;

        Label body = new Label();
        body.UseMnemonic = false;
        body.Text = "Starting. This takes a few seconds.";
        body.ForeColor = Color.FromArgb(71, 84, 103);
        body.AutoSize = true;
        body.Location = new Point(92, 28 + hs.Height + 4);
        f.Controls.Add(body);
        Size bs = body.PreferredSize;

        int width = Math.Max(92 + Math.Max(hs.Width, bs.Width) + 28, 400);
        int y = Math.Max(28 + hs.Height + 4 + bs.Height, 76) + 20;
        Panel track = new Panel();
        track.BackColor = Color.FromArgb(234, 236, 240);
        track.Location = new Point(28, y);
        track.Size = new Size(width - 56, 6);
        Panel bar = new Panel();
        bar.BackColor = Color.FromArgb(15, 118, 110);    // teal #0F766E, as in the app
        bar.Size = new Size(track.Width / 3, 6);
        bar.Location = new Point(-bar.Width, 0);
        track.Controls.Add(bar);
        f.Controls.Add(track);
        f.ClientSize = new Size(width, y + 6 + 28);

        System.Windows.Forms.Timer move = new System.Windows.Forms.Timer();
        move.Interval = 15;
        move.Tick += delegate
        {
            int x = bar.Left + Math.Max(2, track.Width / 90);
            bar.Left = x > track.Width ? -bar.Width : x;
        };
        f.Shown += delegate { move.Start(); };
        f.FormClosed += delegate { move.Stop(); move.Dispose(); };
        f.Paint += delegate(object s, PaintEventArgs e)
        {
            using (Pen line = new Pen(Color.FromArgb(208, 213, 221)))
            {
                e.Graphics.DrawRectangle(line, 0, 0, f.ClientSize.Width - 1, f.ClientSize.Height - 1);
            }
        };
        return f;
    }

    // Shows the "starting" window until the app's window is on screen, then brings that window to
    // the front, or until the app has ended (its own messages follow).
    private static void ShowStarting(Process p)
    {
        try { AllowSetForegroundWindow(p.Id); } catch (Exception) { }
        using (Form f = MakeStarting())
        {
            System.Windows.Forms.Timer watch = new System.Windows.Forms.Timer();
            watch.Interval = 100;
            IntPtr shown = IntPtr.Zero;
            int wait = 0;
            watch.Tick += delegate
            {
                try
                {
                    if (p.HasExited) { f.Close(); return; }
                    if (shown == IntPtr.Zero)
                    {
                        p.Refresh();
                        shown = p.MainWindowHandle;
                        return;
                    }
                    // a moment for the app's window to draw its first page
                    if (++wait < 4) { return; }
                    SetForegroundWindow(shown);
                    f.Close();
                }
                catch (Exception) { f.Close(); }
            };
            f.Shown += delegate { watch.Start(); };
            f.FormClosed += delegate { watch.Stop(); };
            Application.Run(f);
            watch.Dispose();
        }
    }

    // --preview reminder|permission|missing|starting <png>: a picture of one message, for development.
    private static int Preview(string which, string png)
    {
        Form f;
        if (which == "starting") { f = MakeStarting(); }
        else if (which == "reminder") { f = MakeDialog("Time to check your computer", ReminderText(31), "Check now", "Not now", true); }
        else if (which == "permission") { f = MakeDialog("Permission needed", "Guard & Guide needs your permission to check and update this computer.\n\nWhen Windows asks, choose Yes. Nothing is changed until you press a button.", "Try again", "Close", false); }
        else { f = MakeDialog("Some of the app's files are missing, so it cannot start.", "Install Guard & Guide again, then open it from the Start menu.", "OK", null, false); }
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
