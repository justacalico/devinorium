import 'thread.dart';

enum ThreadDragSource { sidebar, pane }

class ThreadDrag {
  const ThreadDrag({required this.thread, required this.source});

  final Thread thread;
  final ThreadDragSource source;
}

Thread? threadFromDragData(Object data) {
  if (data is ThreadDrag) return data.thread;
  if (data is Thread) return data;
  return null;
}

ThreadDragSource threadDragSource(Object data) {
  if (data is ThreadDrag) return data.source;
  return ThreadDragSource.sidebar;
}
