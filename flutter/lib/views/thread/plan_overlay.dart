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
        expanded: state.planOverlayExpanded,
        dismissed: state.planOverlayDismissed,
      ),
      builder: (context, model, _) => PlanOverlay(
        plan: model.plan,
        expanded: model.expanded,
        dismissed: model.dismissed,
        onToggleExpand: () =>
            context.read<AppState>().togglePlanOverlayExpanded(),
        onDismiss: () => context.read<AppState>().dismissPlanOverlay(),
      ),
    );
  }
}
