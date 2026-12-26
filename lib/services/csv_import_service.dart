import 'dart:io';

import 'package:csv/csv.dart';
import 'package:file_picker/file_picker.dart';

import '../models/models.dart';

class ParsedCsvPreview {
  final String fileName;
  final List<String> headers;
  final List<List<String>> rows;

  const ParsedCsvPreview({
    required this.fileName,
    required this.headers,
    required this.rows,
  });
}

class CsvColumnMapping {
  final int brandName;
  final int? strength;
  final int? form;
  final int? genericApi;
  final int manufacturerName;
  final int? sourceStatus;

  const CsvColumnMapping({
    required this.brandName,
    this.strength,
    this.form,
    this.genericApi,
    required this.manufacturerName,
    this.sourceStatus,
  });
}

class CsvImportService {
  Future<ParsedCsvPreview?> pickCsvFile() async {
    final files = await FilePicker.pickFiles(
      dialogTitle: 'Select DDA / Medicine CSV File',
      type: FileType.custom,
      allowedExtensions: const ['csv', 'txt'],
    );
    if (files.isEmpty) return null;

    final file = files.first;
    final path = file.path;
    if (path == null) {
      throw const FileSystemException('Could not access selected CSV file path.');
    }

    final rawText = await File(path).readAsString();
    final rows = CsvDecoder().convert(rawText);
    if (rows.isEmpty) {
      throw const FormatException('The selected CSV file is empty.');
    }

    final headers = rows.first.map((e) => e.toString().trim()).toList();
    final dataRows = rows
        .sublist(1)
        .map((r) => r.map((e) => e.toString().trim()).toList())
        .where((r) => r.any((cell) => cell.isNotEmpty))
        .toList();

    return ParsedCsvPreview(
      fileName: file.name,
      headers: headers,
      rows: dataRows,
    );
  }

  /// Auto-guesses column indexes from standard or custom DDA CSV headers.
  CsvColumnMapping autoGuessMapping(List<String> headers) {
    int find(List<String> hints) {
      for (var i = 0; i < headers.length; i++) {
        final h = headers[i].toLowerCase().trim();
        for (final hint in hints) {
          if (h == hint) return i;
        }
      }
      for (var i = 0; i < headers.length; i++) {
        final h = headers[i].toLowerCase().trim();
        for (final hint in hints) {
          if (h.contains(hint)) return i;
        }
      }
      return -1;
    }

    int? opt(int idx) => idx >= 0 ? idx : null;

    final b = find(['brand_name', 'brand', 'medicine_name', 'medicine', 'product', 'name']);
    final m = find(['manufacturer_name', 'manufacturer', 'company', 'mfr', 'mfg']);
    return CsvColumnMapping(
      brandName: b >= 0 ? b : 0,
      strength: opt(find(['strength', 'power', 'dose', 'mg'])),
      form: opt(find(['form', 'dosage_form', 'type'])),
      genericApi: opt(find(['generic_api', 'generic', 'composition', 'molecule', 'api'])),
      manufacturerName: m >= 0 ? m : (headers.length > 1 ? 1 : 0),
      sourceStatus: opt(find(['source_status', 'status', 'category', 'source'])),
    );
  }

  List<MedicineRecord> mapRows(
    List<List<String>> rows,
    CsvColumnMapping mapping,
  ) {
    String cell(List<String> row, int? idx) {
      if (idx == null || idx < 0 || idx >= row.length) return '';
      return row[idx].trim();
    }

    final out = <MedicineRecord>[];
    for (final row in rows) {
      final brand = cell(row, mapping.brandName);
      final mfr = cell(row, mapping.manufacturerName);
      if (brand.isEmpty || mfr.isEmpty) continue;
      out.add(
        MedicineRecord(
          brandName: brand,
          strength: cell(row, mapping.strength),
          form: cell(row, mapping.form),
          genericApi: cell(row, mapping.genericApi),
          manufacturerName: mfr,
          sourceStatus: cell(row, mapping.sourceStatus).isEmpty
              ? 'CSV_IMPORT'
              : cell(row, mapping.sourceStatus),
        ),
      );
    }
    return out;
  }
}
