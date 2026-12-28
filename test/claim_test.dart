import 'package:dispute_shield/domain/claim.dart';
import 'package:dispute_shield/domain/dates.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

List<String> problems(ClaimDraft d) => d.check(today: today).problems.map((f) => f.toString()).toList();
List<String> warnings(ClaimDraft d) => d.check(today: today).warnings.map((f) => f.toString()).toList();

void main() {
  group('Mislead 1: the claim is priced at the wrong value', () {
    test('worked example matches the hand calculation to the paisa', () {
      final d = workedExample();
      expect(problems(d), isEmpty);
      expect([for (final l in d.lines) (l.value.taxable, l.value.tax)], [(45000, 2250), (37706, 6787), (5142, 257)]);
      expect(d.taxable, 87848);
      expect(d.tax, 9294);
      expect(d.total, 97142);
      expect(Market.india.money(d.total), '₹971.42');
      expect(d.byTaxRate(), [(taxBp: 1800, taxable: 37706, tax: 6787), (taxBp: 500, taxable: 50142, tax: 2507)]);
    });

    test('a tax-inclusive rate is split, not taxed again', () {
      expect(LineValue.of(1, 11800, true, 1800).taxable, 10000);
      expect(LineValue.of(1, 11800, true, 1800).tax, 1800);
      expect(LineValue.of(1, 11800, false, 1800).total, 13924);
      // PH: P11,200 incl. 12% VAT = P10,000 + P1,200.
      final ph = LineValue.of(1, 1120000, true, 1200);
      expect((ph.taxable, ph.tax), (1000000, 120000));
    });

    test('rounding is per line, half away from zero, and stated', () {
      expect(LineValue.of(1, 10, false, 500).tax, 1); // 0.5 paisa → 1
      expect(LineValue.of(1, 9, false, 500).tax, 0); // 0.45 paisa → 0
      // inclusive parts always add back to the billed amount
      for (var amt = 1; amt < 400; amt++) {
        final v = LineValue.of(1, amt, true, 1800);
        expect(v.taxable + v.tax, amt);
      }
    });

    test('a rate equal to MRP, or above it with tax, is flagged', () {
      final atMrp = draft([line(kind: IssueKind.damaged, rate: 14000, mrp: 14000)]);
      expect(warnings(atMrp).join(), contains('equals the MRP'));
      final above = draft([line(kind: IssueKind.damaged, rate: 13800, taxBp: 1800, mrp: 15000)]);
      expect(warnings(above).join(), contains('above the MRP'));
      final fine = draft([line(kind: IssueKind.damaged, rate: 11000, taxBp: 1800, mrp: 15000)]);
      expect(warnings(fine), isEmpty);
    });

    test('a zero rate or an impossible tax rate cannot be recorded', () {
      expect(problems(draft([line(rate: 0)])).join(), contains('rate per unit'));
      expect(problems(draft([line(taxBp: 10001)])).join(), contains('0 to 100%'));
    });
  });

  group('Mislead 2: quantities that do not add up', () {
    test('short is billed minus arrived, never typed', () {
      expect(
        problems(draft([line(kind: IssueKind.short, billed: 24, arrived: 20, claimed: 5)])).join(),
        contains('= 4'),
      );
      expect(
        problems(draft([line(kind: IssueKind.short, billed: 24, arrived: 24, claimed: 0)])).join(),
        contains('nothing is short'),
      );
      expect(
        problems(draft([line(kind: IssueKind.short, billed: 24, arrived: 30, claimed: 0)])).join(),
        contains('nothing is short'),
      );
    });

    test('cannot claim more units than billed', () {
      expect(problems(draft([line(billed: 12, claimed: 13)])).join(), contains('more than the 12 billed'));
    });

    test('the same product typed two ways is one product, and its lines cannot claim more than billed', () {
      final d = draft([
        line(product: 'Shampoo 180ml', kind: IssueKind.short, billed: 12, arrived: 4),
        line(product: 'shampoo 180 ML', kind: IssueKind.damaged, billed: 12, claimed: 5),
      ]);
      expect(problems(d).join(), contains('claim 13 units together, more than the 12 billed'));
      expect(warnings(d).join(), contains('read as one product'));
    });

    test('one product with two billed quantities is refused', () {
      final d = draft([line(product: 'Soap', billed: 12, claimed: 1), line(product: 'SOAP', billed: 10, claimed: 1)]);
      expect(problems(d).join(), contains('different billed quantities (12, 10)'));
    });

    test('a line with a batch and one without, same product, warns of double counting', () {
      final d = draft([
        line(product: 'Soap', kind: IssueKind.short, billed: 12, arrived: 10),
        line(product: 'Soap', batch: 'B1', billed: 12, claimed: 1),
      ]);
      expect(warnings(d).join(), contains('counted twice'));
    });
  });

  group('Mislead 3: goods called expired that are not', () {
    test('expired is judged from the dates, not the label', () {
      final notYet = draft([line(kind: IssueKind.expired, batch: 'X', expiry: const PackDate.day(Day(2027, 1, 5)))]);
      expect(problems(notYet).join(), contains('Not expired: it is good until 5 Jan 2027, 8 days after'));
    });

    test('on the expiry day itself the goods are still within date', () {
      final l = line(kind: IssueKind.expired, batch: 'X', expiry: const PackDate.day(today));
      expect(l.daysLeftOn(today), 0);
      expect(problems(draft([l])).join(), contains('Not expired'));
    });

    test('a month-only expiry is read as the last day of that month', () {
      final l = line(kind: IssueKind.expired, batch: 'X', expiry: const PackDate.month(2026, 12));
      expect(l.expiryDay, const Day(2026, 12, 31));
      expect(problems(draft([l])).join(), contains('Not expired'));
      final nov = line(kind: IssueKind.expired, batch: 'X', expiry: const PackDate.month(2026, 11));
      expect(problems(draft([nov])), isEmpty);
      expect(warnings(draft([nov])).join(), contains("read as that month's last day (30 Nov 2026)"));
    });

    test('manufacture date plus best-before months', () {
      final l = line(kind: IssueKind.expired, batch: 'X', mfg: const PackDate.day(Day(2026, 5, 31)), bestBefore: 6);
      expect(l.expiryDay, const Day(2026, 11, 30));
      expect(problems(draft([l])), isEmpty);
      final noMonths = line(kind: IssueKind.expired, batch: 'X', mfg: const PackDate.day(Day(2026, 5, 31)));
      expect(problems(draft([noMonths])).join(), contains('best-before months'));
    });

    test('near expiry follows the window kept with the claim', () {
      final l = line(kind: IssueKind.nearExpiry, batch: 'X', expiry: const PackDate.day(Day(2027, 2, 26)));
      expect(l.daysLeftOn(today), 60);
      expect(problems(draft([l], near: 60)), isEmpty);
      expect(problems(draft([l], near: 59)).join(), contains('60 days of shelf life left'));
      final gone = line(kind: IssueKind.nearExpiry, batch: 'X', expiry: const PackDate.day(Day(2026, 12, 1)));
      expect(problems(draft([gone])).join(), contains('Choose "Expired"'));
    });

    test('an expiry claim needs a batch and a date', () {
      final p = problems(draft([line(kind: IssueKind.expired)])).join();
      expect(p, contains('batch number'));
      expect(p, contains('Type the expiry date'));
    });

    test('expiry before manufacture is refused', () {
      final l = line(
        kind: IssueKind.expired,
        batch: 'X',
        mfg: const PackDate.day(Day(2026, 6, 1)),
        expiry: const PackDate.day(Day(2026, 5, 1)),
      );
      expect(problems(draft([l])).join(), contains('before the manufacture date'));
    });
  });

  group('Mislead 4: dates that make the evidence look stronger than it is', () {
    test('delivery cannot be in the future or before the invoice', () {
      expect(problems(draft([line()], delivered: const Day(2026, 12, 29))).join(), contains('after today'));
      expect(
        problems(draft([line()], invoiced: const Day(2026, 12, 29), delivered: today)).join(),
        contains('invoice date 29 Dec 2026 is after the delivery'),
      );
    });

    test('a claim recorded after the window says so', () {
      expect(
        warnings(draft([line()], delivered: const Day(2026, 12, 20), window: 3)).join(),
        contains('Recorded 8 days after delivery'),
      );
      expect(warnings(draft([line()], delivered: const Day(2026, 12, 25), window: 3)), isEmpty);
    });

    test('past the CGST s.34(2) limit is flagged for India only', () {
      final old = draft([line()], invoiced: const Day(2025, 3, 20), delivered: const Day(2025, 3, 21));
      expect(warnings(old).join(), contains('30 Nov 2025'));
      final ph = draft(
        [line()],
        market: Market.philippines,
        invoiced: const Day(2025, 3, 20),
        delivered: const Day(2025, 3, 21),
      );
      expect(warnings(ph).join(), isNot(contains('s.34')));
    });
  });

  test('a claim round-trips through JSON unchanged', () {
    final d = workedExample();
    final back = ClaimDraft.fromJson(d.toJson());
    expect(back.toJson(), d.toJson());
    expect(back.total, 97142);
  });
}
