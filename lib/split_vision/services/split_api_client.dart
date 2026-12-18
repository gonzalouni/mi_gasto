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

class SplitAuthSession {
  const SplitAuthSession({
    required this.username,
    required this.sid,
    required this.csrf,
    this.dni,
    this.phone,
  });

  final String username;
  final String sid;
  final String csrf;
  final String? dni;
  final String? phone;

  Map<String, dynamic> toJson() => {
        'username': username,
        'sid': sid,
        'csrf': csrf,
        'dni': dni,
        'phone': phone,
      };

  static SplitAuthSession? fromJsonString(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final map = jsonDecode(raw);
      if (map is! Map<String, dynamic>) return null;
      final username = (map['username'] as String? ?? '').trim();
      final sid = (map['sid'] as String? ?? '').trim();
      final csrf = (map['csrf'] as String? ?? '').trim();
      if (username.isEmpty || sid.isEmpty || csrf.isEmpty) return null;
      return SplitAuthSession(
        username: username,
        sid: sid,
        csrf: csrf,
        dni: map['dni'] as String?,
        phone: map['phone'] as String?,
      );
    } catch (_) {
      return null;
    }
  }
}

class VoucherOcrResult {
  const VoucherOcrResult({
    this.wallet = 'YAPE',
    this.amount,
    this.operationCode,
    this.dateText,
    this.recipient,
    this.imageHash,
    this.isDuplicate = false,
    this.duplicateReason,
    this.amountMatches = false,
    this.verified = false,
    this.error,
  });

  final String wallet;
  final double? amount;
  final String? operationCode;
  final String? dateText;
  final String? recipient;
  final String? imageHash;
  final bool isDuplicate;
  final String? duplicateReason;
  final bool amountMatches;
  final bool verified;
  final String? error;

  bool get isSuccess => error == null;
}

class SplitAuthResult {
  const SplitAuthResult({this.session, this.error});

  final SplitAuthSession? session;
  final String? error;

  bool get isSuccess => session != null && error == null;
}

class CloudParticipantInfo {
  const CloudParticipantInfo({
    required this.username,
    this.id,
    this.phone,
    this.hasQr = false,
  });

  final String username;
  final String? id;
  final String? phone;
  final bool hasQr;
}

class CloudEventSummary {
  const CloudEventSummary({
    required this.id,
    required this.name,
    required this.createdAt,
    required this.participants,
    required this.participantDetails,
    required this.netCents,
    this.joinCode,
  });

  final String id;
  final String name;
  final DateTime createdAt;
  final List<String> participants;
  final List<CloudParticipantInfo> participantDetails;
  final int netCents;
  final String? joinCode;

  factory CloudEventSummary.fromJson(Map<String, dynamic> json) {
    final details = <CloudParticipantInfo>[];
    final list = <String>[];

    final rawDetails = json['participantDetails'];
    if (rawDetails is List) {
      for (final p in rawDetails) {
        if (p is Map && p['username'] is String) {
          final uname = (p['username'] as String).trim();
          if (uname.isNotEmpty) {
            list.add(uname);
            details.add(
              CloudParticipantInfo(
                username: uname,
                id: (p['id'] as String?)?.trim(),
                phone: (p['phone'] as String?)?.trim(),
                hasQr: p['hasQr'] == true,
              ),
            );
          }
        }
      }
    }

    if (list.isEmpty) {
      final rawParticipants = json['participants'];
      if (rawParticipants is List) {
        for (final p in rawParticipants) {
          if (p is String && p.trim().isNotEmpty) {
            list.add(p.trim());
            details.add(CloudParticipantInfo(username: p.trim()));
          } else if (p is Map && p['username'] is String) {
            final uname = (p['username'] as String).trim();
            list.add(uname);
            details.add(
              CloudParticipantInfo(
                username: uname,
                id: (p['id'] as String?)?.trim(),
                phone: (p['phone'] as String?)?.trim(),
                hasQr: p['hasQr'] == true,
              ),
            );
          }
        }
      }
    }

    return CloudEventSummary(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? 'Grupo').toString(),
      createdAt: DateTime.tryParse((json['createdAt'] ?? '').toString()) ??
          DateTime.now(),
      participants: list,
      participantDetails: details,
      netCents: (json['netCents'] as num?)?.toInt() ?? 0,
      joinCode: json['joinCode']?.toString(),
    );
  }
}

class UserSearchHit {
  const UserSearchHit({
    required this.id,
    required this.username,
    required this.displayName,
    this.phoneHint,
  });

  final String id;
  final String username;
  final String displayName;
  final String? phoneHint;

  factory UserSearchHit.fromJson(Map<String, dynamic> json) {
    final username = (json['username'] ?? '').toString();
    return UserSearchHit(
      id: (json['id'] ?? '').toString(),
      username: username,
      displayName: (json['displayName'] ?? username).toString(),
      phoneHint: json['phoneHint'] as String?,
    );
  }
}

class CloudInvitation {
  const CloudInvitation({
    required this.invitationId,
    required this.eventId,
    required this.eventName,
    required this.inviter,
  });

  final String invitationId;
  final String eventId;
  final String eventName;
  final String inviter;

  factory CloudInvitation.fromJson(Map<String, dynamic> json) {
    return CloudInvitation(
      invitationId: (json['invitationId'] ?? json['id'] ?? '').toString(),
      eventId: (json['eventId'] ?? '').toString(),
      eventName: (json['eventName'] ?? 'Grupo').toString(),
      inviter: (json['inviter'] ?? 'Usuario').toString(),
    );
  }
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

  String _extractSidCookie(HttpClientResponse response) {
    for (final c in response.cookies) {
      if (c.name == 'sid' && c.value.isNotEmpty) return c.value;
    }
    final setCookies = response.headers[HttpHeaders.setCookieHeader];
    if (setCookies != null) {
      for (final raw in setCookies) {
        final match = RegExp(r'(?:^|;\s*)sid=([^;]+)').firstMatch(raw);
        if (match != null && match.group(1) != null) {
          return match.group(1)!;
        }
      }
    }
    return '';
  }

  void _attachAuthHeaders(HttpClientRequest req, SplitAuthSession auth) {
    req.headers.set(HttpHeaders.cookieHeader, 'sid=${auth.sid}; csrf=${auth.csrf}');
    req.headers.set('x-csrf-token', auth.csrf);
  }

  Future<SplitAuthResult> login({
    required String rawBaseUrl,
    required String identifier,
    required String password,
  }) async {
    final baseUrl = _normalize(rawBaseUrl);
    if (baseUrl.isEmpty) {
      return const SplitAuthResult(error: 'Configura la URL del servidor.');
    }

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final uri = Uri.parse('$baseUrl/api/auth/login');
      final req = await client.postUrl(uri).timeout(_timeout);
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode({
        'identifier': identifier.trim(),
        'password': password,
      }));
      final res = await req.close().timeout(_timeout);
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return SplitAuthResult(error: _extractErrorMessage(body, res.statusCode));
      }
      final decoded = jsonDecode(body);
      final sid = _extractSidCookie(res);
      if (decoded is Map<String, dynamic> && sid.isNotEmpty) {
        return SplitAuthResult(
          session: SplitAuthSession(
            username: (decoded['username'] ?? identifier).toString(),
            sid: sid,
            csrf: (decoded['csrf'] ?? '').toString(),
            dni: RegExp(r'^\d{8}$').hasMatch(identifier.trim())
                ? identifier.trim()
                : null,
            phone: (decoded['phone'] as String?)?.trim(),
          ),
        );
      }
      return const SplitAuthResult(
        error: 'No se pudo obtener la sesión del servidor.',
      );
    } on SocketException {
      return const SplitAuthResult(
        error: 'No se pudo conectar con el servidor. Verifica tu conexión.',
      );
    } catch (_) {
      return const SplitAuthResult(
        error: 'Error inesperado al iniciar sesión.',
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<SplitAuthResult> register({
    required String rawBaseUrl,
    required String dni,
    required String phone,
    required String username,
    required String password,
  }) async {
    final baseUrl = _normalize(rawBaseUrl);
    if (baseUrl.isEmpty) {
      return const SplitAuthResult(error: 'Configura la URL del servidor.');
    }

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final uri = Uri.parse('$baseUrl/api/auth/register');
      final req = await client.postUrl(uri).timeout(_timeout);
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode({
        'dni': dni.trim(),
        'phone': phone.trim(),
        'username': username.trim(),
        'password': password,
      }));
      final res = await req.close().timeout(_timeout);
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return SplitAuthResult(error: _extractErrorMessage(body, res.statusCode));
      }
      final decoded = jsonDecode(body);
      final sid = _extractSidCookie(res);
      if (decoded is Map<String, dynamic> && sid.isNotEmpty) {
        return SplitAuthResult(
          session: SplitAuthSession(
            username: (decoded['username'] ?? username).toString(),
            sid: sid,
            csrf: (decoded['csrf'] ?? '').toString(),
            dni: dni.trim(),
            phone: phone.trim(),
          ),
        );
      }
      return const SplitAuthResult(
        error: 'No se pudo iniciar sesión tras el registro.',
      );
    } on SocketException {
      return const SplitAuthResult(
        error: 'No se pudo conectar con el servidor. Verifica tu conexión.',
      );
    } catch (_) {
      return const SplitAuthResult(
        error: 'Error inesperado al crear la cuenta.',
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<void> logout({
    required String rawBaseUrl,
    required SplitAuthSession auth,
  }) async {
    final baseUrl = _normalize(rawBaseUrl);
    if (baseUrl.isEmpty) return;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final req = await client
          .postUrl(Uri.parse('$baseUrl/api/auth/logout'))
          .timeout(_timeout);
      _attachAuthHeaders(req, auth);
      await req.close().timeout(_timeout);
    } catch (_) {
    } finally {
      client.close(force: true);
    }
  }

  Future<String?> deleteEvent({
    required String rawBaseUrl,
    required SplitAuthSession auth,
    required String eventId,
  }) async {
    final baseUrl = _normalize(rawBaseUrl);
    if (baseUrl.isEmpty) return 'Servidor no configurado.';
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client
          .deleteUrl(Uri.parse('$baseUrl/api/events/$eventId'))
          .timeout(_timeout);
      _attachAuthHeaders(req, auth);
      final res = await req.close().timeout(_timeout);
      if (res.statusCode >= 200 && res.statusCode < 300) return null;
      if (res.statusCode == 404) return null;
      final body = await res.transform(utf8.decoder).join();
      return _extractErrorMessage(body, res.statusCode);
    } on SocketException {
      return 'Sin conexión al servidor para eliminar la cuenta.';
    } catch (_) {
      return 'No se pudo eliminar la cuenta en el servidor.';
    } finally {
      client.close(force: true);
    }
  }

  Future<String?> updateProfilePhone({
    required String rawBaseUrl,
    required SplitAuthSession auth,
    required String phone,
  }) async {
    final baseUrl = _normalize(rawBaseUrl);
    if (baseUrl.isEmpty) return 'Servidor no configurado.';
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client
          .patchUrl(Uri.parse('$baseUrl/api/auth/profile'))
          .timeout(_timeout);
      req.headers.contentType = ContentType.json;
      _attachAuthHeaders(req, auth);
      req.write(jsonEncode({'phone': phone.trim()}));
      final res = await req.close().timeout(_timeout);
      if (res.statusCode >= 200 && res.statusCode < 300) return null;
      final body = await res.transform(utf8.decoder).join();
      return _extractErrorMessage(body, res.statusCode);
    } catch (_) {
      return 'No se pudo actualizar el teléfono en el servidor.';
    } finally {
      client.close(force: true);
    }
  }

  Future<({String? phone, bool hasQr})?> fetchMyProfile({
    required String rawBaseUrl,
    required SplitAuthSession auth,
  }) async {
    final baseUrl = _normalize(rawBaseUrl);
    if (baseUrl.isEmpty) return null;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client
          .getUrl(Uri.parse('$baseUrl/api/auth/me'))
          .timeout(_timeout);
      _attachAuthHeaders(req, auth);
      final res = await req.close().timeout(_timeout);
      if (res.statusCode < 200 || res.statusCode >= 300) return null;
      final body = await res.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        return (
          phone: (decoded['phone'] as String?)?.trim(),
          hasQr: decoded['hasQr'] == true,
        );
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<String?> uploadMyQr({
    required String rawBaseUrl,
    required SplitAuthSession auth,
    required List<int> bytes,
    required String filename,
  }) async {
    final baseUrl = _normalize(rawBaseUrl);
    if (baseUrl.isEmpty) return 'Servidor no configurado.';
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final boundary = '----SplitVisionQr${DateTime.now().millisecondsSinceEpoch}';
      final req = await client
          .postUrl(Uri.parse('$baseUrl/api/auth/me/qr'))
          .timeout(const Duration(seconds: 20));
      _attachAuthHeaders(req, auth);
      req.headers.set(
        HttpHeaders.contentTypeHeader,
        'multipart/form-data; boundary=$boundary',
      );
      final lower = filename.toLowerCase();
      final mime = lower.endsWith('.png')
          ? 'image/png'
          : lower.endsWith('.webp')
              ? 'image/webp'
              : 'image/jpeg';
      final header = utf8.encode(
        '--$boundary\r\n'
        'Content-Disposition: form-data; name="image"; filename="$filename"\r\n'
        'Content-Type: $mime\r\n\r\n',
      );
      final footer = utf8.encode('\r\n--$boundary--\r\n');
      req.add(header);
      req.add(bytes);
      req.add(footer);
      final res = await req.close().timeout(const Duration(seconds: 20));
      if (res.statusCode >= 200 && res.statusCode < 300) return null;
      final body = await res.transform(utf8.decoder).join();
      return _extractErrorMessage(body, res.statusCode);
    } catch (_) {
      return 'No se pudo subir tu QR de Yape.';
    } finally {
      client.close(force: true);
    }
  }

  Future<String?> deleteMyQr({
    required String rawBaseUrl,
    required SplitAuthSession auth,
  }) async {
    final baseUrl = _normalize(rawBaseUrl);
    if (baseUrl.isEmpty) return 'Servidor no configurado.';
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client
          .deleteUrl(Uri.parse('$baseUrl/api/auth/me/qr'))
          .timeout(_timeout);
      _attachAuthHeaders(req, auth);
      final res = await req.close().timeout(_timeout);
      if (res.statusCode >= 200 && res.statusCode < 300) return null;
      final body = await res.transform(utf8.decoder).join();
      return _extractErrorMessage(body, res.statusCode);
    } catch (_) {
      return 'No se pudo eliminar tu QR.';
    } finally {
      client.close(force: true);
    }
  }

  Future<List<int>?> fetchUserQrBytes({
    required String rawBaseUrl,
    required SplitAuthSession auth,
    required String userId,
  }) async {
    final baseUrl = _normalize(rawBaseUrl);
    if (baseUrl.isEmpty || userId.isEmpty) return null;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client
          .getUrl(Uri.parse('$baseUrl/api/auth/users/$userId/qr'))
          .timeout(_timeout);
      _attachAuthHeaders(req, auth);
      final res = await req.close().timeout(_timeout);
      if (res.statusCode < 200 || res.statusCode >= 300) return null;
      final chunks = <int>[];
      await for (final chunk in res) {
        chunks.addAll(chunk);
      }
      return chunks.isEmpty ? null : chunks;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<List<CloudEventSummary>> listEvents({
    required String rawBaseUrl,
    required SplitAuthSession auth,
  }) async {
    final baseUrl = _normalize(rawBaseUrl);
    if (baseUrl.isEmpty) return const [];
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client
          .getUrl(Uri.parse('$baseUrl/api/events'))
          .timeout(_timeout);
      _attachAuthHeaders(req, auth);
      final res = await req.close().timeout(_timeout);
      if (res.statusCode < 200 || res.statusCode >= 300) return const [];
      final body = await res.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is List) {
        return decoded
            .whereType<Map<String, dynamic>>()
            .map(CloudEventSummary.fromJson)
            .toList();
      }
      return const [];
    } catch (_) {
      return const [];
    } finally {
      client.close(force: true);
    }
  }

  Future<({String? eventId, String? joinCode, String? error})> createEvent({
    required String rawBaseUrl,
    required SplitAuthSession auth,
    required String name,
  }) async {
    final baseUrl = _normalize(rawBaseUrl);
    if (baseUrl.isEmpty) {
      return (eventId: null, joinCode: null, error: 'Servidor no configurado.');
    }
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client
          .postUrl(Uri.parse('$baseUrl/api/events'))
          .timeout(_timeout);
      req.headers.contentType = ContentType.json;
      _attachAuthHeaders(req, auth);
      req.write(jsonEncode({'name': name.trim()}));
      final res = await req.close().timeout(_timeout);
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return (
          eventId: null,
          joinCode: null,
          error: _extractErrorMessage(body, res.statusCode),
        );
      }
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic> && decoded['id'] != null) {
        return (
          eventId: decoded['id'].toString(),
          joinCode: decoded['joinCode']?.toString(),
          error: null,
        );
      }
      return (
        eventId: null,
        joinCode: null,
        error: 'Respuesta inesperada al crear grupo.',
      );
    } catch (_) {
      return (
        eventId: null,
        joinCode: null,
        error: 'Error de conexión al crear el grupo.',
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<({String? eventId, String? name, String? error})> joinEventByCode({
    required String rawBaseUrl,
    required SplitAuthSession auth,
    required String code,
  }) async {
    final baseUrl = _normalize(rawBaseUrl);
    if (baseUrl.isEmpty) {
      return (eventId: null, name: null, error: 'Servidor no configurado.');
    }
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client
          .postUrl(Uri.parse('$baseUrl/api/events/join-by-code'))
          .timeout(_timeout);
      req.headers.contentType = ContentType.json;
      _attachAuthHeaders(req, auth);
      req.write(jsonEncode({'code': code.trim().toUpperCase()}));
      final res = await req.close().timeout(_timeout);
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return (
          eventId: null,
          name: null,
          error: _extractErrorMessage(body, res.statusCode),
        );
      }
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic> && decoded['id'] != null) {
        return (
          eventId: decoded['id'].toString(),
          name: decoded['name']?.toString(),
          error: null,
        );
      }
      return (
        eventId: null,
        name: null,
        error: 'No se pudo unir al grupo.',
      );
    } catch (_) {
      return (
        eventId: null,
        name: null,
        error: 'Error de conexión al buscar el grupo.',
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<List<UserSearchHit>> searchUsers({
    required String rawBaseUrl,
    required SplitAuthSession auth,
    required String query,
  }) async {
    final baseUrl = _normalize(rawBaseUrl);
    final q = query.trim();
    if (baseUrl.isEmpty || q.length < 2) return const [];
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final uri = Uri.parse(
        '$baseUrl/api/users/search?q=${Uri.encodeQueryComponent(q)}',
      );
      final req = await client.getUrl(uri).timeout(_timeout);
      _attachAuthHeaders(req, auth);
      final res = await req.close().timeout(_timeout);
      if (res.statusCode < 200 || res.statusCode >= 300) return const [];
      final body = await res.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is List) {
        return decoded
            .whereType<Map<String, dynamic>>()
            .map(UserSearchHit.fromJson)
            .toList();
      }
      return const [];
    } catch (_) {
      return const [];
    } finally {
      client.close(force: true);
    }
  }

  Future<String?> inviteToEvent({
    required String rawBaseUrl,
    required SplitAuthSession auth,
    required String eventId,
    required String query,
  }) async {
    final baseUrl = _normalize(rawBaseUrl);
    if (baseUrl.isEmpty) return 'Servidor no configurado.';
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client
          .postUrl(Uri.parse('$baseUrl/api/events/$eventId/invitations'))
          .timeout(_timeout);
      req.headers.contentType = ContentType.json;
      _attachAuthHeaders(req, auth);
      req.write(jsonEncode({'query': query.trim()}));
      final res = await req.close().timeout(_timeout);
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode >= 200 && res.statusCode < 300) return null;
      return _extractErrorMessage(body, res.statusCode);
    } catch (_) {
      return 'No se pudo enviar la invitación.';
    } finally {
      client.close(force: true);
    }
  }

  Future<List<CloudInvitation>> listInvitations({
    required String rawBaseUrl,
    required SplitAuthSession auth,
  }) async {
    final baseUrl = _normalize(rawBaseUrl);
    if (baseUrl.isEmpty) return const [];
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client
          .getUrl(Uri.parse('$baseUrl/api/invitations'))
          .timeout(_timeout);
      _attachAuthHeaders(req, auth);
      final res = await req.close().timeout(_timeout);
      if (res.statusCode < 200 || res.statusCode >= 300) return const [];
      final body = await res.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is List) {
        return decoded
            .whereType<Map<String, dynamic>>()
            .map(CloudInvitation.fromJson)
            .toList();
      }
      return const [];
    } catch (_) {
      return const [];
    } finally {
      client.close(force: true);
    }
  }

  Future<bool> respondInvitation({
    required String rawBaseUrl,
    required SplitAuthSession auth,
    required String invitationId,
    required bool accept,
  }) async {
    final baseUrl = _normalize(rawBaseUrl);
    if (baseUrl.isEmpty) return false;
    final action = accept ? 'accept' : 'reject';
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client
          .postUrl(Uri.parse('$baseUrl/api/invitations/$invitationId/$action'))
          .timeout(_timeout);
      _attachAuthHeaders(req, auth);
      final res = await req.close().timeout(_timeout);
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  Future<VoucherOcrResult> scanPaymentVoucher({
    required String rawBaseUrl,
    required String filePath,
    double? expectedAmount,
  }) async {
    final baseUrl = _normalize(rawBaseUrl);
    if (baseUrl.isEmpty) {
      return const VoucherOcrResult(
        error: 'Configura primero la URL del servidor.',
      );
    }

    final file = File(filePath);
    if (!await file.exists()) {
      return const VoucherOcrResult(
        error: 'No se encontró la captura seleccionada.',
      );
    }

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final uri = Uri.parse('$baseUrl/api/payments/ocr-voucher');
      final boundary = '----SplitVisionVoucher${const Uuid().v4()}';
      final request = await client
          .postUrl(uri)
          .timeout(const Duration(seconds: 25));
      request.headers.set(
        HttpHeaders.contentTypeHeader,
        'multipart/form-data; boundary=$boundary',
      );

      final filename = p.basename(filePath);
      final mimeType = _mimeTypeFor(filePath);
      final bytes = await file.readAsBytes();

      final parts = <List<int>>[];
      if (expectedAmount != null && expectedAmount > 0) {
        parts.add(
          utf8.encode(
            '--$boundary\r\n'
            'Content-Disposition: form-data; name="expectedAmount"\r\n\r\n'
            '${expectedAmount.toStringAsFixed(2)}\r\n',
          ),
        );
      }
      parts.add(
        utf8.encode(
          '--$boundary\r\n'
          'Content-Disposition: form-data; name="file"; filename="$filename"\r\n'
          'Content-Type: $mimeType\r\n\r\n',
        ),
      );
      parts.add(bytes);
      parts.add(utf8.encode('\r\n--$boundary--\r\n'));

      request.contentLength =
          parts.fold<int>(0, (sum, part) => sum + part.length);
      for (final part in parts) {
        request.add(part);
      }

      final response = await request.close().timeout(
            const Duration(seconds: 30),
          );
      final body = await response.transform(utf8.decoder).join();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return VoucherOcrResult(
          error: _extractErrorMessage(body, response.statusCode),
        );
      }

      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        return const VoucherOcrResult(
          error: 'Respuesta inesperada del servidor OCR.',
        );
      }

      return VoucherOcrResult(
        wallet: (decoded['wallet'] ?? 'YAPE').toString(),
        amount: (decoded['amount'] as num?)?.toDouble(),
        operationCode: decoded['operationCode'] as String?,
        dateText: decoded['dateText'] as String?,
        recipient: decoded['recipient'] as String?,
        imageHash: decoded['imageHash'] as String?,
        isDuplicate: decoded['isDuplicate'] == true,
        duplicateReason: decoded['duplicateReason'] as String?,
        amountMatches: decoded['amountMatches'] == true,
        verified: decoded['verified'] == true,
      );
    } on SocketException {
      return const VoucherOcrResult(
        error: 'No se pudo conectar con el servidor OCR.',
      );
    } catch (_) {
      return const VoucherOcrResult(
        error: 'No se pudo procesar la captura del pago.',
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<String?> registerVerifiedVoucher({
    required String rawBaseUrl,
    required String operationCode,
    required String wallet,
    required double amount,
    String? sessionId,
    String? imageHash,
  }) async {
    final baseUrl = _normalize(rawBaseUrl);
    if (baseUrl.isEmpty) return null;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final req = await client
          .postUrl(Uri.parse('$baseUrl/api/payments/register-voucher'))
          .timeout(_timeout);
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode({
        'operationCode': operationCode.trim(),
        'wallet': wallet,
        'amount': amount,
        'sessionId': sessionId,
        'imageHash': imageHash,
      }));
      final res = await req.close().timeout(_timeout);
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode >= 200 && res.statusCode < 300) return null;
      return _extractErrorMessage(body, res.statusCode);
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }
}
