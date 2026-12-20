# QAC Computer Guardian

Keeps your computer up to date, and helps protect you and your information.

- **QAC Computer Guardian** for Windows 10 and 11 (64-bit)
- **QAC Mac Guardian** for macOS 10.12 or newer

Both apps have the same pages and do the same things.

| Windows | Mac |
|---|---|
| ![QAC Computer Guardian](docs/screenshots/windows-home.png) | ![QAC Mac Guardian](docs/screenshots/mac-home.png) |

## What it does

- **Check and update.** One button checks the computer and gives it a score out of 100. Then it shows the updates you can install. Nothing is removed unless you choose it.
- **Last report.** What needs your attention, in plain words, and how the score has changed.
- **History.** Every check and update. On Windows, each update run also has a technical log for whoever helps with the computer.
- **Reminder.** A reminder to check, every month, week or day.
- **Training.** Short lessons on scams, a password checker, and a free course on AI.

Nothing about the computer is sent anywhere. The checks stay on the computer.

## The score

Every check gives the computer a score out of 100 and a grade:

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

Two examples after a check:

| Windows 10 laptop: 69, up from 10 | Older Mac: 30, up from 20 |
|---|---|
| ![A Windows report with a score of 86](docs/screenshots/windows-report.png) | ![A Mac report with a score of 20](docs/screenshots/mac-report.png) |

## Training

- **Scam safety.** 9 short lessons, about 3 minutes each, on the scams AI makes more convincing: copied voices, fake videos, emails, texts, calls and virus warnings. Each one shows a real-looking scam and points out its warning signs.
- **Password strength.** Shows how long a password would take to guess, and how to make it stronger. Nothing typed is saved or sent.
- **Learn about AI.** Explains the Government of Canada's free course, AI for All, with a button to start it.

The lessons and pages are the same on Windows and Mac.

| | |
|---|---|
| ![Scam safety](docs/screenshots/mac-scams.png) | ![Spot a fake email](docs/screenshots/lesson-email.png) |
| ![Spot fake texts](docs/screenshots/lesson-text.png) | ![Fake virus warnings](docs/screenshots/lesson-warning.png) |
| ![Password strength](docs/screenshots/windows-password.png) | ![Learn about AI](docs/screenshots/windows-ai.png) |

## Install

Download the installer from [Releases](../../releases/latest). Its name ends with the version.

- **Windows:** open **Install QAC Computer Guardian 2.6.0.exe** and click **Yes** when Windows asks. If Windows says it protected your PC, click **More info**, then **Run anyway**.
- **Mac:** unzip **Install QAC Mac Guardian 2.6.0.zip** and open the installer. Click **Open** when the Mac asks.

Installing again updates the app and keeps the checks and settings. It also replaces **QAC Computer Updater** and **QAC Mac Updater**, the apps' names before 2.0.0.

To show who helps with the computer in the app's **Need a hand?** box, type it in the app's Settings, or put a `QAC helper.json` file next to the installer:

```json
{ "name": "Alex Example", "contact": "alex@example.com" }
```

## Build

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
- **Tests:** `npm test` (Node.js 18 or newer).
- **A new version:** add notes to `CHANGELOG.md`, run `node tools/set-version.js X.Y.Z`, rebuild, run `npm test`, merge, then tag the merge `vX.Y.Z`.
- **A release:** make a GitHub release for the tag with the two signed installers, which these make from the last commit (commit first) into `Release`:
  - `tools\qac-build\release-windows.ps1` makes `Install QAC Computer Guardian X.Y.Z.exe`, app and installer signed with Microsoft Artifact Signing. Sign in first: see `tools\signing\sign-windows.ps1`.
  - `tools\qac-build\release-mac.ps1` makes `Install QAC Mac Guardian X.Y.Z.zip` on the build Mac (ssh host `mac`), signed with the Developer ID and notarized by Apple. The Mac asks for its password once: see `apps/mac/sign-release.sh`.
  - A signed program names its signer, so it is never committed: the tests refuse one.
