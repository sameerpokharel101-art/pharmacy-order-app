import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../services/export_service.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';

/// Supplier-wise Call Lists screen.
/// Priority 1 tabs first; each row has "Ordered" and "Not Available -> Move to Next Priority"
/// (cascading 1st -> 2nd -> 3rd), plus Copy List / Share / Print-friendly output.
class CallListScreen extends StatelessWidget {
  const CallListScreen({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final items = c.todayItems.where((i) => !i.isUnassigned).toList();

    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.phone_in_talk_outlined, size: 52, color: AppTheme.inkMuted),
              const SizedBox(height: 12),
              const Text(
                'No supplier call lists yet.',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              const Text(
                'Assign manufacturers to today’s medicines and they will automatically appear under their Priority 1 supplier tab.',
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    final bySupplier = <int, List<OrderItem>>{};
    final exhausted = <OrderItem>[];

    for (final item in items) {
      if (item.activeSupplierId == null) {
        exhausted.add(item);
      } else {
        bySupplier.putIfAbsent(item.activeSupplierId!, () => []).add(item);
      }
    }

    // Order tabs: Priority 1 suppliers first, then by pending count descending, then name.
    final supplierIds = bySupplier.keys.toList()
      ..sort((a, b) {
        final aList = bySupplier[a]!;
        final bList = bySupplier[b]!;
        final aHasP1 = aList.any((i) => i.currentPriorityRank == 1) ? 0 : 1;
        final bHasP1 = bList.any((i) => i.currentPriorityRank == 1) ? 0 : 1;
        if (aHasP1 != bHasP1) return aHasP1.compareTo(bHasP1);
        final aPending = aList.where((i) => i.status == 'pending').length;
        final bPending = bList.where((i) => i.status == 'pending').length;
        if (aPending != bPending) return bPending.compareTo(aPending);
        final nameA = aList.first.activeSupplierName ?? '';
        final nameB = bList.first.activeSupplierName ?? '';
        return nameA.toLowerCase().compareTo(nameB.toLowerCase());
      });

    final totalTabs = supplierIds.length + (exhausted.isNotEmpty ? 1 : 0);

    return DefaultTabController(
      key: ValueKey('call-tabs-${supplierIds.join("-")}-${exhausted.length}'),
      length: totalTabs,
      child: Column(
        children: [
          Material(
            color: AppTheme.surface,
            child: TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              labelColor: AppTheme.primary,
              unselectedLabelColor: AppTheme.inkMuted,
              indicatorColor: AppTheme.primary,
              indicatorWeight: 3.5,
              labelStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              tabs: [
                for (final sId in supplierIds)
                  Tab(
                    child: _buildTabLabel(
                      bySupplier[sId]!.first.activeSupplierName ?? 'Supplier',
                      bySupplier[sId]!.where((i) => i.status == 'pending').length,
                      bySupplier[sId]!.any((i) => i.currentPriorityRank == 1),
                    ),
                  ),
                if (exhausted.isNotEmpty)
                  Tab(
                    child: _buildTabLabel(
                      'Exhausted / N/A',
                      exhausted.length,
                      false,
                      isAlert: true,
                    ),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: TabBarView(
              children: [
                for (final sId in supplierIds)
                  _buildSupplierPane(
                    context,
                    sId,
                    bySupplier[sId]!,
                  ),
                if (exhausted.isNotEmpty) _buildExhaustedPane(context, exhausted),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabLabel(
    String name,
    int pendingCount,
    bool isP1, {
    bool isAlert = false,
  }) {
    final shortName = name.length > 20 ? '${name.substring(0, 19)}…' : name;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (isP1) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(
              color: AppTheme.primaryContainer,
              borderRadius: BorderRadius.circular(4),
            ),
            child: const Text(
              'P1',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w900,
                color: AppTheme.primary,
              ),
            ),
          ),
          const SizedBox(width: 5),
        ],
        Text(shortName),
        const SizedBox(width: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
          decoration: BoxDecoration(
            color: isAlert
                ? AppTheme.statusUnassignedBg
                : (pendingCount > 0 ? AppTheme.primary : AppTheme.statusMatchedBg),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            '$pendingCount',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: isAlert
                  ? AppTheme.statusUnassignedFg
                  : (pendingCount > 0 ? Colors.white : AppTheme.statusMatchedFg),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSupplierPane(
    BuildContext context,
    int supplierId,
    List<OrderItem> supItems,
  ) {
    final c = controller;
    final sup = c.suppliers.where((s) => s.id == supplierId).firstOrNull;
    final supName = sup?.name ?? supItems.first.activeSupplierName ?? 'Supplier';
    final supPhone = sup?.phone ?? '';

    final formattedText = ExportService.formatSupplierCallListText(
      supplierName: supName,
      supplierPhone: supPhone,
      orderDate: c.activeDate,
      items: supItems,
    );

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Supplier Header & Export Buttons
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  supName,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.ink,
                  ),
                ),
                if (supPhone.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      'Phone: $supPhone',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.primary,
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.copy_rounded, size: 18),
                        label: const Text('Copy'),
                        onPressed: () async {
                          await ExportService.copyToClipboard(formattedText);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('Copied $supName call list!')),
                            );
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.share_rounded, size: 18),
                        label: const Text('Share'),
                        onPressed: () => ExportService.shareCallList(
                          supplierName: supName,
                          text: formattedText,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton.icon(
                        icon: const Icon(Icons.print_rounded, size: 18),
                        label: const Text('Print'),
                        onPressed: () => ExportService.printCallList(
                          supplierName: supName,
                          supplierPhone: supPhone,
                          orderDate: c.activeDate,
                          items: supItems,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),

        for (final item in supItems) _buildCallRow(context, item),
      ],
    );
  }

  Widget _buildCallRow(BuildContext context, OrderItem item) {
    final c = controller;
    final isOrdered = item.status == 'ordered';
    final chain = item.manufacturerId != null
        ? (c.priorityChains[item.manufacturerId!] ?? [])
        : const <SupplierPriorityChoice>[];
    final currentIdx = chain.indexWhere((ch) => ch.supplier.id == item.activeSupplierId);
    final nextSupplier =
        (currentIdx >= 0 && currentIdx + 1 < chain.length) ? chain[currentIdx + 1].supplier : null;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        color: isOrdered ? AppTheme.statusOrderedBg : AppTheme.surface,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          [item.medicineName, item.strength]
                              .where((e) => e.isNotEmpty)
                              .join(' '),
                          style: TextStyle(
                            fontSize: 18.5,
                            fontWeight: FontWeight.w800,
                            color: isOrdered ? AppTheme.statusOrderedFg : AppTheme.ink,
                            decoration: isOrdered ? TextDecoration.lineThrough : null,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          item.manufacturerName ?? '',
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (item.qty.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: AppTheme.canvas,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: AppTheme.border),
                          ),
                          child: Text(
                            item.qty,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      const SizedBox(height: 4),
                      Text(
                        'P${item.currentPriorityRank}${item.hasTodayOverride ? ' • Today' : ''}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.inkMuted,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor:
                            isOrdered ? AppTheme.statusOrderedFg : AppTheme.primaryLight,
                        minimumSize: const Size(0, 46),
                      ),
                      icon: Icon(
                        isOrdered ? Icons.check_circle : Icons.check_circle_outline,
                        size: 20,
                      ),
                      label: Text(isOrdered ? 'Ordered' : 'Mark Ordered'),
                      onPressed: () => c.toggleOrdered(item),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.statusUnassignedFg,
                        side: const BorderSide(
                          color: AppTheme.statusUnassignedFg,
                          width: 1.4,
                        ),
                        minimumSize: const Size(0, 46),
                      ),
                      icon: const Icon(Icons.arrow_forward_rounded, size: 19),
                      label: Text(
                        nextSupplier != null ? 'N/A → Next' : 'N/A (Last)',
                        overflow: TextOverflow.ellipsis,
                      ),
                      onPressed: () async {
                        final prevSupId = item.activeSupplierId;
                        final prevRank = item.currentPriorityRank;
                        final prevStatus = item.status;
                        final movedTo = await c.moveNotAvailableToNext(item);
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              movedTo != null
                                  ? 'Moved ${item.medicineName} → ${movedTo.name}'
                                  : '${item.medicineName}: no more priority suppliers.',
                            ),
                            action: SnackBarAction(
                              label: 'UNDO',
                              textColor: const Color(0xFF99F6E4),
                              onPressed: () => c.undoRouting(
                                itemId: item.id,
                                activeSupplierId: prevSupId,
                                priorityRank: prevRank,
                                status: prevStatus,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildExhaustedPane(BuildContext context, List<OrderItem> exhausted) {
    final c = controller;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: AppTheme.statusUnassignedBg,
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Text(
            'These items were marked Not Available at all linked priority suppliers. You can reassign them in By Company or tap Restore to restart from P1.',
            style: TextStyle(
              color: AppTheme.statusUnassignedFg,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        for (final item in exhausted)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Card(
              child: ListTile(
                title: Text(
                  '${item.medicineName} ${item.strength}'.trim(),
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
                subtitle: Text(
                  '${item.manufacturerName ?? 'Unknown'} • Qty: ${item.qty}',
                ),
                trailing: OutlinedButton(
                  onPressed: () async {
                    if (item.manufacturerId == null) return;
                    final chain = await c.db
                        .getPriorityChainForManufacturer(item.manufacturerId!);
                    if (chain.isEmpty) return;
                    await c.undoRouting(
                      itemId: item.id,
                      activeSupplierId: chain.first.supplier.id,
                      priorityRank: 1,
                      status: 'pending',
                    );
                  },
                  child: const Text('Restart P1'),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
