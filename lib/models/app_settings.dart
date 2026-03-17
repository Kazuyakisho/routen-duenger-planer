import 'package:cloud_firestore/cloud_firestore.dart';

class AppSettings {
  final double truckCapacityKg;
  final int maxDriveMinutes;
  final bool useOSRM;
  final double depotLat;
  final double depotLon;
  final String depotName;
  final String depotAddress;

  const AppSettings({
    this.truckCapacityKg = 2000,
    this.maxDriveMinutes = 480,
    this.useOSRM = true,
    this.depotLat = 52.3759,
    this.depotLon = 9.7320,
    this.depotName = 'Lager Hannover',
    this.depotAddress = '',
  });

  Map<String, dynamic> toFirestore() => {
    'truckCapacityKg': truckCapacityKg,
    'maxDriveMinutes': maxDriveMinutes,
    'useOSRM': useOSRM,
    'depotLat': depotLat,
    'depotLon': depotLon,
    'depotName': depotName,
    'depotAddress': depotAddress,
  };

  factory AppSettings.fromFirestore(DocumentSnapshot doc) {
    final d = doc.data() as Map<String, dynamic>? ?? {};
    return AppSettings(
      truckCapacityKg: (d['truckCapacityKg'] as num?)?.toDouble() ?? 2000,
      maxDriveMinutes: d['maxDriveMinutes'] ?? 480,
      useOSRM: d['useOSRM'] ?? true,
      depotLat: (d['depotLat'] as num?)?.toDouble() ?? 52.3759,
      depotLon: (d['depotLon'] as num?)?.toDouble() ?? 9.7320,
      depotName: d['depotName'] ?? 'Lager Hannover',
      depotAddress: d['depotAddress'] ?? '',
    );
  }

  AppSettings copyWith({
    double? truckCapacityKg,
    int? maxDriveMinutes,
    bool? useOSRM,
    double? depotLat,
    double? depotLon,
    String? depotName,
    String? depotAddress,
  }) => AppSettings(
    truckCapacityKg: truckCapacityKg ?? this.truckCapacityKg,
    maxDriveMinutes: maxDriveMinutes ?? this.maxDriveMinutes,
    useOSRM: useOSRM ?? this.useOSRM,
    depotLat: depotLat ?? this.depotLat,
    depotLon: depotLon ?? this.depotLon,
    depotName: depotName ?? this.depotName,
    depotAddress: depotAddress ?? this.depotAddress,
  );
}
