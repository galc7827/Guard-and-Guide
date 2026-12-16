# Changes

Every version of the Computer Check-Up Kit, newest first. One version number covers everything on
the stick: the check-up tools, QAC Computer Guardian (Windows) and QAC Mac Guardian. The number is
in `VERSION`; `node tools/set-version.js X.Y.Z` writes it everywhere (see "For developers" in
README.md).

## 2.0.0 - 2026-12-16

- **New names:** QAC Computer Updater is now **QAC Computer Guardian**, and QAC Mac Updater is now
  **QAC Mac Guardian**. The stick's folder is now **QAC Guardian**.
- Installing over an old version moves the owner's checks and settings to the new name, and removes
  the old app, Start menu shortcut and reminder. The Windows 11 files already copied are kept.
- `make-stick.ps1` moves an older stick's **QAC Updater** folder to the new one.
- A much shorter README.

## 1.10.0 - 2026-12-16

- **A Home page** in both apps (Windows and Mac), shown when the app opens. One big green card,
  **Check and update this computer**, with a **Start** button that does both in order: it checks
  the computer first, then opens the updates to choose from (the updates end with another check,
  as before). Beside it: **See the last report** and **Only check**. A line joins the two steps,
  "1 Check my computer" and "2 Update it", each with how it stood at the last check. Below, under
  **Training**: Scam safety, Password strength and Learn about AI.
- Checking always comes before updating: **Start**, **Update now** on the report and **Updates**
  in the sidebar check the computer first, unless it was checked in the last hour. While that
  check runs it says "Step 1 of 2: when the check is done, the updates open."
- The sidebar starts with **Home**; **Overview** is now called **Last report**.
- A test no longer names another project, and the privacy test now also finds a private name
  written with spaces in place of its dashes.

## 1.9.2 - 2026-12-16

- Plainer words on the installers' first page (Windows and Mac): what the app does, where to
  find it, the monthly reminder, and that check results stay on the computer.

## 1.9.1 - 2026-12-16

- **Each installer works on its own.** "Install QAC Computer Updater.exe" now carries every file it
  installs inside itself, so the one file can be copied to another computer and run there (before,
  it needed hidden files beside it and said "Some of the installer's files are missing"). It
  unpacks them into a new folder in `C:\Windows\Temp` that only administrators can change,
  installs from there and removes the folder. "Install QAC Mac Updater" holds its scripts and the
  prebuilt app inside itself the same way. A "QAC helper.json" beside the installer, or one folder
  up, is still used.
- The stick's `QAC Updater` folder now holds just the two installers; updating a 1.9.0 stick
  removes the hidden files that were beside them.
- Windows 11 files are never taken from the drive Windows is on (such as Downloads, beside a
  copied installer), and never through a link.
- The tests check that the installer exe is rebuilt whenever a file it carries changes.

## 1.9.0 - 2026-12-16

- **The check-up kit and the QAC apps are apart on the stick.** The top of the stick now shows:
  **Read Me First**, a **Computer Check-Up** folder (Start Check-Up (Windows) and Start Check-Up
  (Mac), your own tool for a visit), a **QAC Updater** folder (Install QAC Computer Updater and
  Install QAC Mac Updater, for the computer's owner), **Check-Ups** and **Check-Up Reports**.
  Running `make-stick.ps1` on a 1.8.0 stick removes what 1.8.0 put in its `Windows` and `Mac`
  folders, then each folder once nothing else is in it (one with something else in it stays,
  and it says so). `Check-Ups`, `QAC helper.json` and the Windows 11 files stay as they are; a
  helper file in the old `Windows` or `Mac` folder moves to the top first.
- In the repository, Start Check-Up is in `kit/Computer Check-Up`; `tools/qac-build/build.ps1`
  puts both installers in one `QAC Updater` folder and takes `-Apps Windows` or `-Apps Mac`.
- The installers' and Start Check-Up's messages name the new folders.

## 1.8.0 - 2026-12-16

- **A tidier USB stick.** The top of the stick now shows five things: **Read Me First**, a
  **Windows** folder (Start Check-Up and Install QAC Computer Updater), a **Mac** folder (the
  same for a Mac), **Check-Ups** and **Check-Up Reports**. Running `make-stick.ps1` on an older
  stick moves it to this layout: it removes `Start Check-Up (Windows).exe`, `Start Check-Up
  (Mac).app` and the `QAC Computer Updater` and `QAC Mac Updater` folders, and keeps
  `Check-Ups`, `QAC helper.json` and the Windows 11 files as they are.
- **A tidier repository:** `kit/` is the check-up kit, laid out exactly as it goes on the stick;
  `apps/` holds both QAC apps (`windows`, `mac`, `shared`, `install`, `brand`); `docs/` the
  design and the sample check-ups. Installed apps keep their own layout, so updating them works as
  before.
- The installers' messages name the stick's Windows and Mac folders.

## 1.7.0 - 2026-12-16

- **Scam safety lessons** in both apps: a new page with 9 short lessons (about 3 minutes each)
  on the scams AI makes more convincing: copied voices, fake video calls and investment ads,
  perfect emails, parcel and toll texts, fake bank and tax calls, fake virus warnings and "paste
  this" tricks, locking accounts, and what to do if it happens. Each lesson shows a realistic
  picture of the scam with its warning signs appearing one by one, asks one question, and ends
  with one habit to remember. Progress is kept only on the computer. The words are in
  `qac/shared/lessons.json` and their sources in `qac/shared/LESSONS.md`.
- **Learn about AI** links to the lessons from its "Stay safe from AI scams" card.
- **2-step verification on the Password strength page:** a card of its own, right after the
  result, urges turning on 2-step verification (multi-factor authentication, MFA) wherever it is
  offered: what it is, where to find it, that an authenticator app is safer than text codes, and
  that a 2023 Microsoft study found it lowered the risk of an account being taken over by more than
  99 percent. The "Very strong" tip says to turn it on too.
- **Reminder every day, week or month:** Settings now asks how often to be reminded. Every day,
  the notice shows at 10 AM unless the computer was checked that day; every week, on the chosen
  weekday unless the last check is under 6 days old; every month, as before (25 days). Existing
  settings stay monthly.
- **Training group:** in both apps' sidebars, **Scam safety**, **Password strength** and **Learn
  about AI** now sit together under a **TRAINING** label, below Overview, Updates, History and
  Settings.
- **Ready to be public:** the files name no person, street, private project or computer, and a
  test keeps it that way.

### Fixed

- **Accuracy:** every lesson and the AI page's safety tips were checked against their sources
  (Canadian Anti-Fraud Centre, FBI, Microsoft, Apple, Canada Post, CRA and others) and worded so
  each line is strictly true (for example "never read a code out to someone who contacted you").
  The Anti-Fraud Centre's phone hours are shown.
- **Password strength:** a long passphrase (16 characters or more) now meets the "mix" check, so
  the page's own very strong example no longer shows it as not met.
- **Words that promised more than the app does:** the restore point "can undo system changes", not
  everything; the reminder notice says "a few minutes"; the Updates page in the app says to reopen
  the app when winget did not answer; after updates that need a restart, the app says what
  **Later** does; the privacy lines say exactly what stays on the computer.
- **Docs:** button names, the Mac's minimum version, the data folder's permissions, what **Save
  report** writes on each system, and the Windows 11 note on when `/product server` is used.
- The reminder notice's buttons are green, like the app.

## 1.6.0 - 2026-12-16

- **One version for the whole kit.** Both apps, their installers, the check-up tools and Start
  Check-Up now all say 1.6.0 (they were 1.0.0, 1.0.3 and 1.5.0). `VERSION`, this file,
  `tools/set-version.js` and a test keep every place in step. Each saved check-up records the
  version that made it, and a stick records its version in its hidden `.qac-stick` file and in
  Read Me First.
- **Password strength is realistic.** Guess times are for a present-day criminal with a rig of
  graphics cards (about a trillion guesses a second, not ten billion), words are priced the way
  attackers guess them, a space or symbol repeated between words counts once, and nothing claims
  more than "Over 100 years". The lessons say plainly that most passwords are stolen, not
  guessed.
- **More protection checks on Windows:** tamper protection and blocking of unwanted apps (PUA
  protection) when Microsoft Defender is the virus protection, and SmartScreen's warnings about
  unsafe downloads.
- **Scam routes count for more:** programs that let someone control the computer from far away,
  and websites allowed to show notifications, weigh more in the score, as they are how most
  "tech support" and fake-virus scams start.
- **Stay safe from AI scams:** the "Learn about AI" page in both apps has a short card on voice
  and video fakes, fake warnings and remote-control scams, with what to do.

## Before 1.6.0

Check-up tools 1.5.0, QAC Computer Updater 1.0.0, QAC Mac Updater 1.0.3.

- 2026-12-16: Sticks for another technician and for a person you help (`make-stick.ps1 -For`).
  Scroll bars always show when a page needs one (QAC Mac Updater 1.0.3). The stick shows only what
  a person uses. QAC Mac Updater works on macOS 10.12 (1.0.2) and fixes from an audit.
- 2026-12-15: QAC Computer Updater and QAC Mac Updater (1.0.0): installed one-window apps with
  the check, updates, password strength, "Learn about AI" and "Who to ask for help". A confirmed
  restore point before every update.
- 2026-12-14: The update step (programs, system updates, Windows 11). Proper check-up windows on
  Windows and Mac instead of typed menus.
- 2026-12-13: Before and after check-ups on one stick for Windows and Mac, the report, program
  updates with winget and Homebrew, browser and network checks, "Repair or replace?".
