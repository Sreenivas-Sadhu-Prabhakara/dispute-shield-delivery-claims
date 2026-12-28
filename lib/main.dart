import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data/evidence.dart';
import 'data/repository.dart';
import 'data/store.dart';
import 'ui/common.dart';
import 'ui/screens.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  Repository repo;
  try {
    repo = Repository(await SharedPreferences.getInstance());
  } on Exception {
    repo = Repository.unavailable();
  }
  // Without a folder for photos the app still records and prices claims,
  // and every claim says it has no photo.
  EvidenceSource evidence = const NoEvidence();
  if (!kIsWeb) {
    try {
      final dir = await getApplicationDocumentsDirectory();
      evidence = DeviceEvidence(Directory('${dir.path}/claim_photos'));
    } on Exception {
      evidence = const NoEvidence();
    }
  }
  runApp(DisputeShieldApp(store: Store(repo), evidence: evidence));
}

class DisputeShieldApp extends StatelessWidget {
  const DisputeShieldApp({required this.store, required this.evidence, super.key});
  final Store store;
  final EvidenceSource evidence;

  @override
  Widget build(BuildContext context) => AppScope(
    notifier: store,
    evidence: evidence,
    child: MaterialApp(
      title: 'Dispute Shield',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      home: const Home(),
    ),
  );
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int _tab = 0;
  static const _titles = ['Dispute Shield', 'Settings', 'About'];

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    if (store.damagedRaw != null) return const DamagedScreen();
    return Scaffold(
      appBar: AppBar(title: Text(_titles[_tab])),
      body: SafeArea(
        child: switch (_tab) {
          0 => ClaimsScreen(toSettings: () => setState(() => _tab = 1)),
          1 => const SettingsScreen(),
          _ => const AboutScreen(),
        },
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.receipt_long_outlined), label: 'Claims'),
          NavigationDestination(icon: Icon(Icons.settings_outlined), label: 'Settings'),
          NavigationDestination(icon: Icon(Icons.info_outline), label: 'About'),
        ],
      ),
    );
  }
}
