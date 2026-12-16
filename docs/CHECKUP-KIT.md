# Computer Check-Up Kit

A separate tool for checking and updating the computers of friends and family during a visit, with a before-and-after report.

Everything is on one USB stick that works on Windows PCs and Macs.

## What's on the stick

| | |
|---|---|
| **Read Me First.txt** | The steps, in short |
| **Computer Check-Up** | **Start Check-Up** for Windows and for Mac: checks and updates the computer you are working on |
| **QAC Guardian** | The installers of the QAC apps (see the [README](../README.md)) |
| **Check-Ups** | Your saved check-ups, one folder per computer |
| **Check-Up Reports.html** | Opens your check-ups and makes the reports |

Files nobody needs to open are hidden. The **Windows 11** folder can hold the Windows 11 files, for upgrading Windows 10 PCs.

## Set up a stick

1. Format the stick as **exFAT**, so Windows and Macs can both write to it.
2. In PowerShell, in this folder, run (with your stick's drive letter):
   ```
   powershell -ExecutionPolicy Bypass -File tools\qac-build\make-stick.ps1 -Out F:\
   ```
   Run it again to update the stick. It never changes **Check-Ups** or the Windows 11 files.

**A stick for someone else.** Start with an empty stick: your check-ups never go on it.

- For another technician:
  `make-stick.ps1 -Out G:\ -For Technician -From F:\ -HelperName "Sam Lee" -HelperContact "sam@example.com"`
  Add `-Windows11` to copy your Windows 11 files, or `-Apps Windows` or `-Apps Mac` for one kind of computer.
- For a person you help:
  `make-stick.ps1 -Out G:\ -For Owner -From F:\ -Owner "Pat Smith" -Apps Mac`
  They get their app's installer, your contact details and the check-ups of their own computers.

## Do a check-up

1. **Before you change anything**, open **Computer Check-Up** on the stick and double-click **Start Check-Up** for that kind of computer.
   - Windows: click **Yes** when Windows asks. (With No it still works, with fewer details and no updates.)
   - Mac: click **Allow** if it asks about the removable volume. No password is needed.
2. Type the owner's name and a nickname for the computer, then click **Start BEFORE check-up**. It takes up to about 6 minutes.
3. Click **Update and clean up** to update or remove programs and install system updates.
4. Do any other work, then run the **AFTER check-up**. You can run it as often as you like.
5. Click **Open the report**. Check it, untick what you don't want, add notes, then **Print / Save as PDF** to email it. **Email text** gives a short message to send with it.

Without internet the check-up still works, but it can't look for updates.

To find a check-up later, open **Check-Up Reports.html** on any computer. Computers are matched by serial number. **Report for all** makes one report for all of a person's computers.

## The update step

- **Programs:** choose **Update**, **Remove**, **Keep** or **Ignore** for each. Nothing happens until you confirm the list.
- **Windows:** programs update through winget; Windows, Office, and Dell, HP or Lenovo drivers through their own tools. A restore point is always made first. On Windows 10 it can also start the upgrade to Windows 11.
- **Mac:** Homebrew and Microsoft AutoUpdate update what they can; other apps are listed with how to update them. macOS updates are left to Software Update.
- It never closes an open program or restarts the computer without asking.

## The report

Written for people who aren't technical, and readable in black and white:

1. **The short version:** the score before and after, what was fixed, and when to check again
2. **Is it up to date?**
3. **What I did**, then the **Recommendations**, most important first
4. **What I checked**
5. **Programs to look at:** junk, outdated, unusual or risky programs and browser extensions
6. **Staying safe** tips and the computer's details

Read the recommendations before you send the report, and change anything that doesn't fit.

## Privacy

- Nothing about the computer or its owner is sent anywhere. Updates download the usual way, from Microsoft, Apple and the program makers.
- Check-ups hold the computer's name and serial number, the owner's name, account names and the installed programs. Never passwords, files, browsing history or cookies.
- Email the PDF, not the check-up files. Keep the stick somewhere safe.

## If something goes wrong

- **Windows says it protected your PC:** click **More info**, then **Run anyway**.
- **The stick can't be written:** the check-up saves to *Desktop > Check-Up Kit* instead. Copy that folder to the stick later.
- **The Mac won't open Start Check-Up:** in **System Settings > Privacy & Security**, click **Open Anyway**.
- **Some items say "Not checked":** normal without administrator rights, without internet, or when macOS privacy settings hide a detail.

## For developers

- **Reports from the command line:** `node tools/make-report.js --help`
- **Script options:** `bash kit/collect/assess-mac.sh --help` and `Get-Help kit\collect\Assess-Windows.ps1`
- **Start Check-Up for Windows:** rebuild with `tools\launcher\build.ps1` after changing it.
- **Support dates** (which systems still get fixes) are in `kit/app/kb.js`. Review them every six months.

## Known limits

- The programs are not code-signed, so Windows may warn about a downloaded copy.
- The Windows check-up is written for Windows 7 and later, but tested on Windows 10 and 11. The Mac check-up is written for OS X 10.9 and later, and tested on macOS 26 and on simulated older Macs.
