part of 'golden_scenarios.dart';

List<GoldenScenario> buildGoldenReviewDialogScenarios() {
  return [
    GoldenScenario(
      id: 'dialog-merge-request',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        dialog: DialogKind.mergeRequest,
        mergeRequestUrl:
            'https://gitlab.com/HttpAnimations/devinorium/-/merge_requests/84',
      ),
    ),
    GoldenScenario(
      id: 'dialog-merge-request-confirm',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        dialog: DialogKind.mergeRequest,
        mergeRequestUrl:
            'https://gitlab.com/HttpAnimations/devinorium/-/merge_requests/84',
      ),
      arrange: (state, tester) async {
        await pumpGoldenPopup(tester);
        await tapGoldenFinder(tester, find.byIcon(Icons.merge).last);
      },
    ),
    GoldenScenario(
      id: 'dialog-merge-request-changes',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        dialog: DialogKind.mergeRequest,
        mergeRequestUrl:
            'https://gitlab.com/HttpAnimations/devinorium/-/merge_requests/84',
      ),
      arrange: (state, tester) async {
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.tap(
          find
              .descendant(
                of: find.byType(MergeRequestPanel),
                matching: find.byType(Tab),
              )
              .at(1),
        );
      },
    ),
    GoldenScenario(
      id: 'dialog-merge-request-change-expanded',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        dialog: DialogKind.mergeRequest,
        mergeRequestUrl:
            'https://gitlab.com/HttpAnimations/devinorium/-/merge_requests/84',
      ),
      arrange: (state, tester) async {
        await selectMergeRequestTab(tester, 1);
        final tile = find.ancestor(
          of: find.text('flutter/lib/views/thread_page.dart'),
          matching: find.byType(InkWell),
        );
        for (final element in tile.evaluate().toSet()) {
          (element.widget as InkWell).onTap?.call();
        }
      },
    ),
    GoldenScenario(
      id: 'dialog-merge-request-comments',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        dialog: DialogKind.mergeRequest,
        mergeRequestUrl:
            'https://gitlab.com/HttpAnimations/devinorium/-/merge_requests/84',
      ),
      arrange: (state, tester) async {
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.tap(
          find
              .descendant(
                of: find.byType(MergeRequestPanel),
                matching: find.byType(Tab),
              )
              .at(2),
        );
      },
    ),
    GoldenScenario(
      id: 'dialog-merge-request-pipelines',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        dialog: DialogKind.mergeRequest,
        mergeRequestUrl:
            'https://gitlab.com/HttpAnimations/devinorium/-/merge_requests/84',
      ),
      arrange: (state, tester) async {
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.tap(
          find
              .descendant(
                of: find.byType(MergeRequestPanel),
                matching: find.byType(Tab),
              )
              .at(3),
        );
      },
    ),
    GoldenScenario(
      id: 'dialog-merge-request-pipeline-jobs',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        dialog: DialogKind.mergeRequest,
        mergeRequestUrl:
            'https://gitlab.com/HttpAnimations/devinorium/-/merge_requests/84',
      ),
      arrange: (state, tester) async {
        await openGoldenPipelineJobs(tester);
      },
    ),
    GoldenScenario(
      id: 'dialog-merge-request-job-log',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        dialog: DialogKind.mergeRequest,
        mergeRequestUrl:
            'https://gitlab.com/HttpAnimations/devinorium/-/merge_requests/84',
      ),
      arrange: (state, tester) async {
        await openGoldenPipelineJobs(tester);
        await tester.tap(find.text('cargo test'));
      },
    ),
    GoldenScenario(
      id: 'dialog-merge-request-loading',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        dialog: DialogKind.mergeRequest,
        mergeRequestUrl:
            'https://gitlab.com/HttpAnimations/devinorium/-/merge_requests/86',
      ),
    ),
    GoldenScenario(
      id: 'dialog-merge-request-error',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        dialog: DialogKind.mergeRequest,
        mergeRequestUrl:
            'https://gitlab.com/HttpAnimations/devinorium/-/merge_requests/85',
      ),
    ),
    GoldenScenario(
      id: 'dialog-issue',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        dialog: DialogKind.issue,
        issueUrl: 'https://gitlab.com/HttpAnimations/devinorium/-/issues/31',
      ),
    ),
    GoldenScenario(
      id: 'dialog-issue-comments',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        dialog: DialogKind.issue,
        issueUrl: 'https://gitlab.com/HttpAnimations/devinorium/-/issues/31',
      ),
      arrange: (state, tester) async {
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.tap(
          find
              .descendant(
                of: find.byType(IssuePanel),
                matching: find.byType(Tab),
              )
              .at(1),
        );
      },
    ),
    GoldenScenario(
      id: 'dialog-issue-loading',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        dialog: DialogKind.issue,
        issueUrl: 'https://gitlab.com/HttpAnimations/devinorium/-/issues/86',
      ),
    ),
    GoldenScenario(
      id: 'dialog-issue-error',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        dialog: DialogKind.issue,
        issueUrl: 'https://gitlab.com/HttpAnimations/devinorium/-/issues/85',
      ),
    ),
    GoldenScenario(
      id: 'dialog-web-login',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        dialog: DialogKind.webLogin,
      ),
    ),
    GoldenScenario(
      id: 'dialog-totp-setup',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        await state.openTotpSetup('password-proof');
      },
    ),
  ];
}
