## Regenerates cef/raw/cef_all.nim from the pinned CEF distribution's
## generated C API headers.
##
## Pipeline: c2nim (with CEF_CALLBACK/CEF_EXPORT defined away) converts each
## header separately; this tool then merges the results into a single raw
## module with one unified `type` block. Amalgamation is deliberate: CEF
## headers reference each other cyclically (browser <-> client <-> handlers),
## which Nim modules cannot (`import` cycles are illegal), but a single
## type section can declare everything mutually.
##
## Usage:
##   nim c -r tools/generate_bindings.nim [--cef-dir=PATH]
##
## Requires: c2nim on PATH (or $C2NIM), and a downloaded CEF distribution
## (`nimble download_cef`).

import std/[os, osproc, sets, strutils, tables]

const CefVersion = "158.0.7+g8900448+chromium-158.0.8127.108"

proc platformTag(): string =
  when defined(linux) and defined(arm64): "linuxarm64"
  elif defined(linux): "linux64"
  elif defined(windows) and defined(arm64): "windowsarm64"
  elif defined(windows): "windows64"
  elif defined(macosx) and defined(arm64): "macosarm64"
  elif defined(macosx): "macosx64"
  else: static: raise newException(ValueError, "unsupported platform")

proc findC2nim(): string =
  let env = getEnv("C2NIM")
  if env.len > 0: return env
  result = findExe("c2nim")
  if result.len == 0:
    let home = getEnv("HOME")
    if fileExists(home / ".nimble/bin/c2nim"):
      result = home / ".nimble/bin/c2nim"

# Headers in dependency order (by-value base embeddings first). Paths are
# relative to the CEF distribution's include/ directory.
proc headerList(): seq[string] =
  result = @[
    "internal/cef_string_types.h",
    "internal/cef_string_list.h",
    "internal/cef_string_map.h",
    "internal/cef_string_multimap.h",
    "internal/cef_time.h",
    "internal/cef_types_geometry.h",
    "internal/cef_types_content_settings.h",
    "internal/cef_types_input.h",
    "internal/cef_types_osr.h",
    "internal/cef_types_runtime.h",
    "internal/cef_types_color.h",
  ]
  when defined(linux):
    result.add "internal/cef_types_linux.h"
  elif defined(windows):
    result.add "internal/cef_types_win.h"
  elif defined(macosx):
    result.add "internal/cef_types_mac.h"
  result.add @[
    "internal/cef_types.h",
    "capi/cef_base_capi.h",
    "capi/cef_callback_capi.h",
    "capi/cef_values_capi.h",
    "capi/cef_string_visitor_capi.h",
    "capi/cef_task_capi.h",
    "capi/cef_thread_capi.h",
    "capi/cef_command_line_capi.h",
    "capi/cef_frame_capi.h",
    "capi/cef_browser_capi.h",
    "capi/cef_request_capi.h",
    "capi/cef_request_context_capi.h",
    "capi/cef_request_context_handler_capi.h",
    "capi/cef_cookie_capi.h",
    "capi/cef_response_capi.h",
    "capi/cef_stream_capi.h",
    "capi/cef_resource_handler_capi.h",
    "capi/cef_scheme_capi.h",
    "capi/cef_resource_bundle_handler_capi.h",
    "capi/cef_download_item_capi.h",
    "capi/cef_download_handler_capi.h",
    "capi/cef_permission_handler_capi.h",
    "capi/cef_v8_capi.h",
    "capi/cef_process_message_capi.h",
    "capi/cef_shared_process_message_builder_capi.h",
    "capi/cef_media_router_capi.h",
    "capi/cef_auth_callback_capi.h",
    "capi/cef_life_span_handler_capi.h",
    "capi/cef_display_handler_capi.h",
    "capi/cef_load_handler_capi.h",
    "capi/cef_keyboard_handler_capi.h",
    "capi/cef_focus_handler_capi.h",
    "capi/cef_context_menu_handler_capi.h",
    "capi/cef_menu_model_capi.h",
    "capi/cef_menu_model_delegate_capi.h",
    "capi/cef_dialog_handler_capi.h",
    "capi/cef_jsdialog_handler_capi.h",
    "capi/cef_drag_handler_capi.h",
    "capi/cef_drag_data_capi.h",
    "capi/cef_find_handler_capi.h",
    "capi/cef_command_handler_capi.h",
    "capi/cef_frame_handler_capi.h",
    "capi/cef_request_handler_capi.h",
    "capi/cef_resource_request_handler_capi.h",
    "capi/cef_audio_handler_capi.h",
    "capi/cef_dom_capi.h",
    "capi/cef_navigation_entry_capi.h",
    "capi/cef_preference_capi.h",
    "capi/cef_print_handler_capi.h",
    "capi/cef_print_settings_capi.h",
    "capi/cef_registration_capi.h",
    "capi/cef_render_handler_capi.h",
    "capi/cef_response_filter_capi.h",
    "capi/cef_shared_memory_region_capi.h",
    "capi/cef_ssl_info_capi.h",
    "capi/cef_ssl_status_capi.h",
    "capi/cef_urlrequest_capi.h",
    "capi/cef_component_updater_capi.h",
    "capi/cef_crash_util_capi.h",
    "capi/cef_file_util_capi.h",
    "capi/cef_i18n_util_capi.h",
    "capi/cef_origin_whitelist_capi.h",
    "capi/cef_parser_capi.h",
    "capi/cef_path_util_capi.h",
    "capi/cef_process_util_capi.h",
    "capi/cef_resource_bundle_capi.h",
    "capi/cef_server_capi.h",
    "capi/cef_task_manager_capi.h",
    "capi/cef_trace_capi.h",
    "capi/cef_waitable_event_capi.h",
    "capi/cef_xml_reader_capi.h",
    "capi/cef_zip_reader_capi.h",
    "capi/cef_accessibility_handler_capi.h",
    "capi/cef_devtools_message_observer_capi.h",
    "capi/cef_image_capi.h",
    "capi/cef_input_handler_capi.h",
    "capi/cef_input_event_utils_capi.h",
    "capi/cef_unresponsive_process_callback_capi.h",
    "capi/cef_x509_certificate_capi.h",
    "capi/cef_client_capi.h",
    "capi/cef_browser_process_handler_capi.h",
    "capi/cef_render_process_handler_capi.h",
    "capi/cef_app_capi.h",
    "capi/views/cef_view_capi.h",
    "capi/views/cef_view_delegate_capi.h",
    "capi/views/cef_layout_capi.h",
    "capi/views/cef_box_layout_capi.h",
    "capi/views/cef_fill_layout_capi.h",
    "capi/views/cef_panel_capi.h",
    "capi/views/cef_panel_delegate_capi.h",
    "capi/views/cef_window_capi.h",
    "capi/views/cef_window_delegate_capi.h",
    "capi/views/cef_browser_view_capi.h",
    "capi/views/cef_browser_view_delegate_capi.h",
    "capi/views/cef_button_capi.h",
    "capi/views/cef_button_delegate_capi.h",
    "capi/views/cef_label_button_capi.h",
    "capi/views/cef_menu_button_capi.h",
    "capi/views/cef_menu_button_delegate_capi.h",
    "capi/views/cef_textfield_capi.h",
    "capi/views/cef_textfield_delegate_capi.h",
    "capi/views/cef_scroll_view_capi.h",
    "capi/views/cef_overlay_controller_capi.h",
    "capi/views/cef_display_capi.h",
  ]

# Types c2nim cannot extract from the CEF headers (macro-generated enums,
# platform typedefs). Aliases are inserted only when the real declaration
# is absent from the generated output. All are `cint`-sized in the C API.
const PreludeAliases = [
  ("Char16T", "uint16"),
  ("CefStringT", "CefStringUtf16T"),
  ("CefCharT", "Char16T"),
  ("CefStringUserfreeT", "ptr CefStringUtf16T"),
  ("CefErrorCodeT", "cint"),
  ("CefWindowOpenDispositionT", "cint"),
  ("CefPermissionRequestTypesT", "cint"),
  ("CefPostDataElementTypeT", "cint"),
  ("CefChannelLayoutT", "cint"),
  ("CefChromePageActionIconTypeT", "cint"),
  ("CefChromeToolbarButtonTypeT", "cint"),
  ("CefTaskTypeT", "cint"),
  ("CefThreadIdT", "cint"),
  ("CefColorT", "uint32"),
  ("CefContentSettingTypesT", "cint"),
  ("CefContentSettingValuesT", "cint"),
  ("CefCursorHandleT", "pointer"),
  ("CefEventHandleT", "pointer"),
  ("CefEventFlagsT", "uint32"),
  ("CefPlatformThreadIdT", "int"),
  ("CefPointerTypeT", "cint"),
  ("CefKeyEventTypeT", "cint"),
  ("CefMouseButtonTypeT", "cint"),
  ("CefWindowHandleT", "pointer"),
  ("CefAcceleratedPaintInfoT", "CefAcceleratedPaintInfoCommonT"),
  ("CefGestureInputEventTypeT", "cint"),
  ("CefGestureDeviceT", "cint"),
  ("CefGestureScrollUnitsT", "cint"),
  ("CefWheelEventPhaseT", "cint"),
  ("CefMouseInputEventTypeT", "cint"),
  ("CefTerminationStatusT", "cint"),
  ("UintptrT", "csize_t"),
  ("IntptrT", "int"),
  ("TimeT", "int"),
  ("Int8T", "int8"),
  ("Uint8T", "uint8"),
  ("Int16T", "int16"),
  ("Uint16T", "uint16"),
  ("Int32T", "int32"),
  ("Uint32T", "uint32"),
  ("Int64T", "int64"),
  ("Uint64T", "uint64"),
]

# Opaque impl structs for the string container types, whose definitions
# c2nim drops (they are only declared, never defined, in the headers); plus
# hand-transcribed structs from internal/cef_types_input.h, which c2nim
# ignores wholesale. Layouts verified by tests/t_layout.nim.
const PreludeImplTypes = [
  "  CefStringListImplT* {.importc: \"cef_string_list_t\", header: \"include/internal/cef_string_list.h\", bycopy.} = object\n",
  "  CefStringMapImplT* {.importc: \"cef_string_map_t\", header: \"include/internal/cef_string_map.h\", bycopy.} = object\n",
  "  CefStringMultimapImplT* {.importc: \"cef_string_multimap_t\", header: \"include/internal/cef_string_multimap.h\", bycopy.} = object\n",
  "  CefMouseInputEventT* {.importc: \"cef_mouse_input_event_t\", header: \"include/internal/cef_types_input.h\", bycopy.} = object\n" &
    "    size*: csize_t\n" &
    "    `type`*: CefMouseInputEventTypeT\n" &
    "    modifiers*: uint32\n" &
    "    timestamp*: int64\n" &
    "    x*: float32\n    y*: float32\n    screenX*: float32\n    screenY*: float32\n" &
    "    button*: CefMouseButtonTypeT\n" &
    "    clickCount*: int32\n" &
    "    pointerType*: CefPointerTypeT\n" &
    "    pointerId*: int32\n" &
    "    pressure*: float32\n" &
    "    tiltX*: float64\n    tiltY*: float64\n" &
    "    tangentialPressure*: float32\n" &
    "    twist*: int32\n" &
    "    movementX*: int32\n    movementY*: int32\n" &
    "    isRawMovementEvent*: int32\n" &
    "    deviceId*: int32\n" &
    "    menuSourceType*: int32\n",
  "  CefGestureInputEventT* {.importc: \"cef_gesture_input_event_t\", header: \"include/internal/cef_types_input.h\", bycopy.} = object\n" &
    "    size*: csize_t\n" &
    "    `type`*: CefGestureInputEventTypeT\n" &
    "    modifiers*: uint32\n" &
    "    timestamp*: int64\n" &
    "    x*: float32\n    y*: float32\n    screenX*: float32\n    screenY*: float32\n" &
    "    sourceDevice*: CefGestureDeviceT\n" &
    "    primaryPointerType*: CefPointerTypeT\n" &
    "    primaryUniqueTouchEventId*: uint32\n" &
    "    uniqueTouchEventId*: uint32\n" &
    "    isSourceTouchEventSetBlocking*: int32\n" &
    "    tapCount*: int32\n" &
    "    width*: float32\n    height*: float32\n" &
    "    deltaX*: float32\n    deltaY*: float32\n" &
    "    deltaXUnconstrained*: float32\n    deltaYUnconstrained*: float32\n" &
    "    deltaUnits*: CefGestureScrollUnitsT\n" &
    "    inertialPhase*: int32\n" &
    "    pointerCount*: int32\n" &
    "    scale*: float32\n" &
    "    velocityX*: float32\n    velocityY*: float32\n" &
    "    targetViewport*: int32\n" &
    "    preventBoosting*: int32\n" &
    "    needsWheelEvent*: int32\n" &
    "    zoomDisabled*: int32\n" &
    "    synthetic*: int32\n" &
    "    cursorControl*: int32\n",
  "  CefKeyboardInputEventT* {.importc: \"cef_keyboard_input_event_t\", header: \"include/internal/cef_types_input.h\", bycopy.} = object\n" &
    "    size*: csize_t\n" &
    "    `type`*: CefKeyEventTypeT\n" &
    "    modifiers*: uint32\n" &
    "    timestamp*: int64\n" &
    "    domCode*: uint32\n" &
    "    domKey*: uint32\n" &
    "    windowsKeyCode*: cint\n" &
    "    isSystemKey*: cint\n" &
    "    text*: array[4, Char16T]\n" &
    "    unmodifiedText*: array[4, Char16T]\n",
  "  CefInputEventContextT* {.importc: \"cef_input_event_context_t\", header: \"include/internal/cef_types_input.h\", bycopy.} = object\n" &
    "    size*: csize_t\n" &
    "    focusOnEditableField*: cint\n" &
    "    osEvent*: CefEventHandleT\n",
  "  CefWheelInputEventT* {.importc: \"cef_wheel_input_event_t\", header: \"include/internal/cef_types_input.h\", bycopy.} = object\n" &
    "    size*: csize_t\n" &
    "    modifiers*: uint32\n" &
    "    timestamp*: int64\n" &
    "    x*: float32\n    y*: float32\n    screenX*: float32\n    screenY*: float32\n" &
    "    deltaX*: float32\n    deltaY*: float32\n" &
    "    wheelTicksX*: float32\n    wheelTicksY*: float32\n" &
    "    deltaUnits*: CefGestureScrollUnitsT\n" &
    "    phase*: CefWheelEventPhaseT\n" &
    "    momentumPhase*: CefWheelEventPhaseT\n" &
    "    railsMode*: int32\n" &
    "    accelerationRatioX*: float32\n    accelerationRatioY*: float32\n",
  # cef_version_info.h: c2nim discards the whole header (nested
  # CEF_API_ADDED blocks inside the struct body plus the unversioned
  # duplicate definition under #elif). Hand-transcribed from the
  # CEF_API_ADDED(13800) definition, incl. the 14600/15101 additions.
  "  CefVersionInfoT* {.importc: \"cef_version_info_t\", header: \"include/cef_version_info.h\", bycopy.} = object\n" &
    "    size*: csize_t\n" &
    "    cefVersionMajor*: cint\n    cefVersionMinor*: cint\n" &
    "    cefVersionPatch*: cint\n    cefCommitNumber*: cint\n" &
    "    chromeVersionMajor*: cint\n    chromeVersionMinor*: cint\n" &
    "    chromeVersionBuild*: cint\n    chromeVersionPatch*: cint\n" &
    "    sandboxCompatHash*: array[17, char]\n" &
    "    libcefPath*: ptr WcharT\n" &
    "    libcefIsBundled*: cint\n" &
    "    libcefVersionFull*: cstring\n" &
    "    installerErrorCode*: cint\n" &
    "    installerErrorMessage*: cstring\n",
]

# Fields that exist in the CEF 158 binary structs but that c2nim drops
# because they sit under `#if CEF_API_ADDED(CEF_EXPERIMENTAL)` in the C
# headers, which its preprocessor evaluates as false. Inserted at the end
# of the named type's field list (their C position is last).
const FieldInsertions = [
  ("CefBrowserHostT",
   "    setAxViewportCollapse*: proc (self: ptr CefBrowserHostT; enabled: cint) {.cdecl.}\n"),
]

# Hand-declared here because c2nim ignores every declaration in
# cef_string_types.h (the CEF_EXPORT form used there). These are stable,
# exported by libcef itself, and used by cef/core/strings.nim.
const StringProcs = """
proc cefStringUtf16Set*(src: ptr Char16T; srcLen: csize_t;
    output: ptr CefStringUtf16T; copy: cint): cint {.
  importc: "cef_string_utf16_set", header: "include/internal/cef_string_types.h", cdecl.}
proc cefStringUtf8Set*(src: cstring; srcLen: csize_t;
    output: ptr CefStringUtf8T; copy: cint): cint {.
  importc: "cef_string_utf8_set", header: "include/internal/cef_string_types.h", cdecl.}
proc cefStringWideSet*(src: ptr WcharT; srcLen: csize_t;
    output: ptr CefStringWideT; copy: cint): cint {.
  importc: "cef_string_wide_set", header: "include/internal/cef_string_types.h", cdecl.}
proc cefStringUtf16Clear*(str: ptr CefStringUtf16T) {.
  importc: "cef_string_utf16_clear", header: "include/internal/cef_string_types.h", cdecl.}
proc cefStringUtf8Clear*(str: ptr CefStringUtf8T) {.
  importc: "cef_string_utf8_clear", header: "include/internal/cef_string_types.h", cdecl.}
proc cefStringWideClear*(str: ptr CefStringWideT) {.
  importc: "cef_string_wide_clear", header: "include/internal/cef_string_types.h", cdecl.}
proc cefStringUtf16Cmp*(str1: ptr CefStringUtf16T;
    str2: ptr CefStringUtf16T): cint {.
  importc: "cef_string_utf16_cmp", header: "include/internal/cef_string_types.h", cdecl.}
proc cefStringUtf8Cmp*(str1: ptr CefStringUtf8T;
    str2: ptr CefStringUtf8T): cint {.
  importc: "cef_string_utf8_cmp", header: "include/internal/cef_string_types.h", cdecl.}
proc cefStringWideCmp*(str1: ptr CefStringWideT;
    str2: ptr CefStringWideT): cint {.
  importc: "cef_string_wide_cmp", header: "include/internal/cef_string_types.h", cdecl.}
proc cefStringUtf16ToUtf8*(src: ptr Char16T; srcLen: csize_t;
    output: ptr CefStringUtf8T): cint {.
  importc: "cef_string_utf16_to_utf8", header: "include/internal/cef_string_types.h", cdecl.}
proc cefStringUtf8ToUtf16*(src: cstring; srcLen: csize_t;
    output: ptr CefStringUtf16T): cint {.
  importc: "cef_string_utf8_to_utf16", header: "include/internal/cef_string_types.h", cdecl.}
proc cefStringWideToUtf8*(src: ptr WcharT; srcLen: csize_t;
    output: ptr CefStringUtf8T): cint {.
  importc: "cef_string_wide_to_utf8", header: "include/internal/cef_string_types.h", cdecl.}
proc cefStringUtf8ToWide*(src: cstring; srcLen: csize_t;
    output: ptr CefStringWideT): cint {.
  importc: "cef_string_utf8_to_wide", header: "include/internal/cef_string_types.h", cdecl.}
proc cefStringWideToUtf16*(src: ptr WcharT; srcLen: csize_t;
    output: ptr CefStringUtf16T): cint {.
  importc: "cef_string_wide_to_utf16", header: "include/internal/cef_string_types.h", cdecl.}
proc cefStringUtf16ToWide*(src: ptr Char16T; srcLen: csize_t;
    output: ptr CefStringWideT): cint {.
  importc: "cef_string_utf16_to_wide", header: "include/internal/cef_string_types.h", cdecl.}
proc cefStringAsciiToUtf16*(src: cstring; srcLen: csize_t;
    output: ptr CefStringUtf16T): cint {.
  importc: "cef_string_ascii_to_utf16", header: "include/internal/cef_string_types.h", cdecl.}
proc cefStringAsciiToWide*(src: cstring; srcLen: csize_t;
    output: ptr CefStringWideT): cint {.
  importc: "cef_string_ascii_to_wide", header: "include/internal/cef_string_types.h", cdecl.}
proc cefStringUserfreeUtf16Alloc*(): CefStringUserfreeUtf16T {.
  importc: "cef_string_userfree_utf16_alloc", header: "include/internal/cef_string_types.h", cdecl.}
proc cefStringUserfreeUtf16Free*(str: CefStringUserfreeUtf16T) {.
  importc: "cef_string_userfree_utf16_free", header: "include/internal/cef_string_types.h", cdecl.}
proc cefStringUserfreeUtf8Alloc*(): CefStringUserfreeUtf8T {.
  importc: "cef_string_userfree_utf8_alloc", header: "include/internal/cef_string_types.h", cdecl.}
proc cefStringUserfreeUtf8Free*(str: CefStringUserfreeUtf8T) {.
  importc: "cef_string_userfree_utf8_free", header: "include/internal/cef_string_types.h", cdecl.}
proc cefStringUserfreeWideAlloc*(): CefStringUserfreeWideT {.
  importc: "cef_string_userfree_wide_alloc", header: "include/internal/cef_string_types.h", cdecl.}
proc cefStringUserfreeWideFree*(str: CefStringUserfreeWideT) {.
  importc: "cef_string_userfree_wide_free", header: "include/internal/cef_string_types.h", cdecl.}
proc cefStringUtf16ToLower*(src: ptr Char16T; srcLen: csize_t;
    output: ptr CefStringUtf16T): cint {.
  importc: "cef_string_utf16_to_lower", header: "include/internal/cef_string_types.h", cdecl.}
proc cefStringUtf16ToUpper*(src: ptr Char16T; srcLen: csize_t;
    output: ptr CefStringUtf16T): cint {.
  importc: "cef_string_utf16_to_upper", header: "include/internal/cef_string_types.h", cdecl.}

template cef_string_utf16_set*(src, srcLen, output, copyFlag: untyped): untyped =
  cefStringUtf16Set(src, srcLen, output, copyFlag)
template cef_string_utf16_clear*(str: untyped): untyped =
  cefStringUtf16Clear(str)
template cef_string_utf16_cmp*(a, b: untyped): untyped =
  cefStringUtf16Cmp(a, b)
template cef_string_utf16_to_utf8*(src, srcLen, output: untyped): untyped =
  cefStringUtf16ToUtf8(src, srcLen, output)
template cef_string_ascii_to_utf16*(src, srcLen, output: untyped): untyped =
  cefStringAsciiToUtf16(src, srcLen, output)
template cef_string_clear*(str: untyped): untyped =
  cefStringUtf16Clear(str)
template cef_string_from_ascii*(src, srcLen, output: untyped): untyped =
  cefStringAsciiToUtf16(src, srcLen, output)
template cef_string_copy*(src, srcLen, output: untyped): untyped =
  cefStringUtf16Set(src, srcLen, output, 1)
template cef_string_utf8_set*(src, srcLen, output, copyFlag: untyped): untyped =
  cefStringUtf8Set(src, srcLen, output, copyFlag)
template cef_string_wide_set*(src, srcLen, output, copyFlag: untyped): untyped =
  cefStringWideSet(src, srcLen, output, copyFlag)
template cef_string_utf8_clear*(str: untyped): untyped =
  cefStringUtf8Clear(str)
template cef_string_wide_clear*(str: untyped): untyped =
  cefStringWideClear(str)
template cef_string_utf8_cmp*(a, b: untyped): untyped =
  cefStringUtf8Cmp(a, b)
template cef_string_wide_cmp*(a, b: untyped): untyped =
  cefStringWideCmp(a, b)
template cef_string_wide_to_utf8*(src, srcLen, output: untyped): untyped =
  cefStringWideToUtf8(src, srcLen, output)
template cef_string_utf8_to_wide*(src, srcLen, output: untyped): untyped =
  cefStringUtf8ToWide(src, srcLen, output)
template cef_string_wide_to_utf16*(src, srcLen, output: untyped): untyped =
  cefStringWideToUtf16(src, srcLen, output)
template cef_string_utf16_to_wide*(src, srcLen, output: untyped): untyped =
  cefStringUtf16ToWide(src, srcLen, output)
template cef_string_ascii_to_wide*(src, srcLen, output: untyped): untyped =
  cefStringAsciiToWide(src, srcLen, output)
template cef_string_utf16_to_lower*(src, srcLen, output: untyped): untyped =
  cefStringUtf16ToLower(src, srcLen, output)
template cef_string_utf16_to_upper*(src, srcLen, output: untyped): untyped =
  cefStringUtf16ToUpper(src, srcLen, output)
template cef_string_utf8_to_utf16*(src, srcLen, output: untyped): untyped =
  cefStringUtf8ToUtf16(src, srcLen, output)
"""

# Hand-declared from include/cef_api_hash.h (no C API header exists for it).
# CEF_API_VERSION in the pinned distribution is CEF_API_VERSION_EXPERIMENTAL.
# Also from include/cef_id_mappers.h (free functions declared in the C++
# header, exported by libcef): pack/command id name mappers.
const ExtraProcs = """
const CefApiVersion* = 999999

proc cefApiHash*(version: cint; entry: cint): cstring {.
  importc: "cef_api_hash", header: "include/cef_api_hash.h", raises: [].}
proc cefApiVersion*(): cint {.
  importc: "cef_api_version", header: "include/cef_api_hash.h", raises: [].}
proc cefIdForPackResourceName*(name: cstring): cint {.
  importc: "cef_id_for_pack_resource_name", header: "include/cef_id_mappers.h", raises: [].}
proc cefIdForPackStringName*(name: cstring): cint {.
  importc: "cef_id_for_pack_string_name", header: "include/cef_id_mappers.h", raises: [].}
proc cefIdForCommandIdName*(name: cstring): cint {.
  importc: "cef_id_for_command_id_name", header: "include/cef_id_mappers.h", raises: [].}
proc cefVersionInfo*(entry: cint): cint {.
  importc: "cef_version_info", header: "include/cef_version_info.h", raises: [].}
proc cefVersionFull*(): cstring {.
  importc: "cef_version_full", header: "include/cef_version_info.h", raises: [].}
proc cefVersionInfoAll*(info: ptr CefVersionInfoT) {.
  importc: "cef_version_info_all", header: "include/cef_version_info.h", raises: [].}
"""

type BlockKind = enum bkType, bkConst, bkProc, bkSkip

proc blockKindOf(line: string): BlockKind =
  if line == "type" or line.startsWith("type ") or line.startsWith("type\t"):
    bkType
  elif line == "const" or line.startsWith("const "):
    bkConst
  elif line.startsWith("proc ") or line.startsWith("func ") or
      line.startsWith("template "):
    bkProc
  else:
    bkSkip

proc isBlockStart(line: string): bool =
  line.startsWith("type") or line == "const" or line.startsWith("const ") or
    line.startsWith("proc ") or line.startsWith("func ") or
    line.startsWith("template ") or line.startsWith("when ") or
    line.startsWith("import") or line.startsWith("var ")

proc entryName(line: string): string =
  ## First identifier of an indented type-entry line, sans `*`.
  var i = 0
  while i < line.len and line[i] == ' ': inc i
  let start = i
  while i < line.len and (line[i].isAlphaAscii or line[i].isDigit or line[i] == '_'): inc i
  result = line[start ..< i]

proc isEntryStart(line: string): bool =
  ## `  Identifier...` at exactly indent 2 (a new type entry in c2nim output).
  line.len > 2 and line[0] == ' ' and line[1] == ' ' and line[2] != ' ' and
    (line[2].isAlphaAscii or line[2] == '_') and not line.strip().startsWith("#")

proc procNameOf(line: string): string =
  ## Name of a `proc`/`func`/`template` declaration line, or "".
  for kw in ["proc ", "func ", "template "]:
    if line.startsWith(kw):
      var i = kw.len
      let start = i
      while i < line.len and (line[i].isAlphaAscii or line[i].isDigit or line[i] == '_'):
        inc i
      return line[start ..< i]
  result = ""

proc stripHeaderPragmas(text: string): string =
  ## Remove every `header: "..."` pragma entry. The raw layer is
  ## self-contained: Nim emits its own declarations (verified against the
  ## C layout by tests/t_layout.nim) and links libcef directly. Including
  ## the CEF headers instead would clash on `const`-ness, which Nim's
  ## `ptr` cannot express.
  result = text
  while true:
    let hpos = result.find("header: \"")
    if hpos < 0: break
    let quoteEnd = result.find('"', hpos + 9)
    if quoteEnd < 0: break
    var cutStart = hpos
    var j = hpos - 1
    while j >= 0 and result[j] in {' ', '\t', '\n', '\r'}: dec j
    var cutEnd = quoteEnd + 1
    if j >= 0 and result[j] == ',':
      cutStart = j
    else:
      var k = quoteEnd + 1
      while k < result.len and result[k] in {' ', '\t', '\n', '\r'}: inc k
      if k < result.len and result[k] == ',':
        cutEnd = k + 1
    result = result[0 ..< cutStart] & result[cutEnd .. ^1]

proc stripTypeImportc(text: string): string =
  ## Remove `importc: "..."` from type declarations in the merged type
  ## section. Types become plain Nim object types (emitted by the Nim
  ## compiler with matching layout, verified by tests/t_layout.nim),
  ## which keeps cross-module use consistent without C headers. Procs
  ## keep their `importc` symbol names.
  var inTypes = false
  var inHeader = false
  var outLines: seq[string]
  for line in text.splitLines():
    if line == "type":
      inTypes = true
      outLines.add line
      continue
    if inTypes and (line == "const" or line.startsWith("proc ") or
        line.startsWith("func ") or line.startsWith("template ")):
      inTypes = false
    if not inTypes:
      outLines.add line
      continue
    let indent = line.len - line.strip(leading = true).len
    if indent == 2 and not line.strip().startsWith("#"):
      inHeader = true
    if not inHeader:
      outLines.add line
      continue
    var l = line
    while true:
      let i = l.find("importc: \"")
      if i < 0: break
      let q = l.find('"', i + 10)
      if q < 0: break
      var cutStart = i
      var cutEnd = q + 1
      var k = cutEnd
      while k < l.len and l[k] == ' ': inc k
      if k < l.len and l[k] == ',':
        cutEnd = k + 1
        while cutEnd < l.len and l[cutEnd] == ' ': inc cutEnd
      else:
        var j = i - 1
        while j >= 0 and l[j] == ' ': dec j
        if j >= 0 and l[j] == ',':
          cutStart = j
      l = l[0 ..< cutStart] & l[cutEnd .. ^1]
    l = l.replace("{.}", "")
    l = l.replace("{..}", "")
    l = l.replace("{}", "")
    if l.strip() == "{.":
      continue
    outLines.add l
    if "= object" in l or l.strip().endsWith("="):
      inHeader = false
  result = outLines.join("\n")


# --- Hand-extracted enums -------------------------------------------------
# c2nim drops several enums wholesale (macro-generated bodies such as
# cef_errorcode_t via NET_ERROR, and all of cef_types_input.h). These are
# parsed directly from the pinned CEF headers at generation time and fed
# through the same enum transform as c2nim output, so they stay correct
# across regeneration.
const HandEnums = [
  ("internal/cef_types.h", "cef_errorcode_t", "CefErrorCodeT"),
  ("internal/cef_types.h", "cef_resultcode_t", "CefResultCodeT"),
  ("internal/cef_types.h", "cef_window_open_disposition_t", "CefWindowOpenDispositionT"),
  ("internal/cef_types.h", "cef_termination_status_t", "CefTerminationStatusT"),
  ("internal/cef_types.h", "cef_postdataelement_type_t", "CefPostDataElementTypeT"),
  ("internal/cef_types.h", "cef_channel_layout_t", "CefChannelLayoutT"),
  ("internal/cef_types.h", "cef_chrome_page_action_icon_type_t", "CefChromePageActionIconTypeT"),
  ("internal/cef_types.h", "cef_chrome_toolbar_button_type_t", "CefChromeToolbarButtonTypeT"),
  ("internal/cef_types.h", "cef_task_type_t", "CefTaskTypeT"),
  ("internal/cef_types.h", "cef_permission_request_types_t", "CefPermissionRequestTypesT"),
  ("internal/cef_types_content_settings.h", "cef_content_setting_types_t", "CefContentSettingTypesT"),
  ("internal/cef_types_content_settings.h", "cef_content_setting_values_t", "CefContentSettingValuesT"),
  ("internal/cef_types_input.h", "cef_event_flags_t", "CefEventFlagsT"),
  ("internal/cef_types_input.h", "cef_key_event_type_t", "CefKeyEventTypeT"),
  ("internal/cef_types_input.h", "cef_mouse_button_type_t", "CefMouseButtonTypeT"),
  ("internal/cef_types_input.h", "cef_pointer_type_t", "CefPointerTypeT"),
  ("internal/cef_types_input.h", "cef_mouse_input_event_type_t", "CefMouseInputEventTypeT"),
  ("internal/cef_types_input.h", "cef_gesture_input_event_type_t", "CefGestureInputEventTypeT"),
  ("internal/cef_types_input.h", "cef_gesture_device_t", "CefGestureDeviceT"),
  ("internal/cef_types_input.h", "cef_gesture_scroll_units_t", "CefGestureScrollUnitsT"),
  ("internal/cef_types_input.h", "cef_wheel_event_phase_t", "CefWheelEventPhaseT"),
  ("internal/cef_types_component.h", "cef_component_update_error_t", "CefComponentUpdateErrorT"),
  ("internal/cef_types_component.h", "cef_component_update_priority_t", "CefComponentUpdatePriorityT"),
  ("internal/cef_types_component.h", "cef_component_state_t", "CefComponentStateT"),
]

proc stripComments(text: string): string =
  result = newStringOfCap(text.len)
  var i = 0
  var inStr = false
  var inChar = false
  while i < text.len:
    let c = text[i]
    if inStr:
      result.add c
      if c == '\\' and i + 1 < text.len:
        inc i
        result.add text[i]
      elif c == '"':
        inStr = false
    elif inChar:
      result.add c
      if c == '\\' and i + 1 < text.len:
        inc i
        result.add text[i]
      elif c == '\'':
        inChar = false
    elif c == '"':
      inStr = true
      result.add c
    elif c == '\'':
      inChar = true
      result.add c
    elif c == '/' and i + 1 < text.len and text[i + 1] == '/':
      while i < text.len and text[i] != '\n':
        inc i
      continue
    elif c == '/' and i + 1 < text.len and text[i + 1] == '*':
      i += 2
      while i + 1 < text.len and not (text[i] == '*' and text[i + 1] == '/'):
        inc i
      i += 2
      continue
    else:
      result.add c
    inc i

proc evalCppCond(expr: string): bool =
  ## Evaluate the small subset of preprocessor conditions found in CEF
  ## enum bodies, for the pinned CEF 158 / host platform.
  let e = expr.strip()
  proc addedValue(inner: string): bool =
    if inner.strip() == "CEF_EXPERIMENTAL":
      return true
    try:
      return parseInt(inner.strip()) <= 15800
    except ValueError:
      return true
  if e.startsWith("CEF_API_ADDED(") and e.endsWith(")"):
    return addedValue(e[14 .. ^2])
  if e.startsWith("!CEF_API_ADDED(") and e.endsWith(")"):
    return not addedValue(e[15 .. ^2])
  if e.startsWith("! CEF_API_ADDED(") and e.endsWith(")"):
    return not addedValue(e[16 .. ^2])
  if e.startsWith("!defined("):
    return true
  if e.startsWith("defined("):
    let id = e[8 .. ^2]
    when defined(linux):
      return id in ["OS_LINUX", "__linux__"]
    elif defined(windows):
      return id in ["OS_WIN"]
    elif defined(macosx):
      return id in ["OS_MAC"]
    else:
      return false
  true

proc extractHandEnum(path: string; cTypeName: string;
    nimTypeName: string; cefDir: string): string =
  ## Parse `typedef enum { ... } cTypeName;` from a CEF header and render
  ## it in the same entry format c2nim produces. Splices `#include`s
  ## (for the NET_ERROR list) and evaluates CEF_API_ADDED guards.
  if not fileExists(path):
    return ""
  let text = stripComments(readFile(path))
  var body = ""
  var searchFrom = 0
  while true:
    let start = text.find("typedef enum", searchFrom)
    if start < 0: break
    let openBrace = text.find('{', start)
    if openBrace < 0: break
    var depth = 0
    var j = openBrace
    while j < text.len:
      if text[j] == '{': inc depth
      elif text[j] == '}':
        dec depth
        if depth == 0: break
      inc j
    if j >= text.len: break
    var k = j + 1
    while k < text.len and text[k] in {' ', '\t', '\n', '\r'}: inc k
    let nameStart = k
    while k < text.len and (text[k].isAlphaAscii or text[k].isDigit or text[k] == '_'):
      inc k
    if text[nameStart ..< k] == cTypeName:
      body = text[openBrace + 1 ..< j]
      break
    searchFrom = j + 1
  if body.len == 0:
    return ""

  type PpFrame = object
    parentActive: bool
    taken: bool
    active: bool
  var stack: seq[PpFrame]
  proc allActive(): bool =
    for fr in stack:
      if not fr.active: return false
    true
  var filtered: seq[string]
  proc processLines(lines: seq[string]) =
    for line in lines:
      let stripped = line.strip()
      if stripped.startsWith("#include"):
        let q1 = line.find('"')
        if q1 >= 0:
          let q2 = line.find('"', q1 + 1)
          let incFull = cefDir / line[q1 + 1 ..< q2]
          if fileExists(incFull):
            processLines(stripComments(readFile(incFull)).splitLines())
        continue
      if stripped.startsWith("#if") and not stripped.startsWith("#ifdef") and
          not stripped.startsWith("#ifndef"):
        let parent = allActive()
        let cond = evalCppCond(stripped[3 .. ^1])
        stack.add PpFrame(parentActive: parent, taken: parent and cond,
          active: parent and cond)
        continue
      if stripped.startsWith("#ifdef") or stripped.startsWith("#ifndef"):
        let parent = allActive()
        let on = stripped.startsWith("#ifdef")
        stack.add PpFrame(parentActive: parent, taken: parent and on,
          active: parent and on)
        continue
      if stripped.startsWith("#elif"):
        if stack.len > 0:
          let cond = evalCppCond(stripped[5 .. ^1])
          stack[^1].active = stack[^1].parentActive and not stack[^1].taken and cond
          if stack[^1].active: stack[^1].taken = true
        continue
      if stripped == "#else":
        if stack.len > 0:
          stack[^1].active = stack[^1].parentActive and not stack[^1].taken
          stack[^1].taken = true
        continue
      if stripped.startsWith("#endif"):
        if stack.len > 0: discard stack.pop()
        continue
      if stripped.startsWith("#"):
        continue
      if allActive():
        filtered.add line
  processLines(body.splitLines())

  var joined = filtered.join("\n")
  # Expand NET_ERROR(label, value) -> ERR_label = value
  while true:
    let mi = joined.find("NET_ERROR(")
    if mi < 0: break
    let closeP = joined.find(')', mi)
    if closeP < 0: break
    let inner = joined[mi + 10 ..< closeP]
    let comma = inner.find(',')
    if comma < 0: break
    let label = inner[0 ..< comma].strip()
    let value = inner[comma + 1 .. ^1].strip()
    joined = joined[0 ..< mi] & "ERR_" & label & " = " & value & "," &
      joined[closeP + 1 .. ^1]

  var members: seq[string]
  for tokRaw in joined.split(','):
    let tok = tokRaw.strip()
    if tok.len == 0: continue
    var i = 0
    let nameStart = i
    while i < tok.len and (tok[i].isAlphaAscii or tok[i].isDigit or tok[i] == '_'):
      inc i
    if i == nameStart: continue
    let mName = tok[nameStart ..< i]
    var rest = tok[i .. ^1].strip()
    if rest.len == 0:
      members.add mName
    elif rest.startsWith("="):
      members.add mName & " = " & rest[1 .. ^1].strip()
    else:
      continue
  if members.len == 0:
    return ""
  result = "  " & nimTypeName & "* {.size: sizeof(cint).} = enum\n"
  for idx, m in members:
    result.add "    " & m & (if idx < members.len - 1: ",\n" else: "\n")

when isMainModule:
  let rootDir = parentDir(parentDir(paramStr(0).absolutePath))
  var cefDir = getEnv("CEF_DIR")
  if cefDir.len == 0:
    cefDir = rootDir / "vendor" /
      ("cef_binary_" & CefVersion & "_" & platformTag() & "_minimal")
  for i in 1 ..< paramCount():
    let arg = paramStr(i)
    if arg.startsWith("--cef-dir="):
      cefDir = arg.split("=", 2)[1]
  if not dirExists(cefDir / "include"):
    echo "nim-cef: CEF distribution not found at ", cefDir
    echo "nim-cef: run `nimble download_cef`"
    quit(1)

  let c2nim = findC2nim()
  if c2nim.len == 0:
    echo "nim-cef: c2nim not found (install with `nimble install c2nim`)"
    quit(1)

  let stageDir = rootDir / "cef" / "raw" / ".stage"
  removeDir(stageDir)
  createDir(stageDir)

  let headers = headerList()
  var headerPathByBase = initTable[string, string]()
  for rel in headers:
    headerPathByBase[rel.extractFilename] = "include/" & rel

  # ---- run c2nim per header ----
  for rel in headers:
    let base = rel.extractFilename.replace(".h", "") & ".nim"
    let outPath = stageDir / base
    var extraFlags = ""
    if rel.endsWith("cef_types_linux.h"): extraFlags = " --assumedef:OS_LINUX"
    elif rel.endsWith("cef_types_win.h"): extraFlags = " --assumedef:OS_WIN"
    elif rel.endsWith("cef_types_mac.h"): extraFlags = " --assumedef:OS_MAC"
    let cmd = c2nim.quoteShell & " --header --nep1 --cdecl --skipinclude" &
      " --def:CEF_CALLBACK= --def:CEF_EXPORT=" & extraFlags &
      " -o:" & outPath.quoteShell & " " & (cefDir / "include" / rel).quoteShell
    let (outp, rc) = execCmdEx(cmd)
    if rc != 0:
      echo "nim-cef: c2nim failed for ", rel, "\n", outp
      quit(1)
    echo "  generated ", base

  # ---- merge ----
  var typeEntries: seq[string]        # each entry: full text incl. comments
  var seenTypes = initHashSet[string]()
  var constBlocks: seq[string]
  var procBlocks: seq[string]
  var seenProcs = initHashSet[string]()


  proc fixHeaderPragmas(text: string): string =
    result = text
    for base, path in headerPathByBase:
      result = result.replace("header: \"" & base & "\"",
        "header: \"" & path & "\"")
    # c2nim lowercases the leading letter of `char16_t`; normalize to the
    # alias defined in the prelude.
    result = result.replace("char16T", "Char16T")
    result = result.replace("ptr cefStringListT", "ptr CefStringListImplT")
    result = result.replace("ptr cefStringMapT", "ptr CefStringMapImplT")
    result = result.replace("ptr cefStringMultimapT", "ptr CefStringMultimapImplT")
    # Normalize stdint manglings (uint32_t -> uint32T in some contexts) to
    # the prelude aliases, whole-word only.
    proc replaceWord(text, word, repl: string): string =
      result = ""
      var i = 0
      while i < text.len:
        if text[i].isAlphaAscii or text[i] == '_':
          var j = i
          while j < text.len and (text[j].isAlphaAscii or text[j].isDigit or text[j] == '_'):
            inc j
          let tok = text[i ..< j]
          result.add(if tok == word: repl else: tok)
          i = j
        else:
          result.add text[i]
          inc i
    for w in ["uint8T", "uint16T", "uint32T", "uint64T", "int8T", "int16T",
              "int32T", "int64T", "uintptrT", "intptrT"]:
      result = replaceWord(result, w, w[0].toUpperAscii & w[1 .. ^1])
    result = replaceWord(result, "CefErrorcodeT", "CefErrorCodeT")
    result = replaceWord(result, "CefPostdataelementTypeT", "CefPostDataElementTypeT")
    result = replaceWord(result, "uint_Max", "(-1)")
    # Unwrap c2nim `when` blocks for the pinned CEF 158 / host platform:
    #   when cef_Api_Added(N)     -> keep branch iff N <= 15800
    #   when cef_Api_Removed(N)   -> keep branch iff N > 15800 (else-branch)
    #   when defined(os_Linux)   -> keep iff matching host OS
    #   when defined(<other>)    -> drop branch (keep else), e.g. cef_X11
    #   when <anything else>     -> keep branch
    # Kept lines are dedented by 2 per kept frame; a leading `var ` on
    # object fields (invalid in Nim) is stripped.
    type WhenFrame = object
      indent: int
      active: bool
    proc isHostDefine(id: string): bool =
      when defined(linux):
        return id in ["os_Linux", "OS_LINUX", "linux", "unix"]
      elif defined(windows):
        return id in ["os_Win", "OS_WIN", "windows", "win"]
      elif defined(macosx):
        return id in ["os_Mac", "OS_MAC", "macosx", "unix"]
      else:
        false
    proc evalWhen(cond: string): bool =
      # cond is the text after `when `, without the trailing colon.
      if cond.startsWith("cef_Api_Added("):
        let inner = cond[14 .. ^2]
        if inner == "cef_Experimental":
          return false
        let n = parseInt(inner.strip())
        return n <= 15800
      if cond.startsWith("cef_Api_Removed("):
        let inner = cond[16 .. ^2]
        if inner == "cef_Experimental":
          return true
        let n = parseInt(inner.strip())
        return n > 15800
      if cond.startsWith("not defined(") and cond.endsWith(")"):
        let id = cond[12 .. ^2]
        return not isHostDefine(id)
      if cond.startsWith("defined(") and cond.endsWith(")"):
        let id = cond[8 .. ^2]
        return isHostDefine(id)
      true
    var outLines: seq[string]
    var stack: seq[WhenFrame]
    for line in result.splitLines():
      let stripped = line.strip()
      let indent = line.len - stripped.len
      # Pop frames whose block has ended.
      while stack.len > 0 and stripped.len > 0 and indent <= stack[^1].indent:
        if stripped == "else:" and indent == stack[^1].indent:
          break
        discard stack.pop()
      if stripped.startsWith("when ") and stripped.endsWith(":"):
        let cond = stripped[5 .. ^2]
        stack.add WhenFrame(indent: indent, active: evalWhen(cond))
        continue
      if stripped == "else:" and stack.len > 0 and indent == stack[^1].indent:
        stack[^1].active = not stack[^1].active
        continue
      var allActive = true
      var keptFrames = 0
      for fr in stack:
        if fr.active: inc keptFrames
        else: allActive = false
      if not allActive:
        continue
      if stripped.len == 0:
        continue
      var l = line
      if keptFrames > 0:
        let dedent = min(keptFrames * 2, indent)
        l = l[dedent .. ^1]
        let s2 = l.strip()
        let ind2 = l.len - s2.len
        if ind2 >= 4 and s2.startsWith("var "):
          l = spaces(ind2) & s2[4 .. ^1]
      outLines.add l
    result = outLines.join("\n")
    # Strip `header:` pragmas from object *fields* (indent >= 4): Nim only
    # allows `header` on type/proc declarations. c2nim emits them on fields
    # that originated in `when cef_Api_Added` blocks.
    var strippedLines: seq[string]
    var declIndent = 0
    for line in result.splitLines():
      let indent = line.len - line.strip(leading = true).len
      let stripped = line.strip()
      if indent == 2 and not stripped.startsWith("#"):
        declIndent = 2
      elif indent == 4 and stripped.len > 0 and
          (stripped[0].isAlphaAscii or stripped[0] == '_'):
        # Object field declaration? `<ident>* ...`
        var k = 0
        while k < stripped.len and (stripped[k].isAlphaAscii or
            stripped[k].isDigit or stripped[k] == '_'):
          inc k
        if k < stripped.len and stripped[k] == '*':
          declIndent = 4
      let hpos = line.find("header: \"")
      if indent >= 4 and declIndent >= 4 and hpos >= 0:
        let quoteEnd = line.find('"', hpos + 9)
        var l = line
        # Remove preceding comma if present.
        var cutStart = hpos
        var j = hpos - 1
        while j >= 0 and l[j] == ' ': dec j
        if j >= 0 and l[j] == ',':
          cutStart = j
        l = l[0 ..< cutStart] & l[quoteEnd + 1 .. ^1]
        # If the comma was on the previous line, drop it there too.
        if cutStart == hpos and strippedLines.len > 0:
          let prev = strippedLines[^1]
          let prevStripped = prev.strip(leading = false)
          if prevStripped.endsWith(","):
            strippedLines[^1] = prev[0 ..< prev.len - 1]
        strippedLines.add l
      else:
        strippedLines.add line
    result = strippedLines.join("\n")

  for rel in headers:
    let base = rel.extractFilename.replace(".h", "") & ".nim"
    let content = fixHeaderPragmas(readFile(stageDir / base))
    let lines = content.splitLines()

    var i = 0
    var pendingComments: seq[string]
    while i < lines.len:
      let line = lines[i]
      if not isBlockStart(line):
        if line.strip().startsWith("##"):
          pendingComments.add line
        inc i
        continue

      let kind = blockKindOf(line)
      var blockLines: seq[string]
      if pendingComments.len > 0:
        blockLines.add pendingComments
        pendingComments = @[]
      blockLines.add line
      inc i
      while i < lines.len and not isBlockStart(lines[i]):
        blockLines.add lines[i]
        inc i

      case kind
      of bkType:
        # Split into entries at indent-2 identifier lines.
        var entry: seq[string]
        var entryName = ""
        proc flushEntry() =
          if entryName.len > 0 and not seenTypes.contains(entryName):
            seenTypes.incl entryName
            typeEntries.add entry.join("\n")
          entry = @[]
          entryName = ""
        for bl in blockLines[1 .. ^1]:   # skip the `type` line itself
          if bl == "type":
            continue
          if isEntryStart(bl):
            flushEntry()
            entryName = entryName(bl)
            entry.add bl
          elif bl.startsWith("##"):
            # Column-0 doc comments inside a c2nim type block would break
            # Nim indentation inside the merged `type` section; reindent.
            entry.add "  " & bl
          else:
            entry.add bl
        flushEntry()
      of bkConst:
        # Export const entries (c2nim leaves some unexported, which strict
        # mode flags as declared-but-not-used).
        var fixedLines: seq[string]
        for bl in blockLines:
          var fixed = bl
          let (nm, afterIdx) = (block:
            var i = 0
            while i < bl.len and bl[i] == ' ': inc i
            let start = i
            while i < bl.len and (bl[i].isAlphaAscii or bl[i].isDigit or bl[i] == '_'):
              inc i
            (bl[start ..< i], i))
          if nm.len > 0 and afterIdx < bl.len and bl[afterIdx] != '*':
            var j = afterIdx
            while j < bl.len and bl[j] == ' ': inc j
            if j < bl.len and (bl[j] == '=' or bl[j] == ':'):
              fixed = bl[0 ..< afterIdx] & "*" & bl[afterIdx .. ^1]
          fixedLines.add fixed
        constBlocks.add fixedLines.join("\n")
      of bkProc:
        let nm = procNameOf(line)
        if nm.len == 0 or not seenProcs.contains(nm):
          if nm.len > 0: seenProcs.incl nm
          procBlocks.add blockLines.join("\n")
      of bkSkip:
        discard

  # ---- collect struct info for layout verification ----
  type StructInfo = object
    nimName: string
    cName: string
    fields: seq[tuple[nimField: string, cField: string]]
  var structInfos: seq[StructInfo]
  proc camelToSnake(name: string): string =
    result = ""
    for idx, ch in name:
      if ch.isUpperAscii and idx > 0 and not result.endsWith("_"):
        result.add "_"
      result.add ch.toLowerAscii
  let handStructNames = ["CefMouseInputEventT", "CefGestureInputEventT",
    "CefKeyboardInputEventT", "CefInputEventContextT", "CefWheelInputEventT",
    "CefVersionInfoT"]
  for entry in typeEntries:
    let entryLines = entry.splitLines()
    var nimName = ""
    var headerText = ""
    var headerEndIdx = -1
    for idx, ln in entryLines:
      if nimName.len == 0 and isEntryStart(ln):
        nimName = entryName(ln)
      if nimName.len > 0:
        headerText.add ln & "\n"
        if ln.contains("= object"):
          headerEndIdx = idx
          break
    if nimName.len == 0 or headerEndIdx < 0:
      continue
    let impPos = headerText.find("importc: \"")
    if impPos < 0:
      continue
    let q1 = headerText.find('"', impPos)
    let q2 = if q1 >= 0: headerText.find('"', q1 + 1) else: -1
    if q1 < 0 or q2 <= q1:
      continue
    let cName = headerText[q1 + 1 ..< q2]
    var fields: seq[tuple[nimField: string, cField: string]]
    for ln in entryLines[headerEndIdx + 1 .. ^1]:
      if isEntryStart(ln):
        break
      let stripped = ln.strip()
      if stripped.startsWith("#") or stripped.len == 0:
        continue
      let (fName, afterIdx) = (block:
        var i = 0
        while i < ln.len and ln[i] == ' ': inc i
        let st = i
        while i < ln.len and (ln[i].isAlphaAscii or ln[i].isDigit or ln[i] == '_'):
          inc i
        (ln[st ..< i], i))
      if fName.len == 0:
        continue
      var k = afterIdx
      while k < ln.len and ln[k] == ' ': inc k
      if k >= ln.len or ln[k] != '*':
        continue
      let impF = ln.find("importc: \"")
      if impF >= 0:
        let fq1 = ln.find('"', impF)
        let fq2 = if fq1 >= 0: ln.find('"', fq1 + 1) else: -1
        if fq1 >= 0 and fq2 > fq1:
          fields.add (fName, ln[fq1 + 1 ..< fq2])
      elif nimName in handStructNames:
        fields.add (fName, camelToSnake(fName))
    structInfos.add StructInfo(nimName: nimName, cName: cName, fields: fields)
  # Hand-transcribed structs from PreludeImplTypes (c2nim ignores
  # cef_types_input.h wholesale): parse them from the prelude text.
  for impl in PreludeImplTypes:
    let implLines = impl.splitLines()
    if implLines.len == 0:
      continue
    let first = implLines[0]
    let impPos = first.find("importc: \"")
    if impPos < 0:
      continue
    let q1 = first.find('"', impPos)
    let q2 = if q1 >= 0: first.find('"', q1 + 1) else: -1
    if q1 < 0 or q2 <= q1:
      continue
    let cName = first[q1 + 1 ..< q2]
    let nimName = entryName(first)
    if nimName notin handStructNames:
      continue
    var fields: seq[tuple[nimField: string, cField: string]]
    for ln in implLines[1 .. ^1]:
      let stripped = ln.strip().replace("`", "")
      if stripped.len == 0:
        continue
      var i = 0
      while i < stripped.len and (stripped[i].isAlphaAscii or
          stripped[i].isDigit or stripped[i] == '_'):
        inc i
      if i == 0:
        continue
      let fName = stripped[0 ..< i]
      if i < stripped.len and stripped[i] == '*':
        fields.add (fName, camelToSnake(fName))
    structInfos.add StructInfo(nimName: nimName, cName: cName, fields: fields)

  # ---- hand-extracted enums c2nim drops ----
  for (relPath, cTypeName, nimTypeName) in HandEnums:
    if nimTypeName in seenTypes:
      continue
    let handEntry = extractHandEnum(cefDir / "include" / relPath, cTypeName,
      nimTypeName, cefDir)
    if handEntry.len > 0:
      seenTypes.incl nimTypeName
      typeEntries.insert(handEntry, 0)
      echo "  hand enum ", nimTypeName
    else:
      echo "nim-cef: warning: hand enum ", cTypeName, " not found in ", relPath

  # ---- fix enum value references with mismatched casing ----
  # c2nim sometimes emits e.g. `LOGSEVERITY_DEBUG = logseverity_Verbose`
  # where the referenced member was generated with different casing.
  var memberByLower = initTable[string, string]()
  proc leadingIdent(line: string): tuple[name: string, afterIdx: int] =
    ## Parse `<spaces><identifier>` at line start; afterIdx is the index
    ## just past the identifier (or -1 when there is no identifier).
    var i = 0
    while i < line.len and line[i] == ' ': inc i
    if i == 0 or i >= line.len: return ("", -1)
    let start = i
    while i < line.len and (line[i].isAlphaAscii or line[i].isDigit or line[i] == '_'):
      inc i
    if i == start: return ("", -1)
    result = (line[start ..< i], i)

  for entry in typeEntries:
    for ln in entry.splitLines():
      if ln.strip().startsWith("#"): continue
      let (name, afterIdx) = leadingIdent(ln)
      if name.len == 0: continue
      # Object fields look like `size* {.importc...}: type` — an enum
      # member is followed by `,`, `=` or EOL, never by `*`.
      var j = afterIdx
      while j < ln.len and ln[j] == ' ': inc j
      if j >= ln.len or ln[j] == ',' or ln[j] == '=':
        let key = name.toLowerAscii
        if key notin memberByLower:
          memberByLower[key] = name

  var fixedEntries: seq[string]
  for entry in typeEntries:
    var outLines: seq[string]
    for ln in entry.splitLines():
      var fixed = ln
      let (_, afterIdx) = leadingIdent(ln)
      if afterIdx > 0:
        var j = afterIdx
        while j < ln.len and ln[j] == ' ': inc j
        if j < ln.len and ln[j] == '=':
          var k = j + 1
          while k < ln.len and ln[k] == ' ': inc k
          let start = k
          while k < ln.len and (ln[k].isAlphaAscii or ln[k].isDigit or ln[k] == '_'):
            inc k
          if k > start:
            let refName = ln[start ..< k]
            let key = refName.toLowerAscii
            if key in memberByLower and memberByLower[key] != refName:
              fixed = ln[0 ..< start] & memberByLower[key] & ln[k .. ^1]
      outLines.add fixed
    fixedEntries.add outLines.join("\n")
  typeEntries = fixedEntries

  # c2nim mangles function-pointer fields inside `when cef_Api_Added`
  # blocks into pseudo type aliases like
  #   CefBrowserHostTsendKeyboardEvent* = proc (...)
  # Restore them to object fields: `<field>*: proc ...`.
  var pseudoFixed: seq[string]
  for entry in typeEntries:
    var outLines: seq[string]
    for ln in entry.splitLines():
      let (name, afterIdx) = leadingIdent(ln)
      var fixed = ln
      if name.len > 0 and afterIdx < ln.len and ln[afterIdx] == '*':
        var j = afterIdx + 1
        while j < ln.len and ln[j] == ' ': inc j
        if j < ln.len and ln[j] == '=':
          for known in seenTypes:
            if name.startsWith(known) and name.len > known.len:
              let rest = name[known.len .. ^1]
              if rest[0].isLowerAscii:
                let indentStr = ln[0 ..< ln.find(name)]
                fixed = indentStr & rest & "*: " & ln[j + 1 .. ^1].strip()
                break
      outLines.add fixed
    pseudoFixed.add outLines.join("\n")
  typeEntries = pseudoFixed

  # Nim forbids duplicate values in `enum` types, but CEF enums contain
  # aliases (e.g. LOGSEVERITY_DEBUG = LOGSEVERITY_VERBOSE). Rewrite each
  # generated enum as a `distinct cint` type plus a const per member.
  var enumConsts: seq[string]
  # (nimConstName, cEnumMemberName) for every emitted enum const, used to
  # generate the enum-value layout probe (tests/t_enums.nim). The C name is
  # the unsuffixed member identifier (uniqueConstName may append _2, _3...).
  var enumMembers: seq[tuple[nimName, cName: string]]
  var enumFixedEntries: seq[string]
  var seenConstNames = initHashSet[string]()
  var emittedConstByNorm = initTable[string, string]()
  proc normalizedIdent(s: string): string =
    result = ""
    for ch in s:
      if ch != '_': result.add ch.toLowerAscii
  proc uniqueConstName(name: string): string =
    # Nim identifiers are style-insensitive: COLOR_MODEL_CMYK and
    # COLOR_MODEL_CMY_K collide. Suffix later duplicates with _2, _3, ...
    result = name
    var n = 2
    while normalizedIdent(result) in seenConstNames:
      result = name & "_" & $n
      inc n
    seenConstNames.incl normalizedIdent(result)
    emittedConstByNorm[normalizedIdent(name)] = result
  for entry in typeEntries:
    let entryLines = entry.splitLines()
    var headerIdx = -1
    for idx, ln in entryLines:
      if ln.contains("= enum"):
        headerIdx = idx
        break
    if headerIdx < 0:
      enumFixedEntries.add entry
      continue
    # Type name from the header line: `<spaces>Name* ... = enum`
    let typeName = entryName(entryLines[headerIdx])
    # Member text: everything after the header, comments stripped.
    var memberText = ""
    for ln in entryLines[headerIdx + 1 .. ^1]:
      let noComment = ln.split("##")[0]
      memberText.add noComment & " "
    var constLines: seq[string]
    var prevMember = ""
    for tokRaw in memberText.split(","):
      let tok = tokRaw.strip()
      if tok.len == 0: continue
      let eqPos = tok.find("=")
      if eqPos >= 0:
        enumMembers.add (uniqueConstName(tok[0 ..< eqPos].strip()),
          tok[0 ..< eqPos].strip())
        let mName = enumMembers[^1].nimName
        let expr = tok[eqPos + 1 .. ^1].strip()
        if expr.len > 0 and (expr[0].isAlphaAscii or expr[0] == '_') and
            "=" notin expr and "(" notin expr and " " notin expr:
          let exprName = emittedConstByNorm.getOrDefault(normalizedIdent(expr), expr)
          constLines.add "  " & mName & "* = " & exprName
        else:
          let nimExpr = expr.replace("<<", " shl ").replace(">>", " shr ")
          # Literals above INT32_MAX (e.g. 0x80000000) overflow a direct
          # distinct-cint conversion; wrap through uint32.
          var bigLiteral = false
          block:
            let e = nimExpr.strip()
            if e.startsWith("0x") or e.startsWith("0X"):
              try:
                if parseHexInt(e[2 .. ^1]) > 2147483647: bigLiteral = true
              except ValueError:
                discard
            elif e.len > 0 and e.allCharsInSet(Digits):
              try:
                if parseInt(e) > 2147483647: bigLiteral = true
              except ValueError:
                discard
          if bigLiteral:
            constLines.add "  " & mName & "* = " & typeName &
              "(cast[cint](cast[uint32](" & nimExpr & ")))"
          else:
            constLines.add "  " & mName & "* = " & typeName & "(" & nimExpr & ")"
        prevMember = mName
      else:
        enumMembers.add (uniqueConstName(tok), tok)
        let finalTok = enumMembers[^1].nimName
        if prevMember.len > 0:
          constLines.add "  " & finalTok & "* = " & typeName & "(" & prevMember & ".int + 1)"
        else:
          constLines.add "  " & finalTok & "* = " & typeName & "(0)"
        prevMember = finalTok
    # Replacement entry: leading doc comments + distinct alias.
    var aliasEntry: seq[string]
    for ln in entryLines[0 ..< headerIdx]:
      aliasEntry.add ln
    aliasEntry.add "  " & typeName & "* = distinct cint"
    enumFixedEntries.add aliasEntry.join("\n")
    enumConsts.add constLines.join("\n")
  typeEntries = enumFixedEntries

  # ---- assemble output ----
  var outp = newStringOfCap(1 shl 20)
  outp.add "## Generated by tools/generate_bindings.nim from CEF " & CefVersion & ".\n"
  outp.add "## Do not edit by hand; regenerate with `nimble generate`.\n"
  outp.add "## Derived from the Chromium Embedded Framework C API headers\n"
  outp.add "## (BSD 3-clause, Copyright (c) The Chromium Embedded Framework Authors).\n\n"

  outp.add "when defined(windows):\n"
  outp.add "  type WcharT* = uint16\n"
  outp.add "else:\n"
  outp.add "  type WcharT* = int32\n\n"
  # Declared here (before the type section) because array sizes in
  # CefAcceleratedPaintInfoT reference it; the generated copy in the const
  # section is filtered out below.
  outp.add "const kAcceleratedPaintMaxPlanes* = 4\n\n"


  outp.add "type\n"
  for (name, _) in PreludeAliases:
    if name notin seenTypes:
      for (n, rhs) in PreludeAliases:
        if n == name:
          outp.add "  " & n & "* = " & rhs & "\n"
  for implType in PreludeImplTypes:
    outp.add implType
  for entry in typeEntries:
    var entryText = entry
    for (typeName, fieldLine) in FieldInsertions:
      var entryTypeName = ""
      for ln in entry.splitLines():
        if isEntryStart(ln):
          entryTypeName = entryName(ln)
          break
      if entryTypeName == typeName:
        # Insert before trailing doc-comment lines (the next declaration's
        # docs get attached to this entry by the merge).
        let entryLines = entryText.splitLines()
        var insertAt = entryLines.len
        for idx in countdown(entryLines.len - 1, 0):
          let s = entryLines[idx].strip()
          if s.len > 0 and not s.startsWith("##"):
            insertAt = idx + 1
            break
        entryText = entryLines[0 ..< insertAt].join("\n") & "\n" & fieldLine &
          entryLines[insertAt .. ^1].join("\n")
    outp.add entryText & "\n"
  outp.add "\n"

  for ec in enumConsts:
    outp.add "const\n" & ec & "\n\n"
  let preludeConstNorms = ["kacceleratedpaintmaxplanes"]
  for cb in constBlocks:
    var keptLines: seq[string]
    var dropping = false
    for ln in cb.splitLines():
      if isEntryStart(ln):
        dropping = normalizedIdent(entryName(ln)) in preludeConstNorms
      if not dropping:
        keptLines.add ln
    if keptLines.len > 1:   # more than the bare `const` line
      outp.add keptLines.join("\n") & "\n\n"
  for pb in procBlocks:
    outp.add pb & "\n\n"
  outp.add StringProcs

  # C functions never raise Nim exceptions; say so everywhere so strict
  # Effect checking passes when calling through proc fields.
  outp = outp.replace("cdecl,", "cdecl, raises: [],")
  outp = outp.replace("cdecl.}", "cdecl, raises: [].}")
  outp.add ExtraProcs
  outp = stripTypeImportc(stripHeaderPragmas(outp))

  let outPath = rootDir / "cef" / "raw" / "cef_all.nim"
  writeFile(outPath, outp)

  # Emit tests/layout_expected.nim + tests/layout_offsets.nim from a
  # generated C probe covering every bound struct and field. On probe
  # failure the previous expectations are kept.
  block:
    var probeSrc = "/* Generated by tools/generate_bindings.nim; do not edit. */\n"
    probeSrc.add "#include <stdio.h>\n#include <stddef.h>\n"
    for rel in headers:
      probeSrc.add "#include \"" & "include/" & rel & "\"\n"
    # Hand-enum source headers that are not part of the c2nim header list.
    if fileExists(cefDir / "include/internal/cef_types_component.h"):
      probeSrc.add "#include \"include/internal/cef_types_component.h\"\n"
    # Hand-transcribed in PreludeImplTypes (c2nim discards this header).
    if fileExists(cefDir / "include/cef_version_info.h"):
      probeSrc.add "#include \"include/cef_version_info.h\"\n"
    probeSrc.add "#define P(name) printf(\"%s %zu\\n\", #name, sizeof(name))\n"
    probeSrc.add "#define O(type, field) printf(\"%s.%s %zu\\n\", #type, #field, offsetof(type, field))\n"
    probeSrc.add "#define EV(name) printf(\"E %s %d\\n\", #name, (int)(name))\n"
    probeSrc.add "int main(void) {\n"
    for info in structInfos:
      probeSrc.add "  P(" & info.cName & ");\n"
      for f in info.fields:
        probeSrc.add "  O(" & info.cName & ", " & f.cField & ");\n"
    var seenEnumCNames = initHashSet[string]()
    for m in enumMembers:
      if m.cName notin seenEnumCNames:
        seenEnumCNames.incl m.cName
        probeSrc.add "  EV(" & m.cName & ");\n"
    probeSrc.add "  return 0;\n}\n"
    let probePath = rootDir / "tools" / "layout_probe.c"
    writeFile(probePath, probeSrc)
    let stubPath = rootDir / "tests" / "layout_offsets.nim"
    if not fileExists(stubPath):
      writeFile(stubPath,
        "## Generated by tools/generate_bindings.nim; do not edit.\\n")

    var cc = findExe("gcc")
    if cc.len == 0: cc = findExe("clang")
    if cc.len == 0: cc = findExe("cc")
    if cc.len == 0:
      echo "nim-cef: no C compiler found; keeping existing layout expectations"
    else:
      let probeBin = stageDir / "layout_probe"
      let crc = execCmd(cc.quoteShell & " -I" & cefDir.quoteShell & " " &
        probePath.quoteShell & " -o " & probeBin.quoteShell & " 2>/dev/null")
      if crc != 0:
        echo "nim-cef: layout probe compilation failed; keeping existing expectations"
      else:
        let (probeOut, prc) = execCmdEx(probeBin.quoteShell)
        if prc != 0:
          echo "nim-cef: layout probe execution failed; keeping existing expectations"
        else:
          var sizes: seq[tuple[name: string, size: string]]
          var offsets: seq[tuple[name: string, off: string]]
          var enumVals: seq[tuple[name: string, val: string]]
          for ln in probeOut.splitLines():
            let parts = ln.strip().splitWhitespace()
            if parts.len == 3 and parts[0] == "E":
              enumVals.add (parts[1], parts[2])
            elif parts.len == 2 and '.' in parts[0]:
              offsets.add (parts[0], parts[1])
            elif parts.len == 2:
              sizes.add (parts[0], parts[1])
          var exp = "## Generated by tools/generate_bindings.nim from tools/layout_probe.c\n"
          exp.add "## Do not edit by hand; regenerate with `nimble generate`.\n\n"
          exp.add "const LayoutSizes* = [\n"
          for (nm, sz) in sizes:
            exp.add "  (\"" & nm & "\", " & sz & "),\n"
          exp.add "]\n"
          let expPath = rootDir / "tests" / "layout_expected.nim"
          createDir(parentDir(expPath))
          writeFile(expPath, exp)
          echo "nim-cef: wrote ", expPath, " (", sizes.len, " structs)"

          var offs = "## Generated by tools/generate_bindings.nim; do not edit.\n\n"
          offs.add "import std/macros\n\n"
          offs.add "## Included by tests/t_layout.nim (which imports cef_all).\n\n"
          offs.add "macro checkSize*(T: typedesc; cName: untyped; expected: untyped): untyped =\n"
          offs.add "  result = quote do:\n"
          offs.add "    doAssert sizeof(`T`) == `expected`,\n"
          offs.add "      `cName` & \": Nim sizeof=\" & $sizeof(`T`) & \" C sizeof=\" & $`expected`\n\n"
          offs.add "macro checkField*(T: typedesc; fld: untyped; cName: untyped; expected: untyped): untyped =\n"
          offs.add "  result = quote do:\n"
          offs.add "    block:\n"
          offs.add "      var obj: `T`\n"
          offs.add "      let off = cast[int](addr obj.`fld`) - cast[int](addr obj)\n"
          offs.add "      doAssert off == `expected`,\n"
          offs.add "        `cName` & \": Nim offset=\" & $off & \" C offset=\" & $`expected`\n\n"
          var offByName = initTable[string, string]()
          for (nm, off) in offsets:
            offByName[nm] = off
          for info in structInfos:
            for (nm, sz) in sizes:
              if nm == info.cName:
                offs.add "checkSize(" & info.nimName & ", \"" & info.cName & "\", " & sz & ")\n"
                break
            for f in info.fields:
              let key = info.cName & "." & f.cField
              if key in offByName:
                offs.add "checkField(" & info.nimName & ", `" & f.nimField &
                  "`, \"" & key & "\", " & offByName[key] & ")\n"
          offs.add "\necho \"t_layout: generated size/offset checks passed\"\n"
          let offPath = rootDir / "tests" / "layout_offsets.nim"
          writeFile(offPath, offs)
          echo "nim-cef: wrote ", offPath, " (", offsets.len, " fields)"

          # Enum member values -> tests/enum_offsets.nim (included by
          # tests/t_enums.nim). Members whose C name the probe did not
          # print (should not happen) are reported and skipped.
          var enumValByName = initTable[string, string]()
          for (nm, v) in enumVals:
            enumValByName[nm] = v
          var eoffs = "## Generated by tools/generate_bindings.nim; do not edit.\n\n"
          eoffs.add "import std/macros\n\n"
          eoffs.add "## Included by tests/t_enums.nim (which imports cef_all).\n\n"
          eoffs.add "macro checkEnum*(member: untyped; cName: untyped; expected: untyped): untyped =\n"
          eoffs.add "  result = quote do:\n"
          eoffs.add "    doAssert int(`member`) == `expected`,\n"
          eoffs.add "      `cName` & \": Nim value=\" & $int(`member`) & \" C value=\" & $`expected`\n\n"
          var enumChecks = 0
          for m in enumMembers:
            if m.cName in enumValByName:
              eoffs.add "checkEnum(`" & m.nimName & "`, \"" & m.cName &
                "\", " & enumValByName[m.cName] & ")\n"
              inc enumChecks
            else:
              echo "nim-cef: warning: no C value probed for enum member ", m.cName
          eoffs.add "\necho \"t_enums: generated enum value checks passed\"\n"
          let eoffPath = rootDir / "tests" / "enum_offsets.nim"
          writeFile(eoffPath, eoffs)
          echo "nim-cef: wrote ", eoffPath, " (", enumChecks, " enum values)"
  if getEnv("NIMCEF_KEEP_STAGE") != "1":
    removeDir(stageDir)
  else:
    echo "nim-cef: kept c2nim stage at ", stageDir
  echo "nim-cef: wrote ", outPath, " (", outp.len div 1024, " KiB)"
