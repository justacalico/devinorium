import '../servers/server_profile.dart';
import 'api_client.dart';
import 'native_api_client.dart';

BaseApiClient createPlatformApiClient([ServerProfile? profile]) {
  if (profile != null) return NativeApiClient.fromProfile(profile);
  return NativeApiClient();
}
