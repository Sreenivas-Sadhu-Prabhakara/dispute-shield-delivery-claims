import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../domain/claim.dart';
import '../domain/dates.dart';
import '../domain/document.dart';
import '../domain/record.dart';
import 'claim_editor.dart';
import 'common.dart';

/// One claim: where it stands, the letter, and what can be recorded next.
class ClaimScreen extends StatelessWidget {
  const ClaimScreen({required this.number, super.key});
  final String number;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final c = store.caseOf(number);
    if (c == null) {
      return Scaffold(
        appBar: AppBar(title: Text(number)),
        body: const Notice('This claim is not in the record.', warn: true),
      );
    }
    final v = c.current;
    final d = v.draft;
    final m = c.market;
    final t = Theme.of(context).textTheme;
    final text = claimText(v);
    final settled = c.state == CaseState.credited || c.state == CaseState.overCredited;

    return Scaffold(
      appBar: AppBar(title: Text(c.number)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            Text(c.stateLabel, style: t.titleLarge),
            const SizedBox(height: 8),
            Figure('Claimed (version ${v.version})', m.money(c.claimed)),
            Figure('Credited so far', m.money(c.credited)),
            Figure(
              c.outstanding < 0 ? 'Credited over the claim' : 'Still owed',
              m.money(c.outstanding.abs()),
              strong: true,
            ),
            if (c.state == CaseState.resendNeeded)
              const Notice('The distributor has only an older version. Send this one and mark it as sent.', warn: true),
            if (m == Market.india) ...[
              Notice(
                'GST: the distributor issues the credit note (CGST Act s.34(1)) and must declare it by '
                '${gstCreditNoteLimit(d.invoiceDay!).label} at the latest (s.34(2)). If you took input tax credit on '
                'this invoice, reverse the credit on the amount credited: the distributor cannot reduce its tax until you do '
                '(s.34(2) proviso, from 1 Oct 2025).',
              ),
              if (store.today().isAfter(gstCreditNoteLimit(d.invoiceDay!)))
                const Notice('That last date has passed. Ask the distributor how it will settle.', warn: true),
            ] else
              const Notice(
                'VAT: the distributor issues the credit memo for returned or short goods. This tool does not apply any BIR rule; check current rules with your bookkeeper.',
              ),
            const SectionTitle('Next step'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size(140, 56)),
                  icon: const Icon(Icons.share_outlined),
                  label: const Text('Share'),
                  onPressed: () => _share(context, v, text),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(140, 56)),
                  icon: const Icon(Icons.copy),
                  label: const Text('Copy text'),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: text));
                    if (context.mounted) say(context, 'Claim text copied.');
                  },
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(140, 56)),
                  icon: const Icon(Icons.table_chart_outlined),
                  label: const Text('Copy CSV'),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: claimCsv(v)));
                    if (context.mounted) say(context, 'CSV of the lines copied.');
                  },
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'Sharing opens your own WhatsApp, SMS or email. The app sends nothing itself, so mark it sent once you have.',
            ),
            const SizedBox(height: 12),
            if (!c.currentSent)
              OutlinedButton(onPressed: () => _markSent(context, v), child: Text('Mark version ${v.version} as sent')),
            const SizedBox(height: 8),
            if (!settled)
              OutlinedButton(onPressed: () => _credit(context, c), child: const Text('Record a credit note received')),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () =>
                  Navigator.of(context).push(MaterialPageRoute<String>(builder: (_) => ClaimEditor(correcting: v))),
              child: const Text('Correct this claim'),
            ),
            const SectionTitle('The claim'),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: SelectableText(
                  text,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 13, height: 1.35),
                ),
              ),
            ),
            const SectionTitle('Record'),
            for (final x in c.versions)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  'Version ${x.version}${x.id == v.id ? ' (current)' : ' (replaced)'}: ${m.money(x.draft.total)}',
                ),
                subtitle: Text(
                  'Recorded ${_when(x.recordedAt)}${x.version > 1 ? '\nWhy: ${x.draft.correctionReason}' : ''}',
                ),
              ),
            for (final s in c.sent)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${s.claimId} marked sent, ${s.on.label}'),
                subtitle: Text('${s.how.isEmpty ? '' : '${s.how}. '}Marked ${_when(s.entry.recordedAt)}'),
              ),
            for (final cn in c.credits)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Credit note ${cn.number}: ${m.money(cn.amountMinor)}'),
                subtitle: Text('Dated ${cn.on.label}. Recorded ${_when(cn.entry.recordedAt)}'),
              ),
          ],
        ),
      ),
    );
  }

  static String _when(DateTime t) {
    final l = t.toLocal();
    return '${Day.of(l).label} ${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')} (phone clock)';
  }

  Future<void> _share(BuildContext context, ClaimVersion v, String text) async {
    final ev = AppScope.evidenceOf(context);
    final files = <XFile>[
      for (final l in v.draft.lines)
        for (final p in l.photos)
          if (ev.pathOf(p.sha256) case final String path) XFile(path),
    ];
    final missing = v.draft.lines.fold(0, (n, l) => n + l.photos.length) - files.length;
    try {
      await SharePlus.instance.share(
        ShareParams(text: text, subject: 'Delivery claim ${v.number}', files: files.isEmpty ? null : files),
      );
      if (missing > 0 && context.mounted) {
        say(context, '$missing photo file(s) are not on this device and were not attached.');
      }
    } on Exception catch (e) {
      if (context.mounted) say(context, 'Could not open sharing ($e). Use Copy text instead.');
    }
  }

  Future<void> _markSent(BuildContext context, ClaimVersion v) async {
    final store = AppScope.read(context);
    final on = TextEditingController();
    final how = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text('Mark ${v.id} as sent'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DayField(label: 'Day you sent it', controller: on, today: store.today, onChanged: () => set(() {})),
                Field(label: 'How, optional', controller: how, hint: 'WhatsApp to salesman, handed over'),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(88, 48)),
              onPressed: parseDay(on.text).value == null ? null : () => Navigator.pop(ctx, true),
              child: const Text('Mark sent'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      final msg = await store.markSent(v.id, on: parseDay(on.text).value!, how: how.text);
      if (msg != null && context.mounted) say(context, msg);
    }
  }

  Future<void> _credit(BuildContext context, ClaimCase c) async {
    final store = AppScope.read(context);
    final m = c.market;
    final no = TextEditingController();
    final on = TextEditingController();
    final amt = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          final a = m.parseMoney(amt.text);
          return AlertDialog(
            title: const Text('Credit note received'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Field(label: 'Credit note number', controller: no, onChanged: (_) => set(() {})),
                  DayField(label: 'Credit note date', controller: on, today: store.today, onChanged: () => set(() {})),
                  Field(
                    label: 'Amount credited (${m.symbol}), with tax',
                    controller: amt,
                    keyboard: numberKeys,
                    error: a.error,
                    onChanged: (_) => set(() {}),
                    helper: 'Claimed ${m.money(c.claimed)}; still owed ${m.money(c.outstanding)}.',
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(88, 48)),
                onPressed: no.text.trim().isEmpty || parseDay(on.text).value == null || a.value == null
                    ? null
                    : () => Navigator.pop(ctx, true),
                child: const Text('Record'),
              ),
            ],
          );
        },
      ),
    );
    if (ok == true) {
      final msg = await store.recordCredit(
        c.current.id,
        number: no.text,
        on: parseDay(on.text).value!,
        amountMinor: m.parseMoney(amt.text).value!,
      );
      if (msg != null && context.mounted) say(context, msg);
    }
  }
}
