import 'tui_data.dart';
import 'tui_session_controller.dart';

String formatTuiProjectList(
  List<Map<String, dynamic>> projects,
  Map<String, dynamic> activeProject,
) {
  if (projects.isEmpty) return 'No projects';
  final activeId = asInt(activeProject['id']);
  return [
    'Projects:',
    for (var i = 0; i < projects.length; i++)
      '${i + 1}. ${asString(projects[i]['name'], 'project')}${asInt(projects[i]['id']) == activeId ? ' [active]' : ''}  ${asString(projects[i]['path'])}',
  ].join('\n');
}

String formatTuiThreadList(
  List<Map<String, dynamic>> threads,
  String? activeThreadId,
) {
  if (threads.isEmpty) return 'No threads';
  return [
    'Threads:',
    for (var i = 0; i < threads.length; i++)
      '${i + 1}. ${asString(threads[i]['title'], 'Untitled')}${asString(threads[i]['id']) == activeThreadId ? ' [active]' : ''}  ${asString(threads[i]['id'])}',
  ].join('\n');
}

String formatTuiServerList(List<Map<String, dynamic>> servers) {
  if (servers.isEmpty) return 'No saved servers';
  return [
    'Servers:',
    for (var i = 0; i < servers.length; i++)
      '${i + 1}. ${asString(servers[i]['label'], asString(servers[i]['base_url']))}${servers[i]['current'] == true ? ' [current]' : ''}  ${asString(servers[i]['base_url'])}',
  ].join('\n');
}

String formatTuiProviderList(TuiSessionController session) {
  if (session.providers.isEmpty) return 'No providers';
  final current = asString(session.threadState['provider']);
  return [
    'Providers:',
    for (var i = 0; i < session.providers.length; i++)
      '${i + 1}. ${asString(session.providers[i]['display_name'], asString(session.providers[i]['id']))}${asString(session.providers[i]['id']) == current ? ' [current]' : ''}${session.providers[i]['available'] == false ? ' [unavailable]' : ''}',
  ].join('\n');
}

String formatTuiModelList(TuiSessionController session) {
  if (session.allModels.isEmpty) return 'No models';
  final currentProvider = asString(session.threadState['provider']);
  final currentModel = asString(session.threadState['model']);
  return [
    'Models:',
    for (var i = 0; i < session.allModels.length; i++)
      '${i + 1}. ${asString(session.allModels[i]['label'], asString(session.allModels[i]['id']))}  ${asString(session.allModels[i]['provider_id'])}${asString(session.allModels[i]['id']) == currentModel && asString(session.allModels[i]['provider_id']) == currentProvider ? ' [current]' : ''}',
  ].join('\n');
}

String formatTuiThreadDetails(TuiSessionController session) {
  final thread = asMap(session.threadState['thread']);
  if (thread.isEmpty) return 'No thread is open';
  final linkedMr = asMap(thread['linked_mr']);
  final rows = [
    'Thread details:',
    'title: ${asString(thread['title'], 'Untitled')}',
    'id: ${asString(thread['id'])}',
    'provider: ${asString(session.threadState['provider'], asString(thread['provider_id']))}',
    'model: ${asString(session.threadState['model'], asString(thread['model']))}',
    'permission: ${asString(session.threadState['permission_mode'], asString(thread['permission_mode'], 'normal'))}',
    if (asString(thread['branch']).isNotEmpty)
      'branch: ${asString(thread['branch'])}',
    if (asString(thread['worktree_path']).isNotEmpty)
      'worktree: ${asString(thread['worktree_path'])}',
    'merge request: ${asString(linkedMr['web_url'], 'none')}',
  ];
  return rows.join('\n');
}
