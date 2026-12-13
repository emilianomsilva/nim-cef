## Pure-Nim bridge between JavaScript in guest pages and the browser
## process, built on CEF's V8 handler + process-message APIs (the same
## mechanisms CefMessageRouter wraps in C++, reimplemented here because
## the message router has no C API).
##
## JavaScript side (installed in every frame context by the renderer
## handler):
##
##   window.__nimBridge.query(data: string): Promise<string>
##     Sends `data` to the browser handler registered with
##     `installBrowserBridge` and resolves with its response string
##     (rejects with an Error containing the response on failure).
##
##   window.__nimBridgeEvent: ((payload: string) => void) | undefined
##     Set this from page JS to receive push events sent with
##     `sendBridgeEvent`.
##
## Browser side: `installBrowserBridge(client, handler)` hooks the
## client's `onProcessMessageReceived`. Renderer side:
## `installRenderBridge(app)` hooks the app's render process handler.
## Both are process-wide singletons (one bridge handler per client
## pointer; one render handler per renderer process).
##
## Threading: all callbacks run on the CEF UI thread (browser process)
## or the renderer main thread, and the registered handler proc must be
## `{.raises: [].}`.

import std/[json, tables]

import cef/raw/cef_all
import cef/core/strings
import cef/core/refs

type
  BridgeHandler* = proc (browserId: cint; request: string):
    tuple[response: string, success: bool] {.raises: [].}

# --------------------------------------------------------------------------
# Small refcount helpers for bridge-owned handler objects.
# --------------------------------------------------------------------------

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

proc userfreeToString(u: CefStringUserfreeT): string {.raises: [].} =
  if u == nil:
    return ""
  result = toNimString(cast[ptr CefStringUtf16T](u))
  freeUserfree(cast[CefStringUserfreeUtf16T](u))

proc messageName(msg: ptr CefProcessMessageT): string {.raises: [].} =
  userfreeToString(msg.getName(msg))

proc argString(args: ptr CefListValueT; index: csize_t): string {.raises: [].} =
  userfreeToString(args.getString(args, index))

# --------------------------------------------------------------------------
# Browser side
# --------------------------------------------------------------------------

var browserHandlers = initTable[uint, BridgeHandler]()

proc browserOnProcessMessage(self: ptr CefClientT; browser: ptr CefBrowserT;
    frame: ptr CefFrameT; sourceProcess: CefProcessIdT;
    message: ptr CefProcessMessageT): cint {.cdecl, raises: [].} =
  discard sourceProcess
  var handled: cint = 0
  if messageName(message) == "nimBridge.query":
    handled = 1
    let args = takeOwned(message.getArgumentList(message))
    let queryId = args.borrow().getInt(args.borrow(), 0)
    let request = argString(args.borrow(), 1)
    var response = "{\"error\":\"no bridge handler registered\"}"
    var success = false
    let handler = browserHandlers.getOrDefault(cast[uint](self))
    if handler != nil:
      (response, success) = handler(browser.getIdentifier(browser), request)

    var respName = initCefStringAsciiOrEmpty("nimBridge.response")
    var respMsg = takeOwned(cefProcessMessageCreate(respName.unsafePtr()))
    let respArgs = takeOwned(respMsg.borrow().getArgumentList(
      respMsg.borrow()))
    discard respArgs.borrow().setInt(respArgs.borrow(), 0, queryId)
    discard respArgs.borrow().setInt(respArgs.borrow(), 1,
      if success: 1 else: 0)
    var respStr = initCefStringOrEmpty(response)
    discard respArgs.borrow().setString(respArgs.borrow(), 2,
      respStr.unsafePtr())
    # sendProcessMessage transfers ownership of the message; detach so
    # scope exit does not release it before async delivery.
    frame.sendProcessMessage(frame, PID_RENDERER, respMsg.detach())

  discard releaseRef(baseOf(browser))
  discard releaseRef(baseOf(frame))
  discard releaseRef(baseOf(message))
  handled

proc installBrowserBridge*(client: ptr CefClientT; handler: BridgeHandler) =
  ## Route `window.__nimBridge.query(...)` calls from pages using this
  ## client to `handler`. Replaces any existing onProcessMessageReceived.
  browserHandlers[cast[uint](client)] = handler
  client.onProcessMessageReceived = browserOnProcessMessage

proc sendBridgeEvent*(browser: ptr CefBrowserT; payload: string): bool =
  ## Push an event to `window.__nimBridgeEvent` in the browser's main
  ## frame renderer. Returns false if the browser has no main frame.
  ## `browser` is borrowed. Must be called on the CEF UI thread.
  assertUiThread("sendBridgeEvent")
  if browser == nil:
    return false
  let frame = takeOwned(browser.getMainFrame(browser))
  if frame.borrow() == nil:
    return false
  var msgName = initCefStringAsciiOrEmpty("nimBridge.event")
  var msg = takeOwned(cefProcessMessageCreate(msgName.unsafePtr()))
  let args = takeOwned(msg.borrow().getArgumentList(msg.borrow()))
  var payloadStr = initCefStringOrEmpty(payload)
  discard args.borrow().setString(args.borrow(), 0, payloadStr.unsafePtr())
  # Ownership transfers on send; detach so scope exit does not release.
  frame.borrow().sendProcessMessage(frame.borrow(), PID_RENDERER,
    msg.detach())
  true

# --------------------------------------------------------------------------
# Renderer side
# --------------------------------------------------------------------------

const BridgeJs = """
window.__nimBridge = (function () {
  var nextId = 0;
  var pending = {};
  window.__nimBridgeResponse = function (id, success, response) {
    var p = pending[id];
    if (!p) return;
    delete pending[id];
    if (success) { p.resolve(response); }
    else { p.reject(new Error(response)); }
  };
  return {
    query: function (data) {
      return new Promise(function (resolve, reject) {
        var id = ++nextId;
        pending[id] = { resolve: resolve, reject: reject };
        window.__nim_bridge_query__(id, String(data));
      });
    }
  };
})();
"""

type
  V8QueryHandlerObj = object
    handler: CefV8HandlerT
    refCount: int
    frame: ptr CefFrameT

  RenderHandlerObj = object
    handler: CefRenderProcessHandlerT
    refCount: int

var queryHandlersByContext = initTable[uint, ptr V8QueryHandlerObj]()

proc v8HandlerRelease(self: ptr CefBaseRefCountedT): cint {.cdecl, raises: [].} =
  let obj = cast[ptr V8QueryHandlerObj](self)
  if decToZero(addr obj.refCount):
    if obj.frame != nil:
      discard releaseRef(baseOf(obj.frame))
    freeShared(obj)
    return 1
  0

proc v8QueryExecute(self: ptr CefV8HandlerT; name: ptr CefStringT;
    thisObj: ptr CefV8ValueT; argumentsCount: csize_t;
    arguments: ptr ptr CefV8ValueT;
    retval: ptr ptr CefV8ValueT; exception: ptr CefStringT): cint {.
    cdecl, raises: [].} =
  discard name
  discard thisObj
  discard retval
  discard exception
  let handler = cast[ptr V8QueryHandlerObj](self)
  proc argValue(i: int): ptr CefV8ValueT {.raises: [].} =
    cast[ptr UncheckedArray[ptr CefV8ValueT]](arguments)[i]
  let queryId =
    if argumentsCount > 0: argValue(0).getIntValue(argValue(0)) else: 0
  let data =
    if argumentsCount > 1: userfreeToString(argValue(1).getStringValue(argValue(1)))
    else: ""

  var msgName = initCefStringAsciiOrEmpty("nimBridge.query")
  var msg = takeOwned(cefProcessMessageCreate(msgName.unsafePtr()))
  let args = takeOwned(msg.borrow().getArgumentList(msg.borrow()))
  discard args.borrow().setInt(args.borrow(), 0, queryId)
  var dataStr = initCefStringOrEmpty(data)
  discard args.borrow().setString(args.borrow(), 1, dataStr.unsafePtr())
  # Ownership transfers on send; detach so scope exit does not release.
  handler.frame.sendProcessMessage(handler.frame, PID_BROWSER,
    msg.detach())
  1

proc v8QueryHandlerCreate(frame: ptr CefFrameT): ptr V8QueryHandlerObj =
  result = cast[ptr V8QueryHandlerObj](allocShared0(sizeof(V8QueryHandlerObj)))
  initBase[V8QueryHandlerObj](addr result.handler.base,
    sizeof(CefV8HandlerT).csize_t)
  result.handler.base.release = v8HandlerRelease
  result.handler.execute = v8QueryExecute
  result.frame = frame
  addRef(baseOf(frame))
  result.refCount = 1

proc renderHandlerRelease(self: ptr CefBaseRefCountedT): cint {.
    cdecl, raises: [].} =
  let obj = cast[ptr RenderHandlerObj](self)
  if decToZero(addr obj.refCount):
    freeShared(obj)
    return 1
  0

proc renderOnContextCreated(self: ptr CefRenderProcessHandlerT;
    browser: ptr CefBrowserT; frame: ptr CefFrameT;
    context: ptr CefV8ContextT) {.cdecl, raises: [].} =
  discard self
  let vh = v8QueryHandlerCreate(frame)
  queryHandlersByContext[cast[uint](context)] = vh
  var fnName = initCefStringAsciiOrEmpty("__nim_bridge_query__")
  let fnVal = cefV8ValueCreateFunction(fnName.unsafePtr(), addr vh.handler)

  if context.enter(context) != 0:
    let global = context.getGlobal(context)
    if global != nil:
      var key = initCefStringAsciiOrEmpty("__nim_bridge_query__")
      discard global.setValueBykey(global, key.unsafePtr(), fnVal,
        V8_PROPERTY_ATTRIBUTE_NONE)
      discard releaseRef(baseOf(global))
    var code = initCefStringOrEmpty(BridgeJs)
    var scriptUrl = initCefStringAsciiOrEmpty("nim-bridge.js")
    var retval: ptr CefV8ValueT
    var exception: ptr CefV8ExceptionT
    discard context.eval(context, code.unsafePtr(), scriptUrl.unsafePtr(), 0,
      addr retval, addr exception)
    if retval != nil:
      discard releaseRef(baseOf(retval))
    if exception != nil:
      discard releaseRef(baseOf(exception))
    discard context.exit(context)

  # NOTE: the CefV8Value returned by cefV8ValueCreateFunction must not be
  # released here: doing so hangs the renderer in OnContextCreated on
  # CEF 158 (the V8 function machinery owns the live reference once the
  # value is registered on the global). Leaking this one ref per context
  # is the safe pattern; it is reclaimed with the context.
  discard fnVal
  discard releaseRef(baseOf(browser))
  discard releaseRef(baseOf(frame))
  discard releaseRef(baseOf(context))

proc renderOnContextReleased(self: ptr CefRenderProcessHandlerT;
    browser: ptr CefBrowserT; frame: ptr CefFrameT;
    context: ptr CefV8ContextT) {.cdecl, raises: [].} =
  discard self
  let key = cast[uint](context)
  let vh = queryHandlersByContext.getOrDefault(key)
  if vh != nil:
    discard releaseRef(baseOf(addr vh.handler))
    queryHandlersByContext.del(key)
  discard releaseRef(baseOf(browser))
  discard releaseRef(baseOf(frame))
  discard releaseRef(baseOf(context))

proc renderOnProcessMessageReceived(self: ptr CefRenderProcessHandlerT;
    browser: ptr CefBrowserT; frame: ptr CefFrameT;
    sourceProcess: CefProcessIdT; message: ptr CefProcessMessageT): cint {.
    cdecl, raises: [].} =
  discard self
  discard sourceProcess
  var handled: cint = 0
  let name = messageName(message)
  if name == "nimBridge.response" or name == "nimBridge.event":
    handled = 1
    let args = takeOwned(message.getArgumentList(message))
    var js: string
    if name == "nimBridge.response":
      let queryId = args.borrow().getInt(args.borrow(), 0)
      let success = args.borrow().getInt(args.borrow(), 1) != 0
      let response = argString(args.borrow(), 2)
      js = "window.__nimBridgeResponse && window.__nimBridgeResponse(" &
        $queryId & ", " & (if success: "true" else: "false") & ", " &
        $(%response) & ")"
    else:
      let payload = argString(args.borrow(), 0)
      js = "window.__nimBridgeEvent && window.__nimBridgeEvent(" &
        $(%payload) & ")"
    var jsStr = initCefStringOrEmpty(js)
    var emptyUrl: CefStringUtf16T
    frame.executeJavaScript(frame, jsStr.unsafePtr(),
      cast[ptr CefStringT](addr emptyUrl), 0)

  discard releaseRef(baseOf(browser))
  discard releaseRef(baseOf(frame))
  discard releaseRef(baseOf(message))
  handled

proc renderHandlerCreate(): ptr RenderHandlerObj =
  result = cast[ptr RenderHandlerObj](allocShared0(sizeof(RenderHandlerObj)))
  initBase[RenderHandlerObj](addr result.handler.base,
    sizeof(CefRenderProcessHandlerT).csize_t)
  result.handler.base.release = renderHandlerRelease
  result.handler.onContextCreated = renderOnContextCreated
  result.handler.onContextReleased = renderOnContextReleased
  result.handler.onProcessMessageReceived = renderOnProcessMessageReceived
  result.refCount = 1

var gRenderHandler: ptr RenderHandlerObj

proc renderGetHandler(self: ptr CefAppT): ptr CefRenderProcessHandlerT {.
    cdecl, raises: [].} =
  discard self
  if gRenderHandler == nil:
    gRenderHandler = renderHandlerCreate()
  addRef(baseOf(addr gRenderHandler.handler))
  addr gRenderHandler.handler

proc installRenderBridge*(app: ptr CefAppT) =
  ## Install the bridge's render process handler on the app. Must be
  ## called in every process (the app object is created process-wide);
  ## CEF queries it on the renderer main thread.
  app.getRenderProcessHandler = renderGetHandler
