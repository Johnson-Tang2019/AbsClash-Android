import 'package:fl_clash/common/context.dart';
import 'package:fl_clash/features/tailscale/tailscale.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/widgets.dart';

import 'shared.dart';

class TailscaleStatusCard extends StatelessWidget {
  final TailscaleStatus status;
  final TailscaleNetwork? network;
  final bool stale;
  final bool busy;
  final String routingStatus;
  final VoidCallback onToggle;

  const TailscaleStatusCard({
    super.key,
    required this.status,
    required this.network,
    required this.stale,
    required this.busy,
    required this.routingStatus,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.appLocalizations;
    final colors = context.colorScheme;
    final self = status.self;
    final connected = !stale && status.state == 'Running';
    final hostName = self == null
        ? status.name
        : self.hostName.isNotEmpty
        ? self.hostName
        : self.name;
    final routeLabel = switch (routingStatus) {
      'applied' => l10n.tailscaleRoutesApplied,
      'applying' => l10n.tailscaleRoutesApplying,
      'failed' => l10n.tailscaleRoutesFailed,
      _ => null,
    };
    return Card(
      radius: AppCorner.xl,
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 18,
        children: [
          Row(
            spacing: 16,
            children: [
              Builder(
                builder: (context) => DecoratedBox(
                  decoration: ShapeDecoration(
                    shape: AppShape.lg,
                    color: context.raisedSurfaceLevel.colorOf(colors),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: GlyphIcon(
                      AppGlyphs.tailscale,
                      size: 32,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    Text(
                      l10n.tailscaleThisDevice,
                      style: AppTextStyle.footnote
                          .of(context)
                          .copyWith(color: colors.onSurfaceVariant),
                    ),
                    Text(
                      hostName,
                      style: AppTextStyle.title3.of(context, emphasized: true),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TonalChip(
                label: stale
                    ? l10n.unknown
                    : tailscaleStateLabel(context, status.state),
                color: connected
                    ? colors.successContainer
                    : context.raisedSurfaceLevel.colorOf(colors),
                foregroundColor: connected
                    ? colors.onSuccessContainer
                    : colors.onSurfaceVariant,
              ),
              if (status.tailnet.isNotEmpty)
                Text(
                  status.tailnet,
                  style: AppTextStyle.subheadline
                      .of(context)
                      .copyWith(color: colors.onSurfaceVariant),
                ),
            ],
          ),
          TailscaleAddresses(addresses: self?.addresses ?? const []),
          if (routeLabel != null && !stale)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                GlyphIcon(
                  routingStatus == 'failed'
                      ? AppGlyphs.warning
                      : AppGlyphs.rules,
                  size: 18,
                  color: routingStatus == 'failed'
                      ? colors.warning
                      : colors.onSurfaceVariant,
                ),
                Expanded(
                  child: Text(
                    routeLabel,
                    style: AppTextStyle.footnote
                        .of(context)
                        .copyWith(
                          color: routingStatus == 'failed'
                              ? colors.warning
                              : colors.onSurfaceVariant,
                        ),
                  ),
                ),
              ],
            ),
          if (network?.managed == true)
            TonalButton(
              label: network!.enabled
                  ? l10n.tailscaleDisconnect
                  : l10n.tailscaleConnect,
              glyph: network!.enabled ? AppGlyphs.wifiOff : AppGlyphs.wifi,
              onPressed: busy ? null : onToggle,
            )
          else
            Text(
              l10n.tailscaleManagedByProfile,
              style: AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: colors.onSurfaceVariant),
            ),
        ],
      ),
    );
  }
}
