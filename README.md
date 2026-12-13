# Computer Check-Up Kit

Before-and-after check-ups for friends' and family's PCs and Macs, with a friendly report you can email as a PDF.

- **Collectors** (`collect/`) run on the computer you are checking. They only *read* settings and save a small JSON file. Nothing is changed, installed or uploaded.
- **Report Builder** (`app/report-builder.html`) runs on your own computer, in any browser, offline. Load the "before" and "after" files, and it lists what changed, scores both, writes plain-English recommendations, and makes the report.

## What's in the kit

| Path | What it is |
|---|---|
| `collect/Run-Windows-Assessment.cmd` | Double-click on a Windows PC (Windows 7 or newer) |
| `collect/Run-Mac-Assessment.command` | Double-click on a Mac (OS X 10.9 or newer, Intel or Apple silicon) |
| `collect/reports/` | Where the JSON files are saved (created on first run) |
| `app/report-builder.html` | Open on your computer to make the report |
| `samples/` | Two worked examples (a 2011 MacBook Pro on Sierra, a Windows 10 laptop), with finished reports |
| `tools/` | Command-line report maker and the sample generator |

## How to do a check-up

1. Copy the whole kit folder to a USB stick.
2. **Before you touch anything**, plug the stick into the friend's computer and run the assessment:
   - **Windows:** open the stick, then `collect`, and double-click `Run-Windows-Assessment.cmd`. Click **Yes** at the admin prompt for the most complete results (it still works without admin, with fewer details). Choose **1 = Before**. It takes 1 to 6 minutes; most of that is asking Windows Update what's waiting.
   - **Mac:** open the stick, then `collect`, then **right-click** `Run-Mac-Assessment.command` and choose **Open** (the first time, macOS asks to confirm). Choose **1 = Before**. No admin password is needed.
3. Do your work: updates, cleanup, settings, removing junk.
4. Run the assessment again and choose **2 = After** (it suggests this automatically when a "before" file exists).
5. Back on your own computer, open `app/report-builder.html` and drop in both files from `collect/reports/`.
6. Fill in the names, untick anything you don't want in the report, add your own notes and recommendations, then:
   - **Print / Save as PDF** and choose "Save as PDF" as the printer: this is the file to email.
   - Or **Download report (.html)**, which opens in any browser.
   - **Save work** keeps everything (files, notes, ticks) so you can finish later with **Open saved work**.

You can also make a report from just a "before" file, as a quick assessment with recommendations.

### If something goes wrong

- **Windows says it protected your PC (SmartScreen):** click *More info*, then *Run anyway*. If the kit came from a download or a zip, right-click the zip, choose *Properties*, then tick *Unblock* before extracting.
- **The window closes right away or the files aren't on the stick:** the stick may be read-only. The collectors then save to the **Desktop** instead.
- **Mac says "permission denied" or nothing happens:** open Terminal, type `bash ` (with a space), drag `assess-mac.sh` from the `collect` folder into the window, and press Return.
- **Mac update check is slow:** it gives up after 4 minutes and notes that updates were not checked. Add `--quick` to skip it.
- **Some items say "Not checked":** normal when the collector isn't run as admin (Windows), or on Macs set to a language other than English, or when macOS privacy settings block a detail (for example Time Machine on 10.14 and newer). The report only shows what was actually found.

## Command line (optional)

Requires [Node.js](https://nodejs.org/) 18 or newer.

```
node tools/make-report.js --pre before.json --post after.json --client "Pat Jones" --tech "Your name" --pdf
node tools/make-report.js --sample mac --pdf
npm test
```

`--pdf` uses Edge or Chrome in the background to save the PDF. Run `node tools/make-report.js --help` for every option.

## Privacy

- Everything stays local. Nothing is sent anywhere, by the collectors or by the Report Builder.
- The JSON files contain the computer's name, serial number, user account names, and the list of installed programs. They never contain passwords, files, browsing history or the stored auto-login password (only whether one exists).
- Email the PDF, not the JSON files. Delete the JSON files from the stick when you're done.
- To leave the serial number out of the report, untick **Show the serial number**.

## Keeping it up to date

Support dates (which macOS and Windows versions still get fixes, the last browser version for each old system, which Mac models run which macOS) live in **`app/kb.js`**, with the date they were checked (`dataDate`, currently 2026-12-13). Review them about every six months, or when Apple, Microsoft, Google or Mozilla announce an end of support. The report shows that date in its footer.

## Tests

`npm test` runs:

- engine checks on both samples (support status, recommendations, the "what I did" list, Windows 11 processor rules, disk and battery thresholds)
- report checks (complete HTML, no scripts, everything escaped)
- the Mac collector against simulated macOS tools (needs Git Bash on Windows)
- the Windows collector for real on the current PC (Windows only)

## Known limits

- The Mac collector has been tested with simulated macOS tools, not yet on a real Mac. Run it once on a Mac you know and compare.
- The Windows collector was tested on Windows 11 with PowerShell 5.1. It is written to work back to Windows 7 (PowerShell 2.0) but hasn't been run there.
- The recommendations are a starting point. Read them before sending, and edit or untick anything that doesn't fit.
