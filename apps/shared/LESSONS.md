# Scam safety lessons (both apps)

A short course inside Guard & Guide (Windows and Mac) on the scams AI makes more
convincing. For adults who are not technical: one idea per screen, big buttons, plain words, calm
tone (what to do, not how scary it is). Engaging through realistic pictures of what a scam looks
like, red flags that appear one by one, and a quick "would you fall for it?" question in each
lesson. Grown-up look: the QAC look (docs/DESIGN.md), no cartoons, no mascots, no confetti, no
scores or points.

The words are in `apps/shared/lessons.json` (the one source both apps read; this file is its
contract). `test/lessons.test.js` checks the file; each app's own tests check its page.

## Where it is

The first page under the sidebar's TRAINING label (docs/DESIGN.md): **Scam safety** (line icon: a shield with a
tick, path "M12 3 L20 6 V12 C20 16.5 16.6 20.2 12 21 C7.4 20.2 4 16.5 4 12 V6 Z M8.5 12 L11 14.5
L15.5 10"). The "Learn about AI" page's "Stay safe from AI scams" card gets one more button,
"Take the scam safety lessons" (secondary), that opens it.

## The lessons page (home)

- Title (page title, sign font): the file's `title`; under it the file's `intro`.
- A progress card: a meter of one segment per lesson (done segments green), the words "N of M
  lessons done" (or `startLine` when none is done, or `allDoneLine` when all are), and one primary
  button: "Start the first lesson" / "Continue: <next lesson title>" / "Go over a lesson again"
  (opens lesson 1 when all are done).
- The lessons, as cards in two columns (one column under 900 px of page width): a numbered circle
  (green tick instead of the number when done), the lesson's icon tile, its `title` (card title),
  its `summary` (one line, secondary text), and a small line "<minutes> min" plus a pill: "Done"
  (good) or nothing. The whole card is a button (hand cursor, hover border green, keyboard focus).
- "Your safety habits": a card listing every lesson's `habit` sentence, numbered, each with a
  green tick when that lesson is done and a faint circle when not. Title: `habitsTitle`; under
  it `habitsNote`.
- At the bottom, the lock line (like Learn about AI): `privacyLine`.

## A lesson (the player)

Replaces the page's content (same page, same sidebar item):
- A back link "All lessons" (chevron left) at the top left.
- Caption "LESSON n OF M" (green, small caps style like "FREE COURSE"), the lesson `title`
  (section heading, sign font), and a step meter (one segment per step, done and current green)
  with "Step s of t" beside it.
- The step card: on a page at least 900 wide, text on the left (about 45%) and the picture on the
  right; narrower, the picture under the text. Steps without a picture use the full width.
- Buttons under the card: **Back** (secondary; on step 1 it goes to the lesson list) and **Next**
  (primary) or, on the last step, **Finish lesson** (primary). On a question step, Next is
  disabled until an answer is picked.
- Finishing marks the lesson done (saved at once), then shows the finish screen: a green tick in a
  circle that pops in, "Lesson complete", the lesson's `habit` in a white sign card (sign font,
  2 px ink border, like the password page's "Time to guess" sign), and buttons **Next lesson**
  (primary; absent after the last) and **All lessons** (secondary). After the last lesson the
  finish screen also says `allDoneLine`. When it could not be saved, it says "Your progress could
  not be saved on this computer." (on the Mac: "on this Mac.").

Step kinds (`steps[].kind`):
- `learn`: `title` (card title), `text` (paragraph), optional `points` (short lines, each with a
  small green tick), optional `scene`.
- `spot`: `title`, `text`, a `scene` whose items carry flags, and `flags` (one per flag number, in
  order: `title`, `text`). The picture's numbered markers (amber circle #D97706, white number,
  22 px) appear beside their items, and the matching numbered explanations appear in the text
  column, one pair at a time (about 450 ms apart; all at once without motion).
- `quiz`: `question` (card title), optional `text`, optional `scene`, `choices` (2 or 3 short
  answers, as full-width secondary buttons, stacked), `answer` (index of the right one), `right`
  and `wrong` (the explanation shown after picking). Picking one: the right choice turns green
  with a tick; if a wrong one was picked it turns red with a cross; the other buttons are
  disabled; under them the "What to do" box appears with the label "Right." or "Not quite." and
  `right` or `wrong`. One pick; no score is kept. The right answers are spread over the places
  (never all the second one).
- `act`: what to do if it happened: `title`, `text`, `actions` (numbered, each `title` and
  `text`), optional `phone` (shown large in the sign font, plain text, never a link) with
  `phoneLabel`.

## Pictures (`scene`)

Drawn by the app from the file (no image files): a realistic but plain mock of a phone, a call or
a computer window, in greys with one accent, so it reads as "a screen" and never as a real brand.
Size: about 360 wide (phone frames 300), height to fit. Items fade in one after another (40 ms
apart) when the step appears.

A pretend warning must never be taken for one of the app's own, so over every picture, as wide as
its frame, a band says that it is an example (#FEF0C7, text #93370D semibold, radius 8): the file's
`pictureLabel`, "Example of a scam. Not real.", or the scene's own `label` when the picture is not
of a scam (the real kind of sign-in request: "Example. Not real."). A screen reader finds one thing
named "Picture, example of a scam, not real: ..." with the picture's title (Windows; its words are
inside) or all its words (Mac).

`scene.frame`:
- `phone`: a dark rounded phone (radius 36, 10 px bezel #1D2939), white screen; a top bar with
  `title` (the sender: a name or number) and `subtitle` (e.g. "Text message").
- `call`: a phone showing a call: dark grey screen (#1D2939), the caller's avatar circle
  (initial letter), `title` (name or number, large, white), `subtitle` (e.g. "mobile"), then the
  items (as white text on dark), and at the bottom two round buttons, red (decline) and green
  (accept), drawn only.
- `window`: a computer window (white, radius 12, border #D0D5DD, shadow): a title bar with three
  grey dots and `title` (e.g. "Mail" or the page's name); for `address` (optional), an address bar
  showing it with a small lock or warning icon.

`scene.items[]` (`kind`, `text`, optional `flag`: the marker's number):
- `from`: "From" label (faint) and the text (e.g. a name and an address).
- `subject`: bold line.
- `time`: small faint line (e.g. "Today 9:41").
- `text`: a paragraph.
- `in` / `out`: a message bubble from them (grey, left) / from you (green, right).
- `link`: underlined blue text (drawn only, never clickable).
- `button`: a filled button shape with the text (drawn only).
- `alert`: a red banner (#B42318, white bold text) for fake warnings.
- `steps`: numbered lines (the text split on "|"), in a box, for fake "do this" instructions.
- `wave`: a voice wave (about 24 bars; with motion, the bars rise and fall gently while shown).
- `face`: a video tile (dark, a head-and-shoulders outline, the text as the name label).
- `code`: a large spaced code (e.g. "482 913") in the sign font.

Markers: each item with a `flag` gets the numbered amber marker just outside the item's right
edge (inside the frame for phones), popping in (Invoke-QacPop / the Mac pop) in flag order.

## Progress

`lessons-progress.json` in the app's data folder (Windows: next to settings.json; Mac: the data
folder): `{ "version": 1, "done": ["voice", "email"] }`. Only ids found in lessons.json are kept;
a missing or broken file means nothing is done; written whole (temp file then move). Nothing else
is saved: not the answers picked, not times. Nothing is sent anywhere.

## Rules

- No links anywhere in the lessons: pictures only show made-up addresses as plain text.
  Phone numbers in pictures are fictional (555-01xx); the only real number is the Canadian
  Anti-Fraud Centre's, as plain text.
- Plain words: sentences short, no jargon without a plain explanation.
- Motion: only the app's existing quiet motion, off when the system asks for reduced motion and
  in pictures and tests.
- Keyboard: Tab reaches every button; Enter/Space press them.
- Each step is drawn anew, so the button just pressed is gone: the app puts the person where the
  lesson goes on. Windows: the focus goes to the new title, which Narrator reads, and Next is two
  Tabs away; on the finish screen it goes to the first button, and the habit is read out. Mac: the
  keyboard goes to the button that goes on (on a question, the first answer until one is picked) and
  VoiceOver to the new title. After an answer, on both, the focus goes to Next, the explanation is
  read out, and the names of the choices end in "Right answer." and "Your answer, not right.".

## Mac words

Any step, scene, scene item, flag or action may have a `mac` object: on the Mac, each of its keys replaces the
same key (for example the question names Apple instead of Microsoft, and the "paste this" steps
say Terminal). Windows ignores it.

## Icons (24 x 24 line icons, 2 px stroke, added to both apps' icon lists)

- shieldCheck (the sidebar): M12 3 L20 6 V12 C20 16.5 16.6 20.2 12 21 C7.4 20.2 4 16.5 4 12 V6 Z M8.5 12 L11 14.5 L15.5 10
- sparkle: M12 3 L13.8 8.2 L19 10 L13.8 11.8 L12 17 L10.2 11.8 L5 10 L10.2 8.2 Z M19 15 L19.7 17.3 L22 18 L19.7 18.7 L19 21 L18.3 18.7 L16 18 L18.3 17.3 Z
- phone: M6 3 H9 L11 8 L8.5 9.5 A12 12 0 0 0 14.5 15.5 L16 13 L21 15 V18 A3 3 0 0 1 18 21 A15 15 0 0 1 3 6 A3 3 0 0 1 6 3 Z
- video: M4 7 H14 A2 2 0 0 1 16 9 V15 A2 2 0 0 1 14 17 H4 A2 2 0 0 1 2 15 V9 A2 2 0 0 1 4 7 Z M16 10.5 L22 7 V17 L16 13.5
- mail: M4 5 H20 A1 1 0 0 1 21 6 V18 A1 1 0 0 1 20 19 H4 A1 1 0 0 1 3 18 V6 A1 1 0 0 1 4 5 Z M3.5 6 L12 13 L20.5 6
- chat: M5 4 H19 A2 2 0 0 1 21 6 V15 A2 2 0 0 1 19 17 H10 L6 20.5 V17 H5 A2 2 0 0 1 3 15 V6 A2 2 0 0 1 5 4 Z
- bank: M3 9 L12 4 L21 9 Z M5 10 V17 M9.5 10 V17 M14.5 10 V17 M19 10 V17 M3 20 H21
- warning: M12 3.5 L22 20 H2 Z M12 10 V14 M12 17 V17.01
- key: M4 15 A4 4 0 1 0 12 15 A4 4 0 1 0 4 15 Z M11 12 L20 3 M16 7 L19 10 M18.5 4.5 L21 7
- help: M3 12 A9 9 0 1 0 21 12 A9 9 0 1 0 3 12 Z M8.5 12 A3.5 3.5 0 1 0 15.5 12 A3.5 3.5 0 1 0 8.5 12 Z M5.6 5.6 L9.5 9.5 M14.5 14.5 L18.4 18.4 M18.4 5.6 L14.5 9.5 M9.5 14.5 L5.6 18.4

## Sources (checked 2026-12-16; review once a year with apps/core/app/kb.js)

- Voice copied from 3 seconds of audio (about an 85% match): McAfee, "Beware the Artificial
  Impostor", May 2023 (the company's own test).
- Family secret word or phrase: FBI IC3 public service announcement I-120324-PSA, 3 Dec 2024.
- Fake shops, ads and websites made in minutes: Microsoft Cyber Signals issue 9, 16 Apr 2025.
- Emergency ("grandparent") calls, caller ID, couriers, bail never in cash or crypto: Canadian
  Anti-Fraud Centre, "Emergency scams" (modified 14 Jan 2026).
- The Hong Kong video call (early 2024; the chief financial officer and colleagues faked; 15
  payments, HK$200 million, about US$25 million; found out when he checked with head office):
  Fortune, 17 May 2024, and other reports of the Arup case.
- Fake videos of public figures promoting investments; check registration with the provincial
  securities regulator: CAFC bulletin on deepfakes, 31 Jul 2024; Competition Bureau, 9 Mar 2026.
- AI-made profiles for romance scams: FBI I-120324-PSA.
- Phishing signs, type the address yourself: Competition Bureau, 9 Mar 2026; CAFC, 25 Feb 2026.
- Parcel-fee texts are fake ("We will never text you to request payments for deliveries"):
  Canada Post, "Recognizing spam, fraudulent emails and text messages". Toll texts: 407 ETR warnings, Nov
  2025. CRA refund texts: CRA scam alerts.
- Fake QR codes on parking machines: the cities of Ottawa and Mississauga, RCMP (Penticton, Aug
  2025), and news from Montreal, Toronto and Vancouver.
- Fake investigators, "safe accounts", bank staff "involved": CAFC impersonation page (2 Jul
  2026), Canadian Bankers Association "phony bank inspector" page, and the FBI IC3 alert on
  "Phantom Hacker" scams, 29 Sep 2023. The CRA does not threaten arrest or take crypto or gift
  cards: CRA "Recognize a scam".
- Never share a verification code: FTC consumer alert, Oct 2021.
- Fake "verify you are human" steps (ClickFix): Microsoft Security blog "Think before you
  ClickFix", 21 Aug 2025 ("thousands of enterprise and end-user devices globally every day";
  password stealers and remote-control tools). On the Mac, Terminal: Malwarebytes and Kaspersky,
  Mar-Apr 2026.
- Fake AI video tools in ads: Mandiant (Google Cloud), 27 May 2025. Fake AI browser add-ons:
  Malwarebytes, 28 Jan 2026.
- Fake virus pop-ups: Microsoft ("error and warning messages never include a phone number") and
  Apple support article 102568 (do not call a number in a pop-up); CAFC "Service scams".
- Passkeys: UK NCSC, "Passkeys: what you need to know".
- $704 million reported lost in 2025, 5 to 10 percent of fraud reported (an estimate): Competition
  Bureau, 6 Mar 2026.
- What to do, in order; Report Cybercrime and Fraud (reportcyberandfraud.canada.ca); 1-888-495-8501,
  Monday to Friday 10:00 to 4:45 Eastern, closed on holidays (checked 2026-12-22); the CAFC and
  police never ask for a payment; never pay an advance fee for a refund: CAFC "Victims", "Recovery"
  and "Report" pages (Jan 2026, Nov 2025). Fraud alerts with Equifax and TransUnion: Financial
  Consumer Agency of Canada.
