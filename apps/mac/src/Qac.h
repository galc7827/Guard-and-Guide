// Guard & Guide for Mac: shared declarations. A native AppKit app (Objective-C, macOS 10.12 or later);
// nothing here is a web page. The report comes from the shared app/engine.js, run by Apple's
// JavaScriptCore inside the app (reportModel); the check and the updates are shell scripts
// (collect/), run with no window of their own.
#import <Cocoa/Cocoa.h>
#import <JavaScriptCore/JavaScriptCore.h>
#import <QuartzCore/QuartzCore.h>
#include <string.h>

// QacJsHost.m: "Guard and Guide --run-js NAME ARGS" runs one of the shared JavaScript programs.
int QRunJsHost(int argc, const char *argv[]);
// QacLoginItems.m: "Guard and Guide --login-items find|remove ..." for what opens at login.
int QLoginItems(int argc, const char *argv[]);

// The version of the whole product (VERSION; written here by tools/set-version.js).
#define QAC_VERSION @"2.9.0"
// The day it was released (written here by tools/set-version.js from CHANGELOG.md).
#define QAC_RELEASE_DATE @"2027-01-01"

// Small screens (docs/DESIGN.md "Small screens"): the page column is kQColMax wide when there is
// room, narrower in a smaller window (down to kQColMin), and the sidebar becomes a rail of icons
// in a narrow one. fitWindow (QacMain.m) sets both before a page is drawn; every page lays itself
// out to QW.
extern CGFloat QW;          // the width of the page column
extern CGFloat kQRailW;     // the width of the sidebar: 248, or kQRailNarrow
#define kQColMax 820.0
#define kQColMin 560.0
#define kQRailWide 248.0
#define kQRailNarrow 76.0
#define kQTop 32.0    // the space above the column
#define kQBarH 76.0   // the bar under a page, when it has one

// ================================================================ THE QAC LOOK: shared pieces
// (docs/DESIGN.md "The QAC look"; all drawn in QacUI.m). Use these on every page:
//   colours      kQGreen kQDeep kQPaper kQInk kQText2..4 kQFaint kQLine kQRule kQSoft, status
//                kQGood kQAttention kQProblem kQReady; QC(0xRRGGBB) makes an NSColor
//   type         QSignFont(size): the heading typeface (the system font, semibold), for titles,
//                numbers and the score; QF(size, bold) and QFM(size): the system font (body)
//   card         QMakeCard(parent, y, w, fill, border): white kQLine card, radius 16
//                QMakeListCard + QMakeRow(card, y, h, ruleAbove, target, action, tag) per row +
//                QFinishListCard(card, height): a card of rows (hover and click on each row)
//   pill         QMakePill(parent, text, @"good"|@"attention"|@"problem"|@"ready"|@"neutral", x, y, size)
//   status dot   QMakeIcon(parent, kind, x, y, size): pass (tick) warn (!) fail (cross) info,
//                started/ready (arrow), pending (grey ring), running (turning arc)
//   icon tile    QMakeTile(parent, icon, @"green"|@"blue"|@"amber"|@"grey"|@"red", x, y, 40) (green:
//                the plain grey tile, ink icon)
//   status word  QMakeStatusChip(parent, status, x, y): a pill that says it (Good, Needs a look...)
//   line icon    QMakeLineIcon(parent, name, colour, x, y, size); QStrokeIcon to draw one
//                (names: home refresh clock sliders lock key monitor laptop grid shield drive
//                globe user archive box chevron chevrondown back arrow bell restart info ruler
//                words safe phone eyeoff nouser bulb shieldCheck sparkle phoneCall video mail chat bank
//                warning keyLoop help)
//   choices      QMakeChoices(parent, @[@[word, colour], ...], chosen, right, y): Update, Remove, Keep...
//   buttons      QBtn(parent, title, 0 primary teal | 1 secondary white | 2 danger, target,
//                action, x, y): kQBtnH (44) high; QBtnWidth(title)
//   What to do   QWhatToDo(parent, @"What to do:", text, x, y, w): the paper box; returns its bottom
//   score        QMakeSign(parent, 0 the ring | 1 a small number plate, value, label, sub, numberSize,
//                x, y, innerW)
//   shadow       QShadow(card): the soft shadow under a page's top card
//   text         QText (wraps, readable line spacing), QAttrText, QLine (one line)
//   page titles  [app heading:sub:y:] and [app section:note:y:] (QacPages.m)
#define kQGreen 0x0F766E
#define kQDeep 0x115E59
#define kQPaper 0xF7F8FA
#define kQInk 0x101828
#define kQText2 0x344054
#define kQText3 0x475467
#define kQText4 0x667085
#define kQFaint 0x7D8796
#define kQLine 0xE4E7EC
#define kQRule 0xEAECF0
#define kQSoft 0xF9FAFB
#define kQGood 0x15803D
#define kQAttention 0xD97706
#define kQProblem 0xB42318
#define kQReady 0x1D5FB4
#define kQBtnH 44.0
#define kQSignMargin 16.0   // room round a score's plate

// ---------------------------------------------------------------- helpers (QacUI.m, QacModel.m)
NSColor *QC(unsigned rgb);
NSFont *QF(CGFloat size, BOOL bold);
NSFont *QFM(CGFloat size);
NSFont *QSignFont(CGFloat size);
void QShadow(NSView *v);
NSString *QPlainLine(NSString *s);             // one line of plain text: hidden characters dropped, spaces tidied (QacContact.m)
NSString *QContactName(id v);                  // a name as it is kept (at most 60 characters), or nil
BOOL QIsEmail(NSString *t);
NSDictionary *QContactFrom(NSString *json);    // the contact in contact.json's text (name, email), or nil
NSString *QStr(id v);
NSString *QJoin(NSArray *a);
NSString *QPlural(NSInteger n, NSString *one, NSString *many);
NSString *QReadFile(NSString *p);
BOOL QWriteFile(NSString *p, NSString *t);
BOOL QExists(NSString *p);
BOOL QLaunch(NSTask *t, NSString *exe);
id QParseJSON(NSString *t);
NSString *QJSON(id obj);
NSString *QNiceDate(NSString *iso);
NSString *QAgo(NSString *iso);
NSString *QDayMonth(NSString *iso);
NSString *QWhen(NSString *iso);
NSString *QShortDay(NSString *iso);
NSString *QLastChecked(NSString *iso);
BOOL QRecentCheck(NSString *every, NSDate *last, NSDate *at);
NSString *QNextReminder(NSString *every, NSInteger day, NSInteger weekday, NSDate *last);
NSArray *QItemTexts(NSDictionary *it);
NSString *QAppName(NSDictionary *p);
NSString *QAppWhy(NSDictionary *p);
NSData *QReportData(NSDictionary *model);
NSString *QReportTitle(NSDictionary *model);
NSString *QReportFileName(NSDictionary *model);

// motion (QacUI.m): quick, small animations, none when the Mac is set to reduce motion
void QSetMotion(BOOL on, double slow);
BOOL QMotion(void);
double QDur(double d);
double QEaseOut(double t);
double QEaseBack(double t);
void QTween(id owner, NSString *key, double dur, double delay, double (^ease)(double), void (^step)(double t), void (^done)(void));
void QEnter(NSView *v, double delay);
void QPop(NSView *v, double delay);
void QEnterColumn(NSView *col, CGFloat visibleH);

@interface QFlip : NSView
@end
@interface QCard : QFlip
@property (strong) NSColor *fill;
@property (strong) NSColor *border;
@property CGFloat radius;
@end
@interface QButton : NSButton
@property NSInteger style;   // 0 primary, 1 secondary, 2 danger, 3 the big Start on Home (primary, larger words)
@property (copy) NSString *icon;   // a line icon before the title (style 3)
@end
@interface QIcon : NSView
@property (nonatomic, copy) NSString *kind;   // pass warn fail info unknown pending running done attention failed skipped started
@property (nonatomic) double drawn;           // how much of a tick is drawn (1: all)
- (void)drawInAfter:(double)delay;
@end
@interface QSwitch : NSButton
@property (nonatomic) BOOL on;
@end   // (its title: its name, for VoiceOver)
@interface QNav : NSButton
@property (nonatomic) BOOL selected;
@end
// Choices (Update, Remove, Keep) on a grey track, or the tabs over a list with a count in
// each, drawn by the app so they look the same on every macOS (the system's own control is blue on
// macOS 10.13 and older), as in the Windows app. Clicks, the keyboard and VoiceOver work as for any
// segmented control; set the labels too (what VoiceOver reads), then call fit.
@interface QChoices : NSSegmentedControl
@property NSInteger qstyle;    // 0 choices, 1 tabs
@property (copy) NSArray *names;    // what each one says
@property (copy) NSArray *counts;   // tabs: the number in each one's chip
@property (copy) NSArray *tints;    // choices: the colour of the chosen one's words
- (void)fit;                        // the widths from the words, and the control's width
@end
// A line icon from the mockups (QacUI.m IconSpecs), in its colour.
@interface QLineIcon : NSView
@property (copy) NSString *name;
@property (strong) NSColor *color;
@property CGFloat lineWidth;
@end
// A row of a list card (QacUI.m): a click anywhere on it, a soft colour under the pointer.
@interface QRow : QCard
@property (weak) id target;
@property SEL action;
@property NSInteger rowTag;
@property BOOL topRule;
@property (copy) NSString *state;   // what VoiceOver adds to its words (open, closed)
@end
// The sidebar (a soft grey, a line at its right edge), and the badge (the app icon's own plate).
@interface QRail : QFlip
@property (copy) void (^onLayout)(void);   // after its height changed
@end
@interface QBadge : NSView
@property CGFloat fontSize;
@property (strong) NSColor *color;
+ (NSSize)sizeFor:(CGFloat)fs;
@end
// The score as a ring; a small score on a soft grey plate.
@interface QSign : NSView
@property NSInteger style;                    // 0 the ring (number, "out of 100"), 1 small
@property NSInteger value;                    // -1: none
@property (copy) NSString *label, *sub;
@property CGFloat numberSize;
@property (strong) NSColor *numberColor;
@property NSSize plateSize;
@property (nonatomic) double progress;        // 0..1 of the count up (1: all)
- (void)countUpAfter:(double)delay;
@end
@interface QBar : NSView
@property (strong) NSColor *fillColor, *trackColor;
@property (nonatomic) double fraction;
- (void)animateTo:(double)to from:(double)from;
- (void)animateColor:(NSColor *)to;
@end
@interface QPulse : NSView
@end
@interface QConfetti : NSView
- (void)burst;
@end
@interface QContent : NSView
@property (copy) void (^onLayout)(void);
@end

NSTextField *QText(NSView *parent, NSString *s, NSFont *f, NSColor *c, CGFloat x, CGFloat y, CGFloat w);
NSTextField *QLine(NSView *parent, NSString *s, NSFont *f, NSColor *c, CGFloat x, CGFloat y, CGFloat w, NSTextAlignment a);
CGFloat QLabelW(NSString *s, NSFont *f);   // the width a QLine needs to show S whole
// How many items fit side by side in W, each at least MINW wide with GAP between them, from COUNTS
// (the most first, such as @[@4, @2, @1]); the last of them when none does.
NSInteger QFlowCount(CGFloat w, NSArray *counts, CGFloat minW, CGFloat gap);
// Puts VIEWS (already placed across) in lines of PER from Y down, each line as tall as its tallest
// (HEIGHTS), GAP between the lines; returns the bottom of the last.
CGFloat QFlowRows(NSArray *views, NSArray *heights, NSInteger per, CGFloat y, CGFloat gap);
// New words for a label made earlier (never set stringValue on one): its font, colour (C, or
// the one it has) and line style stay, a title keeps its close lines.
void QSetText(NSTextField *t, NSString *s, NSColor *c);
// Gives a title in the heading typeface (18 points and up) its close lines in PS (any other font:
// PS is left as it is). Titles drawn by hand use it too.
void QSignLines(NSMutableParagraphStyle *ps, NSFont *f);
QButton *QBtn(NSView *parent, NSString *title, NSInteger style, id target, SEL action, CGFloat x, CGFloat y);
QCard *QMakeCard(NSView *parent, CGFloat y, CGFloat w, unsigned fill, unsigned border);
QIcon *QMakeIcon(NSView *parent, NSString *kind, CGFloat x, CGFloat y, CGFloat size);
QCard *QMakeListCard(NSView *parent, CGFloat y, CGFloat w);
void QMakeRule(NSView *parent, CGFloat x, CGFloat y, CGFloat w);
QCard *QMakePill(NSView *parent, NSString *text, NSString *kind, CGFloat x, CGFloat y, CGFloat size);
NSString *QStatusWord(NSString *status);
QCard *QMakeStatusChip(NSView *parent, NSString *status, CGFloat x, CGFloat y);
QCard *QMakeTile(NSView *parent, NSString *icon, NSString *kind, CGFloat x, CGFloat y, CGFloat size);
QLineIcon *QMakeLineIcon(NSView *parent, NSString *name, unsigned color, CGFloat x, CGFloat y, CGFloat size);
QSign *QMakeSign(NSView *parent, NSInteger style, NSInteger value, NSString *label, NSString *sub, CGFloat numberSize, CGFloat x, CGFloat y, CGFloat innerW);
void QStrokeIcon(NSString *name, NSRect r, NSColor *c, CGFloat lineWidth);
NSBezierPath *QSVGPath(NSString *d);
CGFloat QBtnWidth(NSString *title);
NSTextField *QAttrText(NSView *parent, NSAttributedString *s, CGFloat x, CGFloat y, CGFloat w);
void QFinishListCard(QCard *c, CGFloat h);
QRow *QMakeRow(NSView *parent, CGFloat y, CGFloat h, BOOL rule, id target, SEL action, NSInteger tag);
QChoices *QMakeChoices(NSView *parent, NSArray *opts, NSInteger chosen, CGFloat right, CGFloat y);
void QTestPick(QChoices *c, NSInteger k);   // test control: a click on choice K
// The keyboard's place in a view that is drawn again (QacMain.m): the name of a control, and the control in V of that
// name (nil: the first one that takes the keyboard).
NSString *QKeyName(NSView *v);
NSView *QKeyView(NSView *v, NSString *name);
CGFloat QWhatToDo(NSView *parent, NSString *lead, NSString *text, CGFloat x, CGFloat y, CGFloat w);
NSColor *QStatusColor(NSString *s);

// ---------------------------------------------------------------- the app
@interface QApp : NSObject <NSApplicationDelegate, NSWindowDelegate, NSTextFieldDelegate, NSSearchFieldDelegate>
// paths and settings
@property (copy) NSString *resDir, *dataDir, *workDir, *controlDir, *envText;
@property int myPid;
// window
@property (strong) NSWindow *win;
@property (strong) NSView *railView;
@property (strong) QContent *content;
@property (strong) NSScrollView *scroll;
@property (strong) QFlip *doc;
@property (strong) QFlip *col;
@property (strong) QCard *bar;
@property (strong) NSTextField *barText;
@property (strong) QButton *b1, *b2;
@property (strong) NSMenuItem *closeItem, *quitItem, *settingsItem;
@property (strong) NSWindow *aboutSheet;   // the About sheet (or How the score works) while it is open
@property (copy) NSArray *aboutTexts;      // its words, top to bottom
@property (strong) NSTextField *aboutCredit;   // its last line (who made it), centred
@property (copy) NSString *curPage;
@property (strong) NSMutableDictionary *navButtons;
@property (strong) NSTextField *railBusy, *railStudio, *railVersion, *railTraining;
@property (strong) NSMutableSet *openRows;          // the Full report rows that are open
@property BOOL railTight;   // a short window: the sidebar's list is tighter (fitWindow)
// "Need a hand?" (QacContact.m): who to ask (name, email; nil when no one is set), its card or small
// sign in the sidebar, and Settings' two boxes and the note under them
@property (strong) NSDictionary *contactInfo;
@property (strong) QCard *contactView;
@property (strong) NSTextField *contactNameBox, *contactEmailBox;
@property (copy) NSString *contactNote;
@property unsigned contactNoteColor;
// the report
@property (strong) JSContext *ctx;
@property (strong) NSDictionary *model;
@property (strong) NSArray *checkParts;
@property (copy) NSString *updJsonText;
@property (copy) NSString *modelSig;              // what the model was made from (modelSignature)
@property NSInteger histIndex;
@property (copy) NSString *saveNote;              // Settings' line under the reminder, and whether it says that saving failed
@property BOOL saveFailed;
// runs
@property int runN;
@property (copy) NSString *runDir;
@property NSUInteger progressAt;                 // how far progress.jsonl has been read (bytes)
@property (strong) NSTimer *timer;
@property (copy) NSString *controlLast;
@property double gotoAt;
@property BOOL quitting;
// a check
@property BOOL checkRunning, checkAgain, thenUpdates, checkEnded, checkFailed, checkStopping;
@property (copy) NSString *thenNav;   // the sidebar item shown while a check that goes on to the updates runs
@property BOOL nextUpdates;   // the report shows "Your check is done" and Continue to updates (after Home's Start), until another page opens
@property (strong) NSMutableArray *groupStates, *groupDetails, *warns;
@property NSInteger groupIndex, stepCount, stepTotal;
@property double checkStarted;
@property (copy) NSString *checkErr;
@property (strong) NSProgressIndicator *checkBar;
@property (strong) NSTextField *checkTitle, *checkSub, *checkOverall;
@property (strong) QIcon *checkIcon;
@property (strong) QFlip *groupBox;
// the updates
@property BOOL updActive, updWorking, updEnded, updSaved, updDry, updStopping, updStarting, updNetOk;
@property (strong) NSMutableDictionary *D;            // the choices (CK.load's data)
@property (strong) NSMutableArray *programs;           // the rows (mutable dictionaries)
@property (strong) NSMutableDictionary *sysOn;         // macos, store: NSNumber
@property (strong) NSMutableDictionary *checksState;   // brew, mau, index, macos
@property (strong) NSMutableArray *tasks;
@property (copy) NSString *filter, *query;
@property (copy) NSString *updScreen;                  // checking choose work
@property (strong) NSDictionary *endInfo;
@property (strong) QFlip *plistBox, *tasksBox;
@property (strong) NSProgressIndicator *workBar;
@property (strong) NSTextField *workTitle, *workSub, *workOverall, *netNote;
@property (strong) NSSegmentedControl *tabs;
@property (strong) NSSearchField *search;
@property (strong) NSMutableDictionary *rowSegs;
@property BOOL closePending;
@property double closeSince;
// animation state: what was last shown, so only what changes moves
@property BOOL entering;                          // the page now being built has just opened
@property double checkFracShown, workFracShown;
@property (strong) NSMutableArray *groupShown;
@property BOOL celebrated, checkDoneShown;
// work in progress follows itself (followApply), never against the person's own scrolling
@property (weak) NSView *followView;              // the row working now (nil with a key: the result at the top)
@property (copy) NSString *followKey;             // what is followed ("work 2", "check end"); nil: nothing
@property BOOL followPaused, followLiveOn, followEndDone;   // they scrolled away; a live scroll; the end shown
@property double followUserAt;                    // when the person last scrolled (seconds)
@property (strong) id followMonitor;              // the wheel and keys, seen as they come
// the Passwords page (QacPassword.m): what is typed lives only in the box while the page is open
@property (strong) JSContext *pwCtx;
@property (strong) NSDictionary *pwInfo;                // lessons, examples, page wording
@property (strong) NSSecureTextField *pwSecure;
@property (strong) NSTextField *pwPlain;
@property (strong) NSTextView *pwEditor;
@property BOOL pwShown;
@property (strong) NSDictionary *pwLast;
@property (strong) NSMutableDictionary *pwViews;
// the Scam safety lessons (QacLessons.m): the words of qac/shared/lessons.json, what is done, where the person is
@property (strong) NSDictionary *lsData;
@property (strong) NSMutableArray *lsDoneIds;           // ids of the lessons finished (lessons-progress.json)
@property (copy) NSString *lsMode, *lsId;                // home, lesson or done; the lesson open
@property NSInteger lsStep, lsPicked, lsFlagsShown;      // the step (0 is the first), the answer picked (-1 none), flags on show
@property CGFloat lsRevealY;                             // how far down the page the result of an answer reaches
@property (strong) NSTimer *lsTimer;                     // the flags appearing one by one
// the report's buttons that put something right (QacFix.m): the sheet that is open, what it shows, the look at the
// browsers while it is open, and what was done since the newest check
@property (strong) NSWindow *fixSheet;
@property (strong) NSMutableDictionary *fixNow, *fixDid;
@property (strong) NSScrollView *fixScroll;
@property (strong) NSTimer *fixTimer;
@property (strong) id fixAwake;                          // held while the sheet is open, so that looking does not slow down
// settings page
@property (strong) QSwitch *remSwitch;
@property (strong) NSPopUpButton *dayPop, *everyPop;  // the day (of the month or the week); how often
@property (copy) NSString *remShown;                  // day, week or month: what the row shows now


- (NSString *)envVal:(NSString *)k;
- (BOOL)isBusy;
- (void)show:(NSString *)page;
- (void)rebuild;
- (void)layoutContent;
- (void)keepScrollBars;
- (void)fitWindow;
- (void)endColumn:(CGFloat)y;
- (void)setBarText:(NSString *)text main:(NSString *)b1 mainOn:(BOOL)on2 second:(NSString *)b2 secondOn:(BOOL)on3 visible:(BOOL)vis;
- (void)hideBar;
- (void)updateRail;
- (void)startCheck:(BOOL)again thenUpdates:(BOOL)thenUpd;
- (void)checkThenUpdates:(NSString *)nav;
- (void)goUpdates;
- (void)cancelUpdates;
- (void)writeRun:(NSString *)name text:(NSString *)t;
- (void)setClosable:(BOOL)flag;
- (NSSavePanel *)reportPanel:(NSDictionary *)report;
- (void)saveReportNow;
- (void)saveReportForPrinting:(BOOL)print;
- (void)newModelPage;
- (void)doSaveSettings;
- (void)onRunLine:(NSString *)line;
- (void)finishClose;
- (void)runControl;
- (void)uninstallPressed:(id)s;
- (void)aboutPressed:(id)s;
- (void)aboutClose:(id)s;
- (void)scorePressed:(id)s;
- (void)announce:(NSString *)t;
- (NSTask *)spawnScript:(NSString *)script args:(NSArray *)args extraEnv:(NSDictionary *)extra;
- (void)followRow:(NSView *)v key:(NSString *)key;
- (void)followApply;
- (void)mainPressed:(id)s;
- (void)secondPressed:(id)s;
@end

@interface QApp (Model)
- (void)loadModel;
- (NSDate *)lastCheckDate;
- (NSInteger)daysSinceCheck;
- (NSArray *)checkFolders;
- (NSString *)modelSignature;
- (NSDictionary *)settingsDict;
- (NSDictionary *)modelWithChecksUpTo:(NSString *)at;
- (BOOL)saveDataFile:(NSString *)p json:(id)o;           // a small file of the data folder, put there whole
- (NSArray *)readKept;                                   // what the person chose to keep: the lines of kept.json (MODEL.md)
- (NSDictionary *)keptNow:(NSArray *)lines;              // ...those that count now, by the engine's names for them
- (NSString *)keptKey:(NSDictionary *)line;              // ...its name for one line
- (BOOL)saveKept:(NSArray *)choices;                     // lines with keep: YES or NO
@end

@interface QApp (Pages)
- (void)buildHome;
- (void)buildOverview;
- (void)buildHistory;
- (void)buildSettings;
- (void)buildChecking;
- (void)checkLine:(NSDictionary *)m;
- (CGFloat)heading:(NSString *)t sub:(NSString *)sub y:(CGFloat)y;
- (CGFloat)section:(NSString *)t note:(NSString *)note y:(CGFloat)y;
- (void)buildHistoryDetail;
- (void)testHistDetail:(NSInteger)i;
- (QCard *)settingsCard:(NSString *)title text:(NSString *)text y:(CGFloat)y right:(CGFloat)rw;
@end

@interface QApp (Contact)
- (NSDictionary *)readContact;
- (NSString *)saveContact:(NSString *)name email:(NSString *)email;   // saved, missing, email or failed
- (BOOL)removeContact;
- (void)placeContact;           // the sidebar's card or sign, made again
- (void)contactBesideBusy;
- (CGFloat)buildContactSettings:(CGFloat)y;
- (void)contactSave:(id)s;
- (void)contactRemove:(id)s;
- (BOOL)contactTest:(NSString *)cmd;
- (NSString *)contactState;
@end

@interface QApp (Fix)
- (CGFloat)fixPart:(NSDictionary *)item on:(NSView *)card x:(CGFloat)x y:(CGFloat)y w:(CGFloat)w fine:(BOOL)fine;   // under a problem's advice, or a check that is fine; returns its bottom
- (BOOL)fixTest:(NSString *)cmd;
- (NSString *)fixState;
@end

@interface QApp (Password)
- (void)buildPasswords;
- (void)pwChanged;
- (void)pwClear;
- (NSTextView *)pwFieldEditor;
- (void)pwTest:(NSString *)cmd;
- (NSString *)pwState;
@end

@interface QApp (Ai)
- (void)buildAi;
@end

@interface QApp (Lessons)
- (void)buildLessons;
- (NSString *)lessonsKey;       // changes with the lesson and step shown (a new one comes in with motion)
- (void)lessonsStop;            // stops what moves on the page (the flags appearing)
- (void)lessonsOpenHome;        // the list of lessons
- (void)lessonTest:(NSString *)cmd;
- (NSString *)lessonState;
@end

@interface QApp (Updates)
- (void)buildUpdates;
- (void)updLine:(NSDictionary *)m raw:(NSString *)raw;
- (void)updLoad:(NSDictionary *)d;
- (void)updSecondTick;
- (void)updMain;
- (void)updSecond;
- (void)showDone:(NSDictionary *)end;
- (void)netAnswer:(BOOL)ok;
- (void)openConfirm;
- (void)startWork;
- (NSDictionary *)selection;
- (NSString *)macosWhere;
- (void)updateChooseBar;
- (void)applyBrewChoice;
- (void)fillPrograms;
- (BOOL)testSetAction:(NSString *)name action:(NSString *)act;
- (void)testClickChoice:(NSString *)which at:(NSInteger)k;
- (void)testConfirmYes;
- (void)skipMenu:(NSMenuItem *)it;
- (void)quitClicked:(NSButton *)b;
@end
