import 'dart:convert';
import 'dart:math';
import 'package:http/http.dart' as http;

class DistanceMatrixResult {
  final List<List<double>> distances; // in km
  final List<List<double>>? durations; // in minutes (only from OSRM)
  final bool usedOSRM;
  final String? fallbackReason;

  DistanceMatrixResult({
    required this.distances,
    this.durations,
    required this.usedOSRM,
    this.fallbackReason,
  });
}

class OsrmService {
  static const _baseUrl = 'https://router.project-osrm.org';
  static const _maxCoords = 100; // tested: demo server accepts exactly 100

  /// Compute distance matrix using OSRM Table API with auto-batching
  static Future<DistanceMatrixResult> computeDistanceMatrix({
    required List<double> lats,
    required List<double> lons,
    required bool useOSRM,
    void Function(String status)? onProgress,
  }) async {
    final n = lats.length;

    if (!useOSRM || n < 2) {
      return DistanceMatrixResult(
        distances: _haversineMatrix(lats, lons),
        usedOSRM: false,
        fallbackReason: useOSRM ? null : 'OSRM deaktiviert',
      );
    }

    try {
      if (n <= _maxCoords) {
        // Single request — all points fit
        onProgress?.call('OSRM Distanzmatrix ($n Punkte)...');
        final result = await _fetchOsrmTable(lats, lons);
        return DistanceMatrixResult(distances: result.distances, durations: result.durations, usedOSRM: true);
      } else {
        // Batched mode
        onProgress?.call('OSRM Batching fuer $n Punkte...');
        return await _batchedOsrmMatrix(lats, lons, onProgress);
      }
    } catch (e) {
      onProgress?.call('OSRM Fehler, nutze Haversine...');
      return DistanceMatrixResult(
        distances: _haversineMatrix(lats, lons),
        usedOSRM: false,
        fallbackReason: 'OSRM Fehler: $e',
      );
    }
  }

  /// Fetch full NxN table for up to 100 coordinates
  /// Returns (distances in km, durations in minutes)
  static Future<({List<List<double>> distances, List<List<double>> durations})> _fetchOsrmTable(
    List<double> lats,
    List<double> lons, {
    String? sourcesParam,
    String? destinationsParam,
  }) async {
    final coords = List.generate(lats.length, (i) => '${lons[i]},${lats[i]}').join(';');
    var url = '$_baseUrl/table/v1/driving/$coords?annotations=distance,duration';
    if (sourcesParam != null) url += '&sources=$sourcesParam';
    if (destinationsParam != null) url += '&destinations=$destinationsParam';

    final response = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 30));
    if (response.statusCode != 200) {
      throw Exception('OSRM HTTP ${response.statusCode}');
    }

    final data = jsonDecode(response.body);
    if (data['code'] != 'Ok') {
      throw Exception('OSRM: ${data['code']}');
    }

    final distances = (data['distances'] as List).map<List<double>>((row) {
      return (row as List).map<double>((v) => (v as num).toDouble() / 1000.0).toList();
    }).toList();

    final durations = (data['durations'] as List).map<List<double>>((row) {
      return (row as List).map<double>((v) => (v as num).toDouble() / 60.0).toList(); // seconds → minutes
    }).toList();

    return (distances: distances, durations: durations);
  }

  /// Batched OSRM matrix for >100 points
  ///
  /// Strategy: send ALL coordinates in every request (up to URL limit),
  /// but use sources/destinations to only query specific rows.
  /// Since we can only send 100 coords per request, we split into
  /// 100-point batches and also query cross-batch distances.
  static Future<DistanceMatrixResult> _batchedOsrmMatrix(
    List<double> lats,
    List<double> lons,
    void Function(String status)? onProgress,
  ) async {
    final n = lats.length;

    // Split into batches of 100
    final batches = <List<int>>[];
    for (int i = 0; i < n; i += _maxCoords) {
      final end = min(i + _maxCoords, n);
      batches.add(List.generate(end - i, (j) => i + j));
    }

    final fullDistMatrix = _haversineMatrix(lats, lons);
    final fullDurMatrix = List.generate(n, (i) => List.filled(n, 0.0));
    var usedOSRM = false;
    int failedRequests = 0;

    // Step 1: Intra-batch (full NxN for each batch)
    final totalRequests = batches.length;
    for (int bi = 0; bi < batches.length; bi++) {
      final indices = batches[bi];
      if (indices.length < 2) continue;

      onProgress?.call('OSRM Batch ${bi + 1}/$totalRequests (${indices.length} Punkte)...');

      final bLats = indices.map((i) => lats[i]).toList();
      final bLons = indices.map((i) => lons[i]).toList();

      bool done = false;
      for (int attempt = 0; attempt < 3 && !done; attempt++) {
        try {
          if (attempt > 0) {
            final delay = min(8000, (2000 * pow(2, attempt)).toInt());
            onProgress?.call('Batch ${bi + 1} Retry ${attempt + 1}/3...');
            await Future.delayed(Duration(milliseconds: delay));
          }

          final result = await _fetchOsrmTable(bLats, bLons);

          for (int a = 0; a < indices.length; a++) {
            for (int b = 0; b < indices.length; b++) {
              fullDistMatrix[indices[a]][indices[b]] = result.distances[a][b];
              fullDurMatrix[indices[a]][indices[b]] = result.durations[a][b];
            }
          }
          usedOSRM = true;
          done = true;

          if (bi < batches.length - 1) {
            await Future.delayed(const Duration(milliseconds: 1200));
          }
        } catch (e) {
          if (attempt == 2) {
            failedRequests++;
            onProgress?.call('Batch ${bi + 1} fehlgeschlagen');
          }
        }
      }
    }

    // Step 2: Cross-batch distances using sources/destinations
    // For each pair (A, B) where A != B, send combined coords (max 100)
    // with sources=A indices, destinations=B indices
    // We need batch size <= 50 for this to work (50+50=100)
    if (batches.length > 1) {
      // Re-batch into 50s for cross-queries
      final smallBatches = <List<int>>[];
      for (int i = 0; i < n; i += 50) {
        final end = min(i + 50, n);
        smallBatches.add(List.generate(end - i, (j) => i + j));
      }

      final crossPairs = <List<int>>[];
      for (int i = 0; i < smallBatches.length; i++) {
        for (int j = i + 1; j < smallBatches.length; j++) {
          crossPairs.add([i, j]);
        }
      }

      for (int pi = 0; pi < crossPairs.length; pi++) {
        final ai = crossPairs[pi][0];
        final bj = crossPairs[pi][1];
        final indicesA = smallBatches[ai];
        final indicesB = smallBatches[bj];

        onProgress?.call('OSRM Kreuz ${pi + 1}/${crossPairs.length} (${indicesA.length}x${indicesB.length})...');

        // Combined coordinates: A first, then B
        final combinedLats = [...indicesA.map((i) => lats[i]), ...indicesB.map((i) => lats[i])];
        final combinedLons = [...indicesA.map((i) => lons[i]), ...indicesB.map((i) => lons[i])];

        // sources = 0..lenA-1, destinations = lenA..lenA+lenB-1
        final srcParam = List.generate(indicesA.length, (i) => '$i').join(';');
        final dstParam = List.generate(indicesB.length, (i) => '${indicesA.length + i}').join(';');

        bool done = false;
        for (int attempt = 0; attempt < 3 && !done; attempt++) {
          try {
            if (attempt > 0) {
              final delay = min(8000, (2000 * pow(2, attempt)).toInt());
              await Future.delayed(Duration(milliseconds: delay));
            }

            // A→B distances
            final resultAB = await _fetchOsrmTable(combinedLats, combinedLons, sourcesParam: srcParam, destinationsParam: dstParam);
            for (int a = 0; a < indicesA.length; a++) {
              for (int b = 0; b < indicesB.length; b++) {
                fullDistMatrix[indicesA[a]][indicesB[b]] = resultAB.distances[a][b];
                fullDurMatrix[indicesA[a]][indicesB[b]] = resultAB.durations[a][b];
              }
            }

            // B→A distances (reverse sources/destinations)
            final resultBA = await _fetchOsrmTable(combinedLats, combinedLons, sourcesParam: dstParam, destinationsParam: srcParam);
            for (int b = 0; b < indicesB.length; b++) {
              for (int a = 0; a < indicesA.length; a++) {
                fullDistMatrix[indicesB[b]][indicesA[a]] = resultBA.distances[b][a];
                fullDurMatrix[indicesB[b]][indicesA[a]] = resultBA.durations[b][a];
              }
            }

            usedOSRM = true;
            done = true;

            if (pi < crossPairs.length - 1) {
              await Future.delayed(const Duration(milliseconds: 1200));
            }
          } catch (e) {
            if (attempt == 2) {
              failedRequests++;
              onProgress?.call('Kreuz ${pi + 1} fehlgeschlagen');
            }
          }
        }
      }
    }

    String? fallbackReason;
    if (!usedOSRM) {
      fallbackReason = 'Alle OSRM-Anfragen fehlgeschlagen';
    } else if (failedRequests > 0) {
      fallbackReason = '$failedRequests Anfragen fehlgeschlagen, teilweise Haversine';
    }

    return DistanceMatrixResult(
      distances: fullDistMatrix,
      durations: usedOSRM ? fullDurMatrix : null,
      usedOSRM: usedOSRM,
      fallbackReason: fallbackReason,
    );
  }


  /// Verify a tour's distance using OSRM Route API (exact driving distance)
  /// Returns the actual driving distance in km for depot → stops → depot
  static Future<double> verifyRouteDistance({
    required double depotLat,
    required double depotLon,
    required List<double> stopLats,
    required List<double> stopLons,
  }) async {
    final waypoints = <String>['${depotLon},$depotLat'];
    for (int i = 0; i < stopLats.length; i++) {
      waypoints.add('${stopLons[i]},${stopLats[i]}');
    }
    waypoints.add('${depotLon},$depotLat'); // return to depot

    final coords = waypoints.join(';');
    final url = '$_baseUrl/route/v1/driving/$coords?overview=false';

    final response = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 30));
    if (response.statusCode != 200) {
      throw Exception('OSRM HTTP ${response.statusCode}');
    }

    final data = jsonDecode(response.body);
    if (data['code'] != 'Ok') {
      throw Exception('OSRM: ${data['code']}');
    }

    final routes = data['routes'] as List;
    if (routes.isEmpty) throw Exception('Keine Route gefunden');

    // distance is in meters
    return (routes[0]['distance'] as num).toDouble() / 1000.0;
  }

  /// Verify all tours and return map of tourId → verified distance
  static Future<Map<String, double>> verifyAllTours({
    required double depotLat,
    required double depotLon,
    required List<Map<String, dynamic>> tours, // [{id, stopLats, stopLons}]
    void Function(String status)? onProgress,
  }) async {
    final results = <String, double>{};

    for (int i = 0; i < tours.length; i++) {
      final tour = tours[i];
      onProgress?.call('Verifiziere Tour ${i + 1}/${tours.length}...');

      try {
        final dist = await verifyRouteDistance(
          depotLat: depotLat,
          depotLon: depotLon,
          stopLats: tour['stopLats'] as List<double>,
          stopLons: tour['stopLons'] as List<double>,
        );
        results[tour['id'] as String] = double.parse(dist.toStringAsFixed(1));

        if (i < tours.length - 1) {
          await Future.delayed(const Duration(milliseconds: 1100));
        }
      } catch (e) {
        results[tour['id'] as String] = -1; // error marker
      }
    }

    return results;
  }

  /// Haversine distance matrix
  static List<List<double>> _haversineMatrix(List<double> lats, List<double> lons) {
    final n = lats.length;
    return List.generate(n, (i) =>
      List.generate(n, (j) => i == j ? 0 : haversine(lats[i], lons[i], lats[j], lons[j])),
    );
  }

  /// Haversine distance in km
  static double haversine(double lat1, double lon1, double lat2, double lon2) {
    const R = 6371.0;
    final dLat = _toRad(lat2 - lat1);
    final dLon = _toRad(lon2 - lon1);
    final a = sin(dLat / 2) * sin(dLat / 2) +
        cos(_toRad(lat1)) * cos(_toRad(lat2)) * sin(dLon / 2) * sin(dLon / 2);
    return R * 2 * atan2(sqrt(a), sqrt(1 - a));
  }

  static double _toRad(double deg) => deg * pi / 180;
}
