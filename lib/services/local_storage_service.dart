import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/app_settings.dart';
import '../models/customer.dart';
import '../models/plan.dart';

/// Lokale Persistenz als Offline-Fallback.
/// Firestore bleibt primaer — hier wird parallel gesichert.
class LocalStorageService {
  static const _keySettings = 'local_settings';
  static const _keyCustomers = 'local_customers';
  static const _keyPlan = 'local_plan';

  // ─── Settings ───

  static Future<AppSettings?> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final json = prefs.getString(_keySettings);
    if (json == null) return null;
    try {
      final map = jsonDecode(json) as Map<String, dynamic>;
      return AppSettings(
        truckCapacityKg: (map['truckCapacityKg'] as num?)?.toDouble() ?? 2000,
        maxDriveMinutes: map['maxDriveMinutes'] ?? 480,
        useOSRM: map['useOSRM'] ?? true,
        depotLat: (map['depotLat'] as num?)?.toDouble() ?? 52.3759,
        depotLon: (map['depotLon'] as num?)?.toDouble() ?? 9.7320,
        depotName: map['depotName'] ?? 'Depot',
        depotAddress: map['depotAddress'] ?? '',
      );
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveSettings(AppSettings s) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keySettings, jsonEncode({
      'truckCapacityKg': s.truckCapacityKg,
      'maxDriveMinutes': s.maxDriveMinutes,
      'useOSRM': s.useOSRM,
      'depotLat': s.depotLat,
      'depotLon': s.depotLon,
      'depotName': s.depotName,
      'depotAddress': s.depotAddress,
    }));
  }

  // ─── Customers ───

  static Future<List<Customer>> loadCustomers() async {
    final prefs = await SharedPreferences.getInstance();
    final json = prefs.getString(_keyCustomers);
    if (json == null) return [];
    try {
      final list = jsonDecode(json) as List;
      return list.map((m) => Customer(
        id: m['id'] ?? '',
        name: m['name'] ?? '',
        address: m['address'] ?? '',
        lat: (m['lat'] as num?)?.toDouble() ?? 0,
        lon: (m['lon'] as num?)?.toDouble() ?? 0,
        demandKg: (m['demandKg'] as num?)?.toDouble() ?? 100,
        timeWindowStart: m['timeWindowStart'] ?? 7,
        timeWindowEnd: m['timeWindowEnd'] ?? 18,
        notes: m['notes'] ?? '',
      )).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> saveCustomers(List<Customer> customers) async {
    final prefs = await SharedPreferences.getInstance();
    final list = customers.map((c) => {
      'id': c.id,
      'name': c.name,
      'address': c.address,
      'lat': c.lat,
      'lon': c.lon,
      'demandKg': c.demandKg,
      'timeWindowStart': c.timeWindowStart,
      'timeWindowEnd': c.timeWindowEnd,
      'notes': c.notes,
    }).toList();
    await prefs.setString(_keyCustomers, jsonEncode(list));
  }

  // ─── Plan ───

  static Future<Plan?> loadPlan() async {
    final prefs = await SharedPreferences.getInstance();
    final json = prefs.getString(_keyPlan);
    if (json == null) return null;
    try {
      final m = jsonDecode(json) as Map<String, dynamic>;
      final tours = (m['tours'] as List?)?.map((t) {
        final stops = (t['stops'] as List?)?.map((s) => TourStop(
          customerId: s['customerId'] ?? '',
          customerName: s['customerName'] ?? '',
          address: s['address'] ?? '',
          lat: (s['lat'] as num?)?.toDouble() ?? 0,
          lon: (s['lon'] as num?)?.toDouble() ?? 0,
          demandKg: (s['demandKg'] as num?)?.toDouble() ?? 0,
          stopOrder: s['stopOrder'] ?? 0,
          checked: s['checked'] ?? false,
        )).toList() ?? [];

        return Tour(
          id: t['id'] ?? '',
          dayNumber: t['dayNumber'] ?? 1,
          tourIndex: t['tourIndex'] ?? 0,
          totalLoadKg: (t['totalLoadKg'] as num?)?.toDouble() ?? 0,
          totalDistKm: (t['totalDistKm'] as num?)?.toDouble() ?? 0,
          totalDurationMin: (t['totalDurationMin'] as num?)?.toDouble() ?? 0,
          durationIsEstimate: t['durationIsEstimate'] ?? true,
          stopCount: t['stopCount'] ?? 0,
          utilizationPercent: (t['utilizationPercent'] as num?)?.toDouble() ?? 0,
          status: t['status'] ?? 'pending',
          stops: stops,
        );
      }).toList() ?? [];

      return Plan(
        id: m['id'] ?? '',
        name: m['name'] ?? '',
        createdAt: DateTime.tryParse(m['createdAt'] ?? '') ?? DateTime.now(),
        status: m['status'] ?? 'planned',
        distanceMode: m['distanceMode'] ?? 'haversine',
        totalDistKm: (m['totalDistKm'] as num?)?.toDouble() ?? 0,
        totalLoadKg: (m['totalLoadKg'] as num?)?.toDouble() ?? 0,
        truckCapacityKg: (m['truckCapacityKg'] as num?)?.toDouble() ?? 2000,
        customerCount: m['customerCount'] ?? 0,
        tourCount: m['tourCount'] ?? 0,
        dayCount: m['dayCount'] ?? 0,
        tours: tours,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<void> savePlan(Plan plan) async {
    final prefs = await SharedPreferences.getInstance();
    final map = {
      'id': plan.id,
      'name': plan.name,
      'createdAt': plan.createdAt.toIso8601String(),
      'status': plan.status,
      'distanceMode': plan.distanceMode,
      'totalDistKm': plan.totalDistKm,
      'totalLoadKg': plan.totalLoadKg,
      'truckCapacityKg': plan.truckCapacityKg,
      'customerCount': plan.customerCount,
      'tourCount': plan.tourCount,
      'dayCount': plan.dayCount,
      'tours': plan.tours.map((t) => {
        'id': t.id,
        'dayNumber': t.dayNumber,
        'tourIndex': t.tourIndex,
        'totalLoadKg': t.totalLoadKg,
        'totalDistKm': t.totalDistKm,
        'totalDurationMin': t.totalDurationMin,
        'durationIsEstimate': t.durationIsEstimate,
        'stopCount': t.stopCount,
        'utilizationPercent': t.utilizationPercent,
        'status': t.status,
        'stops': t.stops.map((s) => {
          'customerId': s.customerId,
          'customerName': s.customerName,
          'address': s.address,
          'lat': s.lat,
          'lon': s.lon,
          'demandKg': s.demandKg,
          'stopOrder': s.stopOrder,
          'checked': s.checked,
        }).toList(),
      }).toList(),
    };
    await prefs.setString(_keyPlan, jsonEncode(map));
  }

  static Future<void> clearPlan() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyPlan);
  }
}
