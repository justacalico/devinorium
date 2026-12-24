part of '../thread_page.dart';

/// The floating plan overlay at the top of the chat.
class _PlanOverlay extends StatelessWidget {
  const _PlanOverlay();

  @override
  Widget build(BuildContext context) {
    final threadStore = context.read<ThreadStore?>();
    return Selector<AppState, _PlanOverlayModel>(
      selector: (_, state) => _PlanOverlayModel(
        plan: threadStore == null ? state.activePlan : threadStore.plan,
        expanded: threadStore == null
            ? state.planOverlayExpanded
            : state.planOverlayExpandedFor(threadStore.threadId),
        dismissed: threadStore == null
            ? state.planOverlayDismissed
            : state.planOverlayDismissedFor(threadStore.threadId),
      ),
      builder: (context, model, _) => PlanOverlay(
        plan: model.plan,
        expanded: model.expanded,
        dismissed: model.dismissed,
        onToggleExpand: () {
          final store = threadStore;
          context.read<AppState>().togglePlanOverlayExpanded(
            threadId: store?.threadId,
          );
        },
        onDismiss: () {
          final store = threadStore;
          context.read<AppState>().dismissPlanOverlay(
            threadId: store?.threadId,
          );
        },
      ),
    );
  }
}
