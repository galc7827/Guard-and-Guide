// Computer Check-Up Kit: the update window on a Mac (JavaScript for Automation).
//
//   osascript -l JavaScript window.js PAGE CHOICES STATE PREVIEW SCREEN [MODE [WATCHPID]]
//   or made into an app by osacompile (mac-update/window-app.sh): the same inputs are then the
//   lines of args.txt next to the app. It writes its process number to STATE/pid, and closes
//   when WATCHPID (or, through osascript, its parent process) is gone.
//
// Opens a normal Mac window showing PAGE (window.html) in a WebKit view. CHOICES is the JSON
// from helper.js, or "-" to start on the "Looking for updates" screen and wait for STATE/
// choices.json. STATE is update-mac.sh's working folder; this script and update-mac.sh talk
// through files in it:
//   ready           the page is showing (written here)
//   plan.json       what to do, written here when Start is confirmed
//   stop            "Stop after this one" was pressed (written here)
//   netcheck        the page asks whether there is internet (written here; also in start mode)
//   skip-N          skip task N ("ignore": and do not suggest it again) (written here)
//   quit-N          "Quit it for me" was confirmed for task N (written here)
//   progress.jsonl  one JSON line per event, written by update-mac.sh and passed to the page
// PREVIEW is a PNG file to save a picture of SCREEN (checking, choose, confirm, work or done)
// to, then quit; "-" for the real thing. Nothing here runs a command other than screencapture
// for a preview, and nothing from the Mac is put into the page except as JSON data.
//
// MODE "start" shows the start window (start.html) instead: CHOICES is then the JSON about
// this Mac (shown at once), and the window does several steps one after the other, each
// ended by an "end" line in progress.jsonl. Files in STATE, besides those above:
//   plan.txt   a step was chosen (written here, one line each, no JSON): the phase (pre, post
//              or update), the owner, the nickname, then one line per note
//   open       "Open the report" was pressed
//   stop       also written in this mode (the page then waits for the "end" line)
// assess-mac.sh reads and removes plan.txt and open, and does the work.
ObjC.import('Cocoa');
ObjC.import('WebKit');
ObjC.import('stdlib');

// As an app: the lines of args.txt in the folder the app is in.
function appArgs() {
  try {
    var dir = ObjC.unwrap($.NSBundle.mainBundle.bundlePath.stringByDeletingLastPathComponent);
    var t = $.NSString.stringWithContentsOfFileEncodingError($(dir + '/args.txt'), $.NSUTF8StringEncoding, $());
    if (!t || t.isNil()) return [];
    var lines = ObjC.unwrap(t).split('\n');
    if (lines.length && lines[lines.length - 1] === '') lines.pop();
    return lines;
  } catch (e) { return []; }
}

function run(argv) {
  // As an app it has no place to write messages to, so they go to STATE/window.log (through
  // osascript, the script that started it sends them there).
  var AS_APP = false;
  if (!argv || !argv.length) { argv = appArgs(); AS_APP = true; }
  var PAGE = String(argv[0] || ''), CHOICES = String(argv[1] || '-'), STATE = String(argv[2] || ''), PREVIEW = String(argv[3] || '-'), SCREEN = String(argv[4] || 'choose'), MODE = String(argv[5] || 'update');
  var START = MODE === 'start';
  var WATCH = parseInt(String(argv[6] || ''), 10) || 0;
  if (PREVIEW === '-') PREVIEW = '';
  var LS = String.fromCharCode(0x2028), PS = String.fromCharCode(0x2029);
  var SEPARATORS = new RegExp('[' + LS + PS + ']', 'g');

  function readFile(p) {
    var s = $.NSString.stringWithContentsOfFileEncodingError($(p), $.NSUTF8StringEncoding, $());
    return s && !s.isNil() ? ObjC.unwrap(s) : null;
  }
  function writeFile(p, text) { return !!$(text).writeToFileAtomicallyEncodingError($(p), true, $.NSUTF8StringEncoding, $()); }
  function fileExists(p) { return !!$.NSFileManager.defaultManager.fileExistsAtPath($(p)); }
  // Text for a JavaScript string or value: line and paragraph separators break older WebKit.
  function jsSafe(t) { return String(t).replace(SEPARATORS, function (c) { return c === LS ? '\\u2028' : '\\u2029'; }); }
  function log(t) {
    if (!AS_APP) { console.log(String(t)); return; }
    try {
      var h = $.NSFileHandle.fileHandleForWritingAtPath($(STATE + '/window.log'));
      if (!h || h.isNil()) { writeFile(STATE + '/window.log', String(t) + '\n'); return; }
      h.seekToEndOfFile; h.writeData($(String(t) + '\n').dataUsingEncoding($.NSUTF8StringEncoding)); h.closeFile;
    } catch (e) {}
  }

  var html = readFile(PAGE);
  if (!html) { log('Cannot read ' + PAGE); $.exit(1); }
  // As an app, only where WebKit can ignore a wrong "covered" report (see below); elsewhere the
  // script that opened it uses osascript instead, which does not get such reports.
  if (AS_APP && !$.WKWebView.instancesRespondToSelector('_setWindowOcclusionDetectionEnabled:')) {
    log('This macOS cannot show the window as an app.');
    $.exit(3);
  }
  var data = CHOICES !== '-' ? readFile(CHOICES) : null;
  if (CHOICES !== '-' && (!data || data.charAt(0) !== '{')) { log('Cannot read ' + CHOICES); $.exit(1); }

  writeFile(STATE + '/pid', String($.NSProcessInfo.processInfo.processIdentifier) + '\n');
  var app = $.NSApplication.sharedApplication;
  app.setActivationPolicy($.NSApplicationActivationPolicyRegular);

  var working = false, quitting = false, quitAfterEnd = false, ended = false, lastSeq = 0, lastTitle = '', linesDone = 0, choicesSent = !!data, pageReady = false;
  var win = null, web = null;

  function evalJs(code) {
    // A completion handler must be given: WebKit calls it even when it is not wanted.
    try { web.evaluateJavaScriptCompletionHandler($(code), function (r, e) {}); } catch (e) { log('evaluate: ' + e); }
  }
  function quit(code) {
    quitting = true;
    try { if (win) win.orderOut(null); } catch (e) {}
    $.exit(code || 0);
  }
  // The window's close button, Command-W and Command-Q: not while updates are running.
  function closeRequest() {
    if (working && !ended) { evalJs('window.CK && CK.busy()'); return false; }
    quit(0);
    return true;
  }

  // Messages from the page: ready, start (with the plan), cancel, stop, close, netcheck, skip, quit. They come as
  // script messages, and also in the page title for WebKit versions that do not deliver them.
  function onMessage(m) {
    if (!m || typeof m !== 'object') return;
    var seq = Number(m.seq) || 0;
    if (seq && seq <= lastSeq) return;
    if (seq) lastSeq = seq;
    if (m.type === 'ready') {
      pageReady = true;
      writeFile(STATE + '/ready', '');
      if (PREVIEW) previewNext();
    } else if (START && m.type === 'start' && m.plan && typeof m.plan === 'object' && (!working || ended) && !PREVIEW) {
      var lines = planLines(m.plan);
      if (!lines) return;
      working = true;
      ended = false;
      writeFile(STATE + '/plan.txt.tmp', lines.join('\n') + '\n');
      $.NSFileManager.defaultManager.moveItemAtPathToPathError($(STATE + '/plan.txt.tmp'), $(STATE + '/plan.txt'), $());
      try { win.standardWindowButton($.NSWindowCloseButton).enabled = false; } catch (e) {}
    } else if (m.type === 'netcheck' && !PREVIEW) {
      writeFile(STATE + '/netcheck', '');
    } else if (!START && (m.type === 'skip' || m.type === 'quit') && working && !PREVIEW) {
      var n = Number(m.i);
      if (n >= 0 && n < 1000 && n === Math.floor(n)) writeFile(STATE + '/' + m.type + '-' + n, m.type === 'skip' && m.ignore === true ? 'ignore\n' : m.type + '\n');
    } else if (START && m.type === 'open' && !PREVIEW) {
      writeFile(STATE + '/open', '');
    } else if (START && m.type === 'stop' && working && !ended) {
      if (m.quit) quitAfterEnd = true;
      writeFile(STATE + '/stop', '');
    } else if (m.type === 'start' && m.plan && typeof m.plan === 'object' && !working && !PREVIEW) {
      working = true;
      writeFile(STATE + '/plan.json.tmp', JSON.stringify(m.plan));
      $.NSFileManager.defaultManager.moveItemAtPathToPathError($(STATE + '/plan.json.tmp'), $(STATE + '/plan.json'), $());
      try { win.standardWindowButton($.NSWindowCloseButton).enabled = false; } catch (e) {}
    } else if (m.type === 'stop' && working) {
      writeFile(STATE + '/stop', '');
    } else if ((m.type === 'cancel' && !working) || (m.type === 'close' && (!working || ended))) {
      quit(0);
    }
  }

  // The lines of plan.txt for a step chosen in the start window: nothing but plain text, no
  // control characters, and only the three phases.
  function planField(v, max) { return String(v === null || v === undefined ? '' : v).replace(/[\u0000-\u001f\u007f\u2028\u2029]/g, ' ').replace(/^\s+|\s+$/g, '').slice(0, max); }
  function planLines(p) {
    var phase = String(p.phase);
    if (phase !== 'pre' && phase !== 'post' && phase !== 'update') return null;
    var out = [phase, planField(p.owner, 80), planField(p.nickname, 80)];
    if (phase === 'post' && p.notes && p.notes.length !== undefined) {
      for (var i = 0; i < p.notes.length && i < 30; i++) {
        var n = planField(p.notes[i], 300);
        if (n) out.push(n);
      }
    }
    return out;
  }

  var handlerClass = 'CKUpdateMessageHandler';
  var handlerDef = {
    name: handlerClass, superclass: 'NSObject', protocols: ['WKScriptMessageHandler'],
    methods: {
      'userContentController:didReceiveScriptMessage:': {
        types: ['void', ['id', 'id']],
        implementation: function (controller, message) {
          try { onMessage(ObjC.deepUnwrap(message.body)); } catch (e) { log('message: ' + e); }
        }
      }
    }
  };
  // Some macOS versions do not know the protocol by name; the method is enough.
  try { ObjC.registerSubclass(handlerDef); } catch (e) { delete handlerDef.protocols; ObjC.registerSubclass(handlerDef); }
  ObjC.registerSubclass({
    name: 'CKUpdateWindowTarget', superclass: 'NSObject',
    methods: {
      'closeRequest:': { types: ['void', ['id']], implementation: function (sender) { closeRequest(); } },
      'windowShouldClose:': { types: ['bool', ['id']], implementation: function (sender) { return closeRequest(); } }
    }
  });
  var target = $.CKUpdateWindowTarget.alloc.init;

  // ---------------------------------------------------------------- menus
  function item(title, action, key, tgt) {
    var mi = $.NSMenuItem.alloc.initWithTitleActionKeyEquivalent($(title), action, $(key || ''));
    if (tgt) mi.target = tgt;
    return mi;
  }
  var bar = $.NSMenu.alloc.init;
  var appMenu = $.NSMenu.alloc.init;
  appMenu.addItem(item('Hide', 'hide:', 'h'));
  appMenu.addItem($.NSMenuItem.separatorItem);
  appMenu.addItem(item('Quit', 'closeRequest:', 'q', target));
  var editMenu = $.NSMenu.alloc.initWithTitle($('Edit'));
  editMenu.addItem(item('Cut', 'cut:', 'x'));
  editMenu.addItem(item('Copy', 'copy:', 'c'));
  editMenu.addItem(item('Paste', 'paste:', 'v'));
  editMenu.addItem(item('Select All', 'selectAll:', 'a'));
  var winMenu = $.NSMenu.alloc.initWithTitle($('Window'));
  winMenu.addItem(item('Minimize', 'performMiniaturize:', 'm'));
  winMenu.addItem(item('Close', 'closeRequest:', 'w', target));
  [appMenu, editMenu, winMenu].forEach(function (menu) {
    var top = $.NSMenuItem.alloc.init;
    top.submenu = menu;
    bar.addItem(top);
  });
  app.mainMenu = bar;

  // A Dock icon like the page's: a blue tile with a white check-up line.
  try {
    var icon = $.NSImage.alloc.initWithSize($.NSMakeSize(256, 256));
    icon.lockFocus;
    var tile = $.NSBezierPath.bezierPathWithRoundedRectXRadiusYRadius($.NSMakeRect(16, 16, 224, 224), 52, 52);
    var grad = $.NSGradient.alloc.initWithStartingColorEndingColor(
      $.NSColor.colorWithSRGBRedGreenBlueAlpha(0.23, 0.51, 0.96, 1), $.NSColor.colorWithSRGBRedGreenBlueAlpha(0.11, 0.31, 0.85, 1));
    grad.drawInBezierPathAngle(tile, -70);
    var line = $.NSBezierPath.bezierPath;
    line.moveToPoint($.NSMakePoint(56, 124));
    line.lineToPoint($.NSMakePoint(96, 124));
    line.lineToPoint($.NSMakePoint(116, 168));
    line.lineToPoint($.NSMakePoint(142, 84));
    line.lineToPoint($.NSMakePoint(162, 124));
    line.lineToPoint($.NSMakePoint(200, 124));
    line.lineWidth = 16;
    line.lineCapStyle = 1;
    line.lineJoinStyle = 1;
    $.NSColor.whiteColor.setStroke;
    line.stroke;
    icon.unlockFocus;
    app.applicationIconImage = icon;
  } catch (e) {}

  // --------------------------------------------------------------- window
  var screen = $.NSScreen.mainScreen.visibleFrame;
  var w = Math.min(START ? 1000 : 1140, screen.size.width - 40), h = Math.min(START ? 780 : 790, screen.size.height - 40);
  // Titled, closable, minimizable and resizable; the title bar is white like the page header.
  win = $.NSWindow.alloc.initWithContentRectStyleMaskBackingDefer($.NSMakeRect(0, 0, w, h), 1 | 2 | 4 | 8, 2, false);
  win.title = START ? 'Computer Check-Up' : 'Update and clean up';
  win.releasedWhenClosed = false;
  win.contentMinSize = START ? $.NSMakeSize(820, 600) : $.NSMakeSize(900, 600);
  win.backgroundColor = $.NSColor.whiteColor;
  win.delegate = target;
  try { win.titlebarAppearsTransparent = true; win.titleVisibility = 1; } catch (e) {}
  try { win.titlebarSeparatorStyle = 1; } catch (e) {}
  try { win.appearance = $.NSAppearance.appearanceNamed($.NSAppearanceNameAqua); } catch (e) {}

  var config = $.WKWebViewConfiguration.alloc.init;
  var ucc = $.WKUserContentController.alloc.init;
  var boot = data ? 'window.CK_DATA = ' + jsSafe(data) + ';' : 'window.CK_WAIT = true;';
  ucc.addUserScript($.WKUserScript.alloc.initWithSourceInjectionTimeForMainFrameOnly($(boot), 0, true));
  ucc.addScriptMessageHandlerName($[handlerClass].alloc.init, $('checkup'));
  config.userContentController = ucc;
  web = $.WKWebView.alloc.initWithFrameConfiguration($.NSMakeRect(0, 0, w, h), config);
  web.autoresizingMask = 2 | 16;
  // macOS sometimes reports an app's new window as covered although it is in front (seen when
  // it is opened as an app); WebKit then treats the page as hidden and draws nothing. WebKit is
  // told to ignore that report (as an app, run() checked that it can be).
  try { if (web.respondsToSelector('_setWindowOcclusionDetectionEnabled:')) web._setWindowOcclusionDetectionEnabled(false); } catch (e) {}
  try { web.setValueForKey(false, 'drawsBackground'); } catch (e) {}
  win.contentView = web;
  web.loadHTMLStringBaseURL($(html), $());
  win.center;
  win.makeKeyAndOrderFront(null);
  app.activateIgnoringOtherApps(true);

  // ------------------------------------------------------------- previews
  var previewStep = 0, previewAt = 0, previewDone = false;
  function previewNext() {
    if (previewStep) return;
    previewStep = 1;
    if (SCREEN !== 'choose') evalJs('CK.preview(' + JSON.stringify(SCREEN) + ')');
    previewAt = Date.now() + 1500;
  }
  function savePreview() {
    previewStep = 2;
    // A picture of the whole window, frame included; if macOS refuses, the page alone.
    try {
      var task = $.NSTask.launchedTaskWithLaunchPathArguments($('/usr/sbin/screencapture'), $(['-x', '-o', '-l' + win.windowNumber, PREVIEW]));
      task.waitUntilExit;
    } catch (e) { log('screencapture: ' + e); }
    var size = 0;
    try { size = ObjC.deepUnwrap($.NSFileManager.defaultManager.attributesOfItemAtPathError($(PREVIEW), $())).NSFileSize || 0; } catch (e) {}
    if (size > 20000) { previewDone = true; return; }
    try {
      web.takeSnapshotWithConfigurationCompletionHandler($.WKSnapshotConfiguration.alloc.init, function (img, err) {
        try {
          var rep = $.NSBitmapImageRep.imageRepWithData(img.TIFFRepresentation);
          rep.representationUsingTypeProperties(4, $()).writeToFileAtomically($(PREVIEW), true);
        } catch (e) { log('snapshot: ' + e); }
        previewDone = true;
      });
    } catch (e) { log('snapshot: ' + e); previewDone = true; }
    previewAt = Date.now() + 8000;
  }

  // ----------------------------------------------------------- the loop
  // The script that opened this is gone: WATCHPID, or (through osascript) the parent process.
  var parentGone = function () { return false; };
  try {
    if (WATCH) {
      ObjC.bindFunction('kill', ['int', ['int', 'int']]);
      parentGone = function () { return $.kill(WATCH, 0) !== 0; };
    } else {
      ObjC.bindFunction('getppid', ['int', []]);
      parentGone = function () { return $.getppid() === 1; };
    }
  } catch (e) {}
  // The page's web process can end (macOS may end it, or it can fail); the page is then blank.
  // It is loaded again and given everything from the start. (WebKit's own process number for
  // the page; where it cannot be read, nothing is done.)
  var webPid = 0, nextWebCheck = 0;
  function webGone() {
    var p;
    try { p = Number(ObjC.unwrap(web.valueForKey('_webProcessIdentifier'))) || 0; } catch (e) { return false; }
    if (p) { webPid = p; return false; }
    return webPid !== 0;
  }
  function reloadPage() {
    log('The page stopped (its web process ended); loading it again.');
    webPid = 0; pageReady = false; linesDone = 0; lastSeq = 0; lastTitle = ''; choicesSent = !!data;
    web.loadHTMLStringBaseURL($(html), $());
  }

  function tick() {
    if (Date.now() >= nextWebCheck) {
      nextWebCheck = Date.now() + 1000;
      if (webGone()) { reloadPage(); return; }
    }
    // A message in the title, if script messages did not arrive (the start page puts its last
    // few there as a list; seen ones are passed over by their numbers).
    try {
      var t = ObjC.unwrap(web.title);
      if (typeof t === 'string' && t !== lastTitle) {
        lastTitle = t;
        if (t.indexOf('CKMSG ') === 0) {
          var got = JSON.parse(t.slice(6));
          if (Object.prototype.toString.call(got) === '[object Array]') got.forEach(function (one) { onMessage(one); });
          else onMessage(got);
        }
      }
    } catch (e) {}
    if (PREVIEW) {
      if (previewStep === 1 && Date.now() >= previewAt) savePreview();
      else if (previewStep === 2 && (previewDone || Date.now() >= previewAt)) quit(0);
      return;
    }
    // New lines from update-mac.sh, once the page can take them (earlier ones wait).
    var text = pageReady ? readFile(STATE + '/progress.jsonl') : null;
    if (text) {
      var lines = text.split('\n'), i, line, msg;
      // The last piece may be half written; it is read next time.
      for (i = linesDone; i < lines.length - 1; i++) {
        line = lines[i];
        linesDone = i + 1;
        if (!line) continue;
        msg = null;
        try { msg = JSON.parse(line); } catch (e) { continue; }
        if (msg.t === 'choices') {
          if (!choicesSent) {
            var c = readFile(STATE + '/choices.json');
            if (c && c.charAt(0) === '{') { choicesSent = true; evalJs('CK.load(' + jsSafe(c) + ')'); }
          }
          continue;
        }
        if (msg.t === 'tasks') working = true;
        if (msg.t === 'end') {
          ended = true;
          try { win.standardWindowButton($.NSWindowCloseButton).enabled = true; } catch (e) {}
          if (START) {
            // A step is over: close if that was asked, else come back to the front (the update
            // window was in front of this one).
            if (quitAfterEnd) quit(0);
            try { app.activateIgnoringOtherApps(true); win.makeKeyAndOrderFront(null); } catch (e) {}
          }
        }
        evalJs('CK.onLine(' + jsSafe(JSON.stringify(line)) + ')');
      }
    }
    // update-mac.sh is gone (Start Check-Up was quit, or Terminal closed): say so, and allow closing.
    if (parentGone()) {
      if (START) quit(0);
      else if (working && !ended) {
        ended = true;
        evalJs('CK.onLine(' + JSON.stringify('{"t":"end","lost":true}') + ')');
        try { win.standardWindowButton($.NSWindowCloseButton).enabled = true; } catch (e) {}
      } else if (!working) quit(0);
    }
  }

  var MASK = Math.pow(2, 53) - 1, nextTick = 0;
  while (!quitting) {
    var ev = app.nextEventMatchingMaskUntilDateInModeDequeue(MASK, $.NSDate.dateWithTimeIntervalSinceNow(0.05), $.NSDefaultRunLoopMode, true);
    if (ev && !ev.isNil()) app.sendEvent(ev);
    if (Date.now() >= nextTick) {
      nextTick = Date.now() + 200;
      tick();
    }
    // The window was closed some other way (it cannot be while working).
    if (!win.isVisible && !win.isMiniaturized && !app.isHidden && !PREVIEW && (!working || ended)) quit(0);
  }
}
