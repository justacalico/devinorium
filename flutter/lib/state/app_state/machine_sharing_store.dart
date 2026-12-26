part of 'package:devinorium_frontend/state/app_state.dart';

mixin MachineSharingStore on AppStateBase {
  @override
  MachineSharingStatus? _machineSharing;
  @override
  MachineSharingStartupStatus _machineSharingStartup =
      const MachineSharingStartupStatus();
  @override
  bool _machineSharingBusy = false;

  ApiService? get _machineSharingApi {
    final local = multiServerState.apiById(MultiServerState.localProfileId);
    if (local != null) return local;
    final active = multiServerState.activeProfile;
    if (active?.isLocal == true) return multiServerState.activeApi;
    return null;
  }

  @override
  MachineSharingStatus? get machineSharing => _machineSharing;
  @override
  MachineSharingStartupStatus get machineSharingStartup =>
      _machineSharingStartup;
  @override
  bool get machineSharingAvailable => _machineSharingApi != null;
  @override
  bool get machineSharingBusy => _machineSharingBusy;

  @override
  Future<void> refreshMachineSharing() async {
    final service = _machineSharingApi;
    if (service == null || _user?.isOwner != true) return;
    try {
      final results = await Future.wait<Object?>([
        service.machineSharing(),
        service.machineSharingStartup(),
      ]);
      _machineSharing = results[0] as MachineSharingStatus;
      _machineSharingStartup = results[1] as MachineSharingStartupStatus;
      notifyListeners();
    } on ApiException catch (e) {
      if (e.statusCode == 401) _checkAuthFailure(e);
    } catch (_) {}
  }

  @override
  Future<String?> setMachineSharingEnabled(bool enabled) async {
    final service = _machineSharingApi;
    if (service == null || _machineSharingBusy) {
      return 'Machine sharing is unavailable';
    }
    _machineSharingBusy = true;
    notifyListeners();
    try {
      final status = await service.setMachineSharing(enabled);
      _machineSharing = status;
      String? error;
      if (enabled &&
          status.url.isNotEmpty &&
          status.pairingCode.isNotEmpty &&
          _user?.isOwner == true) {
        await refreshFederationNodes();
        final alreadyPaired =
            status.nodeId.isNotEmpty &&
            federationNodes.any((node) => node.id == status.nodeId);
        final profile = multiServerState.activeProfile;
        try {
          if (!alreadyPaired) {
            await hubApi.pairFederationNode(
              url: status.url,
              code: status.pairingCode,
              hubUrl: profile?.baseUrl,
            );
            await refreshFederationNodes();
          }
          _machineSharing = await service.machineSharing();
        } on ApiException catch (e) {
          error = e.message;
        } catch (e) {
          error = '$e';
        }
      }
      return error;
    } on ApiException catch (e) {
      return e.message;
    } catch (e) {
      return '$e';
    } finally {
      _machineSharingBusy = false;
      notifyListeners();
    }
  }

  @override
  Future<String?> repairMachineSharing() async {
    final service = _machineSharingApi;
    if (service == null) return 'Machine sharing is unavailable';
    try {
      _machineSharing = await service.repairMachineSharing();
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (e) {
      return '$e';
    }
  }

  @override
  Future<String?> setMachineSharingStartup(bool enabled) async {
    final service = _machineSharingApi;
    if (service == null) return 'Startup recovery is unavailable';
    try {
      _machineSharingStartup = await service.setMachineSharingStartup(enabled);
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (e) {
      return '$e';
    }
  }
}
