## Exercises cef/core/strings against libcef's string conversion functions
## (no CEF initialization or display required).

import cef/core/strings
import cef/raw/cef_all

block emptyString:
  let s = cast[CefString](CefStringUtf16T())
  doAssert $s == ""
  doAssert s.len == 0

block asciiRoundTrip:
  let s = initCefString("hello cef")
  doAssert $s == "hello cef"
  doAssert s.len == 9

block utf8RoundTrip:
  let s = initCefString("olá mundo — ✓")
  doAssert $s == "olá mundo — ✓"

block asciiInit:
  let s = initCefStringAscii("Rhino")
  doAssert $s == "Rhino"

block copyFromRaw:
  var raw: CefStringUtf16T
  doAssert cefStringAsciiToUtf16("copied", 6, addr raw) != 0
  defer:
    if raw.dtor != nil:
      raw.dtor(raw.str)
  let s = copyCefString(raw)
  doAssert $s == "copied"

block userfreeRoundTrip:
  let u = cefStringUserfreeUtf16Alloc()
  doAssert u != nil
  defer: freeUserfree(u)
  doAssert u.length == 0
  let s = copyUserfree(u)
  doAssert $s == ""

block manyIterations:
  # Smoke out destructor / double-free bugs in the RAII wrapper.
  for i in 0 ..< 2000:
    let s = initCefString("iteration " & $i)
    doAssert $s == "iteration " & $i

block unsafePtr:
  var s = initCefString("borrowed")
  let p = s.unsafePtr()
  doAssert p != nil
  doAssert p.length == 8

echo "t_strings: all assertions passed"
