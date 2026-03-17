import 'dart:convert';
import 'package:http/http.dart' as http;

class GeocodingResult {
  final String displayName;
  final double lat;
  final double lon;

  GeocodingResult({required this.displayName, required this.lat, required this.lon});
}

class GeocodingService {
  static const _baseUrl = 'https://nominatim.openstreetmap.org';

  /// Search for an address and return matching results
  static Future<List<GeocodingResult>> search(String query) async {
    if (query.trim().length < 3) return [];

    final url = '$_baseUrl/search?q=${Uri.encodeComponent(query)}'
        '&format=json&addressdetails=1&limit=5&countrycodes=de,at,ch';

    final response = await http.get(
      Uri.parse(url),
      headers: {'User-Agent': 'DuengerPlaner/1.0'},
    ).timeout(const Duration(seconds: 10));

    if (response.statusCode != 200) return [];

    final List data = jsonDecode(response.body);
    return data.map<GeocodingResult>((item) => GeocodingResult(
      displayName: item['display_name'] ?? '',
      lat: double.parse(item['lat']),
      lon: double.parse(item['lon']),
    )).toList();
  }
}
