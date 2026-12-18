import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../db/split_vision_db.dart';
import '../models/split_models.dart';
import '../services/split_api_client.dart';
import '../utils/hamilton_splitter.dart';

bool _sameParticipants(
  List<SplitParticipant> a,
  List<SplitParticipant> b,
) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i].id != b[i].id ||
        a[i].name != b[i].name ||
        a[i].colorValue != b[i].colorValue ||
        a[i].isHost != b[i].isHost ||
        a[i].isPaid != b[i].isPaid ||
        a[i].paymentMethod != b[i].paymentMethod ||
        a[i].voucherRef != b[i].voucherRef ||
        a[i].recordedInMiGasto != b[i].recordedInMiGasto) {
      return false;
    }
  }
  return true;
}

class SplitVisionProvider extends ChangeNotifier {
  static const List<int> participantPalette = kParticipantPalette;

  static const _serverUrlKey = 'server_base_url';
  static const _authSessionKey = 'auth_session_json';
  static const _walletPhoneKey = 'wallet_phone';
  static const defaultCloudUrl =
      'https://app-production-2c8396a1.up.railway.app';

  List<SplitSession> _sessions = [];
  String _serverUrl = '';
  String _walletPhone = '';
  bool _serverConnected = false;
  SplitAuthSession? _authSession;
  List<CloudEventSummary> _cloudEvents = [];
  List<CloudInvitation> _invitations = [];
  final Map<String, String> _eventJoinCodes = {};
  bool _loadingCloud = false;
  bool _initialized = false;
  bool _hasMyQr = false;
  Future<void> _writeQueue = Future.value();

  List<SplitSession> get sessions => _sessions;
  String get serverUrl => _serverUrl;
  String get walletPhone => _walletPhone.isNotEmpty
      ? _walletPhone
      : (_authSession?.phone ?? '');
  bool get serverConnected => _serverConnected;
  bool get hasServerConfigured => _serverUrl.trim().isNotEmpty;
  SplitAuthSession? get authSession => _authSession;
  bool get isAuthenticated => _authSession != null;
  bool get isInitialized => _initialized;
  bool get hasMyQr => _hasMyQr;
  String? get currentUsername => _authSession?.username;
  List<CloudEventSummary> get cloudEvents => _cloudEvents;
  List<CloudInvitation> get invitations => _invitations;
  bool get loadingCloud => _loadingCloud;

  String? joinCodeFor(String sessionId) => _eventJoinCodes[sessionId];

  int get activeSessionsCount =>
      _sessions.where((s) => !s.isConfirmed).length;

  double get totalPendingToCollect {
    var pending = 0.0;
    for (final s in _sessions) {
      if (s.isConfirmed) continue;
      final simplified = HamiltonSplitter.simplifyGroupDebts(s);
      final paidIds = s.participants
          .where((p) => p.isPaid)
          .map((p) => p.id)
          .toSet();
      for (final t in simplified.transfers) {
        if (!paidIds.contains(t.fromParticipantId)) {
          pending += t.amount;
        }
      }
    }
    return pending;
  }

  Future<void> load() async {
    final savedUrl = await SplitVisionDb.instance.getConfig(_serverUrlKey);
    _serverUrl = (savedUrl == null || savedUrl.trim().isEmpty)
        ? defaultCloudUrl
        : savedUrl;
    final savedAuth = await SplitVisionDb.instance.getConfig(_authSessionKey);
    _authSession = SplitAuthSession.fromJsonString(savedAuth);
    _walletPhone =
        await SplitVisionDb.instance.getConfig(_walletPhoneKey) ?? '';
    _sessions = _authSession != null
        ? await SplitVisionDb.instance.getSessions()
        : [];
    _initialized = true;
    notifyListeners();

    if (_serverUrl.isNotEmpty) {
      _serverConnected = await SplitApiClient.instance.checkHealth(_serverUrl);
      notifyListeners();
      if (_serverConnected && _authSession != null) {
        await _syncMyProfile();
        await refreshCloudGroups();
      }
    }
  }

  Future<void> _syncMyProfile() async {
    final auth = _authSession;
    if (auth == null || _serverUrl.trim().isEmpty) return;
    final profile = await SplitApiClient.instance.fetchMyProfile(
      rawBaseUrl: _serverUrl,
      auth: auth,
    );
    if (profile == null) return;
    _hasMyQr = profile.hasQr;
    if (_walletPhone.isEmpty &&
        profile.phone != null &&
        profile.phone!.isNotEmpty) {
      _walletPhone = profile.phone!;
      await SplitVisionDb.instance.setConfig(_walletPhoneKey, _walletPhone);
    }
    notifyListeners();
  }

  Future<String?> uploadMyQr(List<int> bytes, String filename) async {
    final auth = _authSession;
    if (auth == null || _serverUrl.trim().isEmpty) {
      return 'Debes iniciar sesión primero.';
    }
    final err = await SplitApiClient.instance.uploadMyQr(
      rawBaseUrl: _serverUrl,
      auth: auth,
      bytes: bytes,
      filename: filename,
    );
    if (err == null) {
      _hasMyQr = true;
      notifyListeners();
    }
    return err;
  }

  Future<String?> deleteMyQr() async {
    final auth = _authSession;
    if (auth == null || _serverUrl.trim().isEmpty) {
      return 'Debes iniciar sesión primero.';
    }
    final err = await SplitApiClient.instance.deleteMyQr(
      rawBaseUrl: _serverUrl,
      auth: auth,
    );
    if (err == null) {
      _hasMyQr = false;
      notifyListeners();
    }
    return err;
  }

  Future<List<int>?> fetchUserQrBytes(String userId) {
    final auth = _authSession;
    if (auth == null || _serverUrl.trim().isEmpty) {
      return Future.value(null);
    }
    return SplitApiClient.instance.fetchUserQrBytes(
      rawBaseUrl: _serverUrl,
      auth: auth,
      userId: userId,
    );
  }

  Future<String?> loginWithDni({
    required String dni,
    required String password,
  }) async {
    final res = await SplitApiClient.instance.login(
      rawBaseUrl: _serverUrl,
      identifier: dni,
      password: password,
    );
    if (!res.isSuccess || res.session == null) {
      return res.error ?? 'No se pudo iniciar sesión.';
    }
    _sessions = [];
    _cloudEvents = [];
    _invitations = [];
    _eventJoinCodes.clear();
    await SplitVisionDb.instance.clearAllSessions();

    _authSession = res.session;
    _walletPhone = res.session!.phone ?? '';
    _serverConnected = true;
    await SplitVisionDb.instance.setConfig(
      _authSessionKey,
      jsonEncode(res.session!.toJson()),
    );
    await SplitVisionDb.instance.setConfig(_walletPhoneKey, _walletPhone);
    notifyListeners();
    await refreshCloudGroups();
    return null;
  }

  Future<String?> registerAccount({
    required String dni,
    required String phone,
    required String username,
    required String password,
  }) async {
    final res = await SplitApiClient.instance.register(
      rawBaseUrl: _serverUrl,
      dni: dni,
      phone: phone,
      username: username,
      password: password,
    );
    if (!res.isSuccess || res.session == null) {
      return res.error ?? 'No se pudo crear la cuenta.';
    }
    _sessions = [];
    _cloudEvents = [];
    _invitations = [];
    _eventJoinCodes.clear();
    await SplitVisionDb.instance.clearAllSessions();

    _authSession = res.session;
    _walletPhone = res.session!.phone ?? phone.trim();
    _serverConnected = true;
    await SplitVisionDb.instance.setConfig(
      _authSessionKey,
      jsonEncode(res.session!.toJson()),
    );
    await SplitVisionDb.instance.setConfig(_walletPhoneKey, _walletPhone);
    notifyListeners();
    await refreshCloudGroups();
    return null;
  }

  Future<void> logout() async {
    final current = _authSession;
    _authSession = null;
    _sessions = [];
    _cloudEvents = [];
    _invitations = [];
    _eventJoinCodes.clear();
    _walletPhone = '';
    _hasMyQr = false;
    await SplitVisionDb.instance.clearAllSessions();
    await SplitVisionDb.instance.setConfig(_authSessionKey, '');
    await SplitVisionDb.instance.setConfig(_walletPhoneKey, '');
    notifyListeners();
    if (current != null && _serverUrl.isNotEmpty) {
      await SplitApiClient.instance.logout(
        rawBaseUrl: _serverUrl,
        auth: current,
      );
    }
  }

  Future<void> refreshCloudGroups() async {
    final auth = _authSession;
    if (auth == null || _serverUrl.trim().isEmpty) return;
    _loadingCloud = true;
    notifyListeners();

    try {
      final results = await Future.wait([
        SplitApiClient.instance.listEvents(rawBaseUrl: _serverUrl, auth: auth),
        SplitApiClient.instance
            .listInvitations(rawBaseUrl: _serverUrl, auth: auth),
      ]);
      _cloudEvents = results[0] as List<CloudEventSummary>;
      _invitations = results[1] as List<CloudInvitation>;
      for (final ev in _cloudEvents) {
        if (ev.joinCode != null && ev.joinCode!.isNotEmpty) {
          _eventJoinCodes[ev.id] = ev.joinCode!;
        }
      }

      // Sincronizar grupos de Postgres + sus ítems/boletas guardados en mobile_rooms
      var changed = false;
      final cloudIds = _cloudEvents.map((e) => e.id).toSet();
      final updatedList = List<SplitSession>.from(_sessions);

      // Eliminar sesiones locales que ya no existen en el usuario autenticado
      for (final local in _sessions) {
        if (!cloudIds.contains(local.id)) {
          updatedList.removeWhere((s) => s.id == local.id);
          await SplitVisionDb.instance.deleteSession(local.id);
          changed = true;
        }
      }

      for (final ev in _cloudEvents) {
        final remote = await SplitApiClient.instance.fetchSharedSession(
          rawBaseUrl: _serverUrl,
          code: ev.id,
        );
        final detailParticipants = ev.participantDetails
            .asMap()
            .entries
            .map(
              (entry) {
                final info = entry.value;
                final isMe =
                    info.username.toLowerCase() == auth.username.toLowerCase();
                return SplitParticipant(
                  id: isMe ? 'p_host' : 'p_${ev.id}_${entry.key}',
                  name: info.username,
                  colorValue:
                      participantPalette[entry.key % participantPalette.length],
                  isHost: isMe,
                  phone: info.phone,
                  userId: info.id,
                  hasQr: info.hasQr,
                );
              },
            )
            .toList();

        final idx = updatedList.indexWhere((s) => s.id == ev.id);

        if (idx < 0) {
          SplitSession session;
          if (remote != null) {
            final mergedParticipants = mergeSessionParticipants(
              base: remote.participants,
              extraParticipants: detailParticipants,
              extraNames: ev.participants,
              currentUsername: auth.username,
              newId: () => const Uuid().v4(),
            );
            session = remote.copyWith(
              title: ev.name.isNotEmpty ? ev.name : remote.title,
              participants: mergedParticipants,
            );
          } else {
            final participants = <SplitParticipant>[];
            final seen = <String>{};
            for (final dp in detailParticipants) {
              if (seen.add(dp.cleanName.toLowerCase())) {
                participants.add(dp);
              }
            }
            final names =
                ev.participants.isEmpty ? [auth.username] : ev.participants;
            for (var i = 0; i < names.length; i++) {
              final clean = cleanParticipantName(names[i]);
              if (clean.isEmpty) continue;
              final key = clean.toLowerCase();
              if (!seen.add(key)) continue;
              final isMe = key == auth.username.toLowerCase();
              participants.add(
                SplitParticipant(
                  id: isMe ? 'p_host' : 'p_${ev.id}_$i',
                  name: clean,
                  colorValue: participantPalette[
                      participants.length % participantPalette.length],
                  isHost: isMe,
                ),
              );
            }
            session = SplitSession(
              id: ev.id,
              title: ev.name,
              merchant: '',
              createdAt: ev.createdAt,
              state: SplitReceiptState.extraido,
              tipPercent: 0.0,
              participants: mergeSessionParticipants(
                base: participants,
                currentUsername: auth.username,
                newId: () => const Uuid().v4(),
              ),
              items: const [],
            );
          }
          updatedList.insert(0, session);
          await SplitVisionDb.instance.upsertSession(session);
          changed = true;
        } else {
          var current = updatedList[idx];
          var localModified = false;

          final adoptRemoteItems = remote != null &&
              ((current.items.isEmpty && remote.items.isNotEmpty) ||
                  remote.items.length > current.items.length);

          if (adoptRemoteItems) {
            final mergedParticipants = mergeSessionParticipants(
              base: remote.participants,
              extraParticipants: [
                ...current.participants,
                ...detailParticipants,
              ],
              extraNames: ev.participants,
              currentUsername: auth.username,
              newId: () => const Uuid().v4(),
            );
            current = remote.copyWith(
              title: ev.name.isNotEmpty ? ev.name : remote.title,
              participants: mergedParticipants,
            );
            localModified = true;
          } else {
            final mergedParticipants = mergeSessionParticipants(
              base: current.participants,
              extraParticipants: [
                ...(remote?.participants ?? const []),
                ...detailParticipants,
              ],
              extraNames: ev.participants,
              currentUsername: auth.username,
              newId: () => const Uuid().v4(),
            );
            if (!_sameParticipants(current.participants, mergedParticipants)) {
              current = current.copyWith(participants: mergedParticipants);
              localModified = true;
            }
          }

          if (localModified) {
            updatedList[idx] = current;
            await SplitVisionDb.instance.upsertSession(current);
            changed = true;
          }
        }
      }

      if (changed) {
        _sessions = updatedList;
      }
    } finally {
      _loadingCloud = false;
      notifyListeners();
    }
  }

  Future<String?> inviteFriendToGroup({
    required String eventId,
    required String query,
  }) async {
    final auth = _authSession;
    if (auth == null) return 'Inicia sesión para invitar amigos.';
    return SplitApiClient.instance.inviteToEvent(
      rawBaseUrl: _serverUrl,
      auth: auth,
      eventId: eventId,
      query: query,
    );
  }

  Future<List<UserSearchHit>> searchUsers(String query) async {
    final auth = _authSession;
    if (auth == null || _serverUrl.trim().isEmpty) return const [];
    return SplitApiClient.instance.searchUsers(
      rawBaseUrl: _serverUrl,
      auth: auth,
      query: query,
    );
  }

  Future<({SplitSession? session, String? error})> joinGroupByCode(
    String code,
  ) async {
    final auth = _authSession;
    if (auth == null) {
      return (session: null, error: 'Inicia sesión primero.');
    }
    final res = await SplitApiClient.instance.joinEventByCode(
      rawBaseUrl: _serverUrl,
      auth: auth,
      code: code,
    );
    if (res.error != null || res.eventId == null) {
      return (session: null, error: res.error ?? 'Código no encontrado.');
    }
    await refreshCloudGroups();
    return (session: byId(res.eventId!), error: null);
  }

  Future<bool> respondInvitation({
    required String invitationId,
    required bool accept,
  }) async {
    final auth = _authSession;
    if (auth == null) return false;
    final ok = await SplitApiClient.instance.respondInvitation(
      rawBaseUrl: _serverUrl,
      auth: auth,
      invitationId: invitationId,
      accept: accept,
    );
    if (ok) {
      await refreshCloudGroups();
    }
    return ok;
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

  Future<String?> setWalletPhone(String phone) async {
    final cleaned = phone.trim();
    _walletPhone = cleaned;
    await SplitVisionDb.instance.setConfig(_walletPhoneKey, _walletPhone);
    if (_authSession != null && hasServerConfigured) {
      final err = await SplitApiClient.instance.updateProfilePhone(
        rawBaseUrl: _serverUrl,
        auth: _authSession!,
        phone: cleaned,
      );
      if (err != null) {
        notifyListeners();
        return err;
      }
      _authSession = SplitAuthSession(
        username: _authSession!.username,
        sid: _authSession!.sid,
        csrf: _authSession!.csrf,
        dni: _authSession!.dni,
        phone: cleaned,
      );
      await SplitVisionDb.instance.setConfig(
        _authSessionKey,
        jsonEncode(_authSession!.toJson()),
      );
    }
    notifyListeners();
    return null;
  }

  Future<VoucherOcrResult> scanPaymentVoucher(
    String filePath, {
    double? expectedAmount,
  }) {
    return SplitApiClient.instance.scanPaymentVoucher(
      rawBaseUrl: _serverUrl,
      filePath: filePath,
      expectedAmount: expectedAmount,
    );
  }

  Future<String?> registerVerifiedVoucher({
    required String operationCode,
    required String wallet,
    required double amount,
    String? sessionId,
    String? imageHash,
  }) {
    return SplitApiClient.instance.registerVerifiedVoucher(
      rawBaseUrl: _serverUrl,
      operationCode: operationCode,
      wallet: wallet,
      amount: amount,
      sessionId: sessionId,
      imageHash: imageHash,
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
    final cleanTitle =
        title.trim().isEmpty ? 'Cuenta compartida' : title.trim();

    String sessionId = uuid.v4();
    if (_authSession != null && hasServerConfigured) {
      final createdCloud = await SplitApiClient.instance.createEvent(
        rawBaseUrl: _serverUrl,
        auth: _authSession!,
        name: cleanTitle,
      );
      if (createdCloud.eventId != null && createdCloud.eventId!.isNotEmpty) {
        sessionId = createdCloud.eventId!;
        if (createdCloud.joinCode != null &&
            createdCloud.joinCode!.isNotEmpty) {
          _eventJoinCodes[sessionId] = createdCloud.joinCode!;
        }
      }
    }

    final hostName = _authSession != null
        ? cleanParticipantName(_authSession!.username)
        : 'Yo';
    final participants = <SplitParticipant>[
      SplitParticipant(
        id: 'p_host',
        name: hostName,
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
      id: sessionId,
      title: cleanTitle,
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

  Future<String?> deleteSession(String id) async {
    if (_authSession != null && hasServerConfigured) {
      final err = await SplitApiClient.instance.deleteEvent(
        rawBaseUrl: _serverUrl,
        auth: _authSession!,
        eventId: id,
      );
      if (err != null) {
        return err;
      }
    }
    _sessions = _sessions.where((s) => s.id != id).toList();
    _eventJoinCodes.remove(id);
    notifyListeners();
    await SplitVisionDb.instance.deleteSession(id);
    return null;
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
    String? paidByParticipantId,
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
      paidByParticipantId: paidByParticipantId,
    );

    await saveSession(
      session.copyWith(items: [...session.items, newItem]),
    );
  }

  Future<void> updateItemPayer({
    required String sessionId,
    required String itemId,
    required String payerId,
  }) async {
    final session = byId(sessionId);
    if (session == null || session.isConfirmed) return;

    final updatedItems = session.items.map((item) {
      if (item.id != itemId) return item;
      return item.copyWith(paidByParticipantId: payerId);
    }).toList();

    await saveSession(session.copyWith(items: updatedItems));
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

    final clean = cleanParticipantName(name);
    if (clean.isEmpty) return;
    final color = participantPalette[
        session.participants.length % participantPalette.length];
    final newParticipant = SplitParticipant(
      id: const Uuid().v4(),
      name: clean,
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
