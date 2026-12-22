import '../client/core_strings.dart';
import 'global_l10n.dart';

class LocalizedCoreStrings extends CoreStrings {
  const LocalizedCoreStrings();

  @override
  String get serverUrlNotConfigured => appL10n.serverUrlNotConfigured;
  @override
  String get authenticationTokenNotSet => appL10n.authenticationTokenNotSet;
  @override
  String get unexpectedResponseShape => appL10n.unexpectedResponseShape;
  @override
  String get expectedAList => appL10n.expectedAList;
  @override
  String get requestTimedOut => appL10n.requestTimedOut;
  @override
  String get connectionFailed => appL10n.connectionFailed;
  @override
  String get sseOnlySupportedOnWeb => appL10n.sseOnlySupportedOnWeb;
  @override
  String get noResponseBody => appL10n.noResponseBody;
  @override
  String get unexpectedStreamChunkType => appL10n.unexpectedStreamChunkType;
  @override
  String get failedToDecodePermissionRequest =>
      appL10n.failedToDecodePermissionRequest;
  @override
  String get failedToDecodeAskRequest => appL10n.failedToDecodeAskRequest;

  @override
  String httpErrorStatus(int statusCode) => appL10n.httpErrorStatus(statusCode);
  @override
  String httpErrorWithText(int statusCode, String text) =>
      appL10n.httpErrorWithText(statusCode, text);
}

void useLocalizedCoreStrings() {
  coreStrings = const LocalizedCoreStrings();
}
