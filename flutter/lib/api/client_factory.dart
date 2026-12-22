import '../servers/server_profile.dart';
import 'api_client.dart';
import 'platform_api_client_native.dart'
    if (dart.library.js_interop) 'platform_api_client_web.dart';
import 'preloader_client.dart';

/// Create the right API client for the current platform.
///
/// Web uses the same-origin cookie flow and ignores [profile]; native uses
/// bearer tokens from [ServerProfile]. A [PreloaderClient] wraps the platform
/// client so list responses are cached and in-flight GETs are coalesced.
BaseApiClient createApiClient([ServerProfile? profile]) {
  return PreloaderClient(createPlatformApiClient(profile));
}
