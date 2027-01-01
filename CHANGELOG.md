# Changes

Every version, newest first. The number is in `VERSION`; `node tools/set-version.js X.Y.Z` writes it
everywhere (see "Build" in README.md).

## 2.9.0 - 2027-01-01

The report does not only say what is wrong: it now has buttons that help to put it right.

**New buttons in the report**
- **Unwanted notifications.** The app lists the websites that may show messages on the screen. Choose
  Block or Keep for each. A browser that is open closes for a moment and opens again with its tabs. For Chrome, Edge
  and Brave.
- **Unwanted browser extensions.** Choose Remove or Keep for each. The browser opens on the page of each one to remove,
  one at a time, where you press Remove. The app notices when it is gone and goes on to the next. For Chrome, Edge, Brave and
  Firefox.
- **What you keep is remembered**, and not suggested again. To change it later, press "Change what you keep" in the full
  report.
- **Protection.** On Windows, turns on what is off in its own protection: Microsoft Defender, its blocking of unwanted
  apps, the firewall and the warnings about unsafe downloads, and gets a new virus list. Tamper protection can only be
  turned on by you: the button opens the right page of Windows Security. On a Mac, turns on the firewall, the app safety
  check (Gatekeeper) and automatic updates, after macOS asks for an administrator's password.

**Updates**
- **Programs without an uninstaller** can be removed on Windows too. The app uses the program's own uninstaller when that
  is still in its folder; else it moves the folder to the Recycle Bin. When only the name is left in Windows' list of
  programs, Remove takes it out. The program's own entries in the Windows registry go too: only those that lead to that
  program and to nothing else. When in doubt, an entry stays. A copy is saved and checked first (in
  `C:\ProgramData\Guard and Guide\removed`), so they can be put back.
- **A removed program no longer starts with the computer**, on Windows and on a Mac. However it is removed, what still
  starts it when someone signs in goes too: start-up entries, services and scheduled tasks on Windows, startup files and its place in
  Login Items on a Mac. A copy is kept (on a Mac the files are in the Trash). What another program needs stays.
- After a check, the list of programs is made again, so a program you removed yourself is no longer in it.
- Microsoft's one-time upgrade tools, such as the Windows 10 Update Assistant, are no longer offered as an update.

## 2.8.5 - 2026-12-30

Better updates on a Mac.

**On a Mac, in Updates**
- **"Update available" now comes with Update.** Homebrew is installed when an app needs it and this
  Mac can have it, and does the updates. Where it cannot do one (an Intel Mac, an older macOS, an app
  that comes as an installer package, such as Zoom or Adobe Acrobat Reader, an account that is not an
  administrator, or when Homebrew could not be installed), the new version is downloaded from the
  app's own maker. It is used only when it is the same app, from the same company, and accepted by
  macOS. The old version goes to the Trash.
- The few apps that can only update themselves have **Show in Finder**.
- Keep and Ignore did nearly the same. Now there is only Keep, as on Windows; "Don't suggest it again"
  is in the ... menu of each app.
- A program that is gone but still starts with the Mac, such as a leftover part of TeamViewer, can now
  be removed. Removing an app also removes what starts it with the Mac.

**The report**
- On a Mac, GoToMeeting's own updater is no longer taken for the remote-control program LogMeIn.

## 2.8.4 - 2026-12-24

A version of corrections, after a full review of the app.

**The report**
- Windows 10 counts as still getting security fixes only when this PC is signed up for Microsoft's
  extended updates. When it can still sign up, the report says how.
- Support dates are right for more editions of Windows, and the Windows 11 check is right for more
  processors and for drives sold as 64 GB.
- Windows: every drive inside the computer that reports its health is checked, and one in trouble is
  named.
- Backups are judged by what was really copied: File History by its last copy (or "Not known" when
  the date Windows gives for it may be out of date), OneDrive only while someone is signed in to it.
- An older Microsoft Office or Adobe Acrobat that still works is no longer told to be uninstalled.
  The report says to plan for a newer one and keep it until then.
- Calmer names, such as "Programs you may not want". Programs from PC makers and other companies are
  no longer mistaken for something else.
- More old programs are found, and more backup programs and address services (DNS) are recognized.
- More of what could not be checked now says so, instead of counting as fine or as a problem.
- When updates cannot be looked for because the date or time is wrong, the app says that, not that
  there is no internet.
- On a Mac, a waiting update for the Brave browser is seen, and an account that is not an
  administrator is no longer told about updates it cannot install.
- History says what each update run really did and what is left to do. "What changed" compares only
  checks of the same computer.

**Updates on Windows**
- A program that is open is no longer updated or removed while it is being used. (Chrome, Edge and
  Brave can be updated while open: the new version starts the next time they are opened.)
- The end of the updates says how many were installed, or what did not finish and what to do about it.
- When the list of newer programs could not be read, the app says so in every language of Windows.
- Dell, HP and Lenovo: drivers still install when a BIOS update has to wait because the drive is
  encrypted, a restart is due or the battery is low. You hear about a BIOS update only when there
  is one, and while one is being installed the app keeps telling you to leave the PC on.
- Lenovo: most BIOS and dock updates can now be installed when the drive is not encrypted, and are
  named when they cannot. One stuck driver no longer holds up the others.
- An uninstaller that other people on the PC could have changed is no longer started as administrator.
- Update now looks again when its list is more than an hour old.
- When a network blocks only the internet check, you can choose "Go on anyway".
- For an hour after a BIOS or firmware update that may still be finishing, the report says to leave
  the PC on instead of to restart it.

**Updates on the Mac**
- Updates through Homebrew are downloaded first, then put in place. Skip stops only the download, so
  skipping can no longer leave an app missing.
- When removing one app also removes others that came with it, the list and the question name them.
- On macOS 10.15 and older, an app that is open is no longer replaced or moved to the Trash.
- A new main version of a paid app is no longer chosen for you: it may need a new licence.
- The last updates Microsoft still offers for Office 2016 can be chosen, and a newer Office beside it
  gets its own update.
- When every update you chose was skipped, the end says that nothing was updated.
- Updates work on a network that needs a web proxy (except one that uses an automatic proxy file),
  and an app you chose to ignore can be set back.

**Saved reports (PDF)**
- Names in any language are shown correctly on Windows.
- A drive that may be failing is listed with the next steps, with backing up your files first.
- Windows: the report opens in your own Downloads folder, also when an administrator's password was
  typed to start the app. If it cannot be saved, the message says what to do.

**Password strength**
- A birthday or a phone number adds much less to the rating, and well-known phrases are recognized in
  more disguises.
- Random passwords from a password manager are far less often mistaken for familiar words.

**Installing and removing**
- Windows: when an update of the app cannot finish, the version you had is put back whole.
- Windows: "Also copy the Windows 11 files" works again.
- Mac: everyone with an account on a shared Mac can open the app. When it is open in another account,
  the installer and the uninstaller say so and change nothing.
- Mac: Apple's approval is part of the app itself, so macOS can check it without the internet.
- The app's licence is installed with it.

**Keyboard, screen readers and reminders**
- Windows: questions on the Updates page work with the keyboard, and a screen reader is told what each
  switch is for and how the updates ended.
- Mac: VoiceOver reads the rows on Home, Last report and History, and Space works on switches.
- Mac: a reminder that stays open keeps its number of days right, and closes by itself once the Mac
  was checked.

## 2.8.3 - 2026-12-23

- The app says who made it: "by ColinG" under a larger logo and name, and in About.
- "Craft and Logic Studio" with the year of the version stands above the version in the sidebar.
- Windows: a window that an installer or an uninstaller opens during the updates now comes to the
  front, and its step says that a window is open.
- Windows: when a program could not be updated because its download was not the one expected, or its
  installer changed nothing, the result says what to do next.

## 2.8.2 - 2026-12-22

- Password strength on Windows and Mac explains each rating without a countdown.
  Three example buttons show common mistakes and a memorable passphrase. Guidance
  covers five unrelated words, password managers and two-step verification.

- Save health report (PDF) and Save update results (PDF) open in Downloads by default.
- Report names now include the type of check and its local date and time. The PDF
  title matches the heading on the first page, including reports saved from History.

## 2.8.1 - 2026-12-22

- Save report creates a printable PDF on Windows and Mac with the score,
  recommended steps, changes since the previous check and detailed results.
- The first check and the check after updates offer printable PDFs. The comparison
  separates verified improvements, remaining steps and hardware or support limits.
- Grade ranges line up under their letters. Expanded report rows are indented on Windows.

## 2.8.0 - 2026-12-22

- Optional help contact in Settings, stored only on this computer. A new lighthouse icon.
- More accurate checks, clearer reports and improved keyboard and screen reader support.
- Updated password guidance and scam lessons on both platforms.
- Windows updates now follow recommended choices and give installers time to finish.
- Revised installation, removal and reminder handling on Windows and Mac.

## 2.7.0 - 2026-12-21

- **A new name: Guard & Guide.** QAC Computer Guardian is now **Guard & Guide** (for Windows),
  and QAC Mac Guardian is **Guard & Guide** (for Mac). The name says both halves: it guards the
  computer (checks and updates) and guides you (the scam, password and AI lessons).
- **A new icon:** the score ring closing on a tick, in place of the "QAC" letters.
- **Installing moves the app over.** Installing 2.7.0 over QAC Computer Guardian or QAC Mac Guardian
  (or the even older QAC Computer Updater and QAC Mac Updater) keeps the past checks and settings,
  moves the reminder to the new name, and removes the app under its old name.
- **"Craft and Logic Studio"** is named as the maker in Windows' Apps & features and in the
  programs' details, as in About. The sidebar line now says what the app does: "Keeps this PC (or
  Mac) up to date and teaches you to stay safe online".
- **Open source under the MIT License,** said in About (and in `LICENSE`).

## 2.6.3 - 2026-12-20

- **The screens follow the work.** While updates install or a check runs, the screen scrolls to keep
  the step being worked on in view. Scrolling by hand pauses it; it picks up again when you scroll back
  to that step, or after 15 seconds. When the work is done the result shows from the top, as before.
- **More room under the name in the sidebar,** so the pages no longer sit right under it.
- **No contact in the app any more.** The "Need a hand?" box in the sidebar and Settings' "Who to
  ask for help" are gone, so an app passed from person to person never spreads anyone's name, phone
  or email. Installing over an older version deletes the contact it saved, and the installers no
  longer read a "QAC helper.json" beside them.
- **About.** A small About button at the bottom of Settings shows the app's name, its version and
  release date, and who made it.

## 2.6.2 - 2026-12-20

- **The report never says two things about one program.** A program the report calls outdated
  and unsafe (like the old Teams installer), unwanted, a remote-control tool, unusual or a web browser
  is no longer also listed under "Programs can be updated". Each program is named once, with advice
  that fits it. A test now checks this for every program the app knows.
- **Advice that fits the computer.** Old programs that a free update fixes say "update", retired ones
  say "uninstall or replace"; paused updates say "resume"; paused disk encryption says "resume" and
  is an optional step; Time Machine that is set up but not backing up says "connect the drive"; a Mac
  already on its newest macOS is not told to install a newer one; a PC with the old BIOS start-up is
  not told to change start-up settings. "The updater can do it for you" only where it can.
- **The Updates page agrees with the report.** Only programs the report says to update start ticked;
  ones to ask about start on Keep; retired and unwanted programs are never offered an update (on the
  Mac too: the old Teams, Office 2011, MacKeeper). The Office step is off when Office is retired, the
  Windows 10 and Windows 11 lines say what the report says, and a modern Excel is never mistaken for
  Office 2011.
- **Screens agree with the list.** A tile never says Good while the list names a problem there, the
  count beside the score is the count of the list, Home's lines match the report, and the before and
  after card names what was fixed, what got worse and what could not be checked, so a score change
  always has a reason. Ignoring a program is never counted as a fix.
- **Missing information is "not known", never good.** A check that could not be made (no winget, an
  unreadable program list, a part of the update check that failed) is not shown as all up to date.
- **Faster on Windows:** a computer with 200 programs gets its report in about a second, not three.

## 2.6.1 - 2026-12-20

- **Start shows the score before the updates.** When the check that Start runs is done, the report
  opens with the score and a card at the top, "Your check is done", with **Continue to updates**.
  Before, it went straight to the updates.

## 2.6.0 - 2026-12-20

- **A new look for both apps: Clear.** The green street-sign look is replaced by a calmer, lighter
  one: a light grey sidebar, pale pages, white cards with soft shadows and one teal accent. Headings
  use the computer's own display font (Segoe UI Variable on Windows, the system font on the Mac).
- **The score is a ring** that fills as far as the score, with the number in its middle; before and
  after scores and History show the number on a soft grey plate.
- **The report's tiles say their status in words** (Good, Needs a look, Problem, Update ready)
  instead of only a coloured dot.
- **Home:** the big card is white, with Start in teal and the two steps under it.
- **A new icon:** a teal plate with QAC in white, for the apps, the installers and the launcher.
  It shows QAC at every size, with bold letters that stay sharp even at the smallest, and the logo
  in the apps' sidebars is the same picture as the icon.
- **Opening the app shows something at once.** On Windows a small "Starting" window appears while
  the app loads, and closes when the app is on screen; on the Mac the window opens with "Getting your
  report ready" until the report is drawn.
- **The word beside the score follows the score.** 90 and up says Great, 80 Good, 65 Fair, below
  that Needs work, and the headline says the same ("in great shape: a few things can make it even
  better" when something is still left to do). Before, one small item left turned 93 into "Fair".
- **Signed installers.** The Windows installer and app are signed with Microsoft Artifact Signing, so
  Windows shows who made them. The Mac installer and app are signed with a Developer ID and notarized
  by Apple, so the Mac opens them without Open Anyway. `tools\qac-build\release-windows.ps1` and
  `release-mac.ps1` make them.

## 2.5.0 - 2026-12-18

- **Mac: fits smaller screens too.** The window can be made as small as 720 x 560 (it could not be
  narrower than about 1120 before, so on a small screen the page scrolled sideways). The page narrows
  to fit, the sidebar becomes a rail of icons in a narrow window, and "Need a hand?" no longer
  disappears on a 13-inch screen: in a short window it is a small sign with its words in a tooltip.
- **Windows: fits smaller screens.** Every page works from the smallest laptop screens up (1280 x 720
  at 150% scaling), and the window can be made as narrow as 720, such as half a laptop screen.
- **The sidebar:** in a narrow window it becomes a rail of icons, each name in a tooltip, with
  "Need a hand?" as a small sign. In a short window its list scrolls, so the "Need a hand?" card is
  never cut off.
- **Updates:** when there is not room for both columns of the choose screen, it becomes one column
  that scrolls (before, the programs could disappear on a small screen). In a narrow window the
  steps go above the heading; in a short one the heading is smaller.
- **Tiles and lines:** the report's four tiles go two to a row and Home's training tiles one under
  another when narrow, and the page footer and Settings' last line wrap instead of cutting off.

## 2.4.0 - 2026-12-17

- **Windows and Mac, Updates: nothing is removed unless you choose it.** Before, a program the app
  suggests removing (out of support, unwanted or not needed) was already set to Remove, so pressing
  Start removed it without anyone choosing that; on one PC this started removing Microsoft Office
  2021. Now each one shows why and starts on Keep; only you choose Remove.
- **Windows and Mac, Office:** an Office whose support has ended (2007 to 2021, and Office 2011 for
  Mac) is still said to be out of support, and now also that it still works and a newer Office or
  Microsoft 365 is safer. Like every program, it starts on Keep.
- **Windows, Updates:** while a program waits its turn, its row says what will happen ("Will update it
  from version 1.4 to 1.8", "Will remove it"). While the app waits for an uninstaller that was open on
  screen, it says that if you closed or cancelled it, you can choose Skip this one in the ... menu.
- **Windows, Updates: a technical log of each update run.** For whoever helps with the PC: every
  command the run started (and as which account), how each ended (with its exit code) and after how
  long, what each printed, and winget's own log of each winget command, such as the address a
  download failed at. History's update rows have a **Technical log** link that opens it in
  Notepad. The newest 30 are kept, in `C:\ProgramData\QAC Computer Guardian\logs`.
- **The installers' names say their version:** `Install QAC Computer Guardian 2.4.0.exe`, and on the
  release page `Install QAC Mac Guardian 2.4.0.zip`, so a copy on a USB stick or in Downloads shows
  which one it is.

## 2.3.0 - 2026-12-17

- **Windows, Updates: simpler Programs list.** Each program shows its name, one label and a few
  words; the versions and the whole reason show when you point at it. The choices are Update,
  Remove and Keep; "Don't suggest it again" moved to the row's ... menu. Calmer colours (amber
  instead of red), and a shorter line above Start ("Start will update 3 programs, remove 1 program
  and update Windows, Office and Dell drivers.").
- **Windows, Updates:** the Windows and drivers column is narrower and its cards say less, so the
  Programs list has more room. Long program names end in ... instead of wrapping.
- **Windows:** on a short laptop screen (such as 1366 x 768, or 1280 x 720 after Windows' scaling)
  the app is drawn a touch smaller, so more fits.
- **Windows:** the app and its installer draw sharp text on every screen. Before, their text could
  look blurry when the screen's Scale setting had changed since Windows started, or on a second
  screen with a different scale.
- **Windows and Mac, the old Teams:** "Teams Machine-Wide Installer" and the old Microsoft Teams
  (1.x) are now suggested for removal. Microsoft retired them in 2025 and took their downloads
  away, so the Windows app no longer offers an update for them that could only fail. The new
  Teams is not affected.
- **Windows, Updates:** when a program's download is gone from its maker's site, the app says so
  ("Its maker no longer offers this download.") instead of "It did not finish."

## 2.2.1 - 2026-12-17

- **Mac, Updates and the check:** a fix release is now found when the app gives only two numbers,
  such as Firefox 162.0 when 162.0.1 is out. The third number counts when it looks like a fix
  number (under 100), not a build number, so an app that says 1.5 is not told 1.5.4521 is newer.

## 2.2.0 - 2026-12-16

- **Mac, Updates: Install Homebrew.** On a Mac with Apple silicon and macOS 15 or later that does not
  have Homebrew, Updates offers to install it. The newest version is downloaded at that moment from
  Homebrew's own releases, checked to be signed by Homebrew and notarized by Apple, and installed
  after macOS asks for the Mac's password in its own window.
- **Mac, Updates:** with Homebrew, an app it can simply put in place (such as Firefox in
  Applications) is updated with it: the old version goes to the Trash, Homebrew installs the newest,
  and keeps it up to date from then on. If that fails, the old version is put back.
- **Mac, Updates:** Homebrew and Microsoft AutoUpdate are no longer listed as "Not on this Mac" when
  the Mac does not have them.

## 2.1.1 - 2026-12-16

- **Mac, Updates:** the choices for each app (Update, Remove, Keep, Ignore) and the tabs over the
  list are now in the QAC look on every Mac, as in the Windows app. On macOS 10.13 and older they
  were Apple's blue. The search box hint sits at the left, and an app whose file is not found
  shows a plain app icon instead of a black one.
- **Mac:** an app's own uninstaller (such as "Uninstall Torch" beside Torch) is shown with that app,
  not as an app of its own, in the report and in Updates. Removing the app removes it too.

## 2.1.0 - 2026-12-16

- **Learn about AI:** the French course button and the "English and French" label are gone.
- **Installers:** clearer messages. If a file is missing they say to
  download the installer again; an older installer says "This installer has an older one".
- The reminder now says "Time to check your computer", and **Save report** names its file
  "Computer report".
- The check and update scripts hold only what the apps use, in `apps/core`. Past checks load as
  before.

## 2.0.0 - 2026-12-16

- **New names:** QAC Computer Updater is now **QAC Computer Guardian**, and QAC Mac Updater is now
  **QAC Mac Guardian**.
- Installing over an old version moves the checks and settings to the new name, and removes the
  old app, Start menu shortcut and reminder. The Windows 11 files already copied are kept.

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
- Windows 11 files are never taken from the drive Windows is on (such as Downloads, beside a
  copied installer), and never through a link.
- The tests check that the installer exe is rebuilt whenever a file it carries changes.

## 1.9.0 - 2026-12-16

- `tools/qac-build/build.ps1` puts both installers in one folder, or just one of them with
  `-Apps Windows` or `-Apps Mac`.

## 1.8.0 - 2026-12-16

- **A tidier repository:** `apps/` holds both apps (`windows`, `mac`, `shared`, `install`, `brand`).
  Installed apps keep their own layout, so updating them works as before.

## 1.7.0 - 2026-12-16

- **Scam safety lessons** in both apps: a new page with 9 short lessons (about 3 minutes each)
  on the scams AI makes more convincing: copied voices, fake video calls and investment ads,
  perfect emails, parcel and toll texts, fake bank and tax calls, fake virus warnings and "paste
  this" tricks, locking accounts, and what to do if it happens. Each lesson shows a realistic
  picture of the scam with its warning signs appearing one by one, asks one question, and ends
  with one habit to remember. Progress is kept only on the computer. The words are in
  `apps/shared/lessons.json` and their sources in `apps/shared/LESSONS.md`.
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

- **One version for both apps.** Both apps and their installers now say 1.6.0 (they were 1.0.0 and
  1.0.3). `VERSION`, this file, `tools/set-version.js` and a test keep every place in step. Each
  saved check records the version that made it.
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

QAC Computer Updater 1.0.0, QAC Mac Updater 1.0.3.

- 2026-12-16: Scroll bars always show when a page needs one (QAC Mac Updater 1.0.3). QAC Mac
  Updater works on macOS 10.12 (1.0.2), and fixes from an audit.
- 2026-12-15: QAC Computer Updater and QAC Mac Updater (1.0.0): installed one-window apps with
  the check, updates, password strength, "Learn about AI" and "Who to ask for help". A confirmed
  restore point before every update.
