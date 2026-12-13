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

# --------------------------------------------------------------------------
# OwnedRef[T]: shared-ownership handle (CefRefPtr analogue).
#
# Copying an OwnedRef addRefs; destroying it releases. Use it for values
# where an API transfers a new reference to the caller (e.g.
# CefBrowser::GetHost, CefBrowserView::GetBrowser,
# CefBrowser::GetMainFrame). `borrow` gives back the raw pointer as a
# borrowed view: do not release papers obtained that way (and never
# release borrowed pointers from lookups such as
# cef_browser_view_get_for_browser / CefView::GetWindow at all).
# --------------------------------------------------------------------------

type
  OwnedRef*[T] = object
    ## Shared-ownership handle to a refcounted CEF struct.
    raw: ptr T

proc `=destroy`*[T](r: var OwnedRef[T]) =
  if r.raw != nil:
    discard releaseRef(baseOf(r.raw))
    r.raw = nil

proc `=copy`*[T](dst: var OwnedRef[T]; src: OwnedRef[T]) =
  `=destroy`(dst)
  if src.raw != nil:
    addRef(baseOf(src.raw))
  dst.raw = src.raw

proc takeOwned*[T](p: ptr T): OwnedRef[T] =
  ## Take ownership of an existing +1 reference (no addRef).
  OwnedRef[T](raw: p)

proc borrow*[T](r: OwnedRef[T]): ptr T {.inline.} =
  ## Borrowed raw pointer; the OwnedRef keeps the object alive.
  r.raw

proc releaseOwned*[T](r: var OwnedRef[T]) =
  ## Release the owned reference now and clear the handle.
  `=destroy`(r)

proc assertUiThread*(where: static[string]) {.raises: [].} =
  ## Assert (debug builds) that the caller is on CEF's UI thread.
  doAssert cefCurrentlyOn(TID_UI) != 0,
    where & " must be called on the CEF UI thread"

proc detach*[T](r: var OwnedRef[T]): ptr T {.inline.} =
  ## Relinquish ownership without releasing: the caller (or CEF, for
  ## ownership-transferring calls like sendProcessMessage) now owns
  ## the reference.
  result = r.raw
  r.raw = nil
