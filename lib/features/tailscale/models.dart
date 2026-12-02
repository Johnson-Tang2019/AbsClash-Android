import 'dart:io';
import 'dart:math';

const defaultTailscaleControlUrl = 'https://controlplane.tailscale.com';

final _hostname = RegExp(r'^[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$');
final _unsafeName = RegExp(r'[,\x00-\x1f\x7f]');
const _reserved = {
  'DIRECT',
  'REJECT',
  'REJECT-DROP',
  'PASS',
  'COMPATIBLE',
  'GLOBAL',
};

bool isTailscaleDnsName(String value) =>
    value.length <= 253 &&
    value.contains('.') &&
    value.split('.').every(_hostname.hasMatch);

String textValue(Object? value) => value is String ? value : '';

List<String> textList(Object? value) => value is List
    ? value.whereType<String>().toList(growable: false)
    : const [];

List<Map<String, dynamic>> _maps(Object? value) =>
    value is List ? value.whereType<Map<String, dynamic>>().toList() : const [];

class TailscaleNetwork {
  const TailscaleNetwork({
    this.id = '',
    required this.name,
    this.hostname = '',
    this.controlUrl = defaultTailscaleControlUrl,
    this.enabled = true,
    this.managed = false,
  });

  factory TailscaleNetwork.create(String name, String host, String control) {
    final random = Random.secure();
    return TailscaleNetwork.fromJson({
      'id': List.generate(
        16,
        (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join(),
      'name': name.trim(),
      'hostname': host.trim(),
      'controlUrl': control.trim(),
      'enabled': true,
    });
  }

  factory TailscaleNetwork.fromJson(Map<String, dynamic> json) {
    final id = textValue(json['id']);
    final name = textValue(json['name']);
    final host = textValue(json['hostname']);
    final control = textValue(json['controlUrl']);
    final url = Uri.tryParse(control);
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(id) ||
        name.isEmpty ||
        _unsafeName.hasMatch(name) ||
        _reserved.contains(name.toUpperCase()) ||
        !_hostname.hasMatch(host) ||
        url == null ||
        url.scheme != 'https' ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty ||
        url.hasQuery ||
        url.hasFragment) {
      throw const FormatException('Invalid Tailscale network settings');
    }
    return TailscaleNetwork(
      id: id,
      name: name,
      hostname: host,
      controlUrl: control,
      enabled: json['enabled'] == true,
      managed: true,
    );
  }

  final String id;
  final String name;
  final String hostname;
  final String controlUrl;
  final bool enabled;
  final bool managed;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'hostname': hostname,
    'controlUrl': controlUrl,
    'enabled': enabled,
  };

  TailscaleNetwork withEnabled(bool enabled) =>
      TailscaleNetwork.fromJson({...toJson(), 'enabled': enabled});

  Map<String, dynamic> get definition => {
    'name': name,
    'type': 'tailscale',
    'hostname': hostname,
    'control-url': controlUrl,
    'state-dir': 'tailscale-networks/$id',
    'udp': true,
  };
}

class TailscaleRouteSet {
  const TailscaleRouteSet({
    required this.profileId,
    required this.name,
    this.addresses = const [],
    this.hosts = const {},
  });

  factory TailscaleRouteSet.fromJson(Map<String, dynamic> json) =>
      TailscaleRouteSet(
        profileId: json['profileId'] as int,
        name: json['name'] as String,
        addresses: textList(json['addresses']),
        hosts: {
          for (final entry in (json['hosts'] as Map).entries)
            entry.key as String: textList(entry.value),
        },
      );

  factory TailscaleRouteSet.fromStatus(int profileId, TailscaleStatus status) {
    final addresses = <String>{};
    final hosts = <String, List<String>>{};
    for (final peer in status.peers) {
      final ips = {
        for (final value in peer.addresses)
          if (InternetAddress.tryParse(value) case final ip?) ip.address,
      }.toList()..sort();
      addresses.addAll(ips);
      final host = peer.name.toLowerCase().replaceFirst(RegExp(r'\.$'), '');
      if (ips.isNotEmpty && isTailscaleDnsName(host)) hosts[host] = ips;
    }
    final keys = hosts.keys.toList()..sort();
    return TailscaleRouteSet(
      profileId: profileId,
      name: status.name,
      addresses: addresses.toList()..sort(),
      hosts: {for (final key in keys) key: hosts[key]!},
    );
  }

  final int profileId;
  final String name;
  final List<String> addresses;
  final Map<String, List<String>> hosts;

  Map<String, dynamic> toJson() => {
    'profileId': profileId,
    'name': name,
    'addresses': addresses,
    'hosts': hosts,
  };
}

class TailscaleSettings {
  const TailscaleSettings({this.networks = const [], this.routes = const []});
  factory TailscaleSettings.fromJson(Map<String, dynamic> json) {
    if (json['version'] != 1) {
      throw const FormatException('Unsupported Tailscale settings');
    }
    return TailscaleSettings(
      networks: _maps(json['networks']).map(TailscaleNetwork.fromJson).toList(),
      routes: _maps(json['routes']).map(TailscaleRouteSet.fromJson).toList(),
    );
  }

  final List<TailscaleNetwork> networks;
  final List<TailscaleRouteSet> routes;

  bool appliesTo(int profileId) =>
      networks.any((network) => network.enabled) ||
      routes.any((route) => route.profileId == profileId);

  Map<String, dynamic> toJson() => {
    'version': 1,
    'networks': [for (final network in networks) network.toJson()],
    'routes': [for (final route in routes) route.toJson()],
  };
}

class TailscaleDevice {
  const TailscaleDevice({
    required this.id,
    this.name = '',
    this.hostName = '',
    this.os = '',
    this.addresses = const [],
    this.online = false,
    this.active = false,
    this.connectionType = 'unknown',
    this.endpoint = '',
    this.relay = '',
    this.peerRelay = '',
    this.exitNode = false,
    this.exitNodeOption = false,
  });
  factory TailscaleDevice.fromJson(Map<String, dynamic> json) =>
      TailscaleDevice(
        id: textValue(json['id']),
        name: textValue(json['name']),
        hostName: textValue(json['hostName']),
        os: textValue(json['os']),
        addresses: textList(json['addresses']),
        online: json['online'] == true,
        active: json['active'] == true,
        connectionType: textValue(json['connectionType']),
        endpoint: textValue(json['endpoint']),
        relay: textValue(json['relay']),
        peerRelay: textValue(json['peerRelay']),
        exitNode: json['exitNode'] == true,
        exitNodeOption: json['exitNodeOption'] == true,
      );

  final String id,
      name,
      hostName,
      os,
      connectionType,
      endpoint,
      relay,
      peerRelay;
  final List<String> addresses;
  final bool online, active, exitNode, exitNodeOption;
}

class TailscaleStatus {
  const TailscaleStatus({
    required this.name,
    required this.state,
    this.authUrl = '',
    this.tailnet = '',
    this.magicDnsSuffix = '',
    this.health = const [],
    this.self,
    this.peers = const [],
  });

  factory TailscaleStatus.fromJson(Map<String, dynamic> json) =>
      TailscaleStatus(
        name: textValue(json['name']),
        state: textValue(json['state']),
        authUrl: textValue(json['authUrl']),
        tailnet: textValue(json['tailnet']),
        magicDnsSuffix: textValue(json['magicDnsSuffix']),
        health: textList(json['health']),
        self: json['self'] is Map<String, dynamic>
            ? TailscaleDevice.fromJson(json['self'] as Map<String, dynamic>)
            : null,
        peers: _maps(json['peers']).map(TailscaleDevice.fromJson).toList(),
      );

  final String name, state, authUrl, tailnet, magicDnsSuffix;
  final List<String> health;
  final TailscaleDevice? self;
  final List<TailscaleDevice> peers;
}

class TailscalePingAttempt {
  const TailscalePingAttempt({
    required this.connectionType,
    this.latencyMs,
    this.endpoint = '',
    this.relay = '',
    this.peerRelay = '',
    this.error = '',
  });

  factory TailscalePingAttempt.fromJson(Map<String, dynamic> json) =>
      TailscalePingAttempt(
        connectionType: textValue(json['connectionType']),
        latencyMs: (json['latencyMs'] as num?)?.toDouble(),
        endpoint: textValue(json['endpoint']),
        relay: textValue(json['relay']),
        peerRelay: textValue(json['peerRelay']),
        error: textValue(json['error']),
      );

  final String connectionType, endpoint, relay, peerRelay, error;
  final double? latencyMs;
}

class TailscalePingResult extends TailscalePingAttempt {
  const TailscalePingResult({
    required this.ip,
    required this.reachable,
    required this.checkedAt,
    required super.connectionType,
    super.latencyMs,
    super.endpoint,
    super.relay,
    super.peerRelay,
    super.error,
    this.attempts = const [],
  });

  factory TailscalePingResult.fromJson(Map<String, dynamic> json) {
    final attempt = TailscalePingAttempt.fromJson(json);
    return TailscalePingResult(
      ip: textValue(json['ip']),
      reachable: json['reachable'] == true,
      checkedAt: DateTime.parse(json['checkedAt'] as String).toLocal(),
      connectionType: attempt.connectionType,
      latencyMs: attempt.latencyMs,
      endpoint: attempt.endpoint,
      relay: attempt.relay,
      peerRelay: attempt.peerRelay,
      error: attempt.error,
      attempts: _maps(
        json['attempts'],
      ).map(TailscalePingAttempt.fromJson).toList(),
    );
  }

  final String ip;
  final bool reachable;
  final DateTime checkedAt;
  final List<TailscalePingAttempt> attempts;
}
