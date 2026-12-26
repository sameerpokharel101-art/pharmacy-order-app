import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/assign_manufacturer_sheet.dart';
import '../widgets/medicine_search_sheet.dart';

class ScanReviewScreen extends StatefulWidget {
  const ScanReviewScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<ScanReviewScreen> createState() => _ScanReviewScreenState();
}

class _ScanReviewScreenState extends State<ScanReviewScreen> {
  String _filter = 'all'; // 'all' | 'unassigned' | 'ambiguous' | 'matched'
  bool _analyzing = false;

  Future<void> _runVisionAi() async {
    final c = widget.controller;
    final photoPath = c.activeReviewPhotoPath;
    if (photoPath == null || !File(photoPath).existsSync()) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Capture or upload an order photo first.')),
      );
      return;
    }

    setState(() => _analyzing = true);
    try {
      final lines = await c.vision.analyzeImage(
        imagePath: photoPath,
        config: c.visionConfig,
      );
      final count = await c.ingestScannedLines(lines);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Extracted & matched $count lines against DDA!')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e')),
      );
    } finally {
      if (mounted) setState(() => _analyzing = false);
    }
  }

  Future<void> _pasteJsonDialog() async {
    final ctrl = TextEditingController();
    final result = await showDialog<List<ScannedLineInput>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Paste Vision AI JSON'),
        content: SizedBox(
          width: double.maxFinite,
          child: TextField(
            controller: ctrl,
            maxLines: 8,
            decoration: const InputDecoration(
              hintText:
                  '[{"raw_text":"Pantop 40 - 5","medicine_name":"Pantop","strength":"40mg","qty":"5 strip","suggested_manufacturer":""}]',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              try {
                final parsed = widget.controller.vision.parseStrictJson(ctrl.text);
                Navigator.pop(ctx, parsed);
              } catch (e) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  SnackBar(content: Text('Invalid JSON: $e')),
                );
              }
            },
            child: const Text('Match Against DDA'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (result != null && result.isNotEmpty) {
      final count = await widget.controller.ingestScannedLines(result);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Matched $count items from JSON.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final items = c.reviewItems;
    final unassigned = items.where((i) => i.isUnassigned).toList();
    final ambiguous = items.where((i) => !i.isUnassigned && i.matchStatus == 'ambiguous').toList();
    final matched = items.where((i) => !i.isUnassigned && i.matchStatus == 'matched').toList();

    List<OrderItem> filtered;
    switch (_filter) {
      case 'unassigned':
        filtered = unassigned;
        break;
      case 'ambiguous':
        filtered = ambiguous;
        break;
      case 'matched':
        filtered = matched;
        break;
      default:
        // Always keep Unassigned queue pinned at the top!
        filtered = [...unassigned, ...ambiguous, ...matched];
    }

    final photoPath = c.activeReviewPhotoPath;
    final hasPhoto = photoPath != null && File(photoPath).existsSync();

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // Vision AI Analyzer Slot Card
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (hasPhoto)
                            ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: Image.file(
                                File(photoPath),
                                width: 72,
                                height: 72,
                                fit: BoxFit.cover,
                              ),
                            )
                          else
                            Container(
                              width: 72,
                              height: 72,
                              decoration: BoxDecoration(
                                color: AppTheme.canvas,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: AppTheme.border),
                              ),
                              child: const Icon(
                                Icons.document_scanner_outlined,
                                size: 32,
                                color: AppTheme.inkMuted,
                              ),
                            ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  c.activeReviewOrderId != null
                                      ? 'Order #${c.activeReviewOrderId}'
                                      : 'All Today’s Items',
                                  style: const TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  c.visionConfig.isConfigured
                                      ? 'Vision AI ready (${c.visionConfig.provider})'
                                      : 'Vision API key not set — add in Settings or paste JSON / test sample.',
                                  style: const TextStyle(fontSize: 13.5, color: AppTheme.inkMuted),
                                ),
                              ],
                            ),
                          ),
                          if (c.activeReviewOrderId != null)
                            TextButton(
                              onPressed: c.showAllTodayInReview,
                              child: const Text('All'),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (_analyzing)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 8),
                          child: LinearProgressIndicator(),
                        )
                      else
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            ElevatedButton.icon(
                              icon: const Icon(Icons.auto_awesome, size: 19),
                              label: const Text('Analyze Photo'),
                              onPressed: _runVisionAi,
                            ),
                            OutlinedButton.icon(
                              icon: const Icon(Icons.data_object, size: 19),
                              label: const Text('Paste JSON'),
                              onPressed: _pasteJsonDialog,
                            ),
                            OutlinedButton.icon(
                              icon: const Icon(Icons.science_outlined, size: 19),
                              label: const Text('Sample'),
                              onPressed: () async {
                                await c.ingestScannedLines(c.vision.sampleCopyLines());
                              },
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Status Filter Chips
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _FilterChipBtn(
                      label: 'All (${items.length})',
                      selected: _filter == 'all',
                      onTap: () => setState(() => _filter = 'all'),
                    ),
                    const SizedBox(width: 8),
                    _FilterChipBtn(
                      label: 'Unassigned (${unassigned.length})',
                      selected: _filter == 'unassigned',
                      fg: AppTheme.statusUnassignedFg,
                      bg: AppTheme.statusUnassignedBg,
                      onTap: () => setState(() => _filter = 'unassigned'),
                    ),
                    const SizedBox(width: 8),
                    _FilterChipBtn(
                      label: 'Check (${ambiguous.length})',
                      selected: _filter == 'ambiguous',
                      fg: AppTheme.statusAmbiguousFg,
                      bg: AppTheme.statusAmbiguousBg,
                      onTap: () => setState(() => _filter = 'ambiguous'),
                    ),
                    const SizedBox(width: 8),
                    _FilterChipBtn(
                      label: 'Matched (${matched.length})',
                      selected: _filter == 'matched',
                      fg: AppTheme.statusMatchedFg,
                      bg: AppTheme.statusMatchedBg,
                      onTap: () => setState(() => _filter = 'matched'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Pinned Unassigned Alert Banner
              if (unassigned.isNotEmpty && _filter != 'matched')
                Container(
                  padding: const EdgeInsets.all(12),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: AppTheme.statusUnassignedBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppTheme.statusUnassignedFg.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.priority_high_rounded,
                        color: AppTheme.statusUnassignedFg,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Unassigned Queue: ${unassigned.length} item(s) need a manufacturer. Confirm once to save permanently.',
                          style: const TextStyle(
                            color: AppTheme.statusUnassignedFg,
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

              if (filtered.isEmpty)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        const Icon(Icons.inbox_outlined, size: 44, color: AppTheme.inkMuted),
                        const SizedBox(height: 8),
                        const Text(
                          'No items in this view yet.',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.add),
                          label: const Text('Manual Quick-Add'),
                          onPressed: () {
                            showModalBottomSheet(
                              context: context,
                              isScrollControlled: true,
                              backgroundColor: AppTheme.surface,
                              shape: const RoundedRectangleBorder(
                                borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
                              ),
                              builder: (_) => MedicineSearchSheet(controller: c),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                )
              else
                for (final item in filtered) _buildItemCard(context, item),
            ],
          ),
        ),
        if (items.isNotEmpty)
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            decoration: const BoxDecoration(
              color: AppTheme.surface,
              border: Border(top: BorderSide(color: AppTheme.border)),
            ),
            child: SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                icon: const Icon(Icons.business_rounded),
                label: const Text('Continue to Manufacturer Grouping'),
                onPressed: () => c.setTab(2),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildItemCard(BuildContext context, OrderItem item) {
    final c = widget.controller;
    final Color badgeBg;
    final Color badgeFg;
    final String badgeText;

    if (item.isUnassigned) {
      badgeBg = AppTheme.statusUnassignedBg;
      badgeFg = AppTheme.statusUnassignedFg;
      badgeText = 'UNASSIGNED';
    } else if (item.matchStatus == 'ambiguous') {
      badgeBg = AppTheme.statusAmbiguousBg;
      badgeFg = AppTheme.statusAmbiguousFg;
      badgeText = 'CHECK MATCH';
    } else {
      badgeBg = AppTheme.statusMatchedBg;
      badgeFg = AppTheme.statusMatchedFg;
      badgeText = 'MATCHED';
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () {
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
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: badgeBg,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        badgeText,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: badgeFg,
                        ),
                      ),
                    ),
                    const Spacer(),
                    if (item.qty.isNotEmpty)
                      Text(
                        'Qty: ${item.qty}',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.ink,
                        ),
                      ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.delete_outline, color: AppTheme.inkMuted),
                      onPressed: () => c.deleteItem(item.id),
                    ),
                  ],
                ),
                Text(
                  [item.medicineName, item.strength].where((e) => e.isNotEmpty).join(' '),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  item.manufacturerName ?? 'Tap to assign manufacturer (Save-on-Confirm)',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: item.manufacturerName != null
                        ? AppTheme.primary
                        : AppTheme.statusUnassignedFg,
                  ),
                ),
                if (item.activeSupplierName != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      '→ 1st Supplier: ${item.activeSupplierName}',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.inkMuted,
                      ),
                    ),
                  ),
                if (item.rawText.isNotEmpty && item.rawText != item.medicineName)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Copy: ${item.rawText}',
                      style: const TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FilterChipBtn extends StatelessWidget {
  const _FilterChipBtn({
    required this.label,
    required this.selected,
    required this.onTap,
    this.bg,
    this.fg,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color? bg;
  final Color? fg;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontWeight: FontWeight.w800,
          color: selected ? Colors.white : (fg ?? AppTheme.ink),
        ),
      ),
      selected: selected,
      selectedColor: fg ?? AppTheme.primary,
      backgroundColor: bg ?? AppTheme.surface,
      onSelected: (_) => onTap(),
    );
  }
}
