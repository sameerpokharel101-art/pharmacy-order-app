import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../state/app_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/medicine_search_sheet.dart';

class HomeScanScreen extends StatelessWidget {
  const HomeScanScreen({super.key, required this.controller});

  final AppController controller;

  Future<void> _pickImage(BuildContext context, ImageSource source) async {
    final picker = ImagePicker();
    final XFile? file = await picker.pickImage(
      source: source,
      imageQuality: 90,
      maxWidth: 2200,
    );
    if (file == null) return;
    await controller.startScanOrder(
      photoPath: file.path,
      label: source == ImageSource.camera ? 'Camera Scan' : 'Gallery Upload',
    );
  }

  Future<void> _openQuickAdd(BuildContext context) async {
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => MedicineSearchSheet(controller: controller),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // High-contrast today status banner
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppTheme.primary,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'TODAY • ${c.activeDate}',
                style: const TextStyle(
                  color: Color(0xFFCCFBF1),
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Medicine → Company → Supplier',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  _StatPill(
                    label: 'Total',
                    value: '${c.todayItems.length}',
                    bg: Colors.white.withValues(alpha: 0.16),
                    fg: Colors.white,
                  ),
                  const SizedBox(width: 8),
                  _StatPill(
                    label: 'Unassigned',
                    value: '${c.unassignedCount}',
                    bg: c.unassignedCount > 0
                        ? const Color(0xFFFEE2E2)
                        : Colors.white.withValues(alpha: 0.16),
                    fg: c.unassignedCount > 0
                        ? AppTheme.statusUnassignedFg
                        : Colors.white,
                  ),
                  const SizedBox(width: 8),
                  _StatPill(
                    label: 'Pending',
                    value: '${c.pendingCount}',
                    bg: Colors.white.withValues(alpha: 0.16),
                    fg: Colors.white,
                  ),
                  const SizedBox(width: 8),
                  _StatPill(
                    label: 'Ordered',
                    value: '${c.orderedCount}',
                    bg: const Color(0xFFDCFCE7),
                    fg: AppTheme.statusOrderedFg,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Primary Actions
        Row(
          children: [
            Expanded(
              child: _BigActionCard(
                icon: Icons.camera_alt_rounded,
                title: 'Capture Copy',
                subtitle: 'Take photo of order list',
                color: AppTheme.primary,
                onTap: () => _pickImage(context, ImageSource.camera),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _BigActionCard(
                icon: Icons.photo_library_rounded,
                title: 'Upload Photo',
                subtitle: 'Pick from gallery',
                color: const Color(0xFF1E3A8A),
                onTap: () => _pickImage(context, ImageSource.gallery),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.ink,
              minimumSize: const Size(0, 56),
            ),
            icon: const Icon(Icons.add_circle_outline, size: 24),
            label: const Text('Manual Quick-Add (Search DDA)'),
            onPressed: () => _openQuickAdd(context),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                icon: const Icon(Icons.science_outlined),
                label: const Text('Test Sample Copy'),
                onPressed: () async {
                  await c.ingestScannedLines(c.vision.sampleCopyLines());
                  c.setTab(1);
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                icon: const Icon(Icons.call_rounded),
                label: const Text('Open Call Lists'),
                onPressed: () => c.setTab(3),
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),

        // Database & Priority Summary
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                const Icon(Icons.verified_user_outlined, color: AppTheme.primary, size: 28),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${c.stats.medicines} medicines loaded offline',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        '${c.stats.suppliers} suppliers • Global #1: ${c.defaultSupplier?.name ?? 'Unset'}',
                        style: const TextStyle(fontSize: 14, color: AppTheme.inkMuted),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () => c.setTab(4),
                  child: const Text('Manage'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),

        // Recent Orders
        Row(
          children: [
            const Expanded(
              child: Text(
                'Recent Orders',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
            ),
            if (c.todayItems.isNotEmpty)
              TextButton(
                onPressed: () => c.setTab(2),
                child: const Text('By Company →'),
              ),
          ],
        ),
        const SizedBox(height: 6),
        if (c.recentOrders.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: const [
                  Icon(Icons.menu_book_outlined, size: 42, color: AppTheme.inkMuted),
                  SizedBox(height: 8),
                  Text(
                    'No order list scanned today yet.',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  SizedBox(height: 4),
                  Text(
                    'Capture your paper copy, upload a photo, or use Manual Quick-Add to start routing suppliers.',
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          )
        else
          for (final order in c.recentOrders.take(8))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: AppTheme.primaryContainer,
                    child: Icon(
                      order.sourceType == 'scan'
                          ? Icons.document_scanner_outlined
                          : Icons.edit_note_rounded,
                      color: AppTheme.primary,
                    ),
                  ),
                  title: Text(
                    order.title,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    '${order.orderDate} • ${order.sourceType.toUpperCase()}',
                    style: const TextStyle(fontSize: 13.5),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => c.openOrderForReview(order),
                ),
              ),
            ),
      ],
    );
  }
}

class _StatPill extends StatelessWidget {
  const _StatPill({
    required this.label,
    required this.value,
    required this.bg,
    required this.fg,
  });

  final String label;
  final String value;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                color: fg,
              ),
            ),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BigActionCard extends StatelessWidget {
  const _BigActionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: Colors.white, size: 28),
              ),
              const SizedBox(height: 14),
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                subtitle,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.88),
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
