## Minimal pure-Nim CEF application: a Views top-level window hosting a
## single BrowserView. A simplification of upstream's cefsimple_capi
## example (tests/cefsimple_capi in the CEF repo, BSD 3-clause) ported to
## the raw nim-cef bindings.
##
## Build & run (from the repo root, after `nimble download_cef`):
##   nim c -r examples/cefsimple_minimal.nim [--url=https://example.com]
##
## On Linux the CEF resources are located automatically from the
## distribution in vendor/ (or $CEF_DIR). The browser profile/cache goes
## to ./build/cef-cache.

import std/[os, strutils]

import cef

# --------------------------------------------------------------------------
# Reference-counted handler objects. Each mirrors the C structs from
# cefsimple_capi: the CEF handler struct first, then our refcount and
# bookkeeping fields.
# --------------------------------------------------------------------------

type
  AppObj = object
    app: CefAppT
    refCount: int
    browserProcessHandler: ptr BrowserProcessHandlerObj

  BrowserProcessHandlerObj = object
    handler: CefBrowserProcessHandlerT
    refCount: int

  ClientObj = object
    client: CefClientT
    refCount: int
    lifeSpanHandler: ptr LifeSpanHandlerObj
    displayHandler: ptr DisplayHandlerObj
    loadHandler: ptr LoadHandlerObj
    browserCount: cint
    browser: ptr CefBrowserT
    browserView: ptr CefBrowserViewT   # borrowed (owned by window hierarchy)
    window: ptr CefWindowT             # borrowed (owned by CEF Views)

  LifeSpanHandlerObj = object
    handler: CefLifeSpanHandlerT
    refCount: int
    parent: ptr ClientObj

  DisplayHandlerObj = object
    handler: CefDisplayHandlerT
    refCount: int
    parent: ptr ClientObj

  LoadHandlerObj = object
    handler: CefLoadHandlerT
    refCount: int
    parent: ptr ClientObj

  BrowserViewDelegateObj = object
    delegate: CefBrowserViewDelegateT
    refCount: int
    runtimeStyle: CefRuntimeStyleT
    owner: ptr ClientObj

  WindowDelegateObj = object
    delegate: CefWindowDelegateT
    refCount: int
    browserView: ptr CefBrowserViewT
    runtimeStyle: CefRuntimeStyleT
    initialShowState: CefShowStateT
    owner: ptr ClientObj

  QuitTaskObj = object
    task: CefTaskT
    refCount: int

var gClient: ptr ClientObj
var gBridgeTest = false
var gBridgeEventTest = false

proc addRefImpl[T](self: ptr CefBaseRefCountedT) {.cdecl, raises: [].} =
  let obj = cast[ptr T](self)
  discard atomicInc(obj.refCount)

proc hasOneRefImpl[T](self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].} =
  let obj = cast[ptr T](self)
  result = (obj.refCount == 1).cint

proc hasAtLeastOneRefImpl[T](self: ptr CefBaseRefCountedT): cint {.
    cdecl, raises: [].} =
  let obj = cast[ptr T](self)
  result = (obj.refCount >= 1).cint

proc decToZero(p: ptr int): bool {.inline, raises: [].} =
  atomicDec(p[]) == 0

proc initBase[T](base: ptr CefBaseRefCountedT; size: csize_t) {.raises: [].} =
  base.size = size
  base.addRef = addRefImpl[T]
  base.hasOneRef = hasOneRefImpl[T]
  base.hasAtLeastOneRef = hasAtLeastOneRefImpl[T]

# --------------------------------------------------------------------------
# Forward declarations of release procs (installed during creation).
# --------------------------------------------------------------------------

proc appRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].}
proc bphRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].}
proc clientRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].}
proc lifeSpanRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].}
proc displayRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].}
proc loadRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].}
proc browserViewDelegateRelease(self: ptr CefBaseRefCountedT): cint {.
  cdecl, raises: [].}
proc windowDelegateRelease(self: ptr CefBaseRefCountedT): cint {.
  cdecl, raises: [].}
proc quitTaskRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].}

proc lifeSpanRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].} =
  let obj = cast[ptr LifeSpanHandlerObj](self)
  if decToZero(addr obj.refCount):
    freeShared(obj)
    return 1
  0

proc displayRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].} =
  let obj = cast[ptr DisplayHandlerObj](self)
  if decToZero(addr obj.refCount):
    freeShared(obj)
    return 1
  0

proc loadRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].} =
  let obj = cast[ptr LoadHandlerObj](self)
  if decToZero(addr obj.refCount):
    freeShared(obj)
    return 1
  0

proc clientRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].} =
  let obj = cast[ptr ClientObj](self)
  if decToZero(addr obj.refCount):
    if obj.displayHandler != nil:
      discard releaseRef(baseOf(addr obj.displayHandler.handler))
    if obj.lifeSpanHandler != nil:
      discard releaseRef(baseOf(addr obj.lifeSpanHandler.handler))
    if obj.loadHandler != nil:
      discard releaseRef(baseOf(addr obj.loadHandler.handler))
    if obj.browser != nil:
      discard releaseRef(baseOf(obj.browser))
      obj.browser = nil
    if gClient == obj:
      gClient = nil
    freeShared(obj)
    return 1
  0

proc bphRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].} =
  let obj = cast[ptr BrowserProcessHandlerObj](self)
  if decToZero(addr obj.refCount):
    freeShared(obj)
    return 1
  0

proc appRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].} =
  let obj = cast[ptr AppObj](self)
  if decToZero(addr obj.refCount):
    if obj.browserProcessHandler != nil:
      discard releaseRef(baseOf(addr obj.browserProcessHandler.handler))
    freeShared(obj)
    return 1
  0

proc browserViewDelegateRelease(self: ptr CefBaseRefCountedT): cint {.
    cdecl, raises: [].} =
  let obj = cast[ptr BrowserViewDelegateObj](self)
  if decToZero(addr obj.refCount):
    freeShared(obj)
    return 1
  0

proc windowDelegateRelease(self: ptr CefBaseRefCountedT): cint {.
    cdecl, raises: [].} =
  let obj = cast[ptr WindowDelegateObj](self)
  if decToZero(addr obj.refCount):
    if obj.browserView != nil:
      discard releaseRef(baseOf(obj.browserView))
    freeShared(obj)
    return 1
  0

proc quitTaskRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].} =
  let obj = cast[ptr QuitTaskObj](self)
  if decToZero(addr obj.refCount):
    freeShared(obj)
    return 1
  0

proc quitTaskExecute(self: ptr CefTaskT) {.cdecl, raises: [].} =
  discard self
  if gClient != nil and gClient.browser != nil:
    let host = gClient.browser.getHost(gClient.browser)
    if host != nil:
      host.closeBrowser(host, 0)
      discard releaseRef(baseOf(host))
  else:
    cefQuitMessageLoop()

proc quitTaskCreate(): ptr QuitTaskObj =
  result = cast[ptr QuitTaskObj](allocShared0(sizeof(QuitTaskObj)))
  initBase[QuitTaskObj](addr result.task.base, sizeof(CefTaskT).csize_t)
  result.task.base.release = quitTaskRelease
  result.task.execute = quitTaskExecute
  result.refCount = 1

# --------------------------------------------------------------------------
# Life span handler
# --------------------------------------------------------------------------

proc lifeSpanOnAfterCreated(self: ptr CefLifeSpanHandlerT;
    browser: ptr CefBrowserT) {.cdecl, raises: [].} =
  let handler = cast[ptr LifeSpanHandlerObj](self)
  handler.parent.browserCount += 1
  handler.parent.browser = browser

proc lifeSpanDoClose(self: ptr CefLifeSpanHandlerT;
    browser: ptr CefBrowserT): cint {.cdecl, raises: [].} =
  discard releaseRef(baseOf(browser))
  0

proc lifeSpanOnBeforeClose(self: ptr CefLifeSpanHandlerT;
    browser: ptr CefBrowserT) {.cdecl, raises: [].} =
  let handler = cast[ptr LifeSpanHandlerObj](self)
  handler.parent.browserCount -= 1
  if handler.parent.browser == browser:
    discard releaseRef(baseOf(handler.parent.browser))
    handler.parent.browser = nil
    handler.parent.browserView = nil
    handler.parent.window = nil
  if handler.parent.browserCount == 0:
    cefQuitMessageLoop()
  discard releaseRef(baseOf(browser))

proc lifeSpanHandlerCreate(parent: ptr ClientObj): ptr LifeSpanHandlerObj =
  result = cast[ptr LifeSpanHandlerObj](allocShared0(sizeof(LifeSpanHandlerObj)))
  initBase[LifeSpanHandlerObj](addr result.handler.base, sizeof(CefLifeSpanHandlerT).csize_t)
  result.handler.base.release = lifeSpanRelease
  result.handler.onAfterCreated = lifeSpanOnAfterCreated
  result.handler.doClose = lifeSpanDoClose
  result.handler.onBeforeClose = lifeSpanOnBeforeClose
  result.parent = parent
  result.refCount = 1

# --------------------------------------------------------------------------
# Display handler
# --------------------------------------------------------------------------

proc displayOnTitleChange(self: ptr CefDisplayHandlerT;
    browser: ptr CefBrowserT; title: ptr CefStringT) {.cdecl, raises: [].} =
  let handler = cast[ptr DisplayHandlerObj](self)
  echo "[cefsimple] title: ", toNimString(cast[ptr CefStringUtf16T](title))
  # Use the association tracked at window creation instead of
  # cef_browser_view_get_for_browser / CefView::GetWindow: on CEF 158
  # those lookups return borrowed pointers, and releasing them (or
  # releasing the callback browser afterwards) crashes - see README.
  if handler.parent != nil and handler.parent.window != nil:
    handler.parent.window.setTitle(handler.parent.window, title)
  discard releaseRef(baseOf(browser))

proc displayHandlerCreate(parent: ptr ClientObj): ptr DisplayHandlerObj =
  result = cast[ptr DisplayHandlerObj](allocShared0(sizeof(DisplayHandlerObj)))
  initBase[DisplayHandlerObj](addr result.handler.base, sizeof(CefDisplayHandlerT).csize_t)
  result.handler.base.release = displayRelease
  result.handler.onTitleChange = displayOnTitleChange
  result.parent = parent
  result.refCount = 1

# --------------------------------------------------------------------------
# Load handler
# --------------------------------------------------------------------------

proc loadOnLoadEnd(self: ptr CefLoadHandlerT; browser: ptr CefBrowserT;
    frame: ptr CefFrameT; httpStatusCode: cint) {.cdecl, raises: [].} =
  let url = frame.getUrl(frame)
  let urlStr = toNimString(cast[ptr CefStringUtf16T](url))
  echo "[cefsimple] load end: ", urlStr, " status=", httpStatusCode
  if gBridgeEventTest and frame.isMain(frame) != 0:
    var eventJs = initCefStringOrEmpty(
      "window.__nimBridgeEvent = function(p){document.title='bridge-event:'+p;}")
    var emptyUrl2: CefStringUtf16T
    frame.executeJavaScript(frame, eventJs.unsafePtr(),
      cast[ptr CefStringT](addr emptyUrl2), 0)
    discard sendBridgeEvent(browser, "ev1")
  if gBridgeTest and frame.isMain(frame) != 0:
    var js = initCefStringOrEmpty(
      "window.__nimBridge.query('ping').then(function(r){document.title='bridge:'+r;})" &
      ".catch(function(e){document.title='bridge-error:'+e;})")
    var emptyUrl: CefStringUtf16T
    frame.executeJavaScript(frame, js.unsafePtr(),
      cast[ptr CefStringT](addr emptyUrl), 0)
  freeUserfree(url)
  discard releaseRef(baseOf(browser))
  discard releaseRef(baseOf(frame))

proc loadHandlerCreate(parent: ptr ClientObj): ptr LoadHandlerObj =
  result = cast[ptr LoadHandlerObj](allocShared0(sizeof(LoadHandlerObj)))
  initBase[LoadHandlerObj](addr result.handler.base, sizeof(CefLoadHandlerT).csize_t)
  result.handler.base.release = loadRelease
  result.handler.onLoadEnd = loadOnLoadEnd
  result.parent = parent
  result.refCount = 1

# --------------------------------------------------------------------------
# Client
# --------------------------------------------------------------------------

proc clientGetLifeSpanHandler(self: ptr CefClientT): ptr CefLifeSpanHandlerT {.
    cdecl, raises: [].} =
  let handler = cast[ptr ClientObj](self)
  if handler.lifeSpanHandler != nil:
    addRef(baseOf(addr handler.lifeSpanHandler.handler))
    return addr handler.lifeSpanHandler.handler
  nil

proc clientGetDisplayHandler(self: ptr CefClientT): ptr CefDisplayHandlerT {.
    cdecl, raises: [].} =
  let handler = cast[ptr ClientObj](self)
  if handler.displayHandler != nil:
    addRef(baseOf(addr handler.displayHandler.handler))
    return addr handler.displayHandler.handler
  nil

proc clientGetLoadHandler(self: ptr CefClientT): ptr CefLoadHandlerT {.
    cdecl, raises: [].} =
  let handler = cast[ptr ClientObj](self)
  if handler.loadHandler != nil:
    addRef(baseOf(addr handler.loadHandler.handler))
    return addr handler.loadHandler.handler
  nil

proc clientCreate(): ptr ClientObj =
  result = cast[ptr ClientObj](allocShared0(sizeof(ClientObj)))
  initBase[ClientObj](addr result.client.base, sizeof(CefClientT).csize_t)
  result.client.base.release = clientRelease
  result.client.getLifeSpanHandler = clientGetLifeSpanHandler
  result.client.getDisplayHandler = clientGetDisplayHandler
  result.client.getLoadHandler = clientGetLoadHandler
  result.displayHandler = displayHandlerCreate(result)
  result.lifeSpanHandler = lifeSpanHandlerCreate(result)
  result.loadHandler = loadHandlerCreate(result)
  result.refCount = 1
  if gClient == nil:
    gClient = result

# --------------------------------------------------------------------------
# BrowserView delegate
# --------------------------------------------------------------------------

proc windowDelegateCreate(browserView: ptr CefBrowserViewT;
    runtimeStyle: CefRuntimeStyleT;
    initialShowState: CefShowStateT;
    owner: ptr ClientObj): ptr WindowDelegateObj {.raises: [].}

proc browserViewDelegateGetRuntimeStyle(self: ptr CefBrowserViewDelegateT):
    CefRuntimeStyleT {.cdecl, raises: [].} =
  let delegate = cast[ptr BrowserViewDelegateObj](self)
  delegate.runtimeStyle

proc browserViewDelegateGetDelegateForPopup(self: ptr CefBrowserViewDelegateT;
    browserView: ptr CefBrowserViewT; settings: ptr CefBrowserSettingsT;
    client: ptr CefClientT; isDevtools: cint): ptr CefBrowserViewDelegateT {.
    cdecl, raises: [].} =
  discard settings
  discard isDevtools
  discard releaseRef(baseOf(browserView))
  discard releaseRef(baseOf(client))
  addRef(baseOf(self))
  self

proc browserViewDelegateOnPopupCreated(self: ptr CefBrowserViewDelegateT;
    browserView: ptr CefBrowserViewT; popupBrowserView: ptr CefBrowserViewT;
    isDevtools: cint): cint {.cdecl, raises: [].} =
  discard isDevtools
  let delegate = cast[ptr BrowserViewDelegateObj](self)
  let windowDelegate = windowDelegateCreate(popupBrowserView,
    delegate.runtimeStyle, CEF_SHOW_STATE_NORMAL, delegate.owner)
  if windowDelegate != nil:
    discard cefWindowCreateTopLevel(addr windowDelegate.delegate)
  discard releaseRef(baseOf(browserView))
  1

proc browserViewDelegateCreate(runtimeStyle: CefRuntimeStyleT;
    owner: ptr ClientObj): ptr BrowserViewDelegateObj =
  result = cast[ptr BrowserViewDelegateObj](
    allocShared0(sizeof(BrowserViewDelegateObj)))
  initBase[BrowserViewDelegateObj](addr result.delegate.base.base,
    sizeof(CefBrowserViewDelegateT).csize_t)
  result.delegate.base.base.release = browserViewDelegateRelease
  result.delegate.getDelegateForPopupBrowserView =
    browserViewDelegateGetDelegateForPopup
  result.delegate.onPopupBrowserViewCreated = browserViewDelegateOnPopupCreated
  result.delegate.getBrowserRuntimeStyle = browserViewDelegateGetRuntimeStyle
  result.runtimeStyle = runtimeStyle
  result.owner = owner
  result.refCount = 1

# --------------------------------------------------------------------------
# Window delegate
# --------------------------------------------------------------------------

proc windowOnCreated(self: ptr CefWindowDelegateT;
    window: ptr CefWindowT) {.cdecl, raises: [].} =
  let delegate = cast[ptr WindowDelegateObj](self)
  if delegate.owner != nil:
    delegate.owner.window = window
  addRef(baseOf(delegate.browserView))
  window.base.addChildView(addr window.base, addr delegate.browserView.base)
  if delegate.initialShowState.int != CEF_SHOW_STATE_HIDDEN.int:
    window.show(window)
  discard releaseRef(baseOf(window))

proc windowOnDestroyed(self: ptr CefWindowDelegateT;
    window: ptr CefWindowT) {.cdecl, raises: [].} =
  let delegate = cast[ptr WindowDelegateObj](self)
  if delegate.owner != nil and delegate.owner.window == window:
    delegate.owner.window = nil
  if delegate.browserView != nil:
    discard releaseRef(baseOf(delegate.browserView))
    delegate.browserView = nil
  discard releaseRef(baseOf(window))

proc windowCanResize(self: ptr CefWindowDelegateT;
    window: ptr CefWindowT): cint {.cdecl, raises: [].} =
  discard releaseRef(baseOf(window))
  1

proc windowCanMaximize(self: ptr CefWindowDelegateT;
    window: ptr CefWindowT): cint {.cdecl, raises: [].} =
  discard releaseRef(baseOf(window))
  1

proc windowCanMinimize(self: ptr CefWindowDelegateT;
    window: ptr CefWindowT): cint {.cdecl, raises: [].} =
  discard releaseRef(baseOf(window))
  1

proc windowCanClose(self: ptr CefWindowDelegateT;
    window: ptr CefWindowT): cint {.cdecl, raises: [].} =
  let delegate = cast[ptr WindowDelegateObj](self)
  var canClose: cint = 1
  if delegate.browserView != nil:
    let browser = delegate.browserView.getBrowser(delegate.browserView)
    if browser != nil:
      let host = browser.getHost(browser)
      if host != nil:
        canClose = host.tryCloseBrowser(host)
        discard releaseRef(baseOf(host))
      discard releaseRef(baseOf(browser))
  discard releaseRef(baseOf(window))
  canClose

proc windowWithStandardButtons(self: ptr CefWindowDelegateT;
    window: ptr CefWindowT): cint {.cdecl, raises: [].} =
  discard releaseRef(baseOf(window))
  1

proc windowGetInitialShowState(self: ptr CefWindowDelegateT;
    window: ptr CefWindowT): CefShowStateT {.cdecl, raises: [].} =
  let delegate = cast[ptr WindowDelegateObj](self)
  discard releaseRef(baseOf(window))
  delegate.initialShowState

proc windowGetRuntimeStyle(self: ptr CefWindowDelegateT): CefRuntimeStyleT {.
    cdecl, raises: [].} =
  let delegate = cast[ptr WindowDelegateObj](self)
  delegate.runtimeStyle

proc windowGetPreferredSize(self: ptr CefViewDelegateT;
    view: ptr CefViewT): CefSizeT {.cdecl, raises: [].} =
  discard releaseRef(baseOf(view))
  CefSizeT(width: 1280, height: 720)

proc windowDelegateCreate(browserView: ptr CefBrowserViewT;
    runtimeStyle: CefRuntimeStyleT;
    initialShowState: CefShowStateT;
    owner: ptr ClientObj): ptr WindowDelegateObj {.raises: [].} =
  result = cast[ptr WindowDelegateObj](allocShared0(sizeof(WindowDelegateObj)))
  initBase[WindowDelegateObj](addr result.delegate.base.base.base,
    sizeof(CefWindowDelegateT).csize_t)
  result.delegate.base.base.base.release = windowDelegateRelease
  result.delegate.onWindowCreated = windowOnCreated
  result.delegate.onWindowDestroyed = windowOnDestroyed
  result.delegate.canResize = windowCanResize
  result.delegate.canMaximize = windowCanMaximize
  result.delegate.canMinimize = windowCanMinimize
  result.delegate.canClose = windowCanClose
  result.delegate.withStandardWindowButtons = windowWithStandardButtons
  result.delegate.getInitialShowState = windowGetInitialShowState
  result.delegate.getWindowRuntimeStyle = windowGetRuntimeStyle
  result.delegate.base.base.getPreferredSize = windowGetPreferredSize
  result.browserView = browserView
  result.owner = owner
  result.runtimeStyle = runtimeStyle
  result.initialShowState = initialShowState
  result.refCount = 1

# --------------------------------------------------------------------------
# Browser process handler + app
# --------------------------------------------------------------------------

proc asciiString(s: cstring): CefString {.raises: [].} =
  ## Non-raising ASCII -> CefString (empty on failure), for use in callbacks.
  var tmp: CefStringUtf16T
  if cefStringAsciiToUtf16(s, s.len.csize_t, addr tmp) == 0:
    return cast[CefString](CefStringUtf16T())
  cast[CefString](tmp)

proc copyUserfreeUnchecked(u: CefStringUserfreeUtf16T): CefString {.raises: [].} =
  ## Non-raising copy of a userfree string (empty on failure).
  if u == nil:
    return cast[CefString](CefStringUtf16T())
  var tmp: CefStringUtf16T
  if cefStringUtf16Set(u[].str, u[].length, addr tmp, 1) == 0:
    return cast[CefString](CefStringUtf16T())
  cast[CefString](tmp)

proc bridgeEchoHandler(browserId: cint; request: string):
    tuple[response: string, success: bool] {.raises: [].} =
  discard browserId
  (response: "pong:" & request, success: true)

proc bphOnContextInitialized(self: ptr CefBrowserProcessHandlerT) {.
    cdecl, raises: [].} =
  let commandLine = cefCommandLineGetGlobal()
  var url = asciiString("https://www.google.com")
  var urlSwitch = asciiString("url")
  if commandLine.hasSwitch(commandLine, urlSwitch.unsafePtr()) != 0:
    let value = commandLine.getSwitchValue(commandLine, urlSwitch.unsafePtr())
    if value != nil:
      if value.length > 0:
        url = copyUserfreeUnchecked(value)
      freeUserfree(value)

  gClient = clientCreate()

  var bridgeSwitch = asciiString("bridge-test")
  if commandLine.hasSwitch(commandLine, bridgeSwitch.unsafePtr()) != 0:
    gBridgeTest = true
    installBrowserBridge(addr gClient.client, bridgeEchoHandler)
  var bridgeEventSwitch = asciiString("bridge-event-test")
  if commandLine.hasSwitch(commandLine, bridgeEventSwitch.unsafePtr()) != 0:
    gBridgeEventTest = true
    installBrowserBridge(addr gClient.client, bridgeEchoHandler)

  var browserSettings: CefBrowserSettingsT
  browserSettings.size = sizeof(CefBrowserSettingsT).csize_t

  let browserViewDelegate =
    browserViewDelegateCreate(CEF_RUNTIME_STYLE_DEFAULT, gClient)
  let browserView = cefBrowserViewCreate(addr gClient.client,
    url.unsafePtr(), addr browserSettings, nil, nil,
    addr browserViewDelegate.delegate)
  doAssert browserView != nil
  gClient.browserView = browserView

  let windowDelegate = windowDelegateCreate(browserView,
    CEF_RUNTIME_STYLE_DEFAULT, CEF_SHOW_STATE_NORMAL, gClient)
  doAssert windowDelegate != nil
  discard cefWindowCreateTopLevel(addr windowDelegate.delegate)

  # Smoke-test support: --quit-after-ms=N posts a task that quits the
  # message loop after N milliseconds (cefShutdown then closes browsers).
  var quitSwitch = asciiString("quit-after-ms")
  if commandLine.hasSwitch(commandLine, quitSwitch.unsafePtr()) != 0:
    let value = commandLine.getSwitchValue(commandLine, quitSwitch.unsafePtr())
    if value != nil:
      let delayStr = toNimString(cast[ptr CefStringUtf16T](value))
      freeUserfree(value)
      var delayMs: Int64T = 0
      try:
        delayMs = parseInt(delayStr).Int64T
      except ValueError:
        delayMs = 0
      if delayMs > 0:
        let task = quitTaskCreate()
        discard cefPostDelayedTask(TID_UI, addr task.task, delayMs)

proc bphGetDefaultClient(self: ptr CefBrowserProcessHandlerT): ptr CefClientT {.
    cdecl, raises: [].} =
  if gClient != nil:
    addRef(baseOf(addr gClient.client))
    return addr gClient.client
  nil

proc bphCreate(): ptr BrowserProcessHandlerObj =
  result = cast[ptr BrowserProcessHandlerObj](
    allocShared0(sizeof(BrowserProcessHandlerObj)))
  initBase[BrowserProcessHandlerObj](addr result.handler.base,
    sizeof(CefBrowserProcessHandlerT).csize_t)
  result.handler.base.release = bphRelease
  result.handler.onContextInitialized = bphOnContextInitialized
  result.handler.getDefaultClient = bphGetDefaultClient
  result.refCount = 1

proc appGetBrowserProcessHandler(self: ptr CefAppT): ptr CefBrowserProcessHandlerT {.
    cdecl, raises: [].} =
  let app = cast[ptr AppObj](self)
  if app.browserProcessHandler != nil:
    addRef(baseOf(addr app.browserProcessHandler.handler))
    return addr app.browserProcessHandler.handler
  nil

proc appCreate(): ptr AppObj =
  result = cast[ptr AppObj](allocShared0(sizeof(AppObj)))
  initBase[AppObj](addr result.app.base, sizeof(CefAppT).csize_t)
  result.app.base.release = appRelease
  result.app.getBrowserProcessHandler = appGetBrowserProcessHandler
  installRenderBridge(addr result.app)
  result.browserProcessHandler = bphCreate()
  result.refCount = 1

# --------------------------------------------------------------------------
# Entry point
# --------------------------------------------------------------------------

proc findCefDir(): string =
  let envDir = getEnv("CEF_DIR")
  if envDir.len > 0:
    return envDir
  let exeDir = parentDir(paramStr(0).absolutePath)
  for base in [getCurrentDir(), exeDir, parentDir(exeDir),
      parentDir(parentDir(exeDir))]:
    let vendorDir = base / "vendor"
    if dirExists(vendorDir):
      for kind, path in walkDir(vendorDir):
        if kind == pcDir and "_linux64_minimal" in path:
          return path
  ""

proc main(): cint =
  discard cefApiHash(CefApiVersion.cint, 0)

  let exeArgs = @[paramStr(0)] & commandLineParams()
  var argvC: seq[cstring] = @[]
  for a in exeArgs:
    argvC.add a.cstring

  var mainArgs: CefMainArgsT
  mainArgs.argc = argvC.len.cint
  mainArgs.argv = cast[cstringArray](addr argvC[0])

  let app = appCreate()
  # cef_execute_process and cef_initialize each take ownership of one
  # reference, so create a second one before calling either.
  addRef(baseOf(addr app.app))

  let exitCode = cefExecuteProcess(addr mainArgs, addr app.app, nil)
  if exitCode >= 0:
    discard releaseRef(baseOf(addr app.app))
    return exitCode

  var settings: CefSettingsT
  settings.size = sizeof(CefSettingsT).csize_t
  settings.noSandbox = 1

  let cefDir = findCefDir()
  var resourcesDir = cast[CefString](CefStringUtf16T())
  var localesDir = cast[CefString](CefStringUtf16T())
  if cefDir.len > 0:
    resourcesDir = initCefString(cefDir & "/Resources")
    localesDir = initCefString(cefDir & "/Resources/locales")
    settings.resourcesDirPath = cast[CefStringT](resourcesDir)
    settings.localesDirPath = cast[CefStringT](localesDir)

  let cacheDir = getCurrentDir() / "build" / "cef-cache"
  createDir(cacheDir)
  let rootCachePath = initCefString(cacheDir)
  settings.rootCachePath = cast[CefStringT](rootCachePath)

  if cefInitialize(addr mainArgs, addr settings, addr app.app, nil) == 0:
    return cefGetExitCode()

  cefRunMessageLoop()
  cefShutdown()
  0

when isMainModule:
  quit(main())
