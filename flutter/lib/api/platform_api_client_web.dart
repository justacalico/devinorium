import '../servers/server_profile.dart';
import 'api_client.dart';
import 'client_factory_web.dart';

BaseApiClient createPlatformApiClient([ServerProfile? profile]) {
  return ApiClient.withClient(createClient());
}
