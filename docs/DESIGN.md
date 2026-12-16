# QAC Computer Guardian (Windows) and QAC Mac Guardian: design

The check-up kit, made into an app installed on each person's own computer. One window holds
everything: how the computer is doing, checking it, updating it, the report, and past checks.
Built for people who are not technical: plain words, one obvious next step, nothing scary.

Names, exactly: **QAC Computer Guardian** (Windows), **QAC Mac Guardian** (Mac). Version: the kit's, in `VERSION`.

## Decisions (made with the owner)

- Installed from the USB stick during a visit (no downloads, so no unsigned-app warnings).
- A reminder to check the computer: every day, every week or every month (the default).
- Nothing about the computer or its owner leaves it. No sending, no telemetry. Checking and
  updating reach Microsoft, Apple, winget and Homebrew the way updating by hand does. "Save report"
  writes a file they can send themselves.
- Windows 11 upgrade on any PC, as the kit does it (labelled "not officially supported on this
  PC, but it will be installed" when unsupported, asks twice). The Windows 11 files are copied
  from the stick at install time, only on a Windows 10 PC, only when asked.
- Windows 10 and 11 only (64-bit). Mac: macOS 10.12 Sierra or newer (the installer refuses older;
  the check-up kit itself runs on 10.9 or newer).

## The one window

Left: a narrow navigation rail with the app's name and icon: **Home**, **Last report** (the
Overview), **Updates**, **History**, **Settings** (the app's main job: keeping the computer up to
date), then a small
section label **TRAINING** and its pages, each its own item: **Scam safety**, **Password
strength**, **Learn about AI**. Right: the page.

- **Home** (start page): one green card (sign green, radius 16, a faint ring in its corner),
  "Check and update this computer" (Mac: "this Mac") in the sign typeface, white, and one line on
  what it does. **Start** (white, green text and the updates icon) checks the computer, then opens
  the updates; at its right, outlined in white, **See the last report** (once there is a check)
  and **Only check**. Under them, a band joins the two steps: a white circle "1", "Check my
  computer" and when it was last checked with its score; a short line; "2", "Update it" and
  whether updates were waiting, could not all be checked, or nothing was waiting at the last
  check. Below, the heading **Training** and three tiles (icon, name, one line, an arrow), each
  opening its page. Checking always comes first: Start, Update now and Updates check the computer
  first unless it was checked in the last hour; that check says "Step 1 of 2: when the check is
  done, the updates open." and ends on the updates. Stopped, it goes back to Home.
- **Last report** (the Overview): big status (score ring and grade, one-line plain headline, "Last
  checked 3 days ago"), what needs attention (each with what to do, plain), two buttons:
  **Update now** and **Check again**. Below: the full report for the latest check.
  First run (no check yet): a welcome and **Check my computer** (Mac: **Check my Mac**).
- **Checking** (while a check runs): progress steps and an overall bar, as the kit's check-up
  window shows them. Usually a few minutes. Ends on Overview with the report updated. On Windows a
  person can look at other pages meanwhile and stays there; on the Mac the sidebar waits until the
  check or update is done.
- **Updates**: the kit's update screens (choose, confirm, work, done), unchanged in behaviour:
  programs Update/Remove/Keep/Ignore, Windows/macOS updates, Office, drivers, Windows 11,
  restore point, skip menu, "Close it for me", stages and time. When the updates finish, the app
  checks the computer again by itself ("Checking your computer again") and Overview then shows
  what changed (before and after).
- **History**: past checks and update runs, newest first; open any one to see its report and what
  changed since the one before.
- **Password strength**: a password checker that teaches (meter, lock, guess-time sign, checklist,
  what makes it guessable, next step, examples, good habits). Contract and privacy rules: `apps/shared/PASSWORD.md`.
- **Scam safety**: short lessons on AI-era scams (copied voices, fake videos, perfect emails, scam
  texts and calls, fake warnings), each with a drawn picture of the scam, its warning signs, one
  question and one habit. Words: `apps/shared/lessons.json`; contract: `apps/shared/LESSONS.md`.
- **Learn about AI**: the Government of Canada's free course "AI for All: Essentials for Canadians"
  (what it covers, a button that opens it in the browser), proof that it is the government's (a
  button to its own canada.ca page, and how to tell a government website), and the free courses for
  students and teachers. Words, links and rules: `apps/shared/AI.md`.
- **Settings**: the reminder on/off, how often (every day, every week on a chosen weekday, or every
  month on a chosen day 1 to 28; always at 10:00) and the saved note saying when it shows, "Save report" (through a save dialog: a text file on Windows, a web page
  (.html) on the Mac), About (version), how to uninstall.

Look: the QAC look below (the street sign). Window about 1100x760, resizable. Motion: short, quiet animations (pages and cards fade in and rise, the score
ring sweeps, ticks pop, a light celebration only when updates succeed), all off when the system
asks for reduced motion and in pictures and tests.

## The QAC look (both apps)

QAC looks like a street sign: a green plate with
white letters, and the score as a white sign you can read from across the room. The approved
mockups are the boards "Overview", "Updates", "Done", "Nothing was updated", "History",
"Settings", "Mac" and "The QAC look" on the owner's private design canvas; this section is the
part of them that both apps must follow.

**Colours.** Sign green #0E5C3A (sidebar, primary buttons, links, focus); deep green #0A4A2E
(hover, Windows title bar, help card); paper #F4F5F1 (page background); ink #15201A (text);
secondary text #36413A, #4F5B53, #5E6A62; faint #7A857D. Cards white, border #E2E5DE, radius 16;
row dividers #EEF0EB; soft panel #FAFBF8; "What to do" box #F4F5F1, radius 10. Sidebar text
#E2ECE6, muted #C4D8CC; nav hover white at 10%; the selected item is a white pill with green
semibold text.

**Status, by colour and shape** (a 20 px dot with a white mark): good #15803D tick; needs
attention #D97706 "!"; problem #B42318 cross; update ready #1D5FB4 down arrow. Pills (background
/ text): good #E7F3EB / #166534, attention #FDF0D5 / #8A4500, problem #FBE4E1 / #9F1F14, ready
#E6EEF9 / #1D4F91, neutral #EEF0EB / #4F5B53. Icon tiles 40 px, radius 10: green #E6F0EA /
#0E5C3A (default), blue #E6EEF9 / #1D4F91, amber #FCEFD9 / #8A4500. Line icons, 2 px stroke.

**Type.** The sign typeface is for page and section headings, the score and the QAC badge. The
mockups use Overpass, which neither system has; both apps use the road-sign DIN that each system
already has, so nothing is downloaded or bundled: Windows "Bahnschrift" (SemiBold, Bold; else
Segoe UI Variable Display), Mac "DIN Alternate" Bold (else the system bold font). Everything else
is the system font (Segoe UI Variable Text, the Mac system font). Sizes: page title 28-36, section
heading 22-23, card title 18-19, body 15, secondary 13-14.

**Buttons.** Primary: green fill, white text, deep green on hover, radius 10, at least 44 high.
Secondary: white, border #C5CCC3, ink text.

**The sidebar** (about 248 wide): sign green; behind its top-left corner, the street itself as a
faded Q (white at 8%, 9 px round stroke in a 100 x 100 box drawn at 360 px, from -90, -70,
clipped; path "M24 18 Q34 12 46 14 Q56 16 61 28 L73 58 Q76 68 67 73 L50 83 Q40 89 33 80 L16 40
Q12 26 24 18 Z" and tail "M69 65 Q76 78 88 88"). Then the QAC badge (the sign typeface, 22 bold,
white 2 px border, radius 7) beside "Computer Guardian" (or "Mac Guardian") and "Keeps this PC (or
Mac) safer by keeping it up to date"; the pages (Home, Last report, Updates, History, Settings; then the
label "TRAINING", 12 px semibold #BFD4C8 like "NEED A HAND?", not clickable, and Scam safety,
Password strength, Learn about AI); at the bottom the "Need a hand?" card (deep
green, radius 12) when a helper is set, and the version.

**Need a hand?** Who to ask for help: a name and a phone number or email, shown in the sidebar's
"Need a hand?" card. Without one the card is not shown. It is plain text (never a link), trimmed
to 60 characters a line, and never in git. It is changeable, so other technicians can share the
app with their own people:
- **On the stick:** `QAC helper.json` (`{ "name": "...", "contact": "..." }`) at the top of the
  USB stick. The installer copies it into the app's file (Windows: the install folder; Mac: the data
  folder), replacing the one there. With no such file on the stick, the one already on the computer
  stays (it may have been set in Settings); a bad file is skipped and the old one removed.
- **In the app:** Settings > "Who to ask for help", a card after "Save a report" (the words are
  exact):
  - Title: Who to ask for help
  - Text: Shown at the bottom of the sidebar under "Need a hand?", so people know who to call or email. Whoever looks after this computer can change it here.
  - Two labelled text boxes, filled with what is set now: "Name" and "Phone or email" (60
    characters at most each; plain text).
  - Buttons: **Save** (primary) and **Remove** (secondary, only when someone is set).
  - The note under them (green, like the reminder's note): after Save "Saved. The sidebar now
    shows it."; after Remove "Removed. The sidebar no longer shows anyone to ask."; when either box
    is empty after cleaning "Fill in both the name and the phone or email." (nothing is saved); when
    the file cannot be written "It could not be saved. Please try again."
  - Save cleans both texts exactly as the app does when it reads them, writes
    `{"name":"...","contact":"..."}` (UTF-8, no BOM) to a temporary file in the same folder and then
    puts it in place (never half written; Mac: mode 600). Remove deletes the file. The sidebar card
    changes at once.

**Title bar.** Windows 11: deep green with white text (the system draws it; Windows 10 keeps its
standard bar). Mac: the sidebar's green runs up under the window buttons.

**The score sign.** A white plate (padding 5, radius 14, soft shadow) round an ink border (3 px,
radius 10): "SCORE", the number (about 76), "OUT OF 100", in the sign typeface; the grade pill
under it. Before and after use small signs (about 54 wide) with an arrow between.

**The app icon.** The sign: a green plate with a white inner border and "QAC" in the sign
typeface (Windows corners 14/88; Mac 22/88 with a soft shadow). It replaces the blue shield in
`apps/brand` (qac.ico, qac-256.png, QAC.icns).

Every page follows its mockup: Overview (score sign, glance tiles, before and after, what needs
attention, optional extra steps, full report rows, footer), Updates (progress card and stage
list), Done (big tick, before and after signs, restart card, what was updated, what changed),
Nothing was updated, History (score line and list), Settings (cards), and Passwords
(`apps/shared/PASSWORD.md`). The kit's own USB windows keep their look.

## Architecture: fully native, no web pages

The owner wants real native apps: no web pages, no browser components, no downloads. The kit
keeps working exactly as before.

| Part | Windows | Mac |
|---|---|---|
| App | WPF window from PowerShell (`apps/windows/`), started by `QAC Computer Guardian.exe` (C#, no console, asks for admin) | native AppKit app (Objective-C, so it reaches macOS 10.12), built on the owner's Mac with Xcode, universal (arm64 + x86_64), shipped prebuilt: `apps/mac/bin/QAC Mac Guardian.app` |
| Overview, report, History, Checking, Settings | native WPF pages | native AppKit views |
| Updates | the kit's WPF update UI (`kit/collect/UpdateWindow.ps1`), embedded in the window | native AppKit views driving `kit/collect/update-mac.sh` through the STATE files `kit/collect/mac-update/window.js` uses |
| Check | `kit/collect/Assess-Windows.ps1` | `kit/collect/assess-mac.sh` |
| Score and report content | `apps/windows/QacEngine.ps1` (`Get-QacReportModel`): a PowerShell port of the kit's scoring, proven identical by tests | `kit/app/engine.js` `reportModel()` run inside the app by Apple's built-in JavaScriptCore framework (no browser, nothing visible) |

### The report model (one shape, drawn natively on both)

`kit/app/engine.js` gets `reportModel(checks, updates, opts)` (additive; the kit's report does not
change): everything the report shows, as plain data, in personal wording ("your computer"; no
owner, nickname, visit, technician steps, email text). `Get-QacReportModel` in PowerShell returns
the identical structure; `test/qac-model.test.js` compares them on every sample. Rules come from
`kit/app/kb.js`, exported to `apps/shared/kb.json` by `tools/export-kb.js` (a test checks it is current).

```
{ score, grade, headline, condition: 'good'|'fair'|'poor',
  heldDownBy: [text], lastChecked: ISO, computer: {name, model, os},
  attention: [ {status: 'fail'|'warn', title, explain, action} ],          // most important first
  sections: [ {key, title, items: [ {status: 'pass'|'warn'|'fail'|'info', title, detail, action} ]} ],
  changes: null | { from: ISO, scoreBefore, scoreAfter, fixed: [title], newProblems: [title], updated: [text] },
  history: [ {kind: 'check'|'update', at: ISO, score?, grade?, summary} ] }   // newest first
```

Exact field contents follow what `kit/app/render.js` shows today; qac-model documents the final
shape in `apps/shared/MODEL.md`.

### Data

- Windows: `C:\ProgramData\QAC Computer Guardian\` (installer sets the folder's permissions to
  Administrators and SYSTEM full control; Users may only list the folder and `checks\`, and read
  `settings.json`, so the reminder can work without administrator rights). Inside: `checks\<yyyy-MM-dd HHmmss>\scan.json`,
  `update.json` (the kit's format: `{version:1, runs:[...]}`), `settings.json`
  (`{reminder: bool, reminderEvery: "day"|"week"|"month", reminderDay: 1-28, reminderWeekday: 1-7}`,
  1 is Monday; a missing `reminderEvery` is "month", so older files keep working).
- Mac: `~/Library/Application Support/QAC Mac Guardian/` with the same layout.
- Every path can be overridden for tests: `QAC_DATA_DIR` (both), `QAC_INSTALL_DIR`
  (Windows install folder), `QAC_APPS_DIR` (Mac, instead of /Applications),
  `QAC_AGENTS_DIR` (Mac, instead of ~/Library/LaunchAgents), `QAC_TASK_PREFIX` (Windows,
  scheduled-task name prefix for tests).

### Installed layout

- Windows: `C:\Program Files\QAC Computer Guardian\` (admin-only writes, which matters because
  the app runs elevated): `QAC Computer Guardian.exe`, `collect\` (the kit's scripts it
  uses, `collect\update\` included), `qac\`, `qac.ico`, optional
  `Windows 11\` (the unpacked files; the kit's Windows 11 code finds them there). Start menu
  shortcut "QAC Computer Guardian" (with the app's AppUserModelID `QAC.ComputerUpdater`, so
  notifications and the taskbar show the app), Apps & features entry with an uninstaller.
- Mac: `/Applications/QAC Mac Guardian.app` (prebuilt; the kit's scripts it uses inside
  `Contents/Resources/`), LaunchAgent `com.qac.macupdater.reminder.plist`.

### Reminder

- Windows: scheduled task `QAC Computer Guardian reminder` at 10:00 every day, every week on the
  chosen weekday, or every month on the chosen day (run if missed), for any signed-in user, not
  elevated: runs `"...\QAC Computer Guardian.exe" --reminder`. Mac: the LaunchAgent runs the app
  with `--reminder` (`StartCalendarInterval` Hour 10, with Weekday for weekly or Day for monthly).
- `--reminder`: exit silently if the reminder is off in `settings.json`, or the computer was
  checked recently: every day, a check that same day; every week, under 6 days ago; every month,
  under 25 days ago. Otherwise show a small,
  friendly notice "Time for your computer check-up" with **Check now** and **Not now**.
  Check now opens the app (on Windows through the exe, which asks for admin; on the Mac it also
  starts the check). Windows runs a missed reminder when the PC is next on; the Mac runs it on waking
  from sleep, but skips it if the Mac was turned off at that time.

### Windows host details

- `QAC Computer Guardian.exe`: C#, built with the .NET Framework 4 `csc` like
  `tools/launcher/` (same build-and-hash test pattern), its own icon `qac.ico`, manifest asInvoker,
  relaunches itself elevated; if the person says No, it explains plainly that checking and
  updating need permission and offers to try again.
- Because the window runs elevated: nothing it runs or loads is read from a folder users can
  write to; links open with `explorer.exe` so the browser is not elevated.
- No console window ever, taskbar identity `QAC.ComputerUpdater` and the app's icon.

### Mac host details

- Built on the owner's Mac from `apps/mac/` source by `apps/mac/build-app.sh`, ad-hoc signed
  (`codesign -s -`), committed prebuilt with a source-hash test (as the Windows exe is). Must
  run on macOS 10.12 (Sierra: 2009-2012 Macs) through the newest, Intel and Apple Silicon; check the
  binary's minimum version with `vtool`/`otool`. The build stops on any call 10.12 lacks that is
  not inside an `@available` check, and the JavaScript it runs (`engine.js`, `kb.js`,
  `password.js`) must parse as ES2017 (Safari 10.1, the JavaScriptCore of macOS 10.12.6). The
  installer stops on an older Mac with a plain explanation.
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
  variables. Real installs only in a test virtual machine (snapshot first, never type a
  password).
- Samples use "Pat Smith" / "Pat's laptop" / "Pat's MacBook Air", never a real name.

## Who owns which files (five sessions share this folder on branch `qac-apps`)

Nobody commits or switches branch; the coordinating session commits at the end. Touch only
your own files; if you need a change in someone else's, message the coordinating session.

| Session | Owns |
|---|---|
| qac-model | `kit/app/engine.js` (additive `reportModel`), `kit/app/kb.js` (additive `qacActions`), `apps/shared/**`, `apps/windows/QacEngine.ps1`, `tools/export-kb.js`, `test/qac-model.test.js` |
| qac-win-window | `apps/windows/**` (except QacEngine.ps1), `tools/qac-launcher/**`, `kit/collect/Assess-Windows.ps1` (additive), `test/qac-windows.test.js` |
| qac-win-updates | `kit/collect/UpdateWindow.ps1`, `kit/collect/Update-Windows.ps1`, `kit/collect/UpdateCore.ps1`, `test/update.test.js` |
| qac-mac | `apps/mac/**` (source, build script, prebuilt app in `apps/mac/bin/`), `kit/collect/assess-mac.sh`, `kit/collect/update-mac.sh`, `kit/collect/mac-update/**`, `test/qac-mac.test.js`, `test/update-mac.test.js`, `test/start-mac.test.js` |
| qac-install | `apps/install/**`, `apps/brand/**`, `tools/qac-installer/**`, `tools/qac-build/**`, `test/qac-install.test.js` |
| coordinator | `docs/DESIGN.md`, `README.md`, `package.json`, `.gitignore`, `.gitattributes`, `.github/**` |

### Contract between qac-win-window and qac-win-updates

`kit/collect/Update-Windows.ps1` gets an embedded mode. The QAC window calls it in its own process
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

- Icons: `apps/brand/qac.ico` (Windows, 16-256 px), `apps/brand/QAC.icns` (Mac),
  `apps/brand/qac-256.png`. Until they exist, use the kit's icons.
- Built Windows app: `apps/windows/bin/QAC Computer Guardian.exe` (built by
  `tools/qac-launcher/build.ps1`, owned by qac-win-window).
- The installers copy: Windows `QAC Computer Guardian.exe`, `qac.ico`, `collect\`
  (Assess-Windows.ps1, WindowParts.ps1, Update-Windows.ps1, UpdateCore.ps1, UpdateWindow.ps1,
  `update\`), `qac\shared\kb.json`, `qac\shared\lessons.json`, `qac\windows\` (without `bin`). Mac: the prebuilt
  `apps/mac/bin/QAC Mac Guardian.app`, which already holds what it needs (`app/engine.js`,
  `app/kb.js`, `qac/shared/lessons.json`, `collect/assess-mac.sh`, `collect/update-mac.sh`, `collect/mac-update/`) in
  `Contents/Resources/`.
- The windows start with: Windows `QAC Computer Guardian.exe [--reminder]`; Mac
  `open -a "QAC Mac Guardian" [--args --reminder]`.

## Security review (2026-12-15): what was fixed, what is logged

An independent review of the first version found one high issue (the installer trusted a
`C:\ProgramData\QAC Computer Guardian` folder a standard user could create first) and four medium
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
