## Reference-count helpers for CEF's refcounted structs.
##
## Every CEF struct type in cef/raw/cef_all.nim starts with a
## `cef_base_ref_counted_t` (directly, or nested through an embedded base
## struct such as CefViewT), so casting any such pointer to
## `ptr CefBaseRefCountedT` is layout-safe.
##
## Ownership conventions (learned empirically on CEF 158; when in
## doubt, check the C API header docs for the specific function):
##
## * Callback parameters are +1 references owned by the callback:
##   release them before returning — **except** scheme-handler
##   factory `create` parameters and resource-handler `response`
##   parameters, which are borrowed (releasing them corrupts the
##   in-flight navigation).
## * Getters like `CefBrowserView::GetBrowser` and
##   `CefBrowser::GetHost` transfer a new reference: release them.
## * Reverse lookups (`cef_browser_view_get_for_browser`,
##   `CefView::GetWindow`) return **borrowed** pointers: never release
##   them (doing so frees the window/browser). Prefer tracking your
##   own browser↔window associations.
## * `send_process_message` transfers ownership of the message:
##   never release the message after sending.
## * Plain-data structs (`CefCookieT`, `CefMouseEventT`, settings
##   structs) are not refcounted at all — never call release on them.
## * Handler objects you create must initialize all four base fields
##   (`size`, `add_ref`, `release`, `has_one_ref`,
##   `has_at_least_one_ref`); a null `has_at_least_one_ref` crashes
##   inside CEF during ordinary refcount checks.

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
