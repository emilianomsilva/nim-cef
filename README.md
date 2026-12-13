# nim-cef

Modern Nim bindings for the [Chromium Embedded Framework (CEF)](https://chromiumembedded.github.io/cef/),
generated from CEF's C API. Clean-room successor to the unmaintained
nimCEF (CEF3/Chromium 54 era): the raw layer is regenerated from a pinned
modern CEF distribution, and the safe layer is designed for Nim 2.x.

**Status:** 0.1.0 — feature-complete for the pinned CEF
**158.0.7+g8900448+chromium-158.0.8127.108**. The raw C API layer
compiles strict-clean; **all 197 bound struct sizes and 1766 field
offsets** match the C headers (generated layout probe, see below).
Verified on Linux x86_64 with `nimble test` plus a 22-case runtime
smoke suite (`nimble smoke_bridge`): bridge queries/push events,
dual request contexts, downloads, permission denial, keyboard
events, custom scheme handlers, context menus, find, JS dialogs,
cookies, print-to-PDF, media router, DevTools, accessibility,
directory-serving `filescheme://` resources, and OSR-mode drag /
print-dialog / accessibility handlers — all with graceful shutdown.
Windows/macOS distributions are wired up (download + staging) but
not yet exercised. Known upstream/CEF-158 limitations are
dispositioned under "Upstream-removed / mode-specific APIs" below.
The Artyplexer multiplexer will be built on this library later.

## Installation

As a library (Nimble package name `nim_cef`; the repository is
`nim-cef` because Nimble forbids `-` in package names):

```sh
nimble install nim_cef
```

and in your app's `.nimble` file: `requires "nim_cef >= 0.1.0"`. Your
app must still provide the CEF binary itself (include/link flags and
a staged runtime directory — see "Quickstart" and
`tools/stage_runtime.nim`).

From source (needed to run the bundled example/tests, which also
fetch the pinned CEF binary):

```sh
git clone https://github.com/emilianomsilva/nim-cef
cd nim-cef
```

## Quickstart

Requires Nim ≥ 2.0 and a C compiler.

```sh
nimble download_cef   # fetch + verify + extract the pinned CEF distribution into vendor/
nimble test           # layout + string tests (strict mode, see below)
nimble smoke_bridge   # 22-case runtime smoke suite (needs a display)
nim c -r examples/cefsimple_minimal.nim --url=https://example.com --quit-after-ms=3000
```

`config.nims` locates the CEF distribution at
`vendor/cef_binary_<version>_<platform>_minimal` (or `$CEF_DIR` if set)
and adds the include/link flags. Consumers outside this repo pass their
own, e.g.:

```sh
nim c --path:/path/to/nim-cef \
      --passC:"-I/path/to/cef_binary_..._linux64_minimal" \
      --passL:"-L/path/to/cef_binary_..._linux64_minimal/Release -lcef -Wl,-rpath,/path/to/cef_binary_..._linux64_minimal/Release" \
      myapp.nim
```

## Strict mode

Everything in this repo compiles with **all warnings and all meaningful
hints promoted to errors**, plus `--styleCheck:usages` at error level
(see the strict block in `config.nims`). There is no `--hints:off`
anywhere in the build. If the compiler warns, the build fails — fix the
code (or the generator, for generated code), don't suppress.

## Layout

| Path | Contents |
| --- | --- |
| `cef/raw/cef_all.nim` | Generated raw bindings: every CEF C API type/proc for the pinned version, amalgamated into one module with unified type section. **Do not edit by hand.** |
| `cef/core/strings.nim` | RAII `CefString` (UTF-16) wrapper + userfree helpers |
| `cef/core/resource_manager.nim` | Directory-serving scheme factory + stream-backed resource handler (the `CefResourceManager`/`CefStreamResourceHandler` equivalents) |
| `cef/core/bridge.nim` | Pure-Nim JS bridge over `CefV8Handler` + `CefProcessMessage` (the `CefMessageRouter` equivalent) |
| `tools/stage_runtime.nim` | Stages a flat runnable app directory (exe + libcef + resources) |
| `cef/core/refs.nim` | Refcount helpers (`addRef`/`releaseRef`/`baseOf`), `OwnedRef[T]` shared-ownership handle, UI-thread assertions, ownership conventions |
| `cef.nim` | Aggregate module: `import cef` re-exports raw + core |
| `tools/generate_bindings.nim` | Regenerates `cef/raw/cef_all.nim` with c2nim + fixup pipeline |
| `tools/layout_probe.c` | C probe printing `sizeof()` for bound structs |
| `tools/download_cef.nim` | Downloads/verifies/extracts the pinned CEF distribution |
| `tools/cef_versions.json` | Pinned versions + SHA-1s per platform |
| `tests/t_layout.nim` + generated `layout_offsets.nim` | Asserts Nim `sizeof()`/field offsets == C for every bound struct/field |
| `tests/t_strings.nim` | Exercises the string core against libcef |
| `examples/cefsimple_minimal.nim` | Views window + BrowserView demo with switch-gated smoke modes (bridge, downloads, cookies, print, OSR, …; graceful `--quit-after-ms`) |

## How the bindings are generated

CEF ships a generated C API (`include/capi/*.h`, mirroring its C++
API). `tools/generate_bindings.nim`:

1. Runs [c2nim](https://github.com/nim-lang/c2nim) per header
   (`--header --nep1 --cdecl --skipinclude`, with `CEF_CALLBACK` and
   `CEF_EXPORT` defined away).
2. Merges everything into one module with a single `type` section
   (CEF headers reference each other cyclically; Nim modules cannot
   have import cycles, but one type section can declare mutually
   recursive types).
3. Applies fixups: unwraps `when cef_Api_Added/Removed` and
   `when defined(os_*)` blocks for the pinned version/host, rewrites
   enums as `distinct cint` + consts (Nim forbids duplicate enum
   values), renames style-insensitive collisions, synthesizes the
   handful of types c2nim drops (e.g. all of `cef_types_input.h`,
   hand-transcribed), and marks every C proc `{.raises: [].}`.
4. Strips `header:` pragmas and `importc` from *type* declarations:
   the raw layer is self-contained (Nim emits its own struct
   definitions, verified by the layout test) and links `libcef`
   directly. This avoids C compile conflicts from `const`-ness, which
   Nim's `ptr` cannot express. Procs keep `importc` symbol names.
5. Compiles `tools/layout_probe.c` against the distribution and emits
   `tests/layout_expected.nim` used by `tests/t_layout.nim`.

To bump CEF: update `tools/cef_versions.json` (new version + SHA-1s
from the [CEF builds index](https://cef-builds.spotifycdn.com/index.json)),
the pinned version constants in `config.nims` /
`tools/generate_bindings.nim`, then `nimble download_cef &&
nimble generate && nimble test`, fixing any new c2nim quirks in the
generator's fixup pipeline (never by editing generated output).

## Design notes / gotchas found while building this

- **Ownership is per-function, not uniform.** Empirically on CEF 158:
  `CefBrowserView::GetBrowser` and `CefBrowser::GetHost` transfer a new
  reference (release them), while `cef_browser_view_get_for_browser`
  and `CefView::GetWindow` return borrowed pointers (releasing them
  frees the window/browser). The example's display handler therefore
  doesn't use them; track your own browser↔window associations instead.
- **Callback parameters** are +1 references owned by the callback:
  release them before returning (as upstream's `cefsimple_capi` does).
- **Handler objects** must initialize all four base fields (`size`,
  `add_ref`, `release`, `has_one_ref`, `has_at_least_one_ref`) — a null
  `has_at_least_one_ref` crashes inside CEF during ordinary refcount
  checks. See `initBase` in the example.
- **Linux ICU staging:** CEF looks for `icudtl.dat` next to `libcef.so`,
  but the minimal distribution ships it under `Resources/`.
  `tools/download_cef.nim` symlinks the resource files into `Release/`
  for development. Real deployments stage a flat runtime directory
  (exe + `libcef.so` + resources + `locales/` + sandbox helper).
- `CefMessageRouter` has **no C API** (it's a C++ wrapper-library
  class), so `cef/core/bridge.nim` implements the bridge directly on
  `CefV8Handler` + `CefProcessMessage`: `window.__nimBridge.query()`
  (Promise) and `window.__nimBridgeEvent` push events. Two ownership
  rules learned the hard way: `send_process_message` **transfers
  ownership** of the message (releasing it after sending frees it
  before async delivery — delivery to the renderer silently never
  happens), and the `CefV8Value` returned by
  `cef_v8_value_create_function` must **not** be released in
  `OnContextCreated` (doing so hangs the renderer; one ref per
  context is leaked and reclaimed with the context).
- **Resource/scheme handlers run on CEF's IO thread** — a foreign
  thread with no Nim GC registration. No GC allocations there: use
  libc `malloc` buffers and compile-time constants (see the scheme
  handler in the example; `allocShared0` and GC string assignment
  there segfault). Factory `create` params are *borrowed* — releasing
  them corrupts the in-flight navigation.
- **Custom-scheme registration must happen in all processes**
  identically (registrar callback), but command-line switches are not
  propagated reliably to subprocess argv — register unconditionally
  and gate the *factory* instead.
- **Multiple BrowserViews per window:** only one Chrome-style
  BrowserView is allowed per window; additional views must use Alloy
  runtime style. Create extra views (especially with custom request
  contexts) after the first browser has loaded — creating them during
  `OnContextInitialized`/`OnWindowCreated` deadlocks in CEF 158.
  Layout whole windows with `CefPanel::SetToBoxLayout` +
  `defaultFlex` rather than per-view flex calls.
- **Disable the zygote** (`--no-zygote`, appended by the example's
  `OnBeforeCommandLineProcessing`): with the zygote enabled, several
  CEF instances terminating in parallel deterministically produced
  `*** stack smashing detected ***` reports from subprocesses
  (4/4 instances, twice each; 0/4 with `--no-zygote`, across
  repeated batches, and also reproduced with upstream's C
  `cefsimple_capi`). Zygote children are forked from the browser
  process mid-initialization, inheriting its stack/runtime state;
  exec'ing subprocesses directly (still sandboxed) avoids it at a
  small startup cost. If you fork this library's apps, keep the
  switch unless you have a reason not to.

## Upstream-removed / mode-specific APIs (dispositions)

Verified against the pinned CEF 158 headers and at runtime:

- **DOM access removed upstream.** There is no `GetDomDocument` in
  `include/cef_frame.h` or `include/capi/cef_frame_capi.h` in CEF 158
  (the `cef_dom_*` types remain bound but unreachable). Use JS
  evaluation (`CefFrame::ExecuteJavaScript` / the bridge) instead.
- **Accessibility handler is OSR-only.** `CefClient` has no
  accessibility-handler getter in 158; the handler is exposed via
  `CefRenderHandler::GetAccessibilityHandler`
  (`include/cef_render_handler.h`), which only applies to off-screen
  rendering browsers. Verified in OSR mode (`--osr-test --a11y-test`:
  tree-change callbacks fire). For windowed Views browsers,
  `CefBrowserHost::SetAccessibilityState` is exercised by
  `--a11y-test`; tree-change callbacks do not apply there.
- **Drag and print-dialog handlers are not consulted in Chrome-style
  Views mode.** Neither synthetic `dragTargetDragEnter` calls nor a
  real page-initiated drag sequence (mousedown/move/up on a
  draggable element) ever query `CefClient::GetDragHandler` on
  CEF 158 in a Views window (verified by getter instrumentation), and
  `CefBrowserHost::Print` likewise never queries `getPrintHandler`
  there (verified with and without a default CUPS printer). Both
  handlers **are** consulted in OSR mode: `--osr-test --drag-test`
  fires `OnDragEnter` for synthetic external drags, and
  `--osr-test --print-test` runs the full dialog flow (below).
  The handler types remain bound and wired for OSR/custom flows.
- **Print job callback (`OnPrintJob`) is not reached on this platform
  (upstream/environment disposition).** In OSR mode the getter is
  queried and `OnPrintStart` → `OnPrintSettings` fire, but CEF
  supplies blank defaults (`device=''`, `dpi=0`); the client must
  fully populate the settings (device name, orientation, color
  model, copies, collate, `dpi > 0`, duplex, and
  `setPrinterPrintableArea`) or Chromium aborts before the dialog
  ("selected printer is not available"). With complete settings
  `OnPrintDialog` fires; its `cont()`/`cancel()` must be deferred
  (calling either synchronously traps), and after `cont()` the
  settings/callback references must not be released (CEF keeps
  borrowed pointers into the async job; releasing traps).
  `cont()` with an empty device name and no default printer also
  traps in CEF 158 — cancel instead. Even with a valid default CUPS
  printer and a named device, Chromium's OOP print worker fails
  rendering the job (`print_job_worker_oop.cc: kFailed`) before CEF
  ever invokes `OnPrintJob`. This is upstream/CEF-service behavior,
  not a bindings issue — verified three ways: (1) a minimal pure-C
  client against the same distribution (same OSR flow, same
  settings, `no_sandbox=1`) reproduces the identical sequence and
  `kFailed`; (2) syscall tracing shows the print backend service
  process successfully enumerates the printer via CUPS
  (Get-Printer-Attributes response contains the printer with
  correct Letter media caps), then fails `RenderPrintedDocument`
  instantly without ever fetching the PPD — across dpi 100/300/600,
  empty/named device, sandbox on/off, inset/full-bleed printable
  area, gray/color, collate on/off, duplex simplex/unknown, and
  fresh vs. CEF-provided settings (the latter segfaults);
  (3) with the zygote enabled the service process instead dies with
  `*** stack smashing detected ***` (the known zygote issue;
  `--no-zygote` avoids the crash but rendering still fails).
  `PrintToPdf` works in both modes (verified PDF + completion
  callback) and remains the supported programmatic path.

## License

MIT (see `LICENSE`). Generated bindings are derived from CEF's BSD
3-clause headers; Chromium is a trademark of Google LLC. Not affiliated
with Google or the CEF project.
