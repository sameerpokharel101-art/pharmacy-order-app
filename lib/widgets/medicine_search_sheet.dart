import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';

/// Fast offline DDA search bottom sheet for Manual Quick-Add.
class MedicineSearchSheet extends StatefulWidget {
  const MedicineSearchSheet({super.key, required this.controller});

  final AppController controller;

  @override
  State<MedicineSearchSheet> createState() => _MedicineSearchSheetState();
}

class _MedicineSearchSheetState extends State<MedicineSearchSheet> {
  final _searchCtrl = TextEditingController();
  final _qtyCtrl = TextEditingController(text: '1 strip');
  final _strengthCtrl = TextEditingController();
  List<MedicineRecord> _results = [];
  bool _loading = false;
  bool _customMode = false;
  Manufacturer? _selectedMfr;
  bool _saveOnConfirm = true;

  @override
  void initState() {
    super.initState();
    _runSearch('');
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _qtyCtrl.dispose();
    _strengthCtrl.dispose();
    super.dispose();
  }

  Future<void> _runSearch(String query) async {
    setState(() => _loading = true);
    final rows = await widget.controller.db.searchMedicines(query, limit: 40);
    if (!mounted) return;
    setState(() {
      _results = rows;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.85,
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
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Manual Quick-Add',
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => setState(() => _customMode = !_customMode),
                    icon: Icon(_customMode ? Icons.search : Icons.add_circle_outline),
                    label: Text(_customMode ? 'Search DDA' : 'Custom Entry'),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _searchCtrl,
                      autofocus: true,
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        labelText: _customMode ? 'Medicine Name' : 'Search DDA Brand / Generic',
                        hintText: 'e.g. Pantop 40, Amox-CTL',
                        prefixIcon: const Icon(Icons.medication_outlined),
                        suffixIcon: _searchCtrl.text.isEmpty
                            ? null
                            : IconButton(
                                icon: const Icon(Icons.clear),
                                onPressed: () {
                                  _searchCtrl.clear();
                                  _runSearch('');
                                },
                              ),
                      ),
                      onChanged: (v) {
                        if (!_customMode) _runSearch(v);
                        setState(() {});
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _qtyCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Qty',
                        hintText: '5 strip',
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            if (_customMode)
              Expanded(child: _buildCustomForm())
            else
              Expanded(child: _buildSearchResults()),
          ],
        ),
      ),
    );
  }

  Widget _buildCustomForm() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TextField(
          controller: _strengthCtrl,
          decoration: const InputDecoration(
            labelText: 'Strength / Pack (optional)',
            hintText: 'e.g. 500mg, 40mg, 100ml',
          ),
        ),
        const SizedBox(height: 14),
        DropdownButtonFormField<Manufacturer>(
          initialValue: _selectedMfr,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Manufacturer (leave blank to auto-match DDA)',
          ),
          items: [
            for (final m in widget.controller.manufacturers)
              DropdownMenuItem(
                value: m,
                child: Text(m.name, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (m) => setState(() => _selectedMfr = m),
        ),
        const SizedBox(height: 10),
        if (_selectedMfr != null)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'Save-on-Confirm permanently',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: const Text(
              'Remember this medicine → manufacturer link for future scans.',
            ),
            value: _saveOnConfirm,
            onChanged: (v) => setState(() => _saveOnConfirm = v),
          ),
        const SizedBox(height: 16),
        ElevatedButton.icon(
          icon: const Icon(Icons.add),
          label: const Text('Add to Today’s Order'),
          onPressed: () async {
            final name = _searchCtrl.text.trim();
            if (name.isEmpty) return;
            await widget.controller.manualQuickAddFreeText(
              medicineName: name,
              strength: _strengthCtrl.text.trim(),
              qty: _qtyCtrl.text.trim(),
              manufacturer: _selectedMfr,
              saveOnConfirm: _saveOnConfirm && _selectedMfr != null,
            );
            if (!mounted) return;
            Navigator.pop(context, true);
          },
        ),
      ],
    );
  }

  Widget _buildSearchResults() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_results.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.search_off, size: 48, color: AppTheme.inkMuted),
            const SizedBox(height: 10),
            const Text(
              'Not found in DDA catalog.',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            ElevatedButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('Add as Custom Medicine'),
              onPressed: () => setState(() => _customMode = true),
            ),
          ],
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      itemCount: _results.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final med = _results[index];
        final isUser = med.sourceStatus == 'USER_CONFIRMED';
        return Card(
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () async {
              await widget.controller.manualQuickAddMedicine(
                medicine: med,
                qty: _qtyCtrl.text.trim(),
              );
              if (!context.mounted) return;
              Navigator.pop(context, true);
            },
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                med.displayLabel,
                                style: const TextStyle(
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w800,
                                  color: AppTheme.ink,
                                ),
                              ),
                            ),
                            if (isUser)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: AppTheme.primaryContainer,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: const Text(
                                  'SAVED',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: AppTheme.primary,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          med.manufacturerName,
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.primary,
                          ),
                        ),
                        if (med.genericApi.isNotEmpty || med.form.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              [med.form, med.genericApi]
                                  .where((e) => e.isNotEmpty)
                                  .join(' • '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 13, color: AppTheme.inkMuted),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Icon(Icons.add_box_rounded, color: AppTheme.primary, size: 28),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
