#include "window_drag.h"

#include <string>

struct WindowDragState {
  FlMethodChannel* channel;
  GtkWidget* view;
  GdkEvent* press;
  std::string uri;
  bool dragging;
};

static WindowDragState* state_of(gpointer data) {
  return static_cast<WindowDragState*>(data);
}

static void state_free(gpointer data) {
  auto* state = state_of(data);
  if (state->press != nullptr) gdk_event_free(state->press);
  g_clear_object(&state->channel);
  delete state;
}

static gboolean on_widget_event(GtkWidget* widget, GdkEvent* event,
                                gpointer data) {
  auto type = gdk_event_get_event_type(event);
  if (type != GDK_BUTTON_PRESS && type != GDK_2BUTTON_PRESS &&
      type != GDK_3BUTTON_PRESS) {
    return FALSE;
  }
  auto* state = state_of(data);
  if (state->press != nullptr) gdk_event_free(state->press);
  state->press = gdk_event_copy(event);
  return FALSE;
}

static GtkWidget* drag_widget(GtkWidget* view) {
  if (!GTK_IS_CONTAINER(view)) return view;
  GList* children = gtk_container_get_children(GTK_CONTAINER(view));
  GtkWidget* found = view;
  for (GList* item = children; item != nullptr; item = item->next) {
    auto* child = GTK_WIDGET(item->data);
    if (GTK_IS_EVENT_BOX(child)) {
      found = child;
      break;
    }
  }
  g_list_free(children);
  return found;
}

static void on_drag_data_get(GtkWidget* widget, GdkDragContext* context,
                             GtkSelectionData* data, guint info, guint time,
                             gpointer user_data) {
  auto* state = state_of(user_data);
  if (state->uri.empty()) return;
  gchar* uris[] = {const_cast<gchar*>(state->uri.c_str()), nullptr};
  gtk_selection_data_set_uris(data, uris);
}

static void on_drag_end(GtkWidget* widget, GdkDragContext* context,
                        gpointer user_data) {
  auto* state = state_of(user_data);
  if (!state->dragging) return;
  state->dragging = false;
  state->uri.clear();
  fl_method_channel_invoke_method(state->channel, "ended", nullptr, nullptr,
                                  nullptr, nullptr);
}

static void respond(FlMethodCall* call, bool ok) {
  g_autoptr(FlValue) value = fl_value_new_bool(ok);
  fl_method_call_respond_success(call, value, nullptr);
}

static void on_method_call(FlMethodChannel* channel, FlMethodCall* call,
                           gpointer user_data) {
  auto* state = state_of(user_data);
  const gchar* name = fl_method_call_get_name(call);
  if (g_strcmp0(name, "start") != 0) {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  FlValue* args = fl_method_call_get_args(call);
  FlValue* path_value = nullptr;
  if (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_MAP) {
    path_value = fl_value_lookup_string(args, "path");
  }
  auto press_type = state->press != nullptr
                         ? gdk_event_get_event_type(state->press)
                         : GDK_NOTHING;
  if (path_value == nullptr ||
      fl_value_get_type(path_value) != FL_VALUE_TYPE_STRING ||
      (press_type != GDK_BUTTON_PRESS && press_type != GDK_2BUTTON_PRESS &&
       press_type != GDK_3BUTTON_PRESS)) {
    respond(call, false);
    return;
  }
  const gchar* path = fl_value_get_string(path_value);
  g_autofree gchar* uri = g_filename_to_uri(path, nullptr, nullptr);
  if (uri == nullptr) {
    respond(call, false);
    return;
  }

  // GTK still holds the button press that Flutter is tracking. Release it
  // so the native drag can take the pointer.
  GdkEvent* release = gdk_event_copy(state->press);
  release->type = GDK_BUTTON_RELEASE;
  gtk_main_do_event(release);
  gdk_event_free(release);

  state->uri = uri;
  state->dragging = true;
  GtkTargetList* targets = gtk_target_list_new(nullptr, 0);
  gtk_target_list_add_uri_targets(targets, 0);
  gdouble x = 0;
  gdouble y = 0;
  guint button = 1;
  gdk_event_get_coords(state->press, &x, &y);
  gdk_event_get_button(state->press, &button);
  GdkDragContext* context = gtk_drag_begin_with_coordinates(
      state->view, targets, GDK_ACTION_COPY, static_cast<gint>(button),
      state->press, static_cast<gint>(x), static_cast<gint>(y));
  gtk_target_list_unref(targets);
  if (context == nullptr) {
    state->dragging = false;
    state->uri.clear();
    respond(call, false);
    return;
  }
  gtk_drag_set_icon_name(context, "text-x-generic", 0, 0);
  respond(call, true);
}

void window_drag_attach(GtkWidget* view, FlBinaryMessenger* messenger) {
  auto* state = new WindowDragState();
  state->view = drag_widget(view);
  state->press = nullptr;
  state->dragging = false;
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  state->channel = fl_method_channel_new(messenger, "devinorium/window_drag",
                                         FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(state->channel, on_method_call,
                                            state, nullptr);
  g_signal_connect(state->view, "event", G_CALLBACK(on_widget_event), state);
  g_signal_connect(state->view, "drag-data-get", G_CALLBACK(on_drag_data_get),
                   state);
  g_signal_connect(state->view, "drag-end", G_CALLBACK(on_drag_end), state);
  g_object_set_data_full(G_OBJECT(view), "devinorium-window-drag", state,
                         state_free);
}
