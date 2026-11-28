import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../db/split_vision_db.dart';
import '../models/split_models.dart';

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

  List<SplitSession> _sessions = [];
  bool _ocrAutoEnabled = true; // Feature Flag reactiva en caliente
  Future<void> _writeQueue = Future.value();

  List<SplitSession> get sessions => _sessions;
  bool get ocrAutoEnabled => _ocrAutoEnabled;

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
    notifyListeners();
  }

  void toggleOcrFeatureFlag(bool enabled) {
    _ocrAutoEnabled = enabled;
    notifyListeners();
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
    required double tipPercent,
    required List<String> friendNames,
    List<SplitItem>? initialItems,
    String? receiptPath,
  }) async {
    const uuid = Uuid();
    final participants = <SplitParticipant>[
      const SplitParticipant(
        id: 'p_host',
        name: 'Yo (Anfitrión)',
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
      title: title.trim().isEmpty ? 'Cuenta grupal' : title.trim(),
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
    _enqueueWrite(() => SplitVisionDb.instance.upsertSession(session));
    return session;
  }

  /// Actualización optimista inmediata en memoria (0 ms de lag en botones)
  /// y persistencia encolada en SQLite en segundo plano sin re-leer toda la BD.
  Future<void> saveSession(SplitSession updated) async {
    final idx = _sessions.indexWhere((s) => s.id == updated.id);
    if (idx >= 0) {
      _sessions = List<SplitSession>.from(_sessions)..[idx] = updated;
    } else {
      _sessions = [updated, ..._sessions];
    }
    notifyListeners();
    _enqueueWrite(() => SplitVisionDb.instance.upsertSession(updated));
  }

  Future<void> deleteSession(String id) async {
    _sessions = _sessions.where((s) => s.id != id).toList();
    notifyListeners();
    _enqueueWrite(() => SplitVisionDb.instance.deleteSession(id));
  }

  void _enqueueWrite(Future<void> Function() task) {
    _writeQueue = _writeQueue.then((_) => task()).catchError((_) {});
  }

  /// Transiciona el estado del comprobante validando la FSM formal.
  Future<String?> transitionState(
    String sessionId,
    SplitReceiptState targetState,
  ) async {
    final session = byId(sessionId);
    if (session == null) return 'Sesión no encontrada';

    if (!SplitReceiptFsm.canTransition(session.state, targetState)) {
      return 'Transición bloqueada por FSM: no se puede pasar de '
          '${session.state.code} a ${targetState.code}.';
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
    if (session == null) return 'Sesión no encontrada';

    final rule = SplitPaymentRule.of(paymentMethod);
    if (isPaid && rule.requiresEvidence && voucherRef.trim().isEmpty) {
      return 'La regla O(1) para ${rule.label} exige ingresar código o referencia de comprobante.';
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
