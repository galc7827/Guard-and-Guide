# Password checker: what both apps show

A page in both QAC apps ("Password strength" in the rail) that teaches what makes a password strong,
for adults who are not technical and older children. You type a password and see, as you type:
a strength meter, how long a computer would take to guess it, a checklist, what makes it weak, and one next step. Below it: short,
illustrated lessons and examples.

## Privacy (must hold in both apps)

- Nothing typed is saved, logged, sent anywhere, put on the clipboard, or passed to another
  program. No network. The box is cleared when you leave the page and when the window closes.
- No command or log gets the text: Windows passes it to the checker function as a parameter value
  (never built into script text; an administrator's PowerShell logging policy could still record
  parameter values); the Mac calls the function with it as an argument. The shown box has
  no copy, cut, drag, right-click menu, Look Up, Services, spelling or text prediction.
- The box hides what is typed (dots) until "Show" is pressed. While hidden, `found` is shown with
  `hidden` texts (no pieces of the password), never `shown`.
- One of the page's examples is shown without pressing "Show". As soon as something is typed or
  pasted over it or into it, that is the person's own, so the box hides it again.
- The page says so: "This app does not save or send what you type, and it is cleared when you leave
  this page. On a work or school computer, try a password like yours, not the real one." It speaks
  only for this app, because a workplace's own logging (above) could record more.

## The engine

- JavaScript: `apps/core/app/password.js`, global `QacPasswordCheck` (also `module.exports`). The Mac app
  runs it in JavaScriptCore like engine.js.
- PowerShell: `apps/windows/QacPassword.ps1`, `Get-QacPasswordCheck -Text <string>`. Same result,
  checked by test/password.test.js. Its word lists come from `apps/shared/password.json`, written
  by `node tools/export-password.js` (a test checks it is current), together with the well-known
  phrases and the table of accented letters.

`QacPasswordCheck.check(text)` returns:

```
{ empty: bool,                       // nothing typed: draw the page's empty state
  length: n,                         // characters (UTF-16 code units), at most 64
  classes: { lower, upper, digit, symbol, other },   // bools: kinds of character used
  bricks: [ { kind: 'lower'|'upper'|'digit'|'symbol'|'other', weak: bool } ],
                                     // one per character; weak = part of something guessable
  log10: number,                     // log10 of the guesses needed (2 decimals)
  level: 0..4,                       // -1 when empty
  label: 'Very weak'|'Weak'|'Fair'|'Strong'|'Very strong',   // '' when empty
  color: 'red'|'orange'|'yellow'|'green'|'teal',              // '' when empty
  crack: 'Instantly' | 'About 3 minutes' | ... | 'About 40 years' | 'Over 100 years',
  compare: 'Guessing software would find it almost at once.' | ... | 'Very hard to guess, even for criminals with powerful computers.',
  checks: [ { id: 'length'|'common'|'pattern'|'mix', ok: bool, title, detail } ],  // this order
  found: [ { kind: 'common'|'phrase'|'word'|'wordlike'|'year'|'sequence'|'keyboard'|'repeat',
             shown: 'a very common password ("password")', hidden: 'a very common password' } ],
  tip: 'one plain next step' }
```

- Only the first 64 characters are looked at, and both boxes take at most 64, so a huge paste
  cannot slow the app down.
- Typing one of the page's own examples gets the tip "This is an example from this page, so do not
  use it..." (when it is Fair or stronger): they are published, so never safe to use.
- Guess time is realistic, not alarming and not flattering. It is for a criminal with a rig of
  modern graphics cards guessing against a website's stolen password list that was stored with a
  fast scramble: about a trillion (10^12) guesses a second. One RTX 5090 tries about 220 billion
  MD5 or 330 billion NTLM guesses a second (hashcat benchmarks, 2025), and criminals use several.
  Sites that store passwords well are far slower to attack, and a sign-in page allows only a few
  tries, so this is the bad case. Levels follow that time: under a second Very weak, under a day
  Weak, under a year Fair, under 100 years Strong, else Very strong.
- Above 100 years the time is just "Over 100 years": a bigger number would claim more than
  anyone can know, as computers get faster every year.
- Words are priced the way attackers guess them: words on the lists by their place in them;
  other words, from a word list of tens of thousands, by length (10^(3.2 + length/3) guesses, at
  most what guessing every letter costs). A space or symbol used again between words costs only
  "same as before" (x2), so maple-rocket-whisper is not priced as three random symbols. A word of
  one to three letters that is not on the lists (a, to, the), on its own between spaces, hyphens,
  underscores or dots, costs 10, 100 or 1,000 guesses.
- What hides a weak password does not make it strong. An accented letter counts as the
  plain one. A name or word in another alphabet is priced by its length, as above. A password typed
  twice costs its first copy, times the number of copies. The keyboard's columns (1qaz, !QAZ) are
  keyboard runs too. Sayings, quotes and titles many people know (a short list) are found by their
  letters alone, whatever the capitals, spaces and symbols, and cost 100,000 guesses.
- The checks "Not a common password" and "No easy patterns" look at every piece, not only the
  cheapest way to guess it, so 123456 fails both. A common password or phrase counts when it, with
  all its copies, is at least half of the text; if it is not the whole text, the page says "It is
  built on ...". A small common word inside a passphrase is fine.
- The advice is five or more unrelated words: four very common ones are guessed within a year.
  When every check is met and the rating is still below Strong, the next step says why ("These are
  very common words. Add one or two less common ones.").
- The real danger for most people is not guessing but reuse, leaks and fake sign-in pages; the
  "A different password for each account" lesson says so in plain words.
- `QacPasswordCheck.lessons`: `[ { id, title, text } ]`, the short lessons, in order (an even number,
  so they fill two columns).
- `QacPasswordCheck.mfa`: `{ title, text, points: [ ... ], note }`, the 2-step verification (MFA)
  card. Sources: Get Cyber Safe (Government of Canada) "Multi-factor authentication": turn it on
  wherever it is offered, in each account's security settings; Microsoft Research, "How effective
  is multifactor authentication at deterring cyberattacks?" (May 2023): MFA lowered the risk of
  compromise by 99.22%, and authenticator apps did better than text-message codes.
- `QacPasswordCheck.examples`: `[ { text, note } ]`, examples from very weak to very
  strong; selecting one puts it in the box (shown, since it is not anyone's password).
- `QacPasswordCheck.page`: the page's fixed wording `{ title, intro, privacy, placeholder, show, hide,
  meterTitle, crackTitle, checksTitle, foundTitle, lessonsTitle, examplesTitle, examplesNote }`;
  `examplesNote` is shown under "Examples" on both apps.

## The page (both apps, in the QAC look of docs/DESIGN.md)

For adults who are not technical, and older children: calm and plain, like the rest of the app.
No brick wall, no rainbow of character colours, no confetti. Top to bottom:

1. Title and intro (`page.title`, `page.intro`).
2. The privacy note: a soft green panel (#E6F4F1, text #115E59) with a lock icon.
3. One card: the box (hidden by default) and a Show/Hide button (typing goes on where it was; on
   Windows, after Show, at the end). Under a divider, left: a lock icon in the level colour (it closes at Strong and up), "Strength", the
   label in the sign typeface and level colour ("Waiting for a password" before anything is typed),
   and a meter of 5 segments (empty segments #EAECF0). Right: the "Time to guess" sign, drawn like
   the score sign (white plate, 2-3 px ink border), with `crack` in the sign typeface and `compare`
   under it in small grey text.
4. Two cards side by side, as tall as their words need. "Checklist": the 4 checks with status dots
   (good: green tick; not met: amber "!"; empty page: grey ring). "What makes it easier to guess":
   `found` with amber "!" dots (while hidden, equal ones are one line: "A common word or name (3
   times)"). When nothing is found: from Strong up a green tick and "Nothing obvious to guess.",
   below that an amber "!" and "Nothing obvious, but a computer can try every combination.". Then the
   next step in the same box as the Overview's "What to do" (paper background, "Next step:" in bold
   green).
5. The 2-step verification card (`mfa`), full width, framed in teal (2 px #0F766E): a 48 px
   icon tile (the phone), the title in the sign typeface, the text, each point with a green
   tick, and the note in small grey text. It is the one step that protects an account even when
   its password is stolen, so it comes right after the result, not among the habits.
6. "Examples" (`page.examplesNote` under the heading): one card of rows like the report rows:
   the example in a monospaced font, its note, a pill in its level colour on the right.
   Selecting one puts it in the box at once, shown, with all of it selected and the keyboard there,
   and brings the box and its rating into view (they are far above).
7. "Good password habits": the lessons as cards in two columns, each with a 40 px icon tile
   in the plain style (#F2F4F7, icon #344054).

Level colours: Very weak #B42318, Weak #C2410C, Fair #B45309, Strong #15803D, Very strong #0F766E.
The engine still returns `bricks` (kind and weak per character); the pages need not draw them.

Screen readers: the results are read as "Strength: Weak" and "Time to guess: Instantly", and read out
when they change as you type; each check's name ends in ", met" or ", not met".

Motion (short and quiet): the meter's segments fill left to right and change colour (about
200 ms), the sign's text cross-fades, checklist dots pop gently, the lock's shackle closes at
Strong. Respect the system's "reduce motion" (Windows: SystemParameters.ClientAreaAnimation;
Mac: accessibilityDisplayShouldReduceMotion): then nothing moves and everything is simply shown.

