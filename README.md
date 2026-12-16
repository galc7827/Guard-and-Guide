# Computer Check-Up Kit

Before-and-after check-ups for friends' and family's PCs and Macs, with a friendly report you can email as a PDF.

Everything lives on **one USB stick** that works on both Windows PCs and Macs:

- **Start Check-Up** runs on the computer you are checking. Its BEFORE and AFTER check-ups only *read* settings and save what they find on the stick; they change no settings and install or upload nothing. Its optional **UPDATE** step, in between, updates and removes the programs you pick and installs system updates, then records what it did for the report.
- **Check-Up Reports.html** opens in any browser, offline. It lists every computer you have checked, and turns a before-and-after pair into a report: what changed, a score for each, plain-English recommendations, ready to email as a PDF.

## What's on the stick

| Path | What it is |
|---|---|
| `Start Check-Up (Windows).exe` | Double-click on a Windows PC (Windows 7 or newer; Windows 7 needs .NET Framework 4) |
| `Start Check-Up (Mac)` | Double-click on a Mac (OS X 10.9 or newer, Intel or Apple silicon). It is a small app (`Start Check-Up (Mac).app`; Windows shows it as a folder: copy it as it is) |
| `Check-Up Reports.html` | Open to see saved check-ups and make reports |
| `Check-Ups/` | Saved check-ups, one folder per computer (created on first run) |
| `QAC Computer Updater/` | The app to install on a Windows PC for its owner to use later: double-click **Install QAC Computer Updater** (see [QAC updater apps](#qac-updater-apps)) |
| `QAC Mac Updater/` | The same for a Mac: open **Install QAC Mac Updater** |
| `Read Me First.txt` | Those steps in a few plain lines |
| `app/`, `collect/` (hidden) | The report page's code, the check-up scripts and the update step |
| `Windows 11/` (hidden once it holds the files) | Optional: the Windows 11 ISO, or its files unzipped, for upgrading Windows 10 PCs (see the note inside) |
| `QAC helper.json` (hidden) | Optional: your name and how to reach you, for the QAC apps' **Need a hand?** box |

The folders and files nobody has to open are hidden, on Windows and on a Mac alike, so the stick shows only the seven things above; inside the two QAC folders only the installer shows. To see the hidden ones: in File Explorer, *View > Show > Hidden items*; in a Finder window, press Command-Shift-period. The worked examples (`samples/`) and the command-line tools (`tools/`) stay in this folder; they are not needed on the stick.

## Setting up the stick

1. Format the stick as **exFAT**. Both Windows and macOS can read and write it. (Macs can only read NTFS sticks; if the stick can't be written, the Mac saves to *Desktop > Check-Up Kit* instead and tells you.)
2. In PowerShell in this folder, run `powershell -ExecutionPolicy Bypass -File tools\qac-build\make-stick.ps1 -Out F:\` (with your stick's drive letter). It copies the kit and both QAC folders onto the stick, removes what older versions put there and nobody needs (`tools`, `samples`, `README.md`, the old `.cmd` and `.command` launchers), writes **Read Me First.txt** and hides the rest. It never changes `Check-Ups`, `QAC helper.json` or the Windows 11 files, and run again it updates the stick in place.

### A stick for someone else

Use an empty stick (formatted as above). Your own check-ups and details never go on it, and the script refuses a stick that is not empty, so none of your data goes with it by mistake. A hidden `.qac-stick` file records which kind of stick it is, so running the script on it again updates it as the same kind.

- **For another technician:** `... make-stick.ps1 -Out G:\ -For Technician -From F:\ -Windows11 -HelperName "Sam Lee" -HelperContact "sam@example.com"`. They get the whole kit with an empty **Check-Ups** folder for their own check-ups, both QAC installers, the Windows 11 files from your stick (`-Windows11`), and their own name and phone or email in the apps' **Need a hand?** box (or leave out `-HelperName` and `-HelperContact`; their Read Me First then tells them to set it in the app's Settings). `-Apps Windows` or `-Apps Mac` gives a technician only what they use for that kind of computer.
- **For a person you help (an end user):** `... make-stick.ps1 -Out G:\ -For Owner -From F:\ -Owner "Pat Smith" -Apps Mac`. They get only the QAC app's installer for their computer (`-Apps Windows`, `Mac` or `Both`), your `QAC helper.json` so their app shows you as the one to ask, and with `-Owner` the check-ups of their own computers, with **Check-Up Reports** to open them. A computer goes on it only if every owner name saved with it is that person, so a computer that changed hands, or has no name, stays off. A name that matches nobody changes nothing and lists the owner names on your stick. Once installed, the app keeps their own reports on their computer. `-Windows11` adds the Windows 11 files for a later upgrade of a Windows 10 PC.

## How to do a check-up

1. **Before you touch anything**, plug the stick in and double-click **Start Check-Up**. The check-up window opens:
   - **Windows:** `Start Check-Up (Windows)`. Windows asks whether to let **Computer Check-Up** make changes: click **Yes** for the most complete results (with **No** it still works, with fewer details, and the update step is not available). No black window appears.
   - **Mac:** double-click `Start Check-Up (Mac)`. If macOS asks whether Start Check-Up may access files on a removable volume, click **Allow**. No admin password is needed, and no Terminal opens: the check-up window is its own app, **Computer Check-Up** (in the Dock while it is open), and closing it ends the check-up. It works the same on Intel and Apple silicon Macs, without Rosetta. On some older Macs a part of macOS the kit uses (JavaScript for Automation) cannot start, usually because Apple's part for iPhones and iPads (MobileDevice) was replaced with one made for a newer macOS. The window still opens and says so. BEFORE and AFTER work, but browser extensions and program updates are not checked and the update step cannot run. The report lists it under **Damaged parts of macOS**, with how to fix it.
   - **No internet?** The window checks first and says so plainly: connect to Wi-Fi and press **Check again**. BEFORE and AFTER also work without the internet (**Continue without internet**), but then they cannot look for system and program updates; the update step needs the internet.
2. **BEFORE check-up** is already chosen. Type the owner's name and a nickname for the computer (e.g. *Pat's laptop*); both are optional and kept for next time. Click **Start BEFORE check-up**. It takes from a few seconds to about 6 minutes, most of it asking for available updates; the window shows each step as it goes. At the end it shows a short look at what it found: click **Open the report** to see what needs fixing.
3. Do your work: updates, cleanup, settings, removing junk. For updates and removals, click **Update and clean up** (see [The update step](#the-update-step)).
4. When you are finished, choose **AFTER check-up** (open **Start Check-Up** again if you closed the window: it recognizes the computer by its serial number and suggests AFTER). It scans everything again. You can run AFTER as many times as you like: each scan is kept, and the report page shows what changed since the scan before, so you can catch anything missed before you leave. The report compares the two scans by itself: updates installed, programs removed or updated, settings fixed, and what is still recommended. Under **Other work you did** you can add work a scan can't see (cleaned the fans, ran a malware scan, showed the owner how to spot scams), one per line; it is optional. Then click **Open the report** for the before-and-after report.

If the window cannot open on a Mac (OS X 10.9, or something on that Mac stops it), the same choices come in ordinary Mac dialogs instead: pick the step, type the names, and the check-up runs with a **Stop** button, then offers **Open the report**. On Windows, if the window cannot open (Windows 7 without PowerShell 3), simple Windows message boxes run the same steps.
5. In the report page: check the names, untick anything you don't want in the report, add notes and recommendations. Under **Sign-in password**, tick which criteria the password you typed meets (length, hard to guess, not reused, not written near the computer, kept private); the report then says whether it is strong enough and recommends a better one if not. Only the ticks are kept, never the password. Then:
   - **Print / Save as PDF** and choose "Save as PDF" as the printer: this is the file to email.
   - Or **Download report (.html)**, which opens in any browser.
   - **Email text** gives a short message to paste into your email with the PDF: what you did, the next steps, and when to do the next check-up.
   - Your ticks and notes are remembered in that browser. **Save work** writes them to a file, for finishing on another computer with **Open saved work**.

You can also make a report from just a BEFORE check-up, as a quick assessment with recommendations.

### The update step

Choose **Update and clean up** after the BEFORE check-up. The update window opens and walks through it: **Choose**, **Update**, **Done**. When it closes, the check-up window shows the next step.

- **Programs:** every program with a newer version, and every program the report would question (unwanted, not needed, outdated, remote-control apps, unknown makers), each with **Update**, **Remove**, **Keep** or **Ignore** (leave it as it is and stop suggesting it: Ignore is remembered for that computer, and the report lists those programs as left by choice). It starts with the report's advice: *Remove* for unwanted and unneeded programs, *Update* where there is a newer version, *Keep* for the rest, which you decide on with the owner. **All programs** lists everything installed, for the PC and for each signed-in account, so you can remove anything else; **Search** finds one by name. Drivers and runtimes (Visual C++, .NET and the like) are marked *System*; Microsoft Edge and WebView2 cannot be removed here, and a program installed only for an account that is not signed in says to sign in as that account. A *Ready to start?* box lists every removal and update by name before anything happens.
- **Windows:** program updates use winget (`winget upgrade`, silently), the way WTS PC Care does: it refreshes winget's catalog first, waits while another installer is running, never closes an open program unless you press **Close it for me** (it says when the program may be hidden in the tray, next to the clock, and goes on as soon as it is closed; after 2 minutes it tries anyway), tries once more after the others when a failure can clear (another installer, no connection, the program open), and checks afterwards that the new version is really installed (a program that updates itself, like the EA app, is marked to open and finish updating there, not as a failure). While a program updates, its row shows **Download**, **Prepare** and **Install**, a progress bar and the time so far, so you can tell it is still working; the **⋯** button beside a running or waiting program skips it (or skips it and ignores it from now on). Windows, Office and driver steps cannot be skipped once running, since stopping them part-way can harm the PC. The window checks the internet first and says plainly when the PC is offline or loses its connection. Removals work for any program, with or without winget: winget when it knows the program, otherwise the program's own uninstaller: silently for Windows Installer (MSI) programs, Inno Setup (always fully silent, so no message box can hold it up), a quiet uninstall command the program lists, NSIS and Chromium-style uninstallers, and programs winget installed as a single file ("portable"), which winget removes; any other uninstaller opens on screen for you to click through. A removal only counts once the program is gone from the installed list. Programs installed for one account are updated and removed as that account, without administrator rights, and only while that account is signed in. If winget is missing or broken, it asks before repairing it with WTS PC Care's repair (which installs Microsoft's App Installer, after a restore point), and the repair is listed in the report. Windows, Office and driver updates are stopped after 2 hours if they have not finished. What was done is saved after each item, so it is kept even if the PC loses power part-way. A restore point is always made first, and nothing is updated, removed, repaired or installed until Windows confirms it has a new one (Windows' once-a-day limit is lifted for that moment and put back; System Restore is turned on for drive C: if it was off). If none can be made, nothing else runs and the window says why and what to do. Windows updates, Microsoft Office updates and Dell, HP or Lenovo drivers, BIOS and firmware use WTS PC Care's own update scripts (in `collect/update`): the maker's tool is installed if it is missing, and BIOS and firmware wait while BitLocker is on or a restart is pending. On a PC from any other maker (Acer, ASUS, MSI, Surface, a home-built PC and so on), the window says plainly that its drivers and BIOS are not updated by a maker's tool here: most drivers come through Windows Update, and a BIOS update is left to the maker's support website or app. On Windows 10 it can also start the **upgrade to Windows 11**: put the Windows 11 ISO, or its files unzipped, in the stick's `Windows 11` folder; it runs Windows 11 setup last, after everything else, and you click through setup, which restarts the PC. On a PC that meets Windows 11's requirements it is the normal setup. On one that does not, the window says it is not officially supported but will be installed, lists why and the risk (it may not get every future update), and asks again before turning it on; only then does it use `setup.exe /product server`, which skips the hardware check. The upgrade needs a 64-bit Windows 10, a processor with SSE4.2 and about 30 GB free.
- **Mac:** program updates use Homebrew (`brew upgrade`, for programs Homebrew installed) and Microsoft AutoUpdate (Office, Teams, Edge and other Microsoft apps), the way WTS Mac Care does: it never closes an open app unless you press **Quit it for me**, which asks the app to quit politely (an app with no window may be in the menu bar; after 2 minutes it is skipped) and checks afterwards that the new version is really there. Every other app is listed too, with its newer version if there is one (from Homebrew's public list of apps) and how it updates: from inside the app, the App Store, Adobe Creative Cloud or Microsoft AutoUpdate. Removed apps go to the Trash through Finder (Homebrew's own are uninstalled by Homebrew); Apple's own apps cannot be removed. macOS and App Store updates are left to Software Update and the App Store, which the step opens for you to install there. It never types a password and never restarts the Mac: if Finder or Software Update asks for the Mac's password, you type it. The same **Ignore** choice, **⋯** skip button, time so far and internet check are there. Needs OS X 10.10 or later.
- Nothing restarts without asking: when updates need a restart, the Done screen offers **Restart now** or **Restart later**. Restart now restarts as the Start menu does, so a program with unsaved work can still stop it.
- What happened is saved in the visit folder as `update.json` and shows in the report: programs updated and removed, system updates installed, and anything that could not be done (with the reason). Run the step again any time; each run is added. A damaged `update.json` is kept beside it as `update (unreadable <date>).json`, never overwritten.
- Then choose **AFTER check-up** as usual. If something in the update step did not work, the check-up window says what, and suggests **Try the update step again** (for example once the PC is back online); a run that was stopped before anything changed is not counted as done.

### What the report shows

It is written for people who aren't computer-savvy, and for black-and-white printers: every result has its own icon shape and a word (a filled circle with a tick for *Good*, a triangle for *Needs attention*, an octagon with a cross for *Problem*, a circle with an *i* for *Note*, a dashed circle for *Not checked*), so nothing depends on color. Windows reports carry the Windows logo and Mac reports the Apple logo; a Mac report also shows that Mac model's own picture, and programs and web browsers show their real icons.

1. **The short version:** how the computer is doing, the score at the first check and now (serious problems, such as a system that no longer gets security fixes, no working virus protection or a failing drive, hold the score down however good the rest is, and the report says what holds it down), how many problems were found, fixed and left, and when to do the next check-up (in 6 months, or 3 when important steps are left).
2. **Is it up to date?** The system at the first check, now, the newest this computer can run, and what new computers run, then two plain answers: was everything updated as far as this computer allows, and is that as up to date as a new computer? Below that, waiting updates, the last update and each web browser, before and now.
3. **What I did**, then the **Recommendations**, numbered, most important first, with steps.
4. **What I checked:** every check with a one-line explanation of what it means, at the first check and now, marked *Fixed* where it was fixed.
5. **Programs to look at:** unwanted, outdated, unusual or risky programs and browser extensions, with their icons, why each was flagged, and whether it was removed.
6. **Staying safe** tips and the **Computer details**.

**Unusual programs:** besides known junk ("cleaners", driver updaters, toolbars, adware browsers), remote-control apps and outdated software, the check-up flags programs that match common junk patterns (registry cleaners, coupon extensions, crypto miners, free VPNs, torrent programs) and programs whose maker is unknown: no publisher listed on Windows, or not signed by a known developer on a Mac. Unwanted ones are recommended for removal; unusual ones are recommended for removal unless someone uses them.

**Web browsers:** in Chrome, Edge, Brave and Firefox, the check-up lists every browser extension (the full list is in **Computer details**, by browser) and questions ones that change the search engine, home page or new tab page, or match common junk (coupon, PDF converter, weather and video downloader extensions). It also lists the websites allowed to show notifications, which is how most fake virus warnings appear, and an unfamiliar search engine. On Windows run as administrator, every account's browsers are checked and each finding names the account; on a Mac, the account running the check-up. It also checks whether web traffic is sent through a proxy or redirected by the hosts file, as adware does.

**Program updates:** on Windows 10 and 11 the check-up asks winget (Microsoft's app installer, built into Windows) which programs have newer versions. On a Mac it asks Homebrew about the programs Homebrew installed, when it is there, and compares every other app (except Apple's own and App Store apps) with Homebrew's public list of apps and their newest versions, downloaded from formulae.brew.sh (nothing about the Mac is sent), so Macs without Homebrew are checked too. The report lists them and recommends updating: Homebrew's with `brew upgrade`, other apps from inside the app, the App Store or the maker's website. Only winget's own catalog is used (no Microsoft Store terms are accepted), and Homebrew refreshes its catalog as it does whenever it is used; nothing is installed or changed. Without an internet connection the report says the check could not be made. `-SkipUpdateScan` (Windows) and `--quick` (Mac) skip this along with the system update check.

**Network:** the Wi-Fi's security type (open, WEP and old WPA are flagged) and signal strength where the computer is, DNS set by hand to an unknown service (a sign of adware), and, on Windows, folders shared on the network (a whole drive or the Users folder is flagged). Wi-Fi passwords are never read. Windows 11 only shows Wi-Fi details when location is turned on; otherwise the report says it was not checked.

**Several scans:** when a visit has more than one scan, the report page lets you choose which two the report compares (normally the first and the latest), and shows what changed between the last two scans: fixed, new problems, and what still needs attention. When the computer had an earlier visit, it also shows what slipped since then (settings undone, new junk, programs added), and the report includes a short **Since the last check-up** part (untick it under options to leave it out).

**Administrator accounts:** the report lists each administrator account and when it was last used. One not used for about 6 months (or never signed in to) is recommended for removal or for changing to a standard account, but one administrator is always kept: the one in use, or the most recently used. Accounts added during the visit are not flagged. Windows uses the account's last sign-in and its profile's last use; a Mac uses its login records, which only go back so far (the report says "no sign-in since" that date).

**Repair or replace?** When an older computer needs several costly fixes, or its system is running out of security updates, the part-by-part suggestions become one recommendation that weighs repairs against a new computer.

### Finding a check-up later

Open **Check-Up Reports.html** on the stick (on any computer). It lists every computer and visit, newest first, with a search box. Click **Open** to load one. Each visit folder also has an **Open report.html** shortcut.

**Several computers for one person:** computers with the same owner name are grouped in that list. **Report for all** makes one report for all of them: a cover page comparing the computers (score, condition, how up to date, most important next step), then each computer's own report, using the choices you made for each one in this browser. Print or download it with the usual buttons.

Files are kept like this, so they're easy to find or copy by hand:

```
Check-Ups/
  Pat's MacBook Pro - C02TEST0DH2/      computer name and serial number
    2026-12-13 1405/                    one folder per visit
      before.json   after.json          the findings
      Open report.html
```

Renaming the computer doesn't matter: it is matched by serial number. Running BEFORE again starts a new visit; running AFTER again keeps the earlier AFTER file as "after (replaced ...)".

### Safety copy

The BEFORE findings are also kept on the computer itself (`/Users/Shared/Check-Up Kit` on a Mac, `C:\ProgramData\Check-Up Kit` on Windows) until the AFTER check-up. If the stick is lost or a different stick is used, the AFTER run puts the BEFORE file back. The copy is deleted after a successful AFTER check-up saved on the stick.

### If something goes wrong

- **Windows says it protected your PC (SmartScreen):** click *More info*, then *Run anyway*. If the kit came from a download or a zip, right-click the zip, choose *Properties*, then tick *Unblock* before extracting.
- **The stick can't be written** (locked, full, or NTFS on a Mac): the check-up saves to *Desktop > Check-Up Kit* on that computer instead, with its own copy of the report page. Copy that `Check-Ups` folder onto the stick later.
- **Mac says Start Check-Up cannot find the rest of the kit:** set up the stick again (see [Setting up the stick](#setting-up-the-stick)), so the hidden `collect` folder is beside the app. If the kit was downloaded on that Mac, drag the app out of the kit's folder and back in once.
- **Mac says Start Check-Up cannot be opened:** this only happens when the kit was downloaded on a Mac rather than copied from a Windows PC. Open **System Settings > Privacy & Security** and click **Open Anyway** (on older macOS, right-click the app and choose **Open**).
- **Mac asks whether Start Check-Up may control Finder, or change apps (App Management):** click **OK** or **Allow**; the update step needs it to update and remove the programs you chose.
- **Mac update check is slow:** it gives up after 4 minutes and notes that updates were not checked.
- **Some items say "Not checked":** normal when the check-up isn't run as admin (Windows), or on Macs set to a language other than English, or when macOS privacy settings block a detail (for example Time Machine on 10.14 and newer). Waiting updates and program updates say "Not checked" when the computer is offline, with the reason. The report only shows what was actually found.

### Options for the scripts (optional)

Run without options, they show the text menu and ask everything; **Start Check-Up** opens the window instead (`-Start` on Windows, `--gui` on a Mac). For scripting:

- Mac: `bash collect/assess-mac.sh pre|update|post [--owner NAME] [--nickname TEXT] [--note TEXT ...] [--quick] [--no-open] [--data DIR]`; UPDATE also takes `--dry-run`, `--plan-file FILE` and `--list-only` (`bash collect/update-mac.sh --help`); with no phase, `--start` opens the window and `--gui` does too, with Mac dialogs instead of the text menu if it cannot open (`--help` lists the options used by the window and the tests)
- Windows: `collect\Assess-Windows.ps1 -Phase pre|update|post [-Owner NAME] [-Nickname TEXT] [-Notes TEXT] [-SkipUpdateScan] [-NoOpen] [-DataDir DIR] [-BackupDir DIR]`; `-Start` opens the window (`Get-Help` on the script lists the options used by the window and the tests)
## Command line (optional)

Requires [Node.js](https://nodejs.org/) 18 or newer.

```
node tools/make-report.js --pre before.json --post after.json --client "Pat Jones" --tech "Your name" --pdf
node tools/make-report.js --sample mac --pdf
node tools/make-report.js --sample all --pdf      # one report for both sample computers
npm test
```

`--pdf` uses Edge or Chrome in the background to save the PDF. Run `node tools/make-report.js --help` for every option.

## QAC updater apps

For the people you help, to keep their own computer up to date and safe between visits: **QAC Computer Updater** (Windows 10 and 11, 64-bit) and **QAC Mac Updater** (macOS 10.12 Sierra or newer, Intel and Apple silicon). They are the check-up and update steps of this kit, made into an installed app with one window, in the QAC look (the green Queen Anne Circle street sign; `qac/DESIGN.md`):

- **Overview:** the score and grade, what needs attention and what to do, buttons **Check my computer** and **Update now**, and the full report of the latest check.
- **Updates:** the same update step as the kit (programs Update, Remove, Keep or Ignore; Windows or macOS updates; Office; drivers; Windows 11). When it finishes, the app checks the computer again by itself and shows what changed.
- **History:** every check and update run, each with its report and what changed since the one before.
- **Password strength:** a password checker that teaches, in plain words for adults who are not technical. As you type, a meter and a lock show how strong it is (very weak, weak, fair, strong, very strong), a sign shows how long a fast password-guessing computer would take, a checklist (12 characters or more, not a common password, no easy patterns, a mix of characters) and what makes it easy to guess (a common word, a name, a year, `1234`, `qwerty`), and one next step. Below: examples to compare and good password habits (passphrases, one password per account, password managers, two-step verification). Nothing typed is saved, logged or sent anywhere; the box is hidden until **Show** is pressed and is cleared when you leave the page.
- **Learn about AI:** tells the person about the Government of Canada's free online course "AI for All: Essentials for Canadians" (six chapters, English or French; what each covers), with a button that opens it in their web browser. "Is it really from the Government of Canada?" answers with a button to the government's own page on canada.ca that lists the course, and how to recognise a government website (it ends in canada.ca or gc.ca). It also links the free courses for students and teachers. The buttons only open those websites; nothing is sent. Words and links: `qac/shared/AI.md`.
- **Settings:** the monthly reminder (on or off, which day), **Save report** (a file they can send you themselves), **Who to ask for help** (the name and phone or email in the **Need a hand?** box; change or remove it here), about, and how to uninstall.

**Installing it during a visit:** on Windows, open the stick's `QAC Computer Updater` folder and double-click **Install QAC Computer Updater**, then click **Yes** when Windows asks. It installs to Program Files with a Start menu entry, an entry in Apps & features to uninstall it, and the monthly reminder; on a Windows 10 PC it offers to copy the stick's Windows 11 files so the upgrade can be done later. On a Mac, open `QAC Mac Updater` and then **Install QAC Mac Updater**; the app goes into Applications, with the monthly reminder. Installing again updates it and keeps its checks and settings. To show your name and how to reach you in the app's **Need a hand?** box, put a file `QAC helper.json` at the top of the stick before installing, for example `{ "name": "Alex Example", "contact": "alex@example.com" }`, or type them in the app's Settings under **Who to ask for help**. Without either the box is not shown. Installing again from a stick without the file keeps what is set.

**Sharing the app with another technician:** make them their own stick (see [A stick for someone else](#a-stick-for-someone-else)), with their name and phone or email in it, not a copy of yours. Every computer installed from their stick then shows them, not you. To change it on a stick later, show hidden items (as in [What's on the stick](#whats-on-the-stick)) and edit `QAC helper.json` at the top of the stick in Notepad or TextEdit. On a computer that already has the app, they can change it in Settings at any time.

**Privacy:** nothing leaves the computer. Checks are kept on the computer (`C:\ProgramData\QAC Computer Updater` on Windows, `~/Library/Application Support/QAC Mac Updater` on a Mac). The app reads the same things as the kit's check-up and nothing more. The password checker works entirely on the computer and keeps nothing (see `qac/shared/PASSWORD.md`).

**How it is built:** both windows are native (WPF on Windows, AppKit on the Mac), with no web pages. The score and report come from the same rules as this kit's report: `app/engine.js` `reportModel()` (run on the Mac by Apple's built-in JavaScriptCore) and its PowerShell copy `qac/windows/QacEngine.ps1`, which a test checks gives exactly the same result on every sample. The design is in `qac/DESIGN.md`, the report model in `qac/shared/MODEL.md`. The password checker is `app/password.js` (Mac) and its PowerShell copy `qac/windows/QacPassword.ps1` (Windows), also checked to agree exactly; after changing its word lists, run `node tools/export-password.js`. After changing `app/kb.js`, run `node tools/export-kb.js`; after changing the Windows app's or installer's C# code, run `tools/qac-launcher/build.ps1` or `tools/qac-installer/build.ps1`; the Mac app is rebuilt on a Mac with `qac/mac/build-app.sh`. `tools/qac-build/build.ps1 -Out <folder>` puts both apps' folders together for the stick; `tools/qac-build/make-stick.ps1 -Out <stick>` sets up the whole stick (it runs `build.ps1` too).

## Privacy

- Everything stays local. Nothing about the computer or its owner is sent anywhere, by the check-up scripts, the update step or the report page. The update step downloads updates the way updating by hand does: from Microsoft, the program makers (through winget or Homebrew) and Dell, HP or Lenovo.
- The saved check-ups contain the computer's name, serial number, owner's name, user account names, the list of installed programs and browser extensions with their icons, the names of websites allowed to show notifications, the browsers' search engine, and the proxy and hosts-file settings. They never contain passwords, files, browsing history, cookies, bookmarks or the stored auto-login password (only whether one exists).
- Email the PDF, not the check-up files. The stick holds every check-up you have done: keep it somewhere safe, and delete a computer's folder from `Check-Ups` when you no longer need it.
- To leave the serial number out of the report, untick **Show the serial number**.

## Keeping it up to date

Support dates (which macOS and Windows versions still get fixes, the last browser version for each old system, which Mac models run which macOS) live in **`app/kb.js`**, with the date they were checked (`dataDate`, currently 2026-12-13). Review them about every six months, or when Apple, Microsoft, Google or Mozilla announce an end of support. The report shows that date in its footer.

## Tests

`npm test` runs:

- engine checks on both samples (support status, the score and what holds it down, recommendations, the "what I did" list, Windows 11 processor rules, disk and battery thresholds, repair or replace, unused administrator accounts, the password checklist, unusual programs, how up to date, browser extensions, notifications, search engine and redirection, the next check-up date and the email text, program updates, Wi-Fi, DNS and shared folders, comparing scans and visits, the report's content)
- report checks (complete HTML, no scripts, everything escaped, icons that only accept pictures, statuses readable in black and white, the combined report)
- the Mac script against simulated macOS tools on a simulated stick: BEFORE, AFTER, a renamed computer, a lost BEFORE file restored from the safety copy, the saved list, and program updates from Homebrew and from Homebrew's public app list, with and without Homebrew and offline (needs Git Bash on Windows)
- the Mac update step against a simulated Mac (fake Homebrew, Microsoft AutoUpdate and Finder): the choices and their parity with the report, Ignore remembered from an earlier visit, skipping a running update, Quit it for me, the internet check, the commands a plan runs, refused paths and names, open apps, dry runs and the saved `update.json`
- the Mac check-up window against a simulated Mac and a stand-in for the window: the progress lines and the short look at the results, the internet check, the update step's result (done, things that did not work, or stopped), the answers typed in the window saved, BEFORE, opening the report, UPDATE and AFTER in a row, Stop leaving nothing behind, the Start Check-Up app (no Terminal: each window opens as its own app with the kit's icon, and Mac dialogs run BEFORE, UPDATE and AFTER when no window can open), the text menu still used when the window cannot open from a typed command, a Mac where JavaScript for Automation cannot start (the AppleScript window, the plain notice, what the scan records, and the update step's message), and the page itself (nothing loaded from the internet, and the setting that keeps a window opened as an app from drawing blank)
- the Windows script for real on the current PC, BEFORE then AFTER, into a temporary folder, with an update log carried into the report data and a tampered one left out (Windows only)
- the Windows update step (Windows only): the choices offered from simulated winget output and installed programs, Ignore remembered from an earlier visit, skipping, open programs, the internet check and offline messages, a dry run of a plan (what winget would run, in a safe order, saving nothing), and pictures of every screen of the update window; plus, on any system, that `collect/rules.json` matches `app/kb.js` (run `node tools/make-rules.js` after changing the program lists)
- the Windows check-up window: the launcher (`Start Check-Up (Windows).exe`, which must match its source in `tools/launcher`; run `tools/launcher/build.ps1` after changing it), the internet check, the update step's result (done, things that did not work, or stopped), that every step of the check-up has a group and plain words in the window, and (Windows only) the progress lines the check-up writes for the window, a name with accents typed in the window, and pictures of every screen. With `CHECKUP_UI_TESTS=1` set, it also drives the real window with clicks (`tools/drive-start-window.ps1`, which opens windows on the screen): BEFORE, AFTER, Stop, closing while it checks, and opening and closing the update window
- the QAC apps: the report model and its PowerShell copy giving exactly the same result on every sample and edge case (Windows, or Linux with PowerShell), `qac/shared/kb.json` matching `app/kb.js`, the Windows app's pages, check and embedded update step (pictures of every page; the built `QAC Computer Updater.exe` and installer must match their sources), the update step working inside another window, the installers into test folders (install, upgrade, uninstall), and on a Mac the prebuilt universal app matching its source, its checks and updates
- the password checker: what it says about common, personal, patterned and long passwords, that it keeps nothing (no storage, network, logging or clipboard), `qac/shared/password.json` matching `app/password.js`, and its PowerShell copy giving exactly the same result on about 200 passwords, quickly enough to follow typing (Windows)

GitHub Actions runs the same tests on every pull request (Linux, so the Windows script test is skipped there; run `npm test` on a Windows PC before pushing).

## Known limits

- The Mac script has been run on a real Mac mini (M4, macOS 26.6) as well as against simulated older Macs; it is written for OS X 10.9 and later but hasn't been run on a real old Mac yet.
- `Start Check-Up (Windows).exe` is not code-signed: Windows names it **Computer Check-Up** when it asks for permission, with an unknown publisher. Copied from a USB stick it opens normally; a copy downloaded from the internet may get a SmartScreen warning.
- The Windows script was tested on Windows 11 with PowerShell 5.1. It is written to work back to Windows 7 (PowerShell 2.0) but hasn't been run there; neither has the text menu it shows there in place of the window. The window was tested by clicks without administrator permission (the update window as a dry run); clicking Yes at Windows' permission prompt was not part of the tests.
- Browser checks cover Chrome, Edge and Brave, plus Firefox extensions. Safari extensions come with apps, so they show up in the program review instead; Firefox notification and search settings are not read. On a Mac, the browsers of other accounts are only checked when the check-up is run in that account.
- The Windows update step has been run for real on Windows 11: a winget update and removal of a per-account program, and removals without winget of a Windows Installer program (PuTTY), an NSIS one (Notepad++) and a per-account Inno Setup one (Greenshot). Running a program as another signed-in account (through a one-off scheduled task, without administrator rights) was checked on its own, not with a real uninstaller. Windows Update, Office and the driver tools are WTS PC Care's scripts, used as they are, and the Windows 11 upgrade has not been run from the kit.
- On a Mac, updates and removals were run against simulated Homebrew, Microsoft AutoUpdate and Finder, and in a dry run on a real Mac; no real app was updated or removed there.
- The Mac check-up window was run on a real Mac (BEFORE, AFTER, Stop, opening the update window), driven by its files rather than by clicks. The Start Check-Up app was opened there from an exFAT disk image, as from a stick copied on Windows (BEFORE, UPDATE with nothing chosen and AFTER, and each Mac dialog shown on its own); macOS's own questions (removable volumes, App Management, Finder) were not answered in the tests.
- The recommendations are a starting point. Read them before sending, and edit or untick anything that doesn't fit.
