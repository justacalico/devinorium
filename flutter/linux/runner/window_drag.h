#ifndef WINDOW_DRAG_H_
#define WINDOW_DRAG_H_

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>

G_BEGIN_DECLS

void window_drag_attach(GtkWidget* view, FlBinaryMessenger* messenger);

G_END_DECLS

#endif
