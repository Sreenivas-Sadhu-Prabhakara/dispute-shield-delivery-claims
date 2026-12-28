import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../data/evidence.dart';
import '../domain/claim.dart';
import '../domain/dates.dart';
import '../domain/document.dart' show shelfText;
import '../domain/numbers.dart';
import 'common.dart';

/// Opens the line editor and returns the finished line, or null.
Future<ClaimLine?> editLine(
  BuildContext context, {
  required Market market,
  required Day? deliveredOn,
  required int? nearExpiryDays,
  ClaimLine? initial,
}) => Navigator.of(context).push<ClaimLine>(
  MaterialPageRoute(
    builder: (_) =>
        LineEditor(market: market, deliveredOn: deliveredOn, nearExpiryDays: nearExpiryDays, initial: initial),
  ),
);

/// One problem with one product: what, how many, which batch, at what rate,
/// with a photo.
class LineEditor extends StatefulWidget {
  const LineEditor({
    required this.market,
    required this.deliveredOn,
    required this.nearExpiryDays,
    this.initial,
    super.key,
  });
  final Market market;
  final Day? deliveredOn;
  final int? nearExpiryDays;
  final ClaimLine? initial;

  @override
  State<LineEditor> createState() => _LineEditorState();
}

class _LineEditorState extends State<LineEditor> {
  late IssueKind? _kind = widget.initial?.kind;
  late bool? _incl = widget.initial?.rateIncludesTax;
  late final List<PhotoRef> _photos = [...?widget.initial?.photos];
  bool _busy = false;

  late final _product = TextEditingController(text: widget.initial?.product ?? '');
  late final _unit = TextEditingController(text: widget.initial?.unit ?? 'pcs');
  late final _billed = TextEditingController(text: widget.initial?.invoicedQty.toString() ?? '');
  late final _arrived = TextEditingController(text: widget.initial?.receivedQty?.toString() ?? '');
  late final _claimed = TextEditingController(
    text: widget.initial == null || widget.initial!.kind == IssueKind.short
        ? ''
        : widget.initial!.affectedQty.toString(),
  );
  late final _batch = TextEditingController(text: widget.initial?.batch ?? '');
  late final _expiry = TextEditingController(text: _packInput(widget.initial?.expiry));
  late final _mfg = TextEditingController(text: _packInput(widget.initial?.mfg));
  late final _bestBefore = TextEditingController(text: widget.initial?.bestBeforeMonths?.toString() ?? '');
  late final _rate = TextEditingController(text: widget.initial == null ? '' : _money(widget.initial!.rateMinor));
  late final _tax = TextEditingController(
    text: widget.initial == null ? '' : formatFixed(widget.initial!.taxBp, 2, Grouping.western, trim: true),
  );
  late final _mrp = TextEditingController(
    text: widget.initial?.mrpMinor == null ? '' : _money(widget.initial!.mrpMinor!),
  );
  late final _note = TextEditingController(text: widget.initial?.note ?? '');

  static String _money(int m) => formatFixed(m, 2, Grouping.western).replaceAll(',', '');
  static String _packInput(PackDate? p) {
    if (p == null) return '';
    if (p.monthOnly) return '${p.month.toString().padLeft(2, '0')}/${p.year}';
    return dayInput(p.latest);
  }

  @override
  void dispose() {
    for (final c in [
      _product,
      _unit,
      _billed,
      _arrived,
      _claimed,
      _batch,
      _expiry,
      _mfg,
      _bestBefore,
      _rate,
      _tax,
      _mrp,
      _note,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  /// The line as typed so far, or the reasons it cannot be built yet.
  ({ClaimLine? line, List<String> missing}) _build() {
    final m = widget.market;
    final missing = <String>[];
    final kind = _kind;
    if (kind == null) missing.add('Choose what was wrong.');
    final billed = readCount(_billed, maxQty);
    final arrived = readCount(_arrived, maxQty);
    final claimed = readCount(_claimed, maxQty);
    final rate = m.parseMoney(_rate.text);
    final tax = parseFixed(_tax.text, 2, max: maxTaxBp);
    final mrp = m.parseMoney(_mrp.text);
    final expiry = parsePackDate(_expiry.text);
    final mfg = parsePackDate(_mfg.text);
    final bb = readCount(_bestBefore, 120);
    if (billed.value == null) missing.add('Type the quantity billed on the invoice.');
    if (kind == IssueKind.short && arrived.value == null) missing.add('Type how many arrived.');
    if (kind != null && kind != IssueKind.short && claimed.value == null) missing.add('Type how many units you claim.');
    if (rate.value == null) missing.add('Type the rate per unit from the invoice.');
    if (_incl == null) missing.add('Say whether the rate includes ${m.tax}.');
    if (tax.value == null) missing.add('Type the ${m.tax} rate printed on the invoice (0 if none).');
    for (final e in [
      billed.error,
      arrived.error,
      claimed.error,
      rate.error,
      tax.error,
      mrp.error,
      expiry.error,
      mfg.error,
      bb.error,
    ]) {
      if (e != null && kind != null) missing.add(e);
    }
    if (missing.isNotEmpty || kind == null) return (line: null, missing: missing);
    final isShort = kind == IssueKind.short;
    return (
      line: ClaimLine(
        product: _product.text.trim(),
        kind: kind,
        unit: _unit.text.trim(),
        invoicedQty: billed.value!,
        // Only the field the chosen issue uses is kept; a count typed for
        // another issue never rides along.
        receivedQty: isShort ? arrived.value : null,
        affectedQty: isShort ? billed.value! - arrived.value! : claimed.value!,
        batch: _batch.text.trim(),
        expiry: expiry.value,
        mfg: mfg.value,
        bestBeforeMonths: mfg.value == null ? null : bb.value,
        rateMinor: rate.value!,
        rateIncludesTax: _incl!,
        taxBp: tax.value!,
        mrpMinor: mrp.value,
        photos: List.unmodifiable(_photos),
        note: _note.text.trim(),
      ),
      missing: const <String>[],
    );
  }

  Future<void> _takePhoto() async {
    setState(() => _busy = true);
    final store = AppScope.read(context);
    try {
      final p = await AppScope.evidenceOf(context).takePhoto(store.now);
      if (p != null && mounted) setState(() => _photos.add(p));
    } on EvidenceUnavailable catch (e) {
      if (mounted) say(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.market;
    final t = Theme.of(context).textTheme;
    final built = _build();
    final line = built.line;
    final del = widget.deliveredOn;
    final near = widget.nearExpiryDays;
    final checked = line == null || del == null || near == null
        ? null
        : checkLine(line, deliveredOn: del, nearExpiryDays: near, market: m);
    final ready = line != null && checked != null && checked.problems.isEmpty;
    void changed([Object? _]) => setState(() {});

    return Scaffold(
      appBar: AppBar(title: Text(widget.initial == null ? 'Add a line' : 'Change the line')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            Text('What was wrong?', style: t.titleMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final k in IssueKind.values)
                  ChoiceChip(label: Text(k.label), selected: _kind == k, onSelected: (_) => setState(() => _kind = k)),
              ],
            ),
            if (_kind != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_kind!.hint)),
            const SectionTitle('Goods'),
            Field(label: 'Product, as on the invoice', controller: _product, onChanged: changed),
            Field(
              label: 'Unit the invoice bills in',
              controller: _unit,
              hint: 'pcs, case of 24, kg',
              onChanged: changed,
            ),
            Field(
              label: 'Quantity billed on the invoice',
              controller: _billed,
              keyboard: numberKeys,
              onChanged: changed,
              error: readCount(_billed, maxQty).error,
            ),
            if (_kind == IssueKind.short) ...[
              Field(
                label: 'Quantity that arrived (counted)',
                controller: _arrived,
                keyboard: numberKeys,
                onChanged: changed,
                error: readCount(_arrived, maxQty).error,
              ),
              if (readCount(_billed, maxQty).value != null && readCount(_arrived, maxQty).value != null)
                Text(
                  'Short: ${readCount(_billed, maxQty).value! - readCount(_arrived, maxQty).value!} (billed − arrived)',
                  style: t.titleMedium,
                ),
            ] else if (_kind != null)
              Field(
                label: 'Quantity you claim',
                controller: _claimed,
                keyboard: numberKeys,
                onChanged: changed,
                error: readCount(_claimed, maxQty).error,
              ),
            const SectionTitle('Batch and dates on the pack'),
            Field(
              label: 'Batch number',
              controller: _batch,
              onChanged: changed,
              helper: _kind?.needsExpiry ?? false ? 'Needed for an expiry claim.' : null,
            ),
            Field(
              label: 'Expiry / best-before date',
              controller: _expiry,
              hint: '15-03-2027, or 03/2027',
              onChanged: changed,
              error: parsePackDate(_expiry.text).error,
              helper:
                  parsePackDate(_expiry.text).value?.label ??
                  'As printed. Month-only dates are read as the month\'s last day.',
            ),
            Field(
              label: 'Or: manufacture date',
              controller: _mfg,
              hint: '15-09-2026, or 09/2026',
              onChanged: changed,
              error: parsePackDate(_mfg.text).error,
            ),
            if (_mfg.text.trim().isNotEmpty)
              Field(
                label: 'Best before (months from manufacture)',
                controller: _bestBefore,
                keyboard: numberKeys,
                onChanged: changed,
                error: readCount(_bestBefore, 120).error,
              ),
            if (line != null && del != null && line.expiryDay != null) Notice(shelfText(line, del)),
            const SectionTitle('Rate, from the invoice'),
            Field(
              label: 'Rate per unit (${m.symbol})',
              controller: _rate,
              keyboard: numberKeys,
              onChanged: changed,
              error: m.parseMoney(_rate.text).error,
              helper: 'The rate billed, after scheme or trade discount. Not the MRP.',
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  label: Text('Rate excludes ${m.tax}'),
                  selected: _incl == false,
                  onSelected: (_) => setState(() => _incl = false),
                ),
                ChoiceChip(
                  label: Text('Rate includes ${m.tax}'),
                  selected: _incl == true,
                  onSelected: (_) => setState(() => _incl = true),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Field(
              label: '${m.tax} rate on the invoice line (%)',
              controller: _tax,
              keyboard: numberKeys,
              onChanged: changed,
              error: parseFixed(_tax.text, 2, max: maxTaxBp).error,
              helper: 'Copy it from the invoice. Rates change; the one billed is the one credited.',
            ),
            Field(
              label: 'MRP per unit (${m.symbol}), optional',
              controller: _mrp,
              keyboard: numberKeys,
              onChanged: changed,
              error: m.parseMoney(_mrp.text).error,
            ),
            const SectionTitle('Photo'),
            if (_photos.isEmpty) const Text('No photo yet. The claim will say "Photo: none taken".'),
            for (final p in _photos)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    if (p.path != null && !kIsWeb)
                      Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: Image.file(
                          File(p.path!),
                          width: 72,
                          height: 72,
                          fit: BoxFit.cover,
                          semanticLabel: 'Photo taken for this line',
                        ),
                      ),
                    Expanded(
                      child: Text(
                        'Photo ${p.sha256.substring(0, 12)}…\ntaken ${p.takenAt.toLocal().toString().substring(0, 16)} (phone clock)',
                      ),
                    ),
                    IconButton(
                      tooltip: 'Remove this photo',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => setState(() => _photos.remove(p)),
                    ),
                  ],
                ),
              ),
            OutlinedButton.icon(
              icon: const Icon(Icons.photo_camera_outlined),
              label: const Text('Take a photo'),
              onPressed: _busy ? null : _takePhoto,
            ),
            const SizedBox(height: 12),
            Field(label: 'Note, optional', controller: _note, onChanged: changed),
            if (line != null) ...[
              const SectionTitle('This line'),
              Figure('Taxable value', m.money(line.value.taxable)),
              Figure('${m.tax} ${taxRateLabel(line.taxBp)}', m.money(line.value.tax)),
              Figure('Line total', m.money(line.value.total), strong: true),
              const Text('Rounded once per line, half up, to the nearest paisa / centavo.'),
            ],
            if (del == null || near == null)
              const Notice(
                'Type the delivery day and the near-expiry window on the claim first; the line is checked against them.',
                warn: true,
              ),
            for (final s in [...built.missing, ...?checked?.problems]) Notice(s, warn: true),
            for (final s in [...?checked?.warnings]) Notice(s, icon: Icons.warning_amber),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: ready ? () => Navigator.of(context).pop(line) : null,
              child: Text(widget.initial == null ? 'Add this line' : 'Keep the changes'),
            ),
          ],
        ),
      ),
    );
  }
}
