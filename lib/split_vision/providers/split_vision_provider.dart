import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../db/split_vision_db.dart';
import '../models/split_models.dart';
import '../services/split_api_client.dart';

class SplitVisionProvider extends ChangeNotifier {
  static const List<int> participantPalette = [
    0xFF2E7D32,
    0xFF64B5F6,
    0xFFBA68C8,
    0xFFFFB74D,
    0xFFE57373,
    0xFF4DB6AC,
    0xFFF06292,
    0xFF7986CB,
  ];

  static const _serverUrlKey = 'server_base_url';
  static const defaultCloudUrl =
      'https://app-production-2c8396a1.up.railway.app';

  List<SplitSession> _sessions = [];
  String _serverUrl = '';
  bool _serverConnected = false;
  Future<void> _writeQueue = Future.value();

  List<SplitSession> get sessions => _sessions;
  String get serverUrl => _serverUrl;
  bool get serverConnected => _serverConnected;
  bool get hasServerConfigured => _serverUrl.trim().isNotEmpty;

  int get activeSessionsCount =>
      _sessions.where((s) => !s.isConfirmed).length;

  double get totalPendingToCollect {
    var pending = 0.0;
    for (final s in _sessions) {
      if (s.isConfirmed) continue;
      final unpaidRatio = s.participants.isEmpty
          ? 0.0
          : s.participants.where((p) => !p.isPaid).length /
              s.participants.length;
      pending += s.total * unpaidRatio;
    }
    return pending;
  }

  Future<void> load() async {
    _sessions = await SplitVisionDb.instance.getSessions();
    final savedUrl = await SplitVisionDb.instance.getConfig(_serverUrlKey);
    _serverUrl = (savedUrl == null || savedUrl.trim().isEmpty)
        ? defaultCloudUrl
        : savedUrl;
    notifyListeners();

    if (_serverUrl.isNotEmpty) {
      _serverConnected = await SplitApiClient.instance.checkHealth(_serverUrl);
      notifyListeners();
    }
  }

  Future<bool> configureServerUrl(String url) async {
    final cleaned = url.trim();
    _serverUrl = cleaned;
    await SplitVisionDb.instance.setConfig(_serverUrlKey, cleaned);

    if (cleaned.isEmpty) {
      _serverConnected = false;
      notifyListeners();
      return false;
    }

    _serverConnected = await SplitApiClient.instance.checkHealth(cleaned);
    notifyListeners();
    return _serverConnected;
  }

  Future<OcrExtractionResult> scanReceiptWithBackend(String filePath) {
    return SplitApiClient.instance.uploadReceiptForOcr(
      rawBaseUrl: _serverUrl,
      filePath: filePath,
    );
  }

  Future<SplitSession?> joinSessionByCode(String code) async {
    if (!hasServerConfigured) return null;
    final remote = await SplitApiClient.instance.fetchSharedSession(
      rawBaseUrl: _serverUrl,
      code: code,
    );
    if (remote == null) return null;
    await saveSession(remote);
    return remote;
  }

  SplitSession? byId(String id) {
    for (final s in _sessions) {
      if (s.id == id) return s;
    }
    return null;
  }

  Future<SplitSession> createSession({
    required String title,
    required String merchant,
    double tipPercent = 0.0,
    List<String> friendNames = const [],
    List<SplitItem>? initialItems,
    String? receiptPath,
  }) async {
    const uuid = Uuid();
    final participants = <SplitParticipant>[
      const SplitParticipant(
        id: 'p_host',
        name: 'Yo',
        colorValue: 0xFF2E7D32,
        isHost: true,
        isPaid: false,
      ),
    ];

    for (var i = 0; i < friendNames.length; i++) {
      final name = friendNames[i].trim();
      if (name.isEmpty) continue;
      participants.add(
        SplitParticipant(
          id: uuid.v4(),
          name: name,
          colorValue:
              participantPalette[(i + 1) % participantPalette.length],
        ),
      );
    }

    final allIds = participants.map((p) => p.id).toList();
    final items = (initialItems ?? const <SplitItem>[])
        .map(
          (item) => item.assignedParticipantIds.isEmpty
              ? item.copyWith(assignedParticipantIds: allIds)
              : item,
        )
        .toList();

    final session = SplitSession(
      id: uuid.v4(),
      title: title.trim().isEmpty ? 'Cuenta compartida' : title.trim(),
      merchant: merchant.trim(),
      createdAt: DateTime.now(),
      state: SplitReceiptState.extraido,
      tipPercent: tipPercent,
      participants: participants,
      items: items,
      receiptPath: receiptPath,
    );

    _sessions = [session, ..._sessions];
    notifyListeners();
    _enqueueWrite(() async {
      await SplitVisionDb.instance.upsertSession(session);
      if (hasServerConfigured) {
        await SplitApiClient.instance.syncSession(
          rawBaseUrl: _serverUrl,
          session: session,
        );
      }
    });
    return session;
  }

  /// Actualización optimista inmediata en memoria (0 ms de lag en botones)
  /// y persistencia encolada en SQLite + sincronización opcional al backend.
  Future<void> saveSession(SplitSession updated) async {
    final idx = _sessions.indexWhere((s) => s.id == updated.id);
    if (idx >= 0) {
      _sessions = List<SplitSession>.from(_sessions)..[idx] = updated;
    } else {
      _sessions = [updated, ..._sessions];
    }
    notifyListeners();
    _enqueueWrite(() async {
      await SplitVisionDb.instance.upsertSession(updated);
      if (hasServerConfigured) {
        await SplitApiClient.instance.syncSession(
          rawBaseUrl: _serverUrl,
          session: updated,
        );
      }
    });
  }

  Future<void> deleteSession(String id) async {
    _sessions = _sessions.where((s) => s.id != id).toList();
    notifyListeners();
    _enqueueWrite(() => SplitVisionDb.instance.deleteSession(id));
  }

  void _enqueueWrite(Future<void> Function() task) {
    _writeQueue = _writeQueue.then((_) => task()).catchError((_) {});
  }

  /// Valida la transición formal de estado antes de cerrar una cuenta.
  Future<String?> transitionState(
    String sessionId,
    SplitReceiptState targetState,
  ) async {
    final session = byId(sessionId);
    if (session == null) return 'Cuenta no encontrada';

    if (!SplitReceiptFsm.canTransition(session.state, targetState)) {
      return 'Esta cuenta ya se encuentra cerrada y no puede modificarse.';
    }

    await saveSession(session.copyWith(state: targetState));
    return null;
  }

  Future<void> toggleParticipantOnItem({
    required String sessionId,
    required String itemId,
    required String participantId,
  }) async {
    final session = byId(sessionId);
    if (session == null || session.isConfirmed) return;

    final updatedItems = session.items.map((item) {
      if (item.id != itemId) return item;
      final current = List<String>.from(item.assignedParticipantIds);
      if (current.contains(participantId)) {
        if (current.length > 1) {
          current.remove(participantId);
        }
      } else {
        current.add(participantId);
      }
      return item.copyWith(assignedParticipantIds: current);
    }).toList();

    await saveSession(session.copyWith(items: updatedItems));
  }

  Future<void> addItem({
    required String sessionId,
    required String name,
    required int quantity,
    required double unitPrice,
    List<String>? assignedIds,
  }) async {
    final session = byId(sessionId);
    if (session == null || session.isConfirmed) return;

    final defaultAssigned = assignedIds != null && assignedIds.isNotEmpty
        ? assignedIds
        : session.participants.map((p) => p.id).toList();

    final newItem = SplitItem(
      id: const Uuid().v4(),
      name: name.trim(),
      quantity: quantity <= 0 ? 1 : quantity,
      unitPrice: unitPrice,
      assignedParticipantIds: defaultAssigned,
    );

    await saveSession(
      session.copyWith(items: [...session.items, newItem]),
    );
  }

  Future<void> addItemsFromOcr({
    required String sessionId,
    required List<SplitItem> ocrItems,
    String? receiptPath,
    String? merchant,
  }) async {
    final session = byId(sessionId);
    if (session == null || session.isConfirmed) return;

    final allIds = session.participants.map((p) => p.id).toList();
    final normalizedItems = ocrItems
        .map(
          (item) => item.assignedParticipantIds.isEmpty
              ? item.copyWith(assignedParticipantIds: allIds)
              : item,
        )
        .toList();

    final nextMerchant = session.merchant.isEmpty &&
            merchant != null &&
            merchant.trim().isNotEmpty
        ? merchant.trim()
        : session.merchant;

    await saveSession(
      session.copyWith(
        merchant: nextMerchant,
        receiptPath: receiptPath ?? session.receiptPath,
        items: [...session.items, ...normalizedItems],
      ),
    );
  }

  Future<void> removeItem({
    required String sessionId,
    required String itemId,
  }) async {
    final session = byId(sessionId);
    if (session == null || session.isConfirmed) return;

    await saveSession(
      session.copyWith(
        items: session.items.where((i) => i.id != itemId).toList(),
      ),
    );
  }

  Future<void> addParticipant({
    required String sessionId,
    required String name,
  }) async {
    final session = byId(sessionId);
    if (session == null || session.isConfirmed) return;

    final color = participantPalette[
        session.participants.length % participantPalette.length];
    final newParticipant = SplitParticipant(
      id: const Uuid().v4(),
      name: name.trim(),
      colorValue: color,
    );

    await saveSession(
      session.copyWith(
        participants: [...session.participants, newParticipant],
      ),
    );
  }

  Future<void> updateTip({
    required String sessionId,
    required double tipPercent,
  }) async {
    final session = byId(sessionId);
    if (session == null || session.isConfirmed) return;
    await saveSession(session.copyWith(tipPercent: tipPercent));
  }

  Future<String?> markParticipantPayment({
    required String sessionId,
    required String participantId,
    required bool isPaid,
    required String paymentMethod,
    required String voucherRef,
  }) async {
    final session = byId(sessionId);
    if (session == null) return 'Cuenta no encontrada';

    final rule = SplitPaymentRule.of(paymentMethod);
    if (isPaid && rule.requiresEvidence && voucherRef.trim().isEmpty) {
      return 'Para pagos con ${rule.label} ingresa el código o referencia de operación.';
    }

    final updatedParticipants = session.participants.map((p) {
      if (p.id != participantId) return p;
      return p.copyWith(
        isPaid: isPaid,
        paymentMethod: paymentMethod,
        voucherRef: voucherRef.trim(),
      );
    }).toList();

    await saveSession(session.copyWith(participants: updatedParticipants));
    return null;
  }

  Future<void> markRecordedInMiGasto({
    required String sessionId,
    required String participantId,
  }) async {
    final session = byId(sessionId);
    if (session == null) return;

    final updatedParticipants = session.participants.map((p) {
      if (p.id != participantId) return p;
      return p.copyWith(recordedInMiGasto: true);
    }).toList();

    await saveSession(session.copyWith(participants: updatedParticipants));
  }
}
