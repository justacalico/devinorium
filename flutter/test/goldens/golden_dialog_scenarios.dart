part of 'golden_scenarios.dart';

List<GoldenScenario> buildGoldenDialogScenarios() {
  return [
    ...buildGoldenDialogCoreScenarios(),
    ...buildGoldenProjectDialogScenarios(),
    ...buildGoldenReviewDialogScenarios(),
  ];
}
