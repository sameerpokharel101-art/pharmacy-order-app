class MedicineRecord {
  final int? id;
  final String brandName;
  final String strength;
  final String form;
  final String genericApi;
  final String manufacturerName;
  final int? manufacturerId;
  final String sourceStatus;

  const MedicineRecord({
    this.id,
    required this.brandName,
    this.strength = '',
    this.form = '',
    this.genericApi = '',
    required this.manufacturerName,
    this.manufacturerId,
    this.sourceStatus = 'DDA',
  });

  String get displayLabel {
    final s = strength.trim();
    return s.isEmpty ? brandName : '$brandName ($s)';
  }

  factory MedicineRecord.fromMap(Map<String, Object?> map) {
    return MedicineRecord(
      id: map['id'] as int?,
      brandName: (map['brand_name'] as String?) ?? '',
      strength: (map['strength'] as String?) ?? '',
      form: (map['form'] as String?) ?? '',
      genericApi: (map['generic_api'] as String?) ?? '',
      manufacturerName: (map['manufacturer_name'] as String?) ?? '',
      manufacturerId: map['manufacturer_id'] as int?,
      sourceStatus: (map['source_status'] as String?) ?? 'DDA',
    );
  }
}

class Manufacturer {
  final int id;
  final String name;
  final String canonicalKey;

  const Manufacturer({
    required this.id,
    required this.name,
    required this.canonicalKey,
  });

  factory Manufacturer.fromMap(Map<String, Object?> map) {
    return Manufacturer(
      id: map['id'] as int,
      name: map['name'] as String,
      canonicalKey: map['canonical_key'] as String,
    );
  }
}

class Supplier {
  final int id;
  final String name;
  final String phone;
  final String notes;
  final bool active;
  final int manufacturerCount;

  const Supplier({
    required this.id,
    required this.name,
    this.phone = '',
    this.notes = '',
    this.active = true,
    this.manufacturerCount = 0,
  });

  factory Supplier.fromMap(Map<String, Object?> map) {
    return Supplier(
      id: map['id'] as int,
      name: map['name'] as String,
      phone: (map['phone'] as String?) ?? '',
      notes: (map['notes'] as String?) ?? '',
      active: ((map['active'] as int?) ?? 1) == 1,
      manufacturerCount: (map['manufacturer_count'] as int?) ?? 0,
    );
  }
}

class OrderEntry {
  final int id;
  final String orderDate; // YYYY-MM-DD
  final String title;
  final String sourceType; // 'scan' | 'manual'
  final String? photoPath;
  final String createdAt;

  const OrderEntry({
    required this.id,
    required this.orderDate,
    required this.title,
    required this.sourceType,
    this.photoPath,
    required this.createdAt,
  });

  factory OrderEntry.fromMap(Map<String, Object?> map) {
    return OrderEntry(
      id: map['id'] as int,
      orderDate: map['order_date'] as String,
      title: map['title'] as String,
      sourceType: map['source_type'] as String,
      photoPath: map['photo_path'] as String?,
      createdAt: map['created_at'] as String,
    );
  }
}

/// Strict Vision AI output item contract.
class ScannedLineInput {
  final String rawText;
  final String medicineName;
  final String strength;
  final String qty;
  final String suggestedManufacturer;

  const ScannedLineInput({
    required this.rawText,
    required this.medicineName,
    this.strength = '',
    this.qty = '',
    this.suggestedManufacturer = '',
  });

  factory ScannedLineInput.fromJson(Map<String, dynamic> json) {
    return ScannedLineInput(
      rawText: (json['raw_text'] ?? '').toString().trim(),
      medicineName: (json['medicine_name'] ?? '').toString().trim(),
      strength: (json['strength'] ?? '').toString().trim(),
      qty: (json['qty'] ?? '').toString().trim(),
      suggestedManufacturer:
          (json['suggested_manufacturer'] ?? '').toString().trim(),
    );
  }

  Map<String, String> toJson() => {
        'raw_text': rawText,
        'medicine_name': medicineName,
        'strength': strength,
        'qty': qty,
        'suggested_manufacturer': suggestedManufacturer,
      };
}

class OrderItem {
  final int id;
  final int orderId;
  final String rawText;
  final String medicineName;
  final String strength;
  final String qty;
  final int? medicineId;
  final int? manufacturerId;
  final String? manufacturerName;
  final String matchStatus; // 'matched' | 'ambiguous' | 'unassigned'
  final String? suggestedManufacturer;
  final int? overrideSupplierId; // Tier 3: Today-only override
  final int? activeSupplierId;
  final String? activeSupplierName;
  final int currentPriorityRank; // 1, 2, 3...
  final String status; // 'pending' | 'ordered' | 'not_available'
  final String updatedAt;

  const OrderItem({
    required this.id,
    required this.orderId,
    required this.rawText,
    required this.medicineName,
    this.strength = '',
    this.qty = '',
    this.medicineId,
    this.manufacturerId,
    this.manufacturerName,
    required this.matchStatus,
    this.suggestedManufacturer,
    this.overrideSupplierId,
    this.activeSupplierId,
    this.activeSupplierName,
    this.currentPriorityRank = 1,
    this.status = 'pending',
    required this.updatedAt,
  });

  bool get isUnassigned =>
      manufacturerId == null || matchStatus == 'unassigned';

  bool get hasTodayOverride => overrideSupplierId != null;

  factory OrderItem.fromMap(Map<String, Object?> map) {
    return OrderItem(
      id: map['id'] as int,
      orderId: map['order_id'] as int,
      rawText: (map['raw_text'] as String?) ?? '',
      medicineName: (map['medicine_name'] as String?) ?? '',
      strength: (map['strength'] as String?) ?? '',
      qty: (map['qty'] as String?) ?? '',
      medicineId: map['medicine_id'] as int?,
      manufacturerId: map['manufacturer_id'] as int?,
      manufacturerName: map['manufacturer_name'] as String?,
      matchStatus: (map['match_status'] as String?) ?? 'unassigned',
      suggestedManufacturer: map['suggested_manufacturer'] as String?,
      overrideSupplierId: map['override_supplier_id'] as int?,
      activeSupplierId: map['active_supplier_id'] as int?,
      activeSupplierName: map['active_supplier_name'] as String?,
      currentPriorityRank: (map['current_priority_rank'] as int?) ?? 1,
      status: (map['status'] as String?) ?? 'pending',
      updatedAt: (map['updated_at'] as String?) ?? '',
    );
  }
}

class SupplierPriorityChoice {
  final int rank; // 1-based position in resolved chain
  final Supplier supplier;
  final String tier; // 'override' | 'settlement' | 'default' | 'linked'

  const SupplierPriorityChoice({
    required this.rank,
    required this.supplier,
    required this.tier,
  });

  String get tierLabel {
    switch (tier) {
      case 'override':
        return 'Today Only';
      case 'settlement':
        return 'Settlement';
      case 'default':
        return 'Global #1';
      default:
        return 'Linked';
    }
  }
}

class MatchCandidate {
  final MedicineRecord medicine;
  final double score;

  const MatchCandidate({required this.medicine, required this.score});
}

class DdaMatchResult {
  final String matchStatus; // 'matched' | 'ambiguous' | 'unassigned'
  final MedicineRecord? bestMatch;
  final int? resolvedManufacturerId;
  final String? resolvedManufacturerName;
  final List<MatchCandidate> candidates;

  const DdaMatchResult({
    required this.matchStatus,
    this.bestMatch,
    this.resolvedManufacturerId,
    this.resolvedManufacturerName,
    this.candidates = const [],
  });
}

class CsvImportSummary {
  final int inserted;
  final int updated;
  final int skipped;
  final int totalRows;

  const CsvImportSummary({
    required this.inserted,
    required this.updated,
    required this.skipped,
    required this.totalRows,
  });
}

class VisionConfig {
  final String provider; // 'gemini' | 'openai_compatible'
  final String endpoint;
  final String model;
  final String apiKey;

  const VisionConfig({
    this.provider = 'gemini',
    this.endpoint = '',
    this.model = 'gemini-2.5-flash',
    this.apiKey = '',
  });

  bool get isConfigured => apiKey.trim().isNotEmpty || endpoint.trim().isNotEmpty;
}

class DbStats {
  final int medicines;
  final int userConfirmedMedicines;
  final int manufacturers;
  final int suppliers;
  final int aliases;

  const DbStats({
    required this.medicines,
    required this.userConfirmedMedicines,
    required this.manufacturers,
    required this.suppliers,
    required this.aliases,
  });
}
