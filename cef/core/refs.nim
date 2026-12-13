## Reference-count helpers for CEF's refcounted structs.
##
## Every CEF struct type in cef/raw/cef_all.nim starts with a
## `cef_base_ref_counted_t` (directly, or nested through an embedded base
## struct such as CefViewT), so casting any such pointer to
## `ptr CefBaseRefCountedT` is layout-safe.

import cef/raw/cef_all

proc baseOf*[T](p: ptr T): ptr CefBaseRefCountedT {.inline.} =
  ## View any refcounted CEF struct pointer through its base.
  cast[ptr CefBaseRefCountedT](p)

proc addRef*(p: ptr CefBaseRefCountedT) {.inline.} =
  ## Increment the reference count. Null-safe.
  if p != nil:
    p.addRef(p)

proc addRef*[T](p: ptr T) {.inline.} =
  ## Increment the reference count of any refcounted CEF struct. Null-safe.
  addRef(baseOf(p))

proc releaseRef*(p: ptr CefBaseRefCountedT): cint {.inline.} =
  ## Decrement the reference count; returns 1 when it reached zero.
  ## Null-safe (returns 1).
  if p == nil:
    return 1
  p.release(p)

proc releaseRef*[T](p: ptr T): cint {.inline.} =
  ## Decrement the reference count of any refcounted CEF struct. Null-safe.
  releaseRef(baseOf(p))
