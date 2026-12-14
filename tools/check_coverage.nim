## Coverage regression check: every `cef_*` symbol exported by the pinned
## libcef must either be bound as a free proc in cef/raw/cef_all.nim or be
## on the documented exclusion list below.
##
## Exclusions (see README "Binding scope and exclusions"):
## * test-only APIs (`capi/test/*` headers and `*_for_tests` helpers);
## * internal logging/tracing/platform-thread helpers declared only in
##   `internal/*.h` headers outside the C API surface;
## * platform- or version-removed APIs (`cef_get_xdisplay` needs CEF_X11,
##   `cef_register_extension` was removed in API 15400, keyboard helpers
##   for macOS/Windows messages).
##
## Usage: `nimble check_coverage` (Linux; needs `nm` and the downloaded
## CEF distribution).

import std/[os, osproc, sets, strutils]

const CefVersion = "158.0.7+g8900448+chromium-158.0.8127.108"

proc platformTag(): string =
  when defined(linux) and defined(arm64):
    "linuxarm64"
  elif defined(linux):
    "linux64"
  elif defined(windows) and defined(arm64):
    "windowsarm64"
  elif defined(windows):
    "windows64"
  elif defined(macosx) and defined(arm64):
    "macosarm64"
  elif defined(macosx):
    "macosx64"
  else:
    static: raise newException(ValueError, "unsupported platform")

proc isExcluded(sym: string): bool =
  if sym.startsWith("cef_api_version_test_") or
      sym.startsWith("cef_translator_test_") or
      sym.startsWith("cef_test_server_") or
      "_for_tests" in sym or "_for_testing" in sym:
    return true
  if sym.startsWith("cef_trace_"):
    return true
  const Excluded = [
    "cef_log", "cef_get_min_log_level", "cef_get_vlog_level",
    "cef_dump_without_crashing", "cef_dump_without_crashing_unthrottled",
    "cef_get_current_platform_thread_handle",
    "cef_get_current_platform_thread_id",
    "cef_get_xdisplay", "cef_register_extension",
    "cef_keyboard_input_event_from_mac_event",
    "cef_keyboard_input_event_from_mac_event_ex",
    "cef_keyboard_input_event_from_windows_message",
    "cef_keyboard_input_event_from_windows_message_ex",
  ]
  sym in Excluded

when isMainModule:
  let rootDir = parentDir(parentDir(paramStr(0).absolutePath))
  var cefDir = getEnv("CEF_DIR")
  if cefDir.len == 0:
    cefDir = rootDir / "vendor" /
      ("cef_binary_" & CefVersion & "_" & platformTag() & "_minimal")
  let libPath = cefDir / "Release" / "libcef.so"
  if not fileExists(libPath):
    echo "nim-cef: libcef not found at ", libPath, " (run `nimble download_cef`)"
    quit(1)
  let nm = findExe("nm")
  if nm.len == 0:
    echo "nim-cef: `nm` not found on PATH; cannot check symbol coverage"
    quit(1)

  var exported = initHashSet[string]()
  let (nmOut, nmRc) = execCmdEx(nm.quoteShell &
    " -D --defined-only " & libPath.quoteShell)
  if nmRc != 0:
    echo "nim-cef: nm failed\n", nmOut
    quit(1)
  for ln in nmOut.splitLines():
    let parts = ln.strip().splitWhitespace()
    if parts.len >= 3 and parts[^1].startsWith("cef_"):
      exported.incl parts[^1].split('@')[0]

  var bound = initHashSet[string]()
  var inProc = false
  for ln in readFile(rootDir / "cef/raw/cef_all.nim").splitLines():
    if ln.startsWith("proc ") or ln.startsWith("template "):
      inProc = true
    elif ln.startsWith("const ") or ln.startsWith("type"):
      inProc = false
    if inProc and "importc: \"" in ln:
      let start = ln.find("importc: \"") + 10
      let stop = ln.find('"', start)
      if stop > start:
        bound.incl ln[start ..< stop]

  var missing: seq[string]
  for sym in exported:
    if sym notin bound and not isExcluded(sym):
      missing.add sym
  var extra: seq[string]
  for sym in bound:
    if sym.startsWith("cef_") and sym notin exported:
      extra.add sym

  echo "nim-cef: libcef exports ", exported.len, " cef_* symbols; bound free procs: ",
    bound.len, "; excluded by policy: ",
    block:
      var n = 0
      for sym in exported:
        if sym notin bound and isExcluded(sym): inc n
      n

  if missing.len > 0:
    echo "nim-cef: FAIL exported but unbound and unexcluded:"
    for sym in missing: echo "  ", sym
  if extra.len > 0:
    echo "nim-cef: FAIL bound but not exported by libcef:"
    for sym in extra: echo "  ", sym
  if missing.len > 0 or extra.len > 0:
    quit(1)
  echo "nim-cef: symbol coverage OK (every exported cef_* is bound or excluded)"
