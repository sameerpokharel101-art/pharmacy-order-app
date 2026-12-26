import 'package:material_ui/material_ui.dart';

import 'screens/call_list_screen.dart';
import 'screens/home_scan_screen.dart';
import 'screens/manufacturer_group_screen.dart';
import 'screens/scan_review_screen.dart';
import 'screens/settings_screen.dart';
import 'state/app_controller.dart';
import 'theme/app_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const PharmacyOrderApp());
}

class PharmacyOrderApp extends StatefulWidget {
  const PharmacyOrderApp({super.key});

  @override
  State<PharmacyOrderApp> createState() => _PharmacyOrderAppState();
}

class _PharmacyOrderAppState extends State<PharmacyOrderApp> {
  final AppController _controller = AppController();

  @override
  void initState() {
    super.initState();
    _controller.initialize();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Pharmacy Order Router',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      home: ListenableBuilder(
        listenable: _controller,
        builder: (context, _) {
          if (_controller.isInitializing) {
            return _InitSplashScreen(message: _controller.initMessage);
          }
          if (_controller.initError != null) {
            return Scaffold(
              body: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.error_outline,
                        size: 56,
                        color: AppTheme.statusUnassignedFg,
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Database Setup Failed',
                        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _controller.initError!,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      ElevatedButton(
                        onPressed: _controller.initialize,
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }
          return _AppShell(controller: _controller);
        },
      ),
    );
  }
}

class _InitSplashScreen extends StatelessWidget {
  const _InitSplashScreen({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.primary,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.local_pharmacy_rounded,
                size: 72,
                color: Colors.white,
              ),
              const SizedBox(height: 18),
              const Text(
                'Pharmacy Order Router',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 22),
              const CircularProgressIndicator(color: Colors.white),
              const SizedBox(height: 14),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Color(0xFFCCFBF1),
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AppShell extends StatelessWidget {
  const _AppShell({required this.controller});

  final AppController controller;

  static const _titles = [
    'Pharmacy Order Router',
    'Scan Review',
    'By Manufacturer',
    'Supplier Call Lists',
    'Settings & Data',
  ];

  @override
  Widget build(BuildContext context) {
    final tab = controller.currentTab;
    final screens = [
      HomeScanScreen(controller: controller),
      ScanReviewScreen(controller: controller),
      ManufacturerGroupScreen(controller: controller),
      CallListScreen(controller: controller),
      SettingsScreen(controller: controller),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(_titles[tab]),
        actions: [
          if (tab != 4)
            IconButton(
              tooltip: 'Refresh',
              icon: const Icon(Icons.refresh_rounded),
              onPressed: controller.refreshAll,
            ),
        ],
      ),
      body: IndexedStack(
        index: tab,
        children: screens,
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: controller.setTab,
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: controller.unassignedCount > 0,
              label: Text('${controller.unassignedCount}'),
              backgroundColor: AppTheme.statusUnassignedFg,
              child: const Icon(Icons.fact_check_outlined),
            ),
            selectedIcon: const Icon(Icons.fact_check_rounded),
            label: 'Review',
          ),
          const NavigationDestination(
            icon: Icon(Icons.business_outlined),
            selectedIcon: Icon(Icons.business_rounded),
            label: 'Companies',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: controller.pendingCount > 0,
              label: Text('${controller.pendingCount}'),
              backgroundColor: AppTheme.primary,
              child: const Icon(Icons.call_outlined),
            ),
            selectedIcon: const Icon(Icons.call_rounded),
            label: 'Call Lists',
          ),
          const NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings_rounded),
            label: 'Settings',
          ),
        ],
      ),
    );
  }
}
