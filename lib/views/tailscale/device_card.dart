import 'dart:async';

import 'package:fl_clash/common/context.dart';
import 'package:fl_clash/common/datetime.dart';
import 'package:fl_clash/features/tailscale/tailscale.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'shared.dart';

class TailscaleDeviceCard extends StatelessWidget {
  final TailscaleDevice device;
  final bool canProbe;
  final bool statusStale;

  const TailscaleDeviceCard({
    super.key,
    required this.device,
    required this.canProbe,
    required this.statusStale,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.appLocalizations;
    final colors = context.colorScheme;
    final ip = device.addresses.firstOrNull;
    final hostName = device.hostName.isNotEmpty
        ? device.hostName
        : device.name.isNotEmpty
        ? device.name
        : ip ?? l10n.unknown;
    return Card(
      radius: AppCorner.xl,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              GlyphIcon(
                AppGlyphs.devices,
                size: 26,
                color: colors.onSurfaceVariant,
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    Text(hostName, style: AppTextStyle.headline.of(context)),
                    if (device.os.isNotEmpty)
                      Text(
                        device.os,
                        style: AppTextStyle.footnote
                            .of(context)
                            .copyWith(color: colors.onSurfaceVariant),
                      ),
                  ],
                ),
              ),
              TonalChip(
                label: statusStale
                    ? l10n.unknown
                    : device.online
                    ? l10n.tailscaleOnline
                    : l10n.tailscaleOffline,
                color: device.online && !statusStale
                    ? colors.successContainer
                    : context.raisedSurfaceLevel.colorOf(colors),
                foregroundColor: device.online && !statusStale
                    ? colors.onSuccessContainer
                    : colors.onSurfaceVariant,
              ),
            ],
          ),
          if (device.name.isNotEmpty && device.name != hostName)
            Text(
              device.name,
              style: AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: colors.onSurfaceVariant),
            ),
          if (device.addresses.isEmpty)
            const TailscaleAddresses(addresses: [])
          else
            for (final ip in device.addresses)
              _DeviceAddress(
                ip: ip,
                canProbe: canProbe,
                statusStale: statusStale,
              ),
        ],
      ),
    );
  }
}

class _DeviceAddress extends ConsumerWidget {
  const _DeviceAddress({
    required this.ip,
    required this.canProbe,
    required this.statusStale,
  });

  final String ip;
  final bool canProbe;
  final bool statusStale;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.appLocalizations;
    final colors = context.colorScheme;
    final probe = ref.watch(
      tailscaleControllerProvider.select((state) => state.probes[ip]),
    );
    final busy = probe?.busy == true;
    final stale = statusStale || probe?.stale == true;
    final result = probe?.result;
    final connectionType = result?.connectionType.toLowerCase();
    final (connectionLabel, connectionColor) = switch (connectionType) {
      _ when stale => (l10n.unknown, colors.onSurfaceVariant),
      _ when result == null => (
        l10n.tailscaleNotTested,
        colors.onSurfaceVariant,
      ),
      _ when !result.reachable => (l10n.tailscaleProbeFailed, colors.error),
      'direct' => (l10n.tailscaleDirect, colors.success),
      'relay' || 'derp' => (l10n.tailscaleRelay, colors.warning),
      'peer-relay' ||
      'peerrelay' ||
      'peer_relay' => (l10n.tailscalePeerRelay, colors.warning),
      _ => (l10n.unknown, colors.onSurfaceVariant),
    };
    final error =
        probe?.error ??
        (result?.error.isNotEmpty == true ? result!.error : null);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        TailscaleAddresses(addresses: [ip]),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          runSpacing: 12,
          spacing: 16,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                GlyphIcon(
                  connectionType == 'direct' && !stale
                      ? AppGlyphs.link
                      : AppGlyphs.connections,
                  size: 18,
                  color: connectionColor,
                ),
                Text(
                  connectionLabel,
                  style: AppTextStyle.subheadline
                      .of(context, emphasized: true)
                      .copyWith(color: connectionColor),
                ),
                if (result?.latencyMs != null && !stale && result!.reachable)
                  Text(
                    '${result.latencyMs!.toStringAsFixed(0)} ms',
                    style: AppTextStyle.footnote.of(context),
                  ),
              ],
            ),
            TonalButton(
              key: ValueKey('tailscale-probe-$ip'),
              size: TonalButtonSize.compact,
              glyph: busy ? null : AppGlyphs.speed,
              label: busy
                  ? l10n.tailscaleDetecting
                  : l10n.tailscaleDetectConnection,
              onPressed: !canProbe || busy
                  ? null
                  : () => unawaited(_probe(ref, ip)),
            ),
          ],
        ),
        if (busy) const RepaintBoundary(child: ActivityIndicator(size: 18)),
        if (result != null) ...[
          if (!stale && result.relay.isNotEmpty)
            Text(
              l10n.tailscaleRelayRegion(result.relay),
              style: AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: colors.onSurfaceVariant),
            ),
          Text(
            l10n.tailscaleLastChecked(result.checkedAt.showTime),
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(color: colors.onSurfaceVariant),
          ),
          if (stale)
            Text(
              l10n.tailscaleProbeStale,
              style: AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: colors.onSurfaceVariant),
            ),
        ],
        if (error != null)
          Text(
            error,
            style: AppTextStyle.footnote
                .of(context)
                .copyWith(color: colors.error),
          ),
      ],
    );
  }

  Future<void> _probe(WidgetRef ref, String ip) async {
    try {
      await ref.read(tailscaleControllerProvider.notifier).probe(ip);
    } catch (_) {
      // The controller keeps this device's failure beside its result.
    }
  }
}
