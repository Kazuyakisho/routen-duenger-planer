class CsvParseResult {
  final List<String> headers;
  final List<List<String>> rows;
  CsvParseResult({required this.headers, required this.rows});
}

class ColumnMapping {
  int name;
  int lat;
  int lon;
  int demand;
  int timeStart;
  int timeEnd;

  ColumnMapping({
    this.name = -1,
    this.lat = -1,
    this.lon = -1,
    this.demand = -1,
    this.timeStart = -1,
    this.timeEnd = -1,
  });

  ColumnMapping copyWith({int? name, int? lat, int? lon, int? demand, int? timeStart, int? timeEnd}) =>
    ColumnMapping(
      name: name ?? this.name,
      lat: lat ?? this.lat,
      lon: lon ?? this.lon,
      demand: demand ?? this.demand,
      timeStart: timeStart ?? this.timeStart,
      timeEnd: timeEnd ?? this.timeEnd,
    );
}

class CsvImportWarning {
  final int row;
  final String field;
  final String rawValue;
  final String message;
  final int? customerIndex;
  CsvImportWarning({required this.row, required this.field, required this.rawValue, required this.message, this.customerIndex});
}

const _knownMappings = <String, List<String>>{
  'name': ['name', 'kunde', 'kundenname', 'customer', 'bezeichnung', 'firma', 'company', 'adresse', 'address'],
  'lat': ['lat', 'latitude', 'breitengrad'],
  'lon': ['lon', 'lng', 'longitude', 'laengengrad', 'längengrad'],
  'demand': ['demand', 'bedarf', 'menge', 'quantity', 'gewicht', 'weight', 'load', 'ladung', 'duenger_kg', 'duenger', 'kg', 'gewicht_kg', 'menge_kg', 'liefermenge'],
  'timeStart': ['zeitfenster_von', 'time_start', 'von', 'start', 'open', 'fenster_von'],
  'timeEnd': ['zeitfenster_bis', 'time_end', 'bis', 'end', 'close', 'fenster_bis'],
};

CsvParseResult parseCsv(String text) {
  final lines = text.split(RegExp(r'\r?\n')).where((l) => l.trim().isNotEmpty).toList();
  if (lines.length < 2) return CsvParseResult(headers: [], rows: []);

  final sep = lines[0].contains(';') ? ';' : ',';
  final quoteRegex = RegExp('^["\']|["\']' + r'$');
  final headers = _splitCsvLine(lines[0], sep).map((h) => h.trim().replaceAll(quoteRegex, '')).toList();
  final rows = <List<String>>[];
  for (int i = 1; i < lines.length; i++) {
    final vals = _splitCsvLine(lines[i], sep);
    if (vals.any((v) => v.isNotEmpty)) rows.add(vals);
  }
  return CsvParseResult(headers: headers, rows: rows);
}

List<String> _splitCsvLine(String line, String sep) {
  final vals = <String>[];
  var cur = StringBuffer();
  var inQuote = false;
  for (int i = 0; i < line.length; i++) {
    final ch = line[i];
    if (ch == '"') {
      inQuote = !inQuote;
    } else if (ch == sep && !inQuote) {
      vals.add(cur.toString().trim());
      cur = StringBuffer();
    } else {
      cur.write(ch);
    }
  }
  vals.add(cur.toString().trim());
  return vals;
}

ColumnMapping autoMapColumns(List<String> headers) {
  final mapping = ColumnMapping();
  final lower = headers.map((h) => h.toLowerCase().replaceAll(RegExp(r'[^a-zäöü0-9_]'), '')).toList();

  for (final entry in _knownMappings.entries) {
    final idx = lower.indexWhere((h) => entry.value.contains(h));
    if (idx != -1) {
      switch (entry.key) {
        case 'name': mapping.name = idx;
        case 'lat': mapping.lat = idx;
        case 'lon': mapping.lon = idx;
        case 'demand': mapping.demand = idx;
        case 'timeStart': mapping.timeStart = idx;
        case 'timeEnd': mapping.timeEnd = idx;
      }
    }
  }
  return mapping;
}

final _quoteStrip = RegExp('^["\']|["\']' + r'$');

/// Robust number parser for general values (demand, etc.)
double? parseNum(String? v) {
  if (v == null || v.trim().isEmpty) return null;
  final s = v.trim().replaceAll(_quoteStrip, '');
  final lastComma = s.lastIndexOf(',');
  final lastDot = s.lastIndexOf('.');
  String cleaned;
  if (lastComma > lastDot) {
    cleaned = s.replaceAll('.', '').replaceFirst(',', '.');
  } else {
    cleaned = s.replaceAll(',', '');
  }
  return double.tryParse(cleaned);
}

/// Smart coordinate parser: fixes Excel-mangled values like "52.640.911" -> 52.640911
double? parseCoord(String? v) {
  if (v == null || v.trim().isEmpty) return null;
  final s = v.trim().replaceAll(_quoteStrip, '');

  // Step 1: Simple parse — if only 1 dot/comma and result is valid, use it
  final dotCount = '.'.allMatches(s).length;
  final commaCount = ','.allMatches(s).length;
  if (dotCount <= 1 && commaCount <= 1) {
    final plain = double.tryParse(s.replaceFirst(',', '.'));
    if (plain != null && plain.abs() <= 180) return plain;
  }

  // Step 2: Corrupted value (multiple dots or out of range)
  final neg = s.startsWith('-');
  final digits = s.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.length < 3) return null;

  final c1 = double.tryParse('${digits.substring(0, 1)}.${digits.substring(1)}');
  final c2 = double.tryParse('${digits.substring(0, 2)}.${digits.substring(2)}');

  bool inRange(double? x) => x != null && x >= 1 && x <= 60;
  bool valid(double? x) => x != null && x.abs() <= 180;

  final r1 = inRange(c1);
  final r2 = inRange(c2);
  double? result;
  if (r2 && !r1) {
    result = c2;
  } else if (r1 && !r2) {
    result = c1;
  } else if (r1 && r2) {
    result = c2;
  } else if (valid(c2)) {
    result = c2;
  } else if (valid(c1)) {
    result = c1;
  }

  if (result == null) return null;
  return neg ? -result : result;
}

/// Validate coordinates for plausibility (Europe range)
class CoordValidation {
  final bool valid;
  final String? warning;
  CoordValidation({required this.valid, this.warning});
}

CoordValidation validateCoord(double lat, double lon) {
  if (lat < 35 || lat > 72) {
    return CoordValidation(valid: false, warning: 'Breitengrad $lat ausserhalb Europa (35-72)');
  }
  if (lon < -15 || lon > 45) {
    return CoordValidation(valid: false, warning: 'Laengengrad $lon ausserhalb Europa (-15 bis 45)');
  }
  return CoordValidation(valid: true);
}

/// IQR-based outlier detection
List<int> detectOutliers(List<double> lats, List<double> lons) {
  final outliers = <int>[];
  final latOutliers = _iqrOutliers(lats);
  final lonOutliers = _iqrOutliers(lons);
  for (int i = 0; i < lats.length; i++) {
    if (latOutliers.contains(i) || lonOutliers.contains(i)) {
      outliers.add(i);
    }
  }
  return outliers;
}

Set<int> _iqrOutliers(List<double> values) {
  if (values.length < 4) return {};
  final sorted = List<double>.from(values)..sort();
  final q1 = sorted[(sorted.length * 0.25).floor()];
  final q3 = sorted[(sorted.length * 0.75).floor()];
  final iqr = q3 - q1;
  final lower = q1 - 1.5 * iqr;
  final upper = q3 + 1.5 * iqr;
  final result = <int>{};
  for (int i = 0; i < values.length; i++) {
    if (values[i] < lower || values[i] > upper) result.add(i);
  }
  return result;
}
