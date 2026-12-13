## Safe RAII wrapper for CEF's UTF-16 string type (`cef_string_t`).
##
## A `CefString` owns its buffer: the CEF `dtor` is run exactly once when
## the value is destroyed. Passing a `CefString` to a raw procs that take
## `ptr CefStringT` is done with `unsafePtr` (or by taking its address via
## the distinct conversion); the string must outlive the call, as with the
## C API's borrowed-string rules documented in cef_string_types.h.

import cef/raw/cef_all

type
  CefString* = distinct CefStringUtf16T
    ## Owned CEF UTF-16 string. Default value is the empty string.

proc rawPtr(s: var CefString): ptr CefStringUtf16T {.inline.} =
  cast[ptr CefStringUtf16T](addr s)

proc `=destroy`*(s: var CefString) =
  let raw = rawPtr(s)
  if raw.dtor != nil:
    raw.dtor(raw.str)
    raw.str = nil
    raw.length = 0
    raw.dtor = nil

proc `=copy`*(dst: var CefString; src: CefString) {.raises: [ValueError].} =
  ## Deep copy: the destination gets its own buffer (via the raw copy
  ## function) instead of aliasing the source's.
  `=destroy`(dst)
  let srcRaw = cast[ptr CefStringUtf16T](addr src)
  var tmp: CefStringUtf16T
  if srcRaw.str != nil and srcRaw.length > 0:
    if cefStringUtf16Set(srcRaw.str, srcRaw.length, addr tmp, 1) == 0:
      raise newException(ValueError, "cef_string_utf16_set failed")
  rawPtr(dst)[] = tmp

proc initCefString*(s: string): CefString {.raises: [ValueError].} =
  ## Create an owned CEF string from a Nim string (UTF-8 -> UTF-16 copy).
  var tmp: CefStringUtf16T
  if cefStringUtf8ToUtf16(s.cstring, s.len.csize_t, addr tmp) == 0:
    raise newException(ValueError, "cef_string_utf8_to_utf16 failed")
  result = CefString(tmp)

proc initCefStringAscii*(s: cstring): CefString {.raises: [ValueError].} =
  ## Create an owned CEF string from an ASCII cstring.
  var tmp: CefStringUtf16T
  if cefStringAsciiToUtf16(s, s.len.csize_t, addr tmp) == 0:
    raise newException(ValueError, "cef_string_ascii_to_utf16 failed")
  result = CefString(tmp)

proc initCefStringOrEmpty*(s: string): CefString {.raises: [].} =
  ## Non-raising variant for use inside CEF callbacks: empty on failure.
  var tmp: CefStringUtf16T
  if cefStringUtf8ToUtf16(s.cstring, s.len.csize_t, addr tmp) == 0:
    return cast[CefString](CefStringUtf16T())
  cast[CefString](tmp)

proc initCefStringAsciiOrEmpty*(s: cstring): CefString {.raises: [].} =
  ## Non-raising ASCII variant for use inside CEF callbacks.
  var tmp: CefStringUtf16T
  if cefStringAsciiToUtf16(s, s.len.csize_t, addr tmp) == 0:
    return cast[CefString](CefStringUtf16T())
  cast[CefString](tmp)

proc copyCefString*(src: CefStringUtf16T): CefString {.raises: [ValueError].} =
  ## Copy an existing (possibly borrowed) CEF string value.
  var tmp: CefStringUtf16T
  if cefStringUtf16Set(src.str, src.length, addr tmp, 1) == 0:
    raise newException(ValueError, "cef_string_utf16_set failed")
  result = CefString(tmp)

proc toNimString*(s: ptr CefStringUtf16T): string =
  ## Convert a borrowed CEF string (as received in callbacks) to a Nim
  ## string without taking ownership. Null/empty yields "".
  if s == nil or s.str == nil or s.length == 0:
    return ""
  var utf8: CefStringUtf8T
  if cefStringUtf16ToUtf8(s.str, s.length, addr utf8) == 0:
    return ""
  defer:
    if utf8.dtor != nil:
      utf8.dtor(utf8.str)
  result = newString(utf8.length)
  if utf8.length > 0:
    copyMem(addr result[0], utf8.str, utf8.length)

proc `$`*(s: CefString): string =
  ## Convert to a Nim string (UTF-16 -> UTF-8). Empty stays empty.
  toNimString(cast[ptr CefStringUtf16T](addr s))

proc len*(s: CefString): int =
  ## Length in UTF-16 code units (as stored by CEF).
  cast[ptr CefStringUtf16T](addr s).length.int

proc unsafePtr*(s: var CefString): ptr CefStringT {.inline.} =
  ## Borrowed pointer for raw C API calls taking `ptr CefStringT`.
  ## The CefString must outlive the call.
  cast[ptr CefStringT](addr s)

proc freeUserfree*(s: CefStringUserfreeUtf16T) {.inline.} =
  ## Free a `cef_string_userfree_t` returned by a raw proc (e.g. command
  ## line switch values). Null-safe.
  if s != nil:
    cefStringUserfreeUtf16Free(s)

proc copyUserfree*(s: CefStringUserfreeUtf16T): CefString {.raises: [ValueError].} =
  ## Copy a userfree string into an owned CefString; caller still owns
  ## (and must free) the userfree value.
  if s == nil:
    return cast[CefString](CefStringUtf16T())
  copyCefString(s[])
