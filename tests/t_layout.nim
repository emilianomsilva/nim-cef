## Asserts that every bound Nim struct has the same size as its C
## counterpart in the pinned CEF distribution. Expected sizes are emitted
## by tools/generate_bindings.nim from tools/layout_probe.c into
## tests/layout_expected.nim.

import cef/raw/cef_all
import layout_expected

proc check[T](cName: string; _: typedesc[T]) =
  for (name, size) in LayoutSizes:
    if name == cName:
      doAssert sizeof(T) == size,
        cName & ": Nim sizeof=" & $sizeof(T) & " C sizeof=" & $size
      return
  doAssert false, "no expected size recorded for " & cName

check("cef_base_ref_counted_t", CefBaseRefCountedT)
check("cef_base_scoped_t", CefBaseScopedT)
check("cef_string_utf16_t", CefStringUtf16T)
check("cef_string_utf8_t", CefStringUtf8T)
check("cef_string_wide_t", CefStringWideT)
check("cef_time_t", CefTimeT)
check("cef_basetime_t", CefBasetimeT)
check("cef_rect_t", CefRectT)
check("cef_size_t", CefSizeT)
check("cef_point_t", CefPointT)
check("cef_insets_t", CefInsetsT)
check("cef_settings_t", CefSettingsT)
check("cef_browser_settings_t", CefBrowserSettingsT)
check("cef_window_info_t", CefWindowInfoT)
check("cef_main_args_t", CefMainArgsT)
check("cef_app_t", CefAppT)
check("cef_client_t", CefClientT)
check("cef_browser_t", CefBrowserT)
check("cef_browser_host_t", CefBrowserHostT)
check("cef_frame_t", CefFrameT)
check("cef_request_context_t", CefRequestContextT)
check("cef_request_context_settings_t", CefRequestContextSettingsT)
check("cef_request_context_handler_t", CefRequestContextHandlerT)
check("cef_keyboard_input_event_t", CefKeyboardInputEventT)
check("cef_mouse_input_event_t", CefMouseInputEventT)
check("cef_wheel_input_event_t", CefWheelInputEventT)
check("cef_gesture_input_event_t", CefGestureInputEventT)
check("cef_input_event_context_t", CefInputEventContextT)
check("cef_mouse_event_t", CefMouseEventT)
check("cef_key_event_t", CefKeyEventT)
check("cef_view_t", CefViewT)
check("cef_panel_t", CefPanelT)
check("cef_window_t", CefWindowT)
check("cef_browser_view_t", CefBrowserViewT)
check("cef_browser_view_delegate_t", CefBrowserViewDelegateT)
check("cef_window_delegate_t", CefWindowDelegateT)
check("cef_panel_delegate_t", CefPanelDelegateT)
check("cef_layout_t", CefLayoutT)
check("cef_box_layout_t", CefBoxLayoutT)
check("cef_fill_layout_t", CefFillLayoutT)
check("cef_button_t", CefButtonT)
check("cef_textfield_t", CefTextfieldT)
check("cef_menu_button_t", CefMenuButtonT)
check("cef_scroll_view_t", CefScrollViewT)
check("cef_overlay_controller_t", CefOverlayControllerT)
check("cef_display_t", CefDisplayT)
check("cef_life_span_handler_t", CefLifeSpanHandlerT)
check("cef_display_handler_t", CefDisplayHandlerT)
check("cef_load_handler_t", CefLoadHandlerT)
check("cef_keyboard_handler_t", CefKeyboardHandlerT)
check("cef_download_handler_t", CefDownloadHandlerT)
check("cef_download_item_t", CefDownloadItemT)
check("cef_permission_handler_t", CefPermissionHandlerT)
check("cef_v8_context_t", CefV8ContextT)
check("cef_process_message_t", CefProcessMessageT)
check("cef_dictionary_value_t", CefDictionaryValueT)
check("cef_list_value_t", CefListValueT)
check("cef_value_t", CefValueT)
check("cef_cookie_t", CefCookieT)
check("cef_scheme_registrar_t", CefSchemeRegistrarT)
check("cef_resource_handler_t", CefResourceHandlerT)
check("cef_response_t", CefResponseT)
check("cef_stream_reader_t", CefStreamReaderT)
check("cef_browser_process_handler_t", CefBrowserProcessHandlerT)
check("cef_render_process_handler_t", CefRenderProcessHandlerT)
check("cef_task_t", CefTaskT)
check("cef_command_line_t", CefCommandLineT)
check("cef_image_t", CefImageT)
check("cef_media_router_t", CefMediaRouterT)
check("cef_navigation_entry_t", CefNavigationEntryT)

include layout_offsets

echo "t_layout: all ", LayoutSizes.len, " struct sizes match the C probe"
