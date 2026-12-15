-- Computer Check-Up Kit: the check-up window on a Mac (AppleScriptObjC, OS X 10.10 or later).
--
--   osacompile -o "DIR/Computer Check-Up.app" start-window.applescript; open -W -n that app
--     (its inputs are the lines of DIR/args.txt: PAGE DATA STATE PREVIEW SCREEN WATCHPID)
--   osascript -l AppleScript start-window.applescript PAGE DATA STATE PREVIEW SCREEN
--
-- The same window as window.js in "start" mode, with the same files in STATE (see there).
-- assess-mac.sh makes it into an app on the Mac itself, so that it runs as its own app named
-- "Computer Check-Up" (in the menu bar and the Dock) on any macOS version and either chip. It
-- also works where "osascript -l JavaScript" cannot start: on some older macOS versions that
-- loads Apple's part for iPhones and iPads (MobileDevice), and a copy of that part made for a
-- newer macOS stops it from loading at all. AppleScript does not load that part.
-- How this differs from window.js: the page's messages come only through its title (the page
-- keeps its last few messages there, so none is missed between two looks), and while a step
-- runs the close button and the Close and Quit menu items are turned off instead of asking.
-- It writes its process number to STATE/pid, and closes when the script that started it
-- (WATCHPID, or else its parent process) is gone. The only commands run are /bin/kill -0 or
-- /bin/ps for that and, for a preview, /usr/sbin/screencapture. Nothing from the Mac is put into
-- the page except as JSON.

use AppleScript version "2.4"
use framework "Foundation"
use framework "AppKit"
use framework "WebKit"
use scripting additions

property stateDir : ""
property previewPath : ""
property screenName : "choose"
property theApp : missing value
property theWin : missing value
property theWeb : missing value
property closeItem : missing value
property quitItem : missing value
property working : false
property ended : false
property quitting : false
property quitAfterEnd : false
property pageReady : false
property lastSeq : 0
property lastTitle : ""
property linesDone : 0
property previewStep : 0
property previewAt : 0
property nextParentCheck : 0
property myPid : 0
property watchPid : 0

on run argv
  set args to {}
  set asApp to false
  try
    if (class of argv) is list then set args to argv
  end try
  if (count of args) is 0 then
    set args to my appArgs()
    set asApp to true
  end if
  -- As an app, only where WebKit can ignore a wrong "covered" report (see makeWindow); elsewhere
  -- the script that opened it uses osascript instead, which does not get such reports.
  if asApp and not ((current application's WKWebView's instancesRespondToSelector:"_setWindowOcclusionDetectionEnabled:") as boolean) then return ""
  if (count of args) < 3 then error "Usage: osascript start-window.applescript PAGE DATA STATE [PREVIEW SCREEN WATCHPID]" number 1
  set pagePath to item 1 of args
  set dataPath to item 2 of args
  set stateDir to item 3 of args
  if (count of args) > 3 then set previewPath to item 4 of args
  if previewPath is "-" then set previewPath to ""
  if (count of args) > 4 then set screenName to item 5 of args
  if (count of args) > 5 then
    try
      set watchPid to (item 6 of args) as integer
    end try
  end if
  set html to my readFile(pagePath)
  if html is missing value then error "Cannot read " & pagePath number 1
  set pageData to my readFile(dataPath)
  if pageData is missing value then error "Cannot read " & dataPath number 1
  if not ((pageData's hasPrefix:"{") as boolean) then error "Cannot read " & dataPath number 1
  set myPid to (current application's NSProcessInfo's processInfo()'s processIdentifier()) as integer
  my writeFile(stateDir & "/pid", (myPid as text) & linefeed)
  set theApp to current application's NSApplication's sharedApplication()
  theApp's setActivationPolicy:0
  my makeMenus()
  my makeIcon()
  my makeWindow(html, pageData)
  my runLoop()
  return ""
end run

-- As an app: the lines of args.txt in the folder the app is in.
on appArgs()
  try
    set appPath to current application's NSString's stringWithString:(POSIX path of (path to me))
    set t to my readFile(((appPath's stringByStandardizingPath()'s stringByDeletingLastPathComponent()) as text) & "/args.txt")
    if t is missing value then return {}
    set out to {}
    repeat with ln in ((t's componentsSeparatedByString:linefeed) as list)
      set end of out to (contents of ln)
    end repeat
    if out is not {} and (item -1 of out) is "" then set out to items 1 thru -2 of out
    return out
  end try
  return {}
end appArgs

-- ------------------------------------------------------------------ files and text

on readFile(p)
  return current application's NSString's stringWithContentsOfFile:p encoding:4 |error|:(missing value)
end readFile

on writeFile(p, t)
  set s to current application's NSString's stringWithString:t
  return (s's writeToFile:p atomically:true encoding:4 |error|:(missing value)) as boolean
end writeFile

-- Text for a JavaScript string or value: line and paragraph separators break older WebKit.
on jsSafe(t)
  set s to current application's NSString's stringWithString:t
  set s to s's stringByReplacingOccurrencesOfString:(character id 8232) withString:"\\u2028"
  set s to s's stringByReplacingOccurrencesOfString:(character id 8233) withString:"\\u2029"
  return s as text
end jsSafe

-- A JavaScript expression for the text t: ["..."][0], made by the JSON writer.
on jsString(t)
  set arr to current application's NSArray's arrayWithObject:t
  set d to current application's NSJSONSerialization's dataWithJSONObject:arr options:0 |error|:(missing value)
  set s to current application's NSString's alloc()'s initWithData:d encoding:4
  return (my jsSafe(s)) & "[0]"
end jsString

on parseJSON(t)
  try
    set d to (current application's NSString's stringWithString:t)'s dataUsingEncoding:4
    return current application's NSJSONSerialization's JSONObjectWithData:d options:0 |error|:(missing value)
  end try
  return missing value
end parseJSON

on isKind(v, cls)
  if v is missing value then return false
  try
    return (v's isKindOfClass:cls) as boolean
  end try
  return false
end isKind

-- A JSON value as text, like JavaScript's String(), with null as "".
on strOf(v)
  if v is missing value then return ""
  try
    if class of v is text then return v
  end try
  if my isKind(v, current application's NSNull) then return ""
  if my isKind(v, current application's NSString) then return v as text
  try
    return (v's |description|()) as text
  end try
  return ""
end strOf

on numOf(v)
  try
    if my isKind(v, current application's NSNumber) or my isKind(v, current application's NSString) then return (v's doubleValue()) as real
  end try
  return 0
end numOf

on truthy(v)
  if v is missing value then return false
  if my isKind(v, current application's NSNull) then return false
  try
    return (v's boolValue()) as boolean
  end try
  return false
end truthy

on nowSecs()
  return (current application's NSDate's timeIntervalSinceReferenceDate()) as real
end nowSecs

-- ------------------------------------------------------------------ the plan

-- One field of plan.txt: plain text, no control characters, at most maxLen characters.
on planField(v, maxLen)
  set s to current application's NSString's stringWithString:(my strOf(v))
  set s to s's stringByReplacingOccurrencesOfString:"[\\x00-\\x1f\\x7f\\u2028\\u2029]" withString:" " options:1024 range:{0, (s's |length|())}
  set s to s's stringByTrimmingCharactersInSet:(current application's NSCharacterSet's whitespaceAndNewlineCharacterSet())
  if ((s's |length|()) as integer) > maxLen then set s to s's substringToIndex:maxLen
  return s as text
end planField

-- The lines of plan.txt, as window.js writes them: the phase (only the three), the owner, the
-- nickname, then up to 30 notes for AFTER. "" when the plan is not right.
on planLinesText(p)
  if not (my isKind(p, current application's NSDictionary)) then return ""
  set ph to my strOf(p's objectForKey:"phase")
  considering case
    if ph is not "pre" and ph is not "post" and ph is not "update" then return ""
    set isPost to (ph is "post")
  end considering
  set out to {ph, my planField((p's objectForKey:"owner"), 80), my planField((p's objectForKey:"nickname"), 80)}
  set notesList to p's objectForKey:"notes"
  if isPost and my isKind(notesList, current application's NSArray) then
    set n to (notesList's |count|()) as integer
    if n > 30 then set n to 30
    repeat with i from 0 to n - 1
      set nt to my planField((notesList's objectAtIndex:i), 300)
      if nt is not "" then set end of out to nt
    end repeat
  end if
  set oldDelims to AppleScript's text item delimiters
  set AppleScript's text item delimiters to linefeed
  set joined to (out as text) & linefeed
  set AppleScript's text item delimiters to oldDelims
  return joined
end planLinesText

-- ------------------------------------------------------------------ messages from the page

on onTitle(t)
  set v to my parseJSON(t)
  if my isKind(v, current application's NSArray) then
    set n to (v's |count|()) as integer
    repeat with i from 0 to n - 1
      my onMessage(v's objectAtIndex:i)
    end repeat
  else
    my onMessage(v)
  end if
end onTitle

on onMessage(m)
  if not (my isKind(m, current application's NSDictionary)) then return
  set sq to my numOf(m's objectForKey:"seq")
  if sq > 0 and sq <= lastSeq then return
  if sq > 0 then set lastSeq to sq
  set msgType to my strOf(m's objectForKey:"type")
  considering case
    if msgType is "ready" then
      set pageReady to true
      my writeFile(stateDir & "/ready", "")
      if previewPath is not "" then my previewNext()
    else if msgType is "start" and ((not working) or ended) and previewPath is "" then
      set pt to my planLinesText(m's objectForKey:"plan")
      if pt is "" then return
      set working to true
      set ended to false
      my writeFile(stateDir & "/plan.txt.tmp", pt)
      current application's NSFileManager's defaultManager()'s moveItemAtPath:(stateDir & "/plan.txt.tmp") toPath:(stateDir & "/plan.txt") |error|:(missing value)
      my setClosable(false)
    else if msgType is "netcheck" and previewPath is "" then
      my writeFile(stateDir & "/netcheck", "")
    else if msgType is "open" and previewPath is "" then
      my writeFile(stateDir & "/open", "")
    else if msgType is "stop" and working and (not ended) then
      if my truthy(m's objectForKey:"quit") then set quitAfterEnd to true
      my writeFile(stateDir & "/stop", "")
    else if msgType is "close" and ((not working) or ended) then
      my quitWindow()
    end if
  end considering
end onMessage

on setClosable(flag)
  try
    (theWin's standardWindowButton:0)'s setEnabled:flag
  end try
  try
    closeItem's setEnabled:flag
    quitItem's setEnabled:flag
  end try
end setClosable

on quitWindow()
  set quitting to true
  try
    theWin's orderOut:(missing value)
  end try
end quitWindow

on evalJs(code)
  try
    theWeb's evaluateJavaScript:code completionHandler:(missing value)
  on error e
    log "evaluate: " & e
  end try
end evalJs

-- ------------------------------------------------------------------ menus, icon, window

on menuItem(t, act, k)
  return current application's NSMenuItem's alloc()'s initWithTitle:t action:act keyEquivalent:k
end menuItem

on makeMenus()
  set bar to current application's NSMenu's alloc()'s init()
  set appMenu to current application's NSMenu's alloc()'s init()
  appMenu's setAutoenablesItems:false
  appMenu's addItem:(my menuItem("Hide", "hide:", "h"))
  appMenu's addItem:(current application's NSMenuItem's separatorItem())
  set quitItem to my menuItem("Quit", "performClose:", "q")
  appMenu's addItem:quitItem
  set editMenu to current application's NSMenu's alloc()'s initWithTitle:"Edit"
  editMenu's addItem:(my menuItem("Cut", "cut:", "x"))
  editMenu's addItem:(my menuItem("Copy", "copy:", "c"))
  editMenu's addItem:(my menuItem("Paste", "paste:", "v"))
  editMenu's addItem:(my menuItem("Select All", "selectAll:", "a"))
  set winMenu to current application's NSMenu's alloc()'s initWithTitle:"Window"
  winMenu's setAutoenablesItems:false
  winMenu's addItem:(my menuItem("Minimize", "performMiniaturize:", "m"))
  set closeItem to my menuItem("Close", "performClose:", "w")
  winMenu's addItem:closeItem
  repeat with m in {appMenu, editMenu, winMenu}
    set top to current application's NSMenuItem's alloc()'s init()
    top's setSubmenu:(contents of m)
    bar's addItem:top
  end repeat
  theApp's setMainMenu:bar
end makeMenus

-- A Dock icon like the page's: a blue tile with a white check-up line.
on makeIcon()
  try
    set icon to current application's NSImage's alloc()'s initWithSize:{256, 256}
    icon's lockFocus()
    set tile to current application's NSBezierPath's bezierPathWithRoundedRect:{{16, 16}, {224, 224}} xRadius:52 yRadius:52
    set c1 to current application's NSColor's colorWithSRGBRed:0.23 green:0.51 blue:0.96 alpha:1
    set c2 to current application's NSColor's colorWithSRGBRed:0.11 green:0.31 blue:0.85 alpha:1
    set grad to current application's NSGradient's alloc()'s initWithStartingColor:c1 endingColor:c2
    grad's drawInBezierPath:tile angle:-70
    set ln to current application's NSBezierPath's bezierPath()
    ln's moveToPoint:{56, 124}
    ln's lineToPoint:{96, 124}
    ln's lineToPoint:{116, 168}
    ln's lineToPoint:{142, 84}
    ln's lineToPoint:{162, 124}
    ln's lineToPoint:{200, 124}
    ln's setLineWidth:16
    ln's setLineCapStyle:1
    ln's setLineJoinStyle:1
    current application's NSColor's whiteColor()'s setStroke()
    ln's stroke()
    icon's unlockFocus()
    theApp's setApplicationIconImage:icon
  end try
end makeIcon

-- The width and height of a rectangle, which macOS gives as a record or (later) as a list.
on rectSize(r)
  try
    return {(width of |size| of r), (height of |size| of r)}
  end try
  return item 2 of r
end rectSize

on makeWindow(html, pageData)
  set {sw, sh} to my rectSize(current application's NSScreen's mainScreen()'s visibleFrame())
  set w to 1000
  if sw - 40 < w then set w to sw - 40
  set h to 780
  if sh - 40 < h then set h to sh - 40
  -- Titled, closable, minimizable and resizable; the title bar is white like the page header.
  set theWin to current application's NSWindow's alloc()'s initWithContentRect:{{0, 0}, {w, h}} styleMask:15 backing:2 defer:false
  theWin's setTitle:"Computer Check-Up"
  theWin's setReleasedWhenClosed:false
  theWin's setContentMinSize:{820, 600}
  theWin's setBackgroundColor:(current application's NSColor's whiteColor())
  try
    theWin's setTitlebarAppearsTransparent:true
    theWin's setTitleVisibility:1
  end try
  try
    theWin's setTitlebarSeparatorStyle:1
  end try
  try
    theWin's setAppearance:(current application's NSAppearance's appearanceNamed:(current application's NSAppearanceNameAqua))
  end try
  quitItem's setTarget:theWin
  closeItem's setTarget:theWin

  set config to current application's WKWebViewConfiguration's alloc()'s init()
  set ucc to current application's WKUserContentController's alloc()'s init()
  set boot to "window.CK_TITLE_HOST = true; window.CK_DATA = " & (my jsSafe(pageData)) & ";"
  ucc's addUserScript:(current application's WKUserScript's alloc()'s initWithSource:boot injectionTime:0 forMainFrameOnly:true)
  config's setUserContentController:ucc
  set theWeb to current application's WKWebView's alloc()'s initWithFrame:{{0, 0}, {w, h}} configuration:config
  theWeb's setAutoresizingMask:18
  -- macOS sometimes reports an app's new window as covered although it is in front (seen when
  -- it is opened as an app); WebKit then treats the page as hidden and draws nothing. WebKit is
  -- told to ignore that report (as an app, run checked that it can be).
  -- (Through key-value coding, which finds WebKit's _setWindowOcclusionDetectionEnabled:.)
  try
    if (theWeb's respondsToSelector:"_setWindowOcclusionDetectionEnabled:") as boolean then theWeb's setValue:false forKey:"windowOcclusionDetectionEnabled"
  end try
  try
    theWeb's setValue:false forKey:"drawsBackground"
  end try
  theWin's setContentView:theWeb
  theWeb's loadHTMLString:html baseURL:(missing value)
  theWin's |center|()
  theWin's makeKeyAndOrderFront:(missing value)
  theApp's activateIgnoringOtherApps:true
end makeWindow

-- ------------------------------------------------------------------ previews

on previewNext()
  if previewStep is not 0 then return
  set previewStep to 1
  considering case
    if screenName is not "choose" then my evalJs("CK.preview(" & (my jsString(screenName)) & ")")
  end considering
  set previewAt to (my nowSecs()) + 1.5
end previewNext

on savePreview()
  set previewStep to 2
  try
    do shell script "/usr/sbin/screencapture -x -o -l" & ((theWin's windowNumber()) as integer) & " " & quoted form of previewPath
  on error e
    log "screencapture: " & e
  end try
end savePreview

-- ------------------------------------------------------------------ the loop

-- New lines from assess-mac.sh, passed to the page (the last piece may be half written; it is
-- read next time).
on readProgress()
  set txt to my readFile(stateDir & "/progress.jsonl")
  if txt is missing value then return
  set parts to txt's componentsSeparatedByString:linefeed
  set n to (parts's |count|()) as integer
  repeat with i from linesDone to n - 2
    set aLine to parts's objectAtIndex:i
    set linesDone to i + 1
    if ((aLine's |length|()) as integer) > 0 then
      set msg to my parseJSON(aLine)
      if my isKind(msg, current application's NSDictionary) then
        set lt to my strOf(msg's objectForKey:"t")
        considering case
          if lt is "tasks" then set working to true
          if lt is "end" then
            -- A step is over: close if that was asked, else come back to the front (the
            -- update window was in front of this one).
            set ended to true
            my setClosable(true)
            if quitAfterEnd then
              my quitWindow()
              return
            end if
            try
              theApp's activateIgnoringOtherApps:true
              theWin's makeKeyAndOrderFront:(missing value)
            end try
          end if
        end considering
        my evalJs("CK.onLine(" & (my jsString(aLine)) & ")")
      end if
    end if
  end repeat
end readProgress

on tick(t)
  try
    set ttl to theWeb's |title|()
    if ttl is not missing value then
      set ttl to ttl as text
      considering case
        set changed to (ttl is not lastTitle)
      end considering
      if changed then
        set lastTitle to ttl
        if ttl starts with "CKMSG " then my onTitle(text 7 thru -1 of ttl)
      end if
    end if
  on error e
    log "message: " & e
  end try
  if previewPath is not "" then
    if previewStep is 1 and t >= previewAt then
      my savePreview()
    else if previewStep is 2 then
      set quitting to true
    end if
    return
  end if
  if quitting then return
  if pageReady then my readProgress()
  -- The script that started this is gone: close too.
  if t >= nextParentCheck then
    set nextParentCheck to t + 2
    if watchPid > 0 then
      try
        do shell script "/bin/kill -0 " & watchPid
      on error
        set quitting to true
      end try
    else
      try
        if (do shell script "/bin/ps -o ppid= -p " & myPid & " | /usr/bin/tr -d ' '") is "1" then set quitting to true
      end try
    end if
  end if
end tick

on runLoop()
  -- Every kind of event; if this AppleScript cannot pass so large a number, the usual ones.
  set mask to (2 ^ 53) - 1
  set loopMode to current application's NSDefaultRunLoopMode
  try
    theApp's nextEventMatchingMask:mask untilDate:(current application's NSDate's dateWithTimeIntervalSinceNow:0) inMode:loopMode dequeue:false
  on error
    set mask to 536870911
  end try
  set nextTick to 0
  repeat while not quitting
    set ev to theApp's nextEventMatchingMask:mask untilDate:(current application's NSDate's dateWithTimeIntervalSinceNow:0.05) inMode:loopMode dequeue:true
    if ev is not missing value then theApp's sendEvent:ev
    set t to my nowSecs()
    if t >= nextTick then
      set nextTick to t + 0.2
      my tick(t)
    end if
    -- The window was closed some other way (it cannot be while a step runs).
    if (not quitting) and previewPath is "" and ((not working) or ended) then
      if not ((theWin's isVisible()) as boolean) and not ((theWin's isMiniaturized()) as boolean) and not ((theApp's isHidden()) as boolean) then set quitting to true
    end if
  end repeat
end runLoop
