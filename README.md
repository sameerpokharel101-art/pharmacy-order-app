# Pharmacy Order Router (Android / Flutter)

Offline-first Android app for daily pharmacy medicine order management focused strictly on:

**Handwritten Order Copy → Medicine → Manufacturer (Nepal DDA) → Priority Supplier Call Lists**

> No prices, rates, margins, discounts, or billing features are included.

## Features Implemented

### 1. Nepal DDA Data Extraction Pipeline (`scripts/extract_dda.py`)
- Resumable, rate-limited, pure-Python-stdlib scraper for `https://dams.dda.gov.np/manLogin/publicInfo1`
- Saves per-prefix checkpoints (`scripts/.checkpoints/dda_checkpoint.json`)
- Deduplicates rows, normalizes manufacturer names (separating importer vs. true manufacturer for imported drugs), and strips all MRP/NPR fields
- Bundled output: `assets/data/dda_medicines.csv`
  - **Columns:** `brand_name,strength,form,generic_api,manufacturer_name,source_status`
  - **Rows extracted:** 21,431 deduplicated records (21,621 raw) across 560 unique manufacturers

Re-run or resume anytime:
```bash
python3 scripts/extract_dda.py --delay 1.2
# Force a fresh extraction:
python3 scripts/extract_dda.py --fresh --delay 1.2
```

### 2. Pre-loaded Supplier & Manufacturer Routing Rules (`assets/data/seed_suppliers.json`)
- All **16 suppliers** and their mapped companies pre-loaded into local SQLite on first launch (with shorthand alias table for DDA matching)
- Initial priority rules (all manually editable anytime):
  - **Global Default #1 Priority:** `Shrijana`
  - **Pharmonics Pharma:** 1st → `Sarang Pharma`
  - **Intas:** 1st → `Babina Pharma Pvt. Ltd.` | 2nd → `Asia Pharma Link`
  - **Sun Pharma:** 1st → `Babina Pharma Pvt. Ltd.` | 2nd → `Himshree Pharma Pvt. Ltd.`
- **3-Tier Priority System:**
  1. **Order-Level Override (Today Only)** — one-time swap for today's copy
  2. **Manufacturer Settlement (Permanent)** — 1st / 2nd / 3rd supplier dropdowns & swap button
  3. **Global Default Fallback** — fallback supplier (seeded as `Shrijana`)

### 3. Screens
1. **Home / Scan:** Today's counts, Capture Copy (Camera), Upload Photo (Gallery), Manual Quick-Add (offline DDA search), Test Sample Copy, Recent Orders
2. **Scan Review:** Photo thumbnail, pluggable Vision AI API analyzer (`[{ raw_text, medicine_name, strength, qty, suggested_manufacturer }]`), Paste JSON, Sample loader, pinned **Unassigned Queue** at top, and **Save-on-Confirm** permanent manufacturer storage
3. **By Manufacturer:** Groups today's medicines by company with 1st/2nd/3rd supplier dropdowns, Tap-to-Swap 1st↔2nd, **Permanent vs. Today Only** toggle, and **Reset to Saved Default**
4. **Supplier Call Lists:** Priority 1 supplier tabs first; each row has **Ordered** and **Not Available → Move to Next Priority** (cascading 1st → 2nd → 3rd with Undo); plus **Copy**, **Share**, and **Print (PDF)**
5. **Settings & Data:** Global Default #1 Supplier, full Supplier & Manufacturer Manager (add/edit/remove suppliers, link/unlink companies, manage aliases), **Import / Replace DDA CSV** (with column mapping + merge/replace), and Vision AI API configuration (Gemini or OpenAI-compatible/custom proxy)

## Run & Test

```bash
cd pharmacy_order_app
flutter pub get
flutter analyze
flutter test
flutter run
```

## Build Android APK

### Debug APK (fast local install/testing)
```bash
flutter build apk --debug
# Output: build/app/outputs/flutter-apk/app-debug.apk
```

### Release APK (recommended for counter phone)
```bash
flutter build apk --release
# Output: build/app/outputs/flutter-apk/app-release.apk
```

### Smaller per-ABI Release APKs
```bash
flutter build apk --release --split-per-abi
```

Install directly onto a connected Android phone:
```bash
adb install build/app/outputs/flutter-apk/app-release.apk
```
