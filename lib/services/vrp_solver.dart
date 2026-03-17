import '../models/customer.dart';
import '../models/plan.dart';
import '../models/app_settings.dart';
import 'osrm_service.dart';

class VrpResult {
  final List<Tour> tours;
  final int dayCount;
  final double totalDistKm;
  final double totalLoadKg;
  final bool usedOSRM;
  final String? fallbackReason;

  VrpResult({
    required this.tours,
    required this.dayCount,
    required this.totalDistKm,
    required this.totalLoadKg,
    required this.usedOSRM,
    this.fallbackReason,
  });
}

/// Solve CVRP using Clarke-Wright Savings + 2-opt + Inter-tour optimization
class VrpSolver {
  static Future<VrpResult> solve({
    required List<Customer> customers,
    required AppSettings settings,
    void Function(String status)? onProgress,
  }) async {
    if (customers.isEmpty) {
      return VrpResult(tours: [], dayCount: 0, totalDistKm: 0, totalLoadKg: 0, usedOSRM: false);
    }

    final depotLat = settings.depotLat;
    final depotLon = settings.depotLon;
    final capacity = settings.truckCapacityKg;
    const avgSpeed = 60.0; // km/h – Fallback fuer Haversine-Schaetzung
    final double maxDriveMin = settings.maxDriveMinutes.toDouble();
    final maxDistKm = maxDriveMin / 60.0 * avgSpeed;

    // Build point arrays: index 0 = depot, 1..N = customers
    final lats = <double>[depotLat, ...customers.map((c) => c.lat)];
    final lons = <double>[depotLon, ...customers.map((c) => c.lon)];

    // Compute distance matrix
    onProgress?.call('Distanzmatrix berechnen...');
    final matrixResult = await OsrmService.computeDistanceMatrix(
      lats: lats,
      lons: lons,
      useOSRM: settings.useOSRM,
      onProgress: onProgress,
    );
    final dist = matrixResult.distances;
    final dur = matrixResult.durations; // null if haversine

    // Wenn OSRM Fahrzeiten liefert, brauchen wir kein km-Limit (echte Zeiten sind besser).
    // Das km-Limit ist nur Fallback fuer Haversine (keine echten Fahrzeiten).
    final effectiveMaxDistKm = dur != null ? double.infinity : maxDistKm;

    onProgress?.call('Clarke-Wright Savings...');
    final routes = _clarkeWright(customers, dist, dur, capacity, effectiveMaxDistKm, maxDriveMin);

    onProgress?.call('2-opt Optimierung...');
    for (final route in routes) {
      _twoOpt(route, dist);
    }

    onProgress?.call('Inter-Tour Optimierung...');
    _interTourOpt(routes, dist, capacity, customers);

    onProgress?.call('Finaler 2-opt Pass...');
    for (final route in routes) {
      _twoOpt(route, dist);
    }

    // Compute duration for each route
    final hasDur = dur != null;
    final routeDurations = <double>[];
    for (final route in routes) {
      routeDurations.add(_routeDuration(route, dist, dur, avgSpeed));
    }

    // Sort routes by duration descending (FFD bin-packing)
    final indices = List<int>.generate(routes.length, (i) => i);
    indices.sort((a, b) => routeDurations[b].compareTo(routeDurations[a]));

    // FFD bin-packing: assign tours to days by daily time budget
    final dayDurations = <double>[]; // total duration per day
    final dayAssignment = List<int>.filled(routes.length, 0); // route index -> day (1-based)
    for (final ri in indices) {
      final tourDur = routeDurations[ri];
      int assigned = -1;
      for (int d = 0; d < dayDurations.length; d++) {
        if (dayDurations[d] + tourDur <= maxDriveMin) {
          dayDurations[d] += tourDur;
          assigned = d + 1; // 1-based
          break;
        }
      }
      if (assigned < 0) {
        dayDurations.add(tourDur);
        assigned = dayDurations.length;
      }
      dayAssignment[ri] = assigned;
    }

    // Build Tour objects
    final tourList = <Tour>[];
    // Track tour index within each day
    final dayTourCount = <int, int>{};
    int globalTourIdx = 0;

    for (int ri = 0; ri < routes.length; ri++) {
      final route = routes[ri];
      final day = dayAssignment[ri];
      final tourInDay = dayTourCount[day] ?? 0;
      dayTourCount[day] = tourInDay + 1;

      final stops = <TourStop>[];
      double totalLoad = 0;
      double totalDist = 0;
      double totalDuration = 0;

      for (int i = 1; i < route.length - 1; i++) {
        final custIdx = route[i] - 1;
        final c = customers[custIdx];
        totalLoad += c.demandKg;
        stops.add(TourStop(
          customerId: c.id,
          customerName: c.name,
          address: c.address,
          lat: c.lat,
          lon: c.lon,
          demandKg: c.demandKg,
          stopOrder: i,
        ));
      }

      for (int i = 0; i < route.length - 1; i++) {
        totalDist += dist[route[i]][route[i + 1]];
        if (dur != null) {
          totalDuration += dur[route[i]][route[i + 1]];
        }
      }

      if (!hasDur) {
        totalDuration = totalDist / avgSpeed * 60.0;
      }

      tourList.add(Tour(
        id: 'tour_$globalTourIdx',
        dayNumber: day,
        tourIndex: tourInDay,
        totalLoadKg: totalLoad,
        totalDistKm: double.parse(totalDist.toStringAsFixed(1)),
        totalDurationMin: double.parse(totalDuration.toStringAsFixed(0)),
        durationIsEstimate: !hasDur,
        stopCount: stops.length,
        utilizationPercent: double.parse(((totalLoad / capacity) * 100).toStringAsFixed(0)),
        stops: stops,
      ));

      globalTourIdx++;
    }

    final dayNumber = dayDurations.length;
    final totalDist = tourList.fold<double>(0, (s, t) => s + t.totalDistKm);
    final totalLoad = tourList.fold<double>(0, (s, t) => s + t.totalLoadKg);

    return VrpResult(
      tours: tourList,
      dayCount: dayNumber,
      totalDistKm: double.parse(totalDist.toStringAsFixed(1)),
      totalLoadKg: totalLoad,
      usedOSRM: matrixResult.usedOSRM,
      fallbackReason: matrixResult.fallbackReason,
    );
  }

  /// Clarke-Wright Savings Algorithm
  static List<List<int>> _clarkeWright(
    List<Customer> customers,
    List<List<double>> dist,
    List<List<double>>? dur,
    double capacity,
    double maxDistKm,
    double maxDriveMin,
  ) {
    final n = customers.length;

    // Compute savings: s(i,j) = dist(0,i) + dist(0,j) - dist(i,j)
    final savings = <_Saving>[];
    for (int i = 1; i <= n; i++) {
      for (int j = i + 1; j <= n; j++) {
        final s = dist[0][i] + dist[0][j] - dist[i][j];
        if (s > 0) savings.add(_Saving(i, j, s));
      }
    }
    savings.sort((a, b) => b.saving.compareTo(a.saving));

    // Initialize: each customer = own route (depot -> i -> depot)
    final routes = <List<int>>[];
    final routeOf = List<int>.generate(n + 1, (i) => i - 1); // customer index -> route index
    for (int i = 1; i <= n; i++) {
      routes.add([0, i, 0]);
    }

    for (final sav in savings) {
      final ri = routeOf[sav.i];
      final rj = routeOf[sav.j];
      if (ri == rj || ri < 0 || rj < 0) continue;

      final routeI = routes[ri];
      final routeJ = routes[rj];
      if (routeI.isEmpty || routeJ.isEmpty) continue;

      // Check if i and j are at the edges of their routes
      final iAtEnd = routeI[routeI.length - 2] == sav.i;
      final iAtStart = routeI[1] == sav.i;
      final jAtEnd = routeJ[routeJ.length - 2] == sav.j;
      final jAtStart = routeJ[1] == sav.j;

      if (!((iAtEnd && jAtStart) || (iAtStart && jAtEnd) || (iAtEnd && jAtEnd) || (iAtStart && jAtStart))) {
        continue;
      }

      // Check capacity
      double loadI = 0, loadJ = 0;
      for (final idx in routeI) {
        if (idx != 0) loadI += customers[idx - 1].demandKg;
      }
      for (final idx in routeJ) {
        if (idx != 0) loadJ += customers[idx - 1].demandKg;
      }
      if (loadI + loadJ > capacity) continue;

      // Merge routes
      List<int> merged;
      if (iAtEnd && jAtStart) {
        merged = [...routeI.sublist(0, routeI.length - 1), ...routeJ.sublist(1)];
      } else if (iAtStart && jAtEnd) {
        merged = [...routeJ.sublist(0, routeJ.length - 1), ...routeI.sublist(1)];
      } else if (iAtEnd && jAtEnd) {
        merged = [...routeI.sublist(0, routeI.length - 1), ...routeJ.sublist(1, routeJ.length - 1).reversed, 0];
      } else {
        merged = [0, ...routeI.sublist(1, routeI.length - 1).reversed, ...routeJ.sublist(1)];
      }

      // Check total distance
      double totalDist = 0;
      double totalDur = 0;
      for (int k = 0; k < merged.length - 1; k++) {
        totalDist += dist[merged[k]][merged[k + 1]];
        if (dur != null) totalDur += dur[merged[k]][merged[k + 1]];
      }
      if (totalDist > maxDistKm) continue;
      if (dur != null && totalDur > maxDriveMin) continue;

      // Apply merge
      routes[ri] = merged;
      routes[rj] = [];
      for (final idx in merged) {
        if (idx != 0) routeOf[idx] = ri;
      }
    }

    return routes.where((r) => r.length > 2).toList();
  }

  /// 2-opt local search
  static void _twoOpt(List<int> route, List<List<double>> dist) {
    if (route.length < 4) return;
    bool improved = true;
    while (improved) {
      improved = false;
      for (int i = 1; i < route.length - 2; i++) {
        for (int j = i + 1; j < route.length - 1; j++) {
          final oldDist = dist[route[i - 1]][route[i]] + dist[route[j]][route[j + 1]];
          final newDist = dist[route[i - 1]][route[j]] + dist[route[i]][route[j + 1]];
          if (newDist < oldDist - 0.001) {
            // Reverse segment i..j
            final segment = route.sublist(i, j + 1).reversed.toList();
            for (int k = 0; k < segment.length; k++) {
              route[i + k] = segment[k];
            }
            improved = true;
          }
        }
      }
    }
  }

  /// Inter-tour optimization: move customers between tours if beneficial
  static void _interTourOpt(List<List<int>> routes, List<List<double>> dist, double capacity, List<Customer> customers) {
    double routeDist(List<int> r) {
      double d = 0;
      for (int i = 0; i < r.length - 1; i++) d += dist[r[i]][r[i + 1]];
      return d;
    }

    double routeLoad(List<int> r) {
      double load = 0;
      for (final idx in r) {
        if (idx != 0) load += customers[idx - 1].demandKg;
      }
      return load;
    }

    for (int iter = 0; iter < 5; iter++) {
      bool anyImproved = false;
      for (int a = 0; a < routes.length; a++) {
        for (int b = a + 1; b < routes.length; b++) {
          if (routes[a].length <= 2 || routes[b].length <= 2) continue;
          final loadB = routeLoad(routes[b]);

          for (int i = 1; i < routes[a].length - 1; i++) {
            final node = routes[a][i];
            final oldDistA = routeDist(routes[a]);
            final oldDistB = routeDist(routes[b]);

            // Remove from A
            final newA = List<int>.from(routes[a])..removeAt(i);
            final newDistA = routeDist(newA);

            // Try inserting at best position in B
            double bestDistB = double.infinity;
            int bestPos = -1;
            for (int j = 1; j < routes[b].length; j++) {
              final newB = List<int>.from(routes[b])..insert(j, node);
              final d = routeDist(newB);
              if (d < bestDistB) {
                bestDistB = d;
                bestPos = j;
              }
            }

            final nodeDemand = customers[node - 1].demandKg;
            if (loadB + nodeDemand > capacity) continue;

            if (bestPos >= 0 && (newDistA + bestDistB) < (oldDistA + oldDistB) - 0.001) {
              routes[a] = newA;
              routes[b] = List<int>.from(routes[b])..insert(bestPos, node);
              anyImproved = true;
              break;
            }
          }
        }
      }
      if (!anyImproved) break;
    }

    // Remove empty routes
    routes.removeWhere((r) => r.length <= 2);
  }

  /// Compute total duration of a route in minutes.
  static double _routeDuration(
    List<int> route,
    List<List<double>> dist,
    List<List<double>>? dur,
    double avgSpeed,
  ) {
    if (dur != null) {
      double total = 0;
      for (int i = 0; i < route.length - 1; i++) {
        total += dur[route[i]][route[i + 1]];
      }
      return total;
    }
    // Haversine fallback: estimate from distance
    double totalDist = 0;
    for (int i = 0; i < route.length - 1; i++) {
      totalDist += dist[route[i]][route[i + 1]];
    }
    return totalDist / avgSpeed * 60.0;
  }
}

class _Saving {
  final int i, j;
  final double saving;
  _Saving(this.i, this.j, this.saving);
}
