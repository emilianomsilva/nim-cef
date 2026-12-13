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
    browserView2: ptr CefBrowserViewT  # borrowed (second context smoke mode)
    window: ptr CefWindowT             # borrowed (owned by CEF Views)
    downloadHandler: ptr DownloadHandlerObj
    permissionHandler: ptr PermissionHandlerObj
    keyboardHandler: ptr KeyboardHandlerObj
    context2: ptr CefRequestContextT
    renderHandler: ptr RenderHandlerObj
    accessibilityHandler: ptr AccessibilityHandlerObj
    contextMenuHandler: ptr ContextMenuHandlerObj
    findHandler: ptr FindHandlerObj
    jsdialogHandler: ptr JsdialogHandlerObj
    dragHandler: ptr DragHandlerObj
    printHandler: ptr PrintHandlerObj
    layout: ptr CefBoxLayoutT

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
    browserView2: ptr CefBrowserViewT
    runtimeStyle: CefRuntimeStyleT
    initialShowState: CefShowStateT
    owner: ptr ClientObj

  QuitTaskObj = object
    task: CefTaskT
    refCount: int

  DragTaskObj = object
    task: CefTaskT
    refCount: int
    stage: cint

  PrintDialogTaskObj = object
    task: CefTaskT
    refCount: int
    callback: ptr CefPrintDialogCallbackT

  DownloadHandlerObj = object
    handler: CefDownloadHandlerT
    refCount: int

  PermissionHandlerObj = object
    handler: CefPermissionHandlerT
    refCount: int

  KeyboardHandlerObj = object
    handler: CefKeyboardHandlerT
    refCount: int

  SchemeFactoryObj = object
    factory: CefSchemeHandlerFactoryT
    refCount: int

  PdfPrintCallbackObj = object
    callback: CefPdfPrintCallbackT
    refCount: int

  MediaRouterInitCallbackObj = object
    callback: CefCompletionCallbackT
    refCount: int
    router: ptr CefMediaRouterT

  ContextMenuHandlerObj = object
    handler: CefContextMenuHandlerT
    refCount: int

  FindHandlerObj = object
    handler: CefFindHandlerT
    refCount: int

  JsdialogHandlerObj = object
    handler: CefJsdialogHandlerT
    refCount: int

  DragHandlerObj = object
    handler: CefDragHandlerT
    refCount: int

  CookieVisitorObj = object
    visitor: CefCookieVisitorT
    refCount: int

  SetCookieCallbackObj = object
    callback: CefSetCookieCallbackT
    refCount: int

  PrintHandlerObj = object
    handler: CefPrintHandlerT
    refCount: int

  MediaObserverObj = object
    observer: CefMediaObserverT
    refCount: int

  DevToolsObserverObj = object
    observer: CefDevToolsMessageObserverT
    refCount: int

  RenderHandlerObj = object
    handler: CefRenderHandlerT
    refCount: int
    accessibilityHandler: ptr AccessibilityHandlerObj

  AccessibilityHandlerObj = object
    handler: CefAccessibilityHandlerT
    refCount: int

  SchemeResourceHandlerObj = object
    handler: CefResourceHandlerT
    refCount: int
    # Fixed buffer (no Nim GC string): this handler runs on CEF's IO
    # thread, where GC-allocated values are unsafe.
    content: array[256, char]
    contentLen: int
    offset: int

var gClient: ptr ClientObj
var gDevToolsObserver: ptr DevToolsObserverObj
var gBridgeTest = false
var gBridgeEventTest = false
var gTwoContexts = false
var gDownloadTest = false
var gPermissionTest = false
var gKeyboardTest = false
var gKeyboardSent = false
var gDragSent = false
var gSchemeTest = false
var gContextMenuTest = false
var gFindTest = false
var gJsdialogTest = false
var gDragTest = false
var gCookieTest = false
var gPrintTest = false
var gMediaRouterTest = false
var gDevtoolsTest = false
var gA11yTest = false
var gFileSchemeTest = false
var gOsrTest = false
var gResourceManager: ResourceManager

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
proc dragTaskRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].}
proc dragTaskCreate(stage: cint): ptr DragTaskObj {.raises: [].}
proc downloadRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].}
proc permissionRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].}
proc keyboardRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].}
proc schemeFactoryRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].}
# Scheme handlers run on CEF's IO thread (a foreign thread with no Nim
# GC registration): use plain libc malloc, never GC/shared allocators.
proc cMalloc(size: csize_t): pointer {.importc: "malloc", raises: [].}
proc cFree(p: pointer) {.importc: "free", raises: [].}

proc schemeResourceRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].}
proc contextMenuRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].}
proc findRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].}
proc jsdialogRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].}
proc dragRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].}
proc cookieVisitorRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].}
proc setCookieRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].}
proc printRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].}
proc mediaSinksRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].}
proc devToolsRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].}
proc renderRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].}
proc a11yRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].}
proc pdfPrintRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].}
proc mediaRouterInitRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].}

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
    if obj.downloadHandler != nil:
      discard releaseRef(baseOf(addr obj.downloadHandler.handler))
    if obj.permissionHandler != nil:
      discard releaseRef(baseOf(addr obj.permissionHandler.handler))
    if obj.keyboardHandler != nil:
      discard releaseRef(baseOf(addr obj.keyboardHandler.handler))
    if obj.renderHandler != nil:
      discard releaseRef(baseOf(addr obj.renderHandler.handler))
    if obj.contextMenuHandler != nil:
      discard releaseRef(baseOf(addr obj.contextMenuHandler.handler))
    if obj.findHandler != nil:
      discard releaseRef(baseOf(addr obj.findHandler.handler))
    if obj.jsdialogHandler != nil:
      discard releaseRef(baseOf(addr obj.jsdialogHandler.handler))
    if obj.dragHandler != nil:
      discard releaseRef(baseOf(addr obj.dragHandler.handler))
    if obj.printHandler != nil:
      discard releaseRef(baseOf(addr obj.printHandler.handler))
    if obj.browser != nil:
      discard releaseRef(baseOf(obj.browser))
      obj.browser = nil
    if obj.layout != nil:
      discard releaseRef(baseOf(obj.layout))
      obj.layout = nil
    if obj.context2 != nil:
      discard releaseRef(baseOf(obj.context2))
      obj.context2 = nil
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
    if obj.browserView2 != nil:
      discard releaseRef(baseOf(obj.browserView2))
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

proc dragTaskExecute(self: ptr CefTaskT) {.cdecl, raises: [].} =
  let task = cast[ptr DragTaskObj](self)
  let browser = if gClient != nil: gClient.browser else: nil
  if browser == nil:
    return
  if task.stage == 0:
    let frame = browser.getMainFrame(browser)
    if frame != nil:
      var js = initCefStringOrEmpty(
        "var d=document.createElement('div');d.draggable=true;" &
        "d.textContent='drag-me';" &
        "d.style.cssText='position:fixed;left:50px;top:50px;" &
        "width:100px;height:100px;background:red;';" &
        "document.body.appendChild(d);document.title='drag-ready';")
      var emptyUrl: CefStringUtf16T
      frame.executeJavaScript(frame, js.unsafePtr(),
        cast[ptr CefStringT](addr emptyUrl), 0)
      discard releaseRef(baseOf(frame))
    let next = dragTaskCreate(1)
    discard cefPostDelayedTask(TID_UI, addr next.task, 500)
  else:
    let host = browser.getHost(browser)
    if host == nil:
      return
    var ev: CefMouseEventT
    ev.x = 75
    ev.y = 75
    ev.modifiers = CEF_EVENTFLAG_LEFT_MOUSE_BUTTON.int.Uint32T
    host.sendMouseClickEvent(host, addr ev, CEF_MOUSE_BUTTON_LEFT, 0, 1)
    ev.x = 150
    ev.y = 150
    host.sendMouseMoveEvent(host, addr ev, 0)
    ev.x = 200
    ev.y = 200
    host.sendMouseMoveEvent(host, addr ev, 0)
    host.sendMouseClickEvent(host, addr ev, CEF_MOUSE_BUTTON_LEFT, 1, 1)
    # Also simulate an external drag entering the window (the sequence
    # dragTargetDragEnter/Over/Leave is how OS drags are injected).
    let dd = cefDragDataCreate()
    if dd != nil:
      var frag = initCefStringOrEmpty("smoke-fragment")
      dd.setFragmentText(dd, frag.unsafePtr())
      var linkUrl = initCefStringAsciiOrEmpty("https://example.com/")
      dd.setLinkUrl(dd, linkUrl.unsafePtr())
      var ev2: CefMouseEventT
      ev2.x = 150
      ev2.y = 150
      ev2.modifiers = CEF_EVENTFLAG_LEFT_MOUSE_BUTTON.int.Uint32T
      host.dragTargetDragEnter(host, dd, addr ev2, DRAG_OPERATION_COPY)
      host.dragTargetDragOver(host, addr ev2, DRAG_OPERATION_COPY)
      host.dragTargetDragLeave(host)
      discard dd
    discard releaseRef(baseOf(host))

proc dragTaskRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].} =
  let obj = cast[ptr DragTaskObj](self)
  if decToZero(addr obj.refCount):
    freeShared(obj)
    return 1
  0

proc dragTaskCreate(stage: cint): ptr DragTaskObj {.raises: [].} =
  result = cast[ptr DragTaskObj](allocShared0(sizeof(DragTaskObj)))
  initBase[DragTaskObj](addr result.task.base, sizeof(CefTaskT).csize_t)
  result.task.base.release = dragTaskRelease
  result.task.execute = dragTaskExecute
  result.stage = stage
  result.refCount = 1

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

proc browserViewDelegateCreate(runtimeStyle: CefRuntimeStyleT;
    owner: ptr ClientObj): ptr BrowserViewDelegateObj {.raises: [].}

proc maybeCreateSecondView(browser: ptr CefBrowserT) {.raises: [].} =
  ## Two-context smoke mode: create the second BrowserView (with its own
  ## RequestContext) only after the first browser finished loading.
  ## Creating it during OnContextInitialized or OnWindowCreated hangs
  ## in CEF 158 (the second cef_browser_view_create never returns).
  let owner = gClient
  if owner == nil or owner.context2 == nil or owner.browserView2 != nil or
      owner.window == nil:
    return
  var settings2: CefBrowserSettingsT
  settings2.size = sizeof(CefBrowserSettingsT).csize_t
  var url2 = initCefStringAsciiOrEmpty("https://example.org")
  # Multiple Chrome-style BrowserViews in one window are rejected by
  # CEF ("Cannot add multiple Chrome style BrowserViews"); the second
  # view must use Alloy style.
  let bvDelegate2 =
    browserViewDelegateCreate(CEF_RUNTIME_STYLE_ALLOY, owner)
  let bv2 = cefBrowserViewCreate(addr owner.client, url2.unsafePtr(),
    addr settings2, nil, owner.context2, addr bvDelegate2.delegate)
  if bv2 == nil:
    return
  owner.browserView2 = bv2
  addRef(baseOf(bv2))
  owner.window.base.addChildView(addr owner.window.base, addr bv2.base)
  discard releaseRef(baseOf(bv2))
  discard browser

proc sendTestKey(browser: ptr CefBrowserT) {.raises: [].}
proc pdfPrintCallbackCreate(): ptr PdfPrintCallbackObj {.raises: [].}

proc setCookieCallbackCreate(): ptr SetCookieCallbackObj {.raises: [].}

proc devToolsObserverCreate(): ptr DevToolsObserverObj {.raises: [].}

proc loadOnLoadEnd(self: ptr CefLoadHandlerT; browser: ptr CefBrowserT;
    frame: ptr CefFrameT; httpStatusCode: cint) {.cdecl, raises: [].} =
  let url = frame.getUrl(frame)
  let urlStr = toNimString(cast[ptr CefStringUtf16T](url))
  echo "[cefsimple] load end: ", urlStr, " status=", httpStatusCode
  if gTwoContexts and frame.isMain(frame) != 0:
    maybeCreateSecondView(browser)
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
  if gDownloadTest and frame.isMain(frame) != 0:
    var dlJs = initCefStringOrEmpty(
      "var a=document.createElement('a');" &
      "a.href='data:text/plain;base64,aGVsbG8sIGRvd25sb2Fk';" &
      "a.download='smoke.txt';document.body.appendChild(a);a.click();")
    var emptyUrl3: CefStringUtf16T
    frame.executeJavaScript(frame, dlJs.unsafePtr(),
      cast[ptr CefStringT](addr emptyUrl3), 0)
  if gPermissionTest and frame.isMain(frame) != 0:
    var permJs = initCefStringOrEmpty(
      "navigator.mediaDevices.getUserMedia({audio:true})" &
      ".then(function(){document.title='perm-granted';})" &
      ".catch(function(e){document.title='perm-denied:'+e.name;})")
    var emptyUrl4: CefStringUtf16T
    frame.executeJavaScript(frame, permJs.unsafePtr(),
      cast[ptr CefStringT](addr emptyUrl4), 0)
  if gKeyboardTest and frame.isMain(frame) != 0 and not gKeyboardSent:
    gKeyboardSent = true
    sendTestKey(browser)
  if gContextMenuTest and frame.isMain(frame) != 0:
    let host = browser.getHost(browser)
    if host != nil:
      var ev: CefMouseEventT
      ev.x = 100
      ev.y = 100
      host.sendMouseClickEvent(host, addr ev, CEF_MOUSE_BUTTON_RIGHT, 0, 1)
      host.sendMouseClickEvent(host, addr ev, CEF_MOUSE_BUTTON_RIGHT, 1, 1)
      discard releaseRef(baseOf(host))
  if gFindTest and frame.isMain(frame) != 0:
    let host = browser.getHost(browser)
    if host != nil:
      var text = initCefStringOrEmpty("Google")
      host.find(host, text.unsafePtr(), 1, 0, 1)
      discard releaseRef(baseOf(host))
  if gJsdialogTest and frame.isMain(frame) != 0:
    var js = initCefStringOrEmpty(
      "alert('smoke-alert');document.title='jsdialog-done';")
    var emptyUrl5: CefStringUtf16T
    frame.executeJavaScript(frame, js.unsafePtr(),
      cast[ptr CefStringT](addr emptyUrl5), 0)
  if gDragTest and frame.isMain(frame) != 0 and not gDragSent:
    gDragSent = true
    let dragTask = dragTaskCreate(0)
    discard cefPostDelayedTask(TID_UI, addr dragTask.task, 300)
  if gCookieTest and frame.isMain(frame) != 0:
    let ctx = cefRequestContextGetGlobalContext()
    if ctx != nil:
      let mgr = ctx.getCookieManager(ctx, nil)
      if mgr != nil:
        var cookie: CefCookieT
        cookie.size = sizeof(CefCookieT).csize_t
        var cName = initCefStringAsciiOrEmpty("smoke")
        var cVal = initCefStringAsciiOrEmpty("crumb")
        var cDom = initCefStringAsciiOrEmpty("example.com")
        var cPath = initCefStringAsciiOrEmpty("/")
        cookie.name = cast[CefStringT](cName)
        cookie.value = cast[CefStringT](cVal)
        cookie.domain = cast[CefStringT](cDom)
        cookie.path = cast[CefStringT](cPath)
        var urlStr = initCefStringOrEmpty("https://example.com/")
        let cb = setCookieCallbackCreate()
        discard mgr.setCookie(mgr, urlStr.unsafePtr(), addr cookie,
          addr cb.callback)
        discard releaseRef(baseOf(mgr))
      discard releaseRef(baseOf(ctx))
  if gPrintTest and frame.isMain(frame) != 0:
    let host = browser.getHost(browser)
    if host != nil:
      if gOsrTest:
        # OSR: host.print() alone so the dialog/job handler path is
        # exercised without a preceding printToPdf.
        host.print(host)
      else:
        var pdfPath = initCefStringOrEmpty("build/print-smoke.pdf")
        let pdfCb = pdfPrintCallbackCreate()
        var pdfSettings: CefPdfPrintSettingsT
        pdfSettings.size = sizeof(CefPdfPrintSettingsT).csize_t
        host.printToPdf(host, pdfPath.unsafePtr(), addr pdfSettings,
          addr pdfCb.callback)
        host.print(host)
      discard releaseRef(baseOf(host))
  if gDevtoolsTest and frame.isMain(frame) != 0:
    let host = browser.getHost(browser)
    if host != nil:
      if gDevToolsObserver == nil:
        gDevToolsObserver = devToolsObserverCreate()
      discard host.addDevToolsMessageObserver(host,
        addr gDevToolsObserver.observer)
      let dict = cefDictionaryValueCreate()
      if dict != nil:
        var k = initCefStringAsciiOrEmpty("expression")
        var v = initCefStringAsciiOrEmpty("1+1")
        discard dict.setString(dict, k.unsafePtr(), v.unsafePtr())
        var m = initCefStringAsciiOrEmpty("Runtime.evaluate")
        discard host.executeDevToolsMethod(host, 1, m.unsafePtr(), dict)
        discard dict  # executeDevToolsMethod may take ownership; leak diagnostic
      discard releaseRef(baseOf(host))
  if gA11yTest and frame.isMain(frame) != 0:
    let host = browser.getHost(browser)
    if host != nil:
      host.setAccessibilityState(host, STATE_ENABLED)
      echo "[cefsimple] accessibility enabled"
      discard releaseRef(baseOf(host))
  if gFileSchemeTest and frame.isMain(frame) != 0:
    var fsJs = initCefStringOrEmpty(
      "document.title = document.body ? document.body.innerText : '';")
    var emptyUrl6: CefStringUtf16T
    frame.executeJavaScript(frame, fsJs.unsafePtr(),
      cast[ptr CefStringT](addr emptyUrl6), 0)
  freeUserfree(url)
  discard releaseRef(baseOf(browser))
  discard releaseRef(baseOf(frame))

proc loadHandlerCreate(parent: ptr ClientObj): ptr LoadHandlerObj =
  result = cast[ptr LoadHandlerObj](allocShared0(sizeof(LoadHandlerObj)))
  initBase[LoadHandlerObj](addr result.handler.base,
    sizeof(CefLoadHandlerT).csize_t)
  result.handler.base.release = loadRelease
  result.handler.onLoadEnd = loadOnLoadEnd
  result.parent = parent
  result.refCount = 1



# --------------------------------------------------------------------------
# Download handler (smoke mode: stage downloads to ./build/downloads)
# --------------------------------------------------------------------------

proc downloadCanDownload(self: ptr CefDownloadHandlerT;
    browser: ptr CefBrowserT; url: ptr CefStringT;
    requestMethod: ptr CefStringT): cint {.cdecl, raises: [].} =
  discard self
  discard url
  discard requestMethod
  discard releaseRef(baseOf(browser))
  1

proc downloadOnBeforeDownload(self: ptr CefDownloadHandlerT;
    browser: ptr CefBrowserT; item: ptr CefDownloadItemT;
    suggestedName: ptr CefStringT;
    callback: ptr CefBeforeDownloadCallbackT): cint {.cdecl, raises: [].} =
  discard self
  if gDownloadTest:
    var fileName = toNimString(cast[ptr CefStringUtf16T](suggestedName))
    let slash = fileName.rfind('/')
    if slash >= 0:
      fileName = fileName[slash + 1 .. ^1]
    if fileName.len == 0:
      fileName = "download"
    let outDir = "build" / "downloads"
    try:
      createDir(outDir)
    except Exception:
      discard
    var path = initCefStringOrEmpty(outDir / fileName)
    callback.cont(callback, path.unsafePtr(), 0)
  discard releaseRef(baseOf(browser))
  discard releaseRef(baseOf(item))
  discard releaseRef(baseOf(callback))
  if gDownloadTest: 1 else: 0

proc downloadOnDownloadUpdated(self: ptr CefDownloadHandlerT;
    browser: ptr CefBrowserT; item: ptr CefDownloadItemT;
    callback: ptr CefDownloadItemCallbackT) {.cdecl, raises: [].} =
  discard self
  if item.isComplete(item) != 0:
    let fullPath = item.getFullPath(item)
    echo "[cefsimple] download complete: ",
      toNimString(cast[ptr CefStringUtf16T](fullPath))
    freeUserfree(fullPath)
  discard releaseRef(baseOf(browser))
  discard releaseRef(baseOf(item))
  discard releaseRef(baseOf(callback))

proc downloadRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].} =
  let obj = cast[ptr DownloadHandlerObj](self)
  if decToZero(addr obj.refCount):
    freeShared(obj)
    return 1
  0

proc downloadHandlerCreate(): ptr DownloadHandlerObj =
  result = cast[ptr DownloadHandlerObj](allocShared0(sizeof(DownloadHandlerObj)))
  initBase[DownloadHandlerObj](addr result.handler.base,
    sizeof(CefDownloadHandlerT).csize_t)
  result.handler.base.release = downloadRelease
  result.handler.canDownload = downloadCanDownload
  result.handler.onBeforeDownload = downloadOnBeforeDownload
  result.handler.onDownloadUpdated = downloadOnDownloadUpdated
  result.refCount = 1

# --------------------------------------------------------------------------
# Permission handler (smoke mode: deny and report)
# --------------------------------------------------------------------------

proc permissionOnRequestMediaAccess(self: ptr CefPermissionHandlerT;
    browser: ptr CefBrowserT; frame: ptr CefFrameT;
    requestingOrigin: ptr CefStringT; requestedPermissions: Uint32T;
    callback: ptr CefMediaAccessCallbackT): cint {.cdecl, raises: [].} =
  discard self
  echo "[cefsimple] media permission requested: origin=",
    toNimString(cast[ptr CefStringUtf16T](requestingOrigin)),
    " perms=", requestedPermissions
  callback.cancel(callback)
  discard releaseRef(baseOf(browser))
  discard releaseRef(baseOf(frame))
  discard releaseRef(baseOf(callback))
  1

proc permissionOnShowPrompt(self: ptr CefPermissionHandlerT;
    browser: ptr CefBrowserT; promptId: Uint64T;
    requestingOrigin: ptr CefStringT; requestedPermissions: Uint32T;
    callback: ptr CefPermissionPromptCallbackT): cint {.cdecl, raises: [].} =
  discard self
  discard promptId
  echo "[cefsimple] permission prompt: origin=",
    toNimString(cast[ptr CefStringUtf16T](requestingOrigin)),
    " perms=", requestedPermissions
  callback.cont(callback, CEF_PERMISSION_RESULT_DENY)
  discard releaseRef(baseOf(browser))
  discard releaseRef(baseOf(callback))
  1

proc permissionRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].} =
  let obj = cast[ptr PermissionHandlerObj](self)
  if decToZero(addr obj.refCount):
    freeShared(obj)
    return 1
  0

proc permissionHandlerCreate(): ptr PermissionHandlerObj =
  result = cast[ptr PermissionHandlerObj](
    allocShared0(sizeof(PermissionHandlerObj)))
  initBase[PermissionHandlerObj](addr result.handler.base,
    sizeof(CefPermissionHandlerT).csize_t)
  result.handler.base.release = permissionRelease
  result.handler.onRequestMediaAccessPermission = permissionOnRequestMediaAccess
  result.handler.onShowPermissionPrompt = permissionOnShowPrompt
  result.refCount = 1

# --------------------------------------------------------------------------
# Keyboard handler (smoke mode: echo key events)
# --------------------------------------------------------------------------

proc keyboardOnKeyEvent(self: ptr CefKeyboardHandlerT;
    browser: ptr CefBrowserT; event: ptr CefKeyEventT;
    osEvent: CefEventHandleT): cint {.cdecl, raises: [].} =
  discard self
  discard osEvent
  echo "[cefsimple] key event type=", event.`type`.int,
    " windowsKeyCode=", event.windowsKeyCode,
    " character=", event.character.int
  discard releaseRef(baseOf(browser))
  0

proc keyboardRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].} =
  let obj = cast[ptr KeyboardHandlerObj](self)
  if decToZero(addr obj.refCount):
    freeShared(obj)
    return 1
  0

proc keyboardHandlerCreate(): ptr KeyboardHandlerObj =
  result = cast[ptr KeyboardHandlerObj](allocShared0(sizeof(KeyboardHandlerObj)))
  initBase[KeyboardHandlerObj](addr result.handler.base,
    sizeof(CefKeyboardHandlerT).csize_t)
  result.handler.base.release = keyboardRelease
  result.handler.onKeyEvent = keyboardOnKeyEvent
  result.refCount = 1

proc sendTestKey(browser: ptr CefBrowserT) {.raises: [].} =
  let host = browser.getHost(browser)
  if host == nil:
    return
  for evType in [CEF_KEY_EVENT_RAWKEYDOWN, CEF_KEY_EVENT_CHAR,
      CEF_KEY_EVENT_KEYUP]:
    var ev: CefKeyEventT
    ev.size = sizeof(CefKeyEventT).csize_t
    ev.`type` = evType
    ev.windowsKeyCode = 65
    ev.nativeKeyCode = 65
    ev.character = Char16T(97)
    ev.unmodifiedCharacter = Char16T(97)
    host.sendKeyEvent(host, addr ev)
  discard releaseRef(baseOf(host))

# --------------------------------------------------------------------------
# Scheme handler (smoke mode: nimtest://local/hello)
# --------------------------------------------------------------------------

proc schemeOpen(self: ptr CefResourceHandlerT;
    request: ptr CefRequestT; handleRequest: ptr cint;
    callback: ptr CefCallbackT): cint {.cdecl, raises: [].} =
  discard self
  handleRequest[] = 1
  discard request
  discard callback
  1

proc schemeGetResponseHeaders(self: ptr CefResourceHandlerT;
    response: ptr CefResponseT; responseLength: ptr Int64T;
    redirectUrl: ptr CefStringT) {.cdecl, raises: [].} =
  discard self
  discard redirectUrl
  response.setStatus(response, 200)
  var statusText = initCefStringAsciiOrEmpty("OK")
  response.setStatusText(response, statusText.unsafePtr())
  var mime = initCefStringAsciiOrEmpty("text/html")
  response.setMimeType(response, mime.unsafePtr())
  responseLength[] = -1
  discard response

proc schemeReadResponse(self: ptr CefResourceHandlerT; dataOut: pointer;
    bytesToRead: cint; bytesRead: ptr cint;
    callback: ptr CefCallbackT): cint {.cdecl, raises: [].} =
  let handler = cast[ptr SchemeResourceHandlerObj](self)
  discard releaseRef(baseOf(callback))
  let remaining = handler.contentLen - handler.offset
  let n = min(bytesToRead.int, remaining)
  if n > 0:
    copyMem(dataOut, unsafeAddr handler.content[handler.offset], n)
    handler.offset += n
  bytesRead[] = n.cint
  if n > 0: 1 else: 0

proc schemeRead(self: ptr CefResourceHandlerT; dataOut: pointer;
    bytesToRead: cint; bytesRead: ptr cint;
    callback: ptr CefResourceReadCallbackT): cint {.cdecl, raises: [].} =
  let handler = cast[ptr SchemeResourceHandlerObj](self)
  discard callback
  let remaining = handler.contentLen - handler.offset
  let n = min(bytesToRead.int, remaining)
  if n > 0:
    copyMem(dataOut, unsafeAddr handler.content[handler.offset], n)
    handler.offset += n
  bytesRead[] = n.cint
  if n > 0: 1 else: 0

proc schemeCancel(self: ptr CefResourceHandlerT) {.cdecl, raises: [].} =
  discard self

proc schemeResourceRelease(self: ptr CefBaseRefCountedT): cint {.
    cdecl, raises: [].} =
  let obj = cast[ptr SchemeResourceHandlerObj](self)
  if decToZero(addr obj.refCount):
    cFree(obj)
    return 1
  0

proc schemeResourceHandlerCreate(): ptr SchemeResourceHandlerObj =
  result = cast[ptr SchemeResourceHandlerObj](cMalloc(
    sizeof(SchemeResourceHandlerObj).csize_t))
  if result != nil:
    zeroMem(result, sizeof(SchemeResourceHandlerObj))
  initBase[SchemeResourceHandlerObj](addr result.handler.base,
    sizeof(CefResourceHandlerT).csize_t)
  result.handler.base.release = schemeResourceRelease
  result.handler.open = schemeOpen
  result.handler.getResponseHeaders = schemeGetResponseHeaders
  result.handler.readResponse = schemeReadResponse
  result.handler.read = schemeRead
  result.handler.cancel = schemeCancel
  const body =
    "<html><head><title>scheme-ok</title></head>" &
    "<body>scheme handler works</body></html>"
  copyMem(addr result.content[0], body.cstring, body.len)
  result.contentLen = body.len
  result.offset = 0
  result.refCount = 1

proc schemeFactoryCreate(self: ptr CefSchemeHandlerFactoryT;
    browser: ptr CefBrowserT; frame: ptr CefFrameT;
    schemeName: ptr CefStringT;
    request: ptr CefRequestT): ptr CefResourceHandlerT {.cdecl, raises: [].} =
  discard self
  # NOTE: factory-create params are borrowed here (releasing the
  # browser/frame/request corrupts the in-flight navigation on
  # CEF 158); intentionally not released.
  discard browser
  discard frame
  discard schemeName
  discard request
  addr schemeResourceHandlerCreate().handler

proc schemeFactoryRelease(self: ptr CefBaseRefCountedT): cint {.
    cdecl, raises: [].} =
  let obj = cast[ptr SchemeFactoryObj](self)
  if decToZero(addr obj.refCount):
    freeShared(obj)
    return 1
  0

proc schemeFactoryCreateObj(): ptr SchemeFactoryObj =
  result = cast[ptr SchemeFactoryObj](allocShared0(sizeof(SchemeFactoryObj)))
  initBase[SchemeFactoryObj](addr result.factory.base,
    sizeof(CefSchemeHandlerFactoryT).csize_t)
  result.factory.base.release = schemeFactoryRelease
  result.factory.create = schemeFactoryCreate
  result.refCount = 1

# --------------------------------------------------------------------------
# Remaining handler smoke modes (context menu, find, JS dialogs, drag)
# --------------------------------------------------------------------------

proc simpleRelease[T](obj: ptr T): cint {.raises: [].} =
  if decToZero(addr obj.refCount):
    freeShared(obj)
    return 1
  0

proc contextMenuRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].} =
  simpleRelease(cast[ptr ContextMenuHandlerObj](self))

proc findRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].} =
  simpleRelease(cast[ptr FindHandlerObj](self))

proc jsdialogRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].} =
  simpleRelease(cast[ptr JsdialogHandlerObj](self))

proc dragRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].} =
  simpleRelease(cast[ptr DragHandlerObj](self))

proc cookieVisitorRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].} =
  simpleRelease(cast[ptr CookieVisitorObj](self))

proc setCookieRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].} =
  simpleRelease(cast[ptr SetCookieCallbackObj](self))

proc printRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].} =
  simpleRelease(cast[ptr PrintHandlerObj](self))

proc mediaSinksRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].} =
  simpleRelease(cast[ptr MediaObserverObj](self))

proc devToolsRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].} =
  simpleRelease(cast[ptr DevToolsObserverObj](self))

proc pdfPrintRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].} =
  simpleRelease(cast[ptr PdfPrintCallbackObj](self))

proc mediaRouterInitRelease(self: ptr CefBaseRefCountedT): cint {.
    cdecl, raises: [].} =
  simpleRelease(cast[ptr MediaRouterInitCallbackObj](self))

proc pdfPrintOnFinished(self: ptr CefPdfPrintCallbackT;
    path: ptr CefStringT; ok: cint) {.cdecl, raises: [].} =
  discard self
  echo "[cefsimple] pdf print finished: ",
    toNimString(cast[ptr CefStringUtf16T](path)), " ok=", ok

proc pdfPrintCallbackCreate(): ptr PdfPrintCallbackObj =
  result = cast[ptr PdfPrintCallbackObj](
    allocShared0(sizeof(PdfPrintCallbackObj)))
  initBase[PdfPrintCallbackObj](addr result.callback.base,
    sizeof(CefPdfPrintCallbackT).csize_t)
  result.callback.base.release = pdfPrintRelease
  result.callback.onPdfPrintFinished = pdfPrintOnFinished
  result.refCount = 1

proc mediaObserverCreate(): ptr MediaObserverObj {.raises: [].}

proc mediaRouterInitOnComplete(self: ptr CefCompletionCallbackT) {.
    cdecl, raises: [].} =
  let obj = cast[ptr MediaRouterInitCallbackObj](self)
  echo "[cefsimple] media router initialized"
  if obj.router != nil:
    let observer = mediaObserverCreate()
    discard obj.router.addObserver(obj.router, addr observer.observer)
    obj.router.notifyCurrentSinks(obj.router)
    discard releaseRef(baseOf(obj.router))
    obj.router = nil

proc mediaRouterInitCreate(): ptr MediaRouterInitCallbackObj =
  result = cast[ptr MediaRouterInitCallbackObj](
    allocShared0(sizeof(MediaRouterInitCallbackObj)))
  initBase[MediaRouterInitCallbackObj](addr result.callback.base,
    sizeof(CefCompletionCallbackT).csize_t)
  result.callback.base.release = mediaRouterInitRelease
  result.callback.onComplete = mediaRouterInitOnComplete
  result.refCount = 1

proc contextMenuOnBefore(self: ptr CefContextMenuHandlerT;
    browser: ptr CefBrowserT; frame: ptr CefFrameT;
    params: ptr CefContextMenuParamsT;
    model: ptr CefMenuModelT) {.cdecl, raises: [].} =
  discard self
  let link = params.getLinkUrl(params)
  echo "[cefsimple] context menu: link=",
    toNimString(cast[ptr CefStringUtf16T](link))
  freeUserfree(link)
  discard model.clear(model)
  discard releaseRef(baseOf(browser))
  discard releaseRef(baseOf(frame))
  discard releaseRef(baseOf(params))
  discard releaseRef(baseOf(model))

proc findOnFindResult(self: ptr CefFindHandlerT; browser: ptr CefBrowserT;
    identifier: cint; count: cint; selectionRect: ptr CefRectT;
    activeMatchOrdinal: cint; finalUpdate: cint) {.cdecl, raises: [].} =
  discard self
  discard identifier
  discard selectionRect
  discard activeMatchOrdinal
  if finalUpdate != 0:
    echo "[cefsimple] find count=", count
  discard releaseRef(baseOf(browser))

proc jsdialogOn(self: ptr CefJsdialogHandlerT; browser: ptr CefBrowserT;
    originUrl: ptr CefStringT; dialogType: CefJsdialogTypeT;
    messageText: ptr CefStringT; defaultPromptText: ptr CefStringT;
    callback: ptr CefJsdialogCallbackT;
    suppressMessage: ptr cint): cint {.cdecl, raises: [].} =
  discard self
  discard originUrl
  discard defaultPromptText
  echo "[cefsimple] jsdialog type=", dialogType.int, " message=",
    toNimString(cast[ptr CefStringUtf16T](messageText))
  discard suppressMessage
  var emptyInput: CefStringUtf16T
  callback.cont(callback, 1, cast[ptr CefStringT](addr emptyInput))
  discard releaseRef(baseOf(browser))
  1

proc jsdialogOnBeforeUnload(self: ptr CefJsdialogHandlerT;
    browser: ptr CefBrowserT; messageText: ptr CefStringT;
    isReload: cint;
    callback: ptr CefJsdialogCallbackT): cint {.cdecl, raises: [].} =
  discard self
  discard messageText
  discard isReload
  var emptyInput: CefStringUtf16T
  callback.cont(callback, 1, cast[ptr CefStringT](addr emptyInput))
  discard releaseRef(baseOf(browser))
  1

proc dragOnEnter(self: ptr CefDragHandlerT; browser: ptr CefBrowserT;
    dragData: ptr CefDragDataT; mask: CefDragOperationsMaskT): cint {.
    cdecl, raises: [].} =
  discard self
  discard mask
  let frag = dragData.getFragmentText(dragData)
  echo "[cefsimple] drag enter: fragment=",
    toNimString(cast[ptr CefStringUtf16T](frag)),
    " isFile=", dragData.isFile(dragData)
  freeUserfree(frag)
  discard releaseRef(baseOf(browser))
  discard releaseRef(baseOf(dragData))
  DRAG_OPERATION_COPY.int.cint

proc contextMenuHandlerCreate(): ptr ContextMenuHandlerObj =
  result = cast[ptr ContextMenuHandlerObj](
    allocShared0(sizeof(ContextMenuHandlerObj)))
  initBase[ContextMenuHandlerObj](addr result.handler.base,
    sizeof(CefContextMenuHandlerT).csize_t)
  result.handler.base.release = contextMenuRelease
  result.handler.onBeforeContextMenu = contextMenuOnBefore
  result.refCount = 1

proc findHandlerCreate(): ptr FindHandlerObj =
  result = cast[ptr FindHandlerObj](allocShared0(sizeof(FindHandlerObj)))
  initBase[FindHandlerObj](addr result.handler.base,
    sizeof(CefFindHandlerT).csize_t)
  result.handler.base.release = findRelease
  result.handler.onFindResult = findOnFindResult
  result.refCount = 1

proc jsdialogHandlerCreate(): ptr JsdialogHandlerObj =
  result = cast[ptr JsdialogHandlerObj](allocShared0(sizeof(JsdialogHandlerObj)))
  initBase[JsdialogHandlerObj](addr result.handler.base,
    sizeof(CefJsdialogHandlerT).csize_t)
  result.handler.base.release = jsdialogRelease
  result.handler.onJsdialog = jsdialogOn
  result.handler.onBeforeUnloadDialog = jsdialogOnBeforeUnload
  result.refCount = 1

proc dragHandlerCreate(): ptr DragHandlerObj =
  result = cast[ptr DragHandlerObj](allocShared0(sizeof(DragHandlerObj)))
  initBase[DragHandlerObj](addr result.handler.base,
    sizeof(CefDragHandlerT).csize_t)
  result.handler.base.release = dragRelease
  result.handler.onDragEnter = dragOnEnter
  result.refCount = 1

proc cookieVisit(self: ptr CefCookieVisitorT; cookie: ptr CefCookieT;
    count: cint; total: cint;
    deleteCookie: ptr cint): cint {.
    cdecl, raises: [].} =
  discard self
  deleteCookie[] = 0
  echo "[cefsimple] cookie ", count, "/", total, ": ",
    toNimString(cast[ptr CefStringUtf16T](addr cookie.name)), "=",
    toNimString(cast[ptr CefStringUtf16T](addr cookie.value))
  # NOTE: CefCookieT is a plain data struct snapshot, not refcounted.
  1

proc cookieVisitorCreate(): ptr CookieVisitorObj =
  result = cast[ptr CookieVisitorObj](allocShared0(sizeof(CookieVisitorObj)))
  initBase[CookieVisitorObj](addr result.visitor.base,
    sizeof(CefCookieVisitorT).csize_t)
  result.visitor.base.release = cookieVisitorRelease
  result.visitor.visit = cookieVisit
  result.refCount = 1

proc setCookieOnComplete(self: ptr CefSetCookieCallbackT;
    success: cint) {.cdecl, raises: [].} =
  discard self
  echo "[cefsimple] set-cookie success=", success
  let ctx = cefRequestContextGetGlobalContext()
  if ctx != nil:
    let mgr = ctx.getCookieManager(ctx, nil)
    if mgr != nil:
      var url = initCefStringOrEmpty("https://example.com")
      let visitor = cookieVisitorCreate()
      discard mgr.visitUrlCookies(mgr, url.unsafePtr(), 1,
        addr visitor.visitor)
      discard releaseRef(baseOf(mgr))
    discard releaseRef(baseOf(ctx))

proc setCookieCallbackCreate(): ptr SetCookieCallbackObj {.raises: [].} =
  result = cast[ptr SetCookieCallbackObj](
    allocShared0(sizeof(SetCookieCallbackObj)))
  initBase[SetCookieCallbackObj](addr result.callback.base,
    sizeof(CefSetCookieCallbackT).csize_t)
  result.callback.base.release = setCookieRelease
  result.callback.onComplete = setCookieOnComplete
  result.refCount = 1

proc printOnPrintStart(self: ptr CefPrintHandlerT;
    browser: ptr CefBrowserT) {.cdecl, raises: [].} =
  discard self
  echo "[cefsimple] print start"
  discard releaseRef(baseOf(browser))

proc populateDefaultPrintSettings(settings: ptr CefPrintSettingsT) {.
    raises: [].} =
  ## CEF 158 supplies blank defaults (empty device, dpi=0); the client
  ## must populate them or Chromium aborts with "selected printer is
  ## not available" before ever showing a dialog.
  let device = getEnv("NIM_CEF_PRINT_DEVICE")
  if device.len > 0:
    var devName = initCefStringOrEmpty(device)
    settings.setDeviceName(settings, devName.unsafePtr())
  settings.setSelectionOnly(settings, 0)
  settings.setOrientation(settings, 0)
  settings.setColorModel(settings, COLOR_MODEL_COLOR)
  settings.setCopies(settings, 1)
  settings.setCollate(settings, 1)
  settings.setDpi(settings, 100)
  settings.setDuplexMode(settings, DUPLEX_MODE_SIMPLEX)
  var physicalSize: CefSizeT
  physicalSize.width = 850
  physicalSize.height = 1100
  var printableArea: CefRectT
  printableArea.x = 25
  printableArea.y = 25
  printableArea.width = 800
  printableArea.height = 1050
  settings.setPrinterPrintableArea(settings, addr physicalSize,
    addr printableArea, 0)

proc printOnPrintSettings(self: ptr CefPrintHandlerT;
    browser: ptr CefBrowserT; settings: ptr CefPrintSettingsT;
    getDefaults: cint) {.cdecl, raises: [].} =
  discard self
  echo "[cefsimple] print settings getDefaults=", getDefaults
  if getDefaults != 0:
    populateDefaultPrintSettings(settings)
  discard releaseRef(baseOf(browser))
  discard releaseRef(baseOf(settings))

proc printDialogTaskExecute(self: ptr CefTaskT) {.cdecl, raises: [].} =
  let task = cast[ptr PrintDialogTaskObj](self)
  let callback = task.callback
  task.callback = nil
  if callback != nil:
    # Simulate the user dismissing the dialog. Done from a delayed
    # task because calling cont()/cancel() synchronously inside
    # OnPrintDialog traps in CEF. With no device configured we cancel:
    # cont() with an empty device name traps inside CEF 158 when no
    # default printer exists (verified), whereas cancel() is clean.
    if getEnv("NIM_CEF_PRINT_DEVICE").len == 0:
      echo "[cefsimple] print dialog cancelled (no device configured)"
      callback.cancel(callback)
      return
    let settings = cefPrintSettingsCreate()
    if settings != nil:
      populateDefaultPrintSettings(settings)
      # Deliberately do not release settings or callback after cont():
      # on CEF 158 the print pipeline keeps borrowed pointers to both
      # into asynchronous job processing, and releasing the settings
      # reliably traps (verified empirically). Both leak one reference
      # per print job; acceptable for a dialog-accept smoke path.
      callback.cont(callback, settings)

proc printDialogTaskRelease(self: ptr CefBaseRefCountedT): cint {.cdecl,
    raises: [].} =
  let obj = cast[ptr PrintDialogTaskObj](self)
  if decToZero(addr obj.refCount):
    if obj.callback != nil:
      discard releaseRef(baseOf(obj.callback))
    freeShared(obj)
    return 1
  0

proc printDialogTaskCreate(
    callback: ptr CefPrintDialogCallbackT): ptr PrintDialogTaskObj {.
    raises: [].} =
  result = cast[ptr PrintDialogTaskObj](
    allocShared0(sizeof(PrintDialogTaskObj)))
  initBase[PrintDialogTaskObj](addr result.task.base,
    sizeof(CefTaskT).csize_t)
  result.task.base.release = printDialogTaskRelease
  result.task.execute = printDialogTaskExecute
  result.callback = callback
  result.refCount = 1

proc printOnPrintDialog(self: ptr CefPrintHandlerT;
    browser: ptr CefBrowserT; hasSelection: cint;
    callback: ptr CefPrintDialogCallbackT): cint {.cdecl, raises: [].} =
  discard self
  echo "[cefsimple] print dialog handled hasSelection=", hasSelection
  # Simulate the user accepting the dialog: defer cont() to a delayed
  # task (synchronous cont() traps; returning 1 without cont() stalls
  # the print job). Ownership of callback transfers to the task.
  let task = printDialogTaskCreate(callback)
  discard cefPostDelayedTask(TID_UI, addr task.task, 500)
  discard releaseRef(baseOf(browser))
  1

proc printOnPrintJob(self: ptr CefPrintHandlerT; browser: ptr CefBrowserT;
    documentName: ptr CefStringT; pdfFilePath: ptr CefStringT;
    callback: ptr CefPrintJobCallbackT): cint {.cdecl, raises: [].} =
  discard self
  discard pdfFilePath
  echo "[cefsimple] print job: ",
    toNimString(cast[ptr CefStringUtf16T](documentName))
  callback.cont(callback)
  discard releaseRef(baseOf(browser))
  discard releaseRef(baseOf(callback))
  1

proc printOnPrintReset(self: ptr CefPrintHandlerT;
    browser: ptr CefBrowserT) {.cdecl, raises: [].} =
  discard self
  echo "[cefsimple] print reset"
  discard releaseRef(baseOf(browser))

proc mediaOnSinks(self: ptr CefMediaObserverT; sinksCount: csize_t;
    sinks: ptr ptr CefMediaSinkT) {.cdecl, raises: [].} =
  discard self
  discard sinks
  echo "[cefsimple] media sinks=", sinksCount.int

proc mediaObserverCreate(): ptr MediaObserverObj =
  result = cast[ptr MediaObserverObj](allocShared0(sizeof(MediaObserverObj)))
  initBase[MediaObserverObj](addr result.observer.base,
    sizeof(CefMediaObserverT).csize_t)
  result.observer.base.release = mediaSinksRelease
  result.observer.onSinks = mediaOnSinks
  result.refCount = 1

proc devToolsOnMessage(self: ptr CefDevToolsMessageObserverT;
    browser: ptr CefBrowserT; message: pointer;
    messageSize: csize_t): cint {.cdecl, raises: [].} =
  discard self
  var text = newString(messageSize.int)
  if messageSize > 0:
    copyMem(addr text[0], message, messageSize.int)
  echo "[cefsimple] devtools message: ", text
  discard releaseRef(baseOf(browser))
  1

proc devToolsOnMethodResult(self: ptr CefDevToolsMessageObserverT;
    browser: ptr CefBrowserT; messageId: cint; success: cint;
    result: pointer; resultSize: csize_t) {.cdecl, raises: [].} =
  discard self
  discard result
  discard resultSize
  echo "[cefsimple] devtools result id=", messageId, " success=", success
  discard releaseRef(baseOf(browser))

proc devToolsObserverCreate(): ptr DevToolsObserverObj {.raises: [].} =
  result = cast[ptr DevToolsObserverObj](
    allocShared0(sizeof(DevToolsObserverObj)))
  initBase[DevToolsObserverObj](addr result.observer.base,
    sizeof(CefDevToolsMessageObserverT).csize_t)
  result.observer.base.release = devToolsRelease
  result.observer.onDevToolsMessage = devToolsOnMessage
  result.observer.onDevToolsMethodResult = devToolsOnMethodResult
  result.refCount = 1

proc printHandlerCreate(): ptr PrintHandlerObj =
  result = cast[ptr PrintHandlerObj](allocShared0(sizeof(PrintHandlerObj)))
  initBase[PrintHandlerObj](addr result.handler.base,
    sizeof(CefPrintHandlerT).csize_t)
  result.handler.base.release = printRelease
  result.handler.onPrintStart = printOnPrintStart
  result.handler.onPrintSettings = printOnPrintSettings
  result.handler.onPrintDialog = printOnPrintDialog
  result.handler.onPrintJob = printOnPrintJob
  result.handler.onPrintReset = printOnPrintReset
  result.refCount = 1


# --------------------------------------------------------------------------
# Render handler (OSR mode) + accessibility handler
# --------------------------------------------------------------------------

proc a11yRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].} =
  simpleRelease(cast[ptr AccessibilityHandlerObj](self))

proc renderRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].} =
  let obj = cast[ptr RenderHandlerObj](self)
  if decToZero(addr obj.refCount):
    if obj.accessibilityHandler != nil:
      discard releaseRef(baseOf(addr obj.accessibilityHandler.handler))
    freeShared(obj)
    return 1
  0

proc a11yOnTreeChange(self: ptr CefAccessibilityHandlerT;
    value: ptr CefValueT) {.cdecl, raises: [].} =
  discard self
  echo "[cefsimple] accessibility tree changed"
  if value != nil:
    discard releaseRef(baseOf(value))

proc accessibilityHandlerCreate(): ptr AccessibilityHandlerObj =
  result = cast[ptr AccessibilityHandlerObj](
    allocShared0(sizeof(AccessibilityHandlerObj)))
  initBase[AccessibilityHandlerObj](addr result.handler.base,
    sizeof(CefAccessibilityHandlerT).csize_t)
  result.handler.base.release = a11yRelease
  result.handler.onAccessibilityTreeChange = a11yOnTreeChange
  result.refCount = 1

proc renderGetViewRect(self: ptr CefRenderHandlerT;
    browser: ptr CefBrowserT; rect: ptr CefRectT) {.
    cdecl, raises: [].} =
  discard self
  rect.x = 0
  rect.y = 0
  rect.width = 800
  rect.height = 600
  discard releaseRef(baseOf(browser))

proc renderOnPaint(self: ptr CefRenderHandlerT; browser: ptr CefBrowserT;
    `type`: CefPaintElementTypeT; dirtyRectsCount: csize_t;
    dirtyRects: ptr CefRectT; buffer: pointer;
    width: cint; height: cint) {.cdecl, raises: [].} =
  discard self
  discard browser
  discard `type`
  discard dirtyRectsCount
  discard dirtyRects
  discard buffer
  discard width
  discard height

proc renderGetAccessibilityHandler(self: ptr CefRenderHandlerT):
    ptr CefAccessibilityHandlerT {.cdecl, raises: [].} =
  let handler = cast[ptr RenderHandlerObj](self)
  if gA11yTest and handler.accessibilityHandler != nil:
    addRef(baseOf(addr handler.accessibilityHandler.handler))
    return addr handler.accessibilityHandler.handler
  nil

proc renderHandlerCreate(): ptr RenderHandlerObj =
  result = cast[ptr RenderHandlerObj](allocShared0(sizeof(RenderHandlerObj)))
  initBase[RenderHandlerObj](addr result.handler.base,
    sizeof(CefRenderHandlerT).csize_t)
  result.handler.base.release = renderRelease
  result.handler.getViewRect = renderGetViewRect
  result.handler.onPaint = renderOnPaint
  result.handler.getAccessibilityHandler = renderGetAccessibilityHandler
  result.accessibilityHandler = accessibilityHandlerCreate()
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

proc clientGetDownloadHandler(self: ptr CefClientT): ptr CefDownloadHandlerT {.
    cdecl, raises: [].} =
  let handler = cast[ptr ClientObj](self)
  if gDownloadTest and handler.downloadHandler != nil:
    addRef(baseOf(addr handler.downloadHandler.handler))
    return addr handler.downloadHandler.handler
  nil

proc clientGetPermissionHandler(self: ptr CefClientT): ptr CefPermissionHandlerT {.
    cdecl, raises: [].} =
  let handler = cast[ptr ClientObj](self)
  if gPermissionTest and handler.permissionHandler != nil:
    addRef(baseOf(addr handler.permissionHandler.handler))
    return addr handler.permissionHandler.handler
  nil

proc clientGetKeyboardHandler(self: ptr CefClientT): ptr CefKeyboardHandlerT {.
    cdecl, raises: [].} =
  let handler = cast[ptr ClientObj](self)
  if gKeyboardTest and handler.keyboardHandler != nil:
    addRef(baseOf(addr handler.keyboardHandler.handler))
    return addr handler.keyboardHandler.handler
  nil

proc clientGetContextMenuHandler(self: ptr CefClientT): ptr CefContextMenuHandlerT {.
    cdecl, raises: [].} =
  let handler = cast[ptr ClientObj](self)
  if gContextMenuTest and handler.contextMenuHandler != nil:
    addRef(baseOf(addr handler.contextMenuHandler.handler))
    return addr handler.contextMenuHandler.handler
  nil

proc clientGetFindHandler(self: ptr CefClientT): ptr CefFindHandlerT {.
    cdecl, raises: [].} =
  let handler = cast[ptr ClientObj](self)
  if gFindTest and handler.findHandler != nil:
    addRef(baseOf(addr handler.findHandler.handler))
    return addr handler.findHandler.handler
  nil

proc clientGetJsdialogHandler(self: ptr CefClientT): ptr CefJsdialogHandlerT {.
    cdecl, raises: [].} =
  let handler = cast[ptr ClientObj](self)
  if gJsdialogTest and handler.jsdialogHandler != nil:
    addRef(baseOf(addr handler.jsdialogHandler.handler))
    return addr handler.jsdialogHandler.handler
  nil

proc clientGetDragHandler(self: ptr CefClientT): ptr CefDragHandlerT {.
    cdecl, raises: [].} =
  let handler = cast[ptr ClientObj](self)
  if gDragTest and handler.dragHandler != nil:
    addRef(baseOf(addr handler.dragHandler.handler))
    return addr handler.dragHandler.handler
  nil

proc clientGetPrintHandler(self: ptr CefClientT): ptr CefPrintHandlerT {.
    cdecl, raises: [].} =
  let handler = cast[ptr ClientObj](self)
  if gPrintTest and handler.printHandler != nil:
    addRef(baseOf(addr handler.printHandler.handler))
    return addr handler.printHandler.handler
  nil

proc clientGetRenderHandler(self: ptr CefClientT): ptr CefRenderHandlerT {.
    cdecl, raises: [].} =
  let handler = cast[ptr ClientObj](self)
  if gOsrTest and handler.renderHandler != nil:
    addRef(baseOf(addr handler.renderHandler.handler))
    return addr handler.renderHandler.handler
  nil

proc clientCreate(): ptr ClientObj =
  result = cast[ptr ClientObj](allocShared0(sizeof(ClientObj)))
  initBase[ClientObj](addr result.client.base, sizeof(CefClientT).csize_t)
  result.client.base.release = clientRelease
  result.client.getLifeSpanHandler = clientGetLifeSpanHandler
  result.client.getDisplayHandler = clientGetDisplayHandler
  result.client.getLoadHandler = clientGetLoadHandler
  result.client.getDownloadHandler = clientGetDownloadHandler
  result.client.getPermissionHandler = clientGetPermissionHandler
  result.client.getKeyboardHandler = clientGetKeyboardHandler
  result.client.getRenderHandler = clientGetRenderHandler
  result.client.getContextMenuHandler = clientGetContextMenuHandler
  result.client.getFindHandler = clientGetFindHandler
  result.client.getJsdialogHandler = clientGetJsdialogHandler
  result.client.getDragHandler = clientGetDragHandler
  result.client.getPrintHandler = clientGetPrintHandler
  result.displayHandler = displayHandlerCreate(result)
  result.lifeSpanHandler = lifeSpanHandlerCreate(result)
  result.loadHandler = loadHandlerCreate(result)
  result.downloadHandler = downloadHandlerCreate()
  result.permissionHandler = permissionHandlerCreate()
  result.keyboardHandler = keyboardHandlerCreate()
  result.renderHandler = renderHandlerCreate()
  result.contextMenuHandler = contextMenuHandlerCreate()
  result.findHandler = findHandlerCreate()
  result.jsdialogHandler = jsdialogHandlerCreate()
  result.dragHandler = dragHandlerCreate()
  result.printHandler = printHandlerCreate()
  result.refCount = 1
  if gClient == nil:
    gClient = result

# --------------------------------------------------------------------------
# BrowserView delegate
# --------------------------------------------------------------------------

proc windowDelegateCreate(browserView: ptr CefBrowserViewT;
    runtimeStyle: CefRuntimeStyleT;
    initialShowState: CefShowStateT;
    owner: ptr ClientObj;
    browserView2: ptr CefBrowserViewT = nil): ptr WindowDelegateObj {.raises: [].}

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
    owner: ptr ClientObj): ptr BrowserViewDelegateObj {.raises: [].} =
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
  if gTwoContexts:
    var boxSettings: CefBoxLayoutSettingsT
    boxSettings.size = sizeof(CefBoxLayoutSettingsT).csize_t
    boxSettings.horizontal = 1
    boxSettings.defaultFlex = 1
    let layout = window.base.setToBoxLayout(addr window.base, addr boxSettings)
    if layout != nil and delegate.owner != nil:
      delegate.owner.layout = layout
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
  if delegate.browserView2 != nil:
    discard releaseRef(baseOf(delegate.browserView2))
    delegate.browserView2 = nil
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
    owner: ptr ClientObj;
    browserView2: ptr CefBrowserViewT = nil): ptr WindowDelegateObj {.raises: [].} =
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
  result.browserView2 = browserView2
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

proc makeRequestContext(cacheSuffix: string): ptr CefRequestContextT {.
    raises: [].} =
  var settings: CefRequestContextSettingsT
  settings.size = sizeof(CefRequestContextSettingsT).csize_t
  var baseDir = "/tmp"
  try:
    baseDir = getCurrentDir()
  except Exception:
    discard
  var cachePath = initCefStringOrEmpty(baseDir & "/build/cef-cache/" & cacheSuffix)
  settings.cachePath = cast[CefStringT](cachePath)
  cefRequestContextCreateContext(addr settings, nil)

proc postQuitTaskIfRequested(commandLine: ptr CefCommandLineT) {.raises: [].} =
  # --quit-after-ms=N posts a task that quits the message loop after
  # N milliseconds (cefShutdown then closes browsers).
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
  var twoCtxSwitch = asciiString("two-contexts")
  if commandLine.hasSwitch(commandLine, twoCtxSwitch.unsafePtr()) != 0:
    gTwoContexts = true
  var dlSwitch = asciiString("download-test")
  if commandLine.hasSwitch(commandLine, dlSwitch.unsafePtr()) != 0:
    gDownloadTest = true
  var permSwitch = asciiString("permission-test")
  if commandLine.hasSwitch(commandLine, permSwitch.unsafePtr()) != 0:
    gPermissionTest = true
  var kbSwitch = asciiString("keyboard-test")
  if commandLine.hasSwitch(commandLine, kbSwitch.unsafePtr()) != 0:
    gKeyboardTest = true
  var schemeSwitch = asciiString("scheme-test")
  if commandLine.hasSwitch(commandLine, schemeSwitch.unsafePtr()) != 0:
    gSchemeTest = true
    let factory = schemeFactoryCreateObj()
    var schemeName = asciiString("nimtest")
    var domainName = asciiString("local")
    discard cefRegisterSchemeHandlerFactory(schemeName.unsafePtr(),
      domainName.unsafePtr(), addr factory.factory)
    # Factory ownership transferred to the registry; our creation ref
    # is intentionally leaked (registry holds it for process lifetime).
    url = asciiString("nimtest://local/hello")
  var cmSwitch = asciiString("contextmenu-test")
  if commandLine.hasSwitch(commandLine, cmSwitch.unsafePtr()) != 0:
    gContextMenuTest = true
  var findSwitch = asciiString("find-test")
  if commandLine.hasSwitch(commandLine, findSwitch.unsafePtr()) != 0:
    gFindTest = true
  var jsdSwitch = asciiString("jsdialog-test")
  if commandLine.hasSwitch(commandLine, jsdSwitch.unsafePtr()) != 0:
    gJsdialogTest = true
  var dragSwitch = asciiString("drag-test")
  if commandLine.hasSwitch(commandLine, dragSwitch.unsafePtr()) != 0:
    gDragTest = true
  var cookieSwitch = asciiString("cookie-test")
  if commandLine.hasSwitch(commandLine, cookieSwitch.unsafePtr()) != 0:
    gCookieTest = true
  var printSwitch = asciiString("print-test")
  if commandLine.hasSwitch(commandLine, printSwitch.unsafePtr()) != 0:
    gPrintTest = true
  var mrSwitch = asciiString("mediarouter-test")
  if commandLine.hasSwitch(commandLine, mrSwitch.unsafePtr()) != 0:
    gMediaRouterTest = true
  var dtSwitch = asciiString("devtools-test")
  if commandLine.hasSwitch(commandLine, dtSwitch.unsafePtr()) != 0:
    gDevtoolsTest = true
  var a11ySwitch = asciiString("a11y-test")
  if commandLine.hasSwitch(commandLine, a11ySwitch.unsafePtr()) != 0:
    gA11yTest = true
  var osrSwitch = asciiString("osr-test")
  if commandLine.hasSwitch(commandLine, osrSwitch.unsafePtr()) != 0:
    gOsrTest = true
  var fsSwitch = asciiString("filescheme-test")
  if commandLine.hasSwitch(commandLine, fsSwitch.unsafePtr()) != 0:
    gFileSchemeTest = true
    try:
      createDir("build/filescheme")
      writeFile("build/filescheme/smoke.txt", "from-file")
    except Exception:
      discard
    gResourceManager = newResourceManager()
    var absRoot = "build/filescheme"
    try:
      absRoot = getCurrentDir() / "build" / "filescheme"
    except Exception:
      discard
    discard gResourceManager.addDirectoryProvider("filescheme", "local",
      absRoot)
    url = asciiString("filescheme://local/smoke.txt")

  var browserSettings: CefBrowserSettingsT
  browserSettings.size = sizeof(CefBrowserSettingsT).csize_t

  if gOsrTest:
    # OSR mode: windowless browser driven by CefRenderHandler. The
    # drag/print/accessibility handlers are only consulted by CEF in
    # this mode (verified empirically - see README dispositions).
    var winInfo: CefWindowInfoT
    winInfo.size = sizeof(CefWindowInfoT).csize_t
    winInfo.windowlessRenderingEnabled = 1
    winInfo.bounds.x = 0
    winInfo.bounds.y = 0
    winInfo.bounds.width = 800
    winInfo.bounds.height = 600
    discard cefBrowserHostCreateBrowser(addr winInfo, addr gClient.client,
      url.unsafePtr(), addr browserSettings, nil, nil)
    postQuitTaskIfRequested(commandLine)
    return

  var secondContext: ptr CefRequestContextT = nil
  if gTwoContexts:
    secondContext = makeRequestContext("ctx-b")

  let browserViewDelegate =
    browserViewDelegateCreate(CEF_RUNTIME_STYLE_DEFAULT, gClient)
  let browserView = cefBrowserViewCreate(addr gClient.client,
    url.unsafePtr(), addr browserSettings, nil, nil,
    addr browserViewDelegate.delegate)
  doAssert browserView != nil
  gClient.browserView = browserView

  if secondContext != nil:
    # Ownership of our ref transfers to the client; the second
    # BrowserView is created from it in OnWindowCreated.
    gClient.context2 = secondContext

  let windowDelegate = windowDelegateCreate(browserView,
    CEF_RUNTIME_STYLE_DEFAULT, CEF_SHOW_STATE_NORMAL, gClient)
  doAssert windowDelegate != nil
  discard cefWindowCreateTopLevel(addr windowDelegate.delegate)

  if gMediaRouterTest:
    let initCb = mediaRouterInitCreate()
    let router = cefMediaRouterGetGlobal(addr initCb.callback)
    if router != nil:
      initCb.router = router

  postQuitTaskIfRequested(commandLine)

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

proc appOnRegisterCustomSchemes(self: ptr CefAppT;
    registrar: ptr CefSchemeRegistrarT) {.cdecl, raises: [].} =
  discard self
  # NOTE: CEF requires schemes to be registered identically in all
  # processes; command-line switches are not reliably propagated to
  # subprocess argv, so register unconditionally (factories are only
  # installed in the respective smoke modes, in the browser process).
  let options = (CEF_SCHEME_OPTION_STANDARD.int or
    CEF_SCHEME_OPTION_LOCAL.int or CEF_SCHEME_OPTION_SECURE.int or
    CEF_SCHEME_OPTION_FETCH_ENABLED.int).cint
  var nimtestName = initCefStringAsciiOrEmpty("nimtest")
  discard registrar.addCustomScheme(registrar, nimtestName.unsafePtr(),
    options)
  var fileName = initCefStringAsciiOrEmpty("filescheme")
  discard registrar.addCustomScheme(registrar, fileName.unsafePtr(), options)

proc appOnBeforeCommandLine(self: ptr CefAppT;
    processType: ptr CefStringT;
    commandLine: ptr CefCommandLineT) {.cdecl, raises: [].} =
  discard self
  discard processType
  # Disable the Chromium zygote: zygote children are forked from the
  # browser process mid-Nim-main, inheriting Nim runtime/stack state;
  # on this platform they intermittently report stack-smashing at
  # subprocess shutdown (deterministic under parallel termination,
  # also reproduced with upstream's C example - see README). Without
  # the zygote, subprocesses are exec'd directly (still sandboxed via
  # namespace/seccomp) at a small startup cost.
  var sw = initCefStringAsciiOrEmpty("no-zygote")
  commandLine.appendSwitch(commandLine, sw.unsafePtr())

proc appCreate(): ptr AppObj =
  result = cast[ptr AppObj](allocShared0(sizeof(AppObj)))
  initBase[AppObj](addr result.app.base, sizeof(CefAppT).csize_t)
  result.app.base.release = appRelease
  result.app.getBrowserProcessHandler = appGetBrowserProcessHandler
  installRenderBridge(addr result.app)
  result.app.onRegisterCustomSchemes = appOnRegisterCustomSchemes
  result.app.onBeforeCommandLineProcessing = appOnBeforeCommandLine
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
