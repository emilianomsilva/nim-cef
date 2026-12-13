## Directory-serving scheme handler: the Nim equivalent of CEF's
## C++-only `CefResourceManager` directory provider +
## `CefStreamResourceHandler`, built on the raw C API.
##
## Usage (browser process, before creating browsers that navigate to
## the scheme):
##
##   let mgr = newResourceManager()
##   discard mgr.addDirectoryProvider("filescheme", "local", "/abs/root")
##
## Factory/handler callbacks run on CEF's IO thread (a foreign thread
## with no Nim GC registration), so this module performs **no GC
## allocations** in those paths: libc malloc, fixed stack buffers, and
## CEF-owned string conversions only (the same rules the scheme
## handler in examples/cefsimple_minimal.nim follows).

import cef/raw/cef_all
import cef/core/refs
import cef/core/strings

type
  FileSchemeFactoryObj = object
    factory: CefSchemeHandlerFactoryT
    refCount: int
    rootDir: array[1024, char]
    rootLen: int

  FileResourceHandlerObj = object
    handler: CefResourceHandlerT
    refCount: int
    stream: ptr CefStreamReaderT
    mime: CefStringUtf16T

  ResourceManager* = ref object
    ## Registry of scheme factories. Keep the manager alive for the
    ## process lifetime (factories stay registered with CEF).
    factories: seq[ptr FileSchemeFactoryObj]

proc cMalloc(size: csize_t): pointer {.importc: "malloc", raises: [].}
proc cFree(p: pointer) {.importc: "free", raises: [].}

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

proc hexVal(c: char): int {.raises: [].} =
  if c >= '0' and c <= '9':
    ord(c) - ord('0')
  elif c >= 'a' and c <= 'f':
    ord(c) - ord('a') + 10
  elif c >= 'A' and c <= 'F':
    ord(c) - ord('A') + 10
  else:
    -1

proc streamSize(stream: ptr CefStreamReaderT): Int64T {.raises: [].} =
  let pos = stream.tell(stream)
  discard stream.seek(stream, 0, 2)  # SEEK_END
  result = stream.tell(stream)
  discard stream.seek(stream, pos, 0)  # SEEK_SET

proc fileOpen(self: ptr CefResourceHandlerT; request: ptr CefRequestT;
    handleRequest: ptr cint; callback: ptr CefCallbackT): cint {.
    cdecl, raises: [].} =
  discard self
  discard request
  discard callback
  handleRequest[] = 1
  1

proc fileGetResponseHeaders(self: ptr CefResourceHandlerT;
    response: ptr CefResponseT; responseLength: ptr Int64T;
    redirectUrl: ptr CefStringT) {.cdecl, raises: [].} =
  discard redirectUrl
  let handler = cast[ptr FileResourceHandlerObj](self)
  response.setStatus(response, 200)
  var statusText: CefStringUtf16T
  discard cefStringAsciiToUtf16("OK", 2, addr statusText)
  response.setStatusText(response, cast[ptr CefStringT](addr statusText))
  if statusText.dtor != nil:
    statusText.dtor(statusText.str)
  response.setMimeType(response, cast[ptr CefStringT](addr handler.mime))
  responseLength[] = streamSize(handler.stream)
  discard response

proc fileReadImpl(handler: ptr FileResourceHandlerObj; dataOut: pointer;
    bytesToRead: cint; bytesRead: ptr cint): cint {.raises: [].} =
  # CefStreamReader.read is fread-style: (ptr, size=1, n=byteCount).
  let n = handler.stream.read(handler.stream, dataOut, 1.csize_t,
    bytesToRead.csize_t)
  bytesRead[] = n.cint
  if n > 0: 1 else: 0

proc fileRead(self: ptr CefResourceHandlerT; dataOut: pointer;
    bytesToRead: cint; bytesRead: ptr cint;
    callback: ptr CefResourceReadCallbackT): cint {.cdecl, raises: [].} =
  discard callback
  fileReadImpl(cast[ptr FileResourceHandlerObj](self), dataOut, bytesToRead,
    bytesRead)

proc fileReadResponse(self: ptr CefResourceHandlerT; dataOut: pointer;
    bytesToRead: cint; bytesRead: ptr cint;
    callback: ptr CefCallbackT): cint {.cdecl, raises: [].} =
  discard callback
  fileReadImpl(cast[ptr FileResourceHandlerObj](self), dataOut, bytesToRead,
    bytesRead)

proc fileSkip(self: ptr CefResourceHandlerT; bytesToSkip: Int64T;
    bytesSkipped: ptr Int64T; callback: ptr CefResourceSkipCallbackT): cint {.
    cdecl, raises: [].} =
  discard callback
  let handler = cast[ptr FileResourceHandlerObj](self)
  let remaining = streamSize(handler.stream) - handler.stream.tell(handler.stream)
  let n = min(bytesToSkip, remaining)
  if handler.stream.seek(handler.stream, n, 1) == 0:  # SEEK_CUR, 0=success
    bytesSkipped[] = n
    1
  else:
    bytesSkipped[] = -2
    0

proc fileCancel(self: ptr CefResourceHandlerT) {.cdecl, raises: [].} =
  let handler = cast[ptr FileResourceHandlerObj](self)
  if handler.stream != nil:
    discard releaseRef(baseOf(handler.stream))
    handler.stream = nil

proc fileHandlerRelease(self: ptr CefBaseRefCountedT): cint {.
    cdecl, raises: [].} =
  let obj = cast[ptr FileResourceHandlerObj](self)
  if decToZero(addr obj.refCount):
    if obj.stream != nil:
      discard releaseRef(baseOf(obj.stream))
    if obj.mime.dtor != nil:
      obj.mime.dtor(obj.mime.str)
    cFree(obj)
    return 1
  0

proc fileHandlerCreate(stream: ptr CefStreamReaderT;
    mime: CefStringUtf16T): ptr FileResourceHandlerObj =
  result = cast[ptr FileResourceHandlerObj](cMalloc(
    sizeof(FileResourceHandlerObj).csize_t))
  if result == nil:
    return nil
  zeroMem(result, sizeof(FileResourceHandlerObj))
  initBase[FileResourceHandlerObj](addr result.handler.base,
    sizeof(CefResourceHandlerT).csize_t)
  result.handler.base.release = fileHandlerRelease
  result.handler.open = fileOpen
  result.handler.getResponseHeaders = fileGetResponseHeaders
  result.handler.read = fileRead
  result.handler.readResponse = fileReadResponse
  result.handler.skip = fileSkip
  result.handler.cancel = fileCancel
  result.stream = stream
  result.mime = mime
  result.refCount = 1

proc factoryCreate(self: ptr CefSchemeHandlerFactoryT;
    browser: ptr CefBrowserT; frame: ptr CefFrameT;
    schemeName: ptr CefStringT; request: ptr CefRequestT):
    ptr CefResourceHandlerT {.cdecl, raises: [].} =
  discard self
  discard browser
  discard frame
  discard schemeName
  discard request
  let factory = cast[ptr FileSchemeFactoryObj](self)
  if request == nil:
    return nil

  # URL -> UTF-8 bytes (CEF-owned buffer, freed via its dtor below).
  let urlFree = request.getUrl(request)
  if urlFree == nil:
    return nil
  var utf8: CefStringUtf8T
  if cefStringUtf16ToUtf8(urlFree.str, urlFree.length, addr utf8) == 0:
    freeUserfree(cast[CefStringUserfreeUtf16T](urlFree))
    return nil
  freeUserfree(cast[CefStringUserfreeUtf16T](urlFree))
  defer:
    if utf8.dtor != nil:
      utf8.dtor(utf8.str)

  # Extract path after scheme://domain, percent-decode, and sanitize
  # into a stack buffer: root + "/" + normalized segments.
  var pathBuf: array[1024, char]
  var pathLen = 0
  let urlLen = utf8.length.int
  var i = 0
  # skip scheme://
  while i < urlLen and utf8.str[i] != ':':
    inc i
  i += 3  # past "://" (if the separator is missing the loop below
          # simply yields no segments and the root is served -> 404
          # via directory stream failure, which is fine)
  proc flushSegment(utf8: ptr CefStringUtf8T;
      pathBuf: ptr array[1024, char]; pathLen: var int;
      first: int; last: int): bool {.raises: [].} =
    # segment is utf8.str[first..<last]; returns false if it would
    # escape the root (leading "..")
    if last - first <= 0:
      return true
    if last - first == 1 and utf8.str[first] == '.':
      return true
    if last - first == 2 and utf8.str[first] == '.' and
        utf8.str[first + 1] == '.':
      # pop last segment from pathBuf
      if pathLen == 0:
        return false
      var j = pathLen - 1
      while j > 0 and pathBuf[j - 1] != '/':
        dec j
      pathLen = j - 1
      if pathLen < 0: pathLen = 0
      return true
    if pathLen > 0:
      if pathLen >= 1024: return false
      pathBuf[pathLen] = '/'
      inc pathLen
    var k = first
    while k < last:
      var ch = utf8.str[k]
      if ch == '%' and k + 2 < last:
        let h1 = hexVal(utf8.str[k + 1])
        let h2 = hexVal(utf8.str[k + 2])
        if h1 >= 0 and h2 >= 0:
          ch = char(h1 * 16 + h2)
          k += 2
      if ch == '/' or ch == '\\' or ord(ch) == 0:
        return false
      if pathLen >= 1024:
        return false
      pathBuf[pathLen] = ch
      inc pathLen
      inc k
    true

  var ok = true
  var segFrom = i
  # Path actually starts after the host: skip up to first '/'.
  while i < urlLen and utf8.str[i] != '/':
    inc i
  segFrom = i + 1
  while i < urlLen and utf8.str[i] != '?' and utf8.str[i] != '#':
    if utf8.str[i] == '/':
      if not flushSegment(addr utf8, addr pathBuf, pathLen, segFrom, i):
        ok = false
        break
      segFrom = i + 1
    inc i
  if ok and segFrom < i and
      not flushSegment(addr utf8, addr pathBuf, pathLen, segFrom, i):
    ok = false
  if not ok or pathLen == 0:
    return nil

  # Full path: rootDir + "/" + sanitized path.
  var fullPath: array[2048, char]
  var fullLen = 0
  for j in 0 ..< factory.rootLen:
    fullPath[fullLen] = factory.rootDir[j]
    inc fullLen
  if fullLen < fullPath.len.int:
    fullPath[fullLen] = '/'
    inc fullLen
  for j in 0 ..< pathLen:
    if fullLen >= fullPath.len.int:
      return nil
    fullPath[fullLen] = pathBuf[j]
    inc fullLen

  var pathStr: CefStringUtf16T
  if cefStringUtf8ToUtf16(cast[cstring](addr fullPath[0]), fullLen.csize_t,
      addr pathStr) == 0:
    return nil
  defer:
    if pathStr.dtor != nil:
      pathStr.dtor(pathStr.str)

  let stream = cefStreamReaderCreateForFile(
    cast[ptr CefStringT](addr pathStr))
  if stream == nil:
    return nil

  # Mime type from extension (after last '.' in the full path).
  var mime: CefStringUtf16T
  var extStart = -1
  for j in countdown(fullLen - 1, 0):
    if fullPath[j] == '.':
      extStart = j + 1
      break
    if fullPath[j] == '/':
      break
  if extStart >= 0 and extStart < fullLen:
    var extStr: CefStringUtf16T
    if cefStringUtf8ToUtf16(cast[cstring](addr fullPath[extStart]),
        (fullLen - extStart).csize_t, addr extStr) != 0:
      let mimeFree = cefGetMimeType(cast[ptr CefStringT](addr extStr))
      if mimeFree != nil:
        discard cefStringUtf16Set(mimeFree.str, mimeFree.length,
          addr mime, 1)
        freeUserfree(cast[CefStringUserfreeUtf16T](mimeFree))
      if extStr.dtor != nil:
        extStr.dtor(extStr.str)
  if mime.str == nil:
    discard cefStringAsciiToUtf16("application/octet-stream", 24, addr mime)

  addr fileHandlerCreate(stream, mime).handler

proc factoryRelease(self: ptr CefBaseRefCountedT): cint {.
    cdecl, raises: [].} =
  let obj = cast[ptr FileSchemeFactoryObj](self)
  if decToZero(addr obj.refCount):
    freeShared(obj)
    return 1
  0

proc newResourceManager*(): ResourceManager =
  ResourceManager()

proc addDirectoryProvider*(m: ResourceManager; scheme: string;
    domain: string; rootDir: string): bool =
  ## Serve files under `rootDir` for `scheme://domain/...` requests.
  ## Must be called before creating browsers that navigate to the
  ## scheme (e.g. from `OnContextInitialized`). `rootDir` should be an
  ## absolute path. Returns false if registration failed.
  if scheme.len == 0 or domain.len == 0 or rootDir.len == 0 or
      rootDir.len > 1024:
    return false
  let factory = cast[ptr FileSchemeFactoryObj](
    allocShared0(sizeof(FileSchemeFactoryObj)))
  if factory == nil:
    return false
  initBase[FileSchemeFactoryObj](addr factory.factory.base,
    sizeof(CefSchemeHandlerFactoryT).csize_t)
  factory.factory.base.release = factoryRelease
  factory.factory.create = factoryCreate
  copyMem(addr factory.rootDir[0], rootDir.cstring, rootDir.len)
  factory.rootLen = rootDir.len
  factory.refCount = 1

  var schemeStr = initCefStringOrEmpty(scheme)
  var domainStr = initCefStringOrEmpty(domain)
  let ok = cefRegisterSchemeHandlerFactory(schemeStr.unsafePtr(),
    domainStr.unsafePtr(), addr factory.factory) != 0
  if ok:
    m.factories.add(factory)
  else:
    discard releaseRef(baseOf(addr factory.factory))
  ok
