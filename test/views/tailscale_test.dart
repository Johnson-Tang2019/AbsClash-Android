import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/tailscale/tailscale.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/pages/home.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:fl_clash/views/navigation.dart';
import 'package:fl_clash/views/tailscale/device_card.dart';
import 'package:fl_clash/views/tailscale/tailscale.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';

const _previewDirectory = String.fromEnvironment('TAILSCALE_PREVIEW_DIR');
const _previewFont = String.fromEnvironment('TAILSCALE_PREVIEW_FONT');
const _loginUrl = 'https://login.example.com/a/fixture';
const _network = TailscaleNetwork(
  name: 'Tailscale',
  managed: true,
  hostname: 'absclash-demo',
);
const _self = TailscaleDevice(
  id: 'self',
  hostName: 'AbsClash · Demo',
  addresses: ['100.64.0.1'],
  online: true,
);
const _peers = [
  TailscaleDevice(
    id: 'laptop',
    hostName: 'Laptop · Demo',
    name: 'laptop.demo.test',
    os: 'Windows',
    addresses: ['100.64.0.2'],
    online: true,
    connectionType: 'direct',
  ),
  TailscaleDevice(
    id: 'nas',
    hostName: 'NAS · Demo',
    name: 'nas.demo.test',
    os: 'Linux',
    addresses: ['100.64.0.3'],
    online: true,
  ),
  TailscaleDevice(
    id: 'phone',
    hostName: 'Phone · Demo',
    os: 'Android',
    addresses: ['100.64.0.4'],
  ),
];

TailscaleViewState _connectedState({
  bool stale = false,
  List<TailscaleDevice> peers = _peers,
  Map<String, TailscaleProbeState> probes = const {},
}) => TailscaleViewState(
  networks: const [_network],
  selectedName: _network.name,
  status: TailscaleStatus(
    name: _network.name,
    state: 'Running',
    tailnet: 'Demo Tailnet',
    self: _self,
    peers: peers,
  ),
  statusStale: stale,
  probes: probes,
  routingStatus: 'applied',
);

class FakeTailscaleController extends TailscaleController {
  FakeTailscaleController(this.initial);

  final TailscaleViewState initial;
  final List<String> calls = [];
  Error? loginError;
  Error? probeError;
  Completer<TailscalePingResult>? pendingProbe;

  @override
  TailscaleViewState build() => initial;

  @override
  Future<void> initialize() async {
    calls.add('initialize');
  }

  @override
  Future<void> refresh() async {
    calls.add('refresh');
  }

  @override
  Future<void> createNetwork({
    required String name,
    required String hostname,
    String controlUrl = defaultTailscaleControlUrl,
  }) async {
    calls.add('create:$name');
    state = state.copyWith(
      networks: [
        TailscaleNetwork(
          name: name,
          hostname: hostname,
          controlUrl: controlUrl,
          managed: true,
        ),
      ],
      selectedName: name,
    );
  }

  @override
  Future<String?> login() async {
    calls.add('login');
    if (loginError case final error?) {
      state = state.copyWith(error: error.toString());
      throw error;
    }
    state = state.copyWith(
      status: TailscaleStatus(
        name: state.selectedName!,
        state: 'NeedsLogin',
        authUrl: _loginUrl,
      ),
    );
    return _loginUrl;
  }

  @override
  Future<void> probe(String ip) async {
    calls.add('probe:$ip');
    state = state.copyWith(
      probes: {...state.probes, ip: const TailscaleProbeState(busy: true)},
    );
    try {
      if (probeError case final error?) throw error;
      final result =
          await (pendingProbe?.future ??
              Future.value(
                TailscalePingResult(
                  ip: ip,
                  checkedAt: DateTime.utc(2026, 12, 2, 12),
                  reachable: true,
                  connectionType: 'direct',
                  latencyMs: 12,
                ),
              ));
      state = state.copyWith(
        probes: {
          ...state.probes,
          ip: TailscaleProbeState(result: result),
        },
      );
    } catch (error) {
      state = state.copyWith(
        probes: {
          ...state.probes,
          ip: TailscaleProbeState(error: error.toString()),
        },
      );
      rethrow;
    }
  }

  void publish(TailscaleViewState next) => state = next;
}

Future<ProviderContainer> pumpTailscalePreview(
  WidgetTester tester, {
  required FakeTailscaleController controller,
  Size size = const Size(390, 844),
  Brightness brightness = Brightness.light,
  bool showDemoLabel = false,
  GlobalKey? boundaryKey,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final items = [
    for (final item in navigation.getItems(hasProxies: true))
      item.copyWith(
        builder: item.label == PageLabel.tailscale
            ? item.builder
            : (_) => const SizedBox.shrink(),
      ),
  ];
  final container = ProviderContainer(
    overrides: [
      tailscaleControllerProvider.overrideWith(() => controller),
      suspendProvider.overrideWithValue(false),
      profilesProvider.overrideWithValue(const []),
      navigationItemsStateProvider.overrideWithValue(
        NavigationItemsState(value: items),
      ),
    ],
  );
  globalState.container = container;
  container.read(viewSizeProvider.notifier).value = size;
  container.read(currentPageLabelProvider.notifier).value = PageLabel.tailscale;
  final theme = ThemeData(
    colorScheme: seededColorScheme(
      seedColor: const Color(defaultPrimaryColor),
      brightness: brightness,
    ),
    fontFamily: _previewFont.isEmpty ? null : 'TailscalePreview',
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: TestApp(
        includeNavigatorKey: true,
        locale: showDemoLabel ? const Locale('zh') : const Locale('en'),
        theme: theme,
        darkTheme: theme,
        themeMode: brightness == Brightness.dark
            ? ThemeMode.dark
            : ThemeMode.light,
        homeBuilder: (child) => ViewScope(
          size: size,
          isMobile: size.width < 600,
          child: RepaintBoundary(
            key: boundaryKey,
            child: Stack(
              children: [
                child,
                if (showDemoLabel)
                  Positioned(
                    top: 72,
                    left: 20,
                    child: IgnorePointer(
                      child: Builder(
                        builder: (context) => Text(
                          '演示数据 · 非真实登录',
                          style: AppTextStyle.caption2.of(context),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        child: const HomePage(),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump(const Duration(seconds: 1));
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    container.dispose();
  });
  return container;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    final launch = launchTailscaleLogin;
    launchTailscaleLogin = (_) async => true;
    addTearDown(() => launchTailscaleLogin = launch);
  });

  setUpAll(() async {
    if (_previewFont.isEmpty) return;
    final loader = FontLoader('TailscalePreview');
    loader.addFont(File(_previewFont).readAsBytes().then(ByteData.sublistView));
    await loader.load();
  });

  testWidgets('login creates a network and opens its real authorization URL', (
    tester,
  ) async {
    final fake = FakeTailscaleController(const TailscaleViewState());
    final opened = <Uri>[];
    launchTailscaleLogin = (uri) async {
      opened.add(uri);
      return true;
    };
    await pumpTailscalePreview(tester, controller: fake);
    expect(find.text('Connected'), findsNothing);
    expect(find.text('Profiles'), findsOneWidget);
    expect(find.byType(NavigationDock), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('tailscale-login')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(
      fake.calls,
      containsAllInOrder(['initialize', 'create:Tailscale', 'login']),
    );
    expect(opened, [Uri.parse(_loginUrl)]);
    expect(find.text('Waiting for authorization'), findsOneWidget);
    expect(find.text('Copy login link'), findsOneWidget);
    expect(find.text('Connected'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('browser failure retains a copyable login link and retry', (
    tester,
  ) async {
    final fake = FakeTailscaleController(const TailscaleViewState());
    launchTailscaleLogin = (_) async => false;
    await pumpTailscalePreview(tester, controller: fake);
    await tester.tap(find.byKey(const ValueKey('tailscale-login')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.textContaining('Could not open the browser.'), findsOneWidget);
    expect(find.text('Copy login link'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('tailscale-login')))
          .onPressed,
      isNotNull,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('failed login releases the action and shows its failure', (
    tester,
  ) async {
    final fake = FakeTailscaleController(const TailscaleViewState())
      ..loginError = StateError('Login rejected');
    await pumpTailscalePreview(tester, controller: fake);
    await tester.tap(find.byKey(const ValueKey('tailscale-login')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.textContaining('Login rejected'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('tailscale-login')))
          .onPressed,
      isNotNull,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('online is separate from the active direct-connection result', (
    tester,
  ) async {
    final fake = FakeTailscaleController(_connectedState(peers: [_peers.first]))
      ..pendingProbe = Completer<TailscalePingResult>();
    await pumpTailscalePreview(tester, controller: fake);
    expect(find.text('Online'), findsOneWidget);
    expect(find.text('Direct'), findsNothing);
    expect(find.text('Not checked'), findsOneWidget);
    final button = find.byKey(const ValueKey('tailscale-probe-100.64.0.2'));
    await tester.ensureVisible(button);
    await tester.pump();
    await tester.tap(button);
    await tester.pump();
    expect(find.text('Checking…'), findsOneWidget);

    fake.pendingProbe!.complete(
      TailscalePingResult(
        ip: '100.64.0.2',
        checkedAt: DateTime.utc(2026, 12, 2, 12),
        reachable: true,
        connectionType: 'direct',
        latencyMs: 12,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Direct'), findsOneWidget);
    expect(find.text('12 ms'), findsOneWidget);
    expect(find.text('Checking…'), findsNothing);
    expect(fake.calls, contains('probe:100.64.0.2'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('each visible address can be checked independently', (
    tester,
  ) async {
    const ipv6 = 'fd7a:115c:a1e0::2';
    final state = _connectedState(
      peers: [
        const TailscaleDevice(
          id: 'dual-stack',
          name: 'Dual stack',
          addresses: ['100.64.0.2', ipv6],
        ),
      ],
    );
    final fake = FakeTailscaleController(state);
    await pumpTailscalePreview(tester, controller: fake);
    final button = find.byKey(const ValueKey('tailscale-probe-$ipv6'));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(fake.calls, contains('probe:$ipv6'));
    expect(fake.calls, isNot(contains('probe:100.64.0.2')));
    expect(tester.takeException(), isNull);
  });

  testWidgets('probe exception restores the per-device retry action', (
    tester,
  ) async {
    final fake = FakeTailscaleController(_connectedState(peers: [_peers.first]))
      ..probeError = StateError('Probe rejected');
    await pumpTailscalePreview(tester, controller: fake);
    final button = find.byKey(const ValueKey('tailscale-probe-100.64.0.2'));
    await tester.ensureVisible(button);
    await tester.pump();
    await tester.tap(button);
    await tester.pump();

    expect(find.textContaining('Probe rejected'), findsOneWidget);
    expect(tester.widget<TonalButton>(button).onPressed, isNotNull);
    expect(find.text('Checking…'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('stale state cannot present an old direct result as current', (
    tester,
  ) async {
    final result = TailscalePingResult(
      ip: '100.64.0.2',
      checkedAt: DateTime.utc(2026, 12, 2, 12),
      reachable: true,
      connectionType: 'direct',
    );
    final fake = FakeTailscaleController(
      _connectedState(
        peers: [_peers.first],
        stale: true,
        probes: {'100.64.0.2': TailscaleProbeState(result: result)},
      ),
    );
    await pumpTailscalePreview(tester, controller: fake);
    expect(find.textContaining('Last known status.'), findsOneWidget);
    expect(find.text('Direct'), findsNothing);
    final button = find.byKey(const ValueKey('tailscale-probe-100.64.0.2'));
    await tester.ensureVisible(button);
    await tester.pump();
    expect(tester.widget<TonalButton>(button).onPressed, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a long device list builds only the visible rows', (
    tester,
  ) async {
    final peers = List.generate(
      1000,
      (index) => TailscaleDevice(
        id: '$index',
        hostName: 'Demo device $index',
        addresses: ['100.64.${index ~/ 250}.${index % 250 + 1}'],
      ),
    );
    await pumpTailscalePreview(
      tester,
      controller: FakeTailscaleController(_connectedState(peers: peers)),
    );
    expect(find.byType(TailscaleDeviceCard).evaluate().length, lessThan(10));
    expect(tester.takeException(), isNull);
  });

  for (final brightness in Brightness.values) {
    testWidgets('the page fits a desktop in $brightness', (tester) async {
      await pumpTailscalePreview(
        tester,
        controller: FakeTailscaleController(_connectedState()),
        size: const Size(1024, 660),
        brightness: brightness,
      );
      expect(find.byType(TailscaleView), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  if (_previewDirectory.isNotEmpty) {
    for (final brightness in Brightness.values) {
      for (final connected in [false, true]) {
        testWidgets(
          'capture ${brightness.name} ${connected ? 'devices' : 'login'}',
          (tester) async {
            final boundaryKey = GlobalKey();
            final fake = FakeTailscaleController(
              connected
                  ? _connectedState(
                      probes: {
                        '100.64.0.2': TailscaleProbeState(
                          result: TailscalePingResult(
                            ip: '100.64.0.2',
                            checkedAt: DateTime.utc(2026, 12, 2, 12),
                            reachable: true,
                            connectionType: 'direct',
                            latencyMs: 12,
                          ),
                        ),
                        '100.64.0.3': TailscaleProbeState(
                          result: TailscalePingResult(
                            ip: '100.64.0.3',
                            checkedAt: DateTime.utc(2026, 12, 2, 12),
                            reachable: true,
                            connectionType: 'relay',
                            relay: 'fra',
                            latencyMs: 86,
                          ),
                        ),
                      },
                    )
                  : const TailscaleViewState(),
            );
            await pumpTailscalePreview(
              tester,
              controller: fake,
              brightness: brightness,
              showDemoLabel: true,
              boundaryKey: boundaryKey,
            );
            await tester.pump(const Duration(seconds: 1));
            final boundary =
                boundaryKey.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            await tester.runAsync(() async {
              final image = await boundary.toImage(pixelRatio: 2);
              final data = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              image.dispose();
              final directory = Directory(_previewDirectory);
              await directory.create(recursive: true);
              final name = connected ? 'devices' : 'login';
              await File(
                '${directory.path}/tailscale-$name-${brightness.name}.png',
              ).writeAsBytes(data!.buffer.asUint8List());
            });
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  }
}
