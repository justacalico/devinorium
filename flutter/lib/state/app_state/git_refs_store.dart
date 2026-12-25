part of 'package:devinorium_frontend/state/app_state.dart';

const int maxGitReferences = 8;

mixin GitRefsStore on AppStateBase {
  @override
  List<GitReference> _gitReferences = [];
  @override
  List<GitReference> get gitReferences =>
      _activeStore?.gitReferences ?? _gitReferences;

  @override
  void addGitReference(GitReference ref, {ThreadStore? threadStore}) {
    if (ref.iid <= 0 || ref.title.isEmpty) return;
    final store = threadStore ?? _activeStore;
    final current = store?.gitReferences ?? _gitReferences;
    if (current.any((r) => r.key == ref.key) ||
        current.length >= maxGitReferences) {
      return;
    }
    final next = [...current, ref];
    if (store != null) {
      store.gitReferences = next;
    } else {
      _gitReferences = next;
    }
    notifyListeners();
  }

  @override
  void removeGitReference(int index, {ThreadStore? threadStore}) {
    final store = threadStore ?? _activeStore;
    if (store != null) {
      store.gitReferences = [...store.gitReferences]..removeAt(index);
    } else {
      _gitReferences = [..._gitReferences]..removeAt(index);
    }
    notifyListeners();
  }

  @override
  void clearGitReferences({ThreadStore? threadStore}) {
    final store = threadStore ?? _activeStore;
    if (store != null) {
      store.gitReferences = [];
    } else {
      _gitReferences = [];
    }
    notifyListeners();
  }
}
