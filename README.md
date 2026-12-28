# Dispute Shield: delivery claims

Record a damaged, expired, near-expiry, wrong or short-supplied FMCG delivery at the door, with
photos taken in the app and the batch and pack dates, and prepare a claim priced at the rate the
distributor billed. The claim is split into taxable value and tax the way a credit note shows it.

Part of [Open MSME](https://sreenivas-sadhu-prabhakara.github.io/openmsme/), open-source software
for micro and small businesses in India and the Philippines. Explainer page:
[docs/index.html](docs/index.html).

## What it does

- **One line per problem**: short supplied, damaged, expired, near expiry or wrong item, with the
  quantity billed, the batch, the expiry date (or manufacture date plus best-before months), the
  rate from the invoice, the tax rate, an optional MRP, and photos.
- **Short is derived**: billed minus counted, never typed.
- **Expiry is judged from the dates**, not from the label chosen. A pack still in date on the
  delivery day cannot be claimed as expired. A month-only date is read as that month's last day.
  Near expiry uses the window from the distributor's terms that the user types; it is kept with each
  claim.
- **Priced exactly**: integer paise or centavos. The user must say whether the rate includes tax;
  there is no default. Totals by tax rate. A rate equal to the MRP, or above it once tax is added,
  is flagged.
- **No double claims**: lines for one product and batch (matched ignoring case, spaces and
  punctuation) may not claim more than was billed; a second claim on the same invoice is pointed out.
- **Append-only record**: a recorded claim cannot be edited or deleted. A correction is a new
  version naming the one it replaces and why. Whether a claim was sent and how much has been
  credited is replayed from the record each time.
- **Tamper-evident**: each entry is hashed (SHA-256, canonical form tagged `ds1`) together with the
  previous entry's hash. *Settings → Check the record* re-walks the chain, names the first entry that
  does not match, and re-hashes every kept photo file.
- **Sent and credited are never assumed**: the app sends nothing. *Share* opens the phone's own
  share sheet with the claim text and photos; the user then marks it sent. Credit notes are recorded
  with number, date and amount, and a part credit shows what is still owed. A claim corrected after
  sending says the distributor has an older version.

## Who it's for

Retailers (kirana, sari-sari, general stores, small chemists) receiving FMCG deliveries on a beat,
who lose short-supply and damage disputes because nothing was written down at the time.

## The named rules it implements

| Rule | Where | Source |
| --- | --- | --- |
| India: the supplier may issue a credit note when goods are returned or found deficient. The claim asks for one; it is not one | CGST Act 2017 s.34(1); `lib/domain/document.dart`, claim screen | [CBIC tax information portal, s.34](https://taxinformation.cbic.gov.in/content/html/tax_repository/gst/acts/2017_CGST_act/active/chapter7/section34_v1.00.html), read 29 Dec 2026 |
| India: credit note to be declared by 30 November after the end of the financial year of the supply, or the annual return date if earlier ("September" replaced from 1 Oct 2022, Finance Act 2022 s.102, Notification 18/2022-CT) | CGST Act s.34(2); `gstCreditNoteLimit` in `lib/domain/dates.dart` | same page, read 29 Dec 2026 |
| India: from 1 Oct 2025 no reduction of the supplier's tax unless a registered recipient has reversed the matching input tax credit. Shown as a reminder on each Indian claim | CGST Act s.34(2) proviso (Finance Act, 2025, No. 7 of 2025, s.126; in force 1 Oct 2025 by Notification 16/2025-Central Tax) | same page, read 29 Dec 2026 |
| Philippines: no BIR rule is applied or cited. The VAT rate is typed from the invoice. *Check current rules* | — | Primary text not checked; secondary sources only |
| Near-expiry window and claim window | user-typed per claim, from the distributor's own terms | None: distributor terms vary; the app ships no default |
| Rounding: once per line, half away from zero, to a whole paisa or centavo; with a tax-inclusive rate, taxable = amount × 100 / (100 + rate) and tax is the remainder | `LineValue` in `lib/domain/claim.dart` | This tool's own convention, stated in the app |
| Expired = delivery day after the expiry day; on the expiry day the goods are still in date; month-only dates read as the last day of the month | `ClaimLine.shelfOn` | This tool's own convention, stated in the app |
| Claim letter and CSV layout | `lib/domain/document.dart` (the only file that defines it) | **This tool's own working layout.** No law prescribes it; not a GST credit note, debit note or tax invoice |

## Install and run

Flutter 3.44 or newer (Dart 3.12). The `android/` and `ios/` folders are committed because the app
uses the camera (iOS carries `NSCameraUsageDescription`).

```sh
flutter pub get
flutter run                  # on a connected phone or emulator

flutter test                 # pricing, expiry, quantities, the record chain, storage, the whole job through the UI
flutter analyze
```

Dependencies, each for something the app cannot do itself: `crypto` (SHA-256), `shared_preferences`
(keeps the record on the phone), `image_picker` (camera), `path_provider` (the folder photos are
kept in), `share_plus` (hands the claim to the user's own apps).

## How it is put together

- `lib/domain/` — pure Dart, no Flutter: `numbers.dart` (exact fixed-point parsing; a comma is
  accepted only as a well-formed Indian or international thousands separator), `dates.dart`,
  `claim.dart` (lines, expiry, pricing, checks), `record.dart` (hash chain, replay, corrections,
  sent and credit entries), `document.dart` (letter and CSV).
- `lib/data/` — `repository.dart` (storage; an empty, cut-off or unreadable record is refused and
  never opened as empty), `store.dart` (a change reaches memory only after it is saved),
  `evidence.dart` (camera, photo files named by their SHA-256).
- `lib/ui/` — screens.

## Who can read the data

The record and settings are in the app's own storage on the phone (shared preferences); photos
are in the app's documents folder under `claim_photos/`. Only this app, and anyone who can unlock
the phone and read app data or its backups, can read them. Nothing is sent anywhere; there is no
account, server or sync between phones. The claim text and CSV leave the app only as text you copy or
share; shared photos are named by their SHA-256, so no file name carries a personal detail. Uninstalling the app deletes everything.

## Scope and accuracy (what it does NOT do)

- It does not make a distributor accept a claim and does not know any distributor's terms.
- It is not a GST credit note, debit note or tax invoice; the claim layout is its own.
- It does not send anything. "Sent" means the user marked it sent.
- Times come from the phone clock and can be wrong if the clock is wrong. A photo fingerprint shows
  the photo was not changed after recording, not when or where it was taken. Photos come from the
  camera only, not the gallery. A photo sent through an app that compresses images (for example as a
  WhatsApp photo rather than a document) is a different file and its fingerprint will not match.
- Tamper-evident, not tamper-proof: someone with the phone can rewrite the whole record and its
  hashes, but the fingerprint already printed on a sent claim then no longer matches.
- Whole units only (pieces, packs, cases); no loose-weight quantities.
- No consumer-returns handling: this is about the retailer and its distributor.
- The web build exists only for testing; on the web there is no camera and every claim says
  "no photo".
