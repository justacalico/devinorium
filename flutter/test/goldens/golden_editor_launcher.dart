part of 'golden_fixture.dart';

class GoldenEditorLauncher implements EditorLauncher {
  @override
  bool get isSupported => true;

  @override
  Future<List<EditorApp>> detectEditors() async => const [
    EditorApp(id: 'cursor', label: 'Cursor'),
    EditorApp(id: 'vscode', label: 'VS Code'),
    EditorApp(id: 'zed', label: 'Zed'),
    EditorApp(id: 'file-manager', label: 'File Manager', isFileManager: true),
  ];

  @override
  Future<bool> open(String path, String editorId) async => true;
}
