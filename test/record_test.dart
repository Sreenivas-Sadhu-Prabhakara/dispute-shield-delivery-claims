import 'dart:convert';

import 'package:dispute_shield/domain/claim.dart';
import 'package:dispute_shield/domain/dates.dart';
import 'package:dispute_shield/domain/document.dart';
import 'package:dispute_shield/domain/record.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

final DateTime t0 = DateTime.utc(2026, 12, 28, 10, 15);
DateTime at(int min) => t0.add(Duration(minutes: min));

List<Entry> withWorkedExample() => recordClaim(const [], workedExample(), t0);

ClaimDraft corrected(String id) {
  final d = workedExample();
  return ClaimDraft.fromJson({
    ...d.toJson(),
    'lines': [for (final l in d.lines.take(2)) l.toJson()],
    'supersedes': id,
    'correctionReason': 'Biscuit replaced by salesman',
  });
}

void main() {
  group('Mislead 5: history rewritten', () {
    test('a recorded claim verifies, and a changed entry is named', () {
      var r = withWorkedExample();
      r = recordSent(r, 'DS-0001/v1', on: today, how: 'WhatsApp', now: at(5));
      expect(verifyRecord(r).intact, isTrue);

      // Edit the stored file: claim 7 biscuits instead of 6.
      final stored = jsonDecode(jsonEncode([for (final e in r) e.toJson()])) as List;
      final first = (stored[0] as Map).cast<String, Object?>();
      first['body'] = (first['body'] as String).replaceFirst('"affectedQty":6', '"affectedQty":7');
      final tampered = [for (final j in stored) Entry.fromJson((j as Map).cast<String, Object?>())];
      final check = verifyRecord(tampered);
      expect(check.brokenAt, 1);
      expect(check.reason, contains('changed after it was recorded'));
    });

    test('recomputing every hash hides nothing from the fingerprint already sent', () {
      final r = withWorkedExample();
      final sentFingerprint = replay(r).single.current.fingerprint;
      final d = workedExample();
      final forged = recordClaim(const [], ClaimDraft.fromJson({...d.toJson(), 'invoiceNo': 'INV-5513'}), t0);
      expect(verifyRecord(forged).intact, isTrue);
      expect(replay(forged).single.current.fingerprint, isNot(sentFingerprint));
    });

    test('a removed entry and an unknown format are named', () {
      var r = withWorkedExample();
      r = recordSent(r, 'DS-0001/v1', on: today, how: 'by hand', now: at(1));
      r = recordCredit(r, 'DS-0001/v1', number: 'CN-1', on: today, amountMinor: 100, now: at(2));
      expect(verifyRecord([r[0], r[2]]).brokenAt, 2);
      final old = Entry.fromJson({...r[0].toJson(), 'v': 'ds0'});
      expect(verifyRecord([old]).reason, contains('unknown record format "ds0"'));
    });

    test('a correction is a new version; the old one stays and cannot be corrected again', () {
      var r = withWorkedExample();
      r = recordClaim(r, corrected('DS-0001/v1'), at(10));
      final c = replay(r).single;
      expect(c.versions.map((v) => v.id), ['DS-0001/v1', 'DS-0001/v2']);
      expect(c.claimed, 97142 - 5399);
      expect(c.versions.first.draft.total, 97142);
      expect(() => recordClaim(r, corrected('DS-0001/v1'), at(11)), throwsStateError);
      expect(claimText(c.current), contains('version 2, replaces version 1'));
      expect(claimText(c.current), contains('Why corrected   : Biscuit replaced by salesman'));
    });

    test('a correction needs a reason', () {
      final d = ClaimDraft.fromJson({...corrected('DS-0001/v1').toJson(), 'correctionReason': ' '});
      expect(() => recordClaim(withWorkedExample(), d, at(10)), throwsStateError);
    });

    test('a credit recorded before or after a correction gives the same balance (replay order)', () {
      var a = withWorkedExample();
      a = recordCredit(a, 'DS-0001/v1', number: 'CN-77', on: today, amountMinor: 50000, now: at(1));
      a = recordClaim(a, corrected('DS-0001/v1'), at(2));

      var b = withWorkedExample();
      b = recordClaim(b, corrected('DS-0001/v1'), at(1));
      b = recordCredit(b, 'DS-0001/v2', number: 'CN-77', on: today, amountMinor: 50000, now: at(2));

      final ca = replay(a).single, cb = replay(b).single;
      expect(ca.outstanding, cb.outstanding);
      expect(ca.outstanding, 91743 - 50000);
    });
  });

  group('Mislead 6: sent or settled shown when it is not', () {
    test('a new claim is prepared, not sent', () {
      final c = replay(withWorkedExample()).single;
      expect(c.state, CaseState.prepared);
      expect(c.stateLabel, 'Prepared, not marked as sent');
    });

    test('a claim corrected after sending asks to be sent again', () {
      var r = withWorkedExample();
      r = recordSent(r, 'DS-0001/v1', on: today, how: 'WhatsApp', now: at(1));
      r = recordClaim(r, corrected('DS-0001/v1'), at(2));
      final c = replay(r).single;
      expect(c.state, CaseState.resendNeeded);
      expect(() => recordSent(r, 'DS-0001/v1', on: today, how: 'x', now: at(3)), throwsStateError);
      r = recordSent(r, 'DS-0001/v2', on: today, how: 'WhatsApp', now: at(3));
      expect(replay(r).single.state, CaseState.sent);
    });

    test('a correction after a part credit still says the distributor has the old version', () {
      // Review fix: once a credit existed the state named only the money, so
      // a corrected claim never sent read as "still owed" with no resend.
      var r = withWorkedExample();
      r = recordSent(r, 'DS-0001/v1', on: today, how: 'WhatsApp', now: at(1));
      r = recordCredit(r, 'DS-0001/v1', number: 'CN-9', on: today, amountMinor: 90000, now: at(2));
      r = recordClaim(r, corrected('DS-0001/v1'), at(3));
      var c = replay(r).single;
      expect(c.state, CaseState.partCredited);
      expect(c.resendNeeded, isTrue);
      expect(
        c.stateLabel,
        'Credited ₹900.00 of ₹917.43: ₹17.43 still owed. Corrected after sending: the distributor has an older version',
      );
      r = recordSent(r, 'DS-0001/v2', on: today, how: 'WhatsApp', now: at(4));
      c = replay(r).single;
      expect(c.resendNeeded, isFalse);
      expect(c.stateLabel, 'Credited ₹900.00 of ₹917.43: ₹17.43 still owed');
    });

    test('a part credit names what is still owed; only the full amount reads as credited', () {
      var r = withWorkedExample();
      r = recordCredit(r, 'DS-0001/v1', number: 'CN-9', on: today, amountMinor: 90000, now: at(1));
      var c = replay(r).single;
      expect(c.state, CaseState.partCredited);
      expect(c.stateLabel, 'Credited ₹900.00 of ₹971.42: ₹71.42 still owed');
      r = recordCredit(r, 'DS-0001/v1', number: 'CN-10', on: today, amountMinor: 7142, now: at(2));
      c = replay(r).single;
      expect(c.state, CaseState.credited);
      r = recordCredit(r, 'DS-0001/v1', number: 'CN-11', on: today, amountMinor: 1, now: at(3));
      expect(replay(r).single.stateLabel, 'Credited ₹0.01 more than claimed');
    });

    test('a credit note number is recorded once, read loosely', () {
      var r = withWorkedExample();
      r = recordCredit(r, 'DS-0001/v1', number: 'CN-9', on: today, amountMinor: 100, now: at(1));
      expect(
        () => recordCredit(r, 'DS-0001/v1', number: 'cn 9', on: today, amountMinor: 100, now: at(2)),
        throwsStateError,
      );
    });

    test('sent and credit dates cannot be in the future or before the goods', () {
      final r = withWorkedExample();
      expect(() => recordSent(r, 'DS-0001/v1', on: const Day(2026, 12, 29), how: 'x', now: t0), throwsStateError);
      expect(() => recordSent(r, 'DS-0001/v1', on: const Day(2026, 12, 27), how: 'x', now: t0), throwsStateError);
      expect(
        () => recordCredit(r, 'DS-0001/v1', number: 'C', on: const Day(2026, 12, 26), amountMinor: 1, now: t0),
        throwsStateError,
      );
    });
  });

  test('a claim with a blocking problem is not recorded', () {
    expect(() => recordClaim(const [], draft([]), t0), throwsStateError);
  });

  test('a second claim on the same invoice is found, spelt loosely', () {
    final cases = replay(withWorkedExample());
    final again = draft([line()], invoiceNo: 'inv 5512', distributor: 'EXAMPLE AGENCIES');
    expect(sameInvoice(cases, again).single.number, 'DS-0001');
    expect(sameInvoice(cases, corrected('DS-0001/v1')), isEmpty);
  });

  test('the record round-trips through JSON and still verifies', () {
    var r = withWorkedExample();
    r = recordSent(r, 'DS-0001/v1', on: today, how: 'WhatsApp', now: at(1));
    final back = [
      for (final j in jsonDecode(jsonEncode([for (final e in r) e.toJson()])) as List)
        Entry.fromJson((j as Map).cast<String, Object?>()),
    ];
    expect(verifyRecord(back).intact, isTrue);
    expect(replay(back).single.state, CaseState.sent);
  });
}
