import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'models.dart';
import 'repository.dart';

final tailscaleServiceProvider = Provider<TailscaleService>((ref) {
  return TailscaleService(
    ref.read(coreHandlerProvider),
    ref.read(tailscaleRepositoryProvider),
    () => ref.read(setupActionProvider.notifier).applyProfile(silence: true),
  );
});

class TailscaleService {
  const TailscaleService(this.core, this.repository, this.applyProfile);

  final CoreHandlerInterface core;
  final TailscaleRepository repository;
  final Future<bool> Function() applyProfile;

  Future<Set<String>> list() async => {
    for (final result in await core.listTailscaleNetworks())
      if (result['name'] case final String name) name,
  };

  Future<TailscaleStatus> status(String name) async =>
      TailscaleStatus.fromJson(await core.getTailscaleStatus(name));

  Future<TailscalePingResult> probe(String name, String ip) async =>
      TailscalePingResult.fromJson(await core.pingTailscale(name, ip));

  Future<void> applySettings(
    TailscaleSettings previous,
    TailscaleSettings updated, {
    Future<bool> Function()? verify,
  }) async {
    await repository.save(updated);
    try {
      if (!await applyProfile() || (verify != null && !await verify())) {
        throw StateError('The core did not apply the Tailscale configuration');
      }
    } catch (_) {
      await repository.save(previous);
      await applyProfile();
      rethrow;
    }
  }

  Future<bool> rulesPresent(TailscaleRouteSet route) async {
    if (route.addresses.isEmpty) return true;
    final rules = await core.getRuleEntries();
    final prefixes = {
      for (final rule in rules)
        if (rule['type'] == 'IPCIDR' && rule['target'] == route.name)
          rule['payload'],
    };
    return route.addresses.every((value) {
      final ip = InternetAddress.tryParse(value);
      return ip != null &&
          prefixes.contains(
            '${ip.address}/${ip.type == InternetAddressType.IPv6 ? 128 : 32}',
          );
    });
  }

  Future<void> syncRoutes(int profileId, TailscaleStatus status) async {
    final settings = await repository.load();
    final next = TailscaleRouteSet.fromStatus(profileId, status);
    final existing = settings.routes
        .where(
          (route) => route.profileId == profileId && route.name == status.name,
        )
        .firstOrNull;
    final hasAddresses = next.addresses.isNotEmpty;
    final changed = existing == null
        ? hasAddresses
        : jsonEncode(existing.toJson()) != jsonEncode(next.toJson());
    if (!changed && await rulesPresent(next)) return;
    await applySettings(
      settings,
      TailscaleSettings(
        networks: settings.networks,
        routes: [
          for (final route in settings.routes)
            if (route.profileId != profileId || route.name != status.name)
              route,
          if (hasAddresses) next,
        ],
      ),
      verify: () => rulesPresent(next),
    );
  }
}
