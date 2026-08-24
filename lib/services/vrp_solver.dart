import 'dart:math';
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

/// Solve CVRP using Geo-Clustering + Clarke-Wright Savings + 2-opt + Inter-tour optimization
class VrpSolver {
  static const _osrmChunk = 99;

  /// Yield to event loop so UI can repaint
  static Future<void> _yield() => Future.delayed(Duration.zero);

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
    const avgSpeed = 60.0;
    final double maxDriveMin = settings.maxDriveMinutes.toDouble();
    final maxDistKm = maxDriveMin / 60.0 * avgSpeed;

    final useCluster = settings.useOSRM && customers.length > _osrmChunk;

    final allSolved = <_SolvedTour>[];
    var usedOSRM = false;
    String? fallbackReason;

    if (useCluster) {
      // ─── CLUSTERED MODE ───
      onProgress?.call('${customers.length} Kunden → Geo-Clustering...');
      await _yield();

      final clusters = _geoCluster(customers, depotLat, depotLon, _osrmChunk);
      onProgress?.call('${clusters.length} Cluster: ${clusters.map((c) => c.length).join(", ")} Kunden');
      await _yield();

      for (int ci = 0; ci < clusters.length; ci++) {
        final cluster = clusters[ci];
        final label = 'Cluster ${ci + 1}/${clusters.length}';
        final demands = cluster.map((c) => c.demandKg).toList();

        final clusterLats = <double>[depotLat, ...cluster.map((c) => c.lat)];
        final clusterLons = <double>[depotLon, ...cluster.map((c) => c.lon)];

        onProgress?.call('$label: Distanzmatrix (${clusterLats.length} Punkte)...');
        final matrixResult = await OsrmService.computeDistanceMatrix(
          lats: clusterLats,
          lons: clusterLons,
          useOSRM: settings.useOSRM,
          onProgress: (s) => onProgress?.call('$label: $s'),
        );

        if (matrixResult.usedOSRM) usedOSRM = true;
        if (matrixResult.fallbackReason != null) fallbackReason = matrixResult.fallbackReason;

        if (ci < clusters.length - 1 && matrixResult.usedOSRM) {
          await Future.delayed(const Duration(milliseconds: 1200));
        }

        final effectiveMaxDistKm = maxDistKm;
        final dist = matrixResult.distances;
        final dur = matrixResult.durations;

        onProgress?.call('$label: Clarke-Wright...');
        await _yield();
        final routes = _clarkeWright(demands, dist, capacity, effectiveMaxDistKm);

        onProgress?.call('$label: 2-opt (${routes.length} Touren)...');
        for (final route in routes) {
          _twoOpt(route, dist);
          await _yield();
        }

        onProgress?.call('$label: Inter-Tour...');
        await _yield();
        _interTourOpt(routes, dist, capacity, demands);

        onProgress?.call('$label: Finaler 2-opt...');
        for (final route in routes) {
          _twoOpt(route, dist);
          await _yield();
        }

        for (final route in routes) {
          allSolved.add(_buildSolvedTour(route, cluster, dist, dur, avgSpeed));
        }
      }
    } else {
      // ─── SINGLE BATCH ───
      final lats = <double>[depotLat, ...customers.map((c) => c.lat)];
      final lons = <double>[depotLon, ...customers.map((c) => c.lon)];
      final demands = customers.map((c) => c.demandKg).toList();

      onProgress?.call('Distanzmatrix berechnen...');
      final matrixResult = await OsrmService.computeDistanceMatrix(
        lats: lats,
        lons: lons,
        useOSRM: settings.useOSRM,
        onProgress: onProgress,
      );
      usedOSRM = matrixResult.usedOSRM;
      fallbackReason = matrixResult.fallbackReason;

      final effectiveMaxDistKm = maxDistKm;
      final dist = matrixResult.distances;
      final dur = matrixResult.durations;

      onProgress?.call('Clarke-Wright Savings...');
      await _yield();
      final routes = _clarkeWright(demands, dist, capacity, effectiveMaxDistKm);

      onProgress?.call('2-opt Optimierung (${routes.length} Touren)...');
      for (final route in routes) {
        _twoOpt(route, dist);
        await _yield();
      }

      onProgress?.call('Inter-Tour Optimierung...');
      await _yield();
      _interTourOpt(routes, dist, capacity, demands);

      onProgress?.call('Finaler 2-opt Pass...');
      for (final route in routes) {
        _twoOpt(route, dist);
        await _yield();
      }

      for (final route in routes) {
        allSolved.add(_buildSolvedTour(route, customers, dist, dur, avgSpeed));
      }
    }

    // FFD bin-packing: assign tours to days by daily time budget
    onProgress?.call('Erstelle Tagesplan...');
    await _yield();

    final sortedIndices = List<int>.generate(allSolved.length, (i) => i);
    sortedIndices.sort((a, b) => allSolved[b].totalDurationMin.compareTo(allSolved[a].totalDurationMin));

    final dayDurations = <double>[];
    final dayAssignment = List<int>.filled(allSolved.length, 0);
    for (final ri in sortedIndices) {
      final tourDur = allSolved[ri].totalDurationMin;
      int assigned = -1;
      for (int d = 0; d < dayDurations.length; d++) {
        if (dayDurations[d] + tourDur <= maxDriveMin) {
          dayDurations[d] += tourDur;
          assigned = d + 1;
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
    final dayTourCount = <int, int>{};

    for (int ri = 0; ri < allSolved.length; ri++) {
      final sr = allSolved[ri];
      final day = dayAssignment[ri];
      final tourInDay = dayTourCount[day] ?? 0;
      dayTourCount[day] = tourInDay + 1;

      final stops = <TourStop>[];
      double totalLoad = 0;
      for (int i = 0; i < sr.customers.length; i++) {
        final c = sr.customers[i];
        totalLoad += c.demandKg;
        stops.add(TourStop(
          customerId: c.id,
          customerName: c.name,
          address: c.address,
          lat: c.lat,
          lon: c.lon,
          demandKg: c.demandKg,
          stopOrder: i + 1,
        ));
      }

      tourList.add(Tour(
        id: 'tour_$ri',
        dayNumber: day,
        tourIndex: tourInDay,
        totalLoadKg: totalLoad,
        totalDistKm: sr.totalDistKm,
        totalDurationMin: sr.totalDurationMin,
        durationIsEstimate: sr.durationIsEstimate,
        stopCount: stops.length,
        utilizationPercent: double.parse(((totalLoad / capacity) * 100).toStringAsFixed(0)),
        stops: stops,
      ));
    }

    final dayNumber = dayDurations.isEmpty ? 0 : dayDurations.length;
    final totalDist = tourList.fold<double>(0, (s, t) => s + t.totalDistKm);
    final totalLoad = tourList.fold<double>(0, (s, t) => s + t.totalLoadKg);

    onProgress?.call('Fertig!');

    return VrpResult(
      tours: tourList,
      dayCount: dayNumber,
      totalDistKm: double.parse(totalDist.toStringAsFixed(1)),
      totalLoadKg: totalLoad,
      usedOSRM: usedOSRM,
      fallbackReason: fallbackReason,
    );
  }

  /// Build a _SolvedTour from a route
  static _SolvedTour _buildSolvedTour(
    List<int> route,
    List<Customer> customers,
    List<List<double>> dist,
    List<List<double>>? dur,
    double avgSpeed,
  ) {
    final tourCustomers = <Customer>[];
    for (int i = 1; i < route.length - 1; i++) {
      tourCustomers.add(customers[route[i] - 1]);
    }

    double totalDist = 0;
    double totalDuration = 0;
    for (int i = 0; i < route.length - 1; i++) {
      totalDist += dist[route[i]][route[i + 1]];
      if (dur != null) totalDuration += dur[route[i]][route[i + 1]];
    }
    if (dur == null) totalDuration = totalDist / avgSpeed * 60.0;

    return _SolvedTour(
      customers: tourCustomers,
      totalDistKm: double.parse(totalDist.toStringAsFixed(1)),
      totalDurationMin: double.parse(totalDuration.toStringAsFixed(0)),
      durationIsEstimate: dur == null,
    );
  }

  // ═══════════════════════════════════════════════════════════
  // Algorithms
  // ═══════════════════════════════════════════════════════════

  /// Clarke-Wright Savings Algorithm
  static List<List<int>> _clarkeWright(
    List<double> demands,
    List<List<double>> dist,
    double capacity,
    double maxDistKm,
  ) {
    final n = demands.length;

    final savings = <_Saving>[];
    for (int i = 1; i <= n; i++) {
      for (int j = i + 1; j <= n; j++) {
        final s = dist[0][i] + dist[0][j] - dist[i][j];
        if (s > 0) savings.add(_Saving(i, j, s));
      }
    }
    savings.sort((a, b) => b.saving.compareTo(a.saving));

    final routes = <List<int>>[];
    final routeOf = List<int>.generate(n + 1, (i) => i - 1);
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

      final iAtEnd = routeI[routeI.length - 2] == sav.i;
      final iAtStart = routeI[1] == sav.i;
      final jAtEnd = routeJ[routeJ.length - 2] == sav.j;
      final jAtStart = routeJ[1] == sav.j;

      if (!((iAtEnd && jAtStart) || (iAtStart && jAtEnd) || (iAtEnd && jAtEnd) || (iAtStart && jAtStart))) {
        continue;
      }

      double loadI = 0, loadJ = 0;
      for (final idx in routeI) {
        if (idx != 0) loadI += demands[idx - 1];
      }
      for (final idx in routeJ) {
        if (idx != 0) loadJ += demands[idx - 1];
      }
      if (loadI + loadJ > capacity) continue;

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

      double totalDist = 0;
      for (int k = 0; k < merged.length - 1; k++) {
        totalDist += dist[merged[k]][merged[k + 1]];
      }
      if (totalDist > maxDistKm) continue;

      routes[ri] = merged;
      routes[rj] = [];
      for (final idx in merged) {
        if (idx != 0) routeOf[idx] = ri;
      }
    }

    return routes.where((r) => r.length > 2).toList();
  }

  /// 2-opt local search (synchronous — matches reference implementation)
  static void _twoOpt(List<int> route, List<List<double>> dist) {
    if (route.length <= 4) return;
    double bestDist = _routeDist(route, dist);
    bool improved = true;
    while (improved) {
      improved = false;
      for (int i = 1; i < route.length - 2; i++) {
        for (int j = i + 1; j < route.length - 1; j++) {
          // Reverse segment [i..j]
          final candidate = List<int>.from(route);
          final segment = candidate.sublist(i, j + 1).reversed.toList();
          for (int k = 0; k < segment.length; k++) {
            candidate[i + k] = segment[k];
          }
          final d = _routeDist(candidate, dist);
          if (d < bestDist - 0.01) {
            for (int k = 0; k < route.length; k++) {
              route[k] = candidate[k];
            }
            bestDist = d;
            improved = true;
          }
        }
      }
    }
  }

  static double _routeDist(List<int> route, List<List<double>> dist) {
    double d = 0;
    for (int i = 1; i < route.length; i++) {
      d += dist[route[i - 1]][route[i]];
    }
    return d;
  }

  /// Inter-tour optimization (synchronous)
  static void _interTourOpt(
    List<List<int>> routes,
    List<List<double>> dist,
    double capacity,
    List<double> demands,
  ) {
    double routeDist(List<int> r) {
      double d = 0;
      for (int i = 0; i < r.length - 1; i++) d += dist[r[i]][r[i + 1]];
      return d;
    }

    double routeLoad(List<int> r) {
      double load = 0;
      for (final idx in r) {
        if (idx != 0) load += demands[idx - 1];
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

            final newA = List<int>.from(routes[a])..removeAt(i);
            final newDistA = routeDist(newA);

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

            final nodeDemand = demands[node - 1];
            if (loadB + nodeDemand > capacity) continue;

            if (bestPos >= 0 && (newDistA + bestDistB) < (oldDistA + oldDistB) - 0.5) {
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

    routes.removeWhere((r) => r.length <= 2);
  }

  // ═══════════════════════════════════════════════════════════
  // Geo-Clustering
  // ═══════════════════════════════════════════════════════════

  static List<List<Customer>> _geoCluster(
    List<Customer> customers,
    double depotLat,
    double depotLon,
    int maxSize,
  ) {
    if (customers.length <= maxSize) return [customers];

    final k = (customers.length / maxSize).ceil();

    final avgR = customers.fold<double>(0, (s, c) =>
        s + OsrmService.haversine(depotLat, depotLon, c.lat, c.lon)) / customers.length;

    var centroids = List.generate(k, (i) {
      final angle = (i / k) * pi * 2;
      return _LatLon(
        depotLat + sin(angle) * avgR / 111.0,
        depotLon + cos(angle) * avgR / (111.0 * cos(depotLat * pi / 180)),
      );
    });

    var assignments = List<int>.filled(customers.length, 0);
    for (int iter = 0; iter < 20; iter++) {
      bool changed = false;
      for (int ci = 0; ci < customers.length; ci++) {
        final c = customers[ci];
        int bestK = 0;
        double bestD = double.infinity;
        for (int ki = 0; ki < k; ki++) {
          final d = OsrmService.haversine(c.lat, c.lon, centroids[ki].lat, centroids[ki].lon);
          if (d < bestD) {
            bestD = d;
            bestK = ki;
          }
        }
        if (assignments[ci] != bestK) {
          assignments[ci] = bestK;
          changed = true;
        }
      }
      if (!changed) break;

      centroids = List.generate(k, (ki) {
        final members = <Customer>[];
        for (int ci = 0; ci < customers.length; ci++) {
          if (assignments[ci] == ki) members.add(customers[ci]);
        }
        if (members.isEmpty) return centroids[ki];
        final avgLat = members.fold<double>(0, (s, c) => s + c.lat) / members.length;
        final avgLon = members.fold<double>(0, (s, c) => s + c.lon) / members.length;
        return _LatLon(avgLat, avgLon);
      });
    }

    final clusters = List.generate(k, (_) => <Customer>[]);
    final indexed = <_IndexedCustomer>[];
    for (int ci = 0; ci < customers.length; ci++) {
      final ki = assignments[ci];
      final d = OsrmService.haversine(
        customers[ci].lat, customers[ci].lon,
        centroids[ki].lat, centroids[ki].lon,
      );
      indexed.add(_IndexedCustomer(customers[ci], ki, d));
    }
    indexed.sort((a, b) => a.dist.compareTo(b.dist));

    for (final ic in indexed) {
      if (clusters[ic.clusterIdx].length < maxSize) {
        clusters[ic.clusterIdx].add(ic.customer);
      } else {
        int bestK = -1;
        double bestD = double.infinity;
        for (int ki = 0; ki < k; ki++) {
          if (clusters[ki].length >= maxSize) continue;
          final d = OsrmService.haversine(
            ic.customer.lat, ic.customer.lon,
            centroids[ki].lat, centroids[ki].lon,
          );
          if (d < bestD) {
            bestD = d;
            bestK = ki;
          }
        }
        if (bestK >= 0) {
          clusters[bestK].add(ic.customer);
        } else {
          clusters[ic.clusterIdx].add(ic.customer);
        }
      }
    }

    return clusters.where((cl) => cl.isNotEmpty).toList();
  }
}

// ─── Helper classes ───

class _Saving {
  final int i, j;
  final double saving;
  _Saving(this.i, this.j, this.saving);
}

class _LatLon {
  final double lat, lon;
  _LatLon(this.lat, this.lon);
}

class _IndexedCustomer {
  final Customer customer;
  final int clusterIdx;
  final double dist;
  _IndexedCustomer(this.customer, this.clusterIdx, this.dist);
}

class _SolvedTour {
  final List<Customer> customers;
  final double totalDistKm;
  final double totalDurationMin;
  final bool durationIsEstimate;
  _SolvedTour({required this.customers, required this.totalDistKm, required this.totalDurationMin, required this.durationIsEstimate});
}
