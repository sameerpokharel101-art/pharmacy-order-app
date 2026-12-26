import 'package:material_ui/material_ui.dart';

import '../services/csv_import_service.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';

/// Column mapping + duplicate merge / replace dialog for importing custom DDA CSVs.
class CsvImportDialog extends StatefulWidget {
  const CsvImportDialog({
    super.key,
    required this.controller,
    required this.preview,
  });

  final AppController controller;
  final ParsedCsvPreview preview;

  @override
  State<CsvImportDialog> createState() => _CsvImportDialogState();
}

class _CsvImportDialogState extends State<CsvImportDialog> {
  final _service = CsvImportService();
  late int _brandIdx;
  late int? _strengthIdx;
  late int? _formIdx;
  late int? _genericIdx;
  late int _mfrIdx;
  late int? _statusIdx;
  bool _replaceExisting = false;
  bool _importing = false;

  @override
  void initState() {
    super.initState();
    final guess = _service.autoGuessMapping(widget.preview.headers);
    _brandIdx = guess.brandName;
    _strengthIdx = guess.strength;
    _formIdx = guess.form;
    _genericIdx = guess.genericApi;
    _mfrIdx = guess.manufacturerName;
    _statusIdx = guess.sourceStatus;
  }

  @override
  Widget build(BuildContext context) {
    final headers = widget.preview.headers;
    return AlertDialog(
      title: Text(
        'Import CSV (${widget.preview.rows.length} rows)',
        style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
      ),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.preview.fileName,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.primary,
                ),
              ),
              const SizedBox(height: 12),
              _reqDropdown('Brand Name *', _brandIdx, headers, (v) {
                setState(() => _brandIdx = v);
              }),
              const SizedBox(height: 8),
              _reqDropdown('Manufacturer Name *', _mfrIdx, headers, (v) {
                setState(() => _mfrIdx = v);
              }),
              const SizedBox(height: 8),
              _optDropdown('Strength', _strengthIdx, headers, (v) {
                setState(() => _strengthIdx = v);
              }),
              const SizedBox(height: 8),
              _optDropdown('Form (Tablet/Syrup)', _formIdx, headers, (v) {
                setState(() => _formIdx = v);
              }),
              const SizedBox(height: 8),
              _optDropdown('Generic API', _genericIdx, headers, (v) {
                setState(() => _genericIdx = v);
              }),
              const SizedBox(height: 8),
              _optDropdown('Source Status', _statusIdx, headers, (v) {
                setState(() => _statusIdx = v);
              }),
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Replace existing DDA rows',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: const Text(
                  'OFF = merge & deduplicate. ON = replace DDA catalog (your Save-on-Confirm items are kept safe).',
                ),
                value: _replaceExisting,
                onChanged: _importing ? null : (v) => setState(() => _replaceExisting = v),
              ),
              if (_importing) ...[
                const SizedBox(height: 12),
                const LinearProgressIndicator(),
                const SizedBox(height: 6),
                const Text('Importing and deduplicating rows...'),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _importing ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _importing
              ? null
              : () async {
                  setState(() => _importing = true);
                  final records = _service.mapRows(
                    widget.preview.rows,
                    CsvColumnMapping(
                      brandName: _brandIdx,
                      strength: _strengthIdx,
                      form: _formIdx,
                      genericApi: _genericIdx,
                      manufacturerName: _mfrIdx,
                      sourceStatus: _statusIdx,
                    ),
                  );
                  final summary = await widget.controller.db.importMedicinesRows(
                    records: records,
                    replaceExistingDda: _replaceExisting,
                  );
                  await widget.controller.refreshAll();
                  if (context.mounted) Navigator.pop(context, summary);
                },
          child: const Text('Import Now'),
        ),
      ],
    );
  }

  Widget _reqDropdown(
    String label,
    int value,
    List<String> headers,
    ValueChanged<int> onChanged,
  ) {
    final safeVal = value >= 0 && value < headers.length ? value : 0;
    return DropdownButtonFormField<int>(
      initialValue: safeVal,
      isExpanded: true,
      decoration: InputDecoration(isDense: true, labelText: label),
      items: [
        for (var i = 0; i < headers.length; i++)
          DropdownMenuItem(
            value: i,
            child: Text(headers[i].isEmpty ? 'Column ${i + 1}' : headers[i]),
          ),
      ],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
  }

  Widget _optDropdown(
    String label,
    int? value,
    List<String> headers,
    ValueChanged<int?> onChanged,
  ) {
    final safeVal = (value != null && value >= 0 && value < headers.length) ? value : null;
    return DropdownButtonFormField<int?>(
      initialValue: safeVal,
      isExpanded: true,
      decoration: InputDecoration(isDense: true, labelText: label),
      items: [
        const DropdownMenuItem<int?>(value: null, child: Text('— Skip —')),
        for (var i = 0; i < headers.length; i++)
          DropdownMenuItem<int?>(
            value: i,
            child: Text(headers[i].isEmpty ? 'Column ${i + 1}' : headers[i]),
          ),
      ],
      onChanged: onChanged,
    );
  }
}
