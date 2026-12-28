import 'package:dispute_shield/domain/claim.dart';
import 'package:dispute_shield/domain/document.dart';
import 'package:dispute_shield/domain/record.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

void main() {
  final r = recordClaim(const [], workedExample(), DateTime.utc(2026, 12, 28, 10, 15));
  final v = replay(r).single.current;

  test('the letter carries every figure of the hand calculation', () {
    final t = claimText(v);
    expect(t, contains('DELIVERY CLAIM DS-0001'));
    expect(t, contains('SHORT: 20 pcs arrived of 24 pcs billed'));
    expect(t, contains('Taxable ₹450.00 + GST ₹22.50 = ₹472.50'));
    expect(t, contains('Taxable ₹377.06 + GST ₹67.87 = ₹444.93'));
    expect(t, contains('expiry 30 Nov 2026: expired 28 days before delivery'));
    expect(t, contains('18%     taxable ₹377.06  GST ₹67.87'));
    expect(t, contains('5%      taxable ₹501.42  GST ₹25.07'));
    expect(t, contains('TOTAL CLAIMED   : ₹971.42 (taxable ₹878.48 + GST ₹92.94)'));
    expect(t, contains('Goods arrived   : 28 Dec 2026 (as stated by the retailer)'));
    expect(t, contains('(phone clock)'));
    expect(t, contains('30 Nov 2027 at the latest (CGST Act s.34(2)'));
    expect(t, contains('Record fingerprint: ${v.fingerprint}'));
  });

  test('a line with no photo says so, and the layout is named as the tool\'s own', () {
    final t = claimText(v);
    expect('Photo: none taken'.allMatches(t).length, 3);
    expect(t, contains("Dispute Shield's own working layout"));
    expect(t, contains('not a GST credit note'));
  });

  test('CSV: one row a line, currency in the header, formula-safe', () {
    final csv = claimCsv(v).trim().split('\n');
    expect(csv, hasLength(4));
    expect(csv.first, contains('taxable_INR'));
    expect(csv[1], contains('Tea 250g,,short,pcs,24,20,4'));
    expect(csv[2], endsWith('377.06,67.87,444.93,'));
    final d = workedExample();
    final evil = ClaimDraft.fromJson({
      ...d.toJson(),
      'lines': [
        {...d.lines.first.toJson(), 'product': '=HYPERLINK("x")'},
      ],
    });
    final ev = replay(recordClaim(const [], evil, DateTime.utc(2026, 12, 28))).single.current;
    expect(claimCsv(ev), contains('"\'=HYPERLINK(""x"")"'));
  });

  test('the export file name holds the claim number only', () {
    expect(exportName(v, 'csv'), 'DS-0001-v1.csv');
  });

  test('PH claims use pesos and VAT and print no Indian rule', () {
    final ph = ClaimDraft.fromJson({...workedExample().toJson(), 'market': 'PH'});
    final pv = replay(recordClaim(const [], ph, DateTime.utc(2026, 12, 28))).single.current;
    final t = claimText(pv);
    expect(t, contains('TOTAL CLAIMED   : ₱971.42 (taxable ₱878.48 + VAT ₱92.94)'));
    expect(t, isNot(contains('CGST')));
    expect(claimCsv(pv).split('\n').first, contains('vat_PHP'));
  });

  test('photo fingerprints are listed only when there are photos, with the compression caveat', () {
    expect(claimText(v), isNot(contains('Photo fingerprints')));
    final d = workedExample();
    final withPhoto = ClaimDraft.fromJson({
      ...d.toJson(),
      'lines': [
        d.lines[0].toJson(),
        {
          ...d.lines[1].toJson(),
          'photos': [
            {
              'sha256': sha256OfBytes([1, 2, 3]),
              'takenAt': '2026-12-28T04:45:00.000Z',
            },
          ],
        },
      ],
    });
    final pv = replay(recordClaim(const [], withPhoto, DateTime.utc(2026, 12, 28, 5))).single.current;
    final t = claimText(pv);
    expect(t, contains('  line 2: 039058c6f2c0cb492c533b0a4d14ef77cc0f78abccced5287d84a1a2011cfb81'));
    expect(t, contains('will not match; ask for it as a document'));
    expect('Photo: none taken'.allMatches(t).length, 1);
  });
}
