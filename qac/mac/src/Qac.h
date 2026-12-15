// QAC Mac Updater: shared declarations. A native AppKit app (Objective-C, macOS 10.13 or later);
// nothing here is a web page. The report comes from the kit's app/engine.js, run by Apple's
// JavaScriptCore inside the app (reportModel); the check and the updates are the kit's shell
// scripts, run with no window of their own.
#import <Cocoa/Cocoa.h>
#import <JavaScriptCore/JavaScriptCore.h>

#define QW 760.0   // the width of the page column

// ---------------------------------------------------------------- helpers (QacUI.m, QacModel.m)
NSColor *QC(unsigned rgb);
NSFont *QF(CGFloat size, BOOL bold);
NSString *QStr(id v);
NSString *QJoin(NSArray *a);
NSString *QPlural(NSInteger n, NSString *one, NSString *many);
NSString *QReadFile(NSString *p);
BOOL QWriteFile(NSString *p, NSString *t);
BOOL QExists(NSString *p);
id QParseJSON(NSString *t);
NSString *QJSON(id obj);
NSString *QNiceDate(NSString *iso);
NSString *QAgo(NSString *iso);
NSString *QHTML(NSString *s);

@interface QFlip : NSView
@end
@interface QCard : QFlip
@property (strong) NSColor *fill;
@property (strong) NSColor *border;
@property CGFloat radius;
@end
@interface QButton : NSButton
@property NSInteger style;   // 0 primary, 1 secondary, 2 danger
@end
@interface QIcon : NSView
@property (nonatomic, copy) NSString *kind;   // pass warn fail info unknown pending running done attention failed skipped started
@end
@interface QSwitch : NSButton
@property (nonatomic) BOOL on;
@end
@interface QNav : NSButton
@property (nonatomic) BOOL selected;
@end
@interface QRing : NSView
@property NSInteger score;
@property (copy) NSString *grade;
@property (strong) NSColor *color;
@end
@interface QContent : NSView
@property (copy) void (^onLayout)(void);
@end

NSTextField *QText(NSView *parent, NSString *s, NSFont *f, NSColor *c, CGFloat x, CGFloat y, CGFloat w);
NSTextField *QLine(NSView *parent, NSString *s, NSFont *f, NSColor *c, CGFloat x, CGFloat y, CGFloat w, NSTextAlignment a);
QButton *QBtn(NSView *parent, NSString *title, NSInteger style, id target, SEL action, CGFloat x, CGFloat y);
QCard *QMakeCard(NSView *parent, CGFloat y, CGFloat w, unsigned fill, unsigned border);
QIcon *QMakeIcon(NSView *parent, NSString *kind, CGFloat x, CGFloat y, CGFloat size);
NSColor *QStatusColor(NSString *s);

// ---------------------------------------------------------------- the app
@interface QApp : NSObject <NSApplicationDelegate, NSWindowDelegate, NSTextFieldDelegate, NSSearchFieldDelegate>
// paths and settings
@property (copy) NSString *resDir, *dataDir, *workDir, *controlDir, *envText;
@property BOOL reminderMode;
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
@property (strong) NSMenuItem *closeItem, *quitItem;
@property (copy) NSString *curPage;
@property (strong) NSMutableDictionary *navButtons;
@property (strong) NSTextField *railBusy, *railName, *railScoreLine, *railGrade, *railWhen;
@property (strong) QCard *railCard;
// the report
@property (strong) JSContext *ctx;
@property (strong) NSDictionary *model;
@property (strong) NSArray *checkParts;
@property (copy) NSString *updJsonText;
@property NSInteger histIndex;
@property (copy) NSString *saveNote;
// runs
@property int runN;
@property (copy) NSString *runDir;
@property NSInteger linesDone;
@property (strong) NSTimer *timer;
@property (copy) NSString *controlLast;
@property double gotoAt;
@property BOOL quitting;
// a check
@property BOOL checkRunning, checkAgain, thenUpdates, checkEnded, checkFailed, checkStopping;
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
// settings page
@property (strong) QSwitch *remSwitch;
@property (strong) NSPopUpButton *dayPop;
@property (strong) NSTextField *settingsNote;

- (NSString *)envVal:(NSString *)k;
- (BOOL)isBusy;
- (void)show:(NSString *)page;
- (void)rebuild;
- (void)layoutContent;
- (void)endColumn:(CGFloat)y;
- (void)setBarText:(NSString *)text main:(NSString *)b1 mainOn:(BOOL)on2 second:(NSString *)b2 secondOn:(BOOL)on3 visible:(BOOL)vis;
- (void)hideBar;
- (void)updateRail;
- (void)startCheck:(BOOL)again thenUpdates:(BOOL)thenUpd;
- (void)goUpdates;
- (void)cancelUpdates;
- (void)writeRun:(NSString *)name text:(NSString *)t;
- (void)setClosable:(BOOL)flag;
- (void)saveReportNow;
- (void)newModelPage;
- (void)doSaveSettings;
- (void)onRunLine:(NSString *)line;
- (void)finishClose;
- (void)runControl;
- (void)uninstallPressed:(id)s;
- (void)spawnScript:(NSString *)script args:(NSArray *)args extraEnv:(NSDictionary *)extra;
- (void)mainPressed:(id)s;
- (void)secondPressed:(id)s;
@end

@interface QApp (Model)
- (void)loadModel;
- (double)daysSinceCheck;
- (NSArray *)checkFolders;
- (NSDictionary *)settingsDict;
- (NSDictionary *)modelWithChecksUpTo:(NSString *)at;
- (NSString *)reportHTML;
@end

@interface QApp (Pages)
- (void)buildOverview;
- (void)buildHistory;
- (void)buildSettings;
- (void)buildChecking;
- (void)checkLine:(NSDictionary *)m;
- (CGFloat)heading:(NSString *)t sub:(NSString *)sub y:(CGFloat)y;
- (void)buildHistoryDetail;
- (void)testHistDetail:(NSInteger)i;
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
- (void)fillPrograms;
- (BOOL)testSetAction:(NSString *)name action:(NSString *)act;
- (void)testConfirmYes;
- (void)skipMenu:(NSMenuItem *)it;
- (void)quitClicked:(NSButton *)b;
@end
