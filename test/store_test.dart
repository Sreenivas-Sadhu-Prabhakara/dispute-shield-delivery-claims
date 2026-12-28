import 'dart:convert';

import 'package:dispute_shield/data/repository.dart';
import 'package:dispute_shield/data/store.dart';
import 'package:dispute_shield/domain/claim.dart';
import 'package:dispute_shield/domain/dates.dart';
import 'package:dispute_shield/domain/record.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures.dart';

DateTime clock() => DateTime.utc(2026, 12, 28, 10, 15);

Future<Store> open([Map<String, Object> initial = const {}]) async {
  SharedPreferences.setMockInitialValues(initial);
  return Store(Repository(await SharedPreferences.getInstance()), clock: clock);
}

/// A phone whose storage refuses every write.
class FullRepository extends Repository {
  FullRepository(super.prefs);
  @override
  Future<bool> saveRecord(List<Entry> record) async => false;
}

void main() {
  test('a recorded claim is still there after a restart', () async {
    final s = await open();
    expect(await s.recordClaim(workedExample()), isNull);
    final again = Store(Repository(await SharedPreferences.getInstance()), clock: clock);
    expect(again.cases.single.claimed, 97142);
    expect(again.chain.intact, isTrue);
  });

  test('an empty, cut-off or nonsense record is refused, never opened as empty', () async {
    for (final raw in ['', '   ', '[{"v":"ds1","seq":1', '{"a":1}', '[{"v":"ds1"}]']) {
      final s = await open({Repository.recordKey: raw});
      expect(s.damagedRaw, raw, reason: raw);
      expect(await s.recordClaim(workedExample()), contains('could not be read'));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(Repository.recordKey), raw, reason: 'the damaged copy is not overwritten');
    }
  });

  test('setting a damaged record aside keeps it under a side key', () async {
    final s = await open({Repository.recordKey: '[{"v":'});
    expect(await s.setAsideDamaged(), isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(Repository.recordKey), isNull);
    expect(prefs.getKeys().where((k) => k.startsWith(Repository.setAsideKey)).length, 1);
    expect(s.damagedRaw, isNull);
  });

  test('when the phone will not save, nothing changes in memory', () async {
    SharedPreferences.setMockInitialValues({});
    final s = Store(FullRepository(await SharedPreferences.getInstance()), clock: clock);
    expect(await s.recordClaim(workedExample()), contains('would not store'));
    expect(s.cases, isEmpty);
    expect(s.record, isEmpty);
  });

  test('a record edited outside the app opens, and the check names the entry', () async {
    final s = await open();
    await s.recordClaim(workedExample());
    await s.markSent('DS-0001/v1', on: today, how: 'WhatsApp');
    final prefs = await SharedPreferences.getInstance();
    final list = jsonDecode(prefs.getString(Repository.recordKey)!) as List;
    (list[1] as Map)['body'] = (list[1]['body'] as String).replaceFirst('WhatsApp', 'Courier');
    await prefs.setString(Repository.recordKey, jsonEncode(list));
    final again = Store(Repository(prefs), clock: clock);
    expect(again.chain.brokenAt, 2);
  });

  test('refusals come back as messages and record nothing', () async {
    final s = await open();
    expect(await s.recordClaim(draft([])), contains('Add at least one line'));
    await s.recordClaim(workedExample());
    expect(await s.markSent('DS-0001/v1', on: const Day(2026, 12, 29), how: ''), contains('after today'));
    expect(s.record, hasLength(1));
  });

  test('settings changes never touch a recorded claim', () async {
    final s = await open();
    await s.saveSettings(const Settings(market: Market.india, nearExpiryDays: 30, claimWindowDays: 2));
    await s.recordClaim(workedExample());
    await s.saveSettings(const Settings(market: Market.philippines, nearExpiryDays: 90, claimWindowDays: 7));
    final c = s.cases.single.current.draft;
    expect((c.market, c.nearExpiryDays, c.claimWindowDays), (Market.india, 60, 3));
  });
}
