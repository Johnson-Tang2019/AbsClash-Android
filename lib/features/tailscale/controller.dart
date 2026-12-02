import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'models.dart';
import 'repository.dart';
import 'service.dart';

final tailscaleControllerProvider =
    NotifierProvider<TailscaleController, TailscaleViewState>(
      TailscaleController.new,
    );

class TailscaleProbeState {
  const TailscaleProbeState({
    this.busy = false,
    this.error,
    this.result,
    this.stale = false,
  });

  final bool busy, stale;
  final String? error;
  final TailscalePingResult? result;
}

class TailscaleViewState {
  const TailscaleViewState({
    this.loading = false,
    this.error,
    this.networks = const [],
    this.selectedName,
    this.status,
    this.statusStale = false,
    this.updatedAt,
    this.busyAction,
    this.probes = const {},
    this.routingStatus = 'idle',
    this.routingError,
  });

  final bool loading, statusStale;
  final String? error, selectedName, busyAction, routingError;
  final String routingStatus;
  final List<TailscaleNetwork> networks;
  final TailscaleStatus? status;
  final DateTime? updatedAt;
  final Map<String, TailscaleProbeState> probes;

  TailscaleNetwork? get selectedNetwork =>
      networks.where((item) => item.name == selectedName).firstOrNull;

  TailscaleViewState copyWith({
    bool? loading,
    String? error,
    List<TailscaleNetwork>? networks,
    String? selectedName,
    TailscaleStatus? status,
    bool? statusStale,
    DateTime? updatedAt,
    String? busyAction,
    Map<String, TailscaleProbeState>? probes,
    String? routingStatus,
    String? routingError,
    bool clearSelection = false,
    bool clearStatus = false,
  }) => TailscaleViewState(
    loading: loading ?? this.loading,
    error: error,
    networks: networks ?? this.networks,
    selectedName: clearSelection ? null : selectedName ?? this.selectedName,
    status: clearStatus ? null : status ?? this.status,
    statusStale: statusStale ?? this.statusStale,
    updatedAt: clearStatus ? null : updatedAt ?? this.updatedAt,
    busyAction: busyAction,
    probes: probes ?? this.probes,
    routingStatus: routingStatus ?? this.routingStatus,
    routingError: routingError,
  );
}

class TailscaleController extends Notifier<TailscaleViewState> {
  static const _routeRetry = Duration(seconds: 15);

  int _generation = 0;
  bool _acting = false;
  Future<void>? _refreshing;
  DateTime? _lastRouteFailure;
  String? _checkedRoutes;

  TailscaleService get _service => ref.read(tailscaleServiceProvider);
  TailscaleRepository get _repository => ref.read(tailscaleRepositoryProvider);
  int? get _profile => ref.read(currentProfileProvider)?.id;
  bool get _ready =>
      _profile != null && ref.read(coreStatusProvider) == CoreStatus.connected;

  @override
  TailscaleViewState build() {
    ref.listen(
      currentProfileProvider.select((profile) => profile?.id),
      (_, _) => _invalidate(),
    );
    ref.listen(coreStatusProvider, (_, _) => _invalidate());
    ref.listen(
      routeTrackerProvider.select(
        (route) => (route.coreEpoch, route.routeVersion),
      ),
      (_, _) => _invalidate(),
    );
    ref.onDispose(() => _generation++);
    return const TailscaleViewState();
  }

  void _invalidate() {
    _generation++;
    _checkedRoutes = null;
    state = state.copyWith(
      statusStale: state.status != null,
      busyAction: state.busyAction,
      probes: {
        for (final entry in state.probes.entries)
          entry.key: TailscaleProbeState(
            result: entry.value.result,
            stale: true,
          ),
      },
      routingStatus: 'idle',
    );
  }

  Future<void> initialize() => refresh();

  Future<void> refresh() {
    if (_acting) return Future<void>.value();
    return _refreshing ??= _refresh().whenComplete(() => _refreshing = null);
  }

  Future<void> _refresh() async {
    final generation = _generation;
    try {
      final settings = await _repository.load();
      if (!_ready) {
        state = state.copyWith(
          networks: settings.networks,
          statusStale: true,
          routingStatus: 'idle',
        );
        return;
      }
      final running = await _service.list();
      if (generation != _generation) return;
      final managed = settings.networks.map((item) => item.name).toSet();
      final networks = [
        ...settings.networks,
        for (final name in running)
          if (!managed.contains(name)) TailscaleNetwork(name: name),
      ];
      final preferred = state.selectedName;
      final network =
          networks.where((item) => item.name == preferred).firstOrNull ??
          networks.firstOrNull;
      final name = network?.name;
      final status = name == null || !running.contains(name)
          ? null
          : await _service.status(name);
      if (generation != _generation) return;
      state = state.copyWith(
        networks: networks,
        selectedName: name,
        clearSelection: name == null,
        status: status,
        clearStatus: status == null,
        statusStale: false,
        updatedAt: DateTime.now(),
        probes: name == preferred ? null : const {},
      );
      final profile = _profile;
      if (status?.state == 'Running' && profile != null) {
        await _syncRoutes(profile, status!, generation);
      } else {
        _checkedRoutes = null;
        state = state.copyWith(routingStatus: 'idle');
      }
    } catch (error) {
      if (generation == _generation) {
        _invalidate();
        state = state.copyWith(error: error.toString());
      }
    }
  }

  Future<void> _syncRoutes(
    int profile,
    TailscaleStatus status,
    int generation,
  ) async {
    final route = TailscaleRouteSet.fromStatus(profile, status);
    final stamp = route.toJson().toString();
    if (_checkedRoutes == stamp) return;
    final failedAt = _lastRouteFailure;
    if (failedAt != null && DateTime.now().difference(failedAt) < _routeRetry) {
      state = state.copyWith(routingStatus: 'failed', routingError: 'Retrying');
      return;
    }
    final service = _service;
    state = state.copyWith(routingStatus: 'applying');
    try {
      await service.syncRoutes(profile, status);
      if (generation != _generation) return;
      _checkedRoutes = stamp;
      _lastRouteFailure = null;
      state = state.copyWith(routingStatus: 'applied');
    } catch (error) {
      _lastRouteFailure = DateTime.now();
      if (generation != _generation) return;
      state = state.copyWith(
        routingStatus: 'failed',
        routingError: error.toString(),
      );
    }
  }

  Future<void> selectNetwork(String name) async {
    if (_acting ||
        state.selectedName == name ||
        !state.networks.any((item) => item.name == name)) {
      return;
    }
    _generation++;
    _checkedRoutes = null;
    state = state.copyWith(
      selectedName: name,
      clearStatus: true,
      probes: const {},
    );
    await _refreshing;
    await refresh();
  }

  Future<T> _run<T>(String action, Future<T> Function() operation) async {
    if (_acting) throw StateError('A Tailscale operation is already running');
    _acting = true;
    try {
      await _refreshing;
      if (!_ready) {
        throw StateError('A connected core and an active profile are required');
      }
      state = state.copyWith(busyAction: action);
      return await operation();
    } finally {
      _acting = false;
      state = state.copyWith();
      await refresh();
    }
  }

  Future<void> createNetwork({
    required String name,
    required String hostname,
    String controlUrl = defaultTailscaleControlUrl,
  }) => _run('create', () async {
    final network = TailscaleNetwork.create(name, hostname, controlUrl);
    final settings = await _repository.load();
    final activeNames = (await _service.core.getProxies()).proxies.keys;
    if (activeNames.contains(network.name) ||
        settings.networks.any((item) => item.name == network.name)) {
      throw StateError('An outbound named ${network.name} already exists');
    }
    await _service.applySettings(
      settings,
      TailscaleSettings(
        networks: [...settings.networks, network],
        routes: settings.routes,
      ),
      verify: () async => (await _service.list()).contains(network.name),
    );
    state = state.copyWith(
      selectedName: network.name,
      clearStatus: true,
      probes: const {},
    );
  });

  Future<String?> login() => _run('login', () async {
    final name = state.selectedName;
    if (name == null) throw StateError('Select a Tailscale network first');
    final generation = _generation;
    await _service.core.loginTailscale(name);
    final status = await _service.status(name);
    if (generation != _generation || state.selectedName != name) return null;
    return status.state == 'NeedsLogin' && status.authUrl.isNotEmpty
        ? status.authUrl
        : null;
  });

  Future<void> logout() => _run('logout', () async {
    final name = state.selectedName;
    if (name == null) return;
    await _service.core.logoutTailscale(name);
    final settings = await _repository.load();
    final routes = settings.routes.where((item) => item.name != name).toList();
    if (routes.length != settings.routes.length) {
      await _service.applySettings(
        settings,
        TailscaleSettings(networks: settings.networks, routes: routes),
      );
    }
    _invalidate();
  });

  Future<void> setEnabled(bool enabled) => _run('toggle', () async {
    final network = state.selectedNetwork;
    if (network == null || !network.managed || network.enabled == enabled) {
      return;
    }
    await _changeNetwork(network.name, network.withEnabled(enabled));
  });

  Future<void> removeNetwork(String name) =>
      _run('remove', () => _changeNetwork(name, null));

  Future<void> _changeNetwork(
    String name,
    TailscaleNetwork? replacement,
  ) async {
    final settings = await _repository.load();
    if (!settings.networks.any((item) => item.name == name)) return;
    final enabled = replacement?.enabled == true;
    if (enabled &&
        (await _service.core.getProxies()).proxies.containsKey(name)) {
      throw StateError('An outbound named $name already exists');
    }
    await _service.applySettings(
      settings,
      TailscaleSettings(
        networks: [
          for (final item in settings.networks)
            if (item.name != name) item else ?replacement,
        ],
        routes: settings.routes
            .where((item) => enabled || item.name != name)
            .toList(),
      ),
      verify: () async => (await _service.list()).contains(name) == enabled,
    );
    _invalidate();
  }

  Future<void> probe(String ip) async {
    final name = state.selectedName;
    final status = state.status;
    if (_acting ||
        name == null ||
        state.statusStale ||
        status?.state != 'Running' ||
        state.probes[ip]?.busy == true ||
        !status!.peers.any((peer) => peer.addresses.contains(ip))) {
      return;
    }
    final generation = _generation;
    _setProbe(ip, const TailscaleProbeState(busy: true));
    try {
      final result = await _service.probe(name, ip);
      if (generation == _generation) {
        _setProbe(ip, TailscaleProbeState(result: result));
      }
    } catch (error) {
      if (generation == _generation) {
        _setProbe(ip, TailscaleProbeState(error: error.toString()));
      }
    }
  }

  void _setProbe(String ip, TailscaleProbeState probe) {
    state = state.copyWith(probes: {...state.probes, ip: probe});
  }
}
