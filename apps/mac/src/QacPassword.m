// Guard & Guide for Mac: the Passwords page (apps/shared/PASSWORD.md, "The page"), in the QAC look
// (docs/DESIGN.md). Type a password and see, as you type: how strong it is (a lock, the level in the
// sign typeface and a meter of five segments), how long a computer would take to guess it (drawn
// as a road sign), a checklist, what makes it easier to guess and one next step. Below: examples
// to compare and good password habits. Calm and plain: no bricks, no rainbow, no confetti.
//
// Privacy: what is typed lives only in the box, and in memory, while this page is open. The app
// never saves it, logs it, sends it, or puts it on the clipboard; it is cleared (and the checker's
// JavaScriptCore context dropped) as soon as another page opens or the window closes. The box
// takes at most 64 characters. The shown box uses its own field editor with no spelling,
// completion, prediction, substitutions, undo, right-click menu, Look Up, Services, speech or
// Writing Tools, and nothing in it can be copied, cut or dragged out. The checker is
// app/password.js, run by JavaScriptCore inside the app (no web page, no network).
#import "Qac.h"
#import <objc/message.h>

#define PW_MAX 64            // the most the box takes (app/password.js looks at no more)
#define PW_SIGN_W 288.0      // the "Time to guess" sign's plate
#define PW_SIGN_H 100.0
#define PW_CARDS_H 372.0     // the checklist card and the one beside it (taller when a narrow page needs it)

static BOOL gByExample;      // the box is shown only because an example was chosen (Show was not pressed)
static BOOL gAdded;          // the last change of the shown box typed or pasted something (not only deleted)

// The levels' colours (PASSWORD.md): very weak, weak, fair, strong, very strong.
static unsigned LevelColor(NSString *c) {
  if ([c isEqualToString:@"red"]) return 0xB42318;
  if ([c isEqualToString:@"orange"]) return 0xC2410C;
  if ([c isEqualToString:@"yellow"]) return 0xB45309;
  if ([c isEqualToString:@"green"]) return 0x15803D;
  if ([c isEqualToString:@"teal"]) return kQGreen;
  return 0x98A2B3;
}

// A lesson's picture (app/password.js lessons), from the shared line icons.
static NSString *LessonIcon(NSString *k) {
  NSDictionary *m = @{@"long": @"ruler", @"phrase": @"words", @"unique": @"key", @"manager": @"safe",
                      @"twostep": @"phone", @"secret": @"eyeoff", @"personal": @"nouser"};
  return m[k ?: @""] ?: @"lock";
}

// Typing helpers the shown box must not have, set only where this macOS has them: inline
// predictions (14), math results and Writing Tools (15), and completion.
static void NoAssist(id o) {
  SEL s1 = NSSelectorFromString(@"setInlinePredictionType:");
  if ([o respondsToSelector:s1]) ((void (*)(id, SEL, NSInteger))objc_msgSend)(o, s1, 1);   // NSTextInputTraitTypeNo
  SEL s2 = NSSelectorFromString(@"setMathExpressionCompletionType:");
  if ([o respondsToSelector:s2]) ((void (*)(id, SEL, NSInteger))objc_msgSend)(o, s2, 1);   // NSTextInputTraitTypeNo
  SEL s3 = NSSelectorFromString(@"setWritingToolsBehavior:");
  if ([o respondsToSelector:s3]) ((void (*)(id, SEL, NSInteger))objc_msgSend)(o, s3, -1);  // NSWritingToolsBehaviorNone
  SEL s4 = NSSelectorFromString(@"setAutomaticTextCompletionEnabled:");
  if ([o respondsToSelector:s4]) ((void (*)(id, SEL, BOOL))objc_msgSend)(o, s4, NO);
}

// ------------------------------------------------------------------ the pictures
// A padlock: open (shackle up, one side free) below Strong, closed from Strong up.
@interface QLock : NSView
@property (nonatomic) double closed;   // 0 open .. 1 closed
@property (strong) NSColor *color;
@end
@implementation QLock
- (BOOL)isFlipped { return YES; }
- (NSView *)hitTest:(NSPoint)p { return nil; }
- (void)setClosed:(double)c { _closed = c; [self setNeedsDisplay:YES]; }
- (void)drawRect:(NSRect)r {
  NSRect b = self.bounds;
  CGFloat w = b.size.width, h = b.size.height;
  NSColor *c = _color ?: QC(0x98A2B3);
  NSRect body = NSMakeRect(w * 0.12, h * 0.46, w * 0.76, h * 0.5);
  CGFloat lift = (1 - MAX(0, MIN(1.2, _closed))) * h * 0.18;
  CGFloat sx0 = w * 0.28, sx1 = w * 0.72, top = h * 0.1 - lift, legY = body.origin.y + 2;
  NSBezierPath *s = [NSBezierPath bezierPath];
  s.lineWidth = MAX(3, w * 0.1);
  s.lineCapStyle = NSRoundLineCapStyle;
  CGFloat rad = (sx1 - sx0) / 2;
  [s moveToPoint:NSMakePoint(sx0, legY - lift * 0.2)];
  [s lineToPoint:NSMakePoint(sx0, top + rad)];
  [s appendBezierPathWithArcWithCenter:NSMakePoint(w / 2, top + rad) radius:rad startAngle:180 endAngle:0 clockwise:NO];
  CGFloat rightEnd = _closed >= 0.98 ? legY : top + rad + (legY - top - rad) * MAX(0, _closed) * 0.6;
  [s lineToPoint:NSMakePoint(sx1, rightEnd)];
  [[c blendedColorWithFraction:0.25 ofColor:[NSColor blackColor]] setStroke];
  [s stroke];
  [c setFill];
  [[NSBezierPath bezierPathWithRoundedRect:body xRadius:w * 0.12 yRadius:w * 0.12] fill];
  [[NSColor whiteColor] setFill];
  CGFloat kx = w / 2, ky = body.origin.y + body.size.height * 0.42, kr = w * 0.07;
  [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(kx - kr, ky - kr, kr * 2, kr * 2)] fill];
  [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(kx - kr * 0.45, ky, kr * 0.9, body.size.height * 0.28) xRadius:1 yRadius:1] fill];
}
@end

// The strength meter: five segments, filled from the left in the level's colour.
@interface QPwMeter : NSView
@property (nonatomic) double amount;   // segments filled, 0..5 (in between while it moves)
@property (strong) NSColor *color;
@end
@implementation QPwMeter
- (BOOL)isFlipped { return YES; }
- (NSView *)hitTest:(NSPoint)p { return nil; }
- (void)setAmount:(double)a { _amount = a; [self setNeedsDisplay:YES]; }
- (void)drawRect:(NSRect)r {
  CGFloat gap = 5, h = self.bounds.size.height, w = (self.bounds.size.width - gap * 4) / 5;
  for (int i = 0; i < 5; i++) {
    NSRect s = NSMakeRect(i * (w + gap), 0, w, h);
    NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:s xRadius:h / 2 yRadius:h / 2];
    [QC(0xEAECF0) setFill];
    [p fill];
    double f = MAX(0, MIN(1, _amount - i));
    if (f <= 0) continue;
    [NSGraphicsContext saveGraphicsState];
    [p addClip];
    [(_color ?: QC(kQGood)) setFill];
    NSRectFill(NSMakeRect(s.origin.x, 0, w * f, h));
    [NSGraphicsContext restoreGraphicsState];
  }
}
@end

// "Time to guess", drawn as a road sign like the score's: a white plate round an ink border, the
// time in the sign typeface; under the plate, what that means, in small grey text. A new time
// cross-fades over the old one.
@interface QPwSign : NSView
@property (copy) NSString *title, *text, *oldText, *note, *oldNote;
@property (nonatomic) double fade;     // 1: only the new text
- (void)setText:(NSString *)t note:(NSString *)n animate:(BOOL)animate;
@end
@implementation QPwSign
- (BOOL)isFlipped { return YES; }
- (NSView *)hitTest:(NSPoint)p { return nil; }
- (instancetype)initWithFrame:(NSRect)f {
  self = [super initWithFrame:f];
  _fade = 1;
  return self;
}
- (void)setFade:(double)f { _fade = f; [self setNeedsDisplay:YES]; }
- (void)setText:(NSString *)t note:(NSString *)n animate:(BOOL)animate {
  if ([t isEqualToString:_text ?: @""] && [n isEqualToString:_note ?: @""]) return;
  self.oldText = _text;
  self.oldNote = _note;
  self.text = t;
  self.note = n;
  if (!animate || !QMotion()) { self.fade = 1; return; }
  __weak QPwSign *me = self;
  QTween(self, @"fade", 0.22, 0, nil, ^(double x) { me.fade = x; }, nil);
}
static void DrawCentered(NSString *s, NSDictionary *at, CGFloat cx, CGFloat y, CGFloat w, double alpha) {
  if (!s.length || alpha <= 0.01) return;
  NSMutableDictionary *a = [at mutableCopy];
  a[NSForegroundColorAttributeName] = [at[NSForegroundColorAttributeName] colorWithAlphaComponent:alpha];
  // (a title keeps its close lines: see QSignLines)
  NSMutableParagraphStyle *ps = [at[NSParagraphStyleAttributeName] mutableCopy] ?: [[NSMutableParagraphStyle alloc] init];
  QSignLines(ps, at[NSFontAttributeName]);
  a[NSParagraphStyleAttributeName] = ps;
  NSRect br = [s boundingRectWithSize:NSMakeSize(w, 1000) options:NSStringDrawingUsesLineFragmentOrigin attributes:a];
  [s drawWithRect:NSMakeRect(cx - w / 2, y, w, ceil(br.size.height)) options:NSStringDrawingUsesLineFragmentOrigin attributes:a];
}
- (NSDictionary *)textAttrs:(NSString *)s width:(CGFloat)w {
  CGFloat size = 30;
  NSFont *f = QSignFont(size);
  while (size > 16 && [s sizeWithAttributes:@{NSFontAttributeName: f}].width > w) { size -= 1; f = QSignFont(size); }
  NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
  ps.alignment = NSTextAlignmentCenter;
  ps.lineBreakMode = NSLineBreakByClipping;
  return @{NSFontAttributeName: f, NSForegroundColorAttributeName: QC(kQInk), NSParagraphStyleAttributeName: ps};
}
- (void)drawRect:(NSRect)r {
  CGFloat m = kQSignMargin;
  NSRect pl = NSMakeRect(m, m, PW_SIGN_W, PW_SIGN_H);
  [NSGraphicsContext saveGraphicsState];
  NSShadow *sh = [[NSShadow alloc] init];
  sh.shadowColor = [QC(kQInk) colorWithAlphaComponent:0.14];
  sh.shadowBlurRadius = 12;
  sh.shadowOffset = NSMakeSize(0, -3);
  [sh set];
  [[NSColor whiteColor] setFill];
  [[NSBezierPath bezierPathWithRoundedRect:pl xRadius:12 yRadius:12] fill];
  [NSGraphicsContext restoreGraphicsState];
  NSRect in = NSInsetRect(pl, 5 + 1.25, 5 + 1.25);
  NSBezierPath *bp = [NSBezierPath bezierPathWithRoundedRect:in xRadius:8 yRadius:8];
  bp.lineWidth = 2.5;
  [QC(kQInk) setStroke];
  [bp stroke];
  CGFloat cx = NSMidX(in), iw = in.size.width - 24;
  NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
  ps.alignment = NSTextAlignmentCenter;
  NSDictionary *ta = @{NSFontAttributeName: QSignFont(12), NSForegroundColorAttributeName: QC(kQInk), NSKernAttributeName: @(12 * 0.16), NSParagraphStyleAttributeName: ps};
  DrawCentered([_title ?: @"" uppercaseString], ta, cx, in.origin.y + 14, iw, 1);
  CGFloat ty = in.origin.y + 38;
  DrawCentered(_oldText, [self textAttrs:_oldText ?: @"" width:iw], cx, ty, iw, 1 - _fade);
  DrawCentered(_text, [self textAttrs:_text ?: @"" width:iw], cx, ty, iw, _fade);
  NSMutableParagraphStyle *ns = [[NSMutableParagraphStyle alloc] init];
  ns.alignment = NSTextAlignmentCenter;
  ns.lineSpacing = 2;
  NSDictionary *na = @{NSFontAttributeName: QF(13, NO), NSForegroundColorAttributeName: QC(kQText4), NSParagraphStyleAttributeName: ns};
  DrawCentered(_oldNote, na, NSMidX(pl), NSMaxY(pl) + 10, PW_SIGN_W, 1 - _fade);
  DrawCentered(_note, na, NSMidX(pl), NSMaxY(pl) + 10, PW_SIGN_W, _fade);
}
@end

// The box's frame: white, rounded, a grey line that turns green (and thicker) while you type in
// it. The two boxes (hidden and shown) sit inside it; only one is ever visible.
@interface QPwBox : NSView
@property (nonatomic) BOOL focused;
@end
@implementation QPwBox
- (BOOL)isFlipped { return YES; }
- (void)setFocused:(BOOL)f { _focused = f; [self setNeedsDisplay:YES]; }
- (void)drawRect:(NSRect)r {
  CGFloat in = _focused ? 1 : 0.5;
  NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, in, in) xRadius:10 yRadius:10];
  [[NSColor whiteColor] setFill];
  [p fill];
  p.lineWidth = _focused ? 2 : 1;
  [(_focused ? QC(kQGreen) : QC(0xD0D5DD)) setStroke];
  [p stroke];
}
// a click on the frame's edge types into the box that is showing
- (void)mouseDown:(NSEvent *)e {
  for (NSView *v in self.subviews) if (!v.hidden && [v acceptsFirstResponder]) { [self.window makeFirstResponder:v]; return; }
}
@end
static void BoxFocus(NSView *field, BOOL on) {
  if ([field.superview isKindOfClass:[QPwBox class]]) ((QPwBox *)field.superview).focused = on;
}
@interface QPwSecureField : NSSecureTextField
@end
@implementation QPwSecureField
- (BOOL)becomeFirstResponder { BOOL ok = [super becomeFirstResponder]; if (ok) BoxFocus(self, YES); return ok; }
- (void)textDidEndEditing:(NSNotification *)n { [super textDidEndEditing:n]; BoxFocus(self, NO); }
@end
@interface QPwPlainField : NSTextField
@end
@implementation QPwPlainField
- (BOOL)becomeFirstResponder { BOOL ok = [super becomeFirstResponder]; if (ok) BoxFocus(self, YES); return ok; }
- (void)textDidEndEditing:(NSNotification *)n { [super textDidEndEditing:n]; BoxFocus(self, NO); }
- (NSMenu *)menuForEvent:(NSEvent *)e { return nil; }
@end

// The shown box's editor: what is typed cannot be copied, cut, dragged out or sent to a Service,
// and there is no right-click menu, Look Up (force click, three-finger tap) or speech for it.
@interface QPwEditor : NSTextView
@end
@implementation QPwEditor
- (BOOL)shouldChangeTextInRange:(NSRange)r replacementString:(NSString *)t {
  gAdded = t.length > 0;
  return [super shouldChangeTextInRange:r replacementString:t];
}
- (void)copy:(id)s { NSBeep(); }
- (void)cut:(id)s { NSBeep(); }
- (void)startSpeaking:(id)s { NSBeep(); }
- (BOOL)writeSelectionToPasteboard:(NSPasteboard *)pb types:(NSArray *)types { return NO; }
- (BOOL)dragSelectionWithEvent:(NSEvent *)e offset:(NSSize)o slideBack:(BOOL)b { return NO; }
- (id)validRequestorForSendType:(NSString *)st returnType:(NSString *)rt { return st ? nil : [super validRequestorForSendType:st returnType:rt]; }
- (NSMenu *)menuForEvent:(NSEvent *)e { return nil; }
- (void)quickLookWithEvent:(NSEvent *)e {}
- (void)quickLookPreviewItems:(id)s {}
- (void)showDefinitionForAttributedString:(NSAttributedString *)a atPoint:(NSPoint)p {}
- (void)showDefinitionForAttributedString:(NSAttributedString *)a range:(NSRange)r options:(NSDictionary *)o baselineOriginProvider:(NSPoint (^)(NSRange))b {}
- (BOOL)validateUserInterfaceItem:(id<NSValidatedUserInterfaceItem>)item {
  SEL a = item.action;
  if (a == @selector(copy:) || a == @selector(cut:) || a == @selector(startSpeaking:) || a == @selector(quickLookPreviewItems:)) return NO;
  return [super validateUserInterfaceItem:item];
}
@end

// A monospaced font (so 0 and O, 1 and l look different), where this macOS has the new one.
static NSFont *Mono(CGFloat size, NSFontWeight w) {
  if (@available(macOS 10.15, *)) return [NSFont monospacedSystemFontOfSize:size weight:w];
  return [NSFont userFixedPitchFontOfSize:size];
}

// Puts S in the wrapping label T (W wide, the lines a little apart as QAttrText sets them) and
// makes it as tall as that needs; returns its bottom.
static CGFloat SetWrapped(NSTextField *t, NSString *s, NSFont *f, NSColor *c, CGFloat x, CGFloat y, CGFloat w) {
  NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
  ps.lineSpacing = round(f.pointSize * 0.28);
  t.attributedStringValue = [[NSAttributedString alloc] initWithString:s ?: @"" attributes:@{NSFontAttributeName: f, NSForegroundColorAttributeName: c, NSParagraphStyleAttributeName: ps}];
  CGFloat h = s.length ? ceil([t.cell cellSizeForBounds:NSMakeRect(0, 0, w, 100000)].height) : 0;
  t.frame = NSMakeRect(x, y, w, h);
  return y + h;
}

// VoiceOver reads the label T as SAY (what is only drawn beside it, in words).
static void ReadAs(NSTextField *t, NSString *say) { [t.cell setAccessibilityValue:say]; }

// A rounded label in a level's colour (an example's strength).
static QCard *LevelPill(NSView *parent, NSString *text, unsigned color, CGFloat right, CGFloat y) {
  NSFont *f = QF(13, YES);
  CGFloat w = ceil([text ?: @"" sizeWithAttributes:@{NSFontAttributeName: f}].width) + 24, h = 26;
  QCard *p = QMakeCard(parent, y, w, 0xFFFFFF, 0xFFFFFFFF);
  p.fill = [QC(color) blendedColorWithFraction:0.88 ofColor:[NSColor whiteColor]];
  p.frame = NSMakeRect(right - w, y, w, h);
  p.radius = h / 2;
  NSTextField *t = QLine(p, text, f, QC(color), 0, 0, w, NSTextAlignmentCenter);
  t.frame = NSMakeRect(0, floor((h - t.frame.size.height) / 2), w, t.frame.size.height);
  return p;
}

@implementation QApp (Password)

// ------------------------------------------------------------------ the checker
// Loads app/password.js into its own JavaScriptCore context (dropped when the page closes).
- (BOOL)pwLoad {
  if (self.pwCtx) return YES;
  NSString *src = QReadFile([self.resDir stringByAppendingPathComponent:@"app/password.js"]);
  if (!src.length) return NO;
  JSContext *c = [[JSContext alloc] init];
  // Never written anywhere: an error could quote what was typed.
  c.exceptionHandler = ^(JSContext *cx, JSValue *ex) { (void)cx; (void)ex; };
  [c evaluateScript:src];
  if (![[c evaluateScript:@"typeof QacPasswordCheck === 'object' && typeof QacPasswordCheck.check === 'function'"] toBool]) return NO;
  self.pwCtx = c;
  if (!self.pwInfo) {
    JSValue *v = [c evaluateScript:@"JSON.stringify({ lessons: QacPasswordCheck.lessons, mfa: QacPasswordCheck.mfa, examples: QacPasswordCheck.examples, page: QacPasswordCheck.page, "
                                    "checkTitles: QacPasswordCheck.check('a').checks.map(function (k) { return k.title; }) })"];
    id o = QParseJSON([v isString] ? [v toString] : nil);
    self.pwInfo = [o isKindOfClass:[NSDictionary class]] ? o : @{};
  }
  return YES;
}

// What the checker says about TEXT. The text goes in as a value, never as part of a script.
- (NSDictionary *)pwCheck:(NSString *)text {
  if (![self pwLoad]) return nil;
  JSValue *fn = [self.pwCtx evaluateScript:@"QacPasswordCheck.check"];
  JSValue *r = [fn callWithArguments:@[text ?: @""]];
  NSDictionary *d = [r toDictionary];
  return [d isKindOfClass:[NSDictionary class]] ? d : nil;
}

- (NSTextField *)pwField { return self.pwShown ? self.pwPlain : self.pwSecure; }
- (NSString *)pwText { return [self pwField].stringValue ?: @""; }
- (NSString *)pwWord:(NSString *)k or:(NSString *)dflt {
  NSDictionary *pg = [self.pwInfo[@"page"] isKindOfClass:[NSDictionary class]] ? self.pwInfo[@"page"] : @{};
  return QStr(pg[k]).length ? QStr(pg[k]) : dflt;
}

// The shown box's field editor: what is typed stays exactly as typed (no spelling fixes, smart
// quotes, completion, prediction or text replacement), nothing is kept for Undo, and it cannot be
// copied out.
- (NSTextView *)pwFieldEditor {
  if (!self.pwEditor) {
    NSTextView *t = [[QPwEditor alloc] initWithFrame:NSZeroRect];
    t.fieldEditor = YES;
    t.allowsUndo = NO;
    t.richText = NO;
    t.continuousSpellCheckingEnabled = NO;
    t.grammarCheckingEnabled = NO;
    t.automaticSpellingCorrectionEnabled = NO;
    t.automaticTextReplacementEnabled = NO;
    t.automaticQuoteSubstitutionEnabled = NO;
    t.automaticDashSubstitutionEnabled = NO;
    t.automaticDataDetectionEnabled = NO;
    t.automaticLinkDetectionEnabled = NO;
    t.smartInsertDeleteEnabled = NO;
    NoAssist(t);
    self.pwEditor = t;
  }
  return self.pwEditor;
}

// Forgets everything typed: the boxes, the field editor, the last result and the checker itself.
- (void)pwClear {
  if (!self.pwSecure && !self.pwPlain && !self.pwLast && !self.pwCtx) return;
  if ([self.pwSecure currentEditor] || [self.pwPlain currentEditor]) [self.win makeFirstResponder:nil];
  self.pwSecure.stringValue = @"";
  self.pwPlain.stringValue = @"";
  if (self.pwEditor) self.pwEditor.string = @"";
  self.pwSecure = nil;
  self.pwPlain = nil;
  self.pwLast = nil;
  self.pwViews = nil;
  self.pwShown = NO;
  gByExample = NO;
  self.pwCtx = nil;
  [self.win.undoManager removeAllActions];
}

// ------------------------------------------------------------------ the page
- (void)buildPasswords {
  NSView *col = self.col;
  NSString *keep = [self pwText];   // a redraw of the open page keeps what is in the box
  BOOL ok = [self pwLoad];
  NSTextField *h = QLine(col, [self pwWord:@"title" or:@"How strong is your password?"], QSignFont(34), QC(kQInk), 0, 0, QW, NSTextAlignmentLeft);
  NSTextField *sub = QText(col, [self pwWord:@"intro" or:@""], QF(16, NO), QC(kQText2), 0, NSMaxY(h.frame) + 6, QW);
  CGFloat y = NSMaxY(sub.frame) + 20;
  // what happens to what is typed
  QCard *pv = QMakeCard(col, y, QW, 0xE6F4F1, 0xFFFFFFFF);
  pv.radius = 12;
  QMakeLineIcon(pv, @"lock", kQDeep, 18, 14, 20);
  NSTextField *pt = QText(pv, [self pwWord:@"privacy" or:@"This app does not save or send what you type, and it is cleared when you leave this page. On a work or school computer, try a password like yours, not the real one."], QF(15, NO), QC(kQDeep), 50, 13, QW - 70);
  pv.frame = NSMakeRect(0, y, QW, MAX(48, NSMaxY(pt.frame) + 13));
  y = NSMaxY(pv.frame) + 20;
  if (!ok) {
    QCard *c = QMakeCard(col, y, QW, 0xFFFFFF, kQLine);
    QMakeIcon(c, @"failed", 24, 22, 22);
    NSTextField *t = QText(c, @"The password checker could not be opened. Reinstalling Guard & Guide puts it back.", QF(15, NO), QC(kQText2), 60, 22, QW - 88);
    c.frame = NSMakeRect(0, y, QW, NSMaxY(t.frame) + 22);
    [self endColumn:NSMaxY(c.frame)];
    return;
  }
  NSMutableDictionary *V = [NSMutableDictionary dictionary];
  self.pwViews = V;
  // ---- the tester: the box, then the strength and the time to guess
  QCard *c = QMakeCard(col, y, QW, 0xFFFFFF, kQLine);
  V[@"card"] = c;
  NSString *showT = [self pwWord:@"show" or:@"Show"], *hideT = [self pwWord:@"hide" or:@"Hide"];
  CGFloat bw = MAX(QBtnWidth(showT), QBtnWidth(hideT)), boxW = QW - 56 - 12 - bw;
  QPwBox *box = [[QPwBox alloc] initWithFrame:NSMakeRect(28, 24, boxW, 46)];
  [c addSubview:box];
  NSFont *mono = Mono(17, NSFontWeightRegular);
  NSSecureTextField *sec = [[QPwSecureField alloc] initWithFrame:NSZeroRect];
  NSTextField *pla = [[QPwPlainField alloc] initWithFrame:NSZeroRect];
  for (NSTextField *f in @[sec, pla]) {
    f.font = mono;
    f.textColor = QC(kQInk);
    f.placeholderAttributedString = [[NSAttributedString alloc] initWithString:[self pwWord:@"placeholder" or:@"Type a password"]
                                                                    attributes:@{NSFontAttributeName: QF(17, NO), NSForegroundColorAttributeName: QC(kQFaint)}];
    f.bezeled = NO;
    f.bordered = NO;
    f.drawsBackground = NO;
    f.focusRingType = NSFocusRingTypeNone;
    f.delegate = self;
    f.cell.scrollable = YES;
    f.cell.wraps = NO;
    f.cell.usesSingleLineMode = YES;
    CGFloat fh = ceil([f.cell cellSizeForBounds:NSMakeRect(0, 0, boxW - 32, 100)].height);
    f.frame = NSMakeRect(16, floor((46 - fh) / 2), boxW - 32, fh);
    NoAssist(f);
    [box addSubview:f];
  }
  self.pwSecure = sec;
  self.pwPlain = pla;
  sec.hidden = self.pwShown;
  pla.hidden = !self.pwShown;
  [self pwField].stringValue = keep;
  QButton *sb = QBtn(c, self.pwShown ? hideT : showT, 1, self, @selector(pwToggle:), QW - 28 - bw, 25);
  sb.frame = NSMakeRect(QW - 28 - bw, 25, bw, kQBtnH);
  V[@"showBtn"] = sb;
  NSView *rule = [[NSView alloc] initWithFrame:NSMakeRect(28, 94, QW - 56, 1)];   // the line between the box and the strength
  rule.wantsLayer = YES;
  rule.layer.backgroundColor = QC(kQLine).CGColor;
  [c addSubview:rule];
  CGFloat y0 = 118, leftW = QW - 56 - PW_SIGN_W - 40, ly = y0 + 12;
  QLock *lock = [[QLock alloc] initWithFrame:NSMakeRect(28, ly + 12, 40, 50)];
  [c addSubview:lock];
  V[@"lock"] = lock;
  QLine(c, [self pwWord:@"meterTitle" or:@"Strength"], QF(13, NO), QC(kQText4), 84, ly, leftW - 56, NSTextAlignmentLeft);
  // the level word at 30 points, smaller in a narrow column so that the longest ("Very strong") fits whole
  CGFloat lsz = 30;
  while (lsz > 20 && QLabelW(@"Very strong", QSignFont(lsz)) > leftW - 56) lsz--;
  V[@"label"] = QLine(c, @"", QSignFont(lsz), QC(kQFaint), 84, ly + 18, leftW - 56, NSTextAlignmentLeft);
  // (before anything is typed: these words are longer, so smaller still, then on two lines)
  NSString *wait = @"Waiting for a password";
  CGFloat wsz = lsz;
  while (wsz > 18 && QLabelW(wait, QSignFont(wsz)) > leftW - 56) wsz--;
  V[@"wait"] = QText(c, wait, QSignFont(wsz), QC(kQFaint), 84, ly + (wsz > 18 ? 18 : 16), leftW - 56);
  QPwMeter *meter = [[QPwMeter alloc] initWithFrame:NSMakeRect(84, ly + 62, leftW - 56, 10)];
  [c addSubview:meter];
  V[@"meter"] = meter;
  QPwSign *sign = [[QPwSign alloc] initWithFrame:NSMakeRect(QW - 28 - PW_SIGN_W - kQSignMargin, y0 - kQSignMargin, PW_SIGN_W + 2 * kQSignMargin, PW_SIGN_H + 46 + 2 * kQSignMargin)];
  sign.title = [self pwWord:@"crackTitle" or:@"Time to guess"];
  // (only drawn: VoiceOver reads it as a text)
  [sign setAccessibilityElement:YES];
  [sign setAccessibilityRole:NSAccessibilityStaticTextRole];
  [c addSubview:sign];
  V[@"sign"] = sign;
  c.frame = NSMakeRect(0, y, QW, y0 + PW_SIGN_H + 46 + 24);
  y = NSMaxY(c.frame) + 16;
  // ---- the checklist (left) and what makes it easier to guess, with the next step (right)
  CGFloat cw = (QW - 16) / 2;
  QCard *kc = QMakeCard(col, y, cw, 0xFFFFFF, kQLine);
  kc.frame = NSMakeRect(0, y, cw, PW_CARDS_H);
  QLine(kc, [self pwWord:@"checksTitle" or:@"Checklist"], QSignFont(20), QC(kQInk), 24, 22, cw - 48, NSTextAlignmentLeft);
  NSArray *titles = [self.pwInfo[@"checkTitles"] isKindOfClass:[NSArray class]] ? self.pwInfo[@"checkTitles"] : @[];
  NSMutableArray *ci = [NSMutableArray array], *ct = [NSMutableArray array], *cd = [NSMutableArray array];
  for (NSInteger i = 0; i < 4; i++) {
    [ci addObject:QMakeIcon(kc, @"pending", 24, 62, 22)];
    NSTextField *tt = QText(kc, i < (NSInteger)titles.count ? QStr(titles[i]) : @"", QF(15, YES), QC(kQInk), 58, 63, cw - 82);
    NSTextField *dt = QText(kc, @"", QF(14, NO), QC(kQText4), 58, 85, cw - 82);
    tt.selectable = dt.selectable = NO;
    [ct addObject:tt];
    [cd addObject:dt];
  }
  V[@"checkCard"] = kc;
  V[@"checkIcons"] = ci;
  V[@"checkTitles"] = ct;
  V[@"checkDetails"] = cd;
  QCard *fc = QMakeCard(col, y, cw, 0xFFFFFF, kQLine);
  fc.frame = NSMakeRect(cw + 16, y, cw, PW_CARDS_H);
  NSTextField *ft = QText(fc, [self pwWord:@"foundTitle" or:@"What makes it easier to guess"], QSignFont(20), QC(kQInk), 24, 22, cw - 48);
  CGFloat fy = NSMaxY(ft.frame) + 16;
  QFlip *fb = [[QFlip alloc] initWithFrame:NSMakeRect(24, fy, cw - 48, PW_CARDS_H - fy - 20)];
  [fc addSubview:fb];
  V[@"foundCard"] = fc;
  V[@"found"] = fb;
  y += PW_CARDS_H + 16;
  // ---- 2-step verification (MFA): the one step that protects an account even when its password is
  // stolen. Its own card, framed in teal, so it is not lost among the habits below.
  NSDictionary *mfa = [self.pwInfo[@"mfa"] isKindOfClass:[NSDictionary class]] ? self.pwInfo[@"mfa"] : nil;
  if (mfa) {
    QCard *mc = QMakeCard(col, y, QW, 0xFFFFFF, 0x0F766E);
    mc.frame = NSMakeRect(0, y, QW, 100);
    QMakeTile(mc, LessonIcon(@"twostep"), @"green", 26, 24, 48);
    CGFloat tx = 26 + 48 + 20, tw = QW - tx - 28;
    NSTextField *mt = QText(mc, QStr(mfa[@"title"]), QSignFont(21), QC(kQInk), tx, 24, tw);
    NSTextField *mx = QText(mc, QStr(mfa[@"text"]), QF(15, NO), QC(kQText2), tx, NSMaxY(mt.frame) + 8, tw);
    CGFloat py = NSMaxY(mx.frame) + 6;
    NSArray *pts = [mfa[@"points"] isKindOfClass:[NSArray class]] ? mfa[@"points"] : @[];
    for (id p in pts) {
      py += 8;
      QMakeIcon(mc, @"pass", tx, py + 1, 18);
      NSTextField *pt = QText(mc, QStr(p), QF(15, NO), QC(kQInk), tx + 30, py, tw - 30);
      py = MAX(NSMaxY(pt.frame), py + 20);
    }
    NSTextField *mn = QText(mc, QStr(mfa[@"note"]), QF(13, NO), QC(kQText4), tx, py + 14, tw);
    mc.frame = NSMakeRect(0, y, QW, NSMaxY(mn.frame) + 24);
    y = NSMaxY(mc.frame) + 28;
  } else y += 12;
  // ---- examples, from very weak to very strong: one goes into the box at once, shown
  NSArray *ex = [self.pwInfo[@"examples"] isKindOfClass:[NSArray class]] ? self.pwInfo[@"examples"] : @[];
  if (ex.count) {
    NSTextField *eh = QLine(col, [self pwWord:@"examplesTitle" or:@"Examples"], QSignFont(23), QC(kQInk), 0, y, QW, NSTextAlignmentLeft);
    y = NSMaxY(eh.frame) + 4;
    NSString *note = [self pwWord:@"examplesNote" or:@"These are only examples: do not use them."];
    NSTextField *en = QText(col, note, QF(15, NO), QC(kQText3), 0, y, QW);
    y = NSMaxY(en.frame) + 14;
    QCard *ec = QMakeListCard(col, y, QW);
    NSFont *exFont = Mono(15, NSFontWeightSemibold);
    CGFloat rh = 66;
    for (NSInteger i = 0; i < (NSInteger)ex.count; i++) {
      NSDictionary *e = [ex[i] isKindOfClass:[NSDictionary class]] ? ex[i] : @{};
      NSString *et = QStr(e[@"text"]);
      NSDictionary *er = [self pwCheck:et];
      QRow *row = QMakeRow(ec, i * rh, rh, i > 0, self, @selector(pwExampleRow:), i);
      QCard *pill = LevelPill(row, QStr(er[@"label"]), LevelColor(QStr(er[@"color"])), QW - 24 - 20 - 14, 20);
      CGFloat tw = pill.frame.origin.x - 24 - 16;
      QLine(row, et, exFont, QC(kQInk), 24, 13, tw, NSTextAlignmentLeft);
      QLine(row, QStr(e[@"note"]), QF(14, NO), QC(kQText4), 24, 36, tw, NSTextAlignmentLeft);
      QMakeLineIcon(row, @"chevron", kQFaint, QW - 24 - 20, 23, 20);
    }
    QFinishListCard(ec, ex.count * rh);
    y = NSMaxY(ec.frame) + 28;
  }
  // ---- good password habits, two to a row
  NSArray *ls = [self.pwInfo[@"lessons"] isKindOfClass:[NSArray class]] ? self.pwInfo[@"lessons"] : @[];
  if (ls.count) {
    NSTextField *lh = QLine(col, [self pwWord:@"lessonsTitle" or:@"Good password habits"], QSignFont(23), QC(kQInk), 0, y, QW, NSTextAlignmentLeft);
    y = NSMaxY(lh.frame) + 14;
    for (NSInteger i = 0; i < (NSInteger)ls.count; i += 2) {
      CGFloat rowH = 0;
      NSMutableArray *row = [NSMutableArray array];
      for (NSInteger j = i; j < MIN(i + 2, (NSInteger)ls.count); j++) {
        NSDictionary *l = [ls[j] isKindOfClass:[NSDictionary class]] ? ls[j] : @{};
        QCard *lc = QMakeCard(col, y, cw, 0xFFFFFF, kQLine);
        lc.frame = NSMakeRect((j - i) * (cw + 16), y, cw, 40);
        QMakeTile(lc, LessonIcon(QStr(l[@"id"])), @"green", 24, 24, 40);
        NSTextField *lt = QText(lc, QStr(l[@"title"]), QF(16, YES), QC(kQInk), 80, 24, cw - 104);
        NSTextField *lx = QText(lc, QStr(l[@"text"]), QF(14, NO), QC(kQText3), 80, NSMaxY(lt.frame) + 4, cw - 104);
        rowH = MAX(rowH, MAX(NSMaxY(lx.frame) + 24, 88));
        [row addObject:lc];
      }
      for (QCard *lc in row) lc.frame = NSMakeRect(lc.frame.origin.x, y, cw, rowH);
      y += rowH + 16;
    }
  }
  [self endColumn:y];
  [self pwRender:NO];
}

// ------------------------------------------------------------------ as you type
// The box takes at most 64 characters: a longer paste is cut there (never inside a character).
- (void)pwCap {
  NSTextField *f = [self pwField];
  NSString *t = f.stringValue ?: @"";
  if (t.length <= PW_MAX) return;
  NSUInteger keep = PW_MAX;
  NSRange cs = [t rangeOfComposedCharacterSequenceAtIndex:keep];
  if (cs.location < keep) keep = cs.location;
  f.stringValue = [t substringToIndex:keep];
  [[f currentEditor] setSelectedRange:NSMakeRange(keep, 0)];
  NSBeep();
}

- (void)pwChanged {
  [self pwCap];
  // Typed or pasted over an example, or into it: that is the person's own, so the box is hidden
  // again. (An accent waiting for its letter is still being typed.)
  if (gByExample && gAdded && ![(NSTextView *)[self.pwPlain currentEditor] hasMarkedText]) [self pwSetShown:NO];
  else [self pwRender:YES];
}

- (void)pwRender:(BOOL)animate {
  NSMutableDictionary *V = self.pwViews;
  if (!V) return;
  NSDictionary *r = [self pwCheck:[self pwText]] ?: @{@"empty": @YES};
  NSDictionary *old = self.pwLast;
  self.pwLast = r;
  BOOL empty = [r[@"empty"] boolValue];
  BOOL move = animate && QMotion();
  // strength: the label, the meter and the lock
  NSInteger level = empty ? -1 : MAX(0, MIN(4, [r[@"level"] integerValue]));
  NSInteger oldLevel = old && ![old[@"empty"] boolValue] ? MAX(0, MIN(4, [old[@"level"] integerValue])) : -1;
  NSColor *lc = QC(LevelColor(empty ? @"" : QStr(r[@"color"])));
  NSTextField *label = V[@"label"], *wait = V[@"wait"];
  QSetText(label, QStr(r[@"label"]), lc);
  label.hidden = empty;
  wait.hidden = !empty;
  QPwMeter *meter = V[@"meter"];
  double to = level + 1, from = meter.amount;
  NSColor *fromColor = meter.color ?: lc;
  if (move && (to != from || ![fromColor isEqual:lc])) {
    __weak QPwMeter *wm = meter;
    QTween(meter, @"fill", 0.2 + 0.04 * fabs(to - from), 0, nil, ^(double t) {
      wm.color = [fromColor blendedColorWithFraction:t ofColor:lc];
      wm.amount = from + (to - from) * t;
    }, nil);
  } else { meter.color = lc; meter.amount = to; }
  QLock *lock = V[@"lock"];
  lock.color = lc;
  double shut = level >= 3 ? 1 : 0, wasShut = oldLevel >= 3 ? 1 : 0;
  if (move && shut != wasShut) {
    __weak QLock *wl = lock;
    QTween(lock, @"shut", shut ? 0.42 : 0.3, 0, shut ? ^double(double t) { return QEaseBack(t); } : nil, ^(double t) { wl.closed = wasShut + (shut - wasShut) * t; }, nil);
  } else lock.closed = shut;
  [lock setNeedsDisplay:YES];
  // the time to guess
  QPwSign *sign = V[@"sign"];
  [sign setText:empty ? @"\u2014" : QStr(r[@"crack"]) note:empty ? @"" : QStr(r[@"compare"]) animate:move];
  // for VoiceOver: what each result is, and, as you type, the new result
  NSString *strength = [NSString stringWithFormat:@"%@: %@", [self pwWord:@"meterTitle" or:@"Strength"], label.stringValue];
  NSString *time = empty ? sign.title : [NSString stringWithFormat:@"%@: %@", sign.title, sign.text];
  ReadAs(label, strength);
  [sign setAccessibilityValue:empty ? time : [NSString stringWithFormat:@"%@. %@", time, sign.note]];
  if (animate && !empty && !([r[@"label"] isEqual:old[@"label"]] && [r[@"crack"] isEqual:old[@"crack"]]))
    NSAccessibilityPostNotificationWithUserInfo(self.win, NSAccessibilityAnnouncementRequestedNotification,
      @{NSAccessibilityAnnouncementKey: [NSString stringWithFormat:@"%@. %@.", strength, time], NSAccessibilityPriorityKey: @(NSAccessibilityPriorityMedium)});
  // the checklist: a green tick when met, an amber "!" when not, a grey ring before anything is typed
  NSArray *checks = [r[@"checks"] isKindOfClass:[NSArray class]] ? r[@"checks"] : @[];
  NSArray *oldChecks = [old[@"checks"] isKindOfClass:[NSArray class]] ? old[@"checks"] : @[];
  NSArray *ci = V[@"checkIcons"], *cd = V[@"checkDetails"], *ctl = V[@"checkTitles"];
  for (NSInteger i = 0; i < 4; i++) {
    NSDictionary *k = i < (NSInteger)checks.count && [checks[i] isKindOfClass:[NSDictionary class]] ? checks[i] : nil;
    NSDictionary *was = i < (NSInteger)oldChecks.count && [oldChecks[i] isKindOfClass:[NSDictionary class]] ? oldChecks[i] : nil;
    NSString *kind = !k ? @"pending" : [k[@"ok"] boolValue] ? @"pass" : @"warn";
    NSString *wasKind = !was ? @"pending" : [was[@"ok"] boolValue] ? @"pass" : @"warn";
    QIcon *ic = ci[i];
    ic.kind = kind;
    if (move && ![kind isEqualToString:wasKind]) {
      if ([kind isEqualToString:@"pass"]) [ic drawInAfter:0];
      else if ([kind isEqualToString:@"warn"]) QPop(ic, 0);
    }
    NSTextField *tt = ctl[i];
    if (k) QSetText(tt, QStr(k[@"title"]), nil);
    ReadAs(tt, !k ? tt.stringValue : [tt.stringValue stringByAppendingString:[k[@"ok"] boolValue] ? @", met" : @", not met"]);
  }
  // each row under the one before: the dot, the title, and what it means
  CGFloat ry = 62;
  for (NSInteger i = 0; i < 4; i++) {
    NSDictionary *k = i < (NSInteger)checks.count && [checks[i] isKindOfClass:[NSDictionary class]] ? checks[i] : nil;
    NSTextField *tt = ctl[i], *dt = cd[i];
    QIcon *ic = ci[i];
    [ic setFrameOrigin:NSMakePoint(24, ry)];
    tt.frame = NSMakeRect(58, ry + 1, tt.frame.size.width, tt.frame.size.height);
    CGFloat bottom = SetWrapped(dt, k ? QStr(k[@"detail"]) : @"", QF(14, NO), QC(kQText4), 58, NSMaxY(tt.frame) + 3, tt.frame.size.width);
    ry = MAX(MAX(NSMaxY(tt.frame), bottom), ry + 22) + 16;
  }
  // what makes it easier to guess: no pieces of it while it is hidden; then the next step
  QFlip *fb = V[@"found"];
  for (NSView *v in [fb.subviews copy]) [v removeFromSuperview];
  NSArray *found = [r[@"found"] isKindOfClass:[NSArray class]] ? r[@"found"] : @[];
  CGFloat fy = 0, fw = fb.frame.size.width;
  if (empty) {
    NSTextField *t = QLine(fb, @"Type a password to see.", QF(15, NO), QC(kQFaint), 0, fy, fw, NSTextAlignmentLeft);
    fy = NSMaxY(t.frame) + 16;
  } else if (!found.count && level >= 3) {
    QMakeIcon(fb, @"pass", 0, fy, 22);
    NSTextField *t = QLine(fb, @"Nothing obvious to guess.", QF(15, NO), QC(0x067647), 34, fy + 1, fw - 34, NSTextAlignmentLeft);
    fy = MAX(NSMaxY(t.frame), fy + 22) + 16;
  } else {
    NSMutableArray *lines = [NSMutableArray array];
    // (while it is hidden, the same kind of thing found more than once is one line)
    NSCountedSet *times = [NSCountedSet set];
    for (id x in found) {
      NSDictionary *f = [x isKindOfClass:[NSDictionary class]] ? x : @{};
      NSString *t = self.pwShown ? QStr(f[@"shown"]) : QStr(f[@"hidden"]);
      if (self.pwShown || ![times containsObject:t]) [lines addObject:t];
      [times addObject:t];
    }
    // Nothing to name, yet not strong: it is too short, or has too few kinds of characters.
    if (!found.count) [lines addObject:@"Nothing obvious, but a computer can try every combination."];
    NSInteger shownN = lines.count > 4 ? 3 : (NSInteger)lines.count;
    for (NSInteger i = 0; i < shownN; i++) {
      NSString *t = lines[i];
      if (!self.pwShown && [times countForObject:t] > 1) t = [t stringByAppendingFormat:@" (%lu times)", (unsigned long)[times countForObject:t]];
      if (t.length) t = [[[t substringToIndex:1] uppercaseString] stringByAppendingString:[t substringFromIndex:1]];
      QMakeIcon(fb, @"warn", 0, fy, 22);
      NSTextField *ft = QText(fb, t, QF(15, NO), QC(kQInk), 34, fy + 1, fw - 34);
      ft.selectable = NO;
      fy = MAX(NSMaxY(ft.frame), fy + 22) + 12;
    }
    if (lines.count > 4) {
      NSTextField *m = QLine(fb, [NSString stringWithFormat:@"...and %lu more", (unsigned long)lines.count - 3], QF(14, NO), QC(kQText4), 34, fy, fw - 34, NSTextAlignmentLeft);
      fy = NSMaxY(m.frame) + 12;
    }
    fy += 4;
  }
  fy = QWhatToDo(fb, @"Next step:", QStr(r[@"tip"]), 0, fy, fw);
  // both cards are as tall as the taller one needs, and what is under them moves along
  NSView *kc = V[@"checkCard"], *fc = V[@"foundCard"];
  CGFloat need = MAX(PW_CARDS_H, MAX(ry + 8, NSMinY(fb.frame) + fy + 20)), more = need - kc.frame.size.height;
  if (more == 0) return;
  for (NSView *v in self.col.subviews) if (NSMinY(v.frame) > NSMinY(kc.frame)) [v setFrameOrigin:NSMakePoint(NSMinX(v.frame), NSMinY(v.frame) + more)];
  for (NSView *v in @[kc, fc]) [v setFrameSize:NSMakeSize(v.frame.size.width, need)];
  [fb setFrameSize:NSMakeSize(fw, need - NSMinY(fb.frame) - 20)];
  [self endColumn:self.col.frame.size.height + more];
}

// ------------------------------------------------------------------ buttons
// Which box shows (dots, or the text itself); carries nothing from one box to the other.
- (void)pwShowBox:(BOOL)shown {
  self.pwShown = shown;
  self.pwSecure.hidden = shown;
  self.pwPlain.hidden = !shown;
  QButton *b = self.pwViews[@"showBtn"];
  b.title = shown ? [self pwWord:@"hide" or:@"Hide"] : [self pwWord:@"show" or:@"Show"];
  [b setNeedsDisplay:YES];
}

// Show or Hide: what is in the box moves to the other box (the person asked to see it).
- (void)pwSetShown:(BOOL)shown {
  if (shown == self.pwShown || !self.pwSecure) return;
  gByExample = NO;
  NSString *t = [self pwText];
  NSText *ed = [[self pwField] currentEditor];
  NSUInteger at = ed ? NSMaxRange(ed.selectedRange) : 0;
  [self.win makeFirstResponder:nil];
  NSTextField *was = [self pwField];
  was.stringValue = @"";
  if (self.pwEditor) self.pwEditor.string = @"";
  [self pwShowBox:shown];
  NSTextField *now = [self pwField];
  now.stringValue = t;
  if (ed) {
    [self.win makeFirstResponder:now];
    [[now currentEditor] setSelectedRange:NSMakeRange(at, 0)];
  }
  [self pwRender:YES];
}
- (void)pwToggle:(id)s { [self pwSetShown:!self.pwShown]; }

// An example goes into the box at once, shown (it is nobody's password). Whatever was typed is
// emptied first, with what the page said about it, so no piece of it is ever shown. The box is far
// above the examples, so it and its rating are brought into view.
- (void)pwUseExample:(NSInteger)i {
  NSArray *ex = [self.pwInfo[@"examples"] isKindOfClass:[NSArray class]] ? self.pwInfo[@"examples"] : @[];
  if (i < 0 || i >= (NSInteger)ex.count || !self.pwSecure || ![ex[i] isKindOfClass:[NSDictionary class]]) return;
  BOOL byExample = gByExample || !self.pwShown;
  [self.win makeFirstResponder:nil];
  self.pwSecure.stringValue = @"";
  self.pwPlain.stringValue = @"";
  if (self.pwEditor) self.pwEditor.string = @"";
  self.pwLast = nil;
  [self pwShowBox:YES];
  self.pwPlain.stringValue = QStr(ex[i][@"text"]);
  [self pwCap];
  [self pwRender:YES];
  gByExample = byExample;
  [self.win makeFirstResponder:self.pwPlain];   // (all of it selected: what is typed replaces it)
  NSView *c = self.pwViews[@"card"];
  [c scrollRectToVisible:NSInsetRect(c.bounds, 0, -16)];
}
- (void)pwExampleRow:(QRow *)r { [self pwUseExample:r.rowTag]; }

// ------------------------------------------------------------------ tests (QAC_TEST_CONTROL)
- (void)pwTest:(NSString *)cmd {
  if (![self.curPage isEqualToString:@"passwords"]) [self show:@"passwords"];
  if (!self.pwSecure) return;
  if ([cmd hasPrefix:@"pw "]) { [self pwField].stringValue = [cmd substringFromIndex:3]; [self pwCap]; [self pwRender:NO]; }
  else if ([cmd isEqualToString:@"pwshow"]) [self pwSetShown:YES];
  else if ([cmd isEqualToString:@"pwhide"]) [self pwSetShown:NO];
  else if ([cmd isEqualToString:@"pwclear"]) { [self pwField].stringValue = @""; [self pwRender:NO]; }
  else if ([cmd hasPrefix:@"pwexample "]) [self pwUseExample:[[cmd substringFromIndex:10] integerValue]];
}

// For state.txt: what the page shows, never what was typed (only how long it is, and how much
// is in each box, so a test can see the hidden box is emptied).
- (NSString *)pwState {
  NSDictionary *r = self.pwLast;
  NSArray *f = [r[@"found"] isKindOfClass:[NSArray class]] ? r[@"found"] : @[];
  NSMutableArray *ok = [NSMutableArray array];
  for (NSDictionary *k in [r[@"checks"] isKindOfClass:[NSArray class]] ? r[@"checks"] : @[]) if ([k[@"ok"] boolValue]) [ok addObject:QStr(k[@"id"])];
  QPwMeter *m = self.pwViews[@"meter"];
  return [NSString stringWithFormat:@"pw level=%@ label=%@ segments=%.0f len=%lu hiddenbox=%lu shownbox=%lu shown=%d found=%lu ok=%@ lock=%d sign=%@\n",
    QStr(r[@"level"]), QStr(r[@"label"]), m.amount, (unsigned long)[self pwText].length, (unsigned long)self.pwSecure.stringValue.length,
    (unsigned long)self.pwPlain.stringValue.length, self.pwShown, (unsigned long)f.count, [ok componentsJoinedByString:@","],
    [r[@"level"] integerValue] >= 3, ((QPwSign *)self.pwViews[@"sign"]).text ?: @""];
}

@end
