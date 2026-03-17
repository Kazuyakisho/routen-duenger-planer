import 'dart:math';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:url_launcher/url_launcher.dart';
import '../models/plan.dart';

class NavChunk {
  final String label;
  final String url;
  NavChunk({required this.label, required this.url});
}

class NavigationService {
  /// Navigate to a single stop
  static Future<void> navigateToStop(double lat, double lon) async {
    // Always use Google Maps web URL (works on all platforms incl. web)
    final url = 'https://www.google.com/maps/dir/?api=1&destination=$lat,$lon&travelmode=driving&dir_action=navigate';
    final mode = kIsWeb ? LaunchMode.platformDefault : LaunchMode.externalApplication;
    await launchUrl(Uri.parse(url), mode: mode);
  }

  /// Build navigation chunks for multi-stop route
  static List<NavChunk> buildNavChunks({
    required List<TourStop> stops,
    required double depotLat,
    required double depotLon,
  }) {
    if (stops.isEmpty) return [];

    final chunks = <NavChunk>[];
    for (int i = 0; i < stops.length; i += 9) {
      final chunk = stops.sublist(i, min(i + 9, stops.length));
      final origin = i == 0
          ? '$depotLat,$depotLon'
          : '${stops[i - 1].lat},${stops[i - 1].lon}';
      final dest = '${chunk.last.lat},${chunk.last.lon}';
      final waypoints = chunk.length > 1
          ? chunk.sublist(0, chunk.length - 1).map((s) => '${s.lat},${s.lon}').join('|')
          : '';

      final label = chunks.isEmpty && stops.length <= 9
          ? 'Navigation starten'
          : 'Teil ${chunks.length + 1}: Stopp ${i + 1}-${i + chunk.length}';

      final url = _buildGoogleMapsUrl(origin, dest, waypoints);
      chunks.add(NavChunk(label: label, url: url));
    }
    return chunks;
  }

  static String _buildGoogleMapsUrl(String origin, String destination, String waypoints) {
    var url = 'https://www.google.com/maps/dir/?api=1'
        '&origin=$origin&destination=$destination'
        '&travelmode=driving&dir_action=navigate';
    if (waypoints.isNotEmpty) {
      url += '&waypoints=$waypoints';
    }
    return url;
  }

  /// Launch a navigation chunk
  static Future<void> launchNavChunk(NavChunk chunk) async {
    final mode = kIsWeb ? LaunchMode.platformDefault : LaunchMode.externalApplication;
    await launchUrl(Uri.parse(chunk.url), mode: mode);
  }
}
