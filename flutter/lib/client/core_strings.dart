class CoreStrings {
  const CoreStrings();

  String get serverUrlNotConfigured => 'server URL not configured';
  String get authenticationTokenNotSet => 'authentication token not set';
  String get unexpectedResponseShape => 'unexpected response shape';
  String get expectedAList => 'expected a list';
  String get requestTimedOut => 'Request timed out';
  String get connectionFailed => 'connection failed';
  String get sseOnlySupportedOnWeb =>
      'SSE streaming is only supported on the web';
  String get noResponseBody => 'no response body';
  String get unexpectedStreamChunkType => 'Unexpected stream chunk type';
  String get failedToDecodePermissionRequest =>
      'Failed to decode permission request';
  String get failedToDecodeAskRequest => 'Failed to decode ask request';

  String httpErrorStatus(int statusCode) => 'HTTP $statusCode';
  String httpErrorWithText(int statusCode, String text) =>
      'HTTP $statusCode: $text';
}

CoreStrings coreStrings = const CoreStrings();
