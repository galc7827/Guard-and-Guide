# Computer Check-Up Kit

Before-and-after check-ups for friends' and family's PCs and Macs, with a friendly report you can email as a PDF.

Everything lives on **one USB stick** that works on both Windows PCs and Macs:

- **Start Check-Up** runs on the computer you are checking. It only *reads* settings and saves what it finds on the stick. It changes no settings and installs or uploads nothing.
- **Check-Up Reports.html** opens in any browser, offline. It lists every computer you have checked, and turns a before-and-after pair into a report: what changed, a score for each, plain-English recommendations, ready to email as a PDF.

## What's on the stick

| Path | What it is |
|---|---|
| `Start Check-Up (Windows).cmd` | Double-click on a Windows PC (Windows 7 or newer) |
| `Start Check-Up (Mac).command` | Double-click on a Mac (OS X 10.9 or newer, Intel or Apple silicon) |
| `Check-Up Reports.html` | Open to see saved check-ups and make reports |
| `Check-Ups/` | Saved check-ups, one folder per computer (created on first run) |
| `app/`, `collect/` | The report page's code and the two check-up scripts |
| `samples/` | Two worked examples (a 2011 MacBook Pro on Sierra, a Windows 10 laptop), with finished reports, and a combined report for both |
| `tools/` | Command-line report maker and the sample generator |

## Setting up the stick

1. Format the stick as **exFAT**. Both Windows and macOS can read and write it. (Macs can only read NTFS sticks; if the stick can't be written, the Mac saves to *Desktop > Check-Up Kit* instead and tells you.)
2. Copy everything in this folder onto the stick, at the top level.

## How to do a check-up

1. **Before you touch anything**, plug the stick in and double-click **Start Check-Up**:
   - **Windows:** `Start Check-Up (Windows).cmd`. Click **Yes** at the admin prompt for the most complete results (it still works without admin, with fewer details).
   - **Mac:** the first time, **right-click** `Start Check-Up (Mac).command` and choose **Open**, then **Open** again. If macOS asks whether Terminal may access files on a removable volume, click **Allow**. No admin password is needed.
2. Choose **1 = Before**, then type the owner's name and a nickname for the computer (e.g. *Pat's laptop*). It takes from a few seconds to about 6 minutes; most of that is asking for available updates. At the end it offers to open the BEFORE report, which shows what needs fixing.
3. Do your work: updates, cleanup, settings, removing junk.
4. Run **Start Check-Up** again. It recognizes the computer by its serial number and suggests **2 = After**, then scans everything again. You can run AFTER as many times as you like: each scan is kept, and the report page shows what changed since the scan before, so you can catch anything missed before you leave. The report compares the two scans by itself: updates installed, programs removed or updated, settings fixed, and what is still recommended. It asks only for work a scan can't see (cleaned the fans, ran a malware scan, showed the owner how to spot scams); this is optional, so press Return to skip. It then offers to open the before-and-after report.
5. In the report page: check the names, untick anything you don't want in the report, add notes and recommendations. Under **Sign-in password**, tick which criteria the password you typed meets (length, hard to guess, not reused, not written near the computer, kept private); the report then says whether it is strong enough and recommends a better one if not. Only the ticks are kept, never the password. Then:
   - **Print / Save as PDF** and choose "Save as PDF" as the printer: this is the file to email.
   - Or **Download report (.html)**, which opens in any browser.
   - **Email text** gives a short message to paste into your email with the PDF: what you did, the next steps, and when to do the next check-up.
   - Your ticks and notes are remembered in that browser. **Save work** writes them to a file, for finishing on another computer with **Open saved work**.

You can also make a report from just a BEFORE check-up, as a quick assessment with recommendations.

### What the report shows

It is written for people who aren't computer-savvy, and for black-and-white printers: every result has its own icon shape and a word (a filled circle with a tick for *Good*, a triangle for *Needs attention*, an octagon with a cross for *Problem*, a circle with an *i* for *Note*, a dashed circle for *Not checked*), so nothing depends on color. Windows reports carry the Windows logo and Mac reports the Apple logo; a Mac report also shows that Mac model's own picture, and programs and web browsers show their real icons.

1. **The short version:** how the computer is doing, the score at the first check and now, how many problems were found, fixed and left, and when to do the next check-up (in 6 months, or 3 when important steps are left).
2. **Is it up to date?** The system at the first check, now, the newest this computer can run, and what new computers run, then two plain answers: was everything updated as far as this computer allows, and is that as up to date as a new computer? Below that, waiting updates, the last update and each web browser, before and now.
3. **What I did**, then the **Recommendations**, numbered, most important first, with steps.
4. **What I checked:** every check with a one-line explanation of what it means, at the first check and now, marked *Fixed* where it was fixed.
5. **Programs to look at:** unwanted, outdated, unusual or risky programs and browser extensions, with their icons, why each was flagged, and whether it was removed.
6. **Staying safe** tips and the **Computer details**.

**Unusual programs:** besides known junk ("cleaners", driver updaters, toolbars, adware browsers), remote-control apps and outdated software, the check-up flags programs that match common junk patterns (registry cleaners, coupon extensions, crypto miners, free VPNs, torrent programs) and programs whose maker is unknown: no publisher listed on Windows, or not signed by a known developer on a Mac. Unwanted ones are recommended for removal; unusual ones are recommended for removal unless someone uses them.

**Web browsers:** in Chrome, Edge, Brave and Firefox, the check-up lists every browser extension (the full list is in **Computer details**, by browser) and questions ones that change the search engine, home page or new tab page, or match common junk (coupon, PDF converter, weather and video downloader extensions). It also lists the websites allowed to show notifications, which is how most fake virus warnings appear, and an unfamiliar search engine. On Windows run as administrator, every account's browsers are checked and each finding names the account; on a Mac, the account running the check-up. It also checks whether web traffic is sent through a proxy or redirected by the hosts file, as adware does.

**Program updates:** on Windows 10 and 11 the check-up asks winget (Microsoft's app installer, built into Windows) which programs have newer versions; on a Mac with Homebrew installed, it asks Homebrew. The report lists them and recommends updating. Only winget's own catalog is used (no Microsoft Store terms are accepted), and Homebrew refreshes its catalog as it does whenever it is used; nothing is installed or changed. Macs without Homebrew get no program-update row. `-SkipUpdateScan` (Windows) and `--quick` (Mac) skip this along with the system update check.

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
- **Mac says "permission denied" or nothing happens:** open Terminal, type `bash ` (with a space), drag `assess-mac.sh` from the stick's `collect` folder into the window, and press Return.
- **Mac update check is slow:** it gives up after 4 minutes and notes that updates were not checked.
- **Some items say "Not checked":** normal when the check-up isn't run as admin (Windows), or on Macs set to a language other than English, or when macOS privacy settings block a detail (for example Time Machine on 10.14 and newer). The report only shows what was actually found.

### Options for the scripts (optional)

Run without options, they ask everything. For scripting:

- Mac: `bash collect/assess-mac.sh pre|post [--owner NAME] [--nickname TEXT] [--note TEXT ...] [--quick] [--no-open] [--data DIR]`
- Windows: `collect\Assess-Windows.ps1 -Phase pre|post [-Owner NAME] [-Nickname TEXT] [-Notes TEXT] [-SkipUpdateScan] [-NoOpen] [-DataDir DIR] [-BackupDir DIR]`
## Command line (optional)

Requires [Node.js](https://nodejs.org/) 18 or newer.

```
node tools/make-report.js --pre before.json --post after.json --client "Pat Jones" --tech "Your name" --pdf
node tools/make-report.js --sample mac --pdf
node tools/make-report.js --sample all --pdf      # one report for both sample computers
npm test
```

`--pdf` uses Edge or Chrome in the background to save the PDF. Run `node tools/make-report.js --help` for every option.

## Privacy

- Everything stays local. Nothing is sent anywhere, by the check-up scripts or by the report page.
- The saved check-ups contain the computer's name, serial number, owner's name, user account names, the list of installed programs and browser extensions with their icons, the names of websites allowed to show notifications, the browsers' search engine, and the proxy and hosts-file settings. They never contain passwords, files, browsing history, cookies, bookmarks or the stored auto-login password (only whether one exists).
- Email the PDF, not the check-up files. The stick holds every check-up you have done: keep it somewhere safe, and delete a computer's folder from `Check-Ups` when you no longer need it.
- To leave the serial number out of the report, untick **Show the serial number**.

## Keeping it up to date

Support dates (which macOS and Windows versions still get fixes, the last browser version for each old system, which Mac models run which macOS) live in **`app/kb.js`**, with the date they were checked (`dataDate`, currently 2026-12-13). Review them about every six months, or when Apple, Microsoft, Google or Mozilla announce an end of support. The report shows that date in its footer.

## Tests

`npm test` runs:

- engine checks on both samples (support status, recommendations, the "what I did" list, Windows 11 processor rules, disk and battery thresholds, repair or replace, unused administrator accounts, the password checklist, unusual programs, how up to date, browser extensions, notifications, search engine and redirection, the next check-up date and the email text, program updates, Wi-Fi, DNS and shared folders, comparing scans and visits, the report's content)
- report checks (complete HTML, no scripts, everything escaped, icons that only accept pictures, statuses readable in black and white, the combined report)
- the Mac script against simulated macOS tools on a simulated stick: BEFORE, AFTER, a renamed computer, a lost BEFORE file restored from the safety copy, and the saved list (needs Git Bash on Windows)
- the Windows script for real on the current PC, BEFORE then AFTER, into a temporary folder (Windows only)

GitHub Actions runs the same tests on every pull request (Linux, so the Windows script test is skipped there; run `npm test` on a Windows PC before pushing).

## Known limits

- The Mac script has been run on a real Mac mini (M4, macOS 26.6) as well as against simulated older Macs; it is written for OS X 10.9 and later but hasn't been run on a real old Mac yet.
- The Windows script was tested on Windows 11 with PowerShell 5.1. It is written to work back to Windows 7 (PowerShell 2.0) but hasn't been run there.
- Browser checks cover Chrome, Edge and Brave, plus Firefox extensions. Safari extensions come with apps, so they show up in the program review instead; Firefox notification and search settings are not read. On a Mac, the browsers of other accounts are only checked when the check-up is run in that account.
- The recommendations are a starting point. Read them before sending, and edit or untick anything that doesn't fit.
