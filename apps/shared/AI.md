# QAC apps: the "Learn about AI" page

A page in both QAC apps ("Learn about AI" in the sidebar, the last page under TRAINING) that tells
the person about the Government of Canada's free AI course, shows how they can check that it
really is from the Government of Canada, and opens the course in their web browser.

Sources (read 2026-12-15):
- the course: https://canadians.ailiteracyforall.ca/ ("AI for All: Essentials for Canadians",
  powered by Amii, funded by the Government of Canada; six chapters; free; English and French)
- the proof: https://ised-isde.canada.ca/site/ised/en/ai-literacy-building-knowledge-and-skills-canadians
  (Innovation, Science and Economic Development Canada, "AI Literacy Initiative: Building
  Canadians' knowledge and skills", which links to the course)

## Rules

- The page only opens web pages, and only these five, written in the app as they are here.
  Nothing is built from data, nothing is sent, nothing is downloaded.
- Windows: the app runs as administrator, so a link is opened through Explorer
  (`explorer.exe <url>`), which opens it in the person's own browser as themselves, not as
  administrator. Mac: `NSWorkspace openURL:`.
- No Government of Canada or Amii logo or flag: the text says who runs it; the proof is the
  government's own page.
- Plain ASCII sources: "francais" with c-cedilla is written as an escape
  (PowerShell `[char]0x00E7`, Objective-C `ç`).

## Links (exact)

| Button | URL |
|---|---|
| Start the course | https://canadians.ailiteracyforall.ca/the-course |
| Le cours en fran&ccedil;ais | https://lescanadiens.xn--littratieeniapourtous-e5b.ca/le-cours |
| See the Government of Canada page | https://ised-isde.canada.ca/site/ised/en/ai-literacy-building-knowledge-and-skills-canadians |
| For students | https://students.ailiteracyforall.ca/ |
| For teachers | https://educators.ailiteracyforall.ca/ |

(Five buttons; the course's home page https://canadians.ailiteracyforall.ca/ is named in the
proof card's text only.)

## The page (top to bottom; the words are exact)

Heading: **Learn about AI**
Under it: A free online course from the Government of Canada explains artificial intelligence (AI) in plain words: what it is, how to use it, and how to stay safe with it.

### Card 1: the course
- Small caps label: FREE COURSE
- Title (sign typeface): AI for All: Essentials for Canadians
- Pills: Free (good), Online (ready), English and French (neutral)
- Text: Six chapters you can take online, in English or French. It is free for everyone in Canada.
- Buttons: **Start the course** (primary), **Le cours en fran&ccedil;ais** (secondary)
- Small text under the buttons: Opens canadians.ailiteracyforall.ca in your web browser. The French button opens the French version of the course.

### Card 2: What the six chapters cover
A numbered list (the course's own chapter names, then one line in plain words):
1. What is AI? - What AI is and why it matters.
2. How AI Learns & Makes Decisions - How AI learns from examples, and where you already meet it.
3. Risks & Realities - Using AI safely and fairly, and protecting your privacy.
4. Daily Life Logistics - How AI can help with learning, work and everyday tasks.
5. AI and Canada's Economy - How AI is changing jobs and businesses in Canada.
6. The Future of AI in Canada - How Canadians can help shape what comes next.

### Card 3: Is it really from the Government of Canada?
- Line icon: shield; title: Is it really from the Government of Canada?
- Text: Yes. Innovation, Science and Economic Development Canada, a Government of Canada department, lists this course on its own website. The course is made by Amii, the Alberta Machine Intelligence Institute, with funding from the Government of Canada.
- Button: **See the Government of Canada page** (secondary)
- Small text under it: Opens ised-isde.canada.ca in your web browser.
- The paper "What to do" box, lead "Good to know:": Government of Canada websites almost always end in .canada.ca or .gc.ca, with a dot right before, as in www.canada.ca. Check the address at the top of your browser before you trust a page or an email that says it is from the government.

### Card 4: Stay safe from AI scams
Habits that stop the scams AI makes easier (voice copies, fake videos, convincing messages), from
the FBI's warnings on AI voice cloning and "tech support" scams (FBI IC3 alerts of 3 Dec 2024 and 29 Sep 2023). Calm words: what to do, not how bad it is.
- Line icon: bell; title: Stay safe from AI scams
- Text: Criminals now use AI to copy a person's voice, make fake videos and write convincing messages. These habits help keep you safe.
- Six habits, numbered like the chapters (Windows: two columns; Mac: one), title then one line:
1. Agree on a family secret word - If a call sounds like family asking for money, ask for the word. A scammer using a copied voice should not know it.
2. Hang up and call back - If a call, text or email says it is your bank, the government or a relative in trouble, call back on a number you already know.
3. Never let a caller into your computer - Hang up on anyone who calls out of the blue to fix your computer. Do not install anything or let anyone see or control your screen because someone asked.
4. Warnings with a phone number are fake - A pop-up that says your computer is infected and gives a number to call is a scam. Close the browser, or restart the computer.
5. No gift cards, crypto or wire transfers to anyone who contacts you first - Scammers ask to be paid this way because the money is hard to get back. Being rushed to pay is a big warning sign.
6. Go to websites yourself - AI can write messages with no mistakes. Instead of clicking a link, type the address you know or use the company's app.
- The paper "What to do" box, lead "If it happened:": Call your bank first, then the Canadian Anti-Fraud Centre at 1-888-495-8501. Being tricked is nothing to be ashamed of: these scams fool careful people.
  (1-888-495-8501 is the Canadian Anti-Fraud Centre's toll-free line, checked 2026-12-16 on
  justice.gc.ca and the Centre's own pages. It is text, not a link: the page still opens only
  the five links below.)
- Under the box, a secondary button: Take the scam safety lessons. It opens the app's own Scam
  safety page (apps/shared/LESSONS.md); it is not one of the five links and opens no web page.

### Card 5: Also free
- Title: Also free: courses for students and teachers
- Text: A 3-hour course for college and university students, and a course for teachers from kindergarten to grade 12.
- Buttons: **For students**, **For teachers** (both secondary)

### At the bottom
Privacy line (small, faint, lock icon as on the Password strength page): The web buttons only open the pages named on them. Nothing from this computer is sent anywhere.

## Sidebar
Label: **Learn about AI**; icon: a light bulb (line icon, 24-unit box):
`M9 18 H15 M10 21 H14 M12 3 A6 6 0 0 0 8 13.5 C8.6 14.1 9 14.9 9 16 H15 C15 14.9 15.4 14.1 16 13.5 A6 6 0 0 0 12 3 Z`
Page key: `ai` (Windows nav `NavAi`; Mac page id @"ai"; test control `goto ai`; Windows preview
screen `ai`).
