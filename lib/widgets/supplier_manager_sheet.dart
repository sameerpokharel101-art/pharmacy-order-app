import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';

/// Modal sheet to add or edit a supplier and manage its linked manufacturers.
class SupplierEditorSheet extends StatefulWidget {
  const SupplierEditorSheet({
    super.key,
    required this.controller,
    this.existing,
  });

  final AppController controller;
  final Supplier? existing;

  @override
  State<SupplierEditorSheet> createState() => _SupplierEditorSheetState();
}

class _SupplierEditorSheetState extends State<SupplierEditorSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _notesCtrl;
  final _mfrSearchCtrl = TextEditingController();
  final _newMfrCtrl = TextEditingController();

  bool _active = true;
  Set<int> _linkedMfrIds = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.existing?.name ?? '');
    _phoneCtrl = TextEditingController(text: widget.existing?.phone ?? '');
    _notesCtrl = TextEditingController(text: widget.existing?.notes ?? '');
    _active = widget.existing?.active ?? true;
    _loadLinks();
  }

  Future<void> _loadLinks() async {
    if (widget.existing != null) {
      _linkedMfrIds =
          await widget.controller.db.getManufacturerIdsForSupplier(widget.existing!.id);
    }
    if (!mounted) return;
    setState(() => _loading = false);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _notesCtrl.dispose();
    _mfrSearchCtrl.dispose();
    _newMfrCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final filter = _mfrSearchCtrl.text.trim().toLowerCase();
    final allMfrs = widget.controller.manufacturers.where((m) {
      if (filter.isEmpty) return true;
      return m.name.toLowerCase().contains(filter);
    }).toList();

    // Show linked manufacturers first for easy review
    allMfrs.sort((a, b) {
      final aLinked = _linkedMfrIds.contains(a.id) ? 0 : 1;
      final bLinked = _linkedMfrIds.contains(b.id) ? 0 : 1;
      if (aLinked != bLinked) return aLinked.compareTo(bLinked);
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.9,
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
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.existing == null ? 'Add Supplier' : 'Edit Supplier',
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                    ),
                  ),
                  if (widget.existing != null)
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: AppTheme.statusUnassignedFg,
                      ),
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Remove'),
                      onPressed: () async {
                        final confirm = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: const Text('Remove Supplier?'),
                            content: Text(
                              'Remove "${widget.existing!.name}" and unlink its companies?',
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, false),
                                child: const Text('Cancel'),
                              ),
                              ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppTheme.statusUnassignedFg,
                                ),
                                onPressed: () => Navigator.pop(ctx, true),
                                child: const Text('Remove'),
                              ),
                            ],
                          ),
                        );
                        if (confirm == true) {
                          await widget.controller.db.deleteSupplier(widget.existing!.id);
                          await widget.controller.refreshAll();
                          if (context.mounted) Navigator.pop(context, true);
                        }
                      },
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: [
                  TextField(
                    controller: _nameCtrl,
                    decoration: const InputDecoration(labelText: 'Supplier Name *'),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _phoneCtrl,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                            labelText: 'Phone (for call list)',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Row(
                        children: [
                          const Text('Active', style: TextStyle(fontWeight: FontWeight.w700)),
                          Switch(
                            value: _active,
                            onChanged: (v) => setState(() => _active = v),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _notesCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Notes (e.g. call timing / delivery day)',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Linked Companies (${_linkedMfrIds.length})',
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Expanded(
                        child: TextField(
                          controller: _mfrSearchCtrl,
                          decoration: const InputDecoration(
                            isDense: true,
                            hintText: 'Filter companies...',
                            prefixIcon: Icon(Icons.search, size: 20),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _newMfrCtrl,
                          decoration: const InputDecoration(
                            isDense: true,
                            hintText: 'Add new company name...',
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
                            _linkedMfrIds.add(m.id);
                            _newMfrCtrl.clear();
                          });
                        },
                        child: const Text('Add'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : ListView.builder(
                      itemCount: allMfrs.length,
                      itemBuilder: (context, index) {
                        final m = allMfrs[index];
                        final checked = _linkedMfrIds.contains(m.id);
                        return CheckboxListTile(
                          dense: true,
                          value: checked,
                          title: Text(
                            m.name,
                            style: TextStyle(
                              fontWeight: checked ? FontWeight.w800 : FontWeight.w500,
                              color: AppTheme.ink,
                            ),
                          ),
                          onChanged: (v) {
                            setState(() {
                              if (v == true) {
                                _linkedMfrIds.add(m.id);
                              } else {
                                _linkedMfrIds.remove(m.id);
                              }
                            });
                          },
                        );
                      },
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  icon: const Icon(Icons.save),
                  label: const Text('Save Supplier'),
                  onPressed: () async {
                    final name = _nameCtrl.text.trim();
                    if (name.isEmpty) return;
                    int supId;
                    if (widget.existing == null) {
                      supId = await widget.controller.db.addSupplier(
                        name: name,
                        phone: _phoneCtrl.text.trim(),
                        notes: _notesCtrl.text.trim(),
                      );
                    } else {
                      supId = widget.existing!.id;
                      await widget.controller.db.updateSupplier(
                        id: supId,
                        name: name,
                        phone: _phoneCtrl.text.trim(),
                        notes: _notesCtrl.text.trim(),
                        active: _active,
                      );
                    }
                    await widget.controller.db.setSupplierManufacturers(
                      supId,
                      _linkedMfrIds,
                    );
                    await widget.controller.refreshAll();
                    if (context.mounted) Navigator.pop(context, true);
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

/// Modal dialog to edit a manufacturer's permanent 1st / 2nd / 3rd settlement
/// priority order, plus manage shorthand aliases.
class ManufacturerPriorityDialog extends StatefulWidget {
  const ManufacturerPriorityDialog({
    super.key,
    required this.controller,
    required this.manufacturer,
    this.initialScopeTodayOnly = false,
  });

  final AppController controller;
  final Manufacturer manufacturer;
  final bool initialScopeTodayOnly;

  @override
  State<ManufacturerPriorityDialog> createState() =>
      _ManufacturerPriorityDialogState();
}

class _ManufacturerPriorityDialogState extends State<ManufacturerPriorityDialog> {
  final _aliasCtrl = TextEditingController();
  bool _todayOnly = false;
  int? _rank1;
  int? _rank2;
  int? _rank3;
  List<String> _aliases = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _todayOnly = widget.initialScopeTodayOnly;
    _load();
  }

  Future<void> _load() async {
    final chain = await widget.controller.db
        .getPriorityChainForManufacturer(widget.manufacturer.id);
    final aliases = await widget.controller.db
        .getAliasesForManufacturer(widget.manufacturer.id);
    if (!mounted) return;
    setState(() {
      _rank1 = chain.isNotEmpty ? chain[0].supplier.id : null;
      _rank2 = chain.length > 1 ? chain[1].supplier.id : null;
      _rank3 = chain.length > 2 ? chain[2].supplier.id : null;
      _aliases = aliases;
      _loading = false;
    });
  }

  @override
  void dispose() {
    _aliasCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final suppliers = widget.controller.suppliers.where((s) => s.active).toList();
    return AlertDialog(
      title: Text(
        widget.manufacturer.name,
        style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
      ),
      content: _loading
          ? const SizedBox(
              height: 120,
              child: Center(child: CircularProgressIndicator()),
            )
          : SizedBox(
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(
                          value: false,
                          label: Text('Permanent'),
                          icon: Icon(Icons.lock_outline),
                        ),
                        ButtonSegment(
                          value: true,
                          label: Text('Today Only'),
                          icon: Icon(Icons.today),
                        ),
                      ],
                      selected: {_todayOnly},
                      onSelectionChanged: (s) => setState(() => _todayOnly = s.first),
                    ),
                    const SizedBox(height: 14),
                    _buildDropdown('1st Priority Supplier', _rank1, suppliers, (v) {
                      setState(() => _rank1 = v);
                    }),
                    if (!_todayOnly) ...[
                      const SizedBox(height: 10),
                      _buildDropdown('2nd Priority Supplier', _rank2, suppliers, (v) {
                        setState(() => _rank2 = v);
                      }, allowNone: true),
                      const SizedBox(height: 10),
                      _buildDropdown('3rd Priority Supplier', _rank3, suppliers, (v) {
                        setState(() => _rank3 = v);
                      }, allowNone: true),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.swap_vert),
                        label: const Text('Swap 1st ↔ 2nd'),
                        onPressed: (_rank1 != null && _rank2 != null)
                            ? () {
                                setState(() {
                                  final tmp = _rank1;
                                  _rank1 = _rank2;
                                  _rank2 = tmp;
                                });
                              }
                            : null,
                      ),
                    ],
                    if (!_todayOnly) ...[
                      const Divider(height: 24),
                      const Text(
                        'Shorthand Aliases',
                        style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final a in _aliases.take(12))
                            Chip(
                              label: Text(a, style: const TextStyle(fontSize: 12)),
                              visualDensity: VisualDensity.compact,
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _aliasCtrl,
                              decoration: const InputDecoration(
                                isDense: true,
                                hintText: 'Add alias (e.g. "sun lab")',
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton(
                            onPressed: () async {
                              final txt = _aliasCtrl.text.trim();
                              if (txt.isEmpty) return;
                              await widget.controller.db.addManufacturerAlias(
                                txt,
                                widget.manufacturer.id,
                              );
                              _aliasCtrl.clear();
                              await _load();
                            },
                            child: const Text('Add'),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: () async {
            if (_todayOnly) {
              await widget.controller.setTodayOnlyOverride(
                widget.manufacturer.id,
                _rank1,
              );
            } else {
              final ids = [
                ?_rank1,
                ?_rank2,
                ?_rank3,
              ];
              await widget.controller.setPermanentSettlementOrder(
                widget.manufacturer.id,
                ids,
              );
            }
            if (context.mounted) Navigator.pop(context, true);
          },
          child: Text(_todayOnly ? 'Apply Today' : 'Save Rule'),
        ),
      ],
    );
  }

  Widget _buildDropdown(
    String label,
    int? value,
    List<Supplier> suppliers,
    ValueChanged<int?> onChanged, {
    bool allowNone = false,
  }) {
    final safeValue =
        suppliers.any((s) => s.id == value) ? value : (allowNone ? null : null);
    return DropdownButtonFormField<int?>(
      initialValue: safeValue,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        if (allowNone)
          const DropdownMenuItem<int?>(
            value: null,
            child: Text('— None —'),
          ),
        for (final s in suppliers)
          DropdownMenuItem<int?>(
            value: s.id,
            child: Text(s.name, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: onChanged,
    );
  }
}
