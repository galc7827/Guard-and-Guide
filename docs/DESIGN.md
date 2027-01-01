# Guard & Guide (Windows and Mac): design

An app installed on each person's own computer. One window holds
everything: how the computer is doing, checking it, updating it, the report, and past checks.
Built for people who are not technical: plain words, one obvious next step, nothing scary.

Names, exactly: **Guard & Guide** on both; where the two must be told apart (the About title),
**Guard & Guide for Windows** and **Guard & Guide for Mac**. The name says both halves: it guards the
computer (checks and updates) and guides the person (the lessons). File, folder, process and task
names say "Guard and Guide" (an "&" breaks command lines and XML), except the two that people see:
the Mac app `Guard & Guide.app` and the Start menu shortcut "Guard & Guide". Older names: QAC
Computer Guardian and QAC Mac Guardian (2.0.0 to 2.6.x), QAC Computer Updater and QAC Mac Updater
(before 2.0.0); installing over one moves it over. Version: in `VERSION`.

## Decisions

- Installed with a downloaded installer: one file on Windows, a zipped installer app on the Mac.
  Both are named with the release version (`Install Guard and Guide X.Y.Z.exe`, `Install Guard and
  Guide for Mac X.Y.Z.zip`) and attached to the matching GitHub release. Only the signed Windows
  installer has that name: the one kept in the repository, for developers, is not signed and says so
  (`Install Guard and Guide X.Y.Z (not signed).exe`).
- A reminder to check the computer: every day, every week or every month (the default).
- Nothing about the computer or the person leaves it. No sending, no telemetry. Checking and
  updating reach Microsoft, Apple, winget and Homebrew, and on a Mac the makers of the apps that are
  updated, the way updating by hand does. "Save report"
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
  then handed over: new one downloaded, old one to the Trash, `brew install --cask`, put back if that
  fails or if
  Homebrew's app has another bundle id (a different app with the same name; Homebrew's is removed).
  Homebrew updates nothing by itself, so no words say that it keeps an app up to date: the Updates page
  uses it.
  Only an administrator of the Mac is offered this. For any other account Homebrew counts as not
  there, as it could not change an app in Applications: each app says how it updates itself, and is
  removed by way of the Trash.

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
  first unless it was checked in the last hour, or the last page of an update run still waits for an
  answer ("Restart now"). A list of updates more than an hour old is made again, also when Updates is
  pressed on that page itself.
  Start's check says "Step 1 of 2: when the check is
  done, you see your score, then the updates." and ends on the report with a card at the top ("Your
  check is done", "Step 2 of 2: choose your updates.", **Continue to updates** and **Save health report (PDF)**).
  The first check also shows this card when started from Updates. On later visits, the check from
  Update now or Updates leads straight to the updates. Stopping the check returns to Home.
- **Last report** (the Overview): big status (score ring and grade, the small button **How the score
  works** under them, one-line plain headline, "Last checked 3 days ago"), what needs attention (each
  with what to do, plain), **Update now** and **Check again**. The PDF button appears here when the
  card above is absent. It opens the save dialog in Downloads, then opens the saved PDF for printing. When a recorded update ran between
  the last two checks, **Save update results (PDF)** compares the scores, separates confirmed improvements
  from work done on the Updates page, and explains remaining steps and limits (a drive that may be failing is
  the first step, never a limit; a browser that gets no more updates is a limit only on a Mac that cannot
  run a macOS that still gets security fixes). Below is the full report for
  the latest check. First run (no check yet): a welcome and **Check my computer** (Mac: **Check my Mac**).
- **Checking** (while a check runs): progress steps and an overall bar. Usually a few minutes. Ends on Overview with the report updated. On Windows a
  person can look at other pages meanwhile and stays there; when the check ends, a line under that page
  says so ("Your check is done.", **See your report**; "The check did not finish.", **See what
  happened**), and an Updates page that waited for it opens the updates. Meanwhile **Last report** shows the
  check, and **See the last report** (Home) the report from before it.
  **Try again** does the same check, with the updates after it when it was begun that way.
  On the Mac the sidebar waits until the check or update is done.
- **Updates**: the update screens (choose, confirm, work, done):
  programs Update/Remove/Keep ("Don't suggest it again" is in each row's ... menu), Windows/macOS updates, Office, drivers, Windows 11,
  restore point, skip menu, "Close it for me", stages and time. Without the internet, Start asks the
  person to connect first; on Windows, when the check fails twice in a row, it also offers **Go on anyway**
  (some networks block only the check). The check is then not asked again, and a step or program that
  fails keeps its own reason. When the updates finish, the app
  checks the computer again by itself ("Checking your computer again"; the Mac also when another page is
  opened first) and Overview then shows
  what changed (before and after). Nothing is ever set to Remove for the person: a program the
  rules suggest removing shows why and starts on Keep, and only the person chooses Remove. An old
  Office is said to be out of support but still working (never offered an update: a newer Office is
  a purchase; on the Mac the last free updates Microsoft AutoUpdate has for Office 2016 can be chosen);
  the report says to plan for a newer one, never to uninstall it (Office 2011 only where
  it opens: macOS 10.14 and older).
- **Driver and BIOS updates** (part of the updates) come from the PC maker's own tool: Dell, HP or
  Lenovo. A BIOS update waits while the drive is encrypted, a restart is pending, the PC is not
  plugged in or the battery is under half full. The result then says what it waits for or where to
  get it, only when there is one, and never suggests turning encryption off.
- **History**: past checks (Windows: the newest 100) and update runs, newest first. A check opens to
  its report and what changed since the one before, an update run to what was done. Words about that moment
  only ("Do not restart or turn off this PC") are told there, from a day later, as what happened.
- **Password strength**: a password checker that teaches (meter, lock, reason for the rating, checklist,
  what makes it guessable, next step, examples, good habits). Contract and privacy rules: `apps/shared/PASSWORD.md`.
- **Scam safety**: short lessons on AI-era scams (copied voices, fake videos, perfect emails, scam
  texts and calls, fake warnings), each with a drawn picture of the scam (a band over it says
  "Example of a scam. Not real."), its warning signs, one question and one habit. Words:
  `apps/shared/lessons.json`; contract: `apps/shared/LESSONS.md`.
- **Learn about AI**: the free course "AI for All: Essentials for Canadians", paid for by the
  Government of Canada (what it covers, a button that opens it in the browser), proof of that (a
  button to the government's own canada.ca page, and how to tell a government website), that Guard &
  Guide is part of neither, and the free courses for students and teachers. Words, links and rules:
  `apps/shared/AI.md`.
- **Settings**: the reminder on/off, how often (every day, every week on a chosen weekday, or every
  month on a chosen day 1 to 28; always at 10:00) and the saved note saying when it shows (it
  shows as off when Windows no longer has its task, or the Mac its LaunchAgent), "Save report (PDF)" (through a save dialog: a local PDF on Windows and Mac with a score graphic,
  prioritized steps, changes and detailed checks), who to ask for help ("Need a hand?" below), privacy, About (version), how to uninstall.
  Privacy's words, exact (on Windows):
  - "Your checks stay on this computer and are never sent anywhere, not even to the makers of this app."
  - "What a check notes: this computer's name, model and serial number; its Windows version, drives, battery and security settings; its accounts and when they were last used; its programs; its Wi-Fi and network settings; its shared folders and backup; and, from its web browsers, only their add-ons, search engine and the websites allowed to send notifications."
  - "It never reads your documents, photos, email, saved passwords, browsing history or cookies. It uses the internet only to look for the updates and to get the ones you choose, from Microsoft and the makers of your programs and PC."

  On the Mac: "this Mac", its macOS version and apps, no shared folders, and "from Apple and the makers of your apps."

Dates people see are month first in both apps ("December 21, 2026"; the release date in About is as
written below). A message about something that went wrong says what happened and what to do first; the
computer's own words come last, after "Technical details:".

Look: the Guard & Guide look below (Clear). Window about 1100x760, resizable. Motion: short, quiet animations (pages and cards fade in and rise, the score
ring sweeps, ticks pop, a light celebration only when updates succeed), all off when the system
asks for reduced motion and in pictures and tests.

## The Guard & Guide look (both apps)

Both apps use the Clear visual system: a light grey sidebar, pale pages, white cards with soft
edges, one teal accent, and a score ring that is easy to read. This section is the shared visual
specification that both apps follow.

**Colours.** Teal #0F766E, the one accent (primary buttons, links, focus, the score ring, the open
page's icon); deep teal #115E59 (hover), #134E4A (pressed); soft teal #E6F4F1. Page #F7F8FA; ink
#101828 (text); secondary text #344054, #475467, #667085; faint #7D8796. Cards white, edge
#E4E7EC, radius 16 (the top card on Home and Last report radius 20, with a soft shadow); row
dividers #EAECF0; soft panel #F9FAFB; "What to do" box #F7F8FA, radius 10.

**Status, by colour and shape** (a 20 px dot with a white mark): good #15803D tick; needs
attention #D97706 "!"; problem #B42318 cross; update ready #1D5FB4 down arrow. Pills (background
/ text): good #ECFDF3 / #067647, attention #FEF0C7 / #93370D, problem #FEE4E2 / #9F1F14, ready
#E6EEF9 / #1D4F91, neutral #EAECF0 / #475467. On the report's glance tiles the status is a word
on a pill (Good, Needs a look, To fix, Update ready, Good to know, Not known), and a part of the full
report counts them ("2 to fix", "3 to look at"). Never "Problem": calm words. Icon tiles 40 px, radius 10: grey #F2F4F7 /
#344054 (default), blue #E6EEF9 / #1D4F91, amber #FEF0C7 / #93370D. Line icons, 2 px stroke.

**Type.** No sign typeface: page and section headings, the score and numbers are
in each system's own display font, semibold (Windows "Segoe UI Variable Display", the Mac system
font), so nothing is downloaded or bundled. Everything else is the system font (Segoe UI Variable
Text, the Mac system font). Sizes: page title about 32, section heading 22-23, card title 18-19,
body 15, secondary 13-14.

**Buttons.** Primary: teal fill, white text, deep teal on hover, radius 10, at least 44 high (Home's
Start: radius 12, 52 high). Secondary: white, edge #D0D5DD, ink text.

**The sidebar** (about 248 wide): light grey #F0F2F5 with a 1 px #E4E7EC edge on its right. The
logo (the app icon itself, 54 px, 46 in a short window: the same picture as the icon everywhere else) beside "Guard & Guide" (ink,
semibold, 19) and just below it "by ColinG" (teal, semibold, 13); under both, across the sidebar,
"Helps keep this PC (or Mac) up to date and teaches you to stay safe online"
(#667085); the pages (Home, Last report, Updates, History, Settings; then the label "TRAINING", 12
px semibold #667085, not clickable, and Scam safety, Password strength, Learn
about AI), their names #344054 and icons #667085; on hover ink at 5%; the open page a white plate
with a #E4E7EC edge, its icon teal and its name ink, semibold. At the bottom "Need a hand?" (when
someone to ask was added), then the year of the version's release date with
"Craft and Logic Studio" ("2026 Craft and Logic Studio") and under it the version (both 12, #667085;
in the rail of icons only the version's number).

**"Need a hand?"** Someone to ask for help (2.8.0): a white card (radius 14, edge #E4E7EC) at the
bottom of the sidebar, with the small label "NEED A HAND?", the person's name (15, semibold, ink) and
their email address (14, #475467), as plain text, never a link. There is no one until someone is
added in Settings, on the card "Who to ask for help" after "Save a report": two boxes, Save (Enter in a box does the
same), and Remove once someone is set. When something is missing or wrong, a note says so and the box to change
gets the cursor.
- It is kept in `contact.json` in the data folder, on that computer only. The installers never read,
  copy or make one; reports and logs never have what is in it; uninstalling deletes it, even when
  the past checks are kept. So an app passed from person to person never spreads anyone's name or
  address. Installing over an older version still deletes the `QAC helper.json` that versions
  before 2.6.3 left (Windows: the install folder; Mac: the data folder); nothing is read from it.
- Both are one line of plain text: control and invisible formatting characters are dropped, spaces
  tidied. The name is at most 60 characters. The address must look like name@example.com, is at most
  254 characters, and is never cut: a shortened address is a wrong one. A long one stays on one line
  a little smaller (14 to 12), then goes on two lines broken after the "@", and only then smaller (to 10).
- Where the card has no room (the rail of icons; on the Mac also a window too short for it), a small
  "?" sign shows instead, with the same words in its tooltip (screen readers read them).
- Words, exact (the Mac says "this Mac" for "this computer"): "Who to ask for help", "Add someone you trust to help with this computer. Their name and email address then show at the bottom of the sidebar.", "Name", "Email address", "Save", "Remove", "Kept only on this computer, where everyone who uses it can see it. It is never added to the installer or to a saved report." (its data folder is shared by all accounts; the Mac, where each account has its own: "Kept only on this Mac. It is never added to the installer or to a saved report."), "Saved. It now shows in the sidebar.", "Removed. The sidebar no longer shows anyone to ask.", "Enter both a name and an email address.", "That does not look like an email address. It should look like name@example.com.", "It could not be saved. Please try again.", "It could not be removed. Please try again."

**About.** A small "About" button at the end of Settings' footer line opens a dialog (Mac: a sheet;
the app menu's "About Guard & Guide" opens the same) with the app's icon and these words, exact,
and one button, **Close**. The version and its release date come from the app itself (the date of the
version's heading in CHANGELOG.md, written by tools/set-version.js), in English whatever the
computer's language; with no date it says just "Version X.Y.Z". The last two lines, "Made by ColinG"
(semibold) and "Craft and Logic Studio", are on their own, centred: plain text, no email, phone or
web address, and never a link.
The line above them names the licence (the MIT License, in `LICENSE` at the top of the repository).
- Windows: "Guard & Guide for Windows", "Version X.Y.Z, released D Month YYYY", "Checks this computer, helps keep it up to date, and teaches how to stay safe online.", "Your checks stay on this computer. They are never sent anywhere.", "It has no ads and nothing to buy. No one from Guard & Guide will ever call you.", "It works with the protection this computer already has. It is not an antivirus, and it is not made by Microsoft.", "Free to use and share, under the MIT License.", "Made by ColinG", "Craft and Logic Studio"
- Mac: "Guard & Guide for Mac", "Version X.Y.Z, released D Month YYYY", "Checks this Mac, helps keep it up to date, and teaches how to stay safe online.", "Your checks stay on this Mac. They are never sent anywhere.", "It has no ads and nothing to buy. No one from Guard & Guide will ever call you.", "It works with the protection this Mac already has. It is not an antivirus, and it is not made by Apple.", "Free to use and share, under the MIT License.", "Made by ColinG", "Craft and Logic Studio"

**Small screens.** Both apps fit every window from the smallest laptop screen up and can be made as
narrow as 720 (half a laptop screen). Windows: from 1280 x 720 at 150% scaling. On a short screen the
whole page is drawn a touch smaller (down to 88%), as before; with Windows' Text size (its Settings,
Accessibility) larger, the whole page is drawn larger, as far as the window has the room. Then each part fits itself to its room:
- The sidebar: in a short window its list is tighter and scrolls if it still does not fit, so "Need
  a hand?" and the version line always show. When the page is less than 960 wide it becomes a rail of
  icons (76 wide), each page's name in a tooltip, and "Need a hand?" its small sign.
- Updates: in a narrow page the steps (Choose, Update, Done) go above the heading; in a short one
  the heading is smaller. When there is not room for both columns of the choose screen with a few
  programs showing (less than 760 wide or 470 high), it becomes one column that scrolls as a whole:
  the Windows cards two to a row, then the programs. Start stays at the bottom.
- Rows of tiles go to fewer per row as the page narrows: the report's four tiles to two, Home's
  three training tiles to one under another. A line with two things (the page footer, Settings'
  last line, History's words and its last five scores) puts the second under the first rather than
  cutting it off or making it too small to read.
- Mac: the window can be as small as 720 x 560. The page column is 820 wide when there is room and
  narrows to 560; the sidebar is a rail of icons when the window is less than 960 wide, or less than 560
  high (on a screen that has no room for more: 1024 x 640 with the Dock), and its list
  is tighter when it is less than 700 high (790 when it shows someone to ask). Tiles go fewer to a row as on Windows; in a narrow column an app's choices go under its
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

Under the grade, the small text button "How the score works" opens the app's own dialog: that title,
**Close**, and these words, exact (they say what `engine.js` and `QacEngine.ps1` do; the Mac says "It
does not come from Apple."):
- "The score is Guard & Guide's own. It does not come from Microsoft."
- "Everything that could be checked counts: good counts in full, needs a look counts half, and to fix counts nothing. Security updates, virus protection and a healthy drive count most, and a serious problem with one of them keeps the score low until it is fixed. Optional steps, and things that are only good to know, never count."

Display the five grades in equal columns, with each letter above its range. Read the ranges aloud as follows.

- "A: 90 to 100. B: 80 to 89. C: 65 to 79. D: 50 to 64. F: below 50."

**The app icon: a lighthouse** (2.8.0). A lighthouse does both halves of the name: it guards and
it guides. It is its own shape, so it borrows nothing from the shields, ticks and rings of security
brands (and of the fake "virus" warnings that copy them). A rounded-square plate, corners 28/128,
deep navy #0F2A3D; on it, white, the tower, its gallery and its domed roof, and, teal (#2DD4BF), the
lamp and one beam to the right. `apps/brand/make-icon.ps1` holds the exact shape and draws every
size of both icons: the smallest (16, 20 and 24 px) by hand and the rest up to 96 px on whole
pixels, so they stay sharp. The Mac icon follows the macOS icon grid. In `apps/brand` (qac.ico,
qac-256.png, QAC.icns: the file names stayed). It replaced a ring closing on a tick (2.7.0, too much
like other companies' marks), and before that the "QAC" letters. The logos inside the apps (the
sidebar, About, the Mac's welcome card) are this same picture, never a separate drawing.

Every page follows its mockup: Overview (score ring, glance tiles, before and after, what needs
attention, optional extra steps, full report rows, footer), Updates (progress card and stage
list), Done (big tick, before and after scores, restart card, what was updated, what changed),
Nothing was updated, History (score line and list), Settings (cards), and Passwords
(`apps/shared/PASSWORD.md`).

## Architecture: fully native, no web pages

Real native apps: no web pages, no browser components, nothing downloaded by the app itself.

| Part | Windows | Mac |
|---|---|---|
| App | WPF window from PowerShell (`apps/windows/`), started by `Guard and Guide.exe` (C#, no console, asks for admin) | native AppKit app (Objective-C, so it reaches macOS 10.12), universal (arm64 + x86_64), shipped prebuilt: `apps/mac/bin/Guard & Guide.app` |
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

- Windows: `C:\ProgramData\Guard and Guide\` (installer sets the folder's permissions to
  Administrators and SYSTEM full control; Users may only list the folder and `checks\`, and read
  `settings.json`, so the reminder can work without administrator rights). Inside:
  `checks\<yyyy-MM-dd HHmmss>\scan.json`, `update.json` (`{version:1, runs:[...]}`), `settings.json`
  (`{reminder: bool, reminderEvery: "day"|"week"|"month", reminderDay: 1-28, reminderWeekday: 1-7}`,
  1 is Monday; a missing `reminderEvery` is "month", so older files keep working), `contact.json`
  (`{name, email}`, only when someone to ask was added; see "Need a hand?"), `kept.json` (the websites
  and extensions the person chose to keep, MODEL.md) and `removed\` (the registry entries of programs that
  were removed by hand, see "Windows host details").
- Windows also keeps a technical log of each update run, for whoever helps with the PC:
  `logs\update <yyyy-MM-dd HHmmss>.log` (the run in `update.json` names it in `log`; the newest 30
  are kept). It lists every command the run started (and as which account), how each ended (exit
  code, also in hex) and after how long, what each printed, and winget's own log of each winget
  command (from that account's `DiagOutputDir`). An update run opened in History links to it
  ("Technical log"): it opens in Notepad.
- Windows: the updates from the PC's maker keep what they download beside that folder
  (`QacCoreLenovo`, `QacCoreDell`, `QacCoreHP`), where only administrators can change it. The
  uninstaller removes these too, also when the past checks are kept.
- Windows writes and reads every saved time the same way whatever the PC's regional format (a Thai or
  Persian calendar, "10.30"). A check whose folder is named in another calendar (up to 2.7.0) or for
  later than its file was saved (another time zone) is dated by its file; one saved while the clock was
  ahead is left out until that day. The reminder goes by the same dates.
- Mac: `~/Library/Application Support/Guard and Guide/` with the same layout.
- A saved check keeps the format it has always had (`"schema": "checkup/1"`, `phase`, an empty
  `visit` record), so every past check still loads in History.
- `updates.lastInstalled` of a Windows check is the day Windows' own monthly security update went in,
  from Windows' record of its packages (`Package_for_RollupFix`); the titles of the update history
  count only on a PC that has none there. Never .NET, Office, the servicing stack or the package that
  only prepares Windows 10 for paid updates (ESU): a recent date is read as "still gets fixes".
- When Windows gives no answer, the check does not make it a bad (or a good) one. While another program
  reads the licence there is none: `os.activated` is then missing. Without an answer in a minute,
  `backup.fileHistoryConfigured` is missing and `network.dns` and `network.shares` are null; the report
  says "Not checked: Windows did not answer". A search for updates that failed, or
  was only partly done and found nothing, has `updates.scanned` false and the reason in `scanError`;
  an error from Microsoft's server is not called "not connected to the internet", and a wrong date or time
  on the PC is said to be that.
- The check looks for waiting updates where the updates of this app do: at the update server set by a work
  or school, or at Microsoft when nobody manages the PC any more (a former work PC). On the Mac it asks
  Homebrew only for an administrator, as Updates does.
- Every path can be overridden for tests: `QAC_DATA_DIR` (both), `QAC_INSTALL_DIR`
  (Windows install folder), `QAC_APPS_DIR` (Mac, instead of /Applications),
  `QAC_AGENTS_DIR` (Mac, instead of ~/Library/LaunchAgents), `QAC_TASK_PREFIX` (Windows,
  scheduled-task name prefix for tests).

### Installed layout

- Windows: `C:\Program Files\Guard and Guide\` (admin-only writes, which matters because
  the app runs elevated): `Guard and Guide.exe`, `Uninstall Guard and Guide.exe`, `collect\` (the check and update scripts,
  `collect\update\` included), `qac\`, `qac.ico`, `LICENSE.txt`, optional `Windows 11\` (the unpacked
  files, for the Windows 11 upgrade). Start menu shortcut "Guard & Guide" (with the app's
  AppUserModelID `QAC.ComputerUpdater`, so notifications and the taskbar show the app), Apps &
  features entry with an uninstaller.
- Mac: `/Applications/Guard & Guide.app` (prebuilt; the scripts it uses are inside
  `Contents/Resources/`; every account on the Mac can open it, only the one that installed it can
  change it), LaunchAgent `com.qac.macupdater.reminder.plist` (for the person who
  installed it; the reminder is off for others on the Mac until they turn it on in Settings).
- The internal ids keep their first names (`QAC.ComputerUpdater`, `com.qac.macupdater`) so an
  upgrade finds the app it replaces.

### Reminder

- Windows: scheduled task `Guard and Guide reminder` at 10:00 every day, every week on the
  chosen weekday, or every month on the chosen day (run if missed), for any signed-in user (the
  installer's first page says it beside the box: "Everyone who uses this computer sees it."), not
  elevated: runs `"...\Guard and Guide.exe" --reminder`. Mac: the LaunchAgent runs the app's own
  program, `Contents/MacOS/Guard and Guide --reminder` (`StartCalendarInterval` Hour 10, with
  Weekday for weekly or Day for monthly; `AssociatedBundleIdentifiers` is the app's id, so macOS
  lists it under the app's name). When macOS does not take it, Settings (or the installer) says so and
  it is off.
- `--reminder`: exit silently if the reminder is off in `settings.json`, or the computer was
  checked recently: every day, a check that same day; every week, under 6 days ago; every month,
  under 25 days ago. Otherwise show a small, friendly notice "Time to check your computer" with
  **Check now** and **Not now**; it says how long ago the last check was, by the calendar
  ("yesterday", "12 days ago"), and that Settings turns the reminder off. Check now opens the app
  (on Windows through the exe, which asks for admin; on the Mac it also starts the check, in the app that is open or with `--check`). The
  Mac's notice is a process of its own, with no window or Dock icon: it goes when the person opens the app
  or the Mac restarts. Windows runs a missed reminder when the PC is
  next on; the Mac runs it on waking from sleep, but skips it if the Mac was turned off at that time.
  A notice that stays open looks again once a minute: the days it names stay right, and it
  closes once the computer was checked or the reminder was turned off.

### Windows host details

- `Guard and Guide.exe`: C#, built with the .NET Framework 4 `csc` (a build-and-hash test
  checks it is current), its own icon `qac.ico`, manifest asInvoker, relaunches itself elevated;
  if the person says No, it explains plainly that checking and updating need permission and
  offers to try again.
- Because the window runs elevated: nothing it runs or loads is read from a folder users can
  write to, and the library that writes the PDF (`PdfSharp.dll`, PDFsharp 1.50.5147, MIT) only when a
  report is saved; links open with `explorer.exe` so the browser is not elevated. PowerShell's modules too:
  `PSModulePath` is Windows' own folder, then Program Files, in that order (in Windows' usual order
  PowerShell adds the person's Documents folder again, for every new runspace and child process).
- `UpdateCore.ps1`, the scripts in `update\`, the app and the installer start programs directly, never by Windows' file types: a
  program without administrator rights can change what those start. An uninstaller runs as administrator only when nobody else can change
  it or another file that its commands name, and they name no program without its folder; winget then removes
  only what is installed for everyone (`--scope machine`). A program whose uninstaller others can change is not
  updated as administrator either: winget may run that uninstaller first.
  HP Image Assistant goes into Program Files, not HP's own `C:\SWSetup`, which anyone can change.
- A program of the whole PC whose uninstaller is missing (`Get-OtherRemoval`): Remove uses the uninstaller that is still in
  its folder (a Chromium browser's, Inno Setup's), else moves its folder to the Recycle Bin, never away for good. Only a
  folder below Program Files that no other program's entry, Windows Installer or this app uses, that has a word of the
  program's name, holds no driver, leads nowhere else and that only administrators can change. Never Microsoft's, virus
  protection, what Windows or devices need, or anything on a PC that a work or school looks after. What led to it (services,
  tasks, start-up entries, shortcuts) and its entry are deleted only once the folder is gone; when it cannot go, nothing is.
  When only the entry is left, that is taken out. It is never set to Remove for the person.
- Its registry entries go with it (`Get-ProgramTraces`), but only its own: an entry goes when it leads into the program's
  folders and nowhere else (services, firewall rules, start-up, "open with", App Paths, its registration as a browser, and
  its own key, `SOFTWARE\<maker>\<program>`). For that each place that it names is looked at (`Get-TextLeads`), in all
  of a key, and the command it runs (`Get-LineLeads`). One that also names something else, or that cannot be read or told
  for certain (an unknown variable, a link to another part of the registry), stays, and the log says so. Never what Windows
  or another program shares, what others can change, or a person's own settings of it. There is no general "registry
  cleaner", and there should not be one: those break things.
- First a copy of just what goes is saved in `removed\` in the data folder (`<date> <program>.reg`, an XML file for each task,
  each shortcut) and read back; without that copy nothing is removed. An entry that has changed since it was saved stays.
  To put it back: open the .reg file in Registry Editor (File, Import), and take the folder out of the Recycle Bin.
- What starts a program with Windows or at a sign-in goes with it however it is removed. It is looked up before the
  program's own uninstaller runs (`Get-ProgramStarts`), because after that nothing tells whose it was; what is left of it a
  few seconds after the uninstaller goes too, by the same rule and with a copy first. Only folders where programs are put
  count (Program Files, ProgramData, for a program of one account its AppData), and only when no other program uses them.
  For a program that does not say where it is, or is in another folder: what starts a file that the uninstaller deleted,
  when that file is the program's by a word that no other program on the PC has in its name (`Get-OwnWords`,
  `Test-OwnFile`); never what is Microsoft's. Other accounts of the PC can write some of these entries: what they name is only
  looked at on this PC's own drives, and never through a link.
- The window never waits for the report. A second runspace makes it: first the newest check ("Getting
  your report ready"), then all of them, for History ("Getting your past checks ready").
- While updates run the PC does not go to sleep by itself, Windows asks before it shuts down or
  restarts, and the window refuses to close. When a firmware update may still be finishing, it stays awake
  for one more hour while the app is open, and a run started within that hour offers no restart and does not
  start Windows 11 setup either, unless Windows was restarted since. Every report made within that hour, also
  of a past check or after the app was closed, says to leave the PC on, not to restart it.
- While updates run, and for two minutes after, a window that an installer or uninstaller opens comes to
  the front instead of opening behind the app. It takes the keyboard only from the app, and not while the
  person types there or within 3 seconds of a key pressed there. A program that starts again after its
  update (from Program Files, AppData, the folder in its uninstall entry or the one its Start menu shortcut
  leads to), and a web page that an uninstaller opens, are left alone. Meanwhile the line under the program's name says
  "It has a window open. If it asks you something, answer it there."
- With the keyboard or a screen reader: a new page takes the focus with its name (unless the sidebar has
  it), a question box keeps it until it is closed, also after a look at another page (Esc is its "No", and
  the arrow and page keys scroll a long one), and gives it back, every control says what it is for, what
  does not show (another page, a closed box) is not given to a screen reader, and
  what changes by itself is said (a check or a look for updates that starts or ends, updates that end, a
  report that is ready, a saved note).
- No console window ever, taskbar identity `QAC.ComputerUpdater` and the app's icon.
- The update screens run in the window's own process and WPF thread:

```powershell
. '<install>\collect\Update-Windows.ps1' -EmbedIn $contentControl -OwnerWindow $window `
    -DataDir $dataDir -AppRoot $installDir -OnFinished { param($result) ... } -OnBusy { param([bool]$busy) ... }
```

  It returns at once, puts the whole update UI (choose, confirm, work, done) into
  `$contentControl`, shows "Looking for updates" while it gathers (never freezing the window), uses
  `$window` as the owner of its dialogs, calls `-OnBusy` when work starts and ends (the window then
  refuses to close), and calls `-OnFinished` with `@{ run = <the run object>; restart = [bool];
  powerHold = [bool] }` (powerHold: a firmware update may still be running, so no restart for an hour)
  when the done screen's main button is pressed (the window then checks the computer again).
  Programs ignored in earlier runs in `$dataDir\update.json` are shown as Keep, with "Won't be
  suggested again." (the row's ... menu suggests it again).
- A finished check throws away a list of programs to update that was made before it, unless updates run or
  their last page waits for an answer: what the person removed meanwhile would still be in it.
- The report's buttons (`attention[].fix`, `QacFix.ps1`): only in the newest report, one per card, after the advice.
  Each opens the question box with a list. Beside each website is the choice **Block** or **Keep**, beside each extension
  **Remove** or **Keep**: the same control as on the Updates page (the app has no check boxes in lists), on Block and
  Remove at first, because the app suggests it. What the person keeps is remembered (`kept.json`): the next checks do not
  suggest it again, and its line in the full report has **Change what you keep**. What is done is not asked for again.
  The work is done by `collect\Fix-Windows.ps1`, a hidden child with the
  app's rights that is told what to do on its standard input. Then the card says what was done, until the next
  finished check. For the person at the screen only (another account's items are named, with who can change them).
  - **Notifications** (Chrome, Edge, Brave): `Fix-Browser.ps1` runs as the person, without administrator rights. It closes
    the browser as Windows does before a restart, changes only the `setting` numbers of the chosen websites from 1
    (allowed) to 2 (blocked) in each profile's `Preferences`, checks that nothing else differs, reads the file back, and
    opens the browser again with every window and tab. A browser that does not close: nothing is changed.
  - **Extensions**: no program can remove one, only the person in the browser. For the ones to remove, one after the other,
    the browser opens on that extension's own page (its address is typed into a new window, which is used for the next one
    too). The app notices when the extension is gone, and goes on to the next.
  - **Protection**: blocking of unwanted apps, real-time protection, new virus lists, SmartScreen for apps and files, and the
    firewall, with Windows' own commands; "on" is said only after the setting was read back. A policy is left alone.
    Tamper protection can only be turned on by the person: the button opens that page of Windows Security.

### Mac host details

- Built from `apps/mac/` source by `apps/mac/build-app.sh` on a Mac, ad-hoc signed
  (`codesign -s -`), committed prebuilt with a source-hash test (as the Windows exe is). Must run
  on macOS 10.12 (Sierra: 2009-2012 Macs) through the newest, Intel and Apple Silicon; check the
  binary's minimum version with `vtool`/`otool`. The build stops on any call 10.12 lacks that is
  not inside an `@available` check, and the JavaScript it runs (`engine.js`, `kb.js`,
  `password.js`) must parse as ES2017 (Safari 10.1, the JavaScriptCore of macOS 10.12.6). The
  installer stops on an older Mac with a plain explanation.
- A release is signed by `apps/mac/sign-release.sh`: the app first, notarized and with its own ticket
  stapled, then the installer around it, so a Mac can check both without the internet. The installer
  signs nothing: an app whose seal is broken is not installed, and the download mark goes only when
  Gatekeeper accepts the app.
- The copyright line (Get Info) of the app and of its installer has the year of the version's release
  date, as the sidebar has (`build-app.sh`, `tools/set-version.js`).
- The uninstaller removes the app first. When another account installed it, it asks once for an
  administrator's password; without it the app and everything else stay, and it says so.
- When the app is open in another account on the Mac, the installer and the uninstaller stop before they
  change anything, and say so (as on Windows). In this account they close it.
- Runs as the person; admin steps ask through the Mac's own password prompt.
- `update-mac.sh` and `assess-mac.sh` run without opening their own windows. Meanwhile the Mac does
  not go to sleep by itself, and the sidebar and the menus wait.
- Works from the keyboard and with VoiceOver: every row, switch, page of the sidebar and button is
  reached with Tab (with the Mac's keyboard navigation on) and pressed with Space, shows where the
  keyboard is, and says its name and its value. The arrow and page keys scroll the page (an arrow opens
  the list that has the keyboard). With the
  Mac's Increase contrast on, edges are drawn darker.
- Each app has Update, Remove and Keep, as on Windows; its ... menu has **Don't suggest it again** and
  **Suggest it again**. One that is not suggested any more shows Keep and "Won't be suggested again".
  In the plan and in `update.json` that is the action `ignore`; suggested again, it is in the plan
  with the action `keep`.
- **Update** is there whenever a newer version can be put in place. Where Homebrew cannot do it (it is not
  there, its switch is off, or the app comes as an installer package), the new version comes from the
  app's own maker: the address and SHA-256 are those of Homebrew's public list, over https only. Before
  anything is touched, the download must be the same app (bundle id), signed by the same company
  (Developer ID team) as the one that is there, newer, for this macOS and processor, and accepted by
  macOS. The old app goes to the Trash, and is put back if the new one cannot take its place. An installer
  package runs in macOS's own installer after macOS's own password window; it is checked again as root,
  on a copy only root can change, and must be the very package that was checked before. For a person who
  may not change Applications, macOS asks for an administrator's name and password, and the new version is
  checked again as root in the same way; only the owner of the old app may change the files of the new one.
  An app that is not signed is not updated this way.
- Homebrew comes first: where this Mac can have it, it is installed when an app needs it (on by default) and
  does the updates. If it could not be installed (the password request was cancelled, the download failed), each
  app gets the same new version from its maker instead. Homebrew's own installer is only for Apple silicon and
  macOS 15 or later: other Macs always use the makers' downloads.
- An app with a newer version that cannot be put in place here updates itself: it has **Show in Finder**.
- A program that is gone but still starts with the Mac (its files in `/Library/LaunchAgents`,
  `/Library/LaunchDaemons` or the person's own `LaunchAgents`) can be removed: those files are stopped
  and go to the Trash. Removing an app, with Homebrew too, takes its own such files along (`own_start`): those that run
  something in the app or open it, have the app's identifier for a name, or say that they belong to it; also a helper that
  the app brings along in the folder macOS has for them, signed by the same maker, when there is no other app of that
  maker. Never one that names something of another app, or that another app with the same or a better fitting identifier
  needs, in anyone's Applications folder. The app
  also leaves the list of what opens at login (System Settings, General, Login Items; `--login-items` of the app's own
  program, QacLoginItems.m, which works from macOS 10.12 on and asks for nothing). Those of the Mac need its password,
  in macOS's own window; the person's copy goes to the Trash before that, so root only stops and removes. Nothing of Apple's, and nothing outside those three folders, is ever taken.
- Homebrew downloads an update before it touches the app; an app opened again meanwhile is waited for
  like any open one. Skip stops a download. While Homebrew changes or removes an app the row has no
  Skip (its progress lines have `noSkip`), because stopping then could leave the app missing.
- Homebrew removes all the apps of a package together, and everything in a folder that it installs
  (SketchUp): the row and the question before the start name the others, and none of them is updated
  in the same run. An app that came in an installer package (Office, Zoom) is not changed by Homebrew,
  which would need the Mac's password: it is updated with its maker's package, or with Microsoft
  AutoUpdate, and goes to the Trash alone.
- A new main version of an app that is paid for by version (`PAID_MAIN` in `mac-update/helper.js`)
  starts on Keep, and its row says that it may need a new licence.
- When some apps could not be compared with their newest version, or Homebrew gave no answer, the page
  says "No newer versions found", never that everything is up to date. A browser whose newest version
  does not run on this macOS says whether a newer one than it has still does.
- Without internet the page waits: Check again (the web proxy of this network is read again), Cancel,
  or Go on anyway, for a network whose proxy is in an automatic proxy file.
- A check saved while the clock was ahead is left out until that day, as on Windows.
- A check whose file is older than its name (made before flying west) goes by its file's time. The updates
  work from the check the app shows.
- An app that was ended in the middle of the updates leaves their work folder until the script has saved
  what it did; a later start removes it.
- The report's buttons (`attention[].fix`, `apps/mac/src/QacFix.m`): the same lists, words and choices as on Windows, in a
  sheet on the window, for the browsers of the account that is signed in.
  - **Notifications** (Chrome, Edge, Brave): the browser is asked to quit, never forced. `app/browserfix.js` finds the
    `setting` numbers of the chosen websites in each profile's `Preferences` and changes only those; the app compares the
    old and the new text byte by byte, puts the new file in place in one step, and reads it back. Then the browser opens
    again with its tabs. One that does not quit: nothing is changed.
  - **Extensions**: the browser opens on that extension's own page (`open -a`), in the right profile. The person presses Remove
    there. The app sees that the extension's folder (Firefox: its line in `extensions.json`) is gone, and goes on.
  - **Protection**: `apps/mac/qac-protect.sh` turns on the firewall, Gatekeeper and automatic updates. macOS asks for an
    administrator's password in its own window; what then runs is fixed text, with nothing from outside in it. "On" is
    said only after the setting was read back.

### What the installers copy

- Windows: `Guard and Guide.exe`, `Uninstall Guard and Guide.exe`, `qac.ico`, `LICENSE.txt`, `collect\` (Assess-Windows.ps1,
  WindowParts.ps1, Update-Windows.ps1, UpdateCore.ps1, UpdateWindow.ps1, FixParts.ps1, Fix-Windows.ps1, Fix-Browser.ps1, rules.json, `update\`),
  `qac\shared\` (kb.json, password.json, lessons.json), `qac\windows\` (without `bin`), `qac\install\` (the
  four scripts of the installer and the uninstaller). The list is `tools/qac-build/windows-payload.ps1`, and
  `tools/qac-installer/build.ps1` adds the uninstaller's program; the installer exe carries all of it.
- Mac: the prebuilt `apps/mac/bin/Guard & Guide.app`, which already holds what it needs
  (`app/engine.js`, `app/kb.js`, `qac/shared/lessons.json`, `collect/assess-mac.sh`,
  `collect/update-mac.sh`, `collect/mac-update/`) in `Contents/Resources/`, with the licence
  (`LICENSE.txt`).
- The apps start with: Windows `Guard and Guide.exe [--reminder]`; Mac
  `open -a "Guard & Guide" [--args --check]`, and for the reminder its own program with `--reminder`.

## Rules

- Nothing in a browser's folder is read or changed except what the check and the report's buttons need, and nothing
  is changed in a browser that is open.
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

- Someone with an account on the PC can make the folder `QacCoreHP` or `QacCoreLenovo` in ProgramData
  first. That folder is refused on purpose, so the maker's own step then stops until an administrator
  deletes it (Windows Update still brings drivers). Nothing runs with more rights. Later: use a folder
  of another name.
- The Save report dialog runs elevated and works as a file browser with admin rights (it opens in the
  person's own Downloads, with a separate admin account too, also where they moved it, but then never on
  a server). The person already has those rights.
- Mac: the app's test hooks (environment variables) stay in the shipped app; they only affect the
  same user, who can already do anything they allow.
- History's "Technical log" link opens Notepad elevated (the log is in the admin-only data folder),
  so Notepad's Open dialog also browses with admin rights. As with Save report, the person already
  has those rights.
- Medium: .NET reads `<name of the installer>.config` beside the downloaded installer before the
  installer's own first line, and it can name a DLL there. Someone who can write to that folder (a
  shared folder, a USB stick, a child's Downloads) could have their own code run as administrator when
  the person chooses Yes. The signature does not cover that file, and nothing inside a .NET program can
  prevent it. Start the installer from a folder that holds nothing else. Later: an MSI, or a small
  native starter. (The installed app is safe from that file: only administrators can write to its folder.)
  The person's own environment variables can name such a DLL too (`COR_ENABLE_PROFILING`, `COR_PROFILER`),
  and any program they run can set those. That reaches the installed app and its uninstaller as well; the
  PowerShell that they and the installer start never gets them. Later: the same small native starter.
