# QAC Computer Guardian

Keeps your computer up to date, and helps protect you and your information.

- **QAC Computer Guardian** for Windows 10 and 11 (64-bit)
- **QAC Mac Guardian** for macOS 10.12 or newer

![QAC Computer Guardian](docs/screenshots/windows-home.png)

## What it does

- **Check and update.** One button checks the computer and gives it a score out of 100. Then it shows the updates you can install.
- **Last report.** What needs your attention, in plain words, and how the score has changed.
- **History.** Every check and update.
- **Reminder.** A reminder to check, every month, week or day.
- **Training.** Short lessons on scams, a password checker, and a free course on AI.

Nothing about the computer is sent anywhere. The checks stay on the computer.

## Install

Open the USB stick's **QAC Guardian** folder and double-click the installer:

- **Windows:** **Install QAC Computer Guardian**, then click **Yes** when Windows asks.
- **Mac:** **Install QAC Mac Guardian**.

Installing again updates the app and keeps the checks and settings. This also works over **QAC Computer Updater** and **QAC Mac Updater**, the apps' names before 2.0.0.

To show your name in the app's **Need a hand?** box, put a `QAC helper.json` file at the top of the stick before installing, or type it in the app's Settings:

```json
{ "name": "Alex Example", "contact": "alex@example.com" }
```

## Screenshots

| | |
|---|---|
| ![Mac report](docs/screenshots/mac-report.png) | ![Mac home](docs/screenshots/mac-home.png) |
| ![Scam safety](docs/screenshots/windows-scams.png) | ![Password strength](docs/screenshots/windows-password.png) |

## Build

| Folder | What it is |
|---|---|
| `apps/windows` | The Windows app (PowerShell and WPF) |
| `apps/mac` | The Mac app (Objective-C) |
| `apps/shared` | What both apps use: lessons, password lists, the update knowledge |
| `apps/install` | The installers |
| `kit/collect`, `kit/app` | The check and update steps, and the scoring rules |

- **Windows:** run `tools\qac-launcher\build.ps1`, then `tools\qac-installer\build.ps1`.
- **Mac:** run `apps/mac/build-app.sh` on a Mac with the Xcode command line tools.
- **Tests:** `npm test` (Node.js 18 or newer).
- **A new version:** add notes to `CHANGELOG.md`, run `node tools/set-version.js X.Y.Z`, rebuild, run `npm test`, merge, then tag the merge `vX.Y.Z`.

## Also in this repository

The Computer Check-Up Kit, a separate tool for checking computers during a visit: see [docs/CHECKUP-KIT.md](docs/CHECKUP-KIT.md).
