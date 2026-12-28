import 'package:dispute_shield/data/evidence.dart';
import 'package:dispute_shield/data/repository.dart';
import 'package:dispute_shield/data/store.dart';
import 'package:dispute_shield/domain/claim.dart';
import 'package:dispute_shield/domain/record.dart';
import 'package:dispute_shield/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A camera that returns the same made-up photo, with no file to decode.
class FakeCamera implements EvidenceSource {
  @override
  Future<PhotoRef?> takePhoto(DateTime Function() clock) async =>
      PhotoRef(sha256: sha256OfBytes([1, 2, 3]), takenAt: clock());
  @override
  Future<bool?> photoIntact(String sha256) async => true;
  @override
  String? pathOf(String sha256) => null;
}

DateTime clock() => DateTime(2026, 12, 28, 10, 15);

Future<Store> pumpApp(
  WidgetTester tester, {
  double textScale = 1.0,
  EvidenceSource? evidence,
  Map<String, Object> prefs = const {},
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  SharedPreferences.setMockInitialValues(prefs);
  final store = Store(Repository(await SharedPreferences.getInstance()), clock: clock);
  await tester.pumpWidget(DisputeShieldApp(store: store, evidence: evidence ?? FakeCamera()));
  await tester.pumpAndSettle();
  return store;
}

Finder field(String label) => find.widgetWithText(TextField, label);

/// Scrolls the page's list (down, then up) until [f] is built.
Future<void> reveal(WidgetTester tester, Finder f) async {
  if (f.evaluate().isNotEmpty) return;
  final lists = find.byType(ListView);
  if (lists.evaluate().isEmpty) return;
  final list = find.descendant(of: lists.last, matching: find.byType(Scrollable)).first;
  try {
    await tester.scrollUntilVisible(f, 250, scrollable: list, maxScrolls: 80);
  } on StateError {
    await tester.scrollUntilVisible(f, -250, scrollable: list, maxScrolls: 80);
  }
}

Future<void> tap(WidgetTester tester, Finder f) async {
  await reveal(tester, f);
  await tester.ensureVisible(f.first);
  await tester.pumpAndSettle();
  await tester.tap(f.first);
  await tester.pumpAndSettle();
}

Future<void> type(WidgetTester tester, String label, String text) async {
  await reveal(tester, field(label));
  final f = field(label).first;
  await tester.ensureVisible(f);
  await tester.enterText(f, text);
  await tester.pumpAndSettle();
}

Future<void> setUpIndia(WidgetTester tester) async {
  await tap(tester, find.text('Settings'));
  await tap(tester, find.text('India (₹, GST)'));
  await type(tester, 'Shop name', 'Example Kirana');
  await type(tester, 'Near-expiry window (days)', '60');
  await type(tester, 'Claim window (days after delivery)', '3');
  await tap(tester, find.text('Save settings'));
  await tap(tester, find.text('Claims'));
}

Future<void> addLine(
  WidgetTester tester, {
  required String kind,
  required String product,
  required String billed,
  String? arrived,
  String? claimed,
  String batch = '',
  String expiry = '',
  required String rate,
  required bool incl,
  required String tax,
  bool photo = false,
}) async {
  await tap(tester, find.text('Add a line'));
  await tap(tester, find.text(kind));
  await type(tester, 'Product, as on the invoice', product);
  await type(tester, 'Quantity billed on the invoice', billed);
  if (arrived != null) await type(tester, 'Quantity that arrived (counted)', arrived);
  if (claimed != null) await type(tester, 'Quantity you claim', claimed);
  if (batch.isNotEmpty) await type(tester, 'Batch number', batch);
  if (expiry.isNotEmpty) await type(tester, 'Expiry / best-before date', expiry);
  await type(tester, 'Rate per unit (₹)', rate);
  await tap(tester, find.text(incl ? 'Rate includes GST' : 'Rate excludes GST'));
  await type(tester, 'GST rate on the invoice line (%)', tax);
  if (photo) await tap(tester, find.text('Take a photo'));
  await tap(tester, find.widgetWithText(FilledButton, 'Add this line'));
}

void main() {
  for (final scale in [1.0, 1.3]) {
    testWidgets('every screen opens at 390x844, text scale $scale', (tester) async {
      final store = await pumpApp(tester, textScale: scale);
      expect(find.textContaining('Choose India or the Philippines'), findsOneWidget);
      await tap(tester, find.text('About'));
      await tester.scrollUntilVisible(find.text('What it does not do'), 300);
      expect(find.text('What it does not do'), findsOneWidget);
      await setUpIndia(tester);
      await tap(tester, find.text('New claim'));
      await tap(tester, find.text('Add a line'));
      expect(find.text('What was wrong?'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await store.recordClaim(_example());
      await tester.pumpAndSettle();
      await tap(tester, find.textContaining('DS-0001 ·'));
      expect(find.text('Prepared, not marked as sent'), findsOneWidget);
      await tap(tester, find.text('Correct this claim'));
      expect(find.text('Correct DS-0001'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the damaged-record screen replaces the app', (tester) async {
    await pumpApp(tester, prefs: {Repository.recordKey: '[{"v":'});
    expect(find.text('Saved record cannot be read'), findsOneWidget);
    expect(find.text('New claim'), findsNothing);
    await tap(tester, find.text('Set it aside and start empty'));
    expect(find.textContaining('Choose India or the Philippines'), findsOneWidget);
  });

  testWidgets('the whole job: record the worked example, send, part credit, correct', (tester) async {
    final store = await pumpApp(tester);
    await setUpIndia(tester);
    await tap(tester, find.text('New claim'));
    await type(tester, 'Distributor', 'Example Agencies');
    await type(tester, 'Invoice number', 'INV-5512');
    await type(tester, 'Invoice date', '27-12-2026');
    await type(tester, 'Day the goods arrived', '28-12-2026');
    expect(field('Near-expiry window (days)'), findsOneWidget);

    await addLine(
      tester,
      kind: 'Short supplied',
      product: 'Tea 250g',
      billed: '24',
      arrived: '20',
      rate: '112.50',
      incl: false,
      tax: '5',
    );
    await addLine(
      tester,
      kind: 'Damaged',
      product: 'Shampoo 180ml',
      billed: '12',
      claimed: '3',
      batch: 'SH2611',
      rate: '148.31',
      incl: true,
      tax: '18',
      photo: true,
    );

    // An "expired" biscuit that is still in date is refused with the reason.
    await tap(tester, find.text('Add a line'));
    await tap(tester, find.text('Expired'));
    await type(tester, 'Product, as on the invoice', 'Glucose biscuit 100g');
    await type(tester, 'Quantity billed on the invoice', '48');
    await type(tester, 'Quantity you claim', '6');
    await type(tester, 'Batch number', 'GB0526');
    await type(tester, 'Expiry / best-before date', '01/2027');
    await type(tester, 'Rate per unit (₹)', '8,57');
    await reveal(tester, find.textContaining('Cannot read the comma in "8,57"'));
    expect(find.textContaining('Cannot read the comma in "8,57"'), findsWidgets);
    await type(tester, 'Rate per unit (₹)', '8.57');
    await tap(tester, find.text('Rate excludes GST'));
    await type(tester, 'GST rate on the invoice line (%)', '5');
    await reveal(tester, find.textContaining('Not expired: it is good until 31 Jan 2027'));
    expect(find.textContaining('Not expired: it is good until 31 Jan 2027'), findsOneWidget);
    final add = find.widgetWithText(FilledButton, 'Add this line');
    await reveal(tester, add);
    expect(tester.widget<FilledButton>(add).onPressed, isNull);
    await type(tester, 'Expiry / best-before date', '30-11-2026');
    await reveal(tester, find.textContaining('expired 28 days before delivery'));
    expect(find.textContaining('expired 28 days before delivery'), findsOneWidget);
    await tap(tester, add);

    await reveal(tester, find.text('Total claimed'));
    expect(find.text('Total claimed'), findsOneWidget);
    await reveal(tester, find.text('₹971.42'));
    expect(find.text('₹971.42'), findsOneWidget);
    await tap(tester, find.widgetWithText(FilledButton, 'Record the claim'));

    // On the claim screen.
    await reveal(tester, find.text('Prepared, not marked as sent'));
    expect(find.text('Prepared, not marked as sent'), findsOneWidget);
    final c = store.cases.single;
    expect(c.claimed, 97142);
    expect(c.current.draft.lines[1].photos.single.takenAt.isAtSameMomentAs(clock()), isTrue);
    final letter = find.textContaining('TOTAL CLAIMED   : ₹971.42 (taxable ₹878.48 + GST ₹92.94)');
    await reveal(tester, letter);
    expect(letter, findsOneWidget);
    await reveal(tester, find.textContaining('Photo: none taken'));
    expect(find.textContaining('Photo: none taken'), findsOneWidget);

    await tap(tester, find.text('Mark version 1 as sent'));
    await tap(tester, find.text('Today'));
    await type(tester, 'How, optional', 'WhatsApp to salesman');
    await tap(tester, find.widgetWithText(FilledButton, 'Mark sent'));
    await reveal(tester, find.text('Marked as sent on 28 Dec 2026, no credit note yet'));
    expect(find.text('Marked as sent on 28 Dec 2026, no credit note yet'), findsOneWidget);

    await tap(tester, find.text('Record a credit note received'));
    await type(tester, 'Credit note number', 'CN-0091');
    await tap(tester, find.text('Today'));
    await type(tester, 'Amount credited (₹), with tax', '900');
    await tap(tester, find.widgetWithText(FilledButton, 'Record'));
    await reveal(tester, find.text('Credited ₹900.00 of ₹971.42: ₹71.42 still owed'));
    expect(find.text('Credited ₹900.00 of ₹971.42: ₹71.42 still owed'), findsOneWidget);

    // Correct it: drop the biscuit line.
    await tap(tester, find.text('Correct this claim'));
    await tap(tester, find.byTooltip('Remove line 3'));
    await reveal(tester, find.text('Say why the claim is being corrected.'));
    expect(find.text('Say why the claim is being corrected.'), findsOneWidget);
    await type(tester, 'Why is it being corrected?', 'Biscuits replaced on the next beat');
    await tap(tester, find.widgetWithText(FilledButton, 'Record the claim'));
    // Version 1 was sent and credited; version 2 was not sent yet.
    const v2Label =
        'Credited ₹900.00 of ₹917.43: ₹17.43 still owed. Corrected after sending: the distributor has an older version';
    await reveal(tester, find.text(v2Label));
    expect(find.text(v2Label), findsOneWidget);
    final resend = find.text('The distributor has only an older version. Send this one and mark it as sent.');
    await reveal(tester, resend);
    expect(resend, findsOneWidget);
    await reveal(tester, find.textContaining('Version 1 (replaced)'));
    expect(find.textContaining('Version 1 (replaced)'), findsOneWidget);
    expect(store.chain.intact, isTrue);
    expect(store.record.length, 4);

    // The list shows what is owed, and it survives a restart.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await reveal(tester, find.text('₹17.43'));
    expect(find.text('₹17.43'), findsOneWidget);
    final again = Store(Repository(await SharedPreferences.getInstance()), clock: clock);
    expect(again.cases.single.outstanding, 1743);
  });
}

ClaimDraft _example() => ClaimDraft(
  market: Market.india,
  shopName: 'Example Kirana',
  shopTaxId: '',
  distributor: 'Example Agencies',
  distributorTaxId: '',
  invoiceNo: 'INV-1',
  invoiceDay: null,
  deliveredOn: null,
  nearExpiryDays: 60,
  claimWindowDays: 3,
  lines: const [],
).withDays();

extension on ClaimDraft {
  ClaimDraft withDays() => ClaimDraft.fromJson({
    ...toJson(),
    'invoiceDay': '2026-12-27',
    'deliveredOn': '2026-12-28',
    'lines': [
      {
        'product': 'Soap',
        'kind': 'damaged',
        'unit': 'pcs',
        'invoicedQty': 10,
        'receivedQty': null,
        'affectedQty': 2,
        'batch': '',
        'expiry': null,
        'mfg': null,
        'bestBeforeMonths': null,
        'rateMinor': 3000,
        'rateIncludesTax': false,
        'taxBp': 1800,
        'mrpMinor': null,
        'photos': <Object>[],
        'note': '',
      },
    ],
  });
}
