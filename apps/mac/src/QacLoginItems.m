// Guard & Guide for Mac: the list "Open at Login" (System Settings, General, Login Items), for the update step, so that a
// removed app does not stay in it. Read and changed in the one way that works from macOS 10.12 on and asks for nothing.
//
//   "Guard and Guide" --login-items find APP...      prints the items that open one of these apps, or something in it, one per line
//   "Guard and Guide" --login-items remove ITEM...   takes out those of them (as find printed them) that now lead nowhere or into
//                                                    the Trash; one that leads to anything else stays
//
// Exit 0; 1 when one that should go is still there; 2 when it cannot be done.
#import "Qac.h"
#include <sys/stat.h>

// Where an item leads, or nil. No disk is connected for this, and nothing is asked.
static NSString *ItemPath(LSSharedFileListItemRef it) {
  NSURL *u = CFBridgingRelease(LSSharedFileListItemCopyResolvedURL(it, kLSSharedFileListNoUserInteraction | kLSSharedFileListDoNotMountVolumes, NULL));
  return u.isFileURL ? u.path : nil;
}

// What tells an item from the others: its number, and its name (a number alone could be another one's by now).
static NSString *ItemMark(LSSharedFileListItemRef it) {
  NSString *n = CFBridgingRelease(LSSharedFileListItemCopyDisplayName(it));
  return [NSString stringWithFormat:@"%u %@", (unsigned)LSSharedFileListItemGetID(it),
    [[(n ? n : @"") componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"\n\r\t"]] componentsJoinedByString:@" "]];
}

// Whether a path is this app or in it: by the folder itself, not by how its path is written.
static BOOL IsIn(NSString *path, NSString *app) {
  struct stat a, b;
  if (![app.pathExtension.lowercaseString isEqualToString:@"app"] || stat(app.fileSystemRepresentation, &a) != 0) return NO;
  for (NSString *x = path; x.length > 1; x = x.stringByDeletingLastPathComponent)
    if (stat(x.fileSystemRepresentation, &b) == 0 && a.st_dev == b.st_dev && a.st_ino == b.st_ino) return YES;
  return NO;
}

static BOOL IsGone(NSString *path) {
  return !path.length || ![[NSFileManager defaultManager] fileExistsAtPath:path] ||
    [path.pathComponents containsObject:@".Trash"] || [path.pathComponents containsObject:@".Trashes"];
}

int QLoginItems(int argc, const char *argv[]) {
  @autoreleasepool {
    BOOL find = argc > 3 && strcmp(argv[2], "find") == 0;
    if (!find && !(argc > 3 && strcmp(argv[2], "remove") == 0)) return 2;
    NSMutableArray *args = [NSMutableArray array];
    for (int i = 3; i < argc; i++) { NSString *a = [NSString stringWithUTF8String:argv[i]]; if (a.length) [args addObject:a]; }
    // (What is taken out is gone from the list a moment later: it is read again until it is.)
    for (int round = 0; round < 15; round++) {
      LSSharedFileListRef list = LSSharedFileListCreate(NULL, kLSSharedFileListSessionLoginItems, NULL);
      if (!list) return 2;
      BOOL left = NO;
      for (id x in (NSArray *)CFBridgingRelease(LSSharedFileListCopySnapshot(list, NULL))) {
        LSSharedFileListItemRef it = (__bridge LSSharedFileListItemRef)x;
        NSString *path = ItemPath(it);
        if (find) {
          for (NSString *a in args) if (path && IsIn(path, a)) { printf("%s\n", ItemMark(it).UTF8String); break; }
        } else if ([args containsObject:ItemMark(it)] && IsGone(path)) {
          left = YES;
          if (round % 5 == 0) LSSharedFileListItemRemove(list, it);
        }
      }
      CFRelease(list);
      if (find || !left) return 0;
      [NSThread sleepForTimeInterval:0.2];
    }
    return 1;
  }
}
