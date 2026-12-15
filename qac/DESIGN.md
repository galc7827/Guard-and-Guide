# QAC Computer Updater (Windows) and QAC Mac Updater: design

The check-up kit, made into an app installed on each person's own computer. One window holds
everything: how the computer is doing, checking it, updating it, the report, and past checks.
Built for people who are not technical: plain words, one obvious next step, nothing scary.

Names, exactly: **QAC Computer Updater** (Windows), **QAC Mac Updater** (Mac). Version 1.0.0.

## Decisions (made with the owner)

- Installed from the USB stick during a visit (no downloads, so no unsigned-app warnings).
- A monthly reminder to check the computer.
- Nothing leaves the computer. No sending, no telemetry. "Save report" writes a file they can
  send themselves.
- Windows 11 upgrade on any PC, as the kit does it (labelled "not officially supported on this
  PC, but it will be installed" when unsupported, asks twice). The Windows 11 files are copied
  from the stick at install time, only on a Windows 10 PC, only when asked.
- Windows 10 and 11 only (64-bit). Mac: same macOS range as the kit.

## The one window

Left: a narrow navigation rail with the app's name and icon: **Overview**, **Updates**,
**History**, **Settings**. Right: the page.

- **Overview** (start page): big status (score ring and grade, one-line plain headline, "Last
  checked 3 days ago"), what needs attention (each with what to do, plain), two buttons:
  **Check my computer** and **Update now**. Below: the full report for the latest check.
  First run (no check yet): a welcome and **Check my computer**.
- **Checking** (while a check runs): progress steps and an overall bar, as the kit's check-up
  window shows them. About a minute. Ends back on Overview, report updated.
- **Updates**: the kit's update screens (choose, confirm, work, done), unchanged in behaviour:
  programs Update/Remove/Keep/Ignore, Windows/macOS updates, Office, drivers, Windows 11,
  restore point, skip menu, "Close it for me", stages and time. When the updates finish, the app
  checks the computer again by itself ("Checking your computer again") and Overview then shows
  what changed (before and after).
- **History**: past checks and update runs, newest first; open any one to see its report and what
  changed since the one before.
- **Settings**: monthly reminder on/off (and day), "Save report" (HTML file to Documents through
  a save dialog), About (version), how to uninstall.

Look: the kit's look (same colours, fonts, cards, icons; `collect/WindowParts.ps1`). Window about
1100x760, resizable.

## Architecture: fully native, no web pages

The owner wants real native apps: no web pages, no browser components, no downloads. The kit
keeps working exactly as before.

| Part | Windows | Mac |
|---|---|---|
| App | WPF window from PowerShell (`qac/windows/`), started by `QAC Computer Updater.exe` (C#, no console, asks for admin) | native AppKit app (Swift, or Objective-C if Swift cannot reach macOS 10.13), built on the owner's Mac with Xcode, universal (arm64 + x86_64), shipped prebuilt: `qac/mac/bin/QAC Mac Updater.app` |
| Overview, report, History, Checking, Settings | native WPF pages | native AppKit views |
| Updates | the kit's WPF update UI (`collect/UpdateWindow.ps1`), embedded in the window | native AppKit views driving `collect/update-mac.sh` through the STATE files `collect/mac-update/window.js` uses |
| Check | `collect/Assess-Windows.ps1` | `collect/assess-mac.sh` |
| Score and report content | `qac/windows/QacEngine.ps1` (`Get-QacReportModel`): a PowerShell port of the kit's scoring, proven identical by tests | the kit's `app/engine.js` `reportModel()` run inside the app by Apple's built-in JavaScriptCore framework (no browser, nothing visible) |

### The report model (one shape, drawn natively on both)

`app/engine.js` gets `reportModel(checks, updates, opts)` (additive; the kit's report does not
change): everything the report shows, as plain data, in personal wording ("your computer"; no
owner, nickname, visit, technician steps, email text). `Get-QacReportModel` in PowerShell returns
the identical structure; `test/qac-model.test.js` compares them on every sample. Rules come from
`app/kb.js`, exported to `qac/shared/kb.json` by `tools/export-kb.js` (a test checks it is current).

```
{ score, grade, headline, condition: 'good'|'fair'|'poor',
  heldDownBy: [text], lastChecked: ISO, computer: {name, model, os},
  attention: [ {status: 'fail'|'warn', title, explain, action} ],          // most important first
  sections: [ {key, title, items: [ {status: 'pass'|'warn'|'fail'|'info', title, detail, action} ]} ],
  changes: null | { from: ISO, scoreBefore, scoreAfter, fixed: [title], newProblems: [title], updated: [text] },
  history: [ {kind: 'check'|'update', at: ISO, score?, grade?, summary} ] }   // newest first
```

Exact field contents follow what `app/render.js` shows today; qac-model documents the final
shape in `qac/shared/MODEL.md`.

### Data

- Windows: `C:\ProgramData\QAC Computer Updater\` (installer sets the folder's permissions to
  Administrators and SYSTEM full control, Users read only). Inside: `checks\<yyyy-MM-dd HHmmss>\scan.json`,
  `update.json` (the kit's format: `{version:1, runs:[...]}`), `settings.json`.
- Mac: `~/Library/Application Support/QAC Mac Updater/` with the same layout.
- Every path can be overridden for tests: `QAC_DATA_DIR` (both), `QAC_INSTALL_DIR`
  (Windows install folder), `QAC_APPS_DIR` (Mac, instead of /Applications),
  `QAC_AGENTS_DIR` (Mac, instead of ~/Library/LaunchAgents), `QAC_TASK_PREFIX` (Windows,
  scheduled-task name prefix for tests).

### Installed layout

- Windows: `C:\Program Files\QAC Computer Updater\` (admin-only writes, which matters because
  the app runs elevated): `QAC Computer Updater.exe`, `collect\` (the kit's scripts it
  uses, `collect\update\` included), `qac\`, `qac.ico`, optional
  `Windows 11\` (the unpacked files; the kit's Windows 11 code finds them there). Start menu
  shortcut "QAC Computer Updater" (with the app's AppUserModelID `QAC.ComputerUpdater`, so
  notifications and the taskbar show the app), Apps & features entry with an uninstaller.
- Mac: `/Applications/QAC Mac Updater.app` (prebuilt; the kit's scripts it uses inside
  `Contents/Resources/`), LaunchAgent `com.qac.macupdater.reminder.plist`.

### Reminder

- Windows: scheduled task `QAC Computer Updater reminder`, monthly on the chosen day at 10:00
  (run if missed), for any signed-in user, not elevated: runs
  `"...\QAC Computer Updater.exe" --reminder`. Mac: the LaunchAgent runs the app with
  `--reminder` monthly (`StartCalendarInterval` Day, Hour 10).
- `--reminder`: if the last check is under 25 days old, exit silently. Otherwise show a small,
  friendly notice "Time for your monthly computer check-up" with **Check now** and **Not now**.
  Check now opens the app (on Windows through the exe, which asks for admin).

### Windows host details

- `QAC Computer Updater.exe`: C#, built with the .NET Framework 4 `csc` like
  `tools/launcher/` (same build-and-hash test pattern), its own icon `qac.ico`, manifest asInvoker,
  relaunches itself elevated; if the person says No, it explains plainly that checking and
  updating need permission and offers to try again.
- Because the window runs elevated: nothing it runs or loads is read from a folder users can
  write to; links open with `explorer.exe` so the browser is not elevated.
- No console window ever, taskbar identity `QAC.ComputerUpdater` and the app's icon.

### Mac host details

- Built on the owner's Mac from `qac/mac/` source by `qac/mac/build-app.sh`, ad-hoc signed
  (`codesign -s -`), committed prebuilt with a source-hash test (as the Windows exe is). Must
  run on macOS 10.13 (2011-2012 Macs) through the newest, Intel and Apple Silicon; check the
  binary's minimum version with `vtool`/`otool`.
- Runs as the person; admin steps ask through the Mac's own password prompt, as the kit does.
- `update-mac.sh` and `assess-mac.sh` run without opening their own windows.

## Rules for everyone working on this

- Change the kit's files only where the file ownership below says so, and only additively: the
  kit must work exactly as before (its tests keep passing).
- Plain words for non-technical people everywhere. No console windows, no Terminal.
- Windows scripts pure ASCII. Mac scripts plain ASCII, LF, no tabs. Keep each file's line endings.
- Collector privacy rules stand: never read history, cookies, saved passwords, autofill,
  bookmarks, sessions or Wi-Fi passwords.
- Never install anything into this PC's real Program Files, ProgramData, Start menu or Task
  Scheduler, or the Mac's real /Applications or LaunchAgents, while testing: use the override
  variables. Real installs only in the lab VM (`C:\Dev\VM-TestBench\bin\vmtb`, snapshot first,
  never type a password).
- Samples use "Pat Smith" / "Pat's laptop" / "Pat's MacBook Air", never a real name.

## Who owns which files (five sessions share this folder on branch `qac-apps`)

Nobody commits or switches branch; the coordinating session commits at the end. Touch only
your own files; if you need a change in someone else's, message the coordinating session.

| Session | Owns |
|---|---|
| qac-model | `app/engine.js` (additive `reportModel`), `app/kb.js` (additive `qacActions`), `qac/shared/**`, `qac/windows/QacEngine.ps1`, `tools/export-kb.js`, `test/qac-model.test.js` |
| qac-win-window | `qac/windows/**` (except QacEngine.ps1), `tools/qac-launcher/**`, `collect/Assess-Windows.ps1` (additive), `test/qac-windows.test.js` |
| qac-win-updates | `collect/UpdateWindow.ps1`, `collect/Update-Windows.ps1`, `collect/UpdateCore.ps1`, `test/update.test.js` |
| qac-mac | `qac/mac/**` (source, build script, prebuilt app in `qac/mac/bin/`), `collect/assess-mac.sh`, `collect/update-mac.sh`, `collect/mac-update/**`, `test/qac-mac.test.js`, `test/update-mac.test.js`, `test/start-mac.test.js` |
| qac-install | `qac/install/**`, `qac/brand/**`, `tools/qac-installer/**`, `tools/qac-build/**`, `test/qac-install.test.js` |
| coordinator | `qac/DESIGN.md`, `README.md`, `package.json`, `.gitignore`, `.gitattributes`, `.github/**` |

### Contract between qac-win-window and qac-win-updates

`collect/Update-Windows.ps1` gets an embedded mode. The QAC window calls it in its own process
and its own WPF thread:

```powershell
. 'C:\...\collect\Update-Windows.ps1' -EmbedIn $contentControl -Owner $window `
    -Visit $dataDir -KitRoot $installDir -OnFinished { param($result) ... } -OnBusy { param([bool]$busy) ... }
```

It returns at once. It puts the whole update UI (choose, confirm, work, done) into
`$contentControl` (a `Windows.Controls.ContentControl`), shows "Looking for updates" while it
gathers (never freezing the window), uses `$window` as the owner of its dialogs, calls `-OnBusy`
when work starts and ends (the QAC window then refuses to close, as the kit's update window
does), and calls `-OnFinished` with `@{ run = <the run object>; restart = [bool] }` when the
done screen's main button is pressed (the QAC window then re-checks the computer). update.json
is `$Visit\update.json`; programs ignored in earlier runs in that same file are preselected as
Ignore. Without `-EmbedIn` everything is as before.

### Contract between qac-install and the two windows

- Icons: `qac/brand/qac.ico` (Windows, 16-256 px), `qac/brand/QAC.icns` (Mac),
  `qac/brand/qac-256.png`. Until they exist, use the kit's icons.
- Built Windows app: `qac/windows/bin/QAC Computer Updater.exe` (built by
  `tools/qac-launcher/build.ps1`, owned by qac-win-window).
- The installers copy: Windows `QAC Computer Updater.exe`, `qac.ico`, `collect\`
  (Assess-Windows.ps1, WindowParts.ps1, Update-Windows.ps1, UpdateCore.ps1, UpdateWindow.ps1,
  `update\`), `qac\shared\kb.json`, `qac\windows\` (without `bin`). Mac: the prebuilt
  `qac/mac/bin/QAC Mac Updater.app`, which already holds what it needs (`app/engine.js`,
  `app/kb.js`, `collect/assess-mac.sh`, `collect/update-mac.sh`, `collect/mac-update/`) in
  `Contents/Resources/`.
- The windows start with: Windows `QAC Computer Updater.exe [--reminder]`; Mac
  `open -a "QAC Mac Updater" [--args --reminder]`.

## Security review (2026-12-15): what was fixed, what is logged

An independent review of the first version found one high issue (the installer trusted a
`C:\ProgramData\QAC Computer Updater` folder a standard user could create first) and four medium
ones (the launcher's development fallback could reach `C:\`; the installed uninstaller could run
the installer on its own folder; the uninstaller ran elevated from the user's temp folder; test
overrides and `SystemRoot`/`ProgramFiles` from the environment were honoured when elevated). All
are fixed, with tests. A second, focused review of those fixes found the data-folder set-up could
still be raced and some folders still came from environment variables when elevated; those are
fixed too (the installer never adopts a folder it did not make or trust, and the launcher and
installer start PowerShell with a clean environment when elevated). Logged, not fixed (low risk):

- The Save report dialog runs elevated (with a separate admin account it opens that account's
  Documents and works as a file browser with admin rights). The person already has those rights.
- Mac: the app's test hooks (environment variables) stay in the shipped app; they only affect the
  same user, who can already do anything they allow.
