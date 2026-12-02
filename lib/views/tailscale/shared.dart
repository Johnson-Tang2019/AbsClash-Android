import 'package:fl_clash/common/context.dart';
import 'package:fl_clash/common/dialog.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

Future<void> copyTailscaleText(BuildContext context, String value) async {
  await Clipboard.setData(ClipboardData(text: value));
  if (context.mounted) {
    dialogs.showBanner(
      context.appLocalizations.copySuccess,
      level: BannerLevel.success,
    );
  }
}

String tailscaleStateLabel(BuildContext context, String state) {
  final l10n = context.appLocalizations;
  return switch (state) {
    'Running' => l10n.connected,
    'NeedsLogin' => l10n.tailscaleLogin,
    'NeedsMachineAuth' => l10n.tailscaleWaitingApproval,
    'Starting' || 'NoState' => l10n.tailscaleConnecting,
    'Stopped' || 'Idle' => l10n.disconnected,
    'Absent' => l10n.tailscaleUnavailable,
    _ => l10n.unknown,
  };
}

class TailscaleNotice extends StatelessWidget {
  final String message;
  final bool error;
  final VoidCallback? onRetry;

  const TailscaleNotice({
    super.key,
    required this.message,
    this.error = false,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colorScheme;
    return Card(
      isError: error,
      radius: AppCorner.xl,
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          GlyphIcon(
            error ? AppGlyphs.error : AppGlyphs.info,
            size: 20,
            color: error ? colors.onErrorContainer : colors.onSurfaceVariant,
          ),
          Expanded(
            child: Text(
              message,
              style: AppTextStyle.footnote
                  .of(context)
                  .copyWith(
                    color: error
                        ? colors.onErrorContainer
                        : colors.onSurfaceVariant,
                  ),
            ),
          ),
          if (onRetry != null)
            IconButton(
              onPressed: onRetry,
              tooltip: context.appLocalizations.retry,
              icon: const GlyphIcon(AppGlyphs.refresh, size: 20),
            ),
        ],
      ),
    );
  }
}

class TailscaleAddresses extends StatelessWidget {
  final List<String> addresses;

  const TailscaleAddresses({super.key, required this.addresses});

  @override
  Widget build(BuildContext context) {
    if (addresses.isEmpty) {
      return Text(
        context.appLocalizations.tailscaleNoAddress,
        style: AppTextStyle.footnote
            .of(context)
            .copyWith(color: context.colorScheme.onSurfaceVariant),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final address in addresses)
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: Text(
                  address,
                  style: AppTextStyle.subheadline.of(context),
                  softWrap: true,
                ),
              ),
              IconButton(
                onPressed: () => copyTailscaleText(context, address),
                tooltip: '${context.appLocalizations.copy} $address',
                icon: const GlyphIcon(AppGlyphs.copy, size: 18),
              ),
            ],
          ),
      ],
    );
  }
}
