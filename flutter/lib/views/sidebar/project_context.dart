part of '../sidebar.dart';

class _ProjectContext extends StatelessWidget {
  final Project project;

  const _ProjectContext({required this.project});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final detail = project.isRepo && project.gitBranch.isNotEmpty
        ? project.gitBranch
        : project.path;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
      child: Tooltip(
        message: project.path,
        child: Container(
          key: const Key('sidebar_project_context'),
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainer,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: _projectColor(project.name),
                  borderRadius: BorderRadius.circular(8),
                ),
                alignment: Alignment.center,
                child: _ProjectIcon(project: project),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      project.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
