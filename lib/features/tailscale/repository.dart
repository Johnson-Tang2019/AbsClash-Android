import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

final tailscaleRepositoryProvider = Provider<TailscaleRepository>(
  (_) => TailscaleRepository(),
);

class TailscaleRepository {
  static const _key = 'tailscaleNetworksV1';

  Future<TailscaleSettings> load() async {
    final store = await SharedPreferences.getInstance();
    final value = store.getString(_key);
    if (value == null) return const TailscaleSettings();
    return TailscaleSettings.fromJson(
      jsonDecode(value) as Map<String, dynamic>,
    );
  }

  Future<void> save(TailscaleSettings settings) async {
    final store = await SharedPreferences.getInstance();
    if (!await store.setString(_key, jsonEncode(settings.toJson()))) {
      throw StateError('Could not save Tailscale settings');
    }
  }
}
