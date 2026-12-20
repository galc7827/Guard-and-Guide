# QAC Computer Guardian (Windows) and QAC Mac Guardian: design

An app installed on each person's own computer. One window holds
everything: how the computer is doing, checking it, updating it, the report, and past checks.
Built for people who are not technical: plain words, one obvious next step, nothing scary.

Names, exactly: **QAC Computer Guardian** (Windows), **QAC Mac Guardian** (Mac). Version: in `VERSION`.

## Decisions

- Installed with a downloaded installer: one file on Windows, a zipped installer app on the Mac.
  Both are named with the version (`Install QAC Computer Guardian 2.4.0.exe`, `Install QAC Mac
  Guardian 2.4.0.zip`) and attached to the GitHub release of that version.
- A reminder to check the computer: every day, every week or every month (the default).
- Nothing about the computer or the person leaves it. No sending, no telemetry. Checking and
  updating reach Microsoft, Apple, winget and Homebrew the way updating by hand does. "Save report"
  writes a file they can send themselves.
- Windows 11 upgrade on any PC (labelled "not officially supported on this
  PC, but it will be installed" when unsupported, asks twice). Windows 11 files placed next to the
  installer are copied at install time, only on a Windows 10 PC, only when asked.
- Windows 10 and 11 only (64-bit). Mac: macOS 10.12 Sierra or newer (the installer refuses older).
- Mac with Apple silicon and macOS 15 or newer, without Homebrew: Updates offers to install it (on
  by default). The newest Homebrew.pkg is downloaded from Homebrew's GitHub releases at that moment,
  checked (Developer ID Installer of Homebrew's team 927JGANW46, notarized, accepted by Gatekeeper)
  before and again as root on a copy only root can change, and installed with macOS's own password
  window. Apps that a cask only puts in place, exactly where the old one is in /Applications, are
  then handed over: old one to the Trash, `brew install --cask`, put back if that fails or if
  Homebrew's app has another bundle id (a different app with the same name; Homebrew's is removed).

## The one window

Left: a narrow navigation rail with the app's name and icon: **Home**, **Last report** (the
Overview), **Updates**, **History**, **Settings** (the app's main job: keeping the computer up to
date), then a small
section label **TRAINING** and its pages, each its own item: **Scam safety**, **Password
strength**, **Learn about AI**. Right: the page.

- **Home** (start page): one white card (radius 20, a soft shadow), "Check and update this
  computer" (Mac: "this Mac") in the heading font, ink, and one line on what it does. **Start**
  (teal, white words and the updates icon, radius 12, 52 high) checks the computer, then opens the
  updates; at its right, white with a #D0D5DD edge, **See the last report** (once there is a check)
  and **Only check**. Under them, a band (#F7F8FA, a #EAECF0 edge) joins the two steps: a soft teal
  circle (#E6F4F1) with a teal "1", "Check my computer" and when it was last checked with its
  score; a short line; "2", "Update it" and
  whether updates were waiting, could not all be checked, or nothing was waiting at the last
  check. Below, the heading **Training** and three tiles (icon, name, one line, an arrow), each
  opening its page. Checking always comes first: Start, Update now and Updates check the computer
  first unless it was checked in the last hour. Start's check says "Step 1 of 2: when the check is
  done, you see your score, then the updates." and ends on the report with a card at the top ("Your
  check is done", "Step 2 of 2: choose your updates.", **Continue to updates**), so the score is
  seen before the updates; the check from Update now or Updates ends on the updates. Stopped, it
  goes back to Home.
- **Last report** (the Overview): big status (score ring and grade, one-line plain headline, "Last
  checked 3 days ago"), what needs attention (each with what to do, plain), two buttons:
  **Update now** and **Check again**. Below: the full report for the latest check.
  First run (no check yet): a welcome and **Check my computer** (Mac: **Check my Mac**).
- **Checking** (while a check runs): progress steps and an overall bar. Usually a few minutes. Ends on Overview with the report updated. On Windows a
  person can look at other pages meanwhile and stays there; on the Mac the sidebar waits until the
  check or update is done.
- **Updates**: the update screens (choose, confirm, work, done):
  programs Update/Remove/Keep (on Windows, "Don't suggest it again" is in each row's ... menu;
  the Mac has an Ignore choice), Windows/macOS updates, Office, drivers, Windows 11,
  restore point, skip menu, "Close it for me", stages and time. When the updates finish, the app
  checks the computer again by itself ("Checking your computer again") and Overview then shows
  what changed (before and after). Nothing is ever set to Remove for the person: a program the
  rules suggest removing shows why and starts on Keep, and only the person chooses Remove. An old
  Office is said to be out of support but still working (never offered an update: a newer Office is
  a purchase).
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

Look: the QAC look below (Clear). Window about 1100x760, resizable. Motion: short, quiet animations (pages and cards fade in and rise, the score
ring sweeps, ticks pop, a light celebration only when updates succeed), all off when the system
asks for reduced motion and in pictures and tests.

## The QAC look (both apps)

QAC looks clear and calm: a light grey sidebar, pale pages, white cards with soft edges, one teal
accent, and the score as a ring you can read from across the room. Three looks were compared on
the private design canvas "QAC Guardian: look options" and Clear was chosen; the page layouts
still follow the earlier boards ("Overview", "Updates", "Done", "Nothing was updated", "History",
"Settings", "Mac") on the first private design canvas, in these colours. This section is the part
that both apps must follow.

**Colours.** Teal #0F766E, the one accent (primary buttons, links, focus, the score ring, the open
page's icon); deep teal #115E59 (hover), #134E4A (pressed); soft teal #E6F4F1. Page #F7F8FA; ink
#101828 (text); secondary text #344054, #475467, #667085; faint #7D8796. Cards white, edge
#E4E7EC, radius 16 (the top card on Home and Last report radius 20, with a soft shadow); row
dividers #EAECF0; soft panel #F9FAFB; "What to do" box #F7F8FA, radius 10.

**Status, by colour and shape** (a 20 px dot with a white mark): good #15803D tick; needs
attention #D97706 "!"; problem #B42318 cross; update ready #1D5FB4 down arrow. Pills (background
/ text): good #ECFDF3 / #067647, attention #FEF0C7 / #93370D, problem #FEE4E2 / #9F1F14, ready
#E6EEF9 / #1D4F91, neutral #EAECF0 / #475467. On the report's glance tiles the status is a word
on a pill (Good, Needs a look, Problem, Update ready). Icon tiles 40 px, radius 10: grey #F2F4F7 /
#344054 (default), blue #E6EEF9 / #1D4F91, amber #FEF0C7 / #93370D. Line icons, 2 px stroke.

**Type.** No sign typeface: page and section headings, the score and numbers are
in each system's own display font, semibold (Windows "Segoe UI Variable Display", the Mac system
font), so nothing is downloaded or bundled. Everything else is the system font (Segoe UI Variable
Text, the Mac system font). Sizes: page title about 32, section heading 22-23, card title 18-19,
body 15, secondary 13-14.

**Buttons.** Primary: teal fill, white text, deep teal on hover, radius 10, at least 44 high (Home's
Start: radius 12, 52 high). Secondary: white, edge #D0D5DD, ink text.

**The sidebar** (about 248 wide): light grey #F0F2F5 with a 1 px #E4E7EC edge on its right. The
QAC logo (the app icon itself, 40 px: the same picture as the icon everywhere else) beside "Computer Guardian" (or
"Mac Guardian", ink, semibold) and "Keeps this PC (or Mac) safer by keeping it up to date"
(#667085); the pages (Home, Last report, Updates, History, Settings; then the label "TRAINING", 12
px semibold #667085 like "NEED A HAND?", not clickable, and Scam safety, Password strength, Learn
about AI), their names #344054 and icons #667085; on hover ink at 5%; the open page a white plate
with a #E4E7EC edge, its icon teal and its name ink, semibold. At the bottom the "Need a hand?"
card (white, the same edge, radius 14; the name ink, the contact #475467) when a helper is set, and
the version (#667085). The small "?" sign of the rail is white with the edge, its "?" teal.

**Need a hand?** Who to ask for help: a name and a phone number or email, shown in the sidebar's
"Need a hand?" card. Without one the card is not shown. It is plain text (never a link), trimmed
to 60 characters a line, and never in git. It is changeable, so anyone who shares the app can put
their own name:
- **Beside the installer:** `QAC helper.json` (`{ "name": "...", "contact": "..." }`) next to the
  installer, or in the folder above it. The installer copies it into the app's file (Windows: the install folder; Mac: the data
  folder), replacing the one there. With no such file, the one already on the computer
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

**Small screens.** Both apps fit every window from the smallest laptop screen up and can be made as
narrow as 720 (half a laptop screen). Windows: from 1280 x 720 at 150% scaling. On a short screen the
whole page is drawn a touch smaller (down to 88%), as before. Then each part fits itself to its room:
- The sidebar: in a short window its list is tighter and scrolls if it still does not fit, so the
  "Need a hand?" card and the version line always show. When the page is less than 960 wide it
  becomes a rail of icons (76 wide), each page's name in a tooltip, and "Need a hand?" a small "?"
  sign with its words in a tooltip (also shown while it has the keyboard focus).
- Updates: in a narrow page the steps (Choose, Update, Done) go above the heading; in a short one
  the heading is smaller. When there is not room for both columns of the choose screen with a few
  programs showing (less than 760 wide or 470 high), it becomes one column that scrolls as a whole:
  the Windows cards two to a row, then the programs. Start stays at the bottom.
- Rows of tiles go to fewer per row as the page narrows: the report's four tiles to two, Home's
  three training tiles to one under another. A line with two things (the page footer, Settings'
  last line) puts the second under the first rather than cutting it off.
- Mac: the window can be as small as 720 x 560. The page column is 820 wide when there is room and
  narrows to 560; the sidebar is a rail of icons when the window is less than 960 wide and its list
  is tighter when it is less than 700 high, with "Need a hand?" as the small sign when the card has
  no room. Tiles go fewer to a row as on Windows; in a narrow column an app's choices go under its
  name, the search box under the tabs, and a report row's detail under its title. While the window
  is resized by hand the page keeps its width (scrolling sideways if it must) and is drawn again
  when the resize ends.

**Title bar.** Windows 11: the sidebar's grey #F0F2F5 with dark text (the system draws it; Windows
10 keeps its standard bar). Mac: the light sidebar runs up under the window buttons.

**The score ring.** 168 wide with a 12 px line: a grey track (#EAECF0) and over it a teal arc as
long as the score, from the top, clockwise, with round ends; inside, the number (about 54,
semibold) and "out of 100" (#667085); the grade pill under it ("Grade A - Great": the word follows
the grade, A Great, B Good, C Fair, D or F Needs work). Before and after, and History, show
the number on a soft grey plate (#F2F4F7, about 54 wide; the older score in grey) with an arrow
between.

**The app icon.** A teal plate (#0F766E; Windows corners 14/88; Mac 22/88 with a soft shadow) with
"QAC" in white bold, no inner border. It replaced the blue shield, then the green sign, in
`apps/brand` (qac.ico, qac-256.png, QAC.icns). Every size shows QAC: at 16, 24 and 32 px (and the
Mac's 32 px) the letters are drawn pixel by pixel, bold, so they stay sharp. The logos inside the
apps (the sidebar, the Mac's welcome card) are this same picture, never a separate drawing.

Every page follows its mockup: Overview (score ring, glance tiles, before and after, what needs
attention, optional extra steps, full report rows, footer), Updates (progress card and stage
list), Done (big tick, before and after scores, restart card, what was updated, what changed),
Nothing was updated, History (score line and list), Settings (cards), and Passwords
(`apps/shared/PASSWORD.md`).

## Architecture: fully native, no web pages

Real native apps: no web pages, no browser components, nothing downloaded by the app itself.

| Part | Windows | Mac |
|---|---|---|
| App | WPF window from PowerShell (`apps/windows/`), started by `QAC Computer Guardian.exe` (C#, no console, asks for admin) | native AppKit app (Objective-C, so it reaches macOS 10.12), universal (arm64 + x86_64), shipped prebuilt: `apps/mac/bin/QAC Mac Guardian.app` |
| Home, report, History, Checking, Settings, Training | native WPF pages | native AppKit views |
| Updates | WPF update screens (`apps/core/collect/UpdateWindow.ps1`), embedded in the window | native AppKit views driving `apps/core/collect/update-mac.sh --embed` |
| Check | `apps/core/collect/Assess-Windows.ps1 -ScanFile` | `apps/core/collect/assess-mac.sh --scan-file` |
| Score and report content | `apps/windows/QacEngine.ps1` (`Get-QacReportModel`): a PowerShell port of the scoring, proven identical by tests | `apps/core/app/engine.js` `reportModel()` run inside the app by Apple's built-in JavaScriptCore framework (no browser, nothing visible) |

### The report model (one shape, drawn natively on both)

`apps/core/app/engine.js` has `reportModel(checks, updates, opts)`: everything the report shows,
as plain data, in personal wording ("your computer"). `Get-QacReportModel` in PowerShell returns
the identical structure; `test/qac-model.test.js` compares them on every sample. Rules come from
`apps/core/app/kb.js`, exported to `apps/shared/kb.json` by `tools/export-kb.js` (a test checks it
is current). The exact shape is in `apps/shared/MODEL.md`.

### Data

- Windows: `C:\ProgramData\QAC Computer Guardian\` (installer sets the folder's permissions to
  Administrators and SYSTEM full control; Users may only list the folder and `checks\`, and read
  `settings.json`, so the reminder can work without administrator rights). Inside:
  `checks\<yyyy-MM-dd HHmmss>\scan.json`, `update.json` (`{version:1, runs:[...]}`), `settings.json`
  (`{reminder: bool, reminderEvery: "day"|"week"|"month", reminderDay: 1-28, reminderWeekday: 1-7}`,
  1 is Monday; a missing `reminderEvery` is "month", so older files keep working).
- Windows also keeps a technical log of each update run, for whoever helps with the PC:
  `logs\update <yyyy-MM-dd HHmmss>.log` (the run in `update.json` names it in `log`; the newest 30
  are kept). It lists every command the run started (and as which account), how each ended (exit
  code, also in hex) and after how long, what each printed, and winget's own log of each winget
  command (from that account's `DiagOutputDir`). History's update rows open it in Notepad
  ("Technical log").
- Mac: `~/Library/Application Support/QAC Mac Guardian/` with the same layout.
- A saved check keeps the format it has always had (`"schema": "checkup/1"`, `phase`, an empty
  `visit` record), so every past check still loads in History.
- Every path can be overridden for tests: `QAC_DATA_DIR` (both), `QAC_INSTALL_DIR`
  (Windows install folder), `QAC_APPS_DIR` (Mac, instead of /Applications),
  `QAC_AGENTS_DIR` (Mac, instead of ~/Library/LaunchAgents), `QAC_TASK_PREFIX` (Windows,
  scheduled-task name prefix for tests).

### Installed layout

- Windows: `C:\Program Files\QAC Computer Guardian\` (admin-only writes, which matters because
  the app runs elevated): `QAC Computer Guardian.exe`, `collect\` (the check and update scripts,
  `collect\update\` included), `qac\`, `qac.ico`, optional `Windows 11\` (the unpacked files, for
  the Windows 11 upgrade). Start menu shortcut "QAC Computer Guardian" (with the app's
  AppUserModelID `QAC.ComputerUpdater`, so notifications and the taskbar show the app), Apps &
  features entry with an uninstaller.
- Mac: `/Applications/QAC Mac Guardian.app` (prebuilt; the scripts it uses are inside
  `Contents/Resources/`), LaunchAgent `com.qac.macupdater.reminder.plist`.
- The internal ids keep their first names (`QAC.ComputerUpdater`, `com.qac.macupdater`) so an
  upgrade finds the app it replaces.

### Reminder

- Windows: scheduled task `QAC Computer Guardian reminder` at 10:00 every day, every week on the
  chosen weekday, or every month on the chosen day (run if missed), for any signed-in user, not
  elevated: runs `"...\QAC Computer Guardian.exe" --reminder`. Mac: the LaunchAgent runs the app
  with `--reminder` (`StartCalendarInterval` Hour 10, with Weekday for weekly or Day for monthly).
- `--reminder`: exit silently if the reminder is off in `settings.json`, or the computer was
  checked recently: every day, a check that same day; every week, under 6 days ago; every month,
  under 25 days ago. Otherwise show a small, friendly notice "Time to check your computer" with
  **Check now** and **Not now**. Check now opens the app (on Windows through the exe, which asks
  for admin; on the Mac it also starts the check). Windows runs a missed reminder when the PC is
  next on; the Mac runs it on waking from sleep, but skips it if the Mac was turned off at that time.

### Windows host details

- `QAC Computer Guardian.exe`: C#, built with the .NET Framework 4 `csc` (a build-and-hash test
  checks it is current), its own icon `qac.ico`, manifest asInvoker, relaunches itself elevated;
  if the person says No, it explains plainly that checking and updating need permission and
  offers to try again.
- Because the window runs elevated: nothing it runs or loads is read from a folder users can
  write to; links open with `explorer.exe` so the browser is not elevated.
- No console window ever, taskbar identity `QAC.ComputerUpdater` and the app's icon.
- The update screens run in the window's own process and WPF thread:

```powershell
. '<install>\collect\Update-Windows.ps1' -EmbedIn $contentControl -OwnerWindow $window `
    -DataDir $dataDir -AppRoot $installDir -OnFinished { param($result) ... } -OnBusy { param([bool]$busy) ... }
```

  It returns at once, puts the whole update UI (choose, confirm, work, done) into
  `$contentControl`, shows "Looking for updates" while it gathers (never freezing the window), uses
  `$window` as the owner of its dialogs, calls `-OnBusy` when work starts and ends (the window then
  refuses to close), and calls `-OnFinished` with `@{ run = <the run object>; restart = [bool] }`
  when the done screen's main button is pressed (the window then checks the computer again).
  Programs ignored in earlier runs in `$dataDir\update.json` are shown as Keep, with "Won't be
  suggested again." (the row's ... menu suggests it again).

### Mac host details

- Built from `apps/mac/` source by `apps/mac/build-app.sh` on a Mac, ad-hoc signed
  (`codesign -s -`), committed prebuilt with a source-hash test (as the Windows exe is). Must run
  on macOS 10.12 (Sierra: 2009-2012 Macs) through the newest, Intel and Apple Silicon; check the
  binary's minimum version with `vtool`/`otool`. The build stops on any call 10.12 lacks that is
  not inside an `@available` check, and the JavaScript it runs (`engine.js`, `kb.js`,
  `password.js`) must parse as ES2017 (Safari 10.1, the JavaScriptCore of macOS 10.12.6). The
  installer stops on an older Mac with a plain explanation.
- Runs as the person; admin steps ask through the Mac's own password prompt.
- `update-mac.sh` and `assess-mac.sh` run without opening their own windows.

### What the installers copy

- Windows: `QAC Computer Guardian.exe`, `qac.ico`, `collect\` (Assess-Windows.ps1,
  WindowParts.ps1, Update-Windows.ps1, UpdateCore.ps1, UpdateWindow.ps1, rules.json, `update\`),
  `qac\shared\kb.json`, `qac\shared\lessons.json`, `qac\windows\` (without `bin`). The list is
  `tools/qac-build/windows-payload.ps1`; the installer exe carries all of it.
- Mac: the prebuilt `apps/mac/bin/QAC Mac Guardian.app`, which already holds what it needs
  (`app/engine.js`, `app/kb.js`, `qac/shared/lessons.json`, `collect/assess-mac.sh`,
  `collect/update-mac.sh`, `collect/mac-update/`) in `Contents/Resources/`.
- The apps start with: Windows `QAC Computer Guardian.exe [--reminder]`; Mac
  `open -a "QAC Mac Guardian" [--args --reminder]`.

## Rules

- Plain words for non-technical people everywhere. No console windows, no Terminal.
- Windows scripts pure ASCII. Mac scripts plain ASCII, LF, no tabs. Keep each file's line endings.
- Privacy: the check never reads history, cookies, saved passwords, autofill, bookmarks, sessions
  or Wi-Fi passwords.
- Never install anything into this PC's real Program Files, ProgramData, Start menu or Task
  Scheduler, or the Mac's real /Applications or LaunchAgents, while testing: use the override
  variables. Real installs only in a test virtual machine (snapshot first, never type a password).
- Samples use "Pat Smith" / "Pat's laptop" / "Pat's MacBook Air", never a real name.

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
- History's "Technical log" link opens Notepad elevated (the log is in the admin-only data folder),
  so Notepad's Open dialog also browses with admin rights. As with Save report, the person already
  has those rights.
