// Guard & Guide for Mac: runs the update step's and the check's small JavaScript programs in the app's
// own JavaScriptCore, for Macs where JavaScript for Automation (osascript -l JavaScript) cannot
// start. On some older Macs a newer iPhone and iPad support (MobileDevice) installed by a later
// Apple update stops the JavaScript scripting part of macOS from loading at all; JavaScriptCore,
// which the app uses for its report, is not affected.
//
//   "Guard and Guide" --run-js NAME ARGS...
//
// NAME picks one of the app's own programs (never a file from elsewhere): helper
// (collect/mac-update/helper.js) or extensions (collect/mac-update/extensions.js); "check" only
// says ok. The program gets a QacHost object with the few file functions it needs (the same as
// its JXA branch), then its main(argv) (or run(argv)) is called and what it returns is printed.
// Exit 0 when it ran, 1 when it threw, 2 when it could not be loaded.
#import <Foundation/Foundation.h>
#import <JavaScriptCore/JavaScriptCore.h>
#include <sys/stat.h>
#include <stdbool.h>
#include <string.h>

static void QHostErr(NSString *s) {
  NSData *d = [[s stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding];
  [[NSFileHandle fileHandleWithStandardError] writeData:d];
}

// Size and kind of a file, not following a last link (as NSFileManager attributesOfItemAtPath).
static NSDictionary *QHostAttrs(NSString *p) {
  if (!p.length) return nil;
  NSDictionary *a = [[NSFileManager defaultManager] attributesOfItemAtPath:p error:nil];
  if (!a) return nil;
  id type = a[NSFileType], size = a[NSFileSize];
  return @{ @"NSFileType": [type isKindOfClass:[NSString class]] ? type : @"",
            @"NSFileSize": [size isKindOfClass:[NSNumber class]] ? size : @0 };
}

static void QHostInstall(JSContext *c) {
  JSValue *h = [JSValue valueWithNewObjectInContext:c];
  h[@"attrs"] = ^id(NSString *p) {
    NSDictionary *a = QHostAttrs(p);
    return a ? a : [NSNull null];
  };
  h[@"readText"] = ^id(NSString *p, NSNumber *max) {
    NSDictionary *a = QHostAttrs(p);
    double lim = [max isKindOfClass:[NSNumber class]] && max.doubleValue > 0 ? max.doubleValue : 33554432.0;
    if (!a || [a[@"NSFileSize"] doubleValue] > lim) return [NSNull null];
    NSString *s = [NSString stringWithContentsOfFile:p encoding:NSUTF8StringEncoding error:nil];
    return s ? s : [NSNull null];
  };
  h[@"exists"] = ^bool(NSString *p) {
    return p.length && [[NSFileManager defaultManager] fileExistsAtPath:p];
  };
  h[@"listDir"] = ^NSArray *(NSString *p) {
    NSArray *a = p.length ? [[NSFileManager defaultManager] contentsOfDirectoryAtPath:p error:nil] : nil;
    return a ? a : @[];
  };
  // The first of KEYS that is a non-empty string in the property list at P, or "".
  h[@"plistString"] = ^NSString *(NSString *p, NSArray *keys) {
    if (!p.length || ![keys isKindOfClass:[NSArray class]]) return @"";
    NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:p];
    if (![d isKindOfClass:[NSDictionary class]]) return @"";
    for (id k in keys) {
      if (![k isKindOfClass:[NSString class]]) continue;
      id v = d[k];
      if ([v isKindOfClass:[NSString class]] && [(NSString *)v length]) return v;
    }
    return @"";
  };
  h[@"writeText"] = ^bool(NSString *p, NSString *t) {
    if (!p.length || ![t isKindOfClass:[NSString class]]) return false;
    return [t writeToFile:p atomically:YES encoding:NSUTF8StringEncoding error:nil];
  };
  h[@"env"] = ^NSString *(NSString *n) {
    NSString *v = n.length ? [NSProcessInfo processInfo].environment[n] : nil;
    return v ? v : @"";
  };
  c[@"QacHost"] = h;
}

int QRunJsHost(int argc, const char *argv[]) {
  @autoreleasepool {
    if (argc < 3) { QHostErr(@"usage: --run-js NAME ARGS..."); return 2; }
    NSString *name = [NSString stringWithUTF8String:argv[2]];
    if ([name isEqualToString:@"check"]) {
      // The engine runs, and yes/no from the file functions arrive as true/false (not 1/0).
      JSContext *c = [[JSContext alloc] init];
      QHostInstall(c);
      BOOL ok = [[c evaluateScript:@"[1, 2].map(function (x) { return x + 1; }).join(',') === '2,3' && QacHost.exists('/') === true && QacHost.exists('') === false"] toBool];
      printf("%s\n", ok ? "ok" : "broken");
      return ok ? 0 : 2;
    }
    NSDictionary *files = @{ @"helper": @"collect/mac-update/helper.js",
                             @"extensions": @"collect/mac-update/extensions.js" };
    NSString *rel = files[name];
    NSString *res = [[NSBundle mainBundle] resourcePath];
    if (!rel || !res.length) { QHostErr(@"unknown program"); return 2; }
    NSString *path = [res stringByAppendingPathComponent:rel];
    NSString *src = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
    if (!src.length) { QHostErr([@"cannot read " stringByAppendingString:rel]); return 2; }

    NSMutableArray *args = [NSMutableArray array];
    for (int i = 3; i < argc; i++) {
      NSString *a = [NSString stringWithUTF8String:argv[i]];
      [args addObject:a ? a : @""];
    }
    JSContext *c = [[JSContext alloc] init];
    __block NSString *thrown = nil;
    c.exceptionHandler = ^(JSContext *cx, JSValue *ex) {
      JSValue *m = ex[@"message"];
      thrown = (m && !m.isUndefined && !m.isNull) ? [m toString] : [ex toString];
      if (!thrown.length) thrown = @"error";
    };
    QHostInstall(c);
    [c evaluateScript:src withSourceURL:[NSURL fileURLWithPath:path]];
    if (thrown) { QHostErr(thrown); return 2; }
    // main(argv) returns the whole text (helper.js); run(argv) is what JXA would call.
    NSString *fname = nil;
    for (NSString *f in @[ @"main", @"run" ]) {
      if ([[[c evaluateScript:[@"typeof " stringByAppendingString:f]] toString] isEqualToString:@"function"]) { fname = f; break; }
    }
    if (!fname) { QHostErr(@"the program has no main or run"); return 2; }
    JSValue *r = [c[fname] callWithArguments:@[args]];
    if (thrown) { QHostErr(thrown); return 1; }
    if (r && !r.isUndefined && !r.isNull) {
      NSString *s = [r toString];
      NSData *d = [s dataUsingEncoding:NSUTF8StringEncoding];
      if (d.length) [[NSFileHandle fileHandleWithStandardOutput] writeData:d];
    }
    return 0;
  }
}
