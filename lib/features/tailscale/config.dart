import 'dart:io';

import 'models.dart';

Map<String, dynamic> mergeTailscaleConfig({
  required Map<String, dynamic> config,
  required TailscaleSettings settings,
  required int profileId,
  required bool preserveExistingRules,
}) {
  final proxies = List<Object?>.of(config['proxies'] as List? ?? const []);
  final names = <String>{
    for (final item in proxies)
      if (item is Map && item['name'] is String) item['name'] as String,
    for (final item in config['proxy-groups'] as List? ?? const [])
      if (item is Map && item['name'] is String) item['name'] as String,
    'DIRECT',
    'REJECT',
    'REJECT-DROP',
    'PASS',
    'COMPATIBLE',
    'GLOBAL',
  };
  final tailscaleNames = <String>{
    for (final item in proxies)
      if (item is Map && item['type'] == 'tailscale' && item['name'] is String)
        item['name'] as String,
  };
  for (final network in settings.networks.where((item) => item.enabled)) {
    if (!names.add(network.name)) {
      throw FormatException(
        'Tailscale network name conflicts with an existing outbound: '
        '${network.name}',
      );
    }
    proxies.add(network.definition);
    tailscaleNames.add(network.name);
  }
  final hosts = Map<String, dynamic>.from(config['hosts'] as Map? ?? const {});
  final generatedRules = <String>{};
  final claimedAddresses = <String>{};
  final claimedDomains = <String>{};
  for (final route in settings.routes) {
    if (route.profileId != profileId || !tailscaleNames.contains(route.name)) {
      continue;
    }
    for (final value in route.addresses) {
      final address = InternetAddress.tryParse(value);
      if (address == null || !claimedAddresses.add(address.address)) continue;
      final ipv6 = address.type == InternetAddressType.IPv6;
      generatedRules.add(
        '${ipv6 ? 'IP-CIDR6' : 'IP-CIDR'},${address.address}'
        '/${ipv6 ? 128 : 32},${route.name},no-resolve',
      );
    }
    for (final entry in route.hosts.entries) {
      if (!isTailscaleDnsName(entry.key) || !claimedDomains.add(entry.key)) {
        continue;
      }
      final addresses = [
        for (final value in entry.value)
          if (InternetAddress.tryParse(value) case final address?)
            address.address,
      ];
      if (addresses.isEmpty || hosts.containsKey(entry.key)) continue;
      hosts[entry.key] = addresses;
      generatedRules.add('DOMAIN,${entry.key},${route.name}');
    }
  }
  final rules = List<String>.from(config['rules'] as List? ?? const []);
  final additions = generatedRules.where((rule) => !rules.contains(rule));
  final match = rules.indexWhere((rule) {
    final type = rule.split(',').first.trim().toUpperCase();
    return type == 'MATCH' || type == 'FINAL';
  });
  rules.insertAll(
    preserveExistingRules ? (match < 0 ? rules.length : match) : 0,
    additions,
  );
  return {...config, 'proxies': proxies, 'rules': rules, 'hosts': hosts};
}
