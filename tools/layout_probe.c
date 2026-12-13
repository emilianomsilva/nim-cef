/* Prints sizeof() for the CEF structs bound in cef/raw/cef_all.nim.
 * tools/generate_bindings.nim compiles and runs this probe against the
 * pinned CEF distribution and emits tests/layout_expected.nim from the
 * output; tests/t_layout.nim then asserts the Nim sizes match. */
#include <stdio.h>

#include "include/capi/cef_app_capi.h"
#include "include/capi/cef_browser_capi.h"
#include "include/capi/cef_client_capi.h"
#include "include/capi/cef_command_line_capi.h"
#include "include/capi/cef_cookie_capi.h"
#include "include/capi/cef_display_handler_capi.h"
#include "include/capi/cef_download_handler_capi.h"
#include "include/capi/cef_download_item_capi.h"
#include "include/capi/cef_frame_capi.h"
#include "include/capi/cef_image_capi.h"
#include "include/capi/cef_keyboard_handler_capi.h"
#include "include/capi/cef_life_span_handler_capi.h"
#include "include/capi/cef_load_handler_capi.h"
#include "include/capi/cef_media_router_capi.h"
#include "include/capi/cef_navigation_entry_capi.h"
#include "include/capi/cef_permission_handler_capi.h"
#include "include/capi/cef_process_message_capi.h"
#include "include/capi/cef_request_context_capi.h"
#include "include/capi/cef_request_context_handler_capi.h"
#include "include/capi/cef_resource_handler_capi.h"
#include "include/capi/cef_response_capi.h"
#include "include/capi/cef_scheme_capi.h"
#include "include/capi/cef_stream_capi.h"
#include "include/capi/cef_task_capi.h"
#include "include/capi/cef_v8_capi.h"
#include "include/capi/cef_values_capi.h"
#include "include/capi/views/cef_box_layout_capi.h"
#include "include/capi/views/cef_browser_view_capi.h"
#include "include/capi/views/cef_browser_view_delegate_capi.h"
#include "include/capi/views/cef_button_capi.h"
#include "include/capi/views/cef_display_capi.h"
#include "include/capi/views/cef_fill_layout_capi.h"
#include "include/capi/views/cef_layout_capi.h"
#include "include/capi/views/cef_menu_button_capi.h"
#include "include/capi/views/cef_overlay_controller_capi.h"
#include "include/capi/views/cef_panel_capi.h"
#include "include/capi/views/cef_scroll_view_capi.h"
#include "include/capi/views/cef_textfield_capi.h"
#include "include/capi/views/cef_view_capi.h"
#include "include/capi/views/cef_window_capi.h"
#include "include/capi/views/cef_window_delegate_capi.h"
#include "include/internal/cef_string_types.h"
#include "include/internal/cef_time.h"
#include "include/internal/cef_types.h"
#include "include/internal/cef_types_geometry.h"
#include "include/internal/cef_types_input.h"

#define P(name) printf("%s %zu\n", #name, sizeof(name))

int main(void) {
  P(cef_base_ref_counted_t);
  P(cef_base_scoped_t);
  P(cef_string_utf16_t);
  P(cef_string_utf8_t);
  P(cef_string_wide_t);
  P(cef_time_t);
  P(cef_basetime_t);
  P(cef_rect_t);
  P(cef_size_t);
  P(cef_point_t);
  P(cef_insets_t);
  P(cef_settings_t);
  P(cef_browser_settings_t);
  P(cef_window_info_t);
  P(cef_main_args_t);
  P(cef_app_t);
  P(cef_client_t);
  P(cef_browser_t);
  P(cef_browser_host_t);
  P(cef_frame_t);
  P(cef_request_context_t);
  P(cef_request_context_settings_t);
  P(cef_request_context_handler_t);
  P(cef_keyboard_input_event_t);
  P(cef_mouse_input_event_t);
  P(cef_wheel_input_event_t);
  P(cef_gesture_input_event_t);
  P(cef_input_event_context_t);
  P(cef_mouse_event_t);
  P(cef_key_event_t);
  P(cef_view_t);
  P(cef_panel_t);
  P(cef_window_t);
  P(cef_browser_view_t);
  P(cef_browser_view_delegate_t);
  P(cef_window_delegate_t);
  P(cef_panel_delegate_t);
  P(cef_layout_t);
  P(cef_box_layout_t);
  P(cef_fill_layout_t);
  P(cef_button_t);
  P(cef_textfield_t);
  P(cef_menu_button_t);
  P(cef_scroll_view_t);
  P(cef_overlay_controller_t);
  P(cef_display_t);
  P(cef_life_span_handler_t);
  P(cef_display_handler_t);
  P(cef_load_handler_t);
  P(cef_keyboard_handler_t);
  P(cef_download_handler_t);
  P(cef_download_item_t);
  P(cef_permission_handler_t);
  P(cef_v8_context_t);
  P(cef_process_message_t);
  P(cef_dictionary_value_t);
  P(cef_list_value_t);
  P(cef_value_t);
  P(cef_cookie_t);
  P(cef_scheme_registrar_t);
  P(cef_resource_handler_t);
  P(cef_response_t);
  P(cef_stream_reader_t);
  P(cef_browser_process_handler_t);
  P(cef_render_process_handler_t);
  P(cef_task_t);
  P(cef_command_line_t);
  P(cef_image_t);
  P(cef_media_router_t);
  P(cef_navigation_entry_t);
  return 0;
}
