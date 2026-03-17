import 'package:cloud_firestore/cloud_firestore.dart';

class TourStop {
  final String customerId;
  final String customerName;
  final String address;
  final double lat;
  final double lon;
  final double demandKg;
  final int stopOrder;
  bool checked;
  DateTime? checkedAt;

  TourStop({
    required this.customerId,
    required this.customerName,
    this.address = '',
    required this.lat,
    required this.lon,
    required this.demandKg,
    required this.stopOrder,
    this.checked = false,
    this.checkedAt,
  });

  Map<String, dynamic> toMap() => {
    'customerId': customerId,
    'customerName': customerName,
    'address': address,
    'lat': lat,
    'lon': lon,
    'demandKg': demandKg,
    'stopOrder': stopOrder,
    'checked': checked,
    'checkedAt': checkedAt != null ? Timestamp.fromDate(checkedAt!) : null,
  };

  factory TourStop.fromMap(Map<String, dynamic> m) => TourStop(
    customerId: m['customerId'] ?? '',
    customerName: m['customerName'] ?? '',
    address: m['address'] ?? '',
    lat: (m['lat'] as num?)?.toDouble() ?? 0,
    lon: (m['lon'] as num?)?.toDouble() ?? 0,
    demandKg: (m['demandKg'] as num?)?.toDouble() ?? 0,
    stopOrder: m['stopOrder'] ?? 0,
    checked: m['checked'] ?? false,
    checkedAt: (m['checkedAt'] as Timestamp?)?.toDate(),
  );
}

class Tour {
  final String id;
  final int dayNumber;
  final int tourIndex;
  final double totalLoadKg;
  final double totalDistKm;
  final double totalDurationMin;
  final bool durationIsEstimate; // true = haversine estimate, false = OSRM
  final int stopCount;
  final double utilizationPercent;
  String status; // pending, in_progress, completed
  final List<TourStop> stops;

  Tour({
    required this.id,
    required this.dayNumber,
    required this.tourIndex,
    required this.totalLoadKg,
    required this.totalDistKm,
    this.totalDurationMin = 0,
    this.durationIsEstimate = true,
    required this.stopCount,
    required this.utilizationPercent,
    this.status = 'pending',
    required this.stops,
  });

  Map<String, dynamic> toFirestore() => {
    'dayNumber': dayNumber,
    'tourIndex': tourIndex,
    'totalLoadKg': totalLoadKg,
    'totalDistKm': totalDistKm,
    'totalDurationMin': totalDurationMin,
    'durationIsEstimate': durationIsEstimate,
    'stopCount': stopCount,
    'utilizationPercent': utilizationPercent,
    'status': status,
    'stops': stops.map((s) => s.toMap()).toList(),
  };

  factory Tour.fromFirestore(DocumentSnapshot doc) {
    final d = doc.data() as Map<String, dynamic>;
    return Tour(
      id: doc.id,
      dayNumber: d['dayNumber'] ?? 1,
      tourIndex: d['tourIndex'] ?? 0,
      totalLoadKg: (d['totalLoadKg'] as num?)?.toDouble() ?? 0,
      totalDistKm: (d['totalDistKm'] as num?)?.toDouble() ?? 0,
      totalDurationMin: (d['totalDurationMin'] as num?)?.toDouble() ?? 0,
      durationIsEstimate: d['durationIsEstimate'] ?? true,
      stopCount: d['stopCount'] ?? 0,
      utilizationPercent: (d['utilizationPercent'] as num?)?.toDouble() ?? 0,
      status: d['status'] ?? 'pending',
      stops: (d['stops'] as List?)
          ?.map((s) => TourStop.fromMap(s as Map<String, dynamic>))
          .toList() ?? [],
    );
  }
}

class PlanDay {
  final int dayNumber;
  final List<Tour> tours;
  double get totalLoadKg => tours.fold(0, (s, t) => s + t.totalLoadKg);
  double get totalDistKm => tours.fold(0, (s, t) => s + t.totalDistKm);
  int get totalStops => tours.fold(0, (s, t) => s + t.stopCount);

  PlanDay({required this.dayNumber, required this.tours});
}

class Plan {
  final String id;
  final String name;
  final DateTime createdAt;
  String status; // planned, in_progress, completed
  final String distanceMode;
  final double totalDistKm;
  final double totalLoadKg;
  final double truckCapacityKg;
  final int customerCount;
  final int tourCount;
  final int dayCount;
  final List<Tour> tours;

  Plan({
    required this.id,
    required this.name,
    required this.createdAt,
    this.status = 'planned',
    this.distanceMode = 'haversine',
    required this.totalDistKm,
    required this.totalLoadKg,
    required this.truckCapacityKg,
    required this.customerCount,
    required this.tourCount,
    required this.dayCount,
    required this.tours,
  });

  List<PlanDay> get days {
    final Map<int, List<Tour>> grouped = {};
    for (final t in tours) {
      grouped.putIfAbsent(t.dayNumber, () => []).add(t);
    }
    return grouped.entries
      .map((e) => PlanDay(dayNumber: e.key, tours: e.value..sort((a, b) => a.tourIndex.compareTo(b.tourIndex))))
      .toList()..sort((a, b) => a.dayNumber.compareTo(b.dayNumber));
  }

  Map<String, dynamic> toFirestore() => {
    'name': name,
    'createdAt': Timestamp.fromDate(createdAt),
    'status': status,
    'distanceMode': distanceMode,
    'totalDistKm': totalDistKm,
    'totalLoadKg': totalLoadKg,
    'truckCapacityKg': truckCapacityKg,
    'customerCount': customerCount,
    'tourCount': tourCount,
    'dayCount': dayCount,
  };

  factory Plan.fromFirestore(DocumentSnapshot doc, List<Tour> tours) {
    final d = doc.data() as Map<String, dynamic>;
    return Plan(
      id: doc.id,
      name: d['name'] ?? '',
      createdAt: (d['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      status: d['status'] ?? 'planned',
      distanceMode: d['distanceMode'] ?? 'haversine',
      totalDistKm: (d['totalDistKm'] as num?)?.toDouble() ?? 0,
      totalLoadKg: (d['totalLoadKg'] as num?)?.toDouble() ?? 0,
      truckCapacityKg: (d['truckCapacityKg'] as num?)?.toDouble() ?? 2000,
      customerCount: d['customerCount'] ?? 0,
      tourCount: d['tourCount'] ?? 0,
      dayCount: d['dayCount'] ?? 0,
      tours: tours,
    );
  }
}
