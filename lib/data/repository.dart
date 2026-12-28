import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/claim.dart';
import '../domain/record.dart';

/// Shop details and the defaults a new claim starts from. Each claim keeps
/// its own copy when it is recorded, so changing these never alters an old
/// claim.
class Settings {
  const Settings({this.market, this.shopName = '', this.shopTaxId = '', this.nearExpiryDays, this.claimWindowDays});

  /// Null until the shop owner chooses India or the Philippines.
  final Market? market;
  final String shopName;
  final String shopTaxId;

  /// From the distributor's terms. Null until typed: this tool does not guess
  /// any distributor's policy.
  final int? nearExpiryDays;
  final int? claimWindowDays;

  Map<String, Object?> toJson() => {
    'market': market?.code,
    'shopName': shopName,
    'shopTaxId': shopTaxId,
    'nearExpiryDays': nearExpiryDays,
    'claimWindowDays': claimWindowDays,
  };

  static Settings fromJson(Map<String, Object?> j) => Settings(
    market: Market.fromCode(j['market']),
    shopName: j['shopName'] as String? ?? '',
    shopTaxId: j['shopTaxId'] as String? ?? '',
    nearExpiryDays: j['nearExpiryDays'] as int?,
    claimWindowDays: j['claimWindowDays'] as int?,
  );
}

/// What was found in storage at start-up.
sealed class Loaded {
  const Loaded();
}

class LoadedOk extends Loaded {
  const LoadedOk(this.record, this.settings);
  final List<Entry> record;
  final Settings settings;
}

/// Something was stored but cannot be read. The app says so and saves
/// nothing over it; it never opens a damaged record as an empty one.
class LoadedDamaged extends Loaded {
  const LoadedDamaged(this.raw, this.why, this.settings);
  final String raw;
  final String why;
  final Settings settings;
}

/// Keeps the record and the settings as two JSON documents in the phone's
/// own app storage (shared preferences). No server, no sync, no socket.
class Repository {
  Repository(SharedPreferences prefs) : _prefs = prefs;

  /// For a phone that will not give the app storage: it still works, keeps
  /// nothing, and says so.
  Repository.unavailable() : _prefs = null;

  static const String recordKey = 'disputeshield.record.v1';
  static const String settingsKey = 'disputeshield.settings.v1';
  static const String setAsideKey = 'disputeshield.damaged';

  final SharedPreferences? _prefs;
  bool get isPersistent => _prefs != null;

  Loaded load() {
    var settings = const Settings();
    final s = _prefs?.getString(settingsKey);
    if (s != null) {
      try {
        settings = Settings.fromJson((jsonDecode(s) as Map).cast<String, Object?>());
      } on Object {
        // Settings are only defaults; a damaged copy is replaced by blanks the
        // owner sees and fills in again. The record is never treated this way.
      }
    }
    final raw = _prefs?.getString(recordKey);
    if (raw == null) return LoadedOk(const [], settings); // first launch
    if (raw.trim().isEmpty) return LoadedDamaged(raw, 'the saved record is empty', settings);
    try {
      final list = jsonDecode(raw);
      if (list is! List) return LoadedDamaged(raw, 'the saved record is not a list of entries', settings);
      final record = [for (final j in list) Entry.fromJson((j as Map).cast<String, Object?>())];
      replay(record); // every entry must still make sense
      return LoadedOk(record, settings);
    } on FormatException catch (e) {
      return LoadedDamaged(raw, e.message, settings);
    } on TypeError catch (e) {
      return LoadedDamaged(raw, 'an entry is missing a field ($e)', settings);
    }
  }

  Future<bool> saveRecord(List<Entry> record) => _put(recordKey, jsonEncode([for (final e in record) e.toJson()]));

  Future<bool> saveSettings(Settings s) => _put(settingsKey, jsonEncode(s.toJson()));

  Future<bool> _put(String key, String value) async {
    final p = _prefs;
    if (p == null) return false;
    try {
      return await p.setString(key, value);
    } on Exception {
      return false;
    }
  }

  /// Moves a damaged record under a side key (kept, not deleted) so the app
  /// can start empty.
  Future<bool> setAside(String raw, DateTime now) async {
    final p = _prefs;
    if (p == null) return false;
    if (!await p.setString('$setAsideKey.${now.toUtc().toIso8601String()}', raw)) return false;
    return p.remove(recordKey);
  }
}
