import 'package:cloud_firestore/cloud_firestore.dart';

class Customer {
  final String id;
  final String name;
  final String address;
  final double lat;
  final double lon;
  final double demandKg;
  final int timeWindowStart;
  final int timeWindowEnd;
  final String notes;
  final bool active;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const Customer({
    required this.id,
    required this.name,
    this.address = '',
    required this.lat,
    required this.lon,
    required this.demandKg,
    this.timeWindowStart = 7,
    this.timeWindowEnd = 18,
    this.notes = '',
    this.active = true,
    this.createdAt,
    this.updatedAt,
  });

  Map<String, dynamic> toFirestore() => {
    'name': name,
    'address': address,
    'lat': lat,
    'lon': lon,
    'demandKg': demandKg,
    'timeWindowStart': timeWindowStart,
    'timeWindowEnd': timeWindowEnd,
    'notes': notes,
    'active': active,
    'createdAt': createdAt ?? FieldValue.serverTimestamp(),
    'updatedAt': FieldValue.serverTimestamp(),
  };

  factory Customer.fromFirestore(DocumentSnapshot doc) {
    final d = doc.data() as Map<String, dynamic>;
    return Customer(
      id: doc.id,
      name: d['name'] ?? '',
      address: d['address'] ?? '',
      lat: (d['lat'] as num?)?.toDouble() ?? 0,
      lon: (d['lon'] as num?)?.toDouble() ?? 0,
      demandKg: (d['demandKg'] as num?)?.toDouble() ?? 100,
      timeWindowStart: d['timeWindowStart'] ?? 7,
      timeWindowEnd: d['timeWindowEnd'] ?? 18,
      notes: d['notes'] ?? '',
      active: d['active'] ?? true,
      createdAt: (d['createdAt'] as Timestamp?)?.toDate(),
      updatedAt: (d['updatedAt'] as Timestamp?)?.toDate(),
    );
  }

  Customer copyWith({
    String? id,
    String? name,
    String? address,
    double? lat,
    double? lon,
    double? demandKg,
    int? timeWindowStart,
    int? timeWindowEnd,
    String? notes,
    bool? active,
  }) => Customer(
    id: id ?? this.id,
    name: name ?? this.name,
    address: address ?? this.address,
    lat: lat ?? this.lat,
    lon: lon ?? this.lon,
    demandKg: demandKg ?? this.demandKg,
    timeWindowStart: timeWindowStart ?? this.timeWindowStart,
    timeWindowEnd: timeWindowEnd ?? this.timeWindowEnd,
    notes: notes ?? this.notes,
    active: active ?? this.active,
    createdAt: createdAt,
    updatedAt: updatedAt,
  );
}
