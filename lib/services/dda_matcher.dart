import 'package:sqflite/sqflite.dart';

import '../models/models.dart';
import '../utils/text_normalizer.dart';
import 'database_helper.dart';

/// Local DDA-first matching engine.
/// Matches a scanned line against SQLite `medicines` (USER_CONFIRMED + DDA)
/// using normalized brand name, strength, and generic API, then resolves the
/// manufacturer via canonical aliases.
class DdaMatcher {
  DdaMatcher(this._dbHelper);

  final DatabaseHelper _dbHelper;

  Future<DdaMatchResult> match(ScannedLineInput line) async {
    final rawBrand = line.medicineName.trim();
    if (rawBrand.isEmpty) {
      return const DdaMatchResult(matchStatus: 'unassigned');
    }

    final db = await _dbHelper.database;
    final cleanBrand = TextNormalizer.norm(rawBrand);
    final strippedBrand = TextNormalizer.stripFormNoise(rawBrand);
    final targetNumbers = TextNormalizer.strengthNumbers(
      line.strength.isNotEmpty ? line.strength : line.rawText,
    );
    final firstToken = strippedBrand.split(' ').firstWhere(
          (t) => t.length >= 2,
          orElse: () => cleanBrand,
        );

    final candidateRows = await _fetchCandidates(
      db,
      cleanBrand,
      strippedBrand,
      firstToken,
    );

    if (candidateRows.isEmpty) {
      // Fallback: if Vision AI suggested a manufacturer that resolves in our alias table,
      // keep item in Unassigned or Ambiguous? Keep in 'unassigned' so pharmacist verifies!
      return const DdaMatchResult(matchStatus: 'unassigned');
    }

    final scored = <MatchCandidate>[];
    for (final row in candidateRows) {
      final med = MedicineRecord.fromMap(row);
      final score = _scoreCandidate(
        med,
        cleanBrand,
        strippedBrand,
        line.strength,
        targetNumbers,
        line.suggestedManufacturer,
      );
      if (score >= 0.48) {
        scored.add(MatchCandidate(medicine: med, score: score));
      }
    }

    if (scored.isEmpty) {
      return const DdaMatchResult(matchStatus: 'unassigned');
    }

    scored.sort((a, b) => b.score.compareTo(a.score));
    final topCandidates = scored.take(6).toList();
    final best = topCandidates.first;

    // Resolve manufacturer ID via alias table if missing on row
    int? bestMfrId = best.medicine.manufacturerId;
    String bestMfrName = best.medicine.manufacturerName;
    if (bestMfrId == null && bestMfrName.isNotEmpty) {
      final resolved = await _dbHelper.resolveManufacturerByName(bestMfrName);
      if (resolved != null) {
        bestMfrId = resolved.id;
        bestMfrName = resolved.name;
      }
    }

    // Check if multiple distinct manufacturers compete closely
    final closeCompetitors = topCandidates.where((c) => best.score - c.score <= 0.08).toList();
    final distinctMfrs = closeCompetitors
        .map((c) => TextNormalizer.manufacturerCanonicalKey(c.medicine.manufacturerName))
        .toSet();

    final isConfident = best.score >= 0.80 && distinctMfrs.length == 1 && bestMfrId != null;
    final isAmbiguous = best.score >= 0.56 && (!isConfident);

    if (isConfident) {
      return DdaMatchResult(
        matchStatus: 'matched',
        bestMatch: best.medicine,
        resolvedManufacturerId: bestMfrId,
        resolvedManufacturerName: bestMfrName,
        candidates: topCandidates,
      );
    }

    if (isAmbiguous) {
      return DdaMatchResult(
        matchStatus: 'ambiguous',
        bestMatch: best.medicine,
        resolvedManufacturerId: bestMfrId,
        resolvedManufacturerName: bestMfrName,
        candidates: topCandidates,
      );
    }

    return DdaMatchResult(
      matchStatus: 'unassigned',
      bestMatch: best.medicine,
      resolvedManufacturerId: bestMfrId,
      resolvedManufacturerName: bestMfrName,
      candidates: topCandidates,
    );
  }

  Future<List<Map<String, Object?>>> _fetchCandidates(
    Database db,
    String cleanBrand,
    String strippedBrand,
    String firstToken,
  ) async {
    final prefix3 = firstToken.length >= 3 ? firstToken.substring(0, 3) : firstToken;
    final rows = await db.rawQuery('''
      SELECT * FROM medicines
      WHERE norm_brand = ?
         OR norm_brand = ?
         OR norm_brand LIKE ?
         OR norm_brand LIKE ?
         OR norm_generic LIKE ?
      ORDER BY
        CASE
          WHEN source_status = 'USER_CONFIRMED' THEN 0
          WHEN norm_brand = ? THEN 1
          WHEN norm_brand LIKE ? THEN 2
          ELSE 3
        END
      LIMIT 120
    ''', [
      cleanBrand,
      strippedBrand,
      '$firstToken%',
      '$prefix3%',
      '%$firstToken%',
      cleanBrand,
      '$cleanBrand%',
    ]);
    return rows;
  }

  double _scoreCandidate(
    MedicineRecord med,
    String cleanBrand,
    String strippedBrand,
    String targetStrength,
    Set<String> targetNumbers,
    String suggestedMfr,
  ) {
    final brandSim = TextNormalizer.similarity(strippedBrand, med.brandName);
    final rawBrandSim = TextNormalizer.similarity(cleanBrand, med.brandName);
    final tokenSim = TextNormalizer.tokenOverlap(strippedBrand, med.brandName);
    final normMedBrand = TextNormalizer.norm(med.brandName);

    double nameScore = [brandSim, rawBrandSim, (brandSim * 0.7 + tokenSim * 0.3)].reduce(
      (a, b) => a > b ? a : b,
    );

    if (normMedBrand == cleanBrand || normMedBrand == strippedBrand) {
      nameScore = 1.0;
    } else if (normMedBrand.startsWith('$strippedBrand ') ||
        normMedBrand.startsWith('$cleanBrand ')) {
      nameScore = nameScore < 0.88 ? 0.88 : nameScore;
    }

    // Small bonus if generic API directly matches when brand similarity is low
    if (nameScore < 0.6 && med.genericApi.isNotEmpty) {
      final genSim = TextNormalizer.similarity(strippedBrand, med.genericApi);
      if (genSim > nameScore) nameScore = genSim * 0.85;
    }

    // Strength agreement score
    double strengthScore = 0.0;
    if (targetNumbers.isNotEmpty) {
      final medNums = TextNormalizer.strengthNumbers('${med.strength} ${med.brandName}');
      if (medNums.isNotEmpty) {
        final hits = targetNumbers.intersection(medNums).length;
        if (hits == targetNumbers.length) {
          strengthScore = 0.14;
        } else if (hits > 0) {
          strengthScore = 0.05;
        } else {
          strengthScore = -0.15;
        }
      }
    }

    // Small bonus for exact Save-on-Confirm user entries
    final userBonus = med.sourceStatus == 'USER_CONFIRMED' ? 0.08 : 0.0;

    // Gentle bonus if Vision AI's suggested manufacturer aligns
    double mfrBonus = 0.0;
    if (suggestedMfr.trim().isNotEmpty) {
      final sKey = TextNormalizer.manufacturerCanonicalKey(suggestedMfr);
      final mKey = TextNormalizer.manufacturerCanonicalKey(med.manufacturerName);
      if (sKey.isNotEmpty && (mKey.contains(sKey) || sKey.contains(mKey))) {
        mfrBonus = 0.06;
      }
    }

    return (nameScore + strengthScore + userBonus + mfrBonus).clamp(0.0, 1.0);
  }
}
