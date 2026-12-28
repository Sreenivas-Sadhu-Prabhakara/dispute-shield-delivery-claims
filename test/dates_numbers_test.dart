import 'package:dispute_shield/domain/claim.dart';
import 'package:dispute_shield/domain/dates.dart';
import 'package:dispute_shield/domain/numbers.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('typed amounts (trap 25: commas)', () {
    test('Indian and international grouping both read', () {
      expect(Market.india.parseMoney('1,00,000').value, 10000000);
      expect(Market.philippines.parseMoney('100,000.50').value, 10000050);
      expect(Market.india.parseMoney('₹148.31').value, 14831);
    });
    test('a decimal comma or a misplaced group is refused with what was typed', () {
      for (final s in ['1,5', '1,00,00', '80,50', '1,0000']) {
        final p = Market.india.parseMoney(s);
        expect(p.value, isNull, reason: s);
        expect(p.error, contains('"$s"'));
      }
    });
    test('blank is not zero, and more than two decimals is refused', () {
      expect(Market.india.parseMoney('').isBlank, isTrue);
      expect(Market.india.parseMoney('8.575').error, contains('decimal'));
      expect(Market.india.parseMoney('-5').error, contains('negative'));
    });
    test('tax rate in basis points', () {
      expect(parseFixed('18', 2, max: maxTaxBp).value, 1800);
      expect(parseFixed('2.5', 2, max: maxTaxBp).value, 250);
      expect(parseFixed('101', 2, max: maxTaxBp).error, isNotNull);
      expect(taxRateLabel(250), '2.5%');
    });
  });

  group('dates', () {
    test('day first, real dates only', () {
      expect(parseDay('28-12-2026').value, const Day(2026, 12, 28));
      expect(parseDay('28/12/26').value, const Day(2026, 12, 28));
      expect(parseDay('31-02-2026').error, contains('not a real date'));
      expect(parseDay('2026-12-28').error, isNotNull);
    });
    test('pack dates: a day, or a month only', () {
      expect(parsePackDate('03/2027').value!.latest, const Day(2027, 3, 31));
      expect(parsePackDate('02/28').value!.latest, const Day(2028, 2, 29));
      expect(parsePackDate('03/2027').value!.monthOnly, isTrue);
      expect(parsePackDate('15-03-2027').value!.latest, const Day(2027, 3, 15));
      expect(parsePackDate('13/2027').error, contains('no month 13'));
      expect(PackDate.fromCanonical(parsePackDate('03/2027').value!.canonical)!.monthOnly, isTrue);
    });
    test('adding months clamps to the month end', () {
      expect(addMonths(const Day(2026, 8, 31), 6), const Day(2027, 2, 28));
      expect(addMonths(const Day(2027, 8, 31), 6), const Day(2028, 2, 29));
      expect(addMonths(const Day(2026, 11, 15), 18), const Day(2028, 5, 15));
    });
    test('CGST s.34(2): 30 November after the financial year of the supply', () {
      expect(gstCreditNoteLimit(const Day(2026, 1, 15)), const Day(2026, 11, 30));
      expect(gstCreditNoteLimit(const Day(2026, 3, 31)), const Day(2026, 11, 30));
      expect(gstCreditNoteLimit(const Day(2026, 4, 1)), const Day(2027, 11, 30));
      expect(gstCreditNoteLimit(const Day(2026, 12, 27)), const Day(2027, 11, 30));
    });
    test('days between ignore clock changes', () {
      expect(const Day(2026, 11, 30).daysUntil(const Day(2026, 12, 28)), 28);
      expect(const Day(2027, 3, 1).daysUntil(const Day(2026, 3, 1)), -365);
    });
  });
}
