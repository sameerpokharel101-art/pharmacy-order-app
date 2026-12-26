import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/assign_manufacturer_sheet.dart';
import '../widgets/supplier_manager_sheet.dart';

/// Groups today's order items by Manufacturer with manual 1st / 2nd / 3rd
/// supplier controls, Permanent vs Today-Only scope toggle, and Reset button.
class ManufacturerGroupScreen extends StatefulWidget {
  const ManufacturerGroupScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<ManufacturerGroupScreen> createState() => _ManufacturerGroupScreenState();
}

class _ManufacturerGroupScreenState extends State<ManufacturerGroupScreen> {
  bool _scopeTodayOnly = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final items = c.todayItems;

    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.business_outlined, size: 52, color: AppTheme.inkMuted),
              const SizedBox(height: 12),
              const Text(
                'No medicines queued today.',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              const Text(
                'Scan a copy or add medicines from Home to group them by Manufacturer.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                icon: const Icon(Icons.camera_alt_rounded),
                label: const Text('Go to Home / Scan'),
                onPressed: () => c.setTab(0),
              ),
            ],
          ),
        ),
      );
    }

    final unassigned = items.where((i) => i.isUnassigned).toList();
    final byMfrId = <int, List<OrderItem>>{};
    for (final item in items.where((i) => !i.isUnassigned)) {
      byMfrId.putIfAbsent(item.manufacturerId!, () => []).add(item);
    }
    final sortedMfrIds = byMfrId.keys.toList()
      ..sort((a, b) {
        final nameA = byMfrId[a]!.first.manufacturerName ?? '';
        final nameB = byMfrId[b]!.first.manufacturerName ?? '';
        return nameA.toLowerCase().compareTo(nameB.toLowerCase());
      });

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Scope Toggle + Reset to Saved Default
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Priority Change Scope',
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(
                        value: false,
                        icon: Icon(Icons.lock_outline),
                        label: Text('Permanent Rule'),
                      ),
                      ButtonSegment(
                        value: true,
                        icon: Icon(Icons.today),
                        label: Text('Today Only'),
                      ),
                    ],
                    selected: {_scopeTodayOnly},
                    onSelectionChanged: (s) => setState(() => _scopeTodayOnly = s.first),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _scopeTodayOnly
                      ? 'Changes below apply only to today’s copy without altering saved settlement rules.'
                      : 'Changes below update your permanent 1st / 2nd / 3rd settlement rule for each company.',
                  style: const TextStyle(fontSize: 13.5, color: AppTheme.inkMuted),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    OutlinedButton.icon(
                      icon: const Icon(Icons.restart_alt),
                      label: const Text('Reset to Saved Default'),
                      onPressed: () async {
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: const Text('Reset Priority Rules?'),
                            content: const Text(
                              'Clears today-only overrides and restores initial settlement rules (Global #1: Shrijana, Pharmonics → Sarang, Intas → Babina/Asia, Sun → Babina/Himshree).',
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, false),
                                child: const Text('Cancel'),
                              ),
                              ElevatedButton(
                                onPressed: () => Navigator.pop(ctx, true),
                                child: const Text('Reset'),
                              ),
                            ],
                          ),
                        );
                        if (ok == true) {
                          await c.resetPrioritiesToDefault();
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Priority rules reset to saved default.'),
                              ),
                            );
                          }
                        }
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),

        // Unassigned block first
        if (unassigned.isNotEmpty) ...[
          Container(
            padding: const EdgeInsets.all(14),
            margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(
              color: AppTheme.statusUnassignedBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTheme.statusUnassignedFg.withValues(alpha: 0.4)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'UNASSIGNED (${unassigned.length})',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.statusUnassignedFg,
                  ),
                ),
                const SizedBox(height: 6),
                for (final item in unassigned)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '${item.medicineName} ${item.strength}'.trim(),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    trailing: TextButton(
                      onPressed: () {
                        showModalBottomSheet(
                          context: context,
                          isScrollControlled: true,
                          backgroundColor: AppTheme.surface,
                          shape: const RoundedRectangleBorder(
                            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
                          ),
                          builder: (_) => AssignManufacturerSheet(controller: c, item: item),
                        );
                      },
                      child: const Text('Assign'),
                    ),
                  ),
              ],
            ),
          ),
        ],

        // Grouped Manufacturer Cards
        for (final mId in sortedMfrIds)
          _buildManufacturerCard(context, mId, byMfrId[mId]!),

        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            icon: const Icon(Icons.call_rounded),
            label: const Text('Open Supplier Call Lists'),
            onPressed: () => c.setTab(3),
          ),
        ),
        const SizedBox(height: 20),
      ],
    );
  }

  Widget _buildManufacturerCard(
    BuildContext context,
    int mId,
    List<OrderItem> groupItems,
  ) {
    final c = widget.controller;
    final mName = groupItems.first.manufacturerName ?? 'Unknown';
    final chain = c.priorityChains[mId] ?? [];
    final activeSuppliers = c.suppliers.where((s) => s.active).toList();
    final hasOverride = groupItems.any((i) => i.hasTodayOverride);

    final rank1 = chain.isNotEmpty ? chain[0].supplier.id : null;
    final rank2 = chain.length > 1 ? chain[1].supplier.id : null;
    final rank3 = chain.length > 2 ? chain[2].supplier.id : null;
    final tierLabel = chain.isNotEmpty ? chain[0].tierLabel : 'No Supplier';

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          mName,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.primary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Wrap(
                          spacing: 6,
                          children: [
                            Text(
                              '${groupItems.length} medicine(s)',
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.inkMuted,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                              decoration: BoxDecoration(
                                color: hasOverride
                                    ? AppTheme.statusAmbiguousBg
                                    : AppTheme.primaryContainer,
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(
                                hasOverride ? 'TODAY ONLY' : tierLabel.toUpperCase(),
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: hasOverride
                                      ? AppTheme.statusAmbiguousFg
                                      : AppTheme.primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Edit rules & aliases',
                    icon: const Icon(Icons.tune_rounded, color: AppTheme.primary),
                    onPressed: () {
                      final mObj = c.manufacturers.firstWhere(
                        (m) => m.id == mId,
                        orElse: () => Manufacturer(
                          id: mId,
                          name: mName,
                          canonicalKey: mName.toLowerCase(),
                        ),
                      );
                      showDialog(
                        context: context,
                        builder: (_) => ManufacturerPriorityDialog(
                          controller: c,
                          manufacturer: mObj,
                          initialScopeTodayOnly: _scopeTodayOnly,
                        ),
                      );
                    },
                  ),
                ],
              ),
              const Divider(height: 18),

              // Medicine list inside company
              for (final item in groupItems)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    children: [
                      const Icon(Icons.circle, size: 7, color: AppTheme.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          [item.medicineName, item.strength]
                              .where((e) => e.isNotEmpty)
                              .join(' '),
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.ink,
                          ),
                        ),
                      ),
                      if (item.qty.isNotEmpty)
                        Text(
                          item.qty,
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.inkMuted,
                          ),
                        ),
                    ],
                  ),
                ),

              const SizedBox(height: 10),
              // Quick manual 1st / 2nd / 3rd reassignment dropdowns
              _SupplierRankDropdown(
                label: _scopeTodayOnly ? 'Today’s Supplier (Override)' : '1st Priority Supplier',
                value: rank1,
                suppliers: activeSuppliers,
                onChanged: (newId) async {
                  if (newId == null) return;
                  if (_scopeTodayOnly) {
                    await c.setTodayOnlyOverride(mId, newId);
                  } else {
                    final nextOrder = [
                      newId,
                      if (rank2 != null && rank2 != newId) rank2,
                      if (rank3 != null && rank3 != newId) rank3,
                      if (rank1 != null && rank1 != newId) rank1,
                    ];
                    await c.setPermanentSettlementOrder(mId, nextOrder);
                  }
                },
              ),
              if (!_scopeTodayOnly) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _SupplierRankDropdown(
                        label: '2nd Priority',
                        value: rank2,
                        suppliers: activeSuppliers,
                        allowNone: true,
                        onChanged: (newId) async {
                          final ids = [
                            ?rank1,
                            if (newId != null && newId != rank1) newId,
                            if (rank3 != null && rank3 != rank1 && rank3 != newId) rank3,
                          ];
                          await c.setPermanentSettlementOrder(mId, ids);
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _SupplierRankDropdown(
                        label: '3rd Priority',
                        value: rank3,
                        suppliers: activeSuppliers,
                        allowNone: true,
                        onChanged: (newId) async {
                          final ids = [
                            ?rank1,
                            if (rank2 != null && rank2 != rank1) rank2,
                            if (newId != null && newId != rank1 && newId != rank2) newId,
                          ];
                          await c.setPermanentSettlementOrder(mId, ids);
                        },
                      ),
                    ),
                  ],
                ),
                if (rank1 != null && rank2 != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: TextButton.icon(
                      icon: const Icon(Icons.swap_vert, size: 19),
                      label: const Text('Tap to Swap 1st ↔ 2nd'),
                      onPressed: () async {
                        final ids = [
                          rank2,
                          rank1,
                          if (rank3 != null && rank3 != rank1 && rank3 != rank2) rank3,
                        ];
                        await c.setPermanentSettlementOrder(mId, ids);
                      },
                    ),
                  ),
              ] else if (hasOverride) ...[
                TextButton.icon(
                  icon: const Icon(Icons.undo, size: 18),
                  label: const Text('Clear Today Override'),
                  onPressed: () => c.setTodayOnlyOverride(mId, null),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SupplierRankDropdown extends StatelessWidget {
  const _SupplierRankDropdown({
    required this.label,
    required this.value,
    required this.suppliers,
    required this.onChanged,
    this.allowNone = false,
  });

  final String label;
  final int? value;
  final List<Supplier> suppliers;
  final ValueChanged<int?> onChanged;
  final bool allowNone;

  @override
  Widget build(BuildContext context) {
    final safeVal = suppliers.any((s) => s.id == value) ? value : null;
    return DropdownButtonFormField<int?>(
      initialValue: safeVal,
      isExpanded: true,
      decoration: InputDecoration(
        isDense: true,
        labelText: label,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      ),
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
