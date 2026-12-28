import 'package:flutter/foundation.dart';

import '../domain/claim.dart';
import '../domain/dates.dart';
import '../domain/record.dart' as rec;
import '../domain/record.dart' show ChainCheck, ClaimCase, Entry;
import 'repository.dart';

/// Holds what the app shows and writes every change to the phone first.
///
/// A change reaches memory only after it is saved, so the screen never shows
/// a claim the phone has not kept. The rules live in `lib/domain`; this class
/// decides when to save and what the clock says.
class Store extends ChangeNotifier {
  Store(this._repo, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now {
    switch (_repo.load()) {
      case LoadedOk(:final record, :final settings):
        _record = record;
        _settings = settings;
      case LoadedDamaged(:final raw, :final why, :final settings):
        damagedRaw = raw;
        damagedWhy = why;
        _settings = settings;
    }
    _refresh();
  }

  final Repository _repo;
  final DateTime Function() _clock;

  DateTime now() => _clock();
  Day today() => Day.of(_clock());

  List<Entry> _record = const [];
  List<Entry> get record => _record;
  Settings _settings = const Settings();
  Settings get settings => _settings;

  List<ClaimCase> _cases = const [];
  List<ClaimCase> get cases => _cases;
  ChainCheck _chain = const ChainCheck.intact();

  /// The result of re-walking the hash chain, checked at every load and save.
  ChainCheck get chain => _chain;

  bool get isPersistent => _repo.isPersistent;

  /// Set when the stored record could not be read. Nothing is saved while
  /// this is set, so the damaged copy is never overwritten by accident.
  String? damagedRaw;
  String? damagedWhy;

  void _refresh() {
    _cases = rec.replay(_record);
    _chain = rec.verifyRecord(_record);
  }

  ClaimCase? caseOf(String number) => _cases.where((c) => c.number == number).firstOrNull;

  /// Applies a change to the record. Returns null when it was kept, or the
  /// message the user must see when it was refused or could not be saved.
  Future<String?> _apply(List<Entry> Function(List<Entry>) change) async {
    if (damagedRaw != null) return 'The saved record could not be read; nothing can be added until that is dealt with.';
    final List<Entry> next;
    try {
      next = change(_record);
    } on StateError catch (e) {
      return e.message;
    }
    if (_repo.isPersistent && !await _repo.saveRecord(next)) {
      return 'This phone would not store that, so it was not recorded.';
    }
    _record = next;
    _refresh();
    notifyListeners();
    return null;
  }

  /// Records a claim (or a correction), stamped with the phone clock now.
  Future<String?> recordClaim(ClaimDraft d) => _apply((r) => rec.recordClaim(r, d, _clock()));

  Future<String?> markSent(String claimId, {required Day on, required String how}) =>
      _apply((r) => rec.recordSent(r, claimId, on: on, how: how, now: _clock()));

  Future<String?> recordCredit(String claimId, {required String number, required Day on, required int amountMinor}) =>
      _apply((r) => rec.recordCredit(r, claimId, number: number, on: on, amountMinor: amountMinor, now: _clock()));

  Future<String?> saveSettings(Settings s) async {
    if (_repo.isPersistent && !await _repo.saveSettings(s)) return 'This phone would not store the settings.';
    _settings = s;
    notifyListeners();
    return null;
  }

  /// Keeps the damaged record under a side key and starts empty.
  Future<bool> setAsideDamaged() async {
    final raw = damagedRaw;
    if (raw == null) return true;
    if (_repo.isPersistent && !await _repo.setAside(raw, _clock())) return false;
    damagedRaw = null;
    damagedWhy = null;
    _record = const [];
    _refresh();
    notifyListeners();
    return true;
  }
}
