import 'package:flutter_test/flutter_test.dart';
import 'package:duenger_planer/services/csv_parser.dart';

void main() {
  group('CSV Parser', () {
    test('parseCoord handles normal values', () {
      expect(parseCoord('52.3759'), closeTo(52.3759, 0.001));
      expect(parseCoord('9.7320'), closeTo(9.7320, 0.001));
    });

    test('parseCoord fixes Excel-corrupted values', () {
      expect(parseCoord('52.640.911'), closeTo(52.640911, 0.001));
      expect(parseCoord('522.804'), closeTo(52.2804, 0.01));
      expect(parseCoord('971.952'), closeTo(9.71952, 0.001));
    });

    test('parseNum handles German number formats', () {
      expect(parseNum('1.200,50'), closeTo(1200.50, 0.01));
      expect(parseNum('500'), closeTo(500, 0.1));
      expect(parseNum('1.200'), closeTo(1.2, 0.01)); // single dot = decimal
    });

    test('parseCsv splits correctly', () {
      final result = parseCsv('name;kg\nMueller;500\nSchmidt;1200');
      expect(result.headers, ['name', 'kg']);
      expect(result.rows.length, 2);
    });

    test('autoMapColumns maps known columns', () {
      final mapping = autoMapColumns(['name', 'lat', 'lon', 'duenger_kg']);
      expect(mapping.name, 0);
      expect(mapping.lat, 1);
      expect(mapping.lon, 2);
      expect(mapping.demand, 3);
    });
  });
}
