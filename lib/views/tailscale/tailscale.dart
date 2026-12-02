import 'dart:async';
import 'dart:math' as math;

import 'package:fl_clash/common/context.dart';
import 'package:fl_clash/common/dialog.dart';
import 'package:fl_clash/features/tailscale/tailscale.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import 'connection_form.dart';
import 'device_card.dart';
import 'login_panel.dart';
import 'shared.dart';
import 'status_card.dart';

@visibleForTesting
Future<bool> Function(Uri uri) launchTailscaleLogin = (uri) =>
    launchUrl(uri, mode: LaunchMode.externalApplication);

class TailscaleView extends ConsumerStatefulWidget {
  const TailscaleView({super.key});

  @override
  ConsumerState<TailscaleView> createState() => _TailscaleViewState();
}

class _TailscaleViewState extends ConsumerState<TailscaleView>
    with WidgetsBindingObserver, ActivePollingMixin<TailscaleView> {
  bool _initializing = true;
  bool _acting = false;
  bool _openingBrowser = false;
  String? _error;
  String? _pendingLoginNetwork;
  String? _openedAuthUrl;

  TailscaleController get _controller =>
      ref.read(tailscaleControllerProvider.notifier);

  @override
  Duration get pollInterval => const Duration(seconds: 3);

  @override
  bool get pollOnStart => false;

  @override
  void initState() {
    super.initState();
    ref.listenManual(tailscaleControllerProvider, (_, next) {
      if (_pendingLoginNetwork == null ||
          next.selectedName != _pendingLoginNetwork ||
          next.statusStale) {
        return;
      }
      if (next.status?.state == 'Running') {
        _pendingLoginNetwork = null;
      } else if (next.status?.state == 'NeedsLogin' &&
          next.status!.authUrl.isNotEmpty &&
          canPoll) {
        unawaited(_openLogin(next.status!.authUrl));
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_initialize());
    });
  }

  Future<void> _initialize() async {
    try {
      await _controller.initialize();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _initializing = false);
    }
  }

  @override
  Future<void> poll(PollGuard isCurrent) async {
    if (!isCurrent() ||
        _initializing ||
        _acting ||
        isRouteMoving(context) ||
        ref.read(tailscaleControllerProvider).busyAction != null) {
      return;
    }
    await _controller.refresh();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_acting || ref.read(tailscaleControllerProvider).busyAction != null) {
      return;
    }
    setState(() {
      _acting = true;
      _error = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  String _newNetworkName() {
    final names = {
      for (final network in ref.read(tailscaleControllerProvider).networks)
        network.name,
    };
    var name = 'Tailscale';
    var index = 2;
    while (names.contains(name)) {
      name = 'Tailscale ${index++}';
    }
    return name;
  }

  Future<void> _login() => _run(() async {
    if (ref.read(tailscaleControllerProvider).selectedName == null) {
      await _controller.createNetwork(
        name: _newNetworkName(),
        hostname: 'absclash',
      );
    }
    await _loginSelected();
  });

  Future<void> _loginSelected() async {
    var state = ref.read(tailscaleControllerProvider);
    if (state.selectedNetwork?.managed == true &&
        state.selectedNetwork?.enabled == false) {
      await _controller.setEnabled(true);
      state = ref.read(tailscaleControllerProvider);
    }
    _pendingLoginNetwork = state.selectedName;
    _openedAuthUrl = null;
    final authUrl = !state.statusStale ? state.status?.authUrl : null;
    if (authUrl != null &&
        authUrl.isNotEmpty &&
        state.status?.state == 'NeedsLogin') {
      await _openLogin(authUrl);
      return;
    }
    final loginUrl = await _controller.login();
    if (mounted &&
        loginUrl != null &&
        loginUrl.isNotEmpty &&
        !ref.read(tailscaleControllerProvider).statusStale) {
      await _openLogin(loginUrl);
    }
  }

  Future<void> _openLogin(String value) async {
    if (!mounted || _openingBrowser || _openedAuthUrl == value) return;
    final uri = Uri.tryParse(value);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      setState(() => _error = context.appLocalizations.tailscaleBrowserFailed);
      _pendingLoginNetwork = null;
      return;
    }
    _openingBrowser = true;
    _pendingLoginNetwork = null;
    try {
      final opened = await launchTailscaleLogin(uri);
      if (!mounted) return;
      if (opened) {
        _openedAuthUrl = value;
      } else {
        setState(
          () => _error = context.appLocalizations.tailscaleBrowserFailed,
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = context.appLocalizations.tailscaleBrowserFailed,
        );
      }
    } finally {
      _openingBrowser = false;
    }
  }

  Future<void> _connectionSettings() async {
    final details = await showFormSheet<TailscaleConnectionDetails>(
      context: context,
      builder: (_) => TailscaleConnectionForm(
        initialName: _newNetworkName(),
        existingNames: {
          for (final network in ref.read(tailscaleControllerProvider).networks)
            network.name,
        },
      ),
    );
    if (!mounted || details == null) return;
    await _run(() async {
      await _controller.createNetwork(
        name: details.name,
        hostname: details.hostname,
        controlUrl: details.controlUrl,
      );
      await _loginSelected();
    });
  }

  Future<void> _toggleNetwork(TailscaleNetwork network) async {
    _pendingLoginNetwork = null;
    if (!network.enabled) {
      await _login();
      return;
    }
    await _run(() async {
      await _controller.setEnabled(false);
      await _controller.refresh();
    });
  }

  Future<void> _logout() async {
    final l10n = context.appLocalizations;
    final confirmed = await dialogs.showMessage(
      title: l10n.tailscaleLogout,
      message: TextSpan(text: l10n.tailscaleLogoutConfirm),
      confirmText: l10n.tailscaleLogout,
      destructive: true,
    );
    if (!mounted || confirmed != true) return;
    _pendingLoginNetwork = null;
    await _run(() async {
      await _controller.logout();
      await _controller.refresh();
    });
  }

  Future<void> _removeNetwork(String name) async {
    final l10n = context.appLocalizations;
    final confirmed = await dialogs.showMessage(
      title: l10n.tailscaleRemoveNetwork,
      message: TextSpan(text: l10n.tailscaleRemoveNetworkConfirm),
      confirmText: l10n.tailscaleRemoveNetwork,
      destructive: true,
    );
    if (!mounted || confirmed != true) return;
    _pendingLoginNetwork = null;
    await _run(() => _controller.removeNetwork(name));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.appLocalizations;
    final (
      loading,
      error,
      networks,
      selectedName,
      status,
      statusStale,
      busyAction,
      routingStatus,
      routingError,
    ) = ref.watch(
      tailscaleControllerProvider.select(
        (state) => (
          state.loading,
          state.error,
          state.networks,
          state.selectedName,
          state.status,
          state.statusStale,
          state.busyAction,
          state.routingStatus,
          state.routingError,
        ),
      ),
    );
    final network = networks
        .where((network) => network.name == selectedName)
        .firstOrNull;
    final busy = _acting || busyAction != null;
    final authUrl = statusStale ? '' : status?.authUrl ?? '';
    final signedIn =
        status?.self != null &&
        const {'Running', 'Stopped', 'Starting'}.contains(status?.state);
    final message = _error ?? error;
    final peers = status?.peers ?? const <TailscaleDevice>[];
    return Scaffold(
      title: l10n.tailscale,
      iconActions: [
        IconButtonData(
          glyph: AppGlyphs.refresh,
          tooltip: l10n.update,
          isLoading: loading && !_initializing,
          onPressed: busy || loading ? null : () => _run(_controller.refresh),
        ),
        if (networks.isEmpty)
          IconButtonData(
            glyph: AppGlyphs.settings,
            tooltip: l10n.tailscaleConnectionSettings,
            onPressed: busy ? null : _connectionSettings,
          ),
      ],
      menuItems: networks.isEmpty
          ? const []
          : [
              PopupMenuItem(
                glyph: AppGlyphs.add,
                label: l10n.tailscaleAddNetwork,
                onPressed: busy ? null : _connectionSettings,
              ),
              if (network != null && network.enabled && status != null)
                PopupMenuItem(
                  glyph: AppGlyphs.account,
                  label: l10n.tailscaleLogout,
                  danger: true,
                  onPressed: busy || statusStale ? null : _logout,
                ),
              if (network?.managed == true)
                PopupMenuItem(
                  glyph: AppGlyphs.delete,
                  label: l10n.tailscaleRemoveNetwork,
                  danger: true,
                  onPressed: busy ? null : () => _removeNetwork(network!.name),
                ),
            ],
      body: NullStatusSwitcher(
        isLoading: _initializing && status == null,
        child: WidthBuilder(
          builder: (context, width) {
            final inset = math.max(16.0, (width - 800) / 2);
            return ArrivalCacheExtentBuilder(
              builder: (cacheExtent) => CustomScrollView(
                key: const PageStorageKey('tailscale-scroll'),
                scrollCacheExtent: cacheExtent,
                slivers: [
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      inset,
                      context.contentTopPadding,
                      inset,
                      0,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        spacing: 12,
                        children: [
                          if (networks.length > 1 && selectedName != null)
                            AbsorbPointer(
                              absorbing: busy,
                              child: Card(
                                radius: AppCorner.xl,
                                padding: EdgeInsets.zero,
                                child: ListItem<String>.options(
                                  leading: const GlyphIcon(AppGlyphs.tailscale),
                                  title: Text(l10n.network),
                                  options: [
                                    for (final item in networks) item.name,
                                  ],
                                  value: selectedName,
                                  textBuilder: (value) => value,
                                  onChanged: (value) {
                                    _pendingLoginNetwork = null;
                                    unawaited(
                                      _run(
                                        () => _controller.selectNetwork(value),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ),
                          if (message != null)
                            TailscaleNotice(
                              message: message,
                              error: true,
                              onRetry: busy
                                  ? null
                                  : () => _run(_controller.refresh),
                            ),
                          if (statusStale)
                            TailscaleNotice(message: l10n.tailscaleLastStatus),
                        ],
                      ),
                    ),
                  ),
                  if (!signedIn)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          inset,
                          0,
                          inset,
                          24 + context.bottomInset,
                        ),
                        child: TailscaleLoginPanel(
                          state: network?.enabled == false
                              ? 'Stopped'
                              : status?.state ?? '',
                          waitingForLogin: _pendingLoginNetwork != null,
                          hasAuthUrl: authUrl.isNotEmpty,
                          hasNetwork: network != null,
                          busy: busy,
                          enabled: network?.enabled ?? true,
                          onLogin: _login,
                          onSettings: _connectionSettings,
                          onCopyLogin: () =>
                              copyTailscaleText(context, authUrl),
                        ),
                      ),
                    )
                  else ...[
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(inset, 12, inset, 0),
                      sliver: SliverToBoxAdapter(
                        child: TailscaleStatusCard(
                          status: status!,
                          network: network,
                          stale: statusStale,
                          busy: busy,
                          routingStatus: routingStatus,
                          onToggle: () {
                            if (network != null) {
                              unawaited(_toggleNetwork(network));
                            }
                          },
                        ),
                      ),
                    ),
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(inset, 20, inset, 12),
                      sliver: SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 8,
                          children: [
                            Text(
                              l10n.tailscaleDevices,
                              style: AppTextStyle.title3.of(
                                context,
                                emphasized: true,
                              ),
                            ),
                            Text(
                              l10n.tailscaleConnectivityNote,
                              style: AppTextStyle.footnote
                                  .of(context)
                                  .copyWith(
                                    color: context.colorScheme.onSurfaceVariant,
                                  ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    SliverPadding(
                      padding: EdgeInsets.symmetric(horizontal: inset),
                      sliver: peers.isEmpty
                          ? SliverToBoxAdapter(
                              child: TailscaleNotice(
                                message: l10n.tailscaleNoDevices,
                              ),
                            )
                          : SliverPrismList(
                              itemCount: peers.length,
                              estimatedItemExtent: 260,
                              gap: 12,
                              itemBuilder: (_, index) => TailscaleDeviceCard(
                                key: ValueKey(peers[index].id),
                                device: peers[index],
                                canProbe:
                                    !busy &&
                                    !statusStale &&
                                    status.state == 'Running',
                                statusStale: statusStale,
                              ),
                            ),
                    ),
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        inset,
                        16,
                        inset,
                        24 + context.bottomInset,
                      ),
                      sliver: SliverToBoxAdapter(
                        child: Column(
                          spacing: 12,
                          children: [
                            if (routingError != null)
                              TailscaleNotice(
                                message: routingError,
                                error: true,
                              ),
                            if (status.health.isNotEmpty)
                              TailscaleNotice(
                                message:
                                    '${l10n.tailscaleServiceHealth}\n${status.health.join('\n')}',
                              ),
                            TailscaleNotice(
                              message: l10n.tailscaleNetworkScope,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
