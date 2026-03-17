import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import '../theme/app_theme.dart';
import '../providers/app_providers.dart';
import '../models/app_settings.dart';
import '../models/customer.dart';
import '../models/plan.dart';
import '../services/navigation_service.dart';
import '../widgets/depot_sheet.dart';

class MapScreen extends ConsumerStatefulWidget {
  const MapScreen({super.key});

  @override
  ConsumerState<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends ConsumerState<MapScreen> with SingleTickerProviderStateMixin {
  final MapController _mapController = MapController();
  bool _pickingDepot = false;
  late AnimationController _fabAnimController;
  late Animation<double> _fabPulse;

  @override
  void initState() {
    super.initState();
    _fabAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
    _fabPulse = Tween<double>(begin: 1.0, end: 1.08).animate(
      CurvedAnimation(parent: _fabAnimController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _fabAnimController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final planAsync = ref.watch(currentPlanProvider);
    final selectedDay = ref.watch(selectedDayProvider);
    final optimizingStatus = ref.watch(optimizingStatusProvider);
    final customersAsync = ref.watch(customersProvider);
    final needsReplan = ref.watch(needsReplanProvider);

    if (needsReplan && !_fabAnimController.isAnimating) {
      _fabAnimController.repeat(reverse: true);
    } else if (!needsReplan && _fabAnimController.isAnimating) {
      _fabAnimController.stop();
      _fabAnimController.reset();
    }

    final plan = planAsync.value;
    final depotPos = LatLng(settings.depotLat, settings.depotLon);

    return Stack(
      children: [
        // Map
        FlutterMap(
          mapController: _mapController,
          options: MapOptions(
            initialCenter: depotPos,
            initialZoom: 9,
            onTap: _pickingDepot ? (tapPos, latLng) {
              _setDepotFromMap(latLng);
            } : null,
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.duengerplaner.app',
            ),

            // Route polylines
            if (plan != null)
              PolylineLayer(
                polylines: _buildPolylines(plan, selectedDay, settings.depotLat, settings.depotLon),
              ),

            // Customer markers
            MarkerLayer(
              markers: <Marker>[
                // Depot marker (tappable)
                Marker(
                  point: depotPos,
                  width: 40, height: 40,
                  child: GestureDetector(
                    onTap: () => _showDepotSheet(settings),
                    child: Container(
                      decoration: BoxDecoration(
                        color: _pickingDepot ? AppColors.secondary : AppColors.primary,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2.5),
                        boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 6)],
                      ),
                      child: Icon(
                        _pickingDepot ? Icons.my_location : Icons.warehouse,
                        color: Colors.white, size: 20,
                      ),
                    ),
                  ),
                ),

                // Customer markers
                ..._buildCustomerMarkers(plan, selectedDay, customersAsync),
              ],
            ),
          ],
        ),

        // Stats chip top-left
        if (plan != null)
          Positioned(
            top: MediaQuery.of(context).padding.top + 8,
            left: 12,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.card.withValues(alpha: 0.95),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _statChip('${plan.dayCount} Tage', AppColors.secondary),
                  const SizedBox(width: 10),
                  _statChip('${plan.tourCount} Touren', AppColors.primary),
                  const SizedBox(width: 10),
                  _statChip('${plan.totalDistKm.toStringAsFixed(0)} km', AppColors.info),
                ],
              ),
            ),
          ),

        // Day filter bar at bottom — tap to open day picker
        if (plan != null)
          Positioned(
            bottom: 80,
            left: 12, right: 80,
            child: GestureDetector(
              onTap: () => _showDayPickerSheet(plan, selectedDay),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: AppColors.card.withValues(alpha: 0.95),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: selectedDay != null
                      ? AppColors.dayColor(selectedDay - 1).withValues(alpha: 0.5)
                      : AppColors.border),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.calendar_today,
                      size: 16,
                      color: selectedDay != null ? AppColors.dayColor(selectedDay - 1) : AppColors.muted,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        selectedDay != null ? 'Tag $selectedDay' : 'Alle Tage',
                        style: TextStyle(
                          color: selectedDay != null ? AppColors.dayColor(selectedDay - 1) : AppColors.text,
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    Text(
                      selectedDay != null
                          ? '${plan.tours.where((t) => t.dayNumber == selectedDay).length} Touren'
                          : '${plan.dayCount} Tage · ${plan.tourCount} Touren',
                      style: const TextStyle(color: AppColors.muted, fontSize: 11),
                    ),
                    const SizedBox(width: 6),
                    const Icon(Icons.expand_more, color: AppColors.muted, size: 18),
                  ],
                ),
              ),
            ),
          ),

        // FAB (animated when replan needed)
        Positioned(
          bottom: 90,
          right: 16,
          child: AnimatedBuilder(
            animation: _fabPulse,
            builder: (context, child) => Transform.scale(
              scale: _fabPulse.value,
              child: child,
            ),
            child: FloatingActionButton.extended(
              onPressed: planAsync.isLoading ? null : () => _startPlanning(),
              backgroundColor: needsReplan ? AppColors.secondary : AppColors.primary,
              icon: planAsync.isLoading
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.route, color: Colors.white),
              label: Text(
                planAsync.isLoading ? 'Berechne...' : (needsReplan ? 'NEU PLANEN' : 'PLANEN'),
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, letterSpacing: 1),
              ),
            ),
          ),
        ),

        // Optimizing overlay
        if (optimizingStatus != null)
          Positioned(
            top: MediaQuery.of(context).padding.top + 60,
            left: 20, right: 20,
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.card.withValues(alpha: 0.95),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
              ),
              child: Row(
                children: [
                  const SizedBox(
                    width: 20, height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(optimizingStatus, style: const TextStyle(color: AppColors.text, fontSize: 13)),
                  ),
                ],
              ),
            ),
          ),

        // Depot-picking banner
        if (_pickingDepot)
          Positioned(
            top: MediaQuery.of(context).padding.top + 8,
            left: 16, right: 16,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: AppColors.secondary.withValues(alpha: 0.95),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Icon(Icons.touch_app, color: Colors.white, size: 20),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Tippe auf die Karte, um das Depot zu setzen',
                      style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => setState(() => _pickingDepot = false),
                    child: const Icon(Icons.close, color: Colors.white, size: 20),
                  ),
                ],
              ),
            ),
          ),

        // OSRM status indicator (top-right, subtle)
        Positioned(
          top: MediaQuery.of(context).padding.top + 8,
          right: 12,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.card.withValues(alpha: 0.8),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.border.withValues(alpha: 0.5)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 6, height: 6,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: settings.useOSRM ? AppColors.success : AppColors.muted,
                  ),
                ),
                const SizedBox(width: 5),
                Text(
                  settings.useOSRM ? 'OSRM' : 'Haversine',
                  style: TextStyle(
                    color: settings.useOSRM ? AppColors.success.withValues(alpha: 0.8) : AppColors.muted,
                    fontSize: 9,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),

        // Depot info chip (top-right, when no plan — shifted below OSRM indicator)
        if (plan == null)
          Positioned(
            top: MediaQuery.of(context).padding.top + 32,
            right: 12,
            child: GestureDetector(
              onTap: () => _showDepotSheet(settings),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: AppColors.card.withValues(alpha: 0.95),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppColors.primary.withValues(alpha: 0.4)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.warehouse, color: AppColors.primary, size: 14),
                    const SizedBox(width: 6),
                    Text(
                      settings.depotName,
                      style: const TextStyle(color: AppColors.text, fontSize: 11, fontWeight: FontWeight.w500),
                    ),
                    const SizedBox(width: 4),
                    const Icon(Icons.edit, color: AppColors.muted, size: 12),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  List<Polyline> _buildPolylines(Plan plan, int? selectedDay, double depotLat, double depotLon) {
    final depot = LatLng(depotLat, depotLon);
    final polylines = <Polyline>[];
    int globalIdx = 0;

    for (final tour in plan.tours) {
      if (selectedDay != null && tour.dayNumber != selectedDay) {
        globalIdx++;
        continue;
      }

      final points = <LatLng>[depot];
      for (final stop in tour.stops) {
        points.add(LatLng(stop.lat, stop.lon));
      }
      points.add(depot);

      polylines.add(Polyline(
        points: points,
        color: AppColors.tourColor(globalIdx).withValues(alpha: 0.7),
        strokeWidth: 2.5,
      ));
      globalIdx++;
    }
    return polylines;
  }

  List<Marker> _buildCustomerMarkers(Plan? plan, int? selectedDay, AsyncValue<List<Customer>> customersAsync) {
    if (plan != null) {
      final markers = <Marker>[];
      int globalIdx = 0;
      for (final tour in plan.tours) {
        if (selectedDay != null && tour.dayNumber != selectedDay) {
          globalIdx++;
          continue;
        }
        final color = AppColors.tourColor(globalIdx);
        for (final stop in tour.stops) {
          markers.add(Marker(
            point: LatLng(stop.lat, stop.lon),
            width: 24, height: 24,
            child: GestureDetector(
              onTap: () => _showStopSheet(stop, color),
              child: Container(
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
                child: Center(
                  child: Text(
                    '${stop.stopOrder}',
                    style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ),
          ));
        }
        globalIdx++;
      }
      return markers;
    }

    // No plan — show raw customers
    final customers = customersAsync.value ?? [];
    return customers.map((c) => Marker(
      point: LatLng(c.lat, c.lon),
      width: 16, height: 16,
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.info,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 1),
        ),
      ),
    )).toList();
  }

  Widget _statChip(String text, Color color) {
    return Text(text, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.bold));
  }

  void _showDayPickerSheet(Plan plan, int? selectedDay) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.card,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: min(0.5, (plan.dayCount * 60 + 120) / MediaQuery.of(ctx).size.height),
          maxChildSize: 0.8,
          minChildSize: 0.2,
          expand: false,
          builder: (ctx, scrollController) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              child: ListView(
                controller: scrollController,
                children: [
                  // Handle bar
                  Center(
                    child: Container(
                      width: 40, height: 4,
                      decoration: BoxDecoration(
                        color: AppColors.muted.withValues(alpha: 0.3),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Center(child: Text('Tag auswaehlen', style: TextStyle(color: AppColors.bright, fontWeight: FontWeight.bold, fontSize: 16))),
                  const SizedBox(height: 16),

                  // "Alle" option
                  _dayOption(ctx, 'Alle Tage', null, selectedDay, '${plan.tourCount} Touren · ${plan.totalDistKm.toStringAsFixed(0)} km', AppColors.primary),
                  const SizedBox(height: 6),

                  // Per-day options
                  ...List.generate(plan.dayCount, (i) {
                    final day = i + 1;
                    final dayTours = plan.tours.where((t) => t.dayNumber == day).toList();
                    final dayDist = dayTours.fold<double>(0, (s, t) => s + t.totalDistKm);
                    final dayLoad = dayTours.fold<double>(0, (s, t) => s + t.totalLoadKg);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: _dayOption(
                        ctx,
                        'Tag $day',
                        day,
                        selectedDay,
                        '${dayTours.length} Touren · ${dayDist.toStringAsFixed(0)} km · ${fmtKg(dayLoad)}',
                        AppColors.dayColor(i),
                      ),
                    );
                  }),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _dayOption(BuildContext ctx, String label, int? day, int? selectedDay, String subtitle, Color color) {
    final active = day == selectedDay;
    return GestureDetector(
      onTap: () {
        ref.read(selectedDayProvider.notifier).state = day;
        Navigator.pop(ctx);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: active ? color.withValues(alpha: 0.12) : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: active ? color.withValues(alpha: 0.4) : AppColors.border),
        ),
        child: Row(
          children: [
            Container(
              width: 10, height: 10,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: active ? color : AppColors.muted.withValues(alpha: 0.4),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: TextStyle(
                    color: active ? color : AppColors.text,
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  )),
                  const SizedBox(height: 2),
                  Text(subtitle, style: const TextStyle(color: AppColors.muted, fontSize: 11)),
                ],
              ),
            ),
            if (active)
              Icon(Icons.check_circle, color: color, size: 20),
          ],
        ),
      ),
    );
  }

  void _showStopSheet(TourStop stop, Color color) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 32, height: 32,
                  decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(8)),
                  child: Center(child: Text('${stop.stopOrder}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(stop.customerName, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.bright)),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (stop.address.isNotEmpty)
              Text(stop.address, style: const TextStyle(color: AppColors.textSecondary, fontSize: 13)),
            const SizedBox(height: 8),
            Text('${fmtKg(stop.demandKg)}', style: TextStyle(color: color, fontSize: 15, fontWeight: FontWeight.bold)),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  NavigationService.navigateToStop(stop.lat, stop.lon);
                },
                icon: const Icon(Icons.navigation, color: Colors.white),
                label: const Text('Navigieren', style: TextStyle(color: Colors.white)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.success,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  void _setDepotFromMap(LatLng pos) {
    final settings = ref.read(settingsProvider);
    ref.read(settingsProvider.notifier).update(
      settings.copyWith(depotLat: pos.latitude, depotLon: pos.longitude),
    );
    setState(() => _pickingDepot = false);
    _mapController.move(pos, _mapController.camera.zoom);
  }

  void _showDepotSheet(AppSettings settings) async {
    final result = await showModalBottomSheet<DepotSheetResult>(
      context: context,
      backgroundColor: AppColors.card,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => DepotSheet(
        initialName: settings.depotName,
        initialLat: settings.depotLat,
        initialLon: settings.depotLon,
      ),
    );

    if (result == null) return;

    if (result.pickOnMap) {
      setState(() => _pickingDepot = true);
      return;
    }

    ref.read(settingsProvider.notifier).update(
      settings.copyWith(depotName: result.name, depotLat: result.lat, depotLon: result.lon),
    );
    _mapController.move(LatLng(result.lat, result.lon), _mapController.camera.zoom);
  }

  Future<void> _startPlanning() async {
    final customers = ref.read(customersProvider).value ?? [];
    if (customers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Keine Kunden vorhanden. Importiere zuerst eine CSV-Datei.')),
      );
      return;
    }

    final settings = ref.read(settingsProvider);
    ref.read(selectedDayProvider.notifier).state = null;
    ref.read(needsReplanProvider.notifier).state = false;

    await ref.read(currentPlanProvider.notifier).solve(
      customers: customers,
      settings: settings,
      onProgress: (status) {
        ref.read(optimizingStatusProvider.notifier).state = status;
      },
    );

    ref.read(optimizingStatusProvider.notifier).state = null;
  }
}
