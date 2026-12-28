/// The claim record: an append-only list of entries, each hashed together
/// with the one before it.
///
/// Nothing in the record is edited or deleted. A wrong claim is corrected by
/// recording a new version that names the one it replaces. Whether a claim
/// was sent, and how much the distributor has credited, is worked out by
/// replaying the entries every time; no running total is stored.
///
/// Tamper-evident, not tamper-proof: anyone with the phone can rewrite the
/// stored file, but then [verifyRecord] names the first entry that no longer
/// matches, and a recomputed chain no longer ends in the fingerprint already
/// printed on a claim that was sent.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'claim.dart';
import 'dates.dart';

/// The canonical-form tag. A future change to what is hashed gets a new tag;
/// entries already written keep hashing under the tag they carry.
const String recordVersion = 'ds1';

const String genesis = '0000000000000000000000000000000000000000000000000000000000000000';

String sha256Hex(String s) => sha256.convert(utf8.encode(s)).toString();

/// The SHA-256 of a file's raw bytes: the same value `sha256sum` prints, so the
/// distributor can check a photo with any tool.
String sha256OfBytes(List<int> bytes) => sha256.convert(bytes).toString();

/// One recorded entry. [body] is kept as the exact JSON text that was hashed,
/// so reading it back can never re-order or re-format what the hash covers.
class Entry {
  const Entry({
    required this.version,
    required this.seq,
    required this.kind,
    required this.at,
    required this.body,
    required this.prev,
    required this.hash,
  });

  final String version;
  final int seq;

  /// `claim`, `sent` or `credit`.
  final String kind;

  /// The phone clock when the entry was recorded, UTC, to the second.
  final String at;
  final String body;
  final String prev;
  final String hash;

  DateTime get recordedAt => DateTime.parse(at);
  Map<String, Object?> get data => (jsonDecode(body) as Map).cast<String, Object?>();

  static String canonical(String version, int seq, String kind, String at, String prev, String body) =>
      '$version|$seq|$kind|$at|$prev|$body';

  Map<String, Object?> toJson() => {
    'v': version,
    'seq': seq,
    'kind': kind,
    'at': at,
    'body': body,
    'prev': prev,
    'hash': hash,
  };

  static Entry fromJson(Map<String, Object?> j) => Entry(
    version: j['v'] as String,
    seq: j['seq'] as int,
    kind: j['kind'] as String,
    at: j['at'] as String,
    body: j['body'] as String,
    prev: j['prev'] as String,
    hash: j['hash'] as String,
  );
}

String _stamp(DateTime now) {
  final u = now.toUtc();
  return DateTime.utc(u.year, u.month, u.day, u.hour, u.minute, u.second).toIso8601String();
}

/// Appends an entry stamped with [now]. Returns the new list; the old one is
/// left as it was.
List<Entry> append(List<Entry> record, String kind, Map<String, Object?> data, DateTime now) {
  final prev = record.isEmpty ? genesis : record.last.hash;
  final seq = record.length + 1;
  final at = _stamp(now);
  final body = jsonEncode(data);
  final hash = sha256Hex(Entry.canonical(recordVersion, seq, kind, at, prev, body));
  return [...record, Entry(version: recordVersion, seq: seq, kind: kind, at: at, body: body, prev: prev, hash: hash)];
}

/// The result of re-walking the chain.
class ChainCheck {
  const ChainCheck(this.brokenAt, this.reason);
  const ChainCheck.intact() : brokenAt = null, reason = null;

  /// 1-based number of the first entry that does not match, or null.
  final int? brokenAt;
  final String? reason;
  bool get intact => brokenAt == null;
}

/// Recomputes every hash from the stored text and names the first entry that
/// does not match.
ChainCheck verifyRecord(List<Entry> record) {
  var prev = genesis;
  for (var i = 0; i < record.length; i++) {
    final e = record[i];
    final n = i + 1;
    if (e.version != recordVersion) {
      return ChainCheck(n, 'Entry $n uses an unknown record format "${e.version}".');
    }
    if (e.seq != n) return ChainCheck(n, 'Entry $n is out of order or one before it is missing.');
    if (e.prev != prev) return ChainCheck(n, 'Entry $n does not follow on from entry ${n - 1}.');
    final h = sha256Hex(Entry.canonical(e.version, e.seq, e.kind, e.at, e.prev, e.body));
    if (h != e.hash) return ChainCheck(n, 'Entry $n was changed after it was recorded.');
    prev = e.hash;
  }
  return const ChainCheck.intact();
}

/// One recorded version of a claim.
class ClaimVersion {
  const ClaimVersion({
    required this.id,
    required this.number,
    required this.version,
    required this.draft,
    required this.entry,
  });

  /// `DS-0007/v2`.
  final String id;

  /// `DS-0007`: the same for every version of one claim.
  final String number;
  final int version;
  final ClaimDraft draft;
  final Entry entry;

  DateTime get recordedAt => entry.recordedAt;
  String get fingerprint => entry.hash;
}

/// A claim marked as sent by the retailer. The app sends nothing itself.
class SentMark {
  const SentMark({required this.claimId, required this.on, required this.how, required this.entry});
  final String claimId;
  final Day on;
  final String how;
  final Entry entry;
}

/// A credit note the distributor issued against a claim.
class CreditNote {
  const CreditNote({
    required this.number,
    required this.on,
    required this.amountMinor,
    required this.claimId,
    required this.entry,
  });
  final String number;
  final Day on;
  final int amountMinor;
  final String claimId;
  final Entry entry;
}

enum CaseState { prepared, resendNeeded, sent, partCredited, credited, overCredited }

/// Everything recorded about one claim, all its versions together.
class ClaimCase {
  ClaimCase(this.number);

  final String number;
  final List<ClaimVersion> versions = [];
  final List<SentMark> sent = [];
  final List<CreditNote> credits = [];

  ClaimVersion get current => versions.last;
  Market get market => current.draft.market;
  int get claimed => current.draft.total;
  int get credited => credits.fold(0, (s, c) => s + c.amountMinor);

  /// Claimed − credited. Negative when the distributor credited more.
  int get outstanding => claimed - credited;

  List<SentMark> sentOf(String id) => [
    for (final s in sent)
      if (s.claimId == id) s,
  ];
  bool get currentSent => sentOf(current.id).isNotEmpty;
  bool get earlierVersionSent => sent.any((s) => s.claimId != current.id);

  /// The distributor was sent an older version and not this one, whatever
  /// has been credited since.
  bool get resendNeeded => earlierVersionSent && !currentSent;

  CaseState get state {
    if (credits.isNotEmpty) {
      if (outstanding == 0) return CaseState.credited;
      return outstanding < 0 ? CaseState.overCredited : CaseState.partCredited;
    }
    if (currentSent) return CaseState.sent;
    return earlierVersionSent ? CaseState.resendNeeded : CaseState.prepared;
  }

  /// A plain sentence; never "settled" unless the full amount is credited.
  String get stateLabel {
    final m = market;
    final label = switch (state) {
      CaseState.prepared => 'Prepared, not marked as sent',
      CaseState.resendNeeded => 'Corrected after sending: the distributor has an older version',
      CaseState.sent => 'Marked as sent on ${sentOf(current.id).last.on.label}, no credit note yet',
      CaseState.partCredited =>
        'Credited ${m.money(credited)} of ${m.money(claimed)}: ${m.money(outstanding)} still owed',
      CaseState.credited => 'Credited in full (${m.money(credited)})',
      CaseState.overCredited => 'Credited ${m.money(-outstanding)} more than claimed',
    };
    // With a credit the state names the money; the resend must still show.
    return state != CaseState.resendNeeded && resendNeeded
        ? '$label. Corrected after sending: the distributor has an older version'
        : label;
  }
}

/// Replays the record into claims, newest first. Throws [FormatException] if
/// an entry refers to a claim that is not in the record.
List<ClaimCase> replay(List<Entry> record, {Map<String, String> photoPaths = const {}}) {
  final byNumber = <String, ClaimCase>{};
  final numberOf = <String, String>{};
  for (final e in record) {
    final d = e.data;
    switch (e.kind) {
      case 'claim':
        final draft = ClaimDraft.fromJson((d['claim'] as Map).cast<String, Object?>(), photoPaths: photoPaths);
        final number = d['number'] as String;
        final c = byNumber.putIfAbsent(number, () => ClaimCase(number));
        final v = ClaimVersion(
          id: d['id'] as String,
          number: number,
          version: d['version'] as int,
          draft: draft,
          entry: e,
        );
        c.versions.add(v);
        numberOf[v.id] = number;
      case 'sent':
        final id = d['claimId'] as String;
        final c = byNumber[numberOf[id]];
        if (c == null) throw FormatException('entry ${e.seq} marks unknown claim $id as sent');
        c.sent.add(SentMark(claimId: id, on: Day.fromIso(d['on'])!, how: d['how'] as String, entry: e));
      case 'credit':
        final id = d['claimId'] as String;
        final c = byNumber[numberOf[id]];
        if (c == null) throw FormatException('entry ${e.seq} credits unknown claim $id');
        c.credits.add(
          CreditNote(
            number: d['number'] as String,
            on: Day.fromIso(d['on'])!,
            amountMinor: d['amountMinor'] as int,
            claimId: id,
            entry: e,
          ),
        );
      default:
        throw FormatException('entry ${e.seq} has unknown kind ${e.kind}');
    }
  }
  final list = byNumber.values.toList();
  list.sort((a, b) => b.versions.first.entry.seq.compareTo(a.versions.first.entry.seq));
  return list;
}

/// Records a new claim, or a correction of [ClaimDraft.supersedes]. Throws
/// [StateError] when the draft has a blocking problem or corrects anything but
/// the latest version of an existing claim.
List<Entry> recordClaim(List<Entry> record, ClaimDraft draft, DateTime now) {
  final problems = draft.check(today: Day.of(now)).problems;
  if (problems.isNotEmpty) throw StateError(problems.join(' '));
  final cases = replay(record);
  String number;
  int version;
  if (draft.supersedes == null) {
    number = 'DS-${(cases.length + 1).toString().padLeft(4, '0')}';
    version = 1;
  } else {
    final c = cases.where((c) => c.versions.any((v) => v.id == draft.supersedes)).firstOrNull;
    if (c == null) throw StateError('No claim ${draft.supersedes} to correct.');
    if (c.current.id != draft.supersedes) {
      throw StateError('${draft.supersedes} was already corrected by ${c.current.id}. Correct that one.');
    }
    number = c.number;
    version = c.current.version + 1;
  }
  return append(record, 'claim', {
    'id': '$number/v$version',
    'number': number,
    'version': version,
    'claim': draft.toJson(),
  }, now);
}

/// Records that the retailer sent [claimId] themselves. Only the latest
/// version can be marked; an older one is already out of date.
List<Entry> recordSent(
  List<Entry> record,
  String claimId, {
  required Day on,
  required String how,
  required DateTime now,
}) {
  final c = replay(record).where((c) => c.versions.any((v) => v.id == claimId)).firstOrNull;
  if (c == null) throw StateError('No claim $claimId.');
  if (c.current.id != claimId) throw StateError('$claimId was corrected by ${c.current.id}. Send that one.');
  if (on.isAfter(Day.of(now))) throw StateError('The day sent cannot be after today.');
  final del = c.current.draft.deliveredOn!;
  if (on.isBefore(del)) throw StateError('The day sent cannot be before the delivery on ${del.label}.');
  return append(record, 'sent', {'claimId': claimId, 'on': on.iso, 'how': how.trim()}, now);
}

/// Records a credit note received against a claim.
List<Entry> recordCredit(
  List<Entry> record,
  String claimId, {
  required String number,
  required Day on,
  required int amountMinor,
  required DateTime now,
}) {
  final c = replay(record).where((c) => c.versions.any((v) => v.id == claimId)).firstOrNull;
  if (c == null) throw StateError('No claim $claimId.');
  if (number.trim().isEmpty) throw StateError('Type the credit note number.');
  if (amountMinor <= 0) throw StateError('The credit note amount must be more than zero.');
  if (on.isAfter(Day.of(now))) throw StateError('The credit note date cannot be after today.');
  final inv = c.current.draft.invoiceDay!;
  if (on.isBefore(inv)) throw StateError('The credit note date cannot be before the invoice date ${inv.label}.');
  if (c.credits.any((x) => looseKey(x.number) == looseKey(number))) {
    throw StateError('Credit note ${number.trim()} is already recorded on ${c.number}.');
  }
  return append(record, 'credit', {
    'claimId': claimId,
    'number': number.trim(),
    'on': on.iso,
    'amountMinor': amountMinor,
  }, now);
}

/// Other claims on the same distributor's invoice, matched loosely, so the
/// same goods are not claimed twice by mistake.
List<ClaimCase> sameInvoice(List<ClaimCase> cases, ClaimDraft d) => [
  for (final c in cases)
    if (c.number != _numberOf(cases, d.supersedes) &&
        looseKey(c.current.draft.invoiceNo) == looseKey(d.invoiceNo) &&
        looseKey(c.current.draft.distributor) == looseKey(d.distributor))
      c,
];

String? _numberOf(List<ClaimCase> cases, String? id) {
  if (id == null) return null;
  for (final c in cases) {
    if (c.versions.any((v) => v.id == id)) return c.number;
  }
  return null;
}
