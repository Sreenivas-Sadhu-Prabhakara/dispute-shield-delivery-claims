import 'package:flutter/material.dart';

import '../data/evidence.dart';
import '../data/store.dart';
import '../domain/dates.dart';
import '../domain/numbers.dart';

/// Hands the store and the camera down the tree, and rebuilds what depends
/// on the store.
class AppScope extends InheritedNotifier<Store> {
  const AppScope({required Store super.notifier, required this.evidence, required super.child, super.key});

  final EvidenceSource evidence;

  static Store of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
  static Store read(BuildContext context) => context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
  static EvidenceSource evidenceOf(BuildContext context) => context.getInheritedWidgetOfExactType<AppScope>()!.evidence;
}

void say(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

/// A tinted box for something the user must not miss. Colour is never the
/// only signal: the text says it too.
class Notice extends StatelessWidget {
  const Notice(this.text, {this.icon = Icons.info_outline, this.warn = false, super.key});
  final String text;
  final IconData icon;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final fg = warn ? s.onErrorContainer : s.onSecondaryContainer;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: warn ? s.errorContainer : s.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: fg),
          const SizedBox(width: 12),
          Expanded(
            child: Text(text, style: TextStyle(color: fg)),
          ),
        ],
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 8),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );
}

/// A text field with a label, spaced like the rest of the form.
class Field extends StatelessWidget {
  const Field({
    required this.label,
    required this.controller,
    this.hint,
    this.error,
    this.helper,
    this.onChanged,
    this.keyboard,
    this.suffix,
    super.key,
  });

  final String label;
  final TextEditingController controller;
  final String? hint;
  final String? error;
  final String? helper;
  final String? suffix;
  final ValueChanged<String>? onChanged;
  final TextInputType? keyboard;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: controller,
      keyboardType: keyboard,
      onChanged: onChanged,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        helperText: helper,
        helperMaxLines: 3,
        errorText: error,
        errorMaxLines: 4,
        suffixText: suffix,
      ),
    ),
  );
}

const TextInputType numberKeys = TextInputType.numberWithOptions(decimal: true);

/// Reads a controller as a fixed-point number; blank and bad stay apart.
Parsed readFixed(TextEditingController c, int scale, int max) => parseFixed(c.text, scale, max: max);

/// Reads a whole count.
Parsed readCount(TextEditingController c, int max) => parseFixed(c.text, 0, max: max);

DateParse<Day> readDay(TextEditingController c) => parseDay(c.text);

/// `28-12-2026`, the form the date fields take.
String dayInput(Day d) =>
    '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year.toString().padLeft(4, '0')}';

/// A date field with a "Today" button that reads the phone's day at the
/// moment it is tapped, never when the screen was opened.
class DayField extends StatelessWidget {
  const DayField({
    required this.label,
    required this.controller,
    required this.today,
    this.onChanged,
    this.helper,
    super.key,
  });

  final String label;
  final TextEditingController controller;
  final Day Function() today;
  final VoidCallback? onChanged;
  final String? helper;

  @override
  Widget build(BuildContext context) {
    final p = parseDay(controller.text);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: TextField(
              controller: controller,
              keyboardType: TextInputType.datetime,
              onChanged: (_) => onChanged?.call(),
              decoration: InputDecoration(
                labelText: label,
                hintText: 'day-month-year',
                helperText: p.value?.label ?? helper,
                helperMaxLines: 2,
                errorText: p.error,
                errorMaxLines: 3,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size(88, 56)),
              onPressed: () {
                controller.text = dayInput(today());
                onChanged?.call();
              },
              child: const Text('Today'),
            ),
          ),
        ],
      ),
    );
  }
}

/// A labelled figure on a summary.
class Figure extends StatelessWidget {
  const Figure(this.label, this.value, {this.strong = false, super.key});
  final String label;
  final String value;
  final bool strong;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: 12,
        children: [
          Text(label, style: t.bodyMedium),
          Text(value, style: strong ? t.titleMedium : t.bodyLarge),
        ],
      ),
    );
  }
}
