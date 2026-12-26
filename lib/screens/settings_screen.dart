import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../services/csv_import_service.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/csv_import_dialog.dart';
import '../widgets/supplier_manager_sheet.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _csvService = CsvImportService();
  final _mfrFilterCtrl = TextEditingController();

  @override
  void dispose() {
    _mfrFilterCtrl.dispose();
    super.dispose();
  }

  Future<void> _importCsv() async {
    try {
      final preview = await _csvService.pickCsvFile();
      if (preview == null || !mounted) return;
      final summary = await showDialog<CsvImportSummary>(
        context: context,
        barrierDismissible: false,
        builder: (_) => CsvImportDialog(
          controller: widget.controller,
          preview: preview,
        ),
      );
      if (summary != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'CSV imported: ${summary.inserted} added, ${summary.updated} updated, ${summary.skipped} skipped.',
            ),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('CSV import failed: $e')),
      );
    }
  }

  Future<void> _editVisionConfig() async {
    final c = widget.controller;
    String provider = c.visionConfig.provider;
    final endpointCtrl = TextEditingController(text: c.visionConfig.endpoint);
    final modelCtrl = TextEditingController(text: c.visionConfig.model);
    final keyCtrl = TextEditingController(text: c.visionConfig.apiKey);

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Vision AI API Settings'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: provider,
                  decoration: const InputDecoration(labelText: 'Provider'),
                  items: const [
                    DropdownMenuItem(value: 'gemini', child: Text('Gemini Multimodal')),
                    DropdownMenuItem(
                      value: 'openai_compatible',
                      child: Text('OpenAI-Compatible / Proxy'),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) setLocal(() => provider = v);
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: modelCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Model',
                    hintText: 'gemini-2.5-flash or gpt-4o-mini',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: endpointCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Custom Endpoint (optional)',
                    hintText: 'Leave blank for default API URL',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: keyCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'API Key (stored locally)',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (saved == true) {
      await c.saveVisionConfig(
        VisionConfig(
          provider: provider,
          endpoint: endpointCtrl.text.trim(),
          model: modelCtrl.text.trim(),
          apiKey: keyCtrl.text.trim(),
        ),
      );
    }
    endpointCtrl.dispose();
    modelCtrl.dispose();
    keyCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final activeSuppliers = c.suppliers.where((s) => s.active).toList();
    final mfrFilter = _mfrFilterCtrl.text.trim().toLowerCase();
    final shownMfrs = c.manufacturers.where((m) {
      if (mfrFilter.isEmpty) return true;
      return m.name.toLowerCase().contains(mfrFilter);
    }).take(25).toList();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Database Stats & DDA CSV Importer
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'DDA Medicine Database',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                Text(
                  '${c.stats.medicines} medicines (${c.stats.userConfirmedMedicines} Save-on-Confirm)\n'
                  '${c.stats.manufacturers} manufacturers • ${c.stats.aliases} aliases • ${c.stats.suppliers} suppliers',
                  style: const TextStyle(fontSize: 14.5, color: AppTheme.inkMuted),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    icon: const Icon(Icons.upload_file_rounded),
                    label: const Text('Import / Replace DDA CSV'),
                    onPressed: _importCsv,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),

        // Global Default #1 Priority & Reset
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Global Priority & Defaults',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<int>(
                  initialValue: activeSuppliers.any((s) => s.id == c.defaultSupplierId)
                      ? c.defaultSupplierId
                      : null,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Overall Default #1 Supplier',
                  ),
                  items: [
                    for (final s in activeSuppliers)
                      DropdownMenuItem(value: s.id, child: Text(s.name)),
                  ],
                  onChanged: (id) {
                    if (id != null) c.setDefaultSupplier(id);
                  },
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.restart_alt),
                        label: const Text('Reset to Saved Default'),
                        onPressed: () async {
                          await c.resetPrioritiesToDefault();
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Restored Shrijana / Sarang / Babina priority rules.'),
                              ),
                            );
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),

        // Vision AI Slot Configuration
        Card(
          child: ListTile(
            contentPadding: const EdgeInsets.all(16),
            leading: const Icon(Icons.auto_awesome, color: AppTheme.primary, size: 30),
            title: const Text(
              'Vision AI Analyzer Slot',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
            subtitle: Text(
              c.visionConfig.isConfigured
                  ? '${c.visionConfig.provider} • ${c.visionConfig.model}'
                  : 'Tap to add your API key or custom proxy endpoint',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: _editVisionConfig,
          ),
        ),
        const SizedBox(height: 18),

        // Manufacturer Settlement Priority Rules
        const Text(
          'Manufacturer Settlement Rules',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _mfrFilterCtrl,
          decoration: const InputDecoration(
            hintText: 'Search company (e.g. Intas, Sun Pharma, Pharmonics)...',
            prefixIcon: Icon(Icons.search),
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 8),
        Card(
          child: Column(
            children: [
              for (var i = 0; i < shownMfrs.length; i++) ...[
                ListTile(
                  title: Text(
                    shownMfrs[i].name,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  trailing: const Icon(Icons.tune_rounded, color: AppTheme.primary),
                  onTap: () {
                    showDialog(
                      context: context,
                      builder: (_) => ManufacturerPriorityDialog(
                        controller: c,
                        manufacturer: shownMfrs[i],
                      ),
                    );
                  },
                ),
                if (i < shownMfrs.length - 1) const Divider(height: 1),
              ],
            ],
          ),
        ),
        const SizedBox(height: 18),

        // Suppliers Directory (Add / Edit / Remove)
        Row(
          children: [
            Expanded(
              child: Text(
                'Suppliers (${c.suppliers.length})',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
            ),
            ElevatedButton.icon(
              icon: const Icon(Icons.add, size: 19),
              label: const Text('Add Supplier'),
              onPressed: () {
                showModalBottomSheet(
                  context: context,
                  isScrollControlled: true,
                  backgroundColor: AppTheme.surface,
                  shape: const RoundedRectangleBorder(
                    borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
                  ),
                  builder: (_) => SupplierEditorSheet(controller: c),
                );
              },
            ),
          ],
        ),
        const SizedBox(height: 8),
        for (final s in c.suppliers)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Card(
              child: ListTile(
                title: Row(
                  children: [
                    Expanded(
                      child: Text(
                        s.name,
                        style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
                      ),
                    ),
                    if (s.id == c.defaultSupplierId)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppTheme.primaryContainer,
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: const Text(
                          'DEFAULT #1',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.primary,
                          ),
                        ),
                      ),
                  ],
                ),
                subtitle: Text(
                  '${s.manufacturerCount} linked companies${s.phone.isNotEmpty ? ' • ${s.phone}' : ''}${!s.active ? ' • INACTIVE' : ''}',
                  style: const TextStyle(fontSize: 13.5),
                ),
                trailing: const Icon(Icons.edit_outlined),
                onTap: () {
                  showModalBottomSheet(
                    context: context,
                    isScrollControlled: true,
                    backgroundColor: AppTheme.surface,
                    shape: const RoundedRectangleBorder(
                      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
                    ),
                    builder: (_) => SupplierEditorSheet(controller: c, existing: s),
                  );
                },
              ),
            ),
          ),
        const SizedBox(height: 24),
      ],
    );
  }
}
