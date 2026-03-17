import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../theme/app_theme.dart';
import '../providers/app_providers.dart';
import '../models/plan.dart';
import '../services/navigation_service.dart';
import '../services/osrm_service.dart';

class ToursScreen extends ConsumerStatefulWidget {
  const ToursScreen({super.key});

  @override
  ConsumerState<ToursScreen> createState() => _ToursScreenState();
}

class _ToursScreenState extends ConsumerState<ToursScreen> with SingleTickerProviderStateMixin {
  String? _expandedTourId;
  Map<String, double>? _verifiedDistances;
  bool _verifying = false;
  late AnimationController _replanAnimController;
  late Animation<double> _replanPulse;

  @override
  void initState() {
    super.initState();
    _replanAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
    _replanPulse = Tween<double>(begin: 1.0, end: 1.06).animate(
      CurvedAnimation(parent: _replanAnimController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _replanAnimController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final planAsync = ref.watch(currentPlanProvider);
    final settings = ref.watch(settingsProvider);
    final needsReplan = ref.watch(needsReplanProvider);

    if (needsReplan && !_replanAnimController.isAnimating) {
      _replanAnimController.repeat(reverse: true);
    } else if (!needsReplan && _replanAnimController.isAnimating) {
      _replanAnimController.stop();
      _replanAnimController.reset();
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Touren', style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 1)),
        backgroundColor: AppColors.card,
        elevation: 0,
      ),
      body: planAsync.when(
        loading: () => const Center(child: CircularProgressIndicator(color: AppColors.primary)),
        error: (e, _) => Center(child: Text('Fehler: $e', style: const TextStyle(color: AppColors.danger))),
        data: (plan) {
          if (plan == null) return _emptyState();
          return _buildPlanView(plan, settings.depotLat, settings.depotLon, needsReplan);
        },
      ),
    );
  }

  Widget _emptyState() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.local_shipping_outlined, size: 80, color: AppColors.muted.withValues(alpha: 0.3)),
          const SizedBox(height: 16),
          const Text('Noch kein Plan erstellt', style: TextStyle(color: AppColors.muted, fontSize: 16)),
          const SizedBox(height: 8),
          const Text('Wechsle zur Karte und tippe "PLANEN"', style: TextStyle(color: AppColors.muted, fontSize: 13)),
        ],
      ),
    );
  }

  Widget _buildPlanView(Plan plan, double depotLat, double depotLon, bool needsReplan) {
    final days = plan.days;

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        // Summary cards
        Row(
          children: [
            _summaryCard('Tage', '${plan.dayCount}', AppColors.secondary),
            const SizedBox(width: 8),
            _summaryCard('Touren', '${plan.tourCount}', AppColors.primary),
            const SizedBox(width: 8),
            _summaryCard('${plan.dayCount} Tage\nGesamt', '${plan.totalDistKm.toStringAsFixed(0)} km', AppColors.info),
          ],
        ),
        const SizedBox(height: 12),

        // Replan button (animated when settings changed)
        AnimatedBuilder(
          animation: _replanPulse,
          builder: (context, child) => Transform.scale(
            scale: _replanPulse.value,
            child: child,
          ),
          child: SizedBox(
            width: double.infinity,
            child: needsReplan
              ? DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    gradient: const LinearGradient(colors: [AppColors.primary, AppColors.secondary]),
                  ),
                  child: ElevatedButton.icon(
                    onPressed: () => _replan(),
                    icon: const Icon(Icons.refresh, size: 16, color: Colors.white),
                    label: const Text('Neu planen', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.transparent,
                      shadowColor: Colors.transparent,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                )
              : OutlinedButton.icon(
                  onPressed: () => _replan(),
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text('Neu planen'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.primary,
                    side: const BorderSide(color: AppColors.primary),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
          ),
        ),

        // Verify button
        const SizedBox(height: 6),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: _verifying ? null : () => _verifyDistances(plan, depotLat, depotLon),
            icon: _verifying
              ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.info))
              : const Icon(Icons.fact_check_outlined, size: 16),
            label: Text(_verifying ? 'Verifiziere...' : 'Distanzen verifizieren (OSRM Route API)'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.info,
              side: const BorderSide(color: AppColors.info),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ),

        // Verification results
        if (_verifiedDistances != null) ...[
          const SizedBox(height: 8),
          _verificationResults(plan),
        ],

        // OSRM warning
        if (plan.distanceMode == 'haversine')
          Container(
            margin: const EdgeInsets.only(top: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.warning.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.warning.withValues(alpha: 0.3)),
            ),
            child: Row(
              children: [
                const Icon(Icons.warning_amber, color: AppColors.warning, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Distanzen per Luftlinie berechnet (OSRM nicht verfuegbar)',
                    style: TextStyle(color: AppColors.warning, fontSize: 12),
                  ),
                ),
              ],
            ),
          ),

        const SizedBox(height: 16),

        // Day groups
        for (final day in days) ...[
          _dayHeader(day),
          const SizedBox(height: 8),
          for (final tour in day.tours)
            _tourCard(tour, depotLat, depotLon),
          const SizedBox(height: 12),
        ],
      ],
    );
  }

  Widget _summaryCard(String label, String value, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          children: [
            Text(value, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: color)),
            const SizedBox(height: 4),
            Text(label, style: const TextStyle(fontSize: 10, color: AppColors.muted, letterSpacing: 1)),
          ],
        ),
      ),
    );
  }

  Widget _dayHeader(PlanDay day) {
    final color = AppColors.dayColor(day.dayNumber - 1);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Row(
        children: [
          Container(
            width: 28, height: 28,
            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(8)),
            child: Center(child: Text('${day.dayNumber}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13))),
          ),
          const SizedBox(width: 10),
          Text('Tag ${day.dayNumber}', style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 15)),
          const Spacer(),
          Text('${day.tours.length} Touren', style: TextStyle(color: color.withValues(alpha: 0.7), fontSize: 12)),
          const SizedBox(width: 8),
          Text('${day.totalDistKm.toStringAsFixed(0)} km', style: TextStyle(color: color.withValues(alpha: 0.7), fontSize: 12)),
          const SizedBox(width: 8),
          Text(fmtKg(day.totalLoadKg), style: TextStyle(color: color.withValues(alpha: 0.7), fontSize: 12)),
        ],
      ),
    );
  }

  Widget _tourCard(Tour tour, double depotLat, double depotLon) {
    final isExpanded = _expandedTourId == tour.id;
    final color = AppColors.tourColor(tour.tourIndex + (tour.dayNumber - 1) * 10);
    final navChunks = NavigationService.buildNavChunks(
      stops: tour.stops,
      depotLat: depotLat,
      depotLon: depotLon,
    );

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: isExpanded ? color.withValues(alpha: 0.4) : AppColors.border),
      ),
      child: Column(
        children: [
          // Header
          InkWell(
            onTap: () => setState(() => _expandedTourId = isExpanded ? null : tour.id),
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Container(
                    width: 6, height: 40,
                    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Tour ${tour.tourIndex + 1}', style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 14)),
                        const SizedBox(height: 4),
                        Text(
                          '${tour.stopCount} Stopps  ·  ${fmtKg(tour.totalLoadKg)}  ·  ${tour.totalDistKm.toStringAsFixed(1)} km  ·  ${tour.durationIsEstimate ? '~' : ''}${_fmtDuration(tour.totalDurationMin)}',
                          style: const TextStyle(color: AppColors.muted, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  // Utilization badge
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: _utilizationColor(tour.utilizationPercent).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${tour.utilizationPercent.toInt()}%',
                      style: TextStyle(
                        color: _utilizationColor(tour.utilizationPercent),
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(isExpanded ? Icons.expand_less : Icons.expand_more, color: AppColors.muted),
                ],
              ),
            ),
          ),

          // Expanded content
          if (isExpanded) ...[
            const Divider(height: 1, color: AppColors.border),

            // Navigation chips
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: navChunks.map((chunk) => ActionChip(
                  avatar: Icon(Icons.navigation, size: 14, color: color),
                  label: Text(chunk.label, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w500)),
                  backgroundColor: color.withValues(alpha: 0.1),
                  side: BorderSide(color: color.withValues(alpha: 0.3)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                  onPressed: () => NavigationService.launchNavChunk(chunk),
                )).toList(),
              ),
            ),

            // Stop list
            ...tour.stops.asMap().entries.map((entry) {
              final idx = entry.key;
              final stop = entry.value;
              final cumLoad = tour.stops.sublist(0, idx + 1).fold<double>(0, (s, st) => s + st.demandKg);

              return _stopRow(tour, idx, stop, cumLoad, color);
            }),
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }

  Widget _stopRow(Tour tour, int idx, TourStop stop, double cumLoad, Color tourColor) {
    return InkWell(
      onTap: () {
        ref.read(currentPlanProvider.notifier).updateStopChecked(tour.id, idx, !stop.checked);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: stop.checked ? AppColors.cardAlt.withValues(alpha: 0.5) : Colors.transparent,
          border: Border(bottom: BorderSide(color: AppColors.border.withValues(alpha: 0.3))),
        ),
        child: Row(
          children: [
            // Checkbox
            SizedBox(
              width: 28, height: 28,
              child: Checkbox(
                value: stop.checked,
                onChanged: (v) {
                  ref.read(currentPlanProvider.notifier).updateStopChecked(tour.id, idx, v ?? false);
                },
                activeColor: AppColors.success,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                side: BorderSide(color: stop.checked ? AppColors.success : AppColors.muted, width: 2),
              ),
            ),
            const SizedBox(width: 8),

            // Stop number
            Container(
              width: 24, height: 24,
              decoration: BoxDecoration(
                color: stop.checked ? AppColors.muted.withValues(alpha: 0.3) : tourColor,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Center(
                child: Text('${stop.stopOrder}', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
              ),
            ),
            const SizedBox(width: 10),

            // Info
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    stop.customerName,
                    style: TextStyle(
                      color: stop.checked ? AppColors.muted : AppColors.text,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      decoration: stop.checked ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${fmtKg(stop.demandKg)}  ·  kum. ${fmtKg(cumLoad)}',
                    style: TextStyle(color: AppColors.muted, fontSize: 10),
                  ),
                ],
              ),
            ),

            // Single navigation chip
            GestureDetector(
              onTap: () => NavigationService.navigateToStop(stop.lat, stop.lon),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: tourColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: tourColor.withValues(alpha: 0.25)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.navigation, size: 12, color: tourColor),
                    const SizedBox(width: 3),
                    Text('Nav', style: TextStyle(color: tourColor, fontSize: 10, fontWeight: FontWeight.w500)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _fmtDuration(double minutes) {
    final h = minutes ~/ 60;
    final m = (minutes % 60).round();
    if (h > 0) return '${h}h ${m}min';
    return '${m}min';
  }

  Color _utilizationColor(double pct) {
    if (pct >= 85) return AppColors.success;
    if (pct >= 60) return AppColors.info;
    return AppColors.warning;
  }

  Widget _verificationResults(Plan plan) {
    final verified = _verifiedDistances!;
    double totalPlanned = 0;
    double totalVerified = 0;

    final rows = <Widget>[];
    for (final tour in plan.tours) {
      final planned = tour.totalDistKm;
      final actual = verified[tour.id];
      totalPlanned += planned;

      if (actual == null || actual < 0) {
        rows.add(Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Text(
            'Tour ${tour.tourIndex + 1} (Tag ${tour.dayNumber}): ${planned.toStringAsFixed(1)} km — Fehler',
            style: const TextStyle(color: AppColors.danger, fontSize: 11),
          ),
        ));
        continue;
      }

      totalVerified += actual;
      final diff = actual - planned;
      final diffPct = planned > 0 ? (diff / planned * 100) : 0.0;
      final diffColor = diff.abs() < planned * 0.05
          ? AppColors.success
          : diff.abs() < planned * 0.15
              ? AppColors.warning
              : AppColors.danger;

      rows.add(Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'Tour ${tour.tourIndex + 1} (Tag ${tour.dayNumber})',
                style: const TextStyle(color: AppColors.textSecondary, fontSize: 11),
              ),
            ),
            Text(
              '${planned.toStringAsFixed(1)} km',
              style: const TextStyle(color: AppColors.muted, fontSize: 11),
            ),
            const SizedBox(width: 8),
            const Text('→', style: TextStyle(color: AppColors.muted, fontSize: 11)),
            const SizedBox(width: 8),
            Text(
              '${actual.toStringAsFixed(1)} km',
              style: TextStyle(color: diffColor, fontWeight: FontWeight.bold, fontSize: 11),
            ),
            const SizedBox(width: 6),
            Text(
              '(${diff >= 0 ? '+' : ''}${diffPct.toStringAsFixed(0)}%)',
              style: TextStyle(color: diffColor, fontSize: 10),
            ),
          ],
        ),
      ));
    }

    final totalDiff = totalVerified - totalPlanned;
    final totalDiffPct = totalPlanned > 0 ? (totalDiff / totalPlanned * 100) : 0.0;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.info.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('VERIFIZIERUNG (OSRM Route API)', style: TextStyle(fontSize: 10, color: AppColors.info, letterSpacing: 1)),
          const SizedBox(height: 8),
          ...rows,
          const Divider(color: AppColors.border, height: 16),
          Row(
            children: [
              const Expanded(child: Text('Gesamt', style: TextStyle(color: AppColors.text, fontWeight: FontWeight.bold, fontSize: 12))),
              Text('${totalPlanned.toStringAsFixed(0)} km', style: const TextStyle(color: AppColors.muted, fontSize: 12)),
              const SizedBox(width: 8),
              const Text('→', style: TextStyle(color: AppColors.muted, fontSize: 12)),
              const SizedBox(width: 8),
              Text(
                '${totalVerified.toStringAsFixed(0)} km',
                style: const TextStyle(color: AppColors.info, fontWeight: FontWeight.bold, fontSize: 12),
              ),
              const SizedBox(width: 6),
              Text(
                '(${totalDiff >= 0 ? '+' : ''}${totalDiffPct.toStringAsFixed(1)}%)',
                style: TextStyle(
                  color: totalDiff.abs() < totalPlanned * 0.05 ? AppColors.success : AppColors.warning,
                  fontWeight: FontWeight.bold,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _verifyDistances(Plan plan, double depotLat, double depotLon) async {
    setState(() { _verifying = true; _verifiedDistances = null; });

    final tourData = plan.tours.map((t) => {
      'id': t.id,
      'stopLats': t.stops.map((s) => s.lat).toList(),
      'stopLons': t.stops.map((s) => s.lon).toList(),
    }).toList();

    final results = await OsrmService.verifyAllTours(
      depotLat: depotLat,
      depotLon: depotLon,
      tours: tourData,
      onProgress: (status) {
        ref.read(optimizingStatusProvider.notifier).state = status;
      },
    );

    ref.read(optimizingStatusProvider.notifier).state = null;
    setState(() { _verifying = false; _verifiedDistances = results; });
  }

  Future<void> _replan() async {
    final customers = ref.read(customersProvider).value ?? [];
    if (customers.isEmpty) return;

    final settings = ref.read(settingsProvider);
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
