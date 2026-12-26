import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../models/models.dart';

/// Pluggable Vision AI Analyzer slot.
///
/// Strict JSON output contract:
/// `[{ raw_text, medicine_name, strength, qty, suggested_manufacturer }]`
///
/// Supports:
/// - Gemini multimodal REST API (user supplies API key in Settings — never hardcoded)
/// - OpenAI-compatible Vision API / custom backend proxy URL
/// - Manual JSON paste / sample copy loader for immediate testing without a key
class VisionAiService {
  static const String extractionPrompt = '''
You are reading a photo of a handwritten pharmacy medicine order list written in a clean notebook copy.
Extract every medicine line carefully.
Return ONLY a strict JSON array with no markdown, no explanation, and no extra text.
Each element MUST have exactly these string keys:
- "raw_text": the exact text read from that line
- "medicine_name": brand or generic name without strength/qty
- "strength": e.g. "500mg", "625mg", "40mg", "100ml", or ""
- "qty": e.g. "5 strip", "2 bottle", "10 tab", "3 box", or ""
- "suggested_manufacturer": manufacturer name if written, otherwise ""

Do NOT include prices, rates, MRP, discounts, or totals.
''';

  Future<List<ScannedLineInput>> analyzeImage({
    required String imagePath,
    required VisionConfig config,
  }) async {
    if (!config.isConfigured) {
      throw StateError(
        'Vision AI API is not configured yet. Add your API key or endpoint in Settings, or use "Load Sample Copy" / "Paste JSON" below.',
      );
    }

    final bytes = await File(imagePath).readAsBytes();
    final base64Image = base64Encode(bytes);
    final mimeType = _detectMimeType(imagePath);

    if (config.provider == 'gemini') {
      return _callGemini(
        base64Image: base64Image,
        mimeType: mimeType,
        config: config,
      );
    }
    return _callOpenAiCompatible(
      base64Image: base64Image,
      mimeType: mimeType,
      config: config,
    );
  }

  Future<List<ScannedLineInput>> _callGemini({
    required String base64Image,
    required String mimeType,
    required VisionConfig config,
  }) async {
    final model = config.model.trim().isEmpty ? 'gemini-2.5-flash' : config.model.trim();
    final endpoint = config.endpoint.trim().isNotEmpty
        ? config.endpoint.trim()
        : 'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=${Uri.encodeQueryComponent(config.apiKey.trim())}';

    final uri = Uri.parse(endpoint);
    final headers = <String, String>{'Content-Type': 'application/json'};
    if (config.endpoint.trim().isNotEmpty && config.apiKey.trim().isNotEmpty) {
      headers['x-goog-api-key'] = config.apiKey.trim();
    }

    final body = jsonEncode({
      'contents': [
        {
          'parts': [
            {'text': extractionPrompt},
            {
              'inline_data': {
                'mime_type': mimeType,
                'data': base64Image,
              },
            },
          ],
        },
      ],
      'generationConfig': {
        'responseMimeType': 'application/json',
        'temperature': 0.0,
      },
    });

    final resp = await http.post(uri, headers: headers, body: body).timeout(
          const Duration(seconds: 45),
        );
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw HttpException(
        'Vision API returned HTTP ${resp.statusCode}: ${resp.body.substring(0, resp.body.length.clamp(0, 220))}',
      );
    }

    final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
    final candidates = decoded['candidates'] as List<dynamic>?;
    if (candidates == null || candidates.isEmpty) {
      throw const FormatException('No candidates returned by Vision API.');
    }
    final content = (candidates.first as Map<String, dynamic>)['content'] as Map<String, dynamic>;
    final parts = content['parts'] as List<dynamic>;
    final text = parts
        .map((p) => (p as Map<String, dynamic>)['text']?.toString() ?? '')
        .join('\n');
    return parseStrictJson(text);
  }

  Future<List<ScannedLineInput>> _callOpenAiCompatible({
    required String base64Image,
    required String mimeType,
    required VisionConfig config,
  }) async {
    final endpoint = config.endpoint.trim().isNotEmpty
        ? config.endpoint.trim()
        : 'https://api.openai.com/v1/chat/completions';
    final model = config.model.trim().isEmpty ? 'gpt-4o-mini' : config.model.trim();

    final headers = <String, String>{'Content-Type': 'application/json'};
    if (config.apiKey.trim().isNotEmpty) {
      headers['Authorization'] = 'Bearer ${config.apiKey.trim()}';
    }

    final body = jsonEncode({
      'model': model,
      'temperature': 0.0,
      'messages': [
        {
          'role': 'user',
          'content': [
            {'type': 'text', 'text': extractionPrompt},
            {
              'type': 'image_url',
              'image_url': {'url': 'data:$mimeType;base64,$base64Image'},
            },
          ],
        },
      ],
    });

    final resp = await http.post(Uri.parse(endpoint), headers: headers, body: body).timeout(
          const Duration(seconds: 45),
        );
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw HttpException(
        'Vision API returned HTTP ${resp.statusCode}: ${resp.body.substring(0, resp.body.length.clamp(0, 220))}',
      );
    }

    final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
    final choices = decoded['choices'] as List<dynamic>?;
    if (choices == null || choices.isEmpty) {
      throw const FormatException('No choices returned by Vision API.');
    }
    final msg = (choices.first as Map<String, dynamic>)['message'] as Map<String, dynamic>;
    return parseStrictJson((msg['content'] ?? '').toString());
  }

  /// Parses strict JSON array returned by Vision AI (stripping accidental ```json fences).
  List<ScannedLineInput> parseStrictJson(String rawText) {
    var cleaned = rawText.trim();
    if (cleaned.startsWith('```')) {
      cleaned = cleaned
          .replaceFirst(RegExp(r'^```(?:json)?\s*', caseSensitive: false), '')
          .replaceFirst(RegExp(r'\s*```$'), '')
          .trim();
    }
    final startIdx = cleaned.indexOf('[');
    final endIdx = cleaned.lastIndexOf(']');
    if (startIdx >= 0 && endIdx > startIdx) {
      cleaned = cleaned.substring(startIdx, endIdx + 1);
    }
    final decoded = jsonDecode(cleaned);
    if (decoded is! List) {
      throw const FormatException('Expected a JSON array of scanned medicine items.');
    }
    return decoded
        .whereType<Map<String, dynamic>>()
        .map(ScannedLineInput.fromJson)
        .where((line) => line.medicineName.isNotEmpty || line.rawText.isNotEmpty)
        .toList();
  }

  /// Built-in sample copy JSON to test Scan Review -> Matching -> Grouping -> Call Lists.
  List<ScannedLineInput> sampleCopyLines() {
    return const [
      ScannedLineInput(
        rawText: 'Pantop 40 - 10 strip',
        medicineName: 'PANTOP',
        strength: '40mg',
        qty: '10 strip',
      ),
      ScannedLineInput(
        rawText: 'Pantop D - 5 strip',
        medicineName: 'PANTOP-D',
        strength: '40+30mg',
        qty: '5 strip',
      ),
      ScannedLineInput(
        rawText: 'Pantopren 40 - 6 strip',
        medicineName: 'PANTOPREN 40',
        strength: '40mg',
        qty: '6 strip',
      ),
      ScannedLineInput(
        rawText: 'Amox-CTL 500 - 4 strip',
        medicineName: 'AMOX-CTL',
        strength: '500mg',
        qty: '4 strip',
      ),
      ScannedLineInput(
        rawText: 'UnlistedMedX 10mg - 2 box',
        medicineName: 'UnlistedMedX',
        strength: '10mg',
        qty: '2 box',
      ),
    ];
  }

  String _detectMimeType(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    return 'image/jpeg';
  }
}
