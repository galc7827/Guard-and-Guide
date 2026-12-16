// QAC Mac Guardian: the "Learn about AI" page (apps/shared/AI.md), in the QAC look (docs/DESIGN.md).
// It tells the person about the Government of Canada's free AI course, shows how they can check
// that the course really is the government's, and opens the course in their own web browser.
//
// The page only opens web pages, and only the five below, written here as they are in
// apps/shared/AI.md: a button passes its number, never an address; nothing is built from data,
// nothing is sent and nothing is downloaded. No government or Amii logo or flag: the words say who
// runs the course, and the proof is the government's own page.
#import "Qac.h"

// ---- the links: the only web pages this page opens (apps/shared/AI.md "Links (exact)")
static NSArray *QAiLinks(void) {
  static NSArray *a;
  if (!a) a = @[
    @"https://canadians.ailiteracyforall.ca/the-course",
    @"https://lescanadiens.xn--littratieeniapourtous-e5b.ca/le-cours",
    @"https://ised-isde.canada.ca/site/ised/en/ai-literacy-building-knowledge-and-skills-canadians",
    @"https://students.ailiteracyforall.ca/",
    @"https://educators.ailiteracyforall.ca/"
  ];
  return a;
}

// Yes only for one of those five, exactly as written: any other address, scheme, case or ending,
// or anything that is not text, is refused.
static BOOL QAiLinkAllowed(id url) {
  return [url isKindOfClass:[NSString class]] && [QAiLinks() containsObject:url];
}
// ---- end of the links

// The one place a web page is opened: one of the five, in the person's own web browser.
static BOOL QOpenAiLink(NSString *url) {
  if (!QAiLinkAllowed(url)) return NO;
  NSURL *u = [NSURL URLWithString:url];
  if (!u) return NO;
  return [[NSWorkspace sharedWorkspace] openURL:u];
}

// The buttons' numbers: their place in QAiLinks().
enum { kAiCourse = 0, kAiFrench = 1, kAiProof = 2, kAiStudents = 3, kAiTeachers = 4 };

@implementation QApp (Ai)

- (void)aiLinkPressed:(QButton *)b {
  NSArray *l = QAiLinks();
  if (b.tag >= 0 && b.tag < (NSInteger)l.count) QOpenAiLink(l[b.tag]);
}

// Not a web link: the lessons are a page of this app.
- (void)aiLessonsPressed:(id)s { [self show:@"lessons"]; }

- (QButton *)aiButton:(NSString *)title style:(NSInteger)style link:(NSInteger)link in:(NSView *)v x:(CGFloat)x y:(CGFloat)y {
  QButton *b = QBtn(v, title, style, self, @selector(aiLinkPressed:), x, y);
  b.tag = link;
  return b;
}

- (void)buildAi {
  NSView *col = self.col;
  CGFloat pad = 28, iw = QW - 2 * pad;
  CGFloat y = [self heading:@"Learn about AI"
                        sub:@"A free online course from the Government of Canada explains artificial intelligence (AI) in plain words: what it is, how to use it, and how to stay safe with it."
                          y:0];
  y += 24;

  // ---- 1. the course
  QCard *c1 = QMakeCard(col, y, QW, 0xFFFFFF, kQLine);
  NSAttributedString *cap = [[NSAttributedString alloc] initWithString:@"FREE COURSE"
    attributes:@{NSFontAttributeName: QF(12, YES), NSForegroundColorAttributeName: QC(kQGreen), NSKernAttributeName: @(0.9)}];
  NSTextField *lab = QAttrText(c1, cap, pad, 26, iw);
  NSTextField *t1 = QText(c1, @"AI for All: Essentials for Canadians", QSignFont(30), QC(kQInk), pad, NSMaxY(lab.frame) + 6, iw);
  CGFloat px = pad, py = NSMaxY(t1.frame) + 12, ph = 0;
  for (NSArray *p in @[@[@"Free", @"good"], @[@"Online", @"ready"], @[@"English and French", @"neutral"]]) {
    QCard *pill = QMakePill(c1, p[0], p[1], px, py, 13);
    px = NSMaxX(pill.frame) + 8;
    ph = pill.frame.size.height;
  }
  NSTextField *x1 = QText(c1, @"Six chapters you can take online, in English or French. It is free for everyone in Canada.", QF(16, NO), QC(kQText2), pad, py + ph + 16, iw);
  CGFloat by = NSMaxY(x1.frame) + 20;
  QButton *start = [self aiButton:@"Start the course" style:0 link:kAiCourse in:c1 x:pad y:by];
  [self aiButton:@"Le cours en fran\u00e7ais" style:1 link:kAiFrench in:c1 x:NSMaxX(start.frame) + 12 y:by];
  NSTextField *n1 = QText(c1, @"Opens canadians.ailiteracyforall.ca in your web browser. The French button opens the French version of the course.", QF(13, NO), QC(kQText4), pad, by + kQBtnH + 10, iw);
  c1.frame = NSMakeRect(0, y, QW, NSMaxY(n1.frame) + 26);
  y = NSMaxY(c1.frame) + 16;

  // ---- 2. what the six chapters cover: the course's own names, then one line in plain words
  QCard *c2 = QMakeCard(col, y, QW, 0xFFFFFF, kQLine);
  NSTextField *t2 = QText(c2, @"What the six chapters cover", QSignFont(22), QC(kQInk), pad, 24, iw);
  NSArray *chapters = @[
    @[@"What is AI?", @"What AI is and why it matters."],
    @[@"How AI Learns & Makes Decisions", @"How AI learns from examples, and where you already meet it."],
    @[@"Risks & Realities", @"Using AI safely and fairly, and protecting your privacy."],
    @[@"Daily Life Logistics", @"How AI can help with learning, work and everyday tasks."],
    @[@"AI and Canada's Economy", @"How AI is changing jobs and businesses in Canada."],
    @[@"The Future of AI in Canada", @"How Canadians can help shape what comes next."]
  ];
  CGFloat ry = NSMaxY(t2.frame) + 4, tx = pad + 50;
  for (NSUInteger i = 0; i < chapters.count; i++) {
    if (i > 0) QMakeRule(c2, tx, ry, iw - 50);
    CGFloat top = ry + 14;
    QCard *num = QMakeCard(c2, top, 34, 0xE6F0EA, 0xFFFFFFFF);
    num.frame = NSMakeRect(pad, top + 2, 34, 34);
    num.radius = 17;
    NSTextField *nl = QLine(num, [NSString stringWithFormat:@"%lu", (unsigned long)(i + 1)], QSignFont(18), QC(kQGreen), 0, 0, 34, NSTextAlignmentCenter);
    nl.frame = NSMakeRect(0, floor((34 - nl.frame.size.height) / 2), 34, nl.frame.size.height);
    NSTextField *cn = QText(c2, chapters[i][0], QF(16, YES), QC(kQInk), tx, top, iw - 50);
    NSTextField *cd = QText(c2, chapters[i][1], QF(15, NO), QC(kQText3), tx, NSMaxY(cn.frame) + 2, iw - 50);
    ry = MAX(NSMaxY(cd.frame), top + 36) + 14;
  }
  c2.frame = NSMakeRect(0, y, QW, ry + 10);
  y = NSMaxY(c2.frame) + 16;

  // ---- 3. is it really from the Government of Canada? Who says so, and the page that shows it
  QCard *c3 = QMakeCard(col, y, QW, 0xFFFFFF, kQLine);
  QMakeLineIcon(c3, @"shield", kQGreen, pad, 25, 24);
  NSTextField *t3 = QText(c3, @"Is it really from the Government of Canada?", QSignFont(22), QC(kQInk), pad + 36, 24, iw - 36);
  NSTextField *x3 = QText(c3, @"Yes. Innovation, Science and Economic Development Canada, a Government of Canada department, lists this course on its own website. The course is made by Amii, the Alberta Machine Intelligence Institute, with funding from the Government of Canada.",
    QF(16, NO), QC(kQText2), pad, NSMaxY(t3.frame) + 12, iw);
  CGFloat by3 = NSMaxY(x3.frame) + 20;
  [self aiButton:@"See the Government of Canada page" style:1 link:kAiProof in:c3 x:pad y:by3];
  NSTextField *n3 = QText(c3, @"Opens ised-isde.canada.ca in your web browser.", QF(13, NO), QC(kQText4), pad, by3 + kQBtnH + 10, iw);
  CGFloat wb = QWhatToDo(c3, @"Good to know:", @"Government of Canada websites almost always end in .canada.ca or .gc.ca, with a dot right before, as in www.canada.ca. Check the address at the top of your browser before you trust a page or an email that says it is from the government.",
    pad, NSMaxY(n3.frame) + 20, iw);
  c3.frame = NSMakeRect(0, y, QW, wb + 28);
  y = NSMaxY(c3.frame) + 16;

  // ---- 4. stay safe from AI scams: a few habits, and what to do if it happened
  QCard *c5 = QMakeCard(col, y, QW, 0xFFFFFF, kQLine);
  QMakeLineIcon(c5, @"bell", kQGreen, pad, 25, 24);
  NSTextField *t5 = QText(c5, @"Stay safe from AI scams", QSignFont(22), QC(kQInk), pad + 36, 24, iw - 36);
  NSTextField *x5 = QText(c5, @"Criminals now use AI to copy a person's voice, make fake videos and write convincing messages. These habits help keep you safe.",
    QF(16, NO), QC(kQText2), pad, NSMaxY(t5.frame) + 12, iw);
  NSArray *habits = @[
    @[@"Agree on a family secret word", @"If a call sounds like family asking for money, ask for the word. A scammer using a copied voice should not know it."],
    @[@"Hang up and call back", @"If a call, text or email says it is your bank, the government or a relative in trouble, call back on a number you already know."],
    @[@"Never let a caller into your computer", @"Hang up on anyone who calls out of the blue to fix your computer. Do not install anything or let anyone see or control your screen because someone asked."],
    @[@"Warnings with a phone number are fake", @"A pop-up that says your computer is infected and gives a number to call is a scam. Close the browser, or restart the computer."],
    @[@"No gift cards, crypto or wire transfers to anyone who contacts you first", @"Scammers ask to be paid this way because the money is hard to get back. Being rushed to pay is a big warning sign."],
    @[@"Go to websites yourself", @"AI can write messages with no mistakes. Instead of clicking a link, type the address you know or use the company's app."]
  ];
  CGFloat hy = NSMaxY(x5.frame) + 6;
  for (NSUInteger i = 0; i < habits.count; i++) {
    if (i > 0) QMakeRule(c5, tx, hy, iw - 50);
    CGFloat top = hy + 14;
    QCard *num = QMakeCard(c5, top, 34, 0xE6F0EA, 0xFFFFFFFF);
    num.frame = NSMakeRect(pad, top + 2, 34, 34);
    num.radius = 17;
    NSTextField *nl = QLine(num, [NSString stringWithFormat:@"%lu", (unsigned long)(i + 1)], QSignFont(18), QC(kQGreen), 0, 0, 34, NSTextAlignmentCenter);
    nl.frame = NSMakeRect(0, floor((34 - nl.frame.size.height) / 2), 34, nl.frame.size.height);
    NSTextField *hn = QText(c5, habits[i][0], QF(16, YES), QC(kQInk), tx, top, iw - 50);
    NSTextField *hd = QText(c5, habits[i][1], QF(15, NO), QC(kQText3), tx, NSMaxY(hn.frame) + 2, iw - 50);
    hy = MAX(NSMaxY(hd.frame), top + 36) + 14;
  }
  CGFloat wb5 = QWhatToDo(c5, @"If it happened:", @"Call your bank first, then the Canadian Anti-Fraud Centre at 1-888-495-8501. Being tricked is nothing to be ashamed of: these scams fool careful people.",
    pad, hy + 6, iw);
  QBtn(c5, @"Take the scam safety lessons", 1, self, @selector(aiLessonsPressed:), pad, wb5 + 18);
  c5.frame = NSMakeRect(0, y, QW, wb5 + 18 + kQBtnH + 26);
  y = NSMaxY(c5.frame) + 16;

  // ---- 5. also free: for students and for teachers
  QCard *c4 = QMakeCard(col, y, QW, 0xFFFFFF, kQLine);
  NSTextField *t4 = QText(c4, @"Also free: courses for students and teachers", QSignFont(22), QC(kQInk), pad, 24, iw);
  NSTextField *x4 = QText(c4, @"A 3-hour course for college and university students, and a course for teachers from kindergarten to grade 12.", QF(16, NO), QC(kQText2), pad, NSMaxY(t4.frame) + 10, iw);
  CGFloat by4 = NSMaxY(x4.frame) + 20;
  QButton *stu = [self aiButton:@"For students" style:1 link:kAiStudents in:c4 x:pad y:by4];
  [self aiButton:@"For teachers" style:1 link:kAiTeachers in:c4 x:NSMaxX(stu.frame) + 12 y:by4];
  c4.frame = NSMakeRect(0, y, QW, by4 + kQBtnH + 28);
  y = NSMaxY(c4.frame) + 20;

  // ---- at the bottom: what the buttons do, and do not do
  QMakeLineIcon(col, @"lock", kQText4, 0, y + 1, 16);
  NSTextField *pv = QLine(col, @"The web buttons only open the pages named on them. Nothing from this computer is sent anywhere.", QF(13, NO), QC(kQText4), 24, y, QW - 24, NSTextAlignmentLeft);
  [self endColumn:NSMaxY(pv.frame)];
}

@end
