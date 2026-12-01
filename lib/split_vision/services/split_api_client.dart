import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../models/split_models.dart';

/// Resultado de la extracción OCR devuelta por el backend NestJS (Tesseract).
class OcrExtractionResult {
  const OcrExtractionResult({
    required this.items,
    this.merchant,
    this.error,
  });

  final List<SplitItem> items;
  final String? merchant;
  final String? error;

  bool get isSuccess => error == null;
}

/// Cliente HTTP liviano (basado en `dart:io` nativo, sin dependencias extra)
/// para conectar la app Android con el backend NestJS de SplitVision.
class SplitApiClient {
  SplitApiClient._();

  static final SplitApiClient instance = SplitApiClient._();

  static const _timeout = Duration(seconds: 12);

  String _normalize(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return '';
    final clean = trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
    if (!clean.startsWith('http://') && !clean.startsWith('https://')) {
      final isLocal = clean.startsWith('localhost') ||
          clean.startsWith('127.') ||
          clean.startsWith('10.') ||
          clean.startsWith('192.168.') ||
          clean.startsWith('172.');
      return isLocal ? 'http://$clean' : 'https://$clean';
    }
    return clean;
  }

  String _mimeTypeFor(String filePath) {
    final ext = p.extension(filePath).toLowerCase();
    if (ext == '.png') return 'image/png';
    if (ext == '.webp') return 'image/webp';
    return 'image/jpeg';
  }

  String _extractErrorMessage(String body, int statusCode) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final err = decoded['error'];
        if (err is Map<String, dynamic> && err['message'] is String) {
          return err['message'] as String;
        }
        if (decoded['message'] is String) {
          return decoded['message'] as String;
        }
      }
    } catch (_) {}
    return 'El servidor respondió con código $statusCode.';
  }

  /// Verifica si el servidor backend (Render, Railway, Ngrok) está respondiendo.
  Future<bool> checkHealth(String rawBaseUrl) async {
    final baseUrl = _normalize(rawBaseUrl);
    if (baseUrl.isEmpty) return false;

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final uri = Uri.parse('$baseUrl/api/health');
      final request = await client.getUrl(uri).timeout(_timeout);
      final response = await request.close().timeout(_timeout);
      if (response.statusCode >= 200 && response.statusCode < 400) {
        return true;
      }
      // Fallback al endpoint raíz de métricas o API
      final fallbackUri = Uri.parse('$baseUrl/api/admin/metrics/summary');
      final req2 = await client.getUrl(fallbackUri).timeout(_timeout);
      final res2 = await req2.close().timeout(_timeout);
      return res2.statusCode >= 200 && res2.statusCode < 400;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  /// Envía la foto real de la boleta al Worker de Tesseract OCR del backend.
  Future<OcrExtractionResult> uploadReceiptForOcr({
    required String rawBaseUrl,
    required String filePath,
  }) async {
    final baseUrl = _normalize(rawBaseUrl);
    if (baseUrl.isEmpty) {
      return const OcrExtractionResult(
        items: [],
        error: 'Configura primero la URL del servidor para usar el escáner OCR.',
      );
    }

    final file = File(filePath);
    if (!await file.exists()) {
      return const OcrExtractionResult(
        items: [],
        error: 'No se encontró la imagen seleccionada.',
      );
    }

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final uri = Uri.parse('$baseUrl/api/receipts/upload');
      final boundary = '----SplitVisionBoundary${const Uuid().v4()}';
      final request = await client.postUrl(uri).timeout(_timeout);
      request.headers.set(
        HttpHeaders.contentTypeHeader,
        'multipart/form-data; boundary=$boundary',
      );

      final filename = p.basename(filePath);
      final mimeType = _mimeTypeFor(filePath);
      final bytes = await file.readAsBytes();

      final headerPart = utf8.encode(
        '--$boundary\r\n'
        'Content-Disposition: form-data; name="file"; filename="$filename"\r\n'
        'Content-Type: $mimeType\r\n\r\n',
      );
      final footerPart = utf8.encode('\r\n--$boundary--\r\n');

      request.contentLength =
          headerPart.length + bytes.length + footerPart.length;
      request.add(headerPart);
      request.add(bytes);
      request.add(footerPart);

      final response = await request.close().timeout(
        const Duration(seconds: 45),
      );
      final body = await response.transform(utf8.decoder).join();

      if (response.statusCode < 200 || response.statusCode >= 300) {
        return OcrExtractionResult(
          items: const [],
          error: _extractErrorMessage(body, response.statusCode),
        );
      }

      final decoded = jsonDecode(body);
      final rawItems = (decoded is Map<String, dynamic>
              ? (decoded['items'] as List<dynamic>?)
              : null) ??
          const [];
      final merchant = decoded is Map<String, dynamic>
          ? decoded['merchant'] as String?
          : null;

      const uuid = Uuid();
      final parsedItems = <SplitItem>[];
      for (final raw in rawItems) {
        if (raw is! Map<String, dynamic>) continue;
        final name = (raw['name'] ?? raw['description'] ?? 'Ítem').toString();
        final qty = (raw['quantity'] as num?)?.toInt() ?? 1;
        final price = (raw['unitPrice'] as num?)?.toDouble() ??
            (raw['price'] as num?)?.toDouble() ??
            0.0;
        if (price > 0) {
          parsedItems.add(
            SplitItem(
              id: uuid.v4(),
              name: name,
              quantity: qty <= 0 ? 1 : qty,
              unitPrice: price,
              assignedParticipantIds: const [],
            ),
          );
        }
      }

      return OcrExtractionResult(items: parsedItems, merchant: merchant);
    } catch (e) {
      return OcrExtractionResult(
        items: const [],
        error: 'No se pudo conectar con el servidor OCR: $e',
      );
    } finally {
      client.close(force: true);
    }
  }

  /// Sincroniza una cuenta compartida con el servidor para que amigos se unan.
  Future<bool> syncSession({
    required String rawBaseUrl,
    required SplitSession session,
  }) async {
    final baseUrl = _normalize(rawBaseUrl);
    if (baseUrl.isEmpty) return false;

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final uri = Uri.parse('$baseUrl/api/reparto/sync');
      final request = await client.postUrl(uri).timeout(_timeout);
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(session.toDbMap()));
      final response = await request.close().timeout(_timeout);
      return response.statusCode >= 200 && response.statusCode < 300;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  /// Descarga una cuenta compartida desde el servidor usando su código de sala.
  Future<SplitSession?> fetchSharedSession({
    required String rawBaseUrl,
    required String code,
  }) async {
    final baseUrl = _normalize(rawBaseUrl);
    if (baseUrl.isEmpty || code.trim().isEmpty) return null;

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final uri = Uri.parse('$baseUrl/api/reparto/join/${code.trim()}');
      final request = await client.getUrl(uri).timeout(_timeout);
      final response = await request.close().timeout(_timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) return null;

      final body = await response.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        return SplitSession.fromDbMap(decoded);
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }
}
