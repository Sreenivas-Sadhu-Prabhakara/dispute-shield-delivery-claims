import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/repository.dart';
import '../domain/claim.dart';
import '../domain/dates.dart';
import 'claim_editor.dart';
import 'claim_screen.dart';
import 'common.dart';

/// Every claim, newest first, each with where it stands.
class ClaimsScreen extends StatelessWidget {
  const ClaimsScreen({required this.toSettings, super.key});
  final VoidCallback toSettings;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final t = Theme.of(context).textTheme;
    final ready = store.settings.market != null;
    final owed = <Market, int>{};
    for (final c in store.cases) {
      if (c.outstanding > 0) owed[c.market] = (owed[c.market] ?? 0) + c.outstanding;
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        if (!store.chain.intact)
          Notice(
            'The record check failed: ${store.chain.reason} The stored record was changed outside this app.',
            warn: true,
          ),
        if (!store.isPersistent)
          const Notice('This phone gave the app no storage. Claims work but are lost when the app closes.', warn: true),
        if (!ready) ...[
          const Notice('Choose India or the Philippines in Settings first. It sets the currency and the tax name.'),
          OutlinedButton(onPressed: toSettings, child: const Text('Open Settings')),
        ] else
          FilledButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('New claim'),
            onPressed: () async {
              final n = await Navigator.of(
                context,
              ).push(MaterialPageRoute<String>(builder: (_) => const ClaimEditor()));
              if (n != null && context.mounted) {
                await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ClaimScreen(number: n)));
              }
            },
          ),
        const SizedBox(height: 8),
        if (store.cases.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 24),
            child: Text(
              'No claims yet. When a delivery arrives damaged, expired or short, record it here while the goods are in front of you.',
              style: t.bodyLarge,
            ),
          )
        else ...[
          for (final e in owed.entries) Figure('Still owed by distributors', e.key.money(e.value), strong: true),
          for (final c in store.cases)
            Card(
              child: ListTile(
                title: Text('${c.number} · ${c.current.draft.distributor}'),
                subtitle: Text(
                  'Invoice ${c.current.draft.invoiceNo}, arrived ${c.current.draft.deliveredOn!.label}\n'
                  '${c.market.money(c.claimed)} · ${c.stateLabel}',
                ),
                isThreeLine: true,
                trailing: const Icon(Icons.chevron_right),
                onTap: () =>
                    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ClaimScreen(number: c.number))),
              ),
            ),
        ],
      ],
    );
  }
}

/// Shop details and defaults, and the record check.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  Market? _market;
  final _shop = TextEditingController();
  final _taxId = TextEditingController();
  final _near = TextEditingController();
  final _window = TextEditingController();
  String? _checkResult;
  bool _checking = false;
  bool _init = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_init) return;
    _init = true;
    final s = AppScope.read(context).settings;
    _market = s.market;
    _shop.text = s.shopName;
    _taxId.text = s.shopTaxId;
    _near.text = s.nearExpiryDays?.toString() ?? '';
    _window.text = s.claimWindowDays?.toString() ?? '';
  }

  @override
  void dispose() {
    for (final c in [_shop, _taxId, _near, _window]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final msg = await AppScope.read(context).saveSettings(
      Settings(
        market: _market,
        shopName: _shop.text.trim(),
        shopTaxId: _taxId.text.trim(),
        nearExpiryDays: readCount(_near, 3650).value,
        claimWindowDays: readCount(_window, 3650).value,
      ),
    );
    if (mounted) say(context, msg ?? 'Settings saved. Claims already recorded keep their own copy.');
  }

  Future<void> _check() async {
    setState(() => _checking = true);
    final store = AppScope.read(context);
    final ev = AppScope.evidenceOf(context);
    final chain = store.chain;
    var photos = 0;
    final bad = <String>[];
    var unchecked = 0;
    for (final c in store.cases) {
      for (final v in c.versions) {
        for (final l in v.draft.lines) {
          for (final p in l.photos) {
            photos++;
            final ok = await ev.photoIntact(p.sha256);
            if (ok == null) {
              unchecked++;
            } else if (!ok) {
              bad.add('${v.id} photo ${p.sha256.substring(0, 12)}…');
            }
          }
        }
      }
    }
    if (!mounted) return;
    setState(() {
      _checking = false;
      _checkResult = [
        chain.intact
            ? 'Record: all ${store.record.length} entries match their fingerprints.'
            : 'Record: FAILED at entry ${chain.brokenAt}. ${chain.reason}',
        if (photos == 0) 'Photos: none in the record.',
        if (photos > 0 && unchecked == photos) 'Photos: this device keeps no photo files, so none could be checked.',
        if (photos > 0 && unchecked < photos && bad.isEmpty)
          'Photos: ${photos - unchecked} of $photos checked, all unchanged.',
        if (bad.isNotEmpty) 'Photos MISSING OR CHANGED: ${bad.join(', ')}.',
      ].join('\n');
    });
  }

  @override
  Widget build(BuildContext context) {
    final near = readCount(_near, 3650);
    final window = readCount(_window, 3650);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        const SectionTitle('Where the shop trades'),
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: const Text('India (₹, GST)'),
              selected: _market == Market.india,
              onSelected: (_) => setState(() => _market = Market.india),
            ),
            ChoiceChip(
              label: const Text('Philippines (₱, VAT)'),
              selected: _market == Market.philippines,
              onSelected: (_) => setState(() => _market = Market.philippines),
            ),
          ],
        ),
        const SectionTitle('Your shop'),
        Field(label: 'Shop name', controller: _shop),
        Field(label: 'Your ${_market?.taxId ?? 'GSTIN / TIN'}, optional', controller: _taxId),
        const SectionTitle('Starting values for a new claim'),
        const Text(
          "Take these from your distributor's claim terms. The app does not know any distributor's policy, and each claim keeps the values it was recorded with.",
        ),
        const SizedBox(height: 12),
        Field(
          label: 'Near-expiry window (days)',
          controller: _near,
          keyboard: numberKeys,
          error: near.error,
          onChanged: (_) => setState(() {}),
        ),
        Field(
          label: 'Claim window (days after delivery)',
          controller: _window,
          keyboard: numberKeys,
          error: window.error,
          onChanged: (_) => setState(() {}),
        ),
        FilledButton(
          onPressed: near.error == null && window.error == null ? _save : null,
          child: const Text('Save settings'),
        ),
        const SectionTitle('Check the record'),
        const Text(
          'Re-computes every fingerprint in the claim record and every kept photo, and names the first one that does not match.',
        ),
        const SizedBox(height: 8),
        OutlinedButton(onPressed: _checking ? null : _check, child: const Text('Check now')),
        if (_checkResult != null)
          Notice(_checkResult!, warn: _checkResult!.contains('FAILED') || _checkResult!.contains('MISSING')),
        const SectionTitle('Where your data is'),
        const Text(
          'Claims and settings are kept in this app\'s own storage on this phone, and photos in its own folder. '
          'Only this app (and anyone who can unlock the phone and read app data) can read them. Nothing is sent anywhere, '
          'and nothing syncs to another phone. Uninstalling the app deletes them.',
        ),
      ],
    );
  }
}

/// What the tool does and the rules it uses.
class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        Text('Dispute Shield', style: t.headlineMedium),
        const Text('Part of Open MSME: free, open-source tools for small businesses in India and the Philippines.'),
        const SectionTitle('What it does'),
        const Text(
          'At the door, record what was short, damaged, expired, near expiry or wrong on a delivery, with the batch, '
          'the pack dates and a photo. It prices each line at the rate the distributor billed, split into taxable '
          'value and tax, and prepares a claim letter and CSV for you to share from your own phone.',
        ),
        const SectionTitle('How it judges'),
        const Text(
          '• Short = billed − arrived, never typed.\n'
          '• Expired only if the delivery day is after the expiry day. A month-only date counts as that month\'s last day.\n'
          '• Near expiry uses the window from your distributor\'s terms that you type on the claim.\n'
          '• Tax: rate excluding tax × quantity, tax added; or rate including tax, split as amount × 100 ÷ (100 + rate). '
          'Rounded once per line, half up, to the paisa or centavo.',
        ),
        const SectionTitle('Rules it shows'),
        const Text(
          'India, CGST Act 2017 section 34: the supplier may issue a credit note when goods are returned or deficient '
          '(s.34(1)), and must declare it by 30 November after the end of the financial year of the supply, or the '
          'annual return date if earlier (s.34(2), as amended from 1 Oct 2022). From 1 Oct 2025 the supplier cannot '
          'reduce its tax unless a registered recipient has reversed the matching input tax credit. Source: CBIC tax '
          'information portal, read 29 Dec 2026.\n\n'
          'Philippines: no BIR rule is applied or cited. Check current rules.',
        ),
        const SectionTitle('What it does not do'),
        const Text(
          '• It does not send anything. Sharing opens your own apps; you mark a claim as sent.\n'
          '• It is not a GST credit note, debit note or tax invoice, and the claim layout is this tool\'s own, not a prescribed form.\n'
          '• It does not know any distributor\'s terms, and does not make a distributor accept a claim.\n'
          '• Times come from the phone clock. A photo and its fingerprint show the photo was not changed afterwards, not when or where it was taken. Send photos as documents: a compressed photo no longer matches its fingerprint.\n'
          '• The record is tamper-evident, not tamper-proof: an edited record is detected, not prevented.\n'
          '• It does not sync between phones.',
        ),
      ],
    );
  }
}

/// Shown instead of the app when the stored record cannot be read.
class DamagedScreen extends StatelessWidget {
  const DamagedScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Saved record cannot be read')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Notice(
            'The claim record saved on this phone is damaged (${store.damagedWhy}). Nothing has been changed, and '
            'nothing will be saved over it.',
            warn: true,
          ),
          const Text(
            'Copy it out first and keep it, so it can be repaired by hand. Then you can set it aside and start with '
            'an empty record; the damaged copy stays on the phone, not deleted.',
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            icon: const Icon(Icons.copy),
            label: const Text('Copy the damaged record'),
            onPressed: () => Clipboard.setData(ClipboardData(text: store.damagedRaw ?? '')),
          ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: () async {
              final ok = await store.setAsideDamaged();
              if (!ok && context.mounted) say(context, 'The phone would not store the set-aside copy.');
            },
            child: const Text('Set it aside and start empty'),
          ),
          const SizedBox(height: 8),
          Text('Today on this phone: ${Day.of(store.now()).label}'),
        ],
      ),
    );
  }
}
