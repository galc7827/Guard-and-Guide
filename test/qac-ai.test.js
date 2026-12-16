'use strict';
// The "Learn about AI" page in both QAC apps (apps/shared/AI.md): both say the same words, open
// the same five web pages and nothing else. Each app's own tests check how its page is drawn.
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');

const ROOT = path.join(__dirname, '..');
const SPEC = fs.readFileSync(path.join(ROOT, 'apps', 'shared', 'AI.md'), 'utf8');
const WIN = path.join(ROOT, 'apps', 'windows', 'QacAiPage.ps1');
const MAC = path.join(ROOT, 'apps', 'mac', 'src', 'QacAi.m');

const URLS = [
  'https://canadians.ailiteracyforall.ca/the-course',
  'https://lescanadiens.xn--littratieeniapourtous-e5b.ca/le-cours',
  'https://ised-isde.canada.ca/site/ised/en/ai-literacy-building-knowledge-and-skills-canadians',
  'https://students.ailiteracyforall.ca/',
  'https://educators.ailiteracyforall.ca/',
];

// Every sentence the page says (apps/shared/AI.md, "The page").
const WORDS = [
  'Learn about AI',
  'A free online course from the Government of Canada explains artificial intelligence (AI) in plain words: what it is, how to use it, and how to stay safe with it.',
  'FREE COURSE',
  'AI for All: Essentials for Canadians',
  'Free', 'Online', 'English and French',
  'Six chapters you can take online, in English or French. It is free for everyone in Canada.',
  'Start the course',
  'Opens canadians.ailiteracyforall.ca in your web browser. The French button opens the French version of the course.',
  'What the six chapters cover',
  'What is AI?', 'What AI is and why it matters.',
  'How AI Learns & Makes Decisions', 'How AI learns from examples, and where you already meet it.',
  'Risks & Realities', 'Using AI safely and fairly, and protecting your privacy.',
  'Daily Life Logistics', 'How AI can help with learning, work and everyday tasks.',
  "AI and Canada's Economy", 'How AI is changing jobs and businesses in Canada.',
  'The Future of AI in Canada', 'How Canadians can help shape what comes next.',
  'Is it really from the Government of Canada?',
  'Yes. Innovation, Science and Economic Development Canada, a Government of Canada department, lists this course on its own website. The course is made by Amii, the Alberta Machine Intelligence Institute, with funding from the Government of Canada.',
  'See the Government of Canada page',
  'Opens ised-isde.canada.ca in your web browser.',
  'Good to know:',
  'Government of Canada websites almost always end in .canada.ca or .gc.ca, with a dot right before, as in www.canada.ca. Check the address at the top of your browser before you trust a page or an email that says it is from the government.',
  'Stay safe from AI scams',
  "Criminals now use AI to copy a person's voice, make fake videos and write convincing messages. These habits help keep you safe.",
  "Agree on a family secret word", "If a call sounds like family asking for money, ask for the word. A scammer using a copied voice should not know it.",
  "Hang up and call back", "If a call, text or email says it is your bank, the government or a relative in trouble, call back on a number you already know.",
  "Never let a caller into your computer", "Hang up on anyone who calls out of the blue to fix your computer. Do not install anything or let anyone see or control your screen because someone asked.",
  "Warnings with a phone number are fake", "A pop-up that says your computer is infected and gives a number to call is a scam. Close the browser, or restart the computer.",
  "No gift cards, crypto or wire transfers to anyone who contacts you first", "Scammers ask to be paid this way because the money is hard to get back. Being rushed to pay is a big warning sign.",
  "Go to websites yourself", "AI can write messages with no mistakes. Instead of clicking a link, type the address you know or use the company's app.",
  "If it happened:",
  "Call your bank first, then the Canadian Anti-Fraud Centre at 1-888-495-8501. Being tricked is nothing to be ashamed of: these scams fool careful people.",
  'Also free: courses for students and teachers',
  'A 3-hour course for college and university students, and a course for teachers from kindergarten to grade 12.',
  'For students', 'For teachers',
  'The web buttons only open the pages named on them. Nothing from this computer is sent anywhere.',
];

// A source's text with its string pieces joined: PowerShell 'a' + 'b' and '' for ', Objective-C
// "a" "b" (also across lines), \" and \u00e7.
const winText = (s) => s.replace(/'\s*\+\s*(?:\r?\n\s*)?'/g, '').replace(/''/g, "'").replace(/'\s*\+\s*\[char\]0x00E7\s*\+\s*'/gi, '\u00e7');
const macText = (s) => s.replace(/"\s*(?:\r?\n\s*)?@?"/g, '').replace(/\\"/g, '"').replace(/\\u00e7/g, '\u00e7');

test('apps/shared/AI.md lists exactly the five links the apps open', () => {
  const table = SPEC.slice(SPEC.indexOf('## Links (exact)'), SPEC.indexOf('## The page'));
  assert.deepEqual(table.match(/https:\/\/\S+(?= \|)/g), URLS);
  for (const w of WORDS.filter((x) => x.length > 20)) assert.ok(SPEC.includes(w), 'AI.md says: ' + w);
});

for (const [name, file, norm] of [['Windows', WIN, winText], ['Mac', MAC, macText]]) {
  test(name + ': the Learn about AI page says the words of apps/shared/AI.md and opens only its five links', { skip: !fs.existsSync(file) && 'the page is not there yet' }, () => {
    const src = fs.readFileSync(file, 'utf8');
    const text = norm(src);
    for (const w of WORDS) assert.ok(text.includes(w), name + ' page is missing: ' + w);
    assert.ok(/Le cours en fran\u00e7ais/.test(text), name + ': the French button');
    const found = [...new Set(src.match(/https?:\/\/[^\s'"\\)]+/g) || [])].sort();
    assert.deepEqual(found, [...URLS].sort(), name + ': exactly the five links, all https');
  });
}
