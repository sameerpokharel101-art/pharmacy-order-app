import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_order_app/models/models.dart';
import 'package:pharmacy_order_app/services/csv_import_service.dart';
import 'package:pharmacy_order_app/services/export_service.dart';
import 'package:pharmacy_order_app/services/vision_ai_service.dart';
import 'package:pharmacy_order_app/utils/text_normalizer.dart';

void main() {
  group('TextNormalizer', () {
    test('normalizes legal suffixes and casing for manufacturer matching', () {
      expect(
        TextNormalizer.manufacturerCanonicalKey('Asian Pharmaceuticals Pvt. Ltd.'),
        'asian',
      );
      expect(
        TextNormalizer.manufacturerCanonicalKey('SUN PHARMACEUTICAL INDUSTRIES LTD'),
        'sun',
      );
      expect(
        TextNormalizer.manufacturerCanonicalKey('Intas Pharmaceuticals Ltd.'),
        'intas',
      );
    });

    test('extracts strength numbers cleanly', () {
      expect(TextNormalizer.strengthNumbers('40+30MG'), {'40', '30'});
      expect(TextNormalizer.strengthNumbers('625 mg'), {'625'});
      expect(TextNormalizer.normStrength('500 GM'), '500g');
    });

    test('computes strong fuzzy similarity for minor handwriting typos', () {
      expect(TextNormalizer.similarity('Pantopren 40', 'PANTOPREN 40'), 1.0);
      expect(TextNormalizer.similarity('Pantop-D', 'PANTOP D'), 1.0);
      expect(TextNormalizer.similarity('Amoxctl', 'Amox-CTL'), greaterThan(0.8));
    });
  });

  group('VisionAiService', () {
    test('parses strict JSON array even if wrapped in markdown fences', () {
      final service = VisionAiService();
      const raw = '''
```json
[
  {"raw_text": "Pantop 40 - 5 strip", "medicine_name": "Pantop", "strength": "40mg", "qty": "5 strip", "suggested_manufacturer": ""}
]
```
''';
      final parsed = service.parseStrictJson(raw);
      expect(parsed.length, 1);
      expect(parsed.first.medicineName, 'Pantop');
      expect(parsed.first.strength, '40mg');
      expect(parsed.first.qty, '5 strip');
      expect(parsed.first.suggestedManufacturer, '');
    });
  });

  group('CsvImportService', () {
    test('auto-maps DDA CSV column headers accurately', () {
      final service = CsvImportService();
      final mapping = service.autoGuessMapping([
        'brand_name',
        'strength',
        'form',
        'generic_api',
        'manufacturer_name',
        'source_status',
      ]);
      expect(mapping.brandName, 0);
      expect(mapping.strength, 1);
      expect(mapping.form, 2);
      expect(mapping.genericApi, 3);
      expect(mapping.manufacturerName, 4);
      expect(mapping.sourceStatus, 5);
    });
  });

  group('ExportService', () {
    test('generates clean supplier call list without pricing/rates/margins', () {
      final output = ExportService.formatSupplierCallListText(
        supplierName: 'Babina Pharma Pvt. Ltd.',
        supplierPhone: '9800000000',
        orderDate: '2026-12-26',
        items: const [
          OrderItem(
            id: 1,
            orderId: 1,
            rawText: 'Pantop 40 - 5',
            medicineName: 'PANTOP',
            strength: '40mg',
            qty: '5 strip',
            manufacturerId: 1,
            manufacturerName: 'Asian',
            matchStatus: 'matched',
            updatedAt: '2026-12-26T00:00:00',
          ),
        ],
      );
      expect(output, contains('Babina Pharma Pvt. Ltd.'));
      expect(output, contains('[ Asian ]'));
      expect(output, contains('PANTOP 40mg'));
      expect(output, contains('Qty: 5 strip'));
      final lower = output.toLowerCase();
      expect(lower, isNot(contains('price')));
      expect(lower, isNot(contains('mrp')));
      expect(lower, isNot(contains('margin')));
      expect(lower, isNot(contains('discount')));
      expect(lower, isNot(contains('total rs')));
    });
  });
}
