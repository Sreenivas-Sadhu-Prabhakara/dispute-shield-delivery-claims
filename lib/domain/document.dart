/// The claim as the retailer hands it to the distributor: a plain-text letter
/// and a CSV of its lines.
///
/// THIS IS THIS TOOL'S OWN WORKING LAYOUT. No law prescribes the form of a
/// retailer's delivery claim, and it is not a GST credit note, a debit note
/// or any other tax document. Every layout decision lives in this one file.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'claim.dart';
import 'dates.dart';
import 'numbers.dart';
import 'record.dart';

const String layoutNote =
    "Layout: Dispute Shield's own working layout (Open MSME). Not a prescribed form, "
    'and not a GST credit note, debit note or tax invoice.';

String _qty(int n, String unit) => '$n $unit';

String _shortTime(DateTime t) {
  final l = t.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${Day.of(l).label} ${two(l.hour)}:${two(l.minute)} (phone clock)';
}

String lineIssue(ClaimLine l) => switch (l.kind) {
  IssueKind.short => 'SHORT: ${_qty(l.receivedQty!, l.unit)} arrived of ${_qty(l.invoicedQty, l.unit)} billed',
  _ => '${l.kind.label.toUpperCase()}: ${_qty(l.affectedQty, l.unit)} of ${_qty(l.invoicedQty, l.unit)} billed',
};

String shelfText(ClaimLine l, Day deliveredOn) {
  final e = l.expiryDay;
  if (e == null) return '';
  final left = deliveredOn.daysUntil(e);
  final src = l.expiry != null
      ? 'expiry ${l.expiry!.label}'
      : 'mfg ${l.mfg!.label} + ${l.bestBeforeMonths} months best-before = ${e.label}';
  if (left < 0) return '$src: expired ${-left} day${left == -1 ? '' : 's'} before delivery';
  return '$src: $left day${left == 1 ? '' : 's'} of shelf life left on delivery';
}

/// The claim letter for one version of a claim.
String claimText(ClaimVersion v) {
  final d = v.draft;
  final m = d.market;
  final b = StringBuffer();
  b.writeln(
    'DELIVERY CLAIM ${v.number}${v.version > 1 ? ' (version ${v.version}, replaces version ${v.version - 1})' : ''}',
  );
  b.writeln();
  b.writeln('From (retailer) : ${d.shopName.trim().isEmpty ? '(shop name not set)' : d.shopName.trim()}');
  if (d.shopTaxId.trim().isNotEmpty) b.writeln('${m.taxId.padRight(16)}: ${d.shopTaxId.trim()}');
  b.writeln('To (distributor): ${d.distributor.trim()}');
  if (d.distributorTaxId.trim().isNotEmpty) b.writeln('${m.taxId.padRight(16)}: ${d.distributorTaxId.trim()}');
  if (d.salesman.trim().isNotEmpty) b.writeln('Salesman / beat : ${d.salesman.trim()}');
  b.writeln('Invoice         : ${d.invoiceNo.trim()} dated ${d.invoiceDay!.label}');
  b.writeln('Goods arrived   : ${d.deliveredOn!.label} (as stated by the retailer)');
  b.writeln('Claim recorded  : ${_shortTime(v.recordedAt)}');
  if (v.version > 1) b.writeln('Why corrected   : ${d.correctionReason.trim()}');
  b.writeln();
  for (var i = 0; i < d.lines.length; i++) {
    final l = d.lines[i];
    final val = l.value;
    b.writeln('${i + 1}. ${l.product.trim()}${l.batch.trim().isEmpty ? '' : ' | batch ${l.batch.trim()}'}');
    b.writeln('   ${lineIssue(l)}');
    final shelf = shelfText(l, d.deliveredOn!);
    if (shelf.isNotEmpty) b.writeln('   $shelf');
    b.writeln(
      '   Rate ${m.money(l.rateMinor)} per ${l.unit} ${l.rateIncludesTax ? 'incl.' : 'excl.'} ${m.tax} '
      '${taxRateLabel(l.taxBp)}${l.mrpMinor == null ? '' : ' (MRP ${m.money(l.mrpMinor!)})'}',
    );
    b.writeln('   Taxable ${m.money(val.taxable)} + ${m.tax} ${m.money(val.tax)} = ${m.money(val.total)}');
    if (l.photos.isEmpty) {
      b.writeln('   Photo: none taken');
    } else {
      for (final p in l.photos) {
        b.writeln('   Photo ${p.sha256.substring(0, 16)}… taken ${_shortTime(p.takenAt)}');
      }
    }
    if (l.note.trim().isNotEmpty) b.writeln('   Note: ${l.note.trim()}');
  }
  b.writeln();
  b.writeln('By ${m.tax} rate:');
  for (final r in d.byTaxRate()) {
    b.writeln('  ${taxRateLabel(r.taxBp).padRight(7)} taxable ${m.money(r.taxable)}  ${m.tax} ${m.money(r.tax)}');
  }
  b.writeln('TOTAL CLAIMED   : ${m.money(d.total)} (taxable ${m.money(d.taxable)} + ${m.tax} ${m.money(d.tax)})');
  if (d.note.trim().isNotEmpty) {
    b.writeln();
    b.writeln('Note: ${d.note.trim()}');
  }
  b.writeln();
  b.writeln('Please settle by a credit note quoting ${v.number} and invoice ${d.invoiceNo.trim()}.');
  if (m == Market.india) {
    b.writeln(
      'GST: a credit note for this invoice must be declared in the supplier\'s return by '
      '${gstCreditNoteLimit(d.invoiceDay!).label} at the latest (CGST Act s.34(2); earlier if the '
      "supplier's annual return is filed first).",
    );
  }
  b.writeln();
  if (d.lines.any((l) => l.photos.isNotEmpty)) {
    b.writeln(
      'Photo fingerprints (SHA-256 of each photo file). Any SHA-256 tool run on a photo you receive '
      'gives the same value if it is the file recorded. A photo sent through an app that compresses '
      'images is a different file and will not match; ask for it as a document.',
    );
    for (var i = 0; i < d.lines.length; i++) {
      for (final p in d.lines[i].photos) {
        b.writeln('  line ${i + 1}: ${p.sha256}');
      }
    }
  }
  b.writeln('Record fingerprint: ${v.fingerprint}');
  b.writeln(
    "(This claim's entry in the retailer's record. If that record is changed later, it no longer matches this value.)",
  );
  b.writeln('Times shown are from the retailer\'s phone clock.');
  b.writeln(layoutNote);
  return b.toString();
}

String _csvCell(String s) {
  // A leading = + - @ would run as a formula in a spreadsheet.
  final safe = RegExp(r'^[=+\-@]').hasMatch(s) ? "'$s" : s;
  return RegExp(r'[",\n\r]').hasMatch(safe) ? '"${safe.replaceAll('"', '""')}"' : safe;
}

/// One row per line. Money columns are in the claim's currency, two decimals,
/// no grouping, named in the header.
String claimCsv(ClaimVersion v) {
  final d = v.draft;
  final cur = d.market.currency;
  final rows = <List<String>>[
    [
      'claim',
      'invoice',
      'invoice_date',
      'delivered_on',
      'line',
      'product',
      'batch',
      'issue',
      'unit',
      'billed_qty',
      'arrived_qty',
      'claimed_qty',
      'expiry_used',
      'days_left_on_delivery',
      'rate_$cur',
      'rate_includes_${d.market.tax.toLowerCase()}',
      '${d.market.tax.toLowerCase()}_rate_pct',
      'taxable_$cur',
      '${d.market.tax.toLowerCase()}_$cur',
      'total_$cur',
      'photos',
    ],
  ];
  for (var i = 0; i < d.lines.length; i++) {
    final l = d.lines[i];
    final val = l.value;
    rows.add([
      v.id,
      d.invoiceNo.trim(),
      d.invoiceDay!.iso,
      d.deliveredOn!.iso,
      '${i + 1}',
      l.product.trim(),
      l.batch.trim(),
      l.kind.code,
      l.unit.trim(),
      '${l.invoicedQty}',
      l.receivedQty?.toString() ?? '',
      '${l.affectedQty}',
      l.expiryDay?.iso ?? '',
      l.daysLeftOn(d.deliveredOn!)?.toString() ?? '',
      d.market.plain(l.rateMinor),
      l.rateIncludesTax ? 'yes' : 'no',
      formatFixed(l.taxBp, 2, Grouping.western),
      d.market.plain(val.taxable),
      d.market.plain(val.tax),
      d.market.plain(val.total),
      l.photos.map((p) => p.sha256).join(' '),
    ]);
  }
  return '${rows.map((r) => r.map(_csvCell).join(',')).join('\n')}\n';
}

/// A file name with no personal detail in it: the claim number only.
String exportName(ClaimVersion v, String ext) => '${v.id.replaceAll('/', '-')}.$ext';
