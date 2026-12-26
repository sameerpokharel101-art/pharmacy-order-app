import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';

/// Assigns/edits a scanned item's manufacturer with Save-on-Confirm support
/// so medicines not found in DDA are stored permanently once confirmed.
class AssignManufacturerSheet extends StatefulWidget {
  const AssignManufacturerSheet({
    super.key,
    required this.controller,
    required this.item,
  });

  final AppController controller;
  final OrderItem item;

  @override
  State<AssignManufacturerSheet> createState() => _AssignManufacturerSheetState();
}

class _AssignManufacturerSheetState extends State<AssignManufacturerSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _strengthCtrl;
  late final TextEditingController _qtyCtrl;
  final _mfrSearchCtrl = TextEditingController();
  final _newMfrCtrl = TextEditingController();

  int? _selectedMfrId;
  bool _saveOnConfirm = true;
  List<MedicineRecord> _ddaSuggestions = [];

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.item.medicineName);
    _strengthCtrl = TextEditingController(text: widget.item.strength);
    _qtyCtrl = TextEditingController(text: widget.item.qty);
    _selectedMfrId = widget.item.manufacturerId;
    _loadSuggestions();
  }

  Future<void> _loadSuggestions() async {
    final hits = await widget.controller.db.searchMedicines(
      _nameCtrl.text.trim(),
      limit: 6,
    );
    if (!mounted) return;
    setState(() => _ddaSuggestions = hits);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _strengthCtrl.dispose();
    _qtyCtrl.dispose();
    _mfrSearchCtrl.dispose();
    _newMfrCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final filter = _mfrSearchCtrl.text.trim().toLowerCase();
    final filteredMfrs = widget.controller.manufacturers.where((m) {
      if (filter.isEmpty) return true;
      return m.name.toLowerCase().contains(filter);
    }).toList();

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.88,
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 44,
              height: 5,
              decoration: BoxDecoration(
                color: AppTheme.border,
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 14, 16, 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Confirm Medicine & Manufacturer',
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
                children: [
                  if (widget.item.rawText.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.all(10),
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: AppTheme.canvas,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppTheme.border),
                      ),
                      child: Text(
                        'Copy text: "${widget.item.rawText}"',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.inkMuted,
                        ),
                      ),
                    ),
                  TextField(
                    controller: _nameCtrl,
                    decoration: const InputDecoration(labelText: 'Medicine Name'),
                    onChanged: (_) => _loadSuggestions(),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _strengthCtrl,
                          decoration: const InputDecoration(labelText: 'Strength'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _qtyCtrl,
                          decoration: const InputDecoration(labelText: 'Qty'),
                        ),
                      ),
                    ],
                  ),
                  if (_ddaSuggestions.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    const Text(
                      'DDA Matches (tap to pick):',
                      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 6),
                    for (final med in _ddaSuggestions)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            alignment: Alignment.centerLeft,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            side: const BorderSide(color: AppTheme.border),
                          ),
                          onPressed: () async {
                            final resolved = await widget.controller.db
                                .resolveManufacturerByName(med.manufacturerName);
                            setState(() {
                              _nameCtrl.text = med.brandName;
                              if (_strengthCtrl.text.trim().isEmpty) {
                                _strengthCtrl.text = med.strength;
                              }
                              _selectedMfrId = resolved?.id ?? med.manufacturerId;
                            });
                          },
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                med.displayLabel,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: AppTheme.ink,
                                ),
                              ),
                              Text(
                                med.manufacturerName,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  color: AppTheme.primary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                  const SizedBox(height: 12),
                  const Text(
                    'Select Manufacturer:',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _mfrSearchCtrl,
                    decoration: const InputDecoration(
                      hintText: 'Filter companies...',
                      prefixIcon: Icon(Icons.business),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    height: 190,
                    decoration: BoxDecoration(
                      border: Border.all(color: AppTheme.border),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: ListView.builder(
                      itemCount: filteredMfrs.length,
                      itemBuilder: (context, index) {
                        final m = filteredMfrs[index];
                        final selected = m.id == _selectedMfrId;
                        return ListTile(
                          dense: true,
                          selected: selected,
                          selectedTileColor: AppTheme.primaryContainer,
                          title: Text(
                            m.name,
                            style: TextStyle(
                              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                              color: AppTheme.ink,
                            ),
                          ),
                          trailing: selected
                              ? const Icon(Icons.check_circle, color: AppTheme.primary)
                              : null,
                          onTap: () => setState(() => _selectedMfrId = m.id),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _newMfrCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Or add new manufacturer',
                            hintText: 'Company name',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: () async {
                          final name = _newMfrCtrl.text.trim();
                          if (name.isEmpty) return;
                          final m = await widget.controller.db
                              .findOrCreateManufacturer(name);
                          await widget.controller.refreshAll();
                          setState(() {
                            _selectedMfrId = m.id;
                            _newMfrCtrl.clear();
                          });
                        },
                        child: const Text('Add'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Save-on-Confirm (Permanent)',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                    subtitle: const Text(
                      'Save this medicine → manufacturer link in SQLite so future scans match automatically.',
                    ),
                    value: _saveOnConfirm,
                    onChanged: (v) => setState(() => _saveOnConfirm = v),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  icon: const Icon(Icons.check),
                  label: const Text('Confirm & Route Supplier'),
                  onPressed: _selectedMfrId == null
                      ? null
                      : () async {
                          await widget.controller.assignItemManufacturer(
                            itemId: widget.item.id,
                            medicineName: _nameCtrl.text.trim(),
                            strength: _strengthCtrl.text.trim(),
                            qty: _qtyCtrl.text.trim(),
                            manufacturerId: _selectedMfrId!,
                            saveOnConfirm: _saveOnConfirm,
                          );
                          if (!context.mounted) return;
                          Navigator.pop(context, true);
                        },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
