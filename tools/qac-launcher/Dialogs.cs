// Guard & Guide: what its two Windows programs share, "Guard and Guide.exe" (QacLauncher.cs) and
// the installer (tools\qac-installer\Installer.cs): plain messages with one or two buttons, the
// question for administrator permission, the "starting" window that shows while PowerShell loads, and
// bringing a window that is open already to the front. Each program's build.ps1 compiles it in.
using System;
using System.ComponentModel;
using System.Diagnostics;
using System.Drawing;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.AccessControl;
using System.Security.Principal;
using System.Threading;
using System.Windows.Forms;

internal static class Dialogs
{
    internal const string Title = "Guard & Guide";

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern IntPtr FindWindow(string cls, string title);
    [DllImport("user32.dll")]
    private static extern bool ShowWindow(IntPtr h, int cmd);
    [DllImport("user32.dll")]
    private static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")]
    private static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")]
    private static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int t, int flags);
    [DllImport("user32.dll")]
    private static extern bool AllowSetForegroundWindow(int pid);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern int PrivateExtractIcons(string file, int index, int cx, int cy, IntPtr[] icons, int[] ids, int count, int flags);

    // ---------------------------------------------------------------- a window that is open already --

    internal static bool IsOpen(string title) { return FindWindow(null, title) != IntPtr.Zero; }

    internal static bool AlreadyRunning(string mutexName)
    {
        try { using (Mutex m = Mutex.OpenExisting(mutexName, MutexRights.Synchronize)) { return true; } }
        catch (WaitHandleCannotBeOpenedException) { return false; }
        catch (UnauthorizedAccessException) { return true; }
        catch (Exception) { return false; }
    }

    private static void BringForward(IntPtr h)
    {
        if (IsIconic(h)) { ShowWindow(h, 9); }   // 9: as it was before it was minimized
        SetForegroundWindow(h);
    }

    // Brings the window with this title to the front; false when there is none. Windows does not let
    // this program restore a minimized window of one with administrator rights: then it says where it is.
    internal static bool Focus(string title)
    {
        IntPtr h = FindWindow(null, title);
        if (h == IntPtr.Zero) { return false; }
        BringForward(h);
        if (IsIconic(h)) { Say(title + " is already open.", "Click its icon on the taskbar."); }
        return true;
    }

    // The copy that has them can, and it waits until the app closes: a second copy sets this event
    // (any program of the person signed in may), and the first one brings the app's window forward.
    private static RegisteredWaitHandle listening;   // kept, or .NET would end the wait
    internal static void ShowWhenAsked(string eventName, int processId)
    {
        try
        {
            EventWaitHandleSecurity who = new EventWaitHandleSecurity();
            who.AddAccessRule(new EventWaitHandleAccessRule(new SecurityIdentifier(WellKnownSidType.InteractiveSid, null), EventWaitHandleRights.Modify, AccessControlType.Allow));
            bool created;
            EventWaitHandle asked = new EventWaitHandle(false, EventResetMode.AutoReset, eventName, out created, who);
            listening = ThreadPool.RegisterWaitForSingleObject(asked, delegate
            {
                try { using (Process p = Process.GetProcessById(processId)) { if (p.MainWindowHandle != IntPtr.Zero) { BringForward(p.MainWindowHandle); } } }
                catch (Exception) { }
            }, null, -1, false);
        }
        catch (Exception) { }   // the app opens all the same
    }

    internal static void AskToShow(string eventName, string title)
    {
        try
        {
            using (EventWaitHandle ask = EventWaitHandle.OpenExisting(eventName, EventWaitHandleRights.Modify))
            {
                AllowSetForegroundWindow(-1);   // -1: any program, once
                ask.Set();
            }
        }
        catch (Exception) { Focus(title); }
    }

    // ---------------------------------------------------------------- permission --

    internal static string PermissionText(string why)
    {
        return why + "\n\nWhen Windows asks, check that it says Guard & Guide, then choose Yes. If it shows another name, choose No. Nothing is changed until you press a button.";
    }

    // Starts this program again as administrator, for which Windows asks the person. After a No it says
    // why it asks, once, and offers to ask again; a second No ends it without a word. While one copy
    // asks, another one only brings its message forward, so nobody is asked twice.
    // 0: started (or asking already), 1: it could not be started (and said so), 2: the person said No.
    internal static int StartAsAdmin(string self, string arguments, string mutexName, Func<bool> running, string why, string failed)
    {
        bool first;
        using (Mutex asking = new Mutex(true, mutexName, out first))
        {
            if (!first) { Focus(Title); return 0; }
            for (bool refused = false; ; refused = true)
            {
                try
                {
                    ProcessStartInfo up = new ProcessStartInfo(self, arguments);
                    up.UseShellExecute = true;
                    up.Verb = "runas";
                    up.WorkingDirectory = Environment.SystemDirectory;
                    Process.Start(up);
                    // until a third copy would see that one
                    for (int i = 0; i < 50 && !running(); i++) { Thread.Sleep(100); }
                    return 0;
                }
                catch (Win32Exception ex)
                {
                    if (ex.NativeErrorCode != 1223)   // 1223: the person said No
                    {
                        Say(failed, "Restart the computer, then try again.");
                        return 1;
                    }
                    if (refused || !Ask("Permission needed", PermissionText(why), "Try again", "Close", false)) { return 2; }
                }
            }
        }
    }

    // ---------------------------------------------------------------- messages --

    internal static void Say(string heading, string text)
    {
        Ask(heading, text, "OK", null, false);
    }

    // True when the first button was pressed.
    internal static bool Ask(string heading, string text, string yes, string no, bool corner)
    {
        using (Form f = MakeDialog(heading, text, yes, no, corner))
        {
            return f.ShowDialog() == DialogResult.OK;
        }
    }

    // The sizes here are for a screen at 100%: at 150% everything is drawn half as large again.
    private static float scale = ScreenScale();
    private static float ScreenScale() { using (Graphics g = Graphics.FromHwnd(IntPtr.Zero)) { return g.DpiX / 96f; } }
    private static int Px(int n) { return (int)Math.Round(n * scale); }
    private static Font MakeFont(string name, float points) { return new Font(name, points * scale * 96f / 72f, GraphicsUnit.Pixel); }

    private static Form MakeForm(string title)
    {
        Form f = new Form();
        f.Text = title;
        f.ShowInTaskbar = true;
        f.BackColor = Color.White;
        f.AutoScaleMode = AutoScaleMode.None;
        f.StartPosition = FormStartPosition.CenterScreen;
        // Above the other windows as it appears, and no longer: Windows opens it behind them when the
        // person has clicked elsewhere since this program started.
        f.TopMost = true;
        f.Shown += delegate { f.TopMost = false; };
        try { f.Icon = Icon.ExtractAssociatedIcon(Assembly.GetExecutingAssembly().Location); } catch (Exception) { }
        return f;
    }

    private static Label AddLabel(Form f, string text, Font font, Color color, int left, int top)
    {
        Label l = new Label();
        l.UseMnemonic = false;
        l.Text = text;
        l.Font = font;
        l.ForeColor = color;
        l.AutoSize = true;
        l.MaximumSize = new Size(Px(340), 0);
        l.Location = new Point(left, top);
        f.Controls.Add(l);
        l.Size = l.PreferredSize;
        return l;
    }

    // The logo, and beside it a heading and some words. Returns their right and bottom edges.
    private static Point AddWords(Form f, int margin, int gap, string heading, string text)
    {
        PictureBox pic = new PictureBox();
        pic.SizeMode = PictureBoxSizeMode.Zoom;
        pic.Bounds = new Rectangle(Px(margin), Px(margin), Px(48), Px(48));
        IntPtr[] icon = new IntPtr[1];
        try { if (PrivateExtractIcons(Assembly.GetExecutingAssembly().Location, 0, pic.Width, pic.Height, icon, new int[1], 1, 0) == 1) { pic.Image = Icon.FromHandle(icon[0]).ToBitmap(); } }
        catch (Exception) { }
        f.Controls.Add(pic);
        Label head = AddLabel(f, heading, MakeFont("Segoe UI Semibold", 13f), Color.FromArgb(16, 24, 40), Px(margin + 64), Px(margin));
        Label body = AddLabel(f, text, MakeFont("Segoe UI", 10f), Color.FromArgb(71, 84, 103), head.Left, head.Bottom + Px(gap));
        return new Point(Math.Max(head.Right, body.Right), Math.Max(body.Bottom, pic.Bottom));
    }

    // A small plain window: the app's logo, a heading, some words, and one or two buttons.
    // Corner: bottom right of the screen, like a notice.
    internal static Form MakeDialog(string heading, string text, string yes, string no, bool corner)
    {
        Form f = MakeForm(Title);
        f.FormBorderStyle = FormBorderStyle.FixedDialog;
        f.MaximizeBox = false;
        f.MinimizeBox = false;
        int y = AddWords(f, 24, 10, heading, text).Y + Px(24);
        int right = Px(88 + 340);
        Button b1 = MakeButton(yes, true);
        b1.Location = new Point(right - b1.Width, y);
        b1.DialogResult = DialogResult.OK;
        f.Controls.Add(b1);
        f.AcceptButton = b1;
        if (no != null)
        {
            Button b2 = MakeButton(no, false);
            b2.Location = new Point(b1.Left - Px(10) - b2.Width, y);
            b2.DialogResult = DialogResult.Cancel;
            f.Controls.Add(b2);
            f.CancelButton = b2;
        }
        f.ClientSize = new Size(right + Px(24), y + b1.Height + Px(24));
        if (corner)
        {
            f.StartPosition = FormStartPosition.Manual;
            Rectangle wa = Screen.PrimaryScreen.WorkingArea;
            f.Location = new Point(wa.Right - f.Width - Px(16), wa.Bottom - f.Height - Px(16));
        }
        return f;
    }

    private static Button MakeButton(string text, bool primary)
    {
        Button b = new Button();
        b.Text = text;
        b.FlatStyle = FlatStyle.Flat;
        b.Font = MakeFont("Segoe UI Semibold", 10f);
        b.Size = new Size(Math.Max(Px(104), TextRenderer.MeasureText(text, b.Font).Width + Px(44)), Px(38));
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

    // ---------------------------------------------------------------- starting --

    // The "starting" window: the app's logo and name, "Starting", and a moving teal bar.
    internal static Form MakeStarting(string title)
    {
        Form f = MakeForm(title);
        f.FormBorderStyle = FormBorderStyle.None;
        Point end = AddWords(f, 28, 4, Title, "Starting. This takes a few seconds.");
        Panel track = new Panel();
        track.BackColor = Color.FromArgb(234, 236, 240);
        track.Location = new Point(Px(28), end.Y + Px(20));
        track.Size = new Size(Math.Max(end.X + Px(28), Px(400)) - Px(56), Px(6));
        Panel bar = new Panel();
        bar.BackColor = Color.FromArgb(15, 118, 110);    // teal #0F766E, as in the app
        bar.Size = new Size(track.Width / 3, track.Height);
        bar.Location = new Point(-bar.Width, 0);
        track.Controls.Add(bar);
        f.Controls.Add(track);
        f.ClientSize = new Size(track.Right + Px(28), track.Bottom + Px(28));

        System.Windows.Forms.Timer move = new System.Windows.Forms.Timer();
        move.Interval = 15;
        move.Tick += delegate
        {
            int x = bar.Left + Math.Max(2, track.Width / 90);
            bar.Left = x > track.Width ? -bar.Width : x;
        };
        f.Shown += delegate { move.Start(); };
        f.FormClosed += delegate { move.Dispose(); };
        f.Paint += delegate(object s, PaintEventArgs e)
        {
            using (Pen line = new Pen(Color.FromArgb(208, 213, 221)))
            {
                e.Graphics.DrawRectangle(line, 0, 0, f.ClientSize.Width - 1, f.ClientSize.Height - 1);
            }
        };
        return f;
    }

    private static int patience = 600;   // in tenths of a second

    // Shows the "starting" window until the first window of p is on screen, then brings that one to
    // the front, or until p has ended (the caller says why). When there is nothing after a minute it
    // asks whether to go on waiting. False: the person chose Close, and p was stopped.
    internal static bool ShowStarting(Form f, Process p, string name)
    {
        bool go = true;
        int waited = 0, drawn = 0;
        IntPtr shown = IntPtr.Zero;
        try { AllowSetForegroundWindow(p.Id); } catch (Exception) { }
        using (System.Windows.Forms.Timer watch = new System.Windows.Forms.Timer())
        {
            watch.Interval = 100;
            watch.Tick += delegate
            {
                try
                {
                    if (p.HasExited) { f.Close(); return; }
                    if (shown == IntPtr.Zero) { p.Refresh(); shown = p.MainWindowHandle; }
                    if (shown != IntPtr.Zero)
                    {
                        // a moment for that window to draw its first page
                        if (++drawn < 5) { return; }
                        // On top as it appears too (-1), and no longer (-2), also when Windows does not
                        // let it have the keyboard. 0x4013: not moved, sized, activated or waited for.
                        SetWindowPos(shown, new IntPtr(-1), 0, 0, 0, 0, 0x4013);
                        SetWindowPos(shown, new IntPtr(-2), 0, 0, 0, 0, 0x4013);
                        SetForegroundWindow(shown);
                        f.Close();
                        return;
                    }
                    if (++waited < patience) { return; }
                    waited = 0;
                    watch.Stop();
                    f.Hide();
                    if (Ask(name + " is taking longer than usual to open.", "This computer may be busy. If it is a work or school computer, it may not allow this program to run.", "Keep waiting", "Close", false))
                    {
                        f.Show();
                        watch.Start();
                        return;
                    }
                    p.Refresh();
                    if (!p.HasExited && p.MainWindowHandle == IntPtr.Zero) { go = false; p.Kill(); p.WaitForExit(5000); }
                    f.Close();
                }
                catch (Exception) { f.Close(); }
            };
            watch.Start();
            if (!f.IsDisposed) { Application.Run(f); }
        }
        return go;
    }
}
