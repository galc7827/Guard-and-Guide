# QAC apps: the "Learn about AI" page

A page in both QAC apps ("Learn about AI" in the sidebar, after "Password strength") that tells
the person about the Government of Canada's free AI course, shows how they can check that it
really is from the Government of Canada, and opens the course in their web browser.

Sources (read 2026-12-15):
- the course: https://canadians.ailiteracyforall.ca/ ("AI for All: Essentials for Canadians",
  powered by Amii, funded by the Government of Canada; six chapters; free; English and French)
- the proof: https://ised-isde.canada.ca/site/ised/en/ai-literacy-building-knowledge-and-skills-canadians
  (Innovation, Science and Economic Development Canada, "AI Literacy Initiative: Building
  Canadians' knowledge and skills", which links to the course)

## Rules

- The page only opens web pages, and only these six, written in the app as they are here.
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
- Small text under the buttons: Opens canadians.ailiteracyforall.ca in your web browser.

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
- The paper "What to do" box, lead "Good to know:": Government of Canada websites end in canada.ca or gc.ca. Check the address at the top of your browser before you trust a page or an email that says it is from the government.

### Card 4: Also free
- Title: Also free: courses for students and teachers
- Text: A 3-hour course for college and university students, and a course for teachers from kindergarten to grade 12.
- Buttons: **For students**, **For teachers** (both secondary)

### At the bottom
Privacy line (small, faint, lock icon as on the Password strength page): These buttons only open the course websites. Nothing from this computer is sent anywhere.

## Sidebar
Label: **Learn about AI**; icon: a light bulb (line icon, 24-unit box):
`M9 18 H15 M10 21 H14 M12 3 A6 6 0 0 0 8 13.5 C8.6 14.1 9 14.9 9 16 H15 C15 14.9 15.4 14.1 16 13.5 A6 6 0 0 0 12 3 Z`
Page key: `ai` (Windows nav `NavAi`; Mac page id @"ai"; test control `goto ai`; Windows preview
screen `ai`).
