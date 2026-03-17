import 'dart:async';
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../services/geocoding_service.dart';

class DepotSheetResult {
  final String name;
  final double lat;
  final double lon;
  final bool pickOnMap;

  DepotSheetResult({required this.name, required this.lat, required this.lon, this.pickOnMap = false});
}

class DepotSheet extends StatefulWidget {
  final String initialName;
  final double initialLat;
  final double initialLon;

  const DepotSheet({
    super.key,
    required this.initialName,
    required this.initialLat,
    required this.initialLon,
  });

  @override
  State<DepotSheet> createState() => _DepotSheetState();
}

class _DepotSheetState extends State<DepotSheet> {
  late final TextEditingController _nameCtl;
  late final TextEditingController _latCtl;
  late final TextEditingController _lonCtl;
  final TextEditingController _addressCtl = TextEditingController();

  List<GeocodingResult> _results = [];
  bool _searching = false;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _nameCtl = TextEditingController(text: widget.initialName);
    _latCtl = TextEditingController(text: widget.initialLat.toStringAsFixed(6));
    _lonCtl = TextEditingController(text: widget.initialLon.toStringAsFixed(6));
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _nameCtl.dispose();
    _latCtl.dispose();
    _lonCtl.dispose();
    _addressCtl.dispose();
    super.dispose();
  }

  void _onAddressChanged(String value) {
    _debounce?.cancel();
    if (value.trim().length < 3) {
      setState(() => _results = []);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 500), () => _search(value));
  }

  Future<void> _search(String query) async {
    setState(() => _searching = true);
    try {
      final results = await GeocodingService.search(query);
      if (mounted) setState(() { _results = results; _searching = false; });
    } catch (_) {
      if (mounted) setState(() => _searching = false);
    }
  }

  void _selectResult(GeocodingResult result) {
    // Extract short name from display_name (first part before first comma)
    final shortName = result.displayName.split(',').first.trim();
    setState(() {
      _nameCtl.text = shortName;
      _latCtl.text = result.lat.toStringAsFixed(6);
      _lonCtl.text = result.lon.toStringAsFixed(6);
      _addressCtl.text = result.displayName;
      _results = [];
    });
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 20, right: 20, top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            children: [
              Container(
                width: 36, height: 36,
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.warehouse, color: Colors.white, size: 20),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text('Depot / Startpunkt', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.bright)),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Address search
          TextField(
            controller: _addressCtl,
            onChanged: _onAddressChanged,
            style: const TextStyle(color: AppColors.text, fontSize: 14),
            decoration: InputDecoration(
              hintText: 'Adresse suchen...',
              hintStyle: const TextStyle(color: AppColors.muted, fontSize: 13),
              prefixIcon: const Icon(Icons.search, color: AppColors.muted, size: 20),
              suffixIcon: _searching
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary)),
                  )
                : _addressCtl.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear, color: AppColors.muted, size: 18),
                      onPressed: () => setState(() { _addressCtl.clear(); _results = []; }),
                    )
                  : null,
              filled: true,
              fillColor: AppColors.cardAlt,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.border)),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.border)),
              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.success)),
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            ),
          ),

          // Search results
          if (_results.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: 4),
              constraints: const BoxConstraints(maxHeight: 180),
              decoration: BoxDecoration(
                color: AppColors.cardAlt,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.border),
              ),
              child: ListView.separated(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                itemCount: _results.length,
                separatorBuilder: (_, __) => const Divider(height: 1, color: AppColors.border),
                itemBuilder: (ctx, i) {
                  final r = _results[i];
                  return InkWell(
                    onTap: () => _selectResult(r),
                    borderRadius: BorderRadius.circular(i == 0 ? 10 : 0),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      child: Row(
                        children: [
                          const Icon(Icons.location_on, color: AppColors.success, size: 16),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              r.displayName,
                              style: const TextStyle(color: AppColors.text, fontSize: 12),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),

          const SizedBox(height: 12),

          // Name
          _field(_nameCtl, 'Name', Icons.label_outline),
          const SizedBox(height: 10),

          // Lat/Lon
          Row(
            children: [
              Expanded(child: _field(_latCtl, 'Breitengrad', Icons.north)),
              const SizedBox(width: 10),
              Expanded(child: _field(_lonCtl, 'Laengengrad', Icons.east)),
            ],
          ),
          const SizedBox(height: 16),

          // Pick on map
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () {
                Navigator.pop(context, DepotSheetResult(
                  name: _nameCtl.text,
                  lat: double.tryParse(_latCtl.text) ?? widget.initialLat,
                  lon: double.tryParse(_lonCtl.text) ?? widget.initialLon,
                  pickOnMap: true,
                ));
              },
              icon: const Icon(Icons.touch_app, size: 18),
              label: const Text('Auf Karte antippen'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.secondary,
                side: const BorderSide(color: AppColors.secondary),
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ),
          const SizedBox(height: 10),

          // Save
          SizedBox(
            width: double.infinity,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                gradient: const LinearGradient(colors: [AppColors.primary, AppColors.secondary]),
              ),
              child: ElevatedButton(
                onPressed: () {
                  final lat = double.tryParse(_latCtl.text);
                  final lon = double.tryParse(_lonCtl.text);
                  if (lat != null && lon != null) {
                    Navigator.pop(context, DepotSheetResult(name: _nameCtl.text, lat: lat, lon: lon));
                  }
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  shadowColor: Colors.transparent,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: const Text('Speichern', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _field(TextEditingController ctl, String label, IconData icon) {
    return TextField(
      controller: ctl,
      style: const TextStyle(color: AppColors.text, fontSize: 14),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: AppColors.muted, fontSize: 12),
        prefixIcon: Icon(icon, color: AppColors.muted, size: 18),
        filled: true,
        fillColor: AppColors.cardAlt,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.border)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.border)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.primary)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      ),
    );
  }
}
