import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import 'package:uuid/uuid.dart';
import 'dart:convert';
import '../theme/app_theme.dart';
import '../providers/app_providers.dart';
import '../models/customer.dart';
import '../services/csv_parser.dart';

class CsvImportScreen extends ConsumerStatefulWidget {
  const CsvImportScreen({super.key});

  @override
  ConsumerState<CsvImportScreen> createState() => _CsvImportScreenState();
}

class _CsvImportScreenState extends ConsumerState<CsvImportScreen> {
  CsvParseResult? _csvData;
  ColumnMapping _mapping = ColumnMapping();
  String? _fileName;
  String? _error;
  List<CsvImportWarning> _warnings = [];
  List<Customer> _pendingCustomers = [];
  Set<int> _removedWarningIndices = {};
  bool _importing = false;
  bool _validated = false;

  Future<void> _pickFile() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['csv', 'tsv', 'txt'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;

    try {
      final file = result.files.first;
      String text;
      if (file.bytes != null) {
        text = utf8.decode(file.bytes!, allowMalformed: true);
      } else {
        throw Exception('Datei konnte nicht gelesen werden');
      }

      final parsed = parseCsv(text);
      if (parsed.headers.isEmpty) throw Exception('Keine Spaltenueberschriften gefunden');
      if (parsed.rows.isEmpty) throw Exception('Keine Datenzeilen gefunden');

      setState(() {
        _csvData = parsed;
        _fileName = file.name;
        _mapping = autoMapColumns(parsed.headers);
        _error = null;
        _warnings = [];
        _pendingCustomers = [];
        _removedWarningIndices = {};
        _validated = false;
      });
    } catch (e) {
      setState(() => _error = e.toString());
    }
  }

  void _validate() {
    if (_csvData == null) return;

    final uuid = const Uuid();
    final hasCoords = _mapping.lat >= 0 && _mapping.lon >= 0;
    final customers = <Customer>[];
    final warnings = <CsvImportWarning>[];
    final settings = ref.read(settingsProvider);

    for (int i = 0; i < _csvData!.rows.length; i++) {
      final row = _csvData!.rows[i];
      final name = _mapping.name >= 0 && _mapping.name < row.length
          ? row[_mapping.name]
          : 'Kunde ${i + 1}';

      double? lat, lon;
      if (hasCoords) {
        final rawLat = _mapping.lat < row.length ? row[_mapping.lat] : '';
        final rawLon = _mapping.lon < row.length ? row[_mapping.lon] : '';
        lat = parseCoord(rawLat);
        lon = parseCoord(rawLon);

        if (lat == null || lon == null) {
          warnings.add(CsvImportWarning(row: i + 1, field: 'Koordinaten', rawValue: '$rawLat / $rawLon', message: 'Ungueltige Koordinaten'));
          continue;
        }

        final validation = validateCoord(lat, lon);
        if (!validation.valid) {
          warnings.add(CsvImportWarning(row: i + 1, field: 'Koordinaten', rawValue: '$lat, $lon', message: validation.warning ?? 'Unplausibel'));
          continue;
        }
      } else {
        lat = settings.depotLat;
        lon = settings.depotLon;
      }

      final rawDemand = _mapping.demand >= 0 && _mapping.demand < row.length ? row[_mapping.demand] : '';
      final demand = (parseNum(rawDemand) ?? 100).clamp(1, settings.truckCapacityKg);

      final timeStart = _mapping.timeStart >= 0 && _mapping.timeStart < row.length
          ? int.tryParse(row[_mapping.timeStart]) ?? 7 : 7;
      final timeEnd = _mapping.timeEnd >= 0 && _mapping.timeEnd < row.length
          ? int.tryParse(row[_mapping.timeEnd]) ?? 18 : 18;

      customers.add(Customer(
        id: uuid.v4(),
        name: name,
        lat: lat!,
        lon: lon!,
        demandKg: demand.toDouble(),
        timeWindowStart: timeStart,
        timeWindowEnd: timeEnd,
      ));
    }

    // IQR outlier detection
    if (hasCoords && customers.length > 4) {
      final lats = customers.map((c) => c.lat).toList();
      final lons = customers.map((c) => c.lon).toList();
      final outliers = detectOutliers(lats, lons);
      for (final idx in outliers) {
        warnings.add(CsvImportWarning(
          row: idx + 1,
          field: 'Position',
          rawValue: '${customers[idx].lat}, ${customers[idx].lon}',
          message: 'Moeglicher Ausreisser (IQR)',
          customerIndex: idx,
        ));
      }
    }

    setState(() {
      _pendingCustomers = customers;
      _warnings = warnings;
      _removedWarningIndices = {};
      _validated = true;
    });

    // No warnings → import directly
    if (warnings.isEmpty) {
      _doImport();
    }
  }

  Future<void> _doImport() async {
    setState(() => _importing = true);

    // Remove customers marked for removal (reverse order to preserve indices)
    final indicesToRemove = _removedWarningIndices
        .map((wi) => _warnings[wi].customerIndex)
        .where((ci) => ci != null)
        .cast<int>()
        .toList()
      ..sort((a, b) => b.compareTo(a));
    for (final idx in indicesToRemove) {
      if (idx < _pendingCustomers.length) {
        _pendingCustomers.removeAt(idx);
      }
    }

    if (_pendingCustomers.isNotEmpty) {
      await ref.read(customersProvider.notifier).addCustomers(_pendingCustomers);
    }

    setState(() => _importing = false);

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${_pendingCustomers.length} Kunden importiert'), backgroundColor: AppColors.success),
      );
      ref.read(tabIndexProvider.notifier).state = 0; // Switch to map
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('CSV Import', style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: AppColors.card,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_csvData == null) ...[
            // File picker area
            GestureDetector(
              onTap: _pickFile,
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 48),
                decoration: BoxDecoration(
                  border: Border.all(color: AppColors.borderLight, width: 2, strokeAlign: BorderSide.strokeAlignInside),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  children: [
                    Icon(Icons.upload_file, size: 48, color: AppColors.muted.withValues(alpha: 0.5)),
                    const SizedBox(height: 12),
                    const Text('CSV-Datei auswaehlen', style: TextStyle(color: AppColors.textSecondary, fontSize: 14)),
                    const SizedBox(height: 4),
                    const Text('Unterstuetzt .csv, .tsv, .txt', style: TextStyle(color: AppColors.muted, fontSize: 11)),
                  ],
                ),
              ),
            ),
          ] else ...[
            // File info
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.card,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: [
                  const Icon(Icons.description, color: AppColors.success),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_fileName!, style: const TextStyle(color: AppColors.success, fontWeight: FontWeight.bold, fontSize: 13)),
                        Text('${_csvData!.rows.length} Zeilen', style: const TextStyle(color: AppColors.muted, fontSize: 11)),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() { _csvData = null; _fileName = null; _warnings = []; }),
                    child: const Text('Andere Datei', style: TextStyle(color: AppColors.danger, fontSize: 11)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Column mapping
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text('SPALTEN-ZUORDNUNG', style: TextStyle(fontSize: 10, color: AppColors.muted, letterSpacing: 2)),
            ),
            _mappingGrid(),
            const SizedBox(height: 16),

            // Preview
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text('VORSCHAU', style: TextStyle(fontSize: 10, color: AppColors.muted, letterSpacing: 2)),
            ),
            _previewTable(),
            const SizedBox(height: 16),

            // Warnings with remove option
            if (_warnings.isNotEmpty && _validated) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    const Text('WARNUNGEN', style: TextStyle(fontSize: 10, color: AppColors.warning, letterSpacing: 2)),
                    const SizedBox(width: 8),
                    Text('${_warnings.length}', style: const TextStyle(fontSize: 10, color: AppColors.warning, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
              ..._warnings.asMap().entries.map((entry) {
                final wi = entry.key;
                final w = entry.value;
                final isRemoved = _removedWarningIndices.contains(wi);
                final canRemove = w.customerIndex != null;

                return Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: isRemoved
                        ? AppColors.danger.withValues(alpha: 0.08)
                        : AppColors.warning.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: isRemoved
                        ? AppColors.danger.withValues(alpha: 0.2)
                        : AppColors.warning.withValues(alpha: 0.2)),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        isRemoved ? Icons.remove_circle : Icons.warning_amber,
                        color: isRemoved ? AppColors.danger : AppColors.warning,
                        size: 16,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Zeile ${w.row}: ${w.message} (${w.rawValue})',
                          style: TextStyle(
                            color: isRemoved ? AppColors.muted : AppColors.warning,
                            fontSize: 11,
                            decoration: isRemoved ? TextDecoration.lineThrough : null,
                          ),
                        ),
                      ),
                      if (canRemove)
                        GestureDetector(
                          onTap: () => setState(() {
                            if (isRemoved) {
                              _removedWarningIndices.remove(wi);
                            } else {
                              _removedWarningIndices.add(wi);
                            }
                          }),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: isRemoved
                                  ? AppColors.success.withValues(alpha: 0.15)
                                  : AppColors.danger.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              isRemoved ? 'Behalten' : 'Entfernen',
                              style: TextStyle(
                                color: isRemoved ? AppColors.success : AppColors.danger,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              }),
              const SizedBox(height: 12),
              // Import button after reviewing warnings
              SizedBox(
                width: double.infinity, height: 48,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    gradient: const LinearGradient(colors: [AppColors.success, AppColors.info]),
                  ),
                  child: ElevatedButton(
                    onPressed: _importing ? null : _doImport,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.transparent,
                      shadowColor: Colors.transparent,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: _importing
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : Text(
                          '${_pendingCustomers.length - _removedWarningIndices.where((wi) => _warnings[wi].customerIndex != null).length} Kunden importieren',
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                        ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],

            // Import button (before validation)
            if (!_validated) SizedBox(
              width: double.infinity, height: 48,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  gradient: const LinearGradient(colors: [AppColors.success, AppColors.info]),
                ),
                child: ElevatedButton(
                  onPressed: _importing ? null : _validate,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.transparent,
                    shadowColor: Colors.transparent,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: _importing
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : Text('${_csvData!.rows.length} Kunden importieren', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                ),
              ),
            ),
          ],

          if (_error != null)
            Container(
              margin: const EdgeInsets.only(top: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.danger.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.danger.withValues(alpha: 0.3)),
              ),
              child: Text(_error!, style: const TextStyle(color: AppColors.danger, fontSize: 12)),
            ),
        ],
      ),
    );
  }

  Widget _mappingGrid() {
    final fields = [
      ('Kundenname', 'name', _mapping.name, (int v) => setState(() => _mapping = _mapping.copyWith(name: v))),
      ('Breitengrad', 'lat', _mapping.lat, (int v) => setState(() => _mapping = _mapping.copyWith(lat: v))),
      ('Laengengrad', 'lon', _mapping.lon, (int v) => setState(() => _mapping = _mapping.copyWith(lon: v))),
      ('Duenger (kg)', 'demand', _mapping.demand, (int v) => setState(() => _mapping = _mapping.copyWith(demand: v))),
      ('Zeitfenster Von', 'timeStart', _mapping.timeStart, (int v) => setState(() => _mapping = _mapping.copyWith(timeStart: v))),
      ('Zeitfenster Bis', 'timeEnd', _mapping.timeEnd, (int v) => setState(() => _mapping = _mapping.copyWith(timeEnd: v))),
    ];

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: fields.map((f) {
        final (label, _, value, onChanged) = f;
        return SizedBox(
          width: (MediaQuery.of(context).size.width - 48) / 2,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(fontSize: 10, color: AppColors.muted)),
              const SizedBox(height: 4),
              Container(
                decoration: BoxDecoration(
                  color: AppColors.cardAlt,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: value >= 0 ? AppColors.success : AppColors.border),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: DropdownButton<int>(
                  value: value,
                  isExpanded: true,
                  dropdownColor: AppColors.card,
                  underline: const SizedBox(),
                  style: TextStyle(color: value >= 0 ? AppColors.text : AppColors.muted, fontSize: 12),
                  items: [
                    const DropdownMenuItem(value: -1, child: Text('-- nicht zugeordnet --', style: TextStyle(color: AppColors.muted, fontSize: 12))),
                    ..._csvData!.headers.asMap().entries.map((e) =>
                      DropdownMenuItem(value: e.key, child: Text(e.value, style: const TextStyle(fontSize: 12))),
                    ),
                  ],
                  onChanged: (v) => onChanged(v ?? -1),
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _previewTable() {
    if (_csvData == null) return const SizedBox();
    final previewRows = _csvData!.rows.take(5).toList();

    return Container(
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          headingRowColor: WidgetStateProperty.all(AppColors.cardAlt),
          dataRowColor: WidgetStateProperty.all(Colors.transparent),
          columns: _csvData!.headers.asMap().entries.map((e) {
            final isMapped = [_mapping.name, _mapping.lat, _mapping.lon, _mapping.demand, _mapping.timeStart, _mapping.timeEnd].contains(e.key);
            return DataColumn(
              label: Text(e.value, style: TextStyle(
                color: isMapped ? AppColors.success : AppColors.muted,
                fontWeight: isMapped ? FontWeight.bold : FontWeight.normal,
                fontSize: 11,
              )),
            );
          }).toList(),
          rows: previewRows.map((row) => DataRow(
            cells: row.asMap().entries.map((e) => DataCell(
              Text(e.value, style: const TextStyle(color: AppColors.textSecondary, fontSize: 11), overflow: TextOverflow.ellipsis),
            )).toList(),
          )).toList(),
        ),
      ),
    );
  }
}
