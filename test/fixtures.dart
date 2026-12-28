import 'package:dispute_shield/domain/claim.dart';
import 'package:dispute_shield/domain/dates.dart';

/// Made-up goods and parties. Not real products, prices or companies.
ClaimLine line({
  String product = 'Tea 250g',
  IssueKind kind = IssueKind.damaged,
  String unit = 'pcs',
  int billed = 24,
  int? arrived,
  int? claimed,
  String batch = '',
  PackDate? expiry,
  PackDate? mfg,
  int? bestBefore,
  int rate = 11250,
  bool incl = false,
  int taxBp = 500,
  int? mrp,
}) => ClaimLine(
  product: product,
  kind: kind,
  unit: unit,
  invoicedQty: billed,
  receivedQty: arrived,
  affectedQty: claimed ?? (kind == IssueKind.short ? billed - (arrived ?? 0) : 1),
  batch: batch,
  expiry: expiry,
  mfg: mfg,
  bestBeforeMonths: bestBefore,
  rateMinor: rate,
  rateIncludesTax: incl,
  taxBp: taxBp,
  mrpMinor: mrp,
);

ClaimDraft draft(
  List<ClaimLine> lines, {
  Market market = Market.india,
  Day? delivered,
  Day? invoiced,
  String invoiceNo = 'INV-5512',
  String distributor = 'Example Agencies',
  int near = 60,
  int window = 3,
  String? supersedes,
  String reason = '',
}) => ClaimDraft(
  market: market,
  shopName: 'Example Kirana',
  shopTaxId: '',
  distributor: distributor,
  distributorTaxId: '',
  invoiceNo: invoiceNo,
  invoiceDay: invoiced ?? const Day(2026, 12, 27),
  deliveredOn: delivered ?? const Day(2026, 12, 28),
  nearExpiryDays: near,
  claimWindowDays: window,
  lines: lines,
  supersedes: supersedes,
  correctionReason: reason,
);

/// The worked example in the README and on the docs page, by hand:
///
/// 1. Tea 250g, short: 24 billed, 20 arrived = 4 × ₹112.50 excl. 5%
///    taxable ₹450.00, GST ₹22.50.
/// 2. Shampoo 180ml, 3 damaged × ₹148.31 incl. 18% = ₹444.93;
///    taxable 444.93 / 1.18 = 377.0593 → ₹377.06, GST ₹67.87.
/// 3. Glucose biscuit, 6 expired × ₹8.57 excl. 5% = ₹51.42,
///    GST 2.571 → ₹2.57. Expiry 30 Nov 2026, arrived 28 Dec 2026: 28 days past.
/// Total taxable ₹878.48 + GST ₹92.94 = ₹971.42.
ClaimDraft workedExample() => draft([
  line(product: 'Tea 250g', kind: IssueKind.short, billed: 24, arrived: 20, rate: 11250, taxBp: 500),
  line(
    product: 'Shampoo 180ml',
    kind: IssueKind.damaged,
    billed: 12,
    claimed: 3,
    rate: 14831,
    incl: true,
    taxBp: 1800,
    batch: 'SH2611',
  ),
  line(
    product: 'Glucose biscuit 100g',
    kind: IssueKind.expired,
    billed: 48,
    claimed: 6,
    rate: 857,
    taxBp: 500,
    batch: 'GB0526',
    expiry: const PackDate.day(Day(2026, 11, 30)),
  ),
]);

const Day today = Day(2026, 12, 28);
