import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../main.dart' show firebaseAvailable;
import '../theme/app_theme.dart';
import '../providers/app_providers.dart';
import 'csv_import_screen.dart';
import 'customers_screen.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final customersAsync = ref.watch(customersProvider);
    final customerCount = customersAsync.value?.length ?? 0;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Einstellungen', style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 1)),
        backgroundColor: AppColors.card,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // LKW Section
          _sectionTitle('LKW-KONFIGURATION'),
          _settingsCard([
            _sliderTile(
              label: 'LKW-Kapazitaet',
              value: settings.truckCapacityKg,
              suffix: fmtKg(settings.truckCapacityKg),
              min: 500, max: 10000, divisions: 95,
              color: AppColors.primary,
              onChanged: (v) => ref.read(settingsProvider.notifier).update(
                settings.copyWith(truckCapacityKg: (v / 100).round() * 100.0),
              ),
            ),
            const Divider(color: AppColors.border, height: 1),
            _sliderTile(
              label: 'Max. Fahrzeit pro Tag',
              value: settings.maxDriveMinutes.toDouble(),
              suffix: '${settings.maxDriveMinutes} Min (${(settings.maxDriveMinutes / 60).toStringAsFixed(1)}h)',
              min: 60, max: 720, divisions: 22,
              color: AppColors.success,
              onChanged: (v) => ref.read(settingsProvider.notifier).update(
                settings.copyWith(maxDriveMinutes: (v / 30).round() * 30),
              ),
            ),
          ]),
          const SizedBox(height: 16),

          // OSRM
          _sectionTitle('DISTANZBERECHNUNG'),
          _settingsCard([
            SwitchListTile(
              title: const Text('OSRM Strassendistanzen', style: TextStyle(color: AppColors.text, fontSize: 14)),
              subtitle: Text(
                settings.useOSRM ? 'Echte Strassendistanzen (langsamer, genauer)' : 'Luftlinie (schnell, ca. 20-30% ungenau)',
                style: const TextStyle(color: AppColors.muted, fontSize: 11),
              ),
              value: settings.useOSRM,
              onChanged: (v) => ref.read(settingsProvider.notifier).update(settings.copyWith(useOSRM: v)),
            ),
          ]),
          const SizedBox(height: 16),

          // Depot
          _sectionTitle('DEPOT'),
          _settingsCard([
            ListTile(
              title: Text(settings.depotName, style: const TextStyle(color: AppColors.text, fontSize: 14)),
              subtitle: Text(
                '${settings.depotAddress.isNotEmpty ? '${settings.depotAddress}\n' : ''}Lat: ${settings.depotLat.toStringAsFixed(4)}, Lon: ${settings.depotLon.toStringAsFixed(4)}',
                style: const TextStyle(color: AppColors.muted, fontSize: 11),
              ),
              trailing: const Icon(Icons.edit, color: AppColors.muted, size: 18),
              onTap: () => _editDepot(context, ref, settings),
            ),
          ]),
          const SizedBox(height: 16),

          // Data
          _sectionTitle('DATEN'),
          _settingsCard([
            ListTile(
              title: const Text('Kunden', style: TextStyle(color: AppColors.text, fontSize: 14)),
              trailing: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.info.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text('$customerCount', style: const TextStyle(color: AppColors.info, fontWeight: FontWeight.bold)),
              ),
            ),
            const Divider(color: AppColors.border, height: 1),
            ListTile(
              leading: const Icon(Icons.upload_file, color: AppColors.success, size: 20),
              title: const Text('CSV importieren', style: TextStyle(color: AppColors.text, fontSize: 14)),
              trailing: const Icon(Icons.chevron_right, color: AppColors.muted),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CsvImportScreen())),
            ),
            const Divider(color: AppColors.border, height: 1),
            ListTile(
              leading: const Icon(Icons.people_outline, color: AppColors.info, size: 20),
              title: const Text('Kunden verwalten', style: TextStyle(color: AppColors.text, fontSize: 14)),
              trailing: const Icon(Icons.chevron_right, color: AppColors.muted),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CustomersScreen())),
            ),
          ]),
          const SizedBox(height: 16),

          // Account
          _sectionTitle('KONTO'),
          _settingsCard([
            if (firebaseAvailable) ...[
              ListTile(
                leading: const Icon(Icons.person_outline, color: AppColors.info, size: 20),
                title: Text(
                  FirebaseAuth.instance.currentUser?.email ?? 'Nicht angemeldet',
                  style: const TextStyle(color: AppColors.text, fontSize: 14),
                ),
                subtitle: const Text('Daten werden in der Cloud gespeichert', style: TextStyle(color: AppColors.muted, fontSize: 11)),
              ),
              const Divider(color: AppColors.border, height: 1),
              ListTile(
                leading: const Icon(Icons.logout, color: AppColors.danger, size: 20),
                title: const Text('Abmelden', style: TextStyle(color: AppColors.danger, fontSize: 14)),
                onTap: () => _confirmLogout(context),
              ),
            ] else
              const ListTile(
                leading: Icon(Icons.cloud_off, color: AppColors.warning, size: 20),
                title: Text('Offline-Modus', style: TextStyle(color: AppColors.text, fontSize: 14)),
                subtitle: Text('Daten werden lokal gespeichert', style: TextStyle(color: AppColors.muted, fontSize: 11)),
              ),
          ]),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  Widget _sectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, left: 4),
      child: Text(title, style: const TextStyle(fontSize: 10, color: AppColors.muted, letterSpacing: 2)),
    );
  }

  Widget _settingsCard(List<Widget> children) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(children: children),
    );
  }

  Widget _sliderTile({
    required String label,
    required double value,
    required String suffix,
    required double min,
    required double max,
    required int divisions,
    required Color color,
    required ValueChanged<double> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(label, style: const TextStyle(color: AppColors.text, fontSize: 14)),
              Text(suffix, style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 14)),
            ],
          ),
          const SizedBox(height: 8),
          SliderTheme(
            data: SliderThemeData(
              activeTrackColor: color,
              inactiveTrackColor: AppColors.border,
              thumbColor: color,
              overlayColor: color.withValues(alpha: 0.2),
            ),
            child: Slider(
              value: value,
              min: min, max: max,
              divisions: divisions,
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }

  void _editDepot(BuildContext context, WidgetRef ref, settings) {
    final nameCtl = TextEditingController(text: settings.depotName);
    final addressCtl = TextEditingController(text: settings.depotAddress);
    final latCtl = TextEditingController(text: settings.depotLat.toString());
    final lonCtl = TextEditingController(text: settings.depotLon.toString());

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.card,
        title: const Text('Depot bearbeiten', style: TextStyle(color: AppColors.bright)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _dialogTextField(nameCtl, 'Name'),
            const SizedBox(height: 8),
            _dialogTextField(addressCtl, 'Adresse'),
            const SizedBox(height: 8),
            _dialogTextField(latCtl, 'Breitengrad'),
            const SizedBox(height: 8),
            _dialogTextField(lonCtl, 'Laengengrad'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Abbrechen', style: TextStyle(color: AppColors.muted)),
          ),
          ElevatedButton(
            onPressed: () {
              final lat = double.tryParse(latCtl.text);
              final lon = double.tryParse(lonCtl.text);
              if (lat != null && lon != null) {
                ref.read(settingsProvider.notifier).update(
                  settings.copyWith(depotName: nameCtl.text, depotAddress: addressCtl.text, depotLat: lat, depotLon: lon),
                );
                Navigator.pop(ctx);
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
            child: const Text('Speichern', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  void _confirmLogout(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.card,
        title: const Text('Abmelden?', style: TextStyle(color: AppColors.bright)),
        content: const Text('Du wirst zur Anmeldeseite weitergeleitet.', style: TextStyle(color: AppColors.text)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Abbrechen', style: TextStyle(color: AppColors.muted)),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              FirebaseAuth.instance.signOut();
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
            child: const Text('Abmelden', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  Widget _dialogTextField(TextEditingController ctl, String label) {
    return TextField(
      controller: ctl,
      style: const TextStyle(color: AppColors.text),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: AppColors.muted),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: AppColors.border)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: AppColors.border)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: AppColors.primary)),
        filled: true,
        fillColor: AppColors.cardAlt,
      ),
    );
  }
}
