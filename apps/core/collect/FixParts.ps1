# Guard & Guide: what the buttons in the report need to know about browsers. Dot-sourced by the app's
# window (QacFix.ps1) and by the two scripts that do the work (Fix-Windows.ps1 and Fix-Browser.ps1).
# Only defines things. Pure ASCII.

# The browsers the check reads: what people call them, their folder in the person's AppData\Local, their
# program, and the start of the address of an extension's own page.
$FixBrowsers = @{
    'Google Chrome'   = @{ short = 'Chrome'; dir = 'Google\Chrome\User Data'; exe = 'chrome.exe'; page = 'chrome://extensions/?id=' }
    'Microsoft Edge'  = @{ short = 'Edge'; dir = 'Microsoft\Edge\User Data'; exe = 'msedge.exe'; page = 'edge://extensions/?id=' }
    'Brave'           = @{ short = 'Brave'; dir = 'BraveSoftware\Brave-Browser\User Data'; exe = 'brave.exe'; page = 'brave://extensions/?id=' }
    'Mozilla Firefox' = @{ short = 'Firefox'; dir = ''; exe = 'firefox.exe'; page = '' }
}

# A browser's folder for one profile, as Chrome names them; anything else is not looked at.
$FixProfileName = '^(Default|Profile \d{1,6})$'
$FixExtensionId = '^[a-z]{32}$'

# What is asked of Windows directly, and the change in a browser's settings file. Compiled when it is first needed.
function Initialize-FixNative {
    if ('QacFix.Windows' -as [type]) { return }
    Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
namespace QacFix {
public static class Windows {
    delegate bool Each(IntPtr h, IntPtr p);
    [DllImport("user32.dll")] static extern bool EnumWindows(Each each, IntPtr p);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowTextW(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern int GetWindowThreadProcessId(IntPtr h, out int pid);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr FindWindowExW(IntPtr parent, IntPtr after, string cls, string title);
    [DllImport("user32.dll")] static extern IntPtr SendMessageTimeoutW(IntPtr h, uint msg, IntPtr w, IntPtr l, uint flags, uint ms, out IntPtr result);
    [DllImport("user32.dll")] static extern bool PostMessageW(IntPtr h, uint msg, IntPtr w, IntPtr l);

    // The program that has this data folder open, or 0: every browser made from Chromium has a hidden
    // window with the folder as its name.
    public static int Owner(string dataDir) {
        IntPtr h = FindWindowExW(new IntPtr(-3), IntPtr.Zero, "Chrome_MessageWindow", dataDir);
        int pid = 0;
        if (h != IntPtr.Zero) GetWindowThreadProcessId(h, out pid);
        return pid;
    }

    // Its windows that a person can see (also when they are minimized), the front one first.
    public static IntPtr[] Of(int pid) {
        List<IntPtr> found = new List<IntPtr>();
        if (pid == 0) return found.ToArray();
        EnumWindows(delegate(IntPtr h, IntPtr p) {
            int owner;
            GetWindowThreadProcessId(h, out owner);
            if (owner == pid && IsWindowVisible(h)) {
                StringBuilder s = new StringBuilder(64);
                GetClassNameW(h, s, 64);
                if (s.ToString() == "Chrome_WidgetWin_1") found.Add(h);
            }
            return true;
        }, IntPtr.Zero);
        return found.ToArray();
    }

    public static string Title(IntPtr h) {
        StringBuilder s = new StringBuilder(500);
        GetWindowTextW(h, s, 500);
        return s.ToString();
    }

    // What Windows says to a program before a restart: a browser saves its tabs and ends at once, with
    // all its windows (closed one after another, only the last one would come back).
    public static void EndSession(IntPtr h) {
        IntPtr r;
        SendMessageTimeoutW(h, 0x11, IntPtr.Zero, new IntPtr(1), 2, 5000, out r);
        SendMessageTimeoutW(h, 0x16, new IntPtr(1), new IntPtr(1), 2, 10000, out r);
    }

    public static void PressEnter(IntPtr h) {
        PostMessageW(h, 0x100, new IntPtr(13), new IntPtr(0x1C0001));
        PostMessageW(h, 0x101, new IntPtr(13), new IntPtr(unchecked((int)0xC01C0001)));
    }
}

// A browser's settings (one JSON text). Only the number that says "allowed" (1) becomes "blocked" (2), for the
// websites named, where the websites that may show notifications are kept. Nothing else is written anew.
public class Settings {
    static readonly string[] Way = { "profile", "content_settings", "exceptions", "notifications" };
    const int Elsewhere = -1, Website = 5;
    readonly string t;
    readonly HashSet<string> want;
    readonly List<int> at = new List<int>();
    int i;

    Settings(string text, string[] hosts) { t = text; want = new HashSet<string>(hosts, StringComparer.Ordinal); }

    // The text with those websites blocked, and how many entries changed. Throws when it is not whole JSON.
    public static string Block(string text, string[] hosts, out int changed) {
        Settings s = new Settings(text, hosts);
        s.Space();
        if (s.Next() != '{') throw new FormatException("No settings");
        s.Value(0, 0);
        s.Space();
        if (s.i != text.Length) throw new FormatException("More after the end");
        StringBuilder b = new StringBuilder(text);
        foreach (int k in s.at) b[k] = '2';
        changed = s.at.Count;
        return b.ToString();
    }

    public static int Differences(byte[] a, byte[] b) {
        if (a.Length != b.Length) return -1;
        int n = 0;
        for (int k = 0; k < a.Length; k++) if (a[k] != b[k]) n++;
        return n;
    }

    // The website of an entry such as "https://news.example:443,*" (as Get-NotifHost in Assess-Windows.ps1), or null.
    public static string HostOf(string key) {
        int c = key.IndexOf(',');
        if (c >= 0) key = key.Substring(0, c);
        key = Regex.Replace(key, @"^[A-Za-z][A-Za-z0-9+.\-]*://", "");
        key = Regex.Replace(key, @"^\[\*\.\]", "");
        key = Regex.Replace(key, @"^\*\.", "");
        key = Regex.Replace(key, @"[/?#].*$", "");
        key = Regex.Replace(key, @":\d+$", "");
        key = key.Trim().ToLowerInvariant();
        if (key.Length == 0 || key.Length > 253 || !Regex.IsMatch(key, @"^[^\s:/\\*,\[\]@]+$")) return null;
        return key;
    }

    char Next() { if (i >= t.Length) throw new FormatException("It ends too soon"); return t[i]; }
    void Space() { while (i < t.Length && (t[i] == ' ' || t[i] == '\t' || t[i] == '\r' || t[i] == '\n')) i++; }

    // step: how far along the way to the notifications this value is.
    void Value(int depth, int step) {
        if (depth > 200) throw new FormatException("Too deep");
        Space();
        char c = Next();
        if (c == '"') { Text(); return; }
        if (c == '{' || c == '[') {
            bool named = c == '{';
            char end = named ? '}' : ']';
            i++; Space();
            if (Next() == end) { i++; return; }
            while (true) {
                int inside = Elsewhere;
                bool setting = false;
                if (named) {
                    Space();
                    string key = Text();
                    Space();
                    if (Next() != ':') throw new FormatException("No value");
                    i++; Space();
                    if (step == Website) setting = key == "setting";
                    else if (step == Way.Length) { string host = HostOf(key); if (host != null && want.Contains(host)) inside = Website; }
                    else if (step >= 0 && key == Way[step]) inside = step + 1;
                }
                int from = i;
                Value(depth + 1, inside);
                if (setting && i - from == 1 && t[from] == '1') at.Add(from);
                Space();
                c = Next(); i++;
                if (c == end) return;
                if (c != ',') throw new FormatException("No comma");
            }
        }
        int start = i;
        while (i < t.Length && ",]}: \t\r\n\"{[".IndexOf(t[i]) < 0) i++;
        string word = t.Substring(start, i - start);
        if (word != "true" && word != "false" && word != "null" && !Regex.IsMatch(word, @"^-?\d+(\.\d+)?([eE][+\-]?\d+)?$")) throw new FormatException("Not a value");
    }

    string Text() {
        if (Next() != '"') throw new FormatException("No name");
        i++;
        int from = i;
        while (Next() != '"' && t[i] != '\\') i++;
        if (t[i] == '"') { i++; return t.Substring(from, i - 1 - from); }
        StringBuilder s = new StringBuilder(t.Substring(from, i - from));
        while (Next() != '"') {
            char c = t[i++];
            if (c != '\\') { s.Append(c); continue; }
            c = Next(); i++;
            if (c == 'u') {
                if (i + 4 > t.Length) throw new FormatException("It ends too soon");
                s.Append((char)int.Parse(t.Substring(i, 4), NumberStyles.AllowHexSpecifier, CultureInfo.InvariantCulture)); i += 4;
            }
            else { int k = "\"\\/bfnrt".IndexOf(c); if (k < 0) throw new FormatException("Not a letter"); s.Append("\"\\/\b\f\n\r\t"[k]); }
        }
        i++;
        return s.ToString();
    }
}
}
'@
}

# Starts a program as the person at the screen, with their own rights and not this program's: Explorer
# starts it, as from their Start menu.
function Start-FixByExplorer([string]$Exe, [string]$Arguments) {
    $h = 0
    $desk = (New-Object -ComObject Shell.Application).Windows().FindWindowSW(0, $null, 8, [ref]$h, 1)
    $desk.Document.Application.ShellExecute($Exe, $Arguments, '', 'open', 1)
}
