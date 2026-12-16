# Changes

Every version of the Computer Check-Up Kit, newest first. One version number covers everything on
the stick: the check-up tools, QAC Computer Updater (Windows) and QAC Mac Updater. The number is
in `VERSION`; `node tools/set-version.js X.Y.Z` writes it everywhere (see "Versions and updates" in
README.md).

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
