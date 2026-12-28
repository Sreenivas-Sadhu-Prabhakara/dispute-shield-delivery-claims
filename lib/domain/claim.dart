/// A delivery claim: what was wrong with which goods on which invoice, and
/// what it is worth at the rate the distributor billed.
///
/// Every amount is an `int` of paise or centavos; nothing here is a `double`.
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'dates.dart';
import 'numbers.dart';

/// Where the shop trades. Fixes the currency, the tax's name and the digit
/// grouping. Each claim keeps its own copy, so changing the setting later
/// never re-prices an old claim.
enum Market {
  india('IN', '₹', 'INR', Grouping.indian, 'GST', 'GSTIN'),
  philippines('PH', '₱', 'PHP', Grouping.western, 'VAT', 'TIN');

  const Market(this.code, this.symbol, this.currency, this.grouping, this.tax, this.taxId);
  final String code;
  final String symbol;
  final String currency;
  final Grouping grouping;
  final String tax;
  final String taxId;

  static Market? fromCode(Object? c) {
    for (final m in values) {
      if (m.code == c) return m;
    }
    return null;
  }

  /// `₹1,23,456.50`.
  String money(int minor) =>
      minor < 0 ? '−$symbol${formatFixed(-minor, 2, grouping)}' : '$symbol${formatFixed(minor, 2, grouping)}';

  /// The same, without the symbol, for a CSV column whose header names it.
  String plain(int minor) => formatFixed(minor, 2, grouping).replaceAll(',', '');

  Parsed parseMoney(String s) => parseFixed(s, 2, max: maxRateMinor);
}

/// Largest unit rate a field accepts: 99,99,999.99.
const int maxRateMinor = 999999999;

/// Largest quantity a field accepts.
const int maxQty = 999999;

/// Largest tax rate a field accepts, in basis points (100% = 10000).
const int maxTaxBp = 10000;

String taxRateLabel(int bp) => '${formatFixed(bp, 2, Grouping.western, trim: true)}%';

/// What was wrong with the goods.
enum IssueKind {
  short('short', 'Short supplied', 'Fewer units arrived than the invoice bills'),
  damaged('damaged', 'Damaged', 'Arrived broken, crushed, leaking or torn'),
  expired('expired', 'Expired', 'Past its expiry or best-before date on the day it arrived'),
  nearExpiry('near', 'Near expiry', "Arrived with less shelf life left than your distributor's terms allow"),
  wrongItem('wrong', 'Wrong item', 'A different product or variant arrived than the one billed');

  const IssueKind(this.code, this.label, this.hint);
  final String code;
  final String label;
  final String hint;

  bool get needsExpiry => this == expired || this == nearExpiry;

  static IssueKind? fromCode(Object? c) {
    for (final k in values) {
      if (k.code == c) return k;
    }
    return null;
  }
}

/// A photo taken in the app, known by the SHA-256 of its bytes.
class PhotoRef {
  const PhotoRef({required this.sha256, required this.takenAt, this.path});

  final String sha256;

  /// The phone clock when the camera returned the photo. The phone's own
  /// clock: it shows when the app saw the photo, and is not proof of the time.
  final DateTime takenAt;

  /// Where this phone keeps the file. Not part of the hashed record: the
  /// fingerprint is what ties the photo to the claim.
  final String? path;

  Map<String, Object?> toJson() => {'sha256': sha256, 'takenAt': takenAt.toUtc().toIso8601String()};

  static PhotoRef fromJson(Map<String, Object?> j, {String? path}) =>
      PhotoRef(sha256: j['sha256'] as String, takenAt: DateTime.parse(j['takenAt'] as String), path: path);
}

/// How much shelf life the goods had on the day they arrived.
enum Shelf { expired, near, ok, unknown }

/// One problem with one product on the invoice.
class ClaimLine {
  const ClaimLine({
    required this.product,
    required this.kind,
    required this.unit,
    required this.invoicedQty,
    required this.affectedQty,
    required this.rateMinor,
    required this.rateIncludesTax,
    required this.taxBp,
    this.receivedQty,
    this.batch = '',
    this.expiry,
    this.mfg,
    this.bestBeforeMonths,
    this.mrpMinor,
    this.photos = const [],
    this.note = '',
  });

  final String product;
  final IssueKind kind;

  /// The unit the invoice bills in, and the rate is per: `pcs`, `case of 24`.
  final String unit;

  /// Units of this product the invoice bills.
  final int invoicedQty;

  /// Units counted at the door. Only for a short supply.
  final int? receivedQty;

  /// Units claimed. For a short supply this is always invoiced − received.
  final int affectedQty;

  final String batch;
  final PackDate? expiry;
  final PackDate? mfg;
  final int? bestBeforeMonths;

  /// The rate per unit as billed on the invoice, after any discount.
  final int rateMinor;

  /// Whether [rateMinor] already includes the tax. Asked, never assumed.
  final bool rateIncludesTax;

  /// The tax rate printed on the invoice line, in basis points (18% = 1800).
  final int taxBp;

  final int? mrpMinor;
  final List<PhotoRef> photos;
  final String note;

  /// The expiry day the claim is judged against: the printed expiry, or the
  /// manufacture date plus the best-before months. Both are read at their
  /// latest possible day when only a month is printed.
  Day? get expiryDay {
    if (expiry != null) return expiry!.latest;
    if (mfg != null && bestBeforeMonths != null) return addMonths(mfg!.latest, bestBeforeMonths!);
    return null;
  }

  /// Days of shelf life left on [deliveredOn]: negative once expired, 0 on the
  /// expiry day itself (still within date).
  int? daysLeftOn(Day deliveredOn) {
    final e = expiryDay;
    return e == null ? null : deliveredOn.daysUntil(e);
  }

  Shelf shelfOn(Day deliveredOn, int nearExpiryDays) {
    final left = daysLeftOn(deliveredOn);
    if (left == null) return Shelf.unknown;
    if (left < 0) return Shelf.expired;
    if (left <= nearExpiryDays) return Shelf.near;
    return Shelf.ok;
  }

  LineValue get value => LineValue.of(affectedQty, rateMinor, rateIncludesTax, taxBp);

  Map<String, Object?> toJson() => {
    'product': product,
    'kind': kind.code,
    'unit': unit,
    'invoicedQty': invoicedQty,
    'receivedQty': receivedQty,
    'affectedQty': affectedQty,
    'batch': batch,
    'expiry': expiry?.canonical,
    'mfg': mfg?.canonical,
    'bestBeforeMonths': bestBeforeMonths,
    'rateMinor': rateMinor,
    'rateIncludesTax': rateIncludesTax,
    'taxBp': taxBp,
    'mrpMinor': mrpMinor,
    'photos': [for (final p in photos) p.toJson()],
    'note': note,
  };

  static ClaimLine fromJson(Map<String, Object?> j, {Map<String, String> photoPaths = const {}}) {
    final kind = IssueKind.fromCode(j['kind']);
    if (kind == null) throw FormatException('unknown issue kind ${j['kind']}');
    return ClaimLine(
      product: j['product'] as String,
      kind: kind,
      unit: j['unit'] as String,
      invoicedQty: j['invoicedQty'] as int,
      receivedQty: j['receivedQty'] as int?,
      affectedQty: j['affectedQty'] as int,
      batch: j['batch'] as String,
      expiry: PackDate.fromCanonical(j['expiry']),
      mfg: PackDate.fromCanonical(j['mfg']),
      bestBeforeMonths: j['bestBeforeMonths'] as int?,
      rateMinor: j['rateMinor'] as int,
      rateIncludesTax: j['rateIncludesTax'] as bool,
      taxBp: j['taxBp'] as int,
      mrpMinor: j['mrpMinor'] as int?,
      photos: [
        for (final p in (j['photos'] as List).cast<Map<String, Object?>>())
          PhotoRef.fromJson(p, path: photoPaths[p['sha256']]),
      ],
      note: j['note'] as String,
    );
  }
}

/// A line's worth, split into taxable value and tax the way a credit note
/// shows it.
///
/// Rounding: once per line, half away from zero, to a whole paisa or
/// centavo. With a tax-inclusive rate the taxable value is backed out as
/// amount × 100 / (100 + rate) and the tax is the remainder, so the two always
/// add up to exactly the amount the distributor billed.
class LineValue {
  const LineValue(this.taxable, this.tax);

  factory LineValue.of(int qty, int rate, bool includesTax, int taxBp) {
    final amount = qty * rate;
    if (includesTax) {
      final taxable = mulDivRound(amount, 10000, 10000 + taxBp);
      return LineValue(taxable, amount - taxable);
    }
    return LineValue(amount, mulDivRound(amount, taxBp, 10000));
  }

  final int taxable;
  final int tax;
  int get total => taxable + tax;
}

/// Lower-cases and drops spaces and punctuation, so "Parle-G 100g" and
/// "parle g 100 G" are seen as one product.
String looseKey(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

/// A message about a line or the claim. [line] is 1-based, or null for the
/// claim as a whole.
class Finding {
  const Finding(this.line, this.text);
  final int? line;
  final String text;
  @override
  String toString() => line == null ? text : 'Line $line: $text';
}

/// Checks one line against its own figures and dates. Problems block saving;
/// warnings are shown on the claim screen and do not.
({List<String> problems, List<String> warnings}) checkLine(
  ClaimLine l, {
  required Day deliveredOn,
  required int nearExpiryDays,
  required Market market,
}) {
  final p = <String>[];
  final w = <String>[];
  if (l.product.trim().isEmpty) p.add('Name the product.');
  if (l.unit.trim().isEmpty) p.add('Say what unit the invoice bills in.');
  if (l.invoicedQty <= 0) p.add('Billed quantity must be at least 1.');
  if (l.kind == IssueKind.short) {
    final r = l.receivedQty;
    if (r == null) {
      p.add('Type how many arrived.');
    } else if (r >= l.invoicedQty) {
      p.add('$r arrived of ${l.invoicedQty} billed: nothing is short.');
    } else if (l.affectedQty != l.invoicedQty - r) {
      p.add('Short quantity must be billed − arrived = ${l.invoicedQty - r}.');
    }
  } else {
    if (l.affectedQty <= 0) p.add('Claim at least 1 unit.');
    if (l.affectedQty > l.invoicedQty) {
      p.add('${l.affectedQty} claimed is more than the ${l.invoicedQty} billed.');
    }
  }
  if (l.rateMinor <= 0) p.add('Type the rate per unit from the invoice.');
  if (l.taxBp < 0 || l.taxBp > maxTaxBp) p.add('The ${market.tax} rate must be 0 to 100%.');

  final mrp = l.mrpMinor;
  if (mrp != null && l.rateMinor > 0) {
    final perUnitWithTax = LineValue.of(1, l.rateMinor, l.rateIncludesTax, l.taxBp).total;
    if (l.rateMinor == mrp) {
      w.add(
        'The rate typed equals the MRP. Distributors credit at the rate they billed '
        '(after discount), not at MRP. Check the invoice.',
      );
    } else if (perUnitWithTax > mrp) {
      w.add(
        'The billed rate with ${market.tax} (${market.money(perUnitWithTax)}) is above the MRP '
        '(${market.money(mrp)}). Check the rate, the tax rate and the inclusive/exclusive choice.',
      );
    }
  }

  if (l.mfg != null && l.expiry != null && l.expiry!.latest.isBefore(l.mfg!.latest)) {
    p.add('The expiry date is before the manufacture date.');
  }
  if (l.mfg != null && l.mfg!.latest.isAfter(deliveredOn) && !l.mfg!.monthOnly) {
    p.add('The manufacture date is after the delivery date.');
  }
  if (l.mfg != null && l.expiry == null && l.bestBeforeMonths == null && l.kind.needsExpiry) {
    p.add('With a manufacture date, also type the best-before months printed on the pack.');
  }
  if (l.bestBeforeMonths != null && (l.bestBeforeMonths! < 1 || l.bestBeforeMonths! > 120)) {
    p.add('Best-before months must be 1 to 120.');
  }

  if (l.kind.needsExpiry) {
    if (l.batch.trim().isEmpty) p.add('Type the batch number printed on the pack.');
    final left = l.daysLeftOn(deliveredOn);
    if (left == null) {
      p.add('Type the expiry date, or the manufacture date and best-before months.');
    } else {
      final e = l.expiryDay!;
      final shelf = l.shelfOn(deliveredOn, nearExpiryDays);
      if (l.kind == IssueKind.expired && shelf != Shelf.expired) {
        p.add(
          'Not expired: it is good until ${e.label}, ${_days(left)} after the delivery on '
          '${deliveredOn.label}. Choose "Near expiry" if your distributor accepts it.',
        );
      }
      if (l.kind == IssueKind.nearExpiry) {
        if (shelf == Shelf.expired) {
          p.add('Already expired on delivery (${e.label}). Choose "Expired".');
        } else if (shelf == Shelf.ok) {
          p.add(
            '${_days(left)} of shelf life left on delivery, more than the $nearExpiryDays-day '
            'near-expiry window set for this claim.',
          );
        }
      }
      if (l.expiry?.monthOnly ?? (l.mfg?.monthOnly ?? false)) {
        w.add('Only a month is printed, so it is read as that month\'s last day (${e.label}).');
      }
    }
  }
  return (problems: p, warnings: w);
}

String _days(int n) => n == 1 ? '1 day' : '$n days';

/// Everything typed for one claim, before it is recorded.
class ClaimDraft {
  const ClaimDraft({
    required this.market,
    required this.shopName,
    required this.shopTaxId,
    required this.distributor,
    required this.distributorTaxId,
    required this.invoiceNo,
    required this.invoiceDay,
    required this.deliveredOn,
    required this.nearExpiryDays,
    required this.claimWindowDays,
    required this.lines,
    this.salesman = '',
    this.note = '',
    this.supersedes,
    this.correctionReason = '',
  });

  final Market market;
  final String shopName;
  final String shopTaxId;
  final String distributor;
  final String distributorTaxId;
  final String salesman;
  final String invoiceNo;
  final Day? invoiceDay;

  /// The day the goods arrived, as the retailer states it. Kept apart from
  /// the moment the claim is recorded, which the phone clock stamps.
  final Day? deliveredOn;

  /// From the distributor's own terms; kept with the claim.
  final int nearExpiryDays;
  final int claimWindowDays;
  final List<ClaimLine> lines;
  final String note;

  /// The claim id this one corrects, or null for a new claim.
  final String? supersedes;
  final String correctionReason;

  Map<String, Object?> toJson() => {
    'market': market.code,
    'shopName': shopName,
    'shopTaxId': shopTaxId,
    'distributor': distributor,
    'distributorTaxId': distributorTaxId,
    'salesman': salesman,
    'invoiceNo': invoiceNo,
    'invoiceDay': invoiceDay?.iso,
    'deliveredOn': deliveredOn?.iso,
    'nearExpiryDays': nearExpiryDays,
    'claimWindowDays': claimWindowDays,
    'lines': [for (final l in lines) l.toJson()],
    'note': note,
    'supersedes': supersedes,
    'correctionReason': correctionReason,
  };

  static ClaimDraft fromJson(Map<String, Object?> j, {Map<String, String> photoPaths = const {}}) {
    final market = Market.fromCode(j['market']);
    if (market == null) throw FormatException('unknown market ${j['market']}');
    return ClaimDraft(
      market: market,
      shopName: j['shopName'] as String,
      shopTaxId: j['shopTaxId'] as String,
      distributor: j['distributor'] as String,
      distributorTaxId: j['distributorTaxId'] as String,
      salesman: j['salesman'] as String,
      invoiceNo: j['invoiceNo'] as String,
      invoiceDay: Day.fromIso(j['invoiceDay']),
      deliveredOn: Day.fromIso(j['deliveredOn']),
      nearExpiryDays: j['nearExpiryDays'] as int,
      claimWindowDays: j['claimWindowDays'] as int,
      lines: [
        for (final l in (j['lines'] as List).cast<Map<String, Object?>>())
          ClaimLine.fromJson(l, photoPaths: photoPaths),
      ],
      note: j['note'] as String,
      supersedes: j['supersedes'] as String?,
      correctionReason: j['correctionReason'] as String,
    );
  }

  /// Taxable value and tax for each tax rate, highest rate first: the figures
  /// the distributor's credit note has to show.
  List<({int taxBp, int taxable, int tax})> byTaxRate() {
    final m = <int, (int, int)>{};
    for (final l in lines) {
      final v = l.value;
      final cur = m[l.taxBp] ?? (0, 0);
      m[l.taxBp] = (cur.$1 + v.taxable, cur.$2 + v.tax);
    }
    final keys = m.keys.toList()..sort((a, b) => b.compareTo(a));
    return [for (final k in keys) (taxBp: k, taxable: m[k]!.$1, tax: m[k]!.$2)];
  }

  int get taxable => lines.fold(0, (s, l) => s + l.value.taxable);
  int get tax => lines.fold(0, (s, l) => s + l.value.tax);
  int get total => taxable + tax;

  /// Everything that stops this claim being recorded, and everything the
  /// retailer should see before sending it. [today] is the phone's day at the
  /// moment of checking.
  ({List<Finding> problems, List<Finding> warnings}) check({required Day today}) {
    final p = <Finding>[];
    final w = <Finding>[];
    if (distributor.trim().isEmpty) p.add(const Finding(null, 'Name the distributor.'));
    if (invoiceNo.trim().isEmpty) p.add(const Finding(null, 'Type the invoice number.'));
    if (invoiceDay == null) p.add(const Finding(null, 'Type the invoice date.'));
    if (deliveredOn == null) p.add(const Finding(null, 'Type the day the goods arrived.'));
    if (supersedes != null && correctionReason.trim().isEmpty) {
      p.add(const Finding(null, 'Say why the claim is being corrected.'));
    }
    if (nearExpiryDays < 0 || nearExpiryDays > 3650) {
      p.add(const Finding(null, "Type the near-expiry window from your distributor's terms (0 to 3650 days)."));
    }
    if (claimWindowDays < 0 || claimWindowDays > 3650) {
      p.add(const Finding(null, "Type the claim window from your distributor's terms (0 to 3650 days)."));
    }
    final del = deliveredOn;
    if (del != null && del.isAfter(today)) {
      p.add(Finding(null, 'The delivery day ${del.label} is after today (${today.label}).'));
    }
    if (del != null && invoiceDay != null && invoiceDay!.isAfter(del)) {
      p.add(Finding(null, 'The invoice date ${invoiceDay!.label} is after the delivery on ${del.label}.'));
    }
    if (lines.isEmpty) p.add(const Finding(null, 'Add at least one line.'));
    if (del == null) return (problems: p, warnings: w);

    for (var i = 0; i < lines.length; i++) {
      final r = checkLine(lines[i], deliveredOn: del, nearExpiryDays: nearExpiryDays, market: market);
      p.addAll(r.problems.map((t) => Finding(i + 1, t)));
      w.addAll(r.warnings.map((t) => Finding(i + 1, t)));
    }

    // The same goods claimed twice: one product and batch across lines, read
    // loosely, may not claim more units than the invoice bills.
    final groups = <String, List<int>>{};
    for (var i = 0; i < lines.length; i++) {
      final k = '${looseKey(lines[i].product)}|${looseKey(lines[i].batch)}';
      if (looseKey(lines[i].product).isEmpty) continue;
      groups.putIfAbsent(k, () => []).add(i);
    }
    for (final idx in groups.values.where((g) => g.length > 1)) {
      final names = {for (final i in idx) lines[i].product.trim()};
      final where = idx.map((i) => i + 1).join(', ');
      if (names.length > 1) {
        w.add(Finding(null, 'Lines $where are read as one product: ${names.map((n) => '"$n"').join(' and ')}.'));
      }
      final billed = {for (final i in idx) lines[i].invoicedQty};
      if (billed.length > 1) {
        p.add(
          Finding(
            null,
            'Lines $where are the same product but give different billed quantities (${billed.join(', ')}).',
          ),
        );
      } else {
        final claimed = idx.fold(0, (s, i) => s + lines[i].affectedQty);
        if (claimed > billed.single) {
          p.add(Finding(null, 'Lines $where claim $claimed units together, more than the ${billed.single} billed.'));
        }
      }
    }
    // A short line with no batch and a batch line of the same product may
    // describe the same packs.
    final byProduct = <String, List<int>>{};
    for (var i = 0; i < lines.length; i++) {
      final k = looseKey(lines[i].product);
      if (k.isNotEmpty) byProduct.putIfAbsent(k, () => []).add(i);
    }
    for (final idx in byProduct.values) {
      final batches = {for (final i in idx) looseKey(lines[i].batch)};
      if (batches.length > 1 && batches.contains('')) {
        w.add(
          Finding(
            null,
            'Lines ${idx.map((i) => i + 1).join(', ')} are one product, some with a batch and some without. Check no pack is counted twice.',
          ),
        );
      }
    }

    final late = del.daysUntil(today);
    if (late > claimWindowDays) {
      w.add(
        Finding(
          null,
          'Recorded $late days after delivery. The claim window set for this claim is $claimWindowDays days.',
        ),
      );
    }
    if (market == Market.india && invoiceDay != null) {
      final limit = gstCreditNoteLimit(invoiceDay!);
      if (today.isAfter(limit)) {
        w.add(
          Finding(
            null,
            'Past ${limit.label}, the CGST Act s.34(2) last date for a GST credit note on this invoice. Ask the distributor how it will settle.',
          ),
        );
      }
    }
    return (problems: p, warnings: w);
  }
}
