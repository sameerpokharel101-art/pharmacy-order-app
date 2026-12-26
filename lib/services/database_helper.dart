import 'dart:convert';
import 'dart:math';

import 'package:csv/csv.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/models.dart';
import '../utils/text_normalizer.dart';

class DatabaseHelper {
  DatabaseHelper._();
  static final DatabaseHelper instance = DatabaseHelper._();

  static const int _dbVersion = 1;
  static const String _dbName = 'pharmacy_order_router.db';

  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    final dbPath = p.join(await getDatabasesPath(), _dbName);
    _db = await openDatabase(
      dbPath,
      version: _dbVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: _onCreate,
    );
    return _db!;
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE manufacturers (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE,
        canonical_key TEXT NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_mfr_canon ON manufacturers(canonical_key)',
    );

    await db.execute('''
      CREATE TABLE manufacturer_aliases (
        alias_key TEXT PRIMARY KEY,
        manufacturer_id INTEGER NOT NULL,
        FOREIGN KEY (manufacturer_id) REFERENCES manufacturers(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE suppliers (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE,
        phone TEXT NOT NULL DEFAULT '',
        notes TEXT NOT NULL DEFAULT '',
        active INTEGER NOT NULL DEFAULT 1
      )
    ''');

    await db.execute('''
      CREATE TABLE supplier_manufacturers (
        supplier_id INTEGER NOT NULL,
        manufacturer_id INTEGER NOT NULL,
        PRIMARY KEY (supplier_id, manufacturer_id),
        FOREIGN KEY (supplier_id) REFERENCES suppliers(id) ON DELETE CASCADE,
        FOREIGN KEY (manufacturer_id) REFERENCES manufacturers(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE manufacturer_priorities (
        manufacturer_id INTEGER NOT NULL,
        supplier_id INTEGER NOT NULL,
        priority_rank INTEGER NOT NULL,
        PRIMARY KEY (manufacturer_id, supplier_id),
        FOREIGN KEY (manufacturer_id) REFERENCES manufacturers(id) ON DELETE CASCADE,
        FOREIGN KEY (supplier_id) REFERENCES suppliers(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE medicines (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        brand_name TEXT NOT NULL,
        norm_brand TEXT NOT NULL,
        strength TEXT NOT NULL DEFAULT '',
        norm_strength TEXT NOT NULL DEFAULT '',
        form TEXT NOT NULL DEFAULT '',
        generic_api TEXT NOT NULL DEFAULT '',
        norm_generic TEXT NOT NULL DEFAULT '',
        manufacturer_name TEXT NOT NULL,
        manufacturer_id INTEGER,
        source_status TEXT NOT NULL DEFAULT 'DDA',
        dedup_key TEXT NOT NULL UNIQUE,
        FOREIGN KEY (manufacturer_id) REFERENCES manufacturers(id) ON DELETE SET NULL
      )
    ''');
    await db.execute('CREATE INDEX idx_med_brand ON medicines(norm_brand)');
    await db.execute('CREATE INDEX idx_med_generic ON medicines(norm_generic)');
    await db.execute('CREATE INDEX idx_med_mfr ON medicines(manufacturer_id)');

    await db.execute('''
      CREATE TABLE settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE orders (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        order_date TEXT NOT NULL,
        title TEXT NOT NULL,
        source_type TEXT NOT NULL,
        photo_path TEXT,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE order_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        order_id INTEGER NOT NULL,
        raw_text TEXT NOT NULL DEFAULT '',
        medicine_name TEXT NOT NULL,
        strength TEXT NOT NULL DEFAULT '',
        qty TEXT NOT NULL DEFAULT '',
        medicine_id INTEGER,
        manufacturer_id INTEGER,
        match_status TEXT NOT NULL DEFAULT 'unassigned',
        suggested_manufacturer TEXT,
        override_supplier_id INTEGER,
        active_supplier_id INTEGER,
        current_priority_rank INTEGER NOT NULL DEFAULT 1,
        status TEXT NOT NULL DEFAULT 'pending',
        updated_at TEXT NOT NULL,
        FOREIGN KEY (order_id) REFERENCES orders(id) ON DELETE CASCADE,
        FOREIGN KEY (medicine_id) REFERENCES medicines(id) ON DELETE SET NULL,
        FOREIGN KEY (manufacturer_id) REFERENCES manufacturers(id) ON DELETE SET NULL,
        FOREIGN KEY (override_supplier_id) REFERENCES suppliers(id) ON DELETE SET NULL,
        FOREIGN KEY (active_supplier_id) REFERENCES suppliers(id) ON DELETE SET NULL
      )
    ''');
    await db.execute('CREATE INDEX idx_item_order ON order_items(order_id)');
    await db.execute('CREATE INDEX idx_item_mfr ON order_items(manufacturer_id)');
    await db.execute('CREATE INDEX idx_item_supplier ON order_items(active_supplier_id)');
  }

  /// Ensures bundled seed suppliers, aliases, priorities, and DDA CSV are loaded once.
  Future<void> ensureSeeded({void Function(String message)? onProgress}) async {
    final db = await database;
    final seeded = await getSetting('initial_seed_v1');
    if (seeded == 'done') return;

    onProgress?.call('Loading 16 suppliers & manufacturer rules...');
    await _seedSuppliersAndPriorities(db);

    onProgress?.call('Loading Nepal DDA medicine catalog...');
    await _seedDdaCsvFromAssets(db, onProgress: onProgress);

    await setSetting('initial_seed_v1', 'done');
  }

  Future<void> _seedSuppliersAndPriorities(Database db) async {
    final raw = await rootBundle.loadString('assets/data/seed_suppliers.json');
    final data = jsonDecode(raw) as Map<String, dynamic>;

    final suppliersList = (data['suppliers'] as List<dynamic>).cast<Map<String, dynamic>>();
    final manufacturersList = (data['manufacturers'] as List<dynamic>).cast<String>();
    final aliasesMap = (data['aliases'] as Map<String, dynamic>).cast<String, String>();
    final initPriorities =
        (data['initial_manufacturer_priorities'] as Map<String, dynamic>);
    final defaultSupplierName = data['default_priority_supplier'] as String;

    await db.transaction((txn) async {
      final mfrIdByName = <String, int>{};
      for (final mName in manufacturersList) {
        final canonKey = TextNormalizer.manufacturerCanonicalKey(mName);
        final id = await txn.insert(
          'manufacturers',
          {'name': mName, 'canonical_key': canonKey},
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        if (id > 0) {
          mfrIdByName[mName] = id;
        } else {
          final existing = await txn.query(
            'manufacturers',
            where: 'name = ?',
            whereArgs: [mName],
            limit: 1,
          );
          if (existing.isNotEmpty) {
            mfrIdByName[mName] = existing.first['id'] as int;
          }
        }
        final resolvedId = mfrIdByName[mName];
        if (resolvedId != null) {
          await txn.insert(
            'manufacturer_aliases',
            {'alias_key': TextNormalizer.norm(mName), 'manufacturer_id': resolvedId},
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
          await txn.insert(
            'manufacturer_aliases',
            {'alias_key': canonKey, 'manufacturer_id': resolvedId},
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
      }

      for (final entry in aliasesMap.entries) {
        final mId = mfrIdByName[entry.value];
        if (mId != null && entry.key.trim().isNotEmpty) {
          await txn.insert(
            'manufacturer_aliases',
            {'alias_key': entry.key, 'manufacturer_id': mId},
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
      }

      final supplierIdByName = <String, int>{};
      for (final s in suppliersList) {
        final name = s['name'] as String;
        final id = await txn.insert(
          'suppliers',
          {
            'name': name,
            'phone': (s['phone'] as String?) ?? '',
            'notes': (s['notes'] as String?) ?? '',
            'active': 1,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        if (id > 0) {
          supplierIdByName[name] = id;
        } else {
          final existing = await txn.query(
            'suppliers',
            where: 'name = ?',
            whereArgs: [name],
            limit: 1,
          );
          if (existing.isNotEmpty) {
            supplierIdByName[name] = existing.first['id'] as int;
          }
        }
        final sId = supplierIdByName[name]!;
        final mfrs = (s['manufacturers'] as List<dynamic>).cast<String>();
        for (final mName in mfrs) {
          final mId = mfrIdByName[mName];
          if (mId != null) {
            await txn.insert(
              'supplier_manufacturers',
              {'supplier_id': sId, 'manufacturer_id': mId},
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );
          }
        }
      }

      final defaultSupId = supplierIdByName[defaultSupplierName];
      if (defaultSupId != null) {
        await txn.insert(
          'settings',
          {'key': 'default_priority_supplier_id', 'value': '$defaultSupId'},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }

      // Apply initial manufacturer settlement rules
      for (final entry in initPriorities.entries) {
        final mId = mfrIdByName[entry.key];
        if (mId == null) continue;
        final rankedSuppliers = (entry.value as List<dynamic>).cast<String>();
        for (var i = 0; i < rankedSuppliers.length; i++) {
          final sId = supplierIdByName[rankedSuppliers[i]];
          if (sId == null) continue;
          await txn.insert(
            'manufacturer_priorities',
            {
              'manufacturer_id': mId,
              'supplier_id': sId,
              'priority_rank': i + 1,
            },
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
      }
    });
  }

  Future<void> _seedDdaCsvFromAssets(
    Database db, {
    void Function(String message)? onProgress,
  }) async {
    String csvText;
    try {
      csvText = await rootBundle.loadString('assets/data/dda_medicines.csv');
    } catch (_) {
      return;
    }
    if (csvText.trim().isEmpty) return;

    final decoder = CsvDecoder();
    final rows = decoder.convert(csvText);
    if (rows.length <= 1) return;

    final header = rows.first.map((e) => e.toString().trim().toLowerCase()).toList();
    final idxBrand = header.indexOf('brand_name');
    final idxStrength = header.indexOf('strength');
    final idxForm = header.indexOf('form');
    final idxGeneric = header.indexOf('generic_api');
    final idxMfr = header.indexOf('manufacturer_name');
    final idxStatus = header.indexOf('source_status');

    if (idxBrand < 0 || idxMfr < 0) return;

    // Cache existing manufacturers and aliases in memory for ultra-fast bulk seeding
    final aliasRows = await db.query('manufacturer_aliases');
    final aliasMap = <String, int>{
      for (final r in aliasRows)
        (r['alias_key'] as String): (r['manufacturer_id'] as int),
    };
    final mfrRows = await db.query('manufacturers');
    final mfrByCanon = <String, int>{
      for (final r in mfrRows)
        (r['canonical_key'] as String): (r['id'] as int),
    };
    final mfrByName = <String, int>{
      for (final r in mfrRows)
        TextNormalizer.norm(r['name'] as String): (r['id'] as int),
    };

    const chunkSize = 800;
    final dataRows = rows.sublist(1);
    final total = dataRows.length;

    for (var start = 0; start < total; start += chunkSize) {
      final end = min(start + chunkSize, total);
      onProgress?.call('Importing DDA catalog ($end / $total)...');

      await db.transaction((txn) async {
        final batch = txn.batch();
        for (var i = start; i < end; i++) {
          final row = dataRows[i];
          if (row.length <= max(idxBrand, idxMfr)) continue;
          final brand = row[idxBrand].toString().trim();
          final mfrName = row[idxMfr].toString().trim();
          if (brand.isEmpty || mfrName.isEmpty) continue;

          final strength = idxStrength >= 0 && idxStrength < row.length
              ? row[idxStrength].toString().trim()
              : '';
          final form = idxForm >= 0 && idxForm < row.length
              ? row[idxForm].toString().trim()
              : '';
          final generic = idxGeneric >= 0 && idxGeneric < row.length
              ? row[idxGeneric].toString().trim()
              : '';
          final status = idxStatus >= 0 && idxStatus < row.length
              ? row[idxStatus].toString().trim()
              : 'DDA';

          final mId = _resolveMfrIdInMemory(mfrName, aliasMap, mfrByCanon, mfrByName);
          int? resolvedMfrId = mId;
          if (resolvedMfrId == null && mfrName.toUpperCase() != 'UNKNOWN MANUFACTURER') {
            final canon = TextNormalizer.manufacturerCanonicalKey(mfrName);
            resolvedMfrId = await txn.insert(
              'manufacturers',
              {'name': mfrName, 'canonical_key': canon},
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );
            if (resolvedMfrId == 0) {
              final existing = await txn.query(
                'manufacturers',
                where: 'name = ?',
                whereArgs: [mfrName],
                limit: 1,
              );
              resolvedMfrId = existing.isNotEmpty ? existing.first['id'] as int : null;
            }
            if (resolvedMfrId != null) {
              mfrByName[TextNormalizer.norm(mfrName)] = resolvedMfrId;
              mfrByCanon.putIfAbsent(canon, () => resolvedMfrId!);
              aliasMap[TextNormalizer.norm(mfrName)] = resolvedMfrId;
            }
          }

          final normBrand = TextNormalizer.norm(brand);
          final normStrength = TextNormalizer.normStrength(strength);
          final normGeneric = TextNormalizer.norm(generic);
          final dedupKey = '$normBrand|$normStrength|${TextNormalizer.norm(form)}|${TextNormalizer.norm(mfrName)}';

          batch.insert(
            'medicines',
            {
              'brand_name': brand,
              'norm_brand': normBrand,
              'strength': strength,
              'norm_strength': normStrength,
              'form': form,
              'generic_api': generic,
              'norm_generic': normGeneric,
              'manufacturer_name': mfrName,
              'manufacturer_id': resolvedMfrId,
              'source_status': status.isEmpty ? 'DDA' : status,
              'dedup_key': dedupKey,
            },
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }
        await batch.commit(noResult: true);
      });
    }
  }

  int? _resolveMfrIdInMemory(
    String rawName,
    Map<String, int> aliasMap,
    Map<String, int> mfrByCanon,
    Map<String, int> mfrByName,
  ) {
    final norm = TextNormalizer.norm(rawName);
    if (norm.isEmpty) return null;
    if (aliasMap.containsKey(norm)) return aliasMap[norm];
    if (mfrByName.containsKey(norm)) return mfrByName[norm];
    final canon = TextNormalizer.manufacturerCanonicalKey(rawName);
    if (aliasMap.containsKey(canon)) return aliasMap[canon];
    if (mfrByCanon.containsKey(canon)) return mfrByCanon[canon];
    // Try prefix match for canonical keys (e.g., "intas pharmaceuticals" -> "intas")
    for (final entry in aliasMap.entries) {
      if (entry.key.length >= 4 &&
          (norm.startsWith('${entry.key} ') || canon.startsWith('${entry.key} '))) {
        return entry.value;
      }
    }
    return null;
  }

  // ---------------- Settings ----------------

  Future<String?> getSetting(String key) async {
    final db = await database;
    final rows = await db.query('settings', where: 'key = ?', whereArgs: [key], limit: 1);
    if (rows.isEmpty) return null;
    return rows.first['value'] as String;
  }

  Future<void> setSetting(String key, String value) async {
    final db = await database;
    await db.insert(
      'settings',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<int?> getDefaultSupplierId() async {
    final v = await getSetting('default_priority_supplier_id');
    return v == null ? null : int.tryParse(v);
  }

  Future<void> setDefaultSupplierId(int supplierId) async {
    await setSetting('default_priority_supplier_id', '$supplierId');
  }

  Future<VisionConfig> getVisionConfig() async {
    return VisionConfig(
      provider: (await getSetting('vision_provider')) ?? 'gemini',
      endpoint: (await getSetting('vision_endpoint')) ?? '',
      model: (await getSetting('vision_model')) ?? 'gemini-2.5-flash',
      apiKey: (await getSetting('vision_api_key')) ?? '',
    );
  }

  Future<void> saveVisionConfig(VisionConfig config) async {
    await setSetting('vision_provider', config.provider);
    await setSetting('vision_endpoint', config.endpoint.trim());
    await setSetting('vision_model', config.model.trim());
    await setSetting('vision_api_key', config.apiKey.trim());
  }

  Future<DbStats> getDbStats() async {
    final db = await database;
    final meds = Sqflite.firstIntValue(
          await db.rawQuery('SELECT COUNT(*) FROM medicines'),
        ) ??
        0;
    final userMeds = Sqflite.firstIntValue(
          await db.rawQuery(
            "SELECT COUNT(*) FROM medicines WHERE source_status = 'USER_CONFIRMED'",
          ),
        ) ??
        0;
    final mfrs = Sqflite.firstIntValue(
          await db.rawQuery('SELECT COUNT(*) FROM manufacturers'),
        ) ??
        0;
    final sups = Sqflite.firstIntValue(
          await db.rawQuery('SELECT COUNT(*) FROM suppliers'),
        ) ??
        0;
    final aliases = Sqflite.firstIntValue(
          await db.rawQuery('SELECT COUNT(*) FROM manufacturer_aliases'),
        ) ??
        0;
    return DbStats(
      medicines: meds,
      userConfirmedMedicines: userMeds,
      manufacturers: mfrs,
      suppliers: sups,
      aliases: aliases,
    );
  }

  // ---------------- Manufacturers & Aliases ----------------

  Future<List<Manufacturer>> getManufacturers({String query = ''}) async {
    final db = await database;
    final q = query.trim();
    final rows = q.isEmpty
        ? await db.query('manufacturers', orderBy: 'name COLLATE NOCASE ASC')
        : await db.query(
            'manufacturers',
            where: 'name LIKE ? OR canonical_key LIKE ?',
            whereArgs: ['%$q%', '%${TextNormalizer.norm(q)}%'],
            orderBy: 'name COLLATE NOCASE ASC',
            limit: 100,
          );
    return rows.map(Manufacturer.fromMap).toList();
  }

  Future<Manufacturer> findOrCreateManufacturer(String name) async {
    final db = await database;
    final trimmed = name.trim();
    final norm = TextNormalizer.norm(trimmed);
    final canon = TextNormalizer.manufacturerCanonicalKey(trimmed);

    final resolved = await resolveManufacturerByName(trimmed);
    if (resolved != null) return resolved;

    final id = await db.insert(
      'manufacturers',
      {'name': trimmed, 'canonical_key': canon},
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    int mId = id;
    if (mId == 0) {
      final existing = await db.query(
        'manufacturers',
        where: 'name = ?',
        whereArgs: [trimmed],
        limit: 1,
      );
      mId = existing.first['id'] as int;
    }
    await db.insert(
      'manufacturer_aliases',
      {'alias_key': norm, 'manufacturer_id': mId},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return Manufacturer(id: mId, name: trimmed, canonicalKey: canon);
  }

  Future<Manufacturer?> resolveManufacturerByName(String rawName) async {
    final db = await database;
    final norm = TextNormalizer.norm(rawName);
    if (norm.isEmpty) return null;
    final canon = TextNormalizer.manufacturerCanonicalKey(rawName);

    for (final key in [norm, canon]) {
      if (key.isEmpty) continue;
      final aliasHit = await db.rawQuery('''
        SELECT m.* FROM manufacturer_aliases a
        JOIN manufacturers m ON m.id = a.manufacturer_id
        WHERE a.alias_key = ?
        LIMIT 1
      ''', [key]);
      if (aliasHit.isNotEmpty) return Manufacturer.fromMap(aliasHit.first);

      final direct = await db.query(
        'manufacturers',
        where: 'canonical_key = ? OR LOWER(name) = ?',
        whereArgs: [key, key],
        limit: 1,
      );
      if (direct.isNotEmpty) return Manufacturer.fromMap(direct.first);
    }

    // Prefix alias lookup for long DDA names like "Sun Pharmaceutical Industries Ltd."
    final candidates = await db.rawQuery('''
      SELECT m.*, a.alias_key FROM manufacturer_aliases a
      JOIN manufacturers m ON m.id = a.manufacturer_id
      WHERE LENGTH(a.alias_key) >= 4
        AND (? LIKE a.alias_key || ' %' OR ? LIKE a.alias_key || ' %')
      ORDER BY LENGTH(a.alias_key) DESC
      LIMIT 1
    ''', [norm, canon]);
    if (candidates.isNotEmpty) return Manufacturer.fromMap(candidates.first);

    return null;
  }

  Future<void> addManufacturerAlias(String alias, int manufacturerId) async {
    final db = await database;
    final key = TextNormalizer.norm(alias);
    if (key.isEmpty) return;
    await db.insert(
      'manufacturer_aliases',
      {'alias_key': key, 'manufacturer_id': manufacturerId},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<String>> getAliasesForManufacturer(int manufacturerId) async {
    final db = await database;
    final rows = await db.query(
      'manufacturer_aliases',
      where: 'manufacturer_id = ?',
      whereArgs: [manufacturerId],
      orderBy: 'alias_key ASC',
    );
    return rows.map((r) => r['alias_key'] as String).toList();
  }

  // ---------------- Suppliers CRUD ----------------

  Future<List<Supplier>> getSuppliers({bool onlyActive = false}) async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT s.*,
        (SELECT COUNT(*) FROM supplier_manufacturers sm WHERE sm.supplier_id = s.id) AS manufacturer_count
      FROM suppliers s
      ${onlyActive ? 'WHERE s.active = 1' : ''}
      ORDER BY s.name COLLATE NOCASE ASC
    ''');
    return rows.map(Supplier.fromMap).toList();
  }

  Future<int> addSupplier({
    required String name,
    String phone = '',
    String notes = '',
  }) async {
    final db = await database;
    return db.insert('suppliers', {
      'name': name.trim(),
      'phone': phone.trim(),
      'notes': notes.trim(),
      'active': 1,
    });
  }

  Future<void> updateSupplier({
    required int id,
    required String name,
    String phone = '',
    String notes = '',
    bool active = true,
  }) async {
    final db = await database;
    await db.update(
      'suppliers',
      {
        'name': name.trim(),
        'phone': phone.trim(),
        'notes': notes.trim(),
        'active': active ? 1 : 0,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> deleteSupplier(int id) async {
    final db = await database;
    await db.delete('suppliers', where: 'id = ?', whereArgs: [id]);
  }

  Future<Set<int>> getManufacturerIdsForSupplier(int supplierId) async {
    final db = await database;
    final rows = await db.query(
      'supplier_manufacturers',
      columns: ['manufacturer_id'],
      where: 'supplier_id = ?',
      whereArgs: [supplierId],
    );
    return rows.map((r) => r['manufacturer_id'] as int).toSet();
  }

  Future<void> setSupplierManufacturers(
    int supplierId,
    Set<int> manufacturerIds,
  ) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete(
        'supplier_manufacturers',
        where: 'supplier_id = ?',
        whereArgs: [supplierId],
      );
      for (final mId in manufacturerIds) {
        await txn.insert(
          'supplier_manufacturers',
          {'supplier_id': supplierId, 'manufacturer_id': mId},
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    });
  }

  Future<void> linkSupplierManufacturer(int supplierId, int manufacturerId) async {
    final db = await database;
    await db.insert(
      'supplier_manufacturers',
      {'supplier_id': supplierId, 'manufacturer_id': manufacturerId},
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<void> unlinkSupplierManufacturer(int supplierId, int manufacturerId) async {
    final db = await database;
    await db.delete(
      'supplier_manufacturers',
      where: 'supplier_id = ? AND manufacturer_id = ?',
      whereArgs: [supplierId, manufacturerId],
    );
  }

  // ---------------- 3-Tier Priority Routing Engine ----------------

  /// Returns the ordered supplier priority chain for a manufacturer:
  ///   1. Order-level override (if [overrideSupplierId] is provided — Tier 3, Today Only)
  ///   2. Explicit manufacturer settlement rules (1st, 2nd, 3rd... — Tier 2, Permanent)
  ///   3. Global default #1 supplier (Shrijana — Tier 1, Global fallback)
  ///   4. Remaining active suppliers linked to this manufacturer
  Future<List<SupplierPriorityChoice>> getPriorityChainForManufacturer(
    int manufacturerId, {
    int? overrideSupplierId,
  }) async {
    final db = await database;
    final defaultSupId = await getDefaultSupplierId();

    final settlementRows = await db.rawQuery('''
      SELECT s.*, mp.priority_rank
      FROM manufacturer_priorities mp
      JOIN suppliers s ON s.id = mp.supplier_id
      WHERE mp.manufacturer_id = ? AND s.active = 1
      ORDER BY mp.priority_rank ASC
    ''', [manufacturerId]);

    final linkedRows = await db.rawQuery('''
      SELECT s.*
      FROM supplier_manufacturers sm
      JOIN suppliers s ON s.id = sm.supplier_id
      WHERE sm.manufacturer_id = ? AND s.active = 1
      ORDER BY s.name COLLATE NOCASE ASC
    ''', [manufacturerId]);

    final result = <SupplierPriorityChoice>[];
    final seen = <int>{};

    void addChoice(Supplier s, String tier) {
      if (seen.contains(s.id)) return;
      seen.add(s.id);
      result.add(
        SupplierPriorityChoice(
          rank: result.length + 1,
          supplier: s,
          tier: tier,
        ),
      );
    }

    // Tier 3: Order-level override (Today Only)
    if (overrideSupplierId != null) {
      final rows = await db.query(
        'suppliers',
        where: 'id = ? AND active = 1',
        whereArgs: [overrideSupplierId],
        limit: 1,
      );
      if (rows.isNotEmpty) {
        addChoice(Supplier.fromMap(rows.first), 'override');
      }
    }

    // Tier 2: Manufacturer settlement rules (explicit 1st, 2nd, 3rd...)
    for (final row in settlementRows) {
      addChoice(Supplier.fromMap(row), 'settlement');
    }

    // Tier 1: Global Default #1 Supplier (e.g., Shrijana)
    if (defaultSupId != null) {
      final linkedDefault = linkedRows.where((r) => r['id'] == defaultSupId).toList();
      if (linkedDefault.isNotEmpty) {
        addChoice(Supplier.fromMap(linkedDefault.first), 'default');
      } else if (result.isEmpty) {
        // Fallback even if global default isn't explicitly linked
        final defRow = await db.query(
          'suppliers',
          where: 'id = ? AND active = 1',
          whereArgs: [defaultSupId],
          limit: 1,
        );
        if (defRow.isNotEmpty) {
          addChoice(Supplier.fromMap(defRow.first), 'default');
        }
      }
    }

    // Remaining linked suppliers as fallback cascade
    for (final row in linkedRows) {
      addChoice(Supplier.fromMap(row), 'linked');
    }

    return result;
  }

  /// Saves permanent manufacturer settlement priority order (1st, 2nd, 3rd...)
  /// and refreshes pending items for that manufacturer that don't have a Today-Only override.
  Future<void> setManufacturerSettlementPriorities(
    int manufacturerId,
    List<int> orderedSupplierIds,
  ) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete(
        'manufacturer_priorities',
        where: 'manufacturer_id = ?',
        whereArgs: [manufacturerId],
      );
      final seen = <int>{};
      var rank = 1;
      for (final sId in orderedSupplierIds) {
        if (seen.contains(sId)) continue;
        seen.add(sId);
        await txn.insert('manufacturer_priorities', {
          'manufacturer_id': manufacturerId,
          'supplier_id': sId,
          'priority_rank': rank++,
        });
        // Ensure linked in supplier_manufacturers too
        await txn.insert(
          'supplier_manufacturers',
          {'supplier_id': sId, 'manufacturer_id': manufacturerId},
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    });
    await reroutePendingItemsForManufacturer(manufacturerId);
  }

  /// Resets manufacturer settlement rules back to the bundled initial seed defaults.
  Future<void> resetPrioritiesToSavedDefault() async {
    final raw = await rootBundle.loadString('assets/data/seed_suppliers.json');
    final data = jsonDecode(raw) as Map<String, dynamic>;
    final defaultSupplierName = data['default_priority_supplier'] as String;
    final initPriorities =
        data['initial_manufacturer_priorities'] as Map<String, dynamic>;

    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('manufacturer_priorities');
      final defSup = await txn.query(
        'suppliers',
        where: 'name = ?',
        whereArgs: [defaultSupplierName],
        limit: 1,
      );
      if (defSup.isNotEmpty) {
        await txn.insert(
          'settings',
          {
            'key': 'default_priority_supplier_id',
            'value': '${defSup.first['id']}',
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }

      for (final entry in initPriorities.entries) {
        final mRows = await txn.query(
          'manufacturers',
          where: 'name = ?',
          whereArgs: [entry.key],
          limit: 1,
        );
        if (mRows.isEmpty) continue;
        final mId = mRows.first['id'] as int;
        final names = (entry.value as List<dynamic>).cast<String>();
        for (var i = 0; i < names.length; i++) {
          final sRows = await txn.query(
            'suppliers',
            where: 'name = ?',
            whereArgs: [names[i]],
            limit: 1,
          );
          if (sRows.isEmpty) continue;
          await txn.insert(
            'manufacturer_priorities',
            {
              'manufacturer_id': mId,
              'supplier_id': sRows.first['id'] as int,
              'priority_rank': i + 1,
            },
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
      }
    });

    // Clear today-only overrides on pending items? Keep overrides unless asked; reroute all pending!
    final mIds = await db.rawQuery(
      'SELECT DISTINCT manufacturer_id FROM order_items WHERE manufacturer_id IS NOT NULL',
    );
    for (final r in mIds) {
      await reroutePendingItemsForManufacturer(r['manufacturer_id'] as int);
    }
  }

  Future<void> reroutePendingItemsForManufacturer(int manufacturerId) async {
    final db = await database;
    final items = await db.query(
      'order_items',
      where: "manufacturer_id = ? AND status = 'pending' AND override_supplier_id IS NULL",
      whereArgs: [manufacturerId],
    );
    final chain = await getPriorityChainForManufacturer(manufacturerId);
    final top = chain.isNotEmpty ? chain.first : null;
    final now = DateTime.now().toIso8601String();
    for (final row in items) {
      await db.update(
        'order_items',
        {
          'active_supplier_id': top?.supplier.id,
          'current_priority_rank': top?.rank ?? 1,
          'updated_at': now,
        },
        where: 'id = ?',
        whereArgs: [row['id']],
      );
    }
  }

  /// Applies a Today-Only supplier override for all pending items of a manufacturer
  /// in the given [orderDate] (without touching permanent settlement rules).
  Future<void> setTodayOverrideForManufacturer({
    required String orderDate,
    required int manufacturerId,
    required int? supplierId,
  }) async {
    final db = await database;
    final now = DateTime.now().toIso8601String();
    final rows = await db.rawQuery('''
      SELECT oi.id FROM order_items oi
      JOIN orders o ON o.id = oi.order_id
      WHERE o.order_date = ? AND oi.manufacturer_id = ? AND oi.status != 'ordered'
    ''', [orderDate, manufacturerId]);

    if (supplierId == null) {
      final chain = await getPriorityChainForManufacturer(manufacturerId);
      final top = chain.isNotEmpty ? chain.first : null;
      for (final r in rows) {
        await db.update(
          'order_items',
          {
            'override_supplier_id': null,
            'active_supplier_id': top?.supplier.id,
            'current_priority_rank': 1,
            'status': 'pending',
            'updated_at': now,
          },
          where: 'id = ?',
          whereArgs: [r['id']],
        );
      }
    } else {
      for (final r in rows) {
        await db.update(
          'order_items',
          {
            'override_supplier_id': supplierId,
            'active_supplier_id': supplierId,
            'current_priority_rank': 1,
            'status': 'pending',
            'updated_at': now,
          },
          where: 'id = ?',
          whereArgs: [r['id']],
        );
      }
    }
  }

  Future<void> clearAllTodayOverrides(String orderDate) async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT DISTINCT oi.manufacturer_id FROM order_items oi
      JOIN orders o ON o.id = oi.order_id
      WHERE o.order_date = ? AND oi.override_supplier_id IS NOT NULL AND oi.manufacturer_id IS NOT NULL
    ''', [orderDate]);
    await db.rawUpdate('''
      UPDATE order_items SET override_supplier_id = NULL
      WHERE order_id IN (SELECT id FROM orders WHERE order_date = ?)
    ''', [orderDate]);
    for (final r in rows) {
      await reroutePendingItemsForManufacturer(r['manufacturer_id'] as int);
    }
  }

  /// Cascading 1st -> 2nd -> 3rd fallback when supplier marks item Not Available.
  /// Returns the new Supplier name, or null if all priorities are exhausted.
  Future<Supplier?> moveItemToNextPriority(int itemId) async {
    final db = await database;
    final rows = await db.query('order_items', where: 'id = ?', whereArgs: [itemId], limit: 1);
    if (rows.isEmpty) return null;
    final item = OrderItem.fromMap(rows.first);
    if (item.manufacturerId == null) return null;

    final chain = await getPriorityChainForManufacturer(
      item.manufacturerId!,
      overrideSupplierId: item.overrideSupplierId,
    );
    final currentIdx = chain.indexWhere((c) => c.supplier.id == item.activeSupplierId);
    final nextIdx = currentIdx < 0 ? 0 : currentIdx + 1;
    final now = DateTime.now().toIso8601String();

    if (nextIdx >= chain.length) {
      await db.update(
        'order_items',
        {
          'active_supplier_id': null,
          'status': 'not_available',
          'current_priority_rank': chain.length + 1,
          'updated_at': now,
        },
        where: 'id = ?',
        whereArgs: [itemId],
      );
      return null;
    }

    final nextChoice = chain[nextIdx];
    await db.update(
      'order_items',
      {
        'active_supplier_id': nextChoice.supplier.id,
        'current_priority_rank': nextChoice.rank,
        'status': 'pending',
        'updated_at': now,
      },
      where: 'id = ?',
      whereArgs: [itemId],
    );
    return nextChoice.supplier;
  }

  Future<void> restoreItemRouting({
    required int itemId,
    required int? activeSupplierId,
    required int priorityRank,
    required String status,
  }) async {
    final db = await database;
    await db.update(
      'order_items',
      {
        'active_supplier_id': activeSupplierId,
        'current_priority_rank': priorityRank,
        'status': status,
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [itemId],
    );
  }

  // ---------------- Medicines Search & Save-on-Confirm ----------------

  Future<List<MedicineRecord>> searchMedicines(String query, {int limit = 40}) async {
    final db = await database;
    final norm = TextNormalizer.norm(query);
    if (norm.isEmpty) {
      final rows = await db.query(
        'medicines',
        orderBy: "CASE WHEN source_status = 'USER_CONFIRMED' THEN 0 ELSE 1 END, brand_name ASC",
        limit: limit,
      );
      return rows.map(MedicineRecord.fromMap).toList();
    }

    final rows = await db.rawQuery('''
      SELECT * FROM medicines
      WHERE norm_brand LIKE ? OR norm_generic LIKE ? OR brand_name LIKE ?
      ORDER BY
        CASE
          WHEN norm_brand = ? THEN 0
          WHEN norm_brand LIKE ? THEN 1
          WHEN source_status = 'USER_CONFIRMED' THEN 2
          ELSE 3
        END,
        LENGTH(norm_brand) ASC
      LIMIT ?
    ''', ['$norm%', '%$norm%', '%${query.trim()}%', norm, '$norm%', limit]);
    return rows.map(MedicineRecord.fromMap).toList();
  }

  /// Permanently stores a medicine -> manufacturer mapping confirmed by the user.
  Future<int> saveCustomMedicineMapping({
    required String brandName,
    String strength = '',
    String form = '',
    String genericApi = '',
    required int manufacturerId,
    required String manufacturerName,
  }) async {
    final db = await database;
    final normBrand = TextNormalizer.norm(brandName);
    final normStrength = TextNormalizer.normStrength(strength);
    final dedupKey = '$normBrand|$normStrength|${TextNormalizer.norm(form)}|${TextNormalizer.norm(manufacturerName)}';

    final existing = await db.query(
      'medicines',
      where: 'dedup_key = ?',
      whereArgs: [dedupKey],
      limit: 1,
    );
    if (existing.isNotEmpty) {
      final id = existing.first['id'] as int;
      await db.update(
        'medicines',
        {
          'manufacturer_id': manufacturerId,
          'manufacturer_name': manufacturerName,
          'source_status': 'USER_CONFIRMED',
        },
        where: 'id = ?',
        whereArgs: [id],
      );
      return id;
    }

    return db.insert('medicines', {
      'brand_name': brandName.trim(),
      'norm_brand': normBrand,
      'strength': strength.trim(),
      'norm_strength': normStrength,
      'form': form.trim(),
      'generic_api': genericApi.trim(),
      'norm_generic': TextNormalizer.norm(genericApi),
      'manufacturer_name': manufacturerName,
      'manufacturer_id': manufacturerId,
      'source_status': 'USER_CONFIRMED',
      'dedup_key': dedupKey,
    });
  }

  // ---------------- CSV Import / Replace ----------------

  Future<CsvImportSummary> importMedicinesRows({
    required List<MedicineRecord> records,
    required bool replaceExistingDda,
  }) async {
    final db = await database;
    if (replaceExistingDda) {
      // Preserve USER_CONFIRMED Save-on-Confirm mappings during DDA replacement!
      await db.delete(
        'medicines',
        where: "source_status != 'USER_CONFIRMED'",
      );
    }

    final aliasRows = await db.query('manufacturer_aliases');
    final aliasMap = <String, int>{
      for (final r in aliasRows)
        (r['alias_key'] as String): (r['manufacturer_id'] as int),
    };
    final mfrRows = await db.query('manufacturers');
    final mfrByCanon = <String, int>{
      for (final r in mfrRows)
        (r['canonical_key'] as String): (r['id'] as int),
    };
    final mfrByName = <String, int>{
      for (final r in mfrRows)
        TextNormalizer.norm(r['name'] as String): (r['id'] as int),
    };

    var inserted = 0;
    var updated = 0;
    var skipped = 0;

    const chunkSize = 500;
    for (var start = 0; start < records.length; start += chunkSize) {
      final end = min(start + chunkSize, records.length);
      await db.transaction((txn) async {
        for (var i = start; i < end; i++) {
          final rec = records[i];
          if (rec.brandName.trim().isEmpty || rec.manufacturerName.trim().isEmpty) {
            skipped++;
            continue;
          }

          int? mId = _resolveMfrIdInMemory(
            rec.manufacturerName,
            aliasMap,
            mfrByCanon,
            mfrByName,
          );
          if (mId == null) {
            final canon = TextNormalizer.manufacturerCanonicalKey(rec.manufacturerName);
            mId = await txn.insert(
              'manufacturers',
              {'name': rec.manufacturerName.trim(), 'canonical_key': canon},
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );
            if (mId == 0) {
              final e = await txn.query(
                'manufacturers',
                where: 'name = ?',
                whereArgs: [rec.manufacturerName.trim()],
                limit: 1,
              );
              mId = e.isNotEmpty ? e.first['id'] as int : null;
            }
            if (mId != null) {
              mfrByName[TextNormalizer.norm(rec.manufacturerName)] = mId;
              mfrByCanon.putIfAbsent(canon, () => mId!);
              aliasMap[TextNormalizer.norm(rec.manufacturerName)] = mId;
            }
          }

          final normBrand = TextNormalizer.norm(rec.brandName);
          final normStrength = TextNormalizer.normStrength(rec.strength);
          final dedupKey =
              '$normBrand|$normStrength|${TextNormalizer.norm(rec.form)}|${TextNormalizer.norm(rec.manufacturerName)}';

          final existing = await txn.query(
            'medicines',
            columns: ['id', 'source_status'],
            where: 'dedup_key = ?',
            whereArgs: [dedupKey],
            limit: 1,
          );

          if (existing.isEmpty) {
            await txn.insert('medicines', {
              'brand_name': rec.brandName.trim(),
              'norm_brand': normBrand,
              'strength': rec.strength.trim(),
              'norm_strength': normStrength,
              'form': rec.form.trim(),
              'generic_api': rec.genericApi.trim(),
              'norm_generic': TextNormalizer.norm(rec.genericApi),
              'manufacturer_name': rec.manufacturerName.trim(),
              'manufacturer_id': mId,
              'source_status': rec.sourceStatus.trim().isEmpty ? 'DDA' : rec.sourceStatus.trim(),
              'dedup_key': dedupKey,
            });
            inserted++;
          } else if (existing.first['source_status'] != 'USER_CONFIRMED') {
            await txn.update(
              'medicines',
              {
                'generic_api': rec.genericApi.trim(),
                'norm_generic': TextNormalizer.norm(rec.genericApi),
                'manufacturer_id': mId,
                'source_status': rec.sourceStatus.trim().isEmpty ? 'DDA' : rec.sourceStatus.trim(),
              },
              where: 'id = ?',
              whereArgs: [existing.first['id']],
            );
            updated++;
          } else {
            skipped++;
          }
        }
      });
    }

    return CsvImportSummary(
      inserted: inserted,
      updated: updated,
      skipped: skipped,
      totalRows: records.length,
    );
  }

  // ---------------- Orders & Order Items ----------------

  String todayDateKey() => DateFormat('yyyy-MM-dd').format(DateTime.now());

  Future<int> createOrder({
    required String title,
    required String sourceType,
    String? photoPath,
    String? orderDate,
  }) async {
    final db = await database;
    final dateKey = orderDate ?? todayDateKey();
    return db.insert('orders', {
      'order_date': dateKey,
      'title': title.trim(),
      'source_type': sourceType,
      'photo_path': photoPath,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  Future<int> getOrCreateTodayManualOrder() async {
    final db = await database;
    final today = todayDateKey();
    final rows = await db.query(
      'orders',
      where: "order_date = ? AND source_type = 'manual'",
      whereArgs: [today],
      limit: 1,
    );
    if (rows.isNotEmpty) return rows.first['id'] as int;
    return createOrder(
      title: 'Quick Add ($today)',
      sourceType: 'manual',
      orderDate: today,
    );
  }

  Future<List<OrderEntry>> getRecentOrders({int limit = 20}) async {
    final db = await database;
    final rows = await db.query(
      'orders',
      orderBy: 'created_at DESC',
      limit: limit,
    );
    return rows.map(OrderEntry.fromMap).toList();
  }

  Future<int> insertOrderItem({
    required int orderId,
    required String rawText,
    required String medicineName,
    String strength = '',
    String qty = '',
    int? medicineId,
    int? manufacturerId,
    String matchStatus = 'unassigned',
    String? suggestedManufacturer,
  }) async {
    final db = await database;
    int? activeSupplierId;
    if (manufacturerId != null) {
      final chain = await getPriorityChainForManufacturer(manufacturerId);
      if (chain.isNotEmpty) activeSupplierId = chain.first.supplier.id;
    }
    return db.insert('order_items', {
      'order_id': orderId,
      'raw_text': rawText.trim(),
      'medicine_name': medicineName.trim(),
      'strength': strength.trim(),
      'qty': qty.trim(),
      'medicine_id': medicineId,
      'manufacturer_id': manufacturerId,
      'match_status': matchStatus,
      'suggested_manufacturer': suggestedManufacturer,
      'override_supplier_id': null,
      'active_supplier_id': activeSupplierId,
      'current_priority_rank': 1,
      'status': 'pending',
      'updated_at': DateTime.now().toIso8601String(),
    });
  }

  Future<List<OrderItem>> getOrderItemsForDate(String orderDate) async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT oi.*,
             m.name AS manufacturer_name,
             s.name AS active_supplier_name
      FROM order_items oi
      JOIN orders o ON o.id = oi.order_id
      LEFT JOIN manufacturers m ON m.id = oi.manufacturer_id
      LEFT JOIN suppliers s ON s.id = oi.active_supplier_id
      WHERE o.order_date = ?
      ORDER BY
        CASE WHEN oi.manufacturer_id IS NULL OR oi.match_status = 'unassigned' THEN 0 ELSE 1 END,
        oi.id DESC
    ''', [orderDate]);
    return rows.map(OrderItem.fromMap).toList();
  }

  Future<List<OrderItem>> getOrderItemsByOrder(int orderId) async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT oi.*,
             m.name AS manufacturer_name,
             s.name AS active_supplier_name
      FROM order_items oi
      LEFT JOIN manufacturers m ON m.id = oi.manufacturer_id
      LEFT JOIN suppliers s ON s.id = oi.active_supplier_id
      WHERE oi.order_id = ?
      ORDER BY
        CASE WHEN oi.manufacturer_id IS NULL OR oi.match_status = 'unassigned' THEN 0 ELSE 1 END,
        oi.id ASC
    ''', [orderId]);
    return rows.map(OrderItem.fromMap).toList();
  }

  Future<void> updateOrderItemAssignment({
    required int itemId,
    required String medicineName,
    required String strength,
    required String qty,
    required int manufacturerId,
    int? medicineId,
    bool saveOnConfirm = false,
    String form = '',
    String genericApi = '',
  }) async {
    final db = await database;
    final mRows = await db.query(
      'manufacturers',
      where: 'id = ?',
      whereArgs: [manufacturerId],
      limit: 1,
    );
    final mName = mRows.isNotEmpty ? mRows.first['name'] as String : '';

    int? savedMedId = medicineId;
    if (saveOnConfirm && mName.isNotEmpty) {
      savedMedId = await saveCustomMedicineMapping(
        brandName: medicineName,
        strength: strength,
        form: form,
        genericApi: genericApi,
        manufacturerId: manufacturerId,
        manufacturerName: mName,
      );
    }

    final chain = await getPriorityChainForManufacturer(manufacturerId);
    final activeSupId = chain.isNotEmpty ? chain.first.supplier.id : null;

    await db.update(
      'order_items',
      {
        'medicine_name': medicineName.trim(),
        'strength': strength.trim(),
        'qty': qty.trim(),
        'medicine_id': savedMedId,
        'manufacturer_id': manufacturerId,
        'match_status': 'matched',
        'override_supplier_id': null,
        'active_supplier_id': activeSupId,
        'current_priority_rank': 1,
        'status': 'pending',
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [itemId],
    );
  }

  Future<void> updateOrderItemStatus(int itemId, String status) async {
    final db = await database;
    await db.update(
      'order_items',
      {
        'status': status,
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [itemId],
    );
  }

  Future<void> updateOrderItemQty(int itemId, String qty) async {
    final db = await database;
    await db.update(
      'order_items',
      {
        'qty': qty.trim(),
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [itemId],
    );
  }

  Future<void> deleteOrderItem(int itemId) async {
    final db = await database;
    await db.delete('order_items', where: 'id = ?', whereArgs: [itemId]);
  }
}
