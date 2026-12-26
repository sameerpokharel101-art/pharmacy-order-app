import 'package:flutter/foundation.dart';

import '../models/models.dart';
import '../services/database_helper.dart';
import '../services/dda_matcher.dart';
import '../services/vision_ai_service.dart';

class AppController extends ChangeNotifier {
  AppController()
      : _db = DatabaseHelper.instance,
        _matcher = DdaMatcher(DatabaseHelper.instance),
        _vision = VisionAiService();

  final DatabaseHelper _db;
  final DdaMatcher _matcher;
  final VisionAiService _vision;

  DatabaseHelper get db => _db;
  DdaMatcher get matcher => _matcher;
  VisionAiService get vision => _vision;

  bool isInitializing = true;
  String initMessage = 'Preparing offline database...';
  String? initError;

  int currentTab = 0; // 0:Home/Scan, 1:Review, 2:By Company, 3:Call Lists, 4:Settings
  String activeDate = '';
  int? activeReviewOrderId;
  String? activeReviewPhotoPath;

  List<Supplier> suppliers = [];
  List<Manufacturer> manufacturers = [];
  List<OrderEntry> recentOrders = [];
  List<OrderItem> todayItems = [];
  List<OrderItem> reviewItems = [];
  Map<int, List<SupplierPriorityChoice>> priorityChains = {};
  int? defaultSupplierId;
  VisionConfig visionConfig = const VisionConfig();
  DbStats stats = const DbStats(
    medicines: 0,
    userConfirmedMedicines: 0,
    manufacturers: 0,
    suppliers: 0,
    aliases: 0,
  );

  Supplier? get defaultSupplier {
    if (defaultSupplierId == null) return null;
    try {
      return suppliers.firstWhere((s) => s.id == defaultSupplierId);
    } catch (_) {
      return null;
    }
  }

  int get unassignedCount => todayItems.where((i) => i.isUnassigned).length;
  int get pendingCount => todayItems.where((i) => i.status == 'pending').length;
  int get orderedCount => todayItems.where((i) => i.status == 'ordered').length;
  int get notAvailableCount => todayItems.where((i) => i.status == 'not_available').length;

  Future<void> initialize() async {
    isInitializing = true;
    initError = null;
    notifyListeners();
    try {
      activeDate = _db.todayDateKey();
      await _db.ensureSeeded(
        onProgress: (msg) {
          initMessage = msg;
          notifyListeners();
        },
      );
      await refreshAll();
    } catch (e) {
      initError = e.toString();
    } finally {
      isInitializing = false;
      notifyListeners();
    }
  }

  void setTab(int index) {
    currentTab = index;
    notifyListeners();
  }

  Future<void> refreshAll() async {
    suppliers = await _db.getSuppliers();
    manufacturers = await _db.getManufacturers();
    defaultSupplierId = await _db.getDefaultSupplierId();
    visionConfig = await _db.getVisionConfig();
    stats = await _db.getDbStats();
    recentOrders = await _db.getRecentOrders();
    todayItems = await _db.getOrderItemsForDate(activeDate);

    if (activeReviewOrderId != null) {
      reviewItems = await _db.getOrderItemsByOrder(activeReviewOrderId!);
      final matchedOrder = recentOrders.where((o) => o.id == activeReviewOrderId);
      if (matchedOrder.isNotEmpty) {
        activeReviewPhotoPath = matchedOrder.first.photoPath;
      }
    } else {
      reviewItems = todayItems;
    }

    // Load resolved 3-tier priority chains for every manufacturer present in today's items
    final mIds = todayItems
        .map((i) => i.manufacturerId)
        .whereType<int>()
        .toSet();
    final chains = <int, List<SupplierPriorityChoice>>{};
    for (final mId in mIds) {
      final overrideId = todayItems
          .where((i) => i.manufacturerId == mId && i.overrideSupplierId != null)
          .map((i) => i.overrideSupplierId)
          .firstOrNull;
      chains[mId] = await _db.getPriorityChainForManufacturer(
        mId,
        overrideSupplierId: overrideId,
      );
    }
    priorityChains = chains;
    notifyListeners();
  }

  Future<int> startScanOrder({required String photoPath, String? label}) async {
    final orderId = await _db.createOrder(
      title: label ?? 'Copy Scan ($activeDate)',
      sourceType: 'scan',
      photoPath: photoPath,
      orderDate: activeDate,
    );
    activeReviewOrderId = orderId;
    activeReviewPhotoPath = photoPath;
    currentTab = 1; // Jump to Scan Review
    await refreshAll();
    return orderId;
  }

  void openOrderForReview(OrderEntry order) {
    activeReviewOrderId = order.id;
    activeReviewPhotoPath = order.photoPath;
    currentTab = 1;
    refreshAll();
  }

  void showAllTodayInReview() {
    activeReviewOrderId = null;
    activeReviewPhotoPath = null;
    refreshAll();
  }

  /// Processes Vision AI (or sample/pasted JSON) lines through the local DDA matcher
  /// and saves them into SQLite under the active scan order.
  Future<int> ingestScannedLines(List<ScannedLineInput> lines) async {
    final orderId = activeReviewOrderId ??
        await _db.createOrder(
          title: 'Copy Scan ($activeDate)',
          sourceType: 'scan',
          orderDate: activeDate,
        );
    activeReviewOrderId = orderId;

    var added = 0;
    for (final line in lines) {
      if (line.medicineName.trim().isEmpty && line.rawText.trim().isEmpty) continue;
      final effectiveLine = line.medicineName.trim().isEmpty
          ? ScannedLineInput(
              rawText: line.rawText,
              medicineName: line.rawText,
              strength: line.strength,
              qty: line.qty,
              suggestedManufacturer: line.suggestedManufacturer,
            )
          : line;
      final match = await _matcher.match(effectiveLine);
      await _db.insertOrderItem(
        orderId: orderId,
        rawText: effectiveLine.rawText.isEmpty
            ? '${effectiveLine.medicineName} ${effectiveLine.strength} ${effectiveLine.qty}'.trim()
            : effectiveLine.rawText,
        medicineName: match.bestMatch?.brandName ?? effectiveLine.medicineName,
        strength: effectiveLine.strength.isNotEmpty
            ? effectiveLine.strength
            : (match.bestMatch?.strength ?? ''),
        qty: effectiveLine.qty,
        medicineId: match.bestMatch?.id,
        manufacturerId: match.resolvedManufacturerId,
        matchStatus: match.matchStatus,
        suggestedManufacturer: effectiveLine.suggestedManufacturer.isEmpty
            ? null
            : effectiveLine.suggestedManufacturer,
      );
      added++;
    }
    await refreshAll();
    return added;
  }

  Future<void> manualQuickAddMedicine({
    required MedicineRecord medicine,
    required String qty,
  }) async {
    final orderId = await _db.getOrCreateTodayManualOrder();
    int? mId = medicine.manufacturerId;
    if (mId == null && medicine.manufacturerName.trim().isNotEmpty) {
      final resolved = await _db.resolveManufacturerByName(medicine.manufacturerName);
      mId = resolved?.id;
    }
    await _db.insertOrderItem(
      orderId: orderId,
      rawText: '${medicine.brandName} ${medicine.strength} $qty'.trim(),
      medicineName: medicine.brandName,
      strength: medicine.strength,
      qty: qty,
      medicineId: medicine.id,
      manufacturerId: mId,
      matchStatus: mId != null ? 'matched' : 'unassigned',
    );
    await refreshAll();
  }

  Future<void> manualQuickAddFreeText({
    required String medicineName,
    required String strength,
    required String qty,
    Manufacturer? manufacturer,
    bool saveOnConfirm = false,
  }) async {
    final orderId = await _db.getOrCreateTodayManualOrder();
    int? medId;
    int? mId = manufacturer?.id;
    String status = 'unassigned';

    if (manufacturer != null) {
      status = 'matched';
      if (saveOnConfirm) {
        medId = await _db.saveCustomMedicineMapping(
          brandName: medicineName,
          strength: strength,
          manufacturerId: manufacturer.id,
          manufacturerName: manufacturer.name,
        );
      }
    } else {
      final match = await _matcher.match(
        ScannedLineInput(
          rawText: '$medicineName $strength $qty'.trim(),
          medicineName: medicineName,
          strength: strength,
          qty: qty,
        ),
      );
      medId = match.bestMatch?.id;
      mId = match.resolvedManufacturerId;
      status = match.matchStatus;
    }

    await _db.insertOrderItem(
      orderId: orderId,
      rawText: '$medicineName $strength $qty'.trim(),
      medicineName: medicineName,
      strength: strength,
      qty: qty,
      medicineId: medId,
      manufacturerId: mId,
      matchStatus: status,
    );
    await refreshAll();
  }

  Future<void> assignItemManufacturer({
    required int itemId,
    required String medicineName,
    required String strength,
    required String qty,
    required int manufacturerId,
    int? medicineId,
    bool saveOnConfirm = true,
  }) async {
    await _db.updateOrderItemAssignment(
      itemId: itemId,
      medicineName: medicineName,
      strength: strength,
      qty: qty,
      manufacturerId: manufacturerId,
      medicineId: medicineId,
      saveOnConfirm: saveOnConfirm,
    );
    await refreshAll();
  }

  Future<void> deleteItem(int itemId) async {
    await _db.deleteOrderItem(itemId);
    await refreshAll();
  }

  Future<void> updateItemQty(int itemId, String qty) async {
    await _db.updateOrderItemQty(itemId, qty);
    await refreshAll();
  }

  Future<void> toggleOrdered(OrderItem item) async {
    final next = item.status == 'ordered' ? 'pending' : 'ordered';
    await _db.updateOrderItemStatus(item.id, next);
    await refreshAll();
  }

  Future<Supplier?> moveNotAvailableToNext(OrderItem item) async {
    final movedTo = await _db.moveItemToNextPriority(item.id);
    await refreshAll();
    return movedTo;
  }

  Future<void> undoRouting({
    required int itemId,
    required int? activeSupplierId,
    required int priorityRank,
    required String status,
  }) async {
    await _db.restoreItemRouting(
      itemId: itemId,
      activeSupplierId: activeSupplierId,
      priorityRank: priorityRank,
      status: status,
    );
    await refreshAll();
  }

  Future<void> setPermanentSettlementOrder(
    int manufacturerId,
    List<int> orderedSupplierIds,
  ) async {
    await _db.setManufacturerSettlementPriorities(manufacturerId, orderedSupplierIds);
    await refreshAll();
  }

  Future<void> setTodayOnlyOverride(int manufacturerId, int? supplierId) async {
    await _db.setTodayOverrideForManufacturer(
      orderDate: activeDate,
      manufacturerId: manufacturerId,
      supplierId: supplierId,
    );
    await refreshAll();
  }

  Future<void> resetPrioritiesToDefault() async {
    await _db.clearAllTodayOverrides(activeDate);
    await _db.resetPrioritiesToSavedDefault();
    await refreshAll();
  }

  Future<void> setDefaultSupplier(int supplierId) async {
    await _db.setDefaultSupplierId(supplierId);
    for (final mId in priorityChains.keys) {
      await _db.reroutePendingItemsForManufacturer(mId);
    }
    await refreshAll();
  }

  Future<void> saveVisionConfig(VisionConfig config) async {
    await _db.saveVisionConfig(config);
    await refreshAll();
  }
}
