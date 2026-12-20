# The report model

`reportModel(checks, updates, opts)` in `apps/core/app/engine.js` (JavaScript, run by the Mac app in
JavaScriptCore) and `Get-QacReportModel -Checks <array> -Updates <array>` in
`apps/windows/QacEngine.ps1` return the same structure (`test/qac-model.test.js` proves it on every
sample). Personal wording: "your computer".
Rules come from `apps/core/app/kb.js` (`apps/shared/kb.json` for the PowerShell side).

Input: `checks` = `[ { at: ISO, scan: <scan JSON> } ]` (any order; sorted oldest first),
`updates` = the update runs (`[run]` or `{version:1, runs:[run]}`; dry runs ignored).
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
          | 'Your computer has some important problems',                            // D, F
  condition: 'good' | 'fair' | 'poor',     // from the grade: A, B good; C fair; D, F poor
  heldDownBy: [ text ],                    // what limits the score, plain words (all of them)
  lastChecked: ISO,                        // `at` of the newest check
  computer: { name, model, os },           // "Dell Inspiron 5559", model id ('' on Windows), "Windows 10 Home 22H2"
  counts: { pass, warn, fail, info, unknown },
  attention: [ { id, status: 'fail'|'warn', title, detail, explain, action } ],   // most important first
  optional: [ { id, title, detail, explain, action } ],   // extra steps, not expected, not scored
  sections: [ { key, title, items: [ { id, status: 'pass'|'warn'|'fail'|'info'|'unknown',
                                       title, detail, explain, action } ] } ],     // report order
  programs: { total, flagged: [ { name, version, kind, verdict, why } ], leftAlone: [ name ] },
  changes: null | { from: ISO, afterUpdate: bool, scoreBefore, scoreAfter, gradeBefore, gradeAfter,
                    fixed: [ title ], newProblems: [ title ], stillOpen: n, updated: [ text ] },
                    // newProblems: the same problem heading as attention ("Firewall is off"), not the check's name
  history: [ { kind: 'check', at, score, grade, summary }
           | { kind: 'update', at, summary } ] }      // newest first
```

- `title` = the check's name, `detail` = what was found ("Off", "Weak (38%)"), `explain` = what the
  check is about, `action` = what to do (only when status is warn/fail; otherwise `''`).
- `attention` is every warn/fail check: fails first, then by weight (as the score weighs them),
  then report order.
- `optional`: steps that can be taken but are not expected, shown apart and never scored. Today
  only disk encryption that is off (BitLocker / Device Encryption, FileVault), where it can be
  turned on; most people never use it, so it is not counted in the score either way.
- `programs.flagged`: `kind` pup | remote | old | flag | unknown; `verdict` remove | ask | update.
  `leftAlone`: programs the person chose to leave as they are (not flagged anywhere).
- `changes`: newest check against the one before; `afterUpdate` when an update run finished
  between them (`updated` then lists what it did). `null` with only one check.
- `history`: every check (score, grade) and update run, newest first; ties: check before update.
- `condition` and `headline` follow the grade (grade A is 90 and up, B 80, C 65, D 50), never only
  whether something is left to do: "something left" is any item at warn or fail. With no score,
  `condition` is fair when something is left, else good. The apps show the grade's word beside it:
  A Great, B Good, C Fair, D or F Needs work.
- Dates stay ISO strings; the apps format them ("5 days ago") themselves.
