# Guard & Guide

Checks your computer, helps keep it up to date, and teaches how to stay safe online.

- For Windows 10 and 11 (64-bit), and for macOS 10.12 or newer. Both apps have the same pages and do the same things.
- Free, with no ads and nothing to buy. Made by Craft and Logic Studio.
- It works with the protection your computer already has. It is not an antivirus, and it is not made by Microsoft or Apple.

| Windows | Mac |
|---|---|
| ![Guard & Guide on Windows](docs/screenshots/windows-home.png) | ![Guard & Guide on a Mac](docs/screenshots/mac-home.png) |

## What it does

- **Check and update.** One button checks the computer and shows its score out of 100. Then it opens the updates you can install. Nothing is removed unless you choose it.
- **Last report.** What needs your attention, in plain words, and how the score has changed. Choose **Save health report (PDF)** after the first check to save and open a printable copy. After updates and a follow-up check, **Save update results (PDF)** compares scores and lists verified improvements, remaining work and hardware or support limits. **Save report (PDF)** saves a copy without opening it. All reports default to Downloads. You can choose a different folder.
- **Help to put it right.** Where the app can help, the report has a button: block notifications from websites you do not want, remove browser extensions, and turn on protection that is off. You choose each one.
- **History.** Every check and update. On Windows, each update run also has a technical log for whoever helps with the computer.
- **Reminder.** A reminder to check, every month, week or day.
- **Training.** Short lessons on scams, a password checker, and a free course on AI.

## Your privacy

- The checks stay on the computer. They are never sent anywhere, not even to the makers of this app.
- A check never reads documents, photos, email, saved passwords, browsing history or cookies.
- The app uses the internet only to look for updates and to get the ones you choose, from Microsoft, Apple and the makers of your programs and computer.
- No one from Guard & Guide will ever call you, email you, or ask to use your computer.

## The score

Every check gives the computer a score out of 100 and a grade. The score is the app's own; it does not come from Microsoft or Apple.

| Grade | Score |
|---|---|
| A | 90 to 100 |
| B | 80 to 89 |
| C | 65 to 79 |
| D | 50 to 64 |
| F | below 50 |

- Everything checked counts. The most important count most: security fixes for the system, virus protection, and the health of the drive.
- A serious problem holds the score down, however good the rest is. For example, a system that no longer gets security fixes can't score above 35, and a computer with no backup can't score above 74.
- The report says what is holding the score down, and what to do about it.
- After the updates, the app checks again and shows how the score changed.

Two examples after a check, with made-up computers:

| Windows 10 laptop: 69, up from 10 | Older Mac: 35, up from 25 |
|---|---|
| ![A Windows report with a score of 69](docs/screenshots/windows-report.png) | ![A Mac report with a score of 35](docs/screenshots/mac-report.png) |

## Training

- **Scam safety.** 9 short lessons, about 3 minutes each, on the scams AI makes more convincing: copied voices, fake videos, emails, texts, calls and virus warnings. Each one shows a real-looking scam and points out its warning signs.
- **Password strength.** Try public examples to see what makes a password predictable. Get guidance on passphrases, password managers and two-step verification. The app keeps the check local and clears the entry when you leave.
- **Learn about AI.** Explains the Government of Canada's free course, AI for All, with a button to start it.

The lessons and pages are the same on Windows and Mac.

| | |
|---|---|
| ![Scam safety](docs/screenshots/mac-scams.png) | ![Spot a fake email](docs/screenshots/lesson-email.png) |
| ![Spot fake texts](docs/screenshots/lesson-text.png) | ![Fake virus warnings](docs/screenshots/lesson-warning.png) |
| ![Password strength](docs/screenshots/windows-password.png) | ![Learn about AI](docs/screenshots/windows-ai.png) |

## Install

**Download Guard &amp; Guide from this repository's [Releases page](../../releases/latest).** Do not download Guard &amp; Guide installers from third-party sites.

Use the version, file names, and SHA-256 checksums recorded in the release:

- **Windows:** before opening **Install Guard and Guide 2.9.0.exe**, open its **Properties** > **Digital Signatures**, choose the signature, then **Details**. Windows must say that it is OK. When Windows asks for permission, it must show the same publisher.
- **Mac:** unzip **Install Guard and Guide for Mac 2.9.0.zip**, open the installer and let macOS verify the notarized Developer ID app.

If the publisher is unknown, the signature is missing or invalid, or your computer blocks the installer, stop. Do not bypass the warning. If the release includes a SHA-256 checksum, compare it with the downloaded file using `Get-FileHash` on Windows or `shasum -a 256` on Mac. Discard a mismatched download.

**To remove it:** on Windows, open Settings, then Apps, then Installed apps (on Windows 10: Apps & features). On a Mac, open Guard & Guide, then Settings. You can keep your past checks, or remove everything.

Installing again updates the app and keeps the checks and settings. It also replaces the apps under their older names: **QAC Computer Guardian** and **QAC Mac Guardian** (2.0.0 to 2.6.x), and **QAC Computer Updater** and **QAC Mac Updater** (before 2.0.0).

## Build

The programs kept in this repository (`apps/windows/bin`, `apps/mac/bin`, `apps/install`) are for developers and are not signed.

| Folder | What it is |
|---|---|
| `apps/windows` | The Windows app (PowerShell and WPF) |
| `apps/mac` | The Mac app (Objective-C) |
| `apps/core` | The check and update steps, and the scoring rules |
| `apps/shared` | What both apps use: lessons, password lists, the update knowledge |
| `apps/install` | The installers |

- **Windows:** run `tools\qac-launcher\build.ps1`, then `tools\qac-installer\build.ps1`.
- **Mac:** run `apps/mac/build-app.sh` on a Mac with the Xcode command line tools.
- **Both installers in one folder:** `tools\qac-build\build.ps1 -Out Release`.
- **Tests:** `npm test` (Node.js 18 or newer). The slowest test files are split into parts that run at the same time (`tools/run-tests.js`, `tools/test-split.js`); `node --test test/<name>.test.js` still runs one file whole.
- **A new version:** add notes to `CHANGELOG.md`, run `node tools/set-version.js X.Y.Z`, rebuild, run `npm test`, merge, then tag the merge `vX.Y.Z`. After the release is published, `node tools/site-version.js <folder of the website>` puts its version, date and download links on the website.
- **A release:** make a GitHub release for the tag with the two signed installers, which these make from the last commit (commit first) into `Release`:
  - `tools\qac-build\release-windows.ps1` makes `Install Guard and Guide X.Y.Z.exe`. Use an organization-owned Windows code-signing identity; see `tools\signing\sign-windows.ps1`.
  - `tools\qac-build\release-mac.ps1` makes `Install Guard and Guide for Mac X.Y.Z.zip` on the build Mac (ssh host `mac`). Use the organization's Developer ID identity and notarize the app; see `apps/mac/sign-release.sh`.
  - Confirm the released Windows and Mac publishers are the approved organization identities, verify both signatures and SHA-256 checksums, and record those exact values in the release notes. A signed program names its signer, so it is never committed: the tests refuse one.

## License

MIT License: see [LICENSE](LICENSE).
