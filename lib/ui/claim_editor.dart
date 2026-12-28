import 'package:flutter/material.dart';

import '../domain/claim.dart';
import '../domain/document.dart' show lineIssue;
import '../domain/record.dart';
import 'common.dart';
import 'line_editor.dart';

/// A new claim, or a correction of [correcting]. Nothing is recorded until
/// "Record the claim"; until then every field and line can change.
class ClaimEditor extends StatefulWidget {
  const ClaimEditor({this.correcting, super.key});
  final ClaimVersion? correcting;

  @override
  State<ClaimEditor> createState() => _ClaimEditorState();
}

class _ClaimEditorState extends State<ClaimEditor> {
  late final ClaimDraft? _base = widget.correcting?.draft;
  late final _distributor = TextEditingController(text: _base?.distributor ?? '');
  late final _distributorTaxId = TextEditingController(text: _base?.distributorTaxId ?? '');
  late final _salesman = TextEditingController(text: _base?.salesman ?? '');
  late final _invoiceNo = TextEditingController(text: _base?.invoiceNo ?? '');
  late final _invoiceDay = TextEditingController(text: _base?.invoiceDay == null ? '' : dayInput(_base!.invoiceDay!));
  late final _delivered = TextEditingController(text: _base?.deliveredOn == null ? '' : dayInput(_base!.deliveredOn!));
  late final _near = TextEditingController();
  late final _window = TextEditingController();
  late final _reason = TextEditingController();
  late final _note = TextEditingController(text: _base?.note ?? '');
  late final List<ClaimLine> _lines = [...?_base?.lines];
  bool _saving = false;
  bool _init = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_init) return;
    _init = true;
    final s = AppScope.read(context).settings;
    _near.text = (_base?.nearExpiryDays ?? s.nearExpiryDays)?.toString() ?? '';
    _window.text = (_base?.claimWindowDays ?? s.claimWindowDays)?.toString() ?? '';
  }

  @override
  void dispose() {
    for (final c in [
      _distributor,
      _distributorTaxId,
      _salesman,
      _invoiceNo,
      _invoiceDay,
      _delivered,
      _near,
      _window,
      _reason,
      _note,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Market get _market => _base?.market ?? AppScope.read(context).settings.market!;

  ClaimDraft _draft() {
    final s = AppScope.read(context).settings;
    return ClaimDraft(
      market: _market,
      // A correction keeps the shop details the claim was first sent with.
      shopName: _base?.shopName ?? s.shopName,
      shopTaxId: _base?.shopTaxId ?? s.shopTaxId,
      distributor: _distributor.text.trim(),
      distributorTaxId: _distributorTaxId.text.trim(),
      salesman: _salesman.text.trim(),
      invoiceNo: _invoiceNo.text.trim(),
      invoiceDay: readDay(_invoiceDay).value,
      deliveredOn: readDay(_delivered).value,
      nearExpiryDays: readCount(_near, 3650).value ?? -1,
      claimWindowDays: readCount(_window, 3650).value ?? -1,
      lines: List.unmodifiable(_lines),
      note: _note.text.trim(),
      supersedes: widget.correcting?.id,
      correctionReason: _reason.text.trim(),
    );
  }

  Future<void> _editLine([int? index]) async {
    final l = await editLine(
      context,
      market: _market,
      deliveredOn: readDay(_delivered).value,
      nearExpiryDays: readCount(_near, 3650).value,
      initial: index == null ? null : _lines[index],
    );
    if (l == null || !mounted) return;
    setState(() => index == null ? _lines.add(l) : _lines[index] = l);
  }

  Future<void> _record() async {
    setState(() => _saving = true);
    final store = AppScope.read(context);
    final msg = await store.recordClaim(_draft());
    if (!mounted) return;
    setState(() => _saving = false);
    if (msg != null) {
      say(context, msg);
      return;
    }
    Navigator.of(context).pop(store.cases.firstWhere((c) => c.versions.last.entry == store.record.last).number);
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final m = _market;
    final t = Theme.of(context).textTheme;
    final d = _draft();
    final found = d.check(today: store.today());
    final twins = sameInvoice(store.cases, d);
    void changed([Object? _]) => setState(() {});

    return Scaffold(
      appBar: AppBar(title: Text(widget.correcting == null ? 'New claim' : 'Correct ${widget.correcting!.number}')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            if (widget.correcting != null)
              Notice(
                'This records version ${widget.correcting!.version + 1} of ${widget.correcting!.number}. '
                'Version ${widget.correcting!.version} stays in the record, marked as replaced.',
              ),
            const SectionTitle('Invoice'),
            Field(label: 'Distributor', controller: _distributor, onChanged: changed),
            Field(label: "Distributor's ${m.taxId}, optional", controller: _distributorTaxId, onChanged: changed),
            Field(label: 'Salesman / beat, optional', controller: _salesman, onChanged: changed),
            Field(label: 'Invoice number', controller: _invoiceNo, onChanged: changed),
            DayField(label: 'Invoice date', controller: _invoiceDay, today: store.today, onChanged: changed),
            DayField(
              label: 'Day the goods arrived',
              controller: _delivered,
              today: store.today,
              onChanged: changed,
              helper: 'As you state it. The phone clock separately stamps when the claim is recorded.',
            ),
            const SectionTitle("Your distributor's terms"),
            Field(
              label: 'Near-expiry window (days)',
              controller: _near,
              keyboard: numberKeys,
              onChanged: changed,
              error: readCount(_near, 3650).error,
              helper:
                  "Goods with this many days or fewer of shelf life left count as near expiry. From your distributor's terms; check them.",
            ),
            Field(
              label: 'Claim window (days after delivery)',
              controller: _window,
              keyboard: numberKeys,
              onChanged: changed,
              error: readCount(_window, 3650).error,
              helper: "How long your distributor gives you to raise a claim. Check their terms.",
            ),
            SectionTitle('Lines (${_lines.length})'),
            if (_lines.isEmpty) const Text('No lines yet. Add one for each product with a problem.'),
            for (var i = 0; i < _lines.length; i++)
              Card(
                child: ListTile(
                  title: Text(
                    '${i + 1}. ${_lines[i].product}${_lines[i].batch.isEmpty ? '' : ' · batch ${_lines[i].batch}'}',
                  ),
                  subtitle: Text(
                    '${lineIssue(_lines[i])}\n${m.money(_lines[i].value.total)} · '
                    '${_lines[i].photos.isEmpty ? 'no photo' : '${_lines[i].photos.length} photo(s)'}',
                  ),
                  isThreeLine: true,
                  onTap: () => _editLine(i),
                  trailing: IconButton(
                    tooltip: 'Remove line ${i + 1}',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => setState(() => _lines.removeAt(i)),
                  ),
                ),
              ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('Add a line'),
              onPressed: () => _editLine(),
            ),
            if (_lines.isNotEmpty) ...[
              const SectionTitle('Claim value'),
              for (final r in d.byTaxRate())
                Figure(
                  '${m.tax} ${taxRateLabel(r.taxBp)}: taxable ${m.money(r.taxable)}',
                  '${m.tax} ${m.money(r.tax)}',
                ),
              Figure('Total claimed', m.money(d.total), strong: true),
            ],
            const SectionTitle('Note and record'),
            if (widget.correcting != null)
              Field(label: 'Why is it being corrected?', controller: _reason, onChanged: changed),
            Field(label: 'Note to the distributor, optional', controller: _note, onChanged: changed),
            for (final c in twins)
              Notice(
                '${c.number} already claims on invoice ${c.current.draft.invoiceNo} from ${c.current.draft.distributor} '
                '(${m.money(c.claimed)}). If this is the same problem, correct ${c.number} instead of claiming twice.',
                icon: Icons.warning_amber,
              ),
            for (final f in found.problems) Notice(f.toString(), warn: true),
            for (final f in found.warnings) Notice(f.toString(), icon: Icons.warning_amber),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: found.problems.isEmpty && !_saving ? _record : null,
              child: const Text('Record the claim'),
            ),
            const SizedBox(height: 8),
            Text(
              'Once recorded, a claim cannot be edited or deleted. A mistake is put right with a correction.',
              style: t.bodyMedium,
            ),
          ],
        ),
      ),
    );
  }
}
