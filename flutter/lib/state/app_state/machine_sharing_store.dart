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
    return multiServerState.activeApi ?? api;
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
      final sharing = await service.setMachineSharing(enabled);
      _machineSharing = sharing;
      final hub = multiServerState.activeApi;
      final hubProfile = multiServerState.activeProfile;
      if (enabled &&
          sharing.running &&
          sharing.pairingCode.isNotEmpty &&
          hub != null &&
          !identical(service, hub) &&
          hubProfile != null &&
          hubProfile.id != MultiServerState.localProfileId &&
          !_federationNodes.any((node) => node.id == sharing.nodeId)) {
        await hub.pairFederationNode(
          url: sharing.url,
          code: sharing.pairingCode,
          hubUrl: hubProfile.baseUrl,
        );
        await refreshFederationNodes();
      }
      return null;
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
  Future<String?> issueMachinePairingCode() async {
    final service = _machineSharingApi;
    if (service == null) return 'Machine sharing is unavailable';
    try {
      _machineSharing = await service.issueMachinePairingCode();
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (e) {
      return '$e';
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
