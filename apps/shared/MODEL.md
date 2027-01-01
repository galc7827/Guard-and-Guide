# The report model

`reportModel(checks, updates, opts)` in `apps/core/app/engine.js` (JavaScript, run by the Mac app in
JavaScriptCore) and `Get-QacReportModel -Checks <array> -Updates <array>` in
`apps/windows/QacEngine.ps1` return the same structure (`test/qac-model.test.js` proves it on every
sample). Personal wording: "your computer".
Rules come from `apps/core/app/kb.js` (`apps/shared/kb.json` for the PowerShell side).

Input: `checks` = `[ { at: ISO, scan: <scan JSON> } ]` (any order; sorted oldest first),
`updates` = the update runs (`[run]` or `{version:1, runs:[run]}`; dry runs ignored). An entry with only
choices of what to leave alone (`id: 'choices'`, or on the Mac a run with nothing else in it) is not a run:
it counts for the programs left alone, from its `startedAt` on (without one: for every check).
`opts.kept` = the `kept` list of `kept.json` in the data folder, the websites and extensions the person chose to
keep: `{ version: 1, kept: [ { kind: 'website'|'extension', name, id (an extension's), browser, user, at, until } ] }`.
Each counts for the checks from `at` on; `until`, when there, is when the person chose otherwise. (PowerShell:
`-Options @{ kept = ... }`.)
Nothing to show yet? `reportModel([], ...)` returns the "no check yet" shape (score null, headline
"No check yet", empty lists, `history` still lists update runs).

```
{ version: 1,
  platform: 'windows' | 'mac',
  score: 0-100, grade: 'A'|'B'|'C'|'D'|'F',
  headline: 'Your computer is in great shape'                                       // A
          | 'Your computer is in great shape: a few things can make it even better' // A, something left
          | 'Your computer is in good shape'                                        // B
          | 'Your computer is in good shape: a few things can make it better'       // B, something left
          | 'Your computer is in fair shape: a few things need attention'           // C
          | 'Your computer needs a few important fixes'                             // D, F
          // with exactly one thing left (one item at warn or fail):
          | 'Your computer is in great shape: one thing can make it even better'    // A
          | 'Your computer is in good shape: one thing can make it better'          // B
          | 'Your computer is in fair shape: one thing needs attention'             // C
          | 'Your computer needs one important fix',                                // D, F
  condition: 'good' | 'fair' | 'poor',     // from the grade: A, B good; C fair; D, F poor
  heldDownBy: [ text ],                    // what limits the score, plain words (all of them)
  lastChecked: ISO,                        // `at` of the newest check
  computer: { name, model, os },           // "Dell Inspiron 5559", model id ('' on Windows), "Windows 10 Home 22H2"
  counts: { pass, warn, fail, info, unknown },
  attention: [ { id, status: 'fail'|'warn', title, detail, explain, action, variant, fix } ],   // most important first
  optional: [ { id, title, detail, explain, action } ],   // extra steps, not expected, not scored
  sections: [ { key, title, items: [ { id, status: 'pass'|'warn'|'fail'|'info'|'unknown',
                                       title, detail, explain, action, variant, fix } ] } ],     // report order
  programs: { total, flagged: [ { name, version, kind, verdict, why } ], leftAlone: [ name ] },
  changes: null | { from: ISO, afterUpdate: bool, scoreBefore, scoreAfter, gradeBefore, gradeAfter,
                    fixed: [ title ], newProblems: [ title ], worse: [ title ], better: [ title ],
                    leftAlone: [ title ], notCounted: [ title ], nowCounted: [ title ],
                    stillOpen: n, updated: [ text ] },
                    // fixed, leftAlone, notCounted, nowCounted: the check's name ("Firewall"; in fixed and
                    // leftAlone `old-software` by the problem it was: "Old versions that need an update");
                    // newProblems, worse, better: the same problem heading as attention ("Firewall is off")
  history: [ { kind: 'check', at, score, grade, summary }
           | { kind: 'update', at, summary } ] }      // newest first
```

- `title` = the check's name, `detail` = what was found ("Off", "Weak (38%)"), `explain` = what the
  check is about, `action` = what to do (only when status is warn/fail; otherwise `''`).
- `fix`: what the app itself can do about it (a button on the newest report), else `null` (also of a check that is
  fine because the person keeps something, to change that):
  `{ kind, button, title, text, yes, words, items }`, with the words of KB `qacFixes`. `notifications`: items
  `{ name (the website), where, places: [ { browser, user, profile } ] }`; `extensions`: items
  `{ name, where, why, off, places: [ { browser, user, profile, id } ] }`; `settings`: items `{ id, name }`,
  the protection settings that are off. A website or an extension that the person keeps now has `kept: true`.
- `variant`: the kind of problem, when a check has more than one (the KB words `id/variant`), else
  `''`. The pages use it for their own lines: `browsers` `frozen` (every browser that is not fine
  can no longer be updated on this system: nothing is waiting) or `mixed` (some can no longer be
  updated, others have an update or are out of date; one from before the last version for this system is
  out of date: it can still get that one); `old-software` `update` (all are old versions
  that a free update fixes: something is waiting) or `mixed` (some are); `os-support` `esu`,
  `enroll` (Windows 10 that can still sign up for Microsoft's extended security fixes) or
  `last` (a Mac with no newer macOS to move to that gets fixes: `fail` when its own gets none any
  more, `warn` when it soon will not); `os-latest` `fixable`;
  `encryption` `home` or `suspended` (paused, also while it was still encrypting, not when it was
  never turned on: encrypted, but without protectors); `firewall`
  `partial`; `antivirus` `defender` or `last` (Mac: XProtect is old because this Mac is on its last
  macOS; not a second score limit); `updates-auto` `paused` (Windows: updates paused until a date;
  resume them, not "turn them back on") or `notify` (Windows only tells about updates);
  `auto-login` `stored` (Windows: automatic sign-in is off but
  an old copy of the password is still stored: a warning);
  `secure-boot` and `tpm` `legacy` (legacy BIOS: not changed by the person); `mac-parts` `newest`
  (already on its newest macOS); `backup` `stale` (Time Machine or File History set up,
  no backup lately; since July 2026 File History's date can stand still, so a later one is `unknown`);
  `battery` `service` (the system says it needs service, not worn); `wifi-security` `wep`.
  Some checks use other words for their `action` (or heading) when those fit better, for example a
  remote-control or unwanted program found only among what starts with the computer ("not
  installed"), an old program the Updates page cannot update, an old Office (it still works: plan for
  a newer one), a program installed for another account, Homebrew command-line tools, or a browser
  left as it is by choice. These words never change `variant`: the pages read `variant` as before.
- `unknown` (not counted in the score) means the check could not tell: nothing was read, or the
  list it needs could not be read. Missing data is never "fine". This includes: no automatic-update
  settings read (`updates-auto`), no remote-access settings read (`remote-services`), SmartScreen
  not read or an unknown value, and an empty or unreadable list of programs (`pups`,
  `unusual-apps`, `old-software`, and `remote-tools` when nothing else found one),
  `app-updates` when its list is empty and part of the check failed, and `backup` (File History, when no
  other backup was found), `dns` and `shares` when Windows gave no answer.
- `attention` is every warn/fail check: fails first, then by weight (as the score weighs them),
  then report order. Everything in it counts toward the score.
- Each program is named under one item only. Unwanted and unusual programs, remote-control apps,
  outdated programs (`old-software`) and web browsers have their own items, so `app-updates` leaves
  them out even when winget or Homebrew lists a newer version (also in its "left as they are"
  note). With nothing left to list it says "No other programs to update" when the list named
  any, "No updates found" when some programs could not be checked, else "All up to date".
- `optional`: steps that can be taken but are not expected, shown apart and never scored. Today
  only disk encryption that is not on (BitLocker / Device Encryption, FileVault), where it can be
  turned on, or paused (variant `suspended`: resume it); most people never use it, so it is not
  counted in the score either way.
- `programs.flagged`: `kind` pup | remote | old | flag | unknown; `verdict` remove | ask | update |
  keep (old, but paid for and still working, such as an old Office: only the reason is shown;
  remove where it no longer opens: Office 2011 on macOS 10.15 and later).
  `leftAlone`: programs the person chose to leave as they are (not flagged anywhere).
- `changes`: newest check against the one before it of the same computer (`scan.device.key`; a check
  without one counts as this computer's); `afterUpdate` when an update run finished
  between them (`updated` then lists what it did, only real changes: no "Updated Microsoft Office"
  or "Updated drivers" when there was nothing to update). A run that did nothing is no update: its restore
  point could not be made, or everything was skipped. `null` with no such check. When not
  null, every list is there (an empty list when there is nothing in it). Every change of the score
  has a named cause in one of these lists:
  - `fixed`: a check that was warn/fail and is now pass, and not only because the person chose
    "Ignore", and not a browser whose only problem was an update that could not be looked for this
    time (a note, unknown or "left as they are" is not fixed).
  - `newProblems`: a check that is warn/fail now and was not before (pass, info, unknown or not there).
  - `worse` / `better`: a check that was warn/fail and still is, now worse (warn to fail, or a lower
    score limit) or better (fail to warn, or a higher limit). Battery worn further shows here.
  - `leftAlone`: a check that was warn/fail and is pass only because the person chose "Ignore".
  - `notCounted`: counted in the score before (pass, warn or fail), not now (unknown, a note, or not
    part of this check), and a browser whose update could not be looked for this time.
  - `nowCounted`: not counted before (unknown, a note, or not there) and pass now.
- `history`: every check (score, grade) and update run, newest first; ties: check before update.
  `summary`: "3 to fix, 17 to look at" or "Nothing to look at" for a check; what a run did and left
  ("Updated 2 programs, installed Windows updates (1 thing could not be finished)").
- `condition` and `headline` follow the grade (grade A is 90 and up, B 80, C 65, D 50), never only
  whether something is left to do: "something left" is any item at warn or fail, and exactly one
  such item uses the "one thing" headline. With no score,
  `condition` is fair when something is left, else good. The apps show the grade's word beside it:
  A Great, B Good, C Fair, D or F Needs work.
- Dates stay ISO strings; the apps format them ("5 days ago") themselves.
