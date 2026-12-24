# Password checker: what both apps show

A page in both Guard & Guide apps ("Password strength" in the rail) that teaches what makes a password strong,
for adults and older children. Try a public example or a made-up password. The meter explains its
rating, gives one next step and links the advice to everyday choices.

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
  phrases, the table of accented letters and the table of letter pairs.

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
  reason: 'plain explanation with no echoed input',
  checks: [ { id: 'length'|'common'|'pattern', ok: bool, title, detail } ],  // this order
  found: [ { kind: 'common'|'phrase'|'word'|'wordlike'|'year'|'sequence'|'keyboard'|'repeat',
             shown: 'a very common password ("password")', hidden: 'a very common password' } ],
  tip: 'one plain next step' }
```

- Only the first 64 characters are looked at, and both boxes take at most 64, so a huge paste
  cannot slow the app down.
- Public examples always display a warning against reuse. Their labels illustrate the
  pattern, not permission to use the displayed string.
- No elapsed time, hardware assumptions or claims about a particular account appear in the
  result. The local rating uses five bands. Inputs shorter than 16 characters or with a
  recognized pattern or well-known phrase cannot reach Strong. A common base or an input shorter
  than 12 characters rates Weak at best. The three checks are length, common passwords and patterns.
- The app cannot tell if a password was randomly chosen, stolen or used elsewhere.
  The explanation covers AI and the limits of these checks. No input goes to an AI service.
- Words are priced the way attackers guess them: words on the lists by their place in them;
  other words, from a word list of tens of thousands, by length (10^(3.2 + length/3) guesses, at
  most what guessing every letter costs). Letters that seldom follow each other in words and names
  (a table of letter pairs) are random letters, not a word, so a password manager's password is not
  called familiar words; but only in a text whose letters are like that throughout, so an unusual
  surname (Krawczyk) next to other words stays a name. A space or symbol used again between words
  costs only "same as before" (x2), so maple-rocket-whisper is not priced as three random symbols. A
  word of one to three letters that is not on the lists (a, to, the), on its own between spaces,
  hyphens, underscores or dots, costs 10, 100 or 1,000 guesses.
- Three letters in order are a pattern at the ends of the alphabet (abc, xyz), four or more
  anywhere: random passwords and words have three by chance (hij). Two letters twice are a repeat on
  their own (abab), not inside a longer word (wanderer).
- What hides a weak password does not make it strong. An accented letter counts as the
  plain one. A name or word in another alphabet is priced by its length, as above. A password typed
  twice costs its first copy, times the number of copies. The keyboard's columns (1qaz, !QAZ, zse4)
  are keyboard runs too. The digits of a number cost ten guesses each, and the signs people write in
  one x2 (12/05/85), so a phone number or a birthday adds much less than as many other characters.
  Sayings, quotes and titles many people know (a short list) are found by their letters alone,
  whatever the capitals, spaces and symbols, also with look-alikes (f0rce) or & for "and", and cost
  100,000 guesses.
- The checks "Not a common password" and "No easy patterns" look at every piece, not only the
  cheapest way to guess it, so 123456 fails both. A common password counts when it, with all its
  copies, is at least half of the text, a well-known phrase also when the text goes on; if it is not
  the whole text, the page says "It is built on ...". A small common word inside a passphrase is fine.
- Recommend five unrelated words chosen at random or a unique password of at least 16
  random characters generated by a password manager. No character mix is required.
- The real danger for most people is not guessing but reuse, leaks and fake sign-in pages; the
  "A different password for each account" lesson says so in plain words.
- `QacPasswordCheck.lessons`: `[ { id, title, text } ]`, the short lessons, in order (an even number,
  so they fill two columns).
- `QacPasswordCheck.mfa`: `{ title, text, points: [ ... ], note }`, the 2-step verification (MFA)
  card. Sources: Get Cyber Safe (Government of Canada) "Multi-factor authentication": turn it on
  wherever it is offered, in each account's security settings; Microsoft Research, "How effective
  is multifactor authentication at deterring cyberattacks?" (May 2023): MFA lowered the risk of
  compromise by 99.22%, and authenticator apps did better than text-message codes.
- `QacPasswordCheck.examples`: `[ { text, note, button? } ]`, examples from very weak to very
  strong; selecting one puts it in the box (shown, since it is not anyone's password).
- `QacPasswordCheck.page`: the page's fixed wording `{ title, intro, privacy, placeholder, show, hide,
  prompt, meterTitle, reasonTitle, checksTitle, foundTitle, lessonsTitle, examplesTitle, examplesNote }`;
  `examplesNote` is shown under "Examples" on both apps.

## The page (both apps, in the Guard & Guide look of docs/DESIGN.md)

For adults who are not technical, and older children: calm and plain, like the rest of the app.
No brick wall, no rainbow of character colours, no confetti. Top to bottom:

1. Title and intro (`page.title`, `page.intro`).
2. The privacy note: a soft green panel (#E6F4F1, text #115E59) with a lock icon.
3. Three quick choices use the same private selection flow as the full example list.
   Selecting a public sample clears the previous entry before revealing the example.
   Typing or pasting over it returns to hidden input unless the person chose Show.
4. The entry card has a Show/Hide button, a five-segment meter and a lock that closes
   at Strong. "What stands out" explains the rating. Screen readers receive the strength
   and plain explanation. No part of a hidden password is included in announcements.
5. The checklist and improvement cards show findings with one practical next step.
   The three checks use pending, met and needs-attention icons. The findings stand under
   "Easy to guess:", so they do not read as advice. Hidden findings are
   grouped by kind. Shown findings can identify the relevant piece of text.
6. Two-column habit cards lead with memorable passphrases and password managers.
   The teal-framed two-step verification card follows, then the full list of examples.
7. Respect the system setting for reduced motion. The test suites exercise layout,
   example selection, typing, clearing and accessibility on both platforms.
8. When the checker or its word lists cannot be read, the page has only its title, the privacy
   note and "The password checker could not be opened. Reinstalling Guard & Guide puts it back."
   Nothing is rated: without the lists common words would look strong.
