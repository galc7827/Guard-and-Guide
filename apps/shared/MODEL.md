# The report model

`reportModel(checks, updates, opts)` in `apps/core/app/engine.js` (JavaScript, run by the Mac app in
JavaScriptCore) and `Get-QacReportModel -Checks <array> -Updates <array>` in
`apps/windows/QacEngine.ps1` return the same structure (`test/qac-model.test.js` proves it on every
sample). Personal wording: "your computer", no owner, nickname, visit, technician steps, email text.
Rules come from `apps/core/app/kb.js` (`apps/shared/kb.json` for the PowerShell side).

Input: `checks` = `[ { at: ISO, scan: <scan JSON> } ]` (any order; sorted oldest first),
`updates` = the update runs (`[run]` or `{version:1, runs:[run]}`; dry runs ignored).
Nothing to show yet? `reportModel([], ...)` returns the "no check yet" shape (score null, headline
"No check yet", empty lists, `history` still lists update runs).

```
{ version: 1,
  platform: 'windows' | 'mac',
  score: 0-100, grade: 'A'|'B'|'C'|'D'|'F',
  headline: 'Your computer is in good shape' | '... is in fair shape: a few things need attention'
          | 'Your computer has some important problems',
  condition: 'good' | 'fair' | 'poor',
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
- Dates stay ISO strings; the apps format them ("5 days ago") themselves.
