import 'package:fl_clash/common/context.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/widgets.dart';

import 'shared.dart';

class TailscaleLoginPanel extends StatelessWidget {
  final String state;
  final bool waitingForLogin;
  final bool hasAuthUrl;
  final bool hasNetwork;
  final bool busy;
  final bool enabled;
  final VoidCallback onLogin;
  final VoidCallback onSettings;
  final VoidCallback onCopyLogin;

  const TailscaleLoginPanel({
    super.key,
    required this.state,
    required this.waitingForLogin,
    required this.hasAuthUrl,
    required this.hasNetwork,
    required this.busy,
    required this.enabled,
    required this.onLogin,
    required this.onSettings,
    required this.onCopyLogin,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.appLocalizations;
    final colors = context.colorScheme;
    final waitingForApproval = state == 'NeedsMachineAuth';
    final pending = waitingForLogin || hasAuthUrl;
    final heading = waitingForApproval
        ? l10n.tailscaleWaitingApproval
        : pending
        ? l10n.tailscaleWaitingLogin
        : l10n.tailscale;
    final label = pending
        ? l10n.tailscaleContinueLogin
        : !enabled || state == 'Stopped'
        ? l10n.tailscaleConnect
        : l10n.tailscaleLogin;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              RepaintBoundary(
                child: EmptyIllustration(
                  type: NullStatusIllustration.tailscale,
                  dimension: EmptyIllustration.dimensionOf(context),
                ),
              ),
              const SizedBox(height: 28),
              Text(
                heading,
                textAlign: TextAlign.center,
                style: AppTextStyle.title2.of(context, emphasized: true),
              ),
              const SizedBox(height: 12),
              Text(
                pending
                    ? l10n.tailscaleWaitingLoginDescription
                    : l10n.tailscaleIntro,
                textAlign: TextAlign.center,
                style: AppTextStyle.body
                    .of(context)
                    .copyWith(color: colors.onSurfaceVariant),
              ),
              const SizedBox(height: 28),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilledButton(
                    key: const ValueKey('tailscale-login'),
                    style: ButtonStyle.from(minimumSize: const Size(112, 48)),
                    onPressed: busy || waitingForApproval ? null : onLogin,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 8,
                      children: [
                        if (busy)
                          const RepaintBoundary(
                            child: ActivityIndicator(size: 18),
                          ),
                        Text(label),
                      ],
                    ),
                  ),
                  FilledButton(
                    style: ButtonStyle.from(
                      minimumSize: const Size(112, 48),
                      backgroundColor: context.raisedSurfaceLevel.colorOf(
                        colors,
                      ),
                      foregroundColor: colors.onSurface,
                    ),
                    onPressed: busy ? null : onSettings,
                    child: Text(
                      hasNetwork
                          ? l10n.tailscaleAddNetwork
                          : l10n.tailscaleConnectionSettings,
                    ),
                  ),
                ],
              ),
              if (hasAuthUrl) ...[
                const SizedBox(height: 12),
                TextButton.icon(
                  onPressed: onCopyLogin,
                  icon: const GlyphIcon(AppGlyphs.copy, size: 18),
                  label: Text(l10n.tailscaleCopyLogin),
                ),
              ],
              if (state.isNotEmpty &&
                  !pending &&
                  !waitingForApproval &&
                  state != 'Idle' &&
                  state != 'NeedsLogin') ...[
                const SizedBox(height: 18),
                Text(
                  tailscaleStateLabel(context, state),
                  style: AppTextStyle.footnote
                      .of(context)
                      .copyWith(color: colors.onSurfaceVariant),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
