import 'dart:convert';

/// Estados formales de la Máquina de Estados Finitos (FSM) del comprobante.
enum SplitReceiptState {
  cargado('CARGADO', 'Boleta cargada'),
  procesando('PROCESANDO', 'Procesando OCR'),
  extraido('EXTRAIDO', 'Ítems extraídos'),
  confirmado('CONFIRMADO', 'Cuenta confirmada'),
  fallido('FALLIDO', 'Extracción fallida');

  const SplitReceiptState(this.code, this.label);
  final String code;
  final String label;

  static SplitReceiptState fromCode(String code) {
    return SplitReceiptState.values.firstWhere(
      (e) => e.code == code,
      orElse: () => SplitReceiptState.extraido,
    );
  }
}

/// Máquina de Estados Finitos (FSM) dirigida por tabla O(1).
class SplitReceiptFsm {
  static const Map<SplitReceiptState, Set<SplitReceiptState>> _transitions = {
    SplitReceiptState.cargado: {
      SplitReceiptState.procesando,
      SplitReceiptState.extraido,
    },
    SplitReceiptState.procesando: {
      SplitReceiptState.extraido,
      SplitReceiptState.fallido,
    },
    SplitReceiptState.fallido: {
      SplitReceiptState.procesando,
      SplitReceiptState.extraido,
    },
    SplitReceiptState.extraido: {
      SplitReceiptState.confirmado,
    },
    SplitReceiptState.confirmado: {}, // Estado terminal inmutable
  };

  static bool canTransition(SplitReceiptState from, SplitReceiptState to) {
    if (from == to) return true;
    return _transitions[from]?.contains(to) ?? false;
  }
}

/// Regla de validación de pago dirigida por tabla en O(1).
class SplitPaymentRule {
  const SplitPaymentRule({
    required this.method,
    required this.label,
    required this.icon,
    required this.requiresEvidence,
    required this.helperText,
  });

  final String method;
  final String label;
  final String icon;
  final bool requiresEvidence;
  final String helperText;

  static const Map<String, SplitPaymentRule> table = {
    'YAPE': SplitPaymentRule(
      method: 'YAPE',
      label: 'Yape',
      icon: 'wallet',
      requiresEvidence: true,
      helperText: 'Requiere código de operación o nota de comprobante Yape.',
    ),
    'PLIN': SplitPaymentRule(
      method: 'PLIN',
      label: 'Plin',
      icon: 'wallet',
      requiresEvidence: true,
      helperText: 'Requiere código de operación o referencia de Plin.',
    ),
    'TRANSFERENCIA': SplitPaymentRule(
      method: 'TRANSFERENCIA',
      label: 'Transferencia',
      icon: 'bank',
      requiresEvidence: true,
      helperText: 'Requiere número de operación bancaria.',
    ),
    'EFECTIVO': SplitPaymentRule(
      method: 'EFECTIVO',
      label: 'Efectivo',
      icon: 'moneyBill',
      requiresEvidence: false,
      helperText: 'Pago presencial en efectivo (no exige voucher).',
    ),
  };

  static SplitPaymentRule of(String method) =>
      table[method] ?? table['EFECTIVO']!;
}

const List<int> kParticipantPalette = [
  0xFF2E7D32,
  0xFF64B5F6,
  0xFFBA68C8,
  0xFFFFB74D,
  0xFFE57373,
  0xFF4DB6AC,
  0xFFF06292,
  0xFF7986CB,
];

/// Quita la etiqueta "(Yo)" que versiones anteriores guardaban dentro del
/// nombre del participante.
String cleanParticipantName(String raw) {
  final cleaned = raw
      .replaceAll(RegExp(r'\s*\(yo\)\s*$', caseSensitive: false), '')
      .trim();
  return cleaned.isEmpty ? raw.trim() : cleaned;
}

/// Nombre visible según el usuario autenticado actual.
String participantDisplayName(String rawName, String? currentUsername) {
  final clean = cleanParticipantName(rawName);
  final user = cleanParticipantName(currentUsername ?? '').trim();
  if (user.isNotEmpty && clean.toLowerCase() == user.toLowerCase()) {
    return '$clean (Yo)';
  }
  return clean;
}

/// Fusiona participantes sin duplicar por nombre (sin distinguir mayúsculas)
/// ni perder los IDs locales existentes. Garantiza que el usuario autenticado
/// aparezca siempre como participante.
List<SplitParticipant> mergeSessionParticipants({
  required List<SplitParticipant> base,
  List<SplitParticipant> extraParticipants = const [],
  List<String> extraNames = const [],
  String? currentUsername,
  String Function()? newId,
}) {
  final result = <SplitParticipant>[];
  final seen = <String>{};

  void addParticipant(SplitParticipant participant) {
    final clean = cleanParticipantName(participant.name);
    if (clean.isEmpty) return;
    final key = clean.toLowerCase();
    if (!seen.add(key)) {
      final existingIdx = result.indexWhere(
        (p) => cleanParticipantName(p.name).toLowerCase() == key,
      );
      if (existingIdx >= 0) {
        var updated = result[existingIdx];
        if ((updated.phone == null || updated.phone!.isEmpty) &&
            participant.phone != null &&
            participant.phone!.isNotEmpty) {
          updated = updated.copyWith(phone: participant.phone);
        }
        if ((updated.userId == null || updated.userId!.isEmpty) &&
            participant.userId != null &&
            participant.userId!.isNotEmpty) {
          updated = updated.copyWith(userId: participant.userId);
        }
        if (!updated.hasQr && participant.hasQr) {
          updated = updated.copyWith(hasQr: true);
        }
        result[existingIdx] = updated;
      }
      return;
    }
    result.add(clean == participant.name
        ? participant
        : participant.copyWith(name: clean));
  }

  for (final participant in base) {
    addParticipant(participant);
  }
  for (final participant in extraParticipants) {
    addParticipant(participant);
  }

  String idFor(String name) {
    if (newId != null) return newId();
    final slug = name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    return 'p_${slug.isEmpty ? 'member' : slug}_${result.length}';
  }

  void addName(String rawName) {
    final clean = cleanParticipantName(rawName);
    if (clean.isEmpty) return;
    final key = clean.toLowerCase();
    if (!seen.add(key)) return;
    result.add(
      SplitParticipant(
        id: idFor(clean),
        name: clean,
        colorValue: kParticipantPalette[result.length % kParticipantPalette.length],
      ),
    );
  }

  for (final name in extraNames) {
    addName(name);
  }
  final username = cleanParticipantName(currentUsername ?? '').trim();
  if (username.isNotEmpty) {
    addName(username);
  }
  return result;
}

class SplitParticipant {
  const SplitParticipant({
    required this.id,
    required this.name,
    required this.colorValue,
    this.isHost = false,
    this.isPaid = false,
    this.paymentMethod = 'YAPE',
    this.voucherRef = '',
    this.recordedInMiGasto = false,
    this.phone,
    this.userId,
    this.hasQr = false,
  });

  final String id;
  final String name;
  final int colorValue;
  final bool isHost;
  final bool isPaid;
  final String paymentMethod;
  final String voucherRef;
  final bool recordedInMiGasto;
  final String? phone;
  final String? userId;
  final bool hasQr;

  String get cleanName => cleanParticipantName(name);

  bool isCurrentUser(String? currentUsername) {
    final me = cleanParticipantName(currentUsername ?? '').trim().toLowerCase();
    if (me.isNotEmpty) return cleanName.toLowerCase() == me;
    return isHost;
  }

  String displayName(String? currentUsername) =>
      participantDisplayName(name, currentUsername);

  SplitParticipant copyWith({
    String? id,
    String? name,
    int? colorValue,
    bool? isHost,
    bool? isPaid,
    String? paymentMethod,
    String? voucherRef,
    bool? recordedInMiGasto,
    String? phone,
    String? userId,
    bool? hasQr,
  }) {
    return SplitParticipant(
      id: id ?? this.id,
      name: name ?? this.name,
      colorValue: colorValue ?? this.colorValue,
      isHost: isHost ?? this.isHost,
      isPaid: isPaid ?? this.isPaid,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      voucherRef: voucherRef ?? this.voucherRef,
      recordedInMiGasto: recordedInMiGasto ?? this.recordedInMiGasto,
      phone: phone ?? this.phone,
      userId: userId ?? this.userId,
      hasQr: hasQr ?? this.hasQr,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': cleanName,
        'colorValue': colorValue,
        'isHost': isHost,
        'isPaid': isPaid,
        'paymentMethod': paymentMethod,
        'voucherRef': voucherRef,
        'recordedInMiGasto': recordedInMiGasto,
        if (phone != null && phone!.isNotEmpty) 'phone': phone,
        if (userId != null && userId!.isNotEmpty) 'userId': userId,
        if (hasQr) 'hasQr': true,
      };

  factory SplitParticipant.fromMap(Map<String, dynamic> map) => SplitParticipant(
        id: map['id'] as String,
        name: cleanParticipantName(map['name'] as String? ?? ''),
        colorValue: map['colorValue'] as int? ?? 0xFF2E7D32,
        isHost: map['isHost'] as bool? ?? false,
        isPaid: map['isPaid'] as bool? ?? false,
        paymentMethod: map['paymentMethod'] as String? ?? 'YAPE',
        voucherRef: map['voucherRef'] as String? ?? '',
        recordedInMiGasto: map['recordedInMiGasto'] as bool? ?? false,
        phone: map['phone'] as String?,
        userId: map['userId'] as String?,
        hasQr: map['hasQr'] as bool? ?? false,
      );
}

class SplitItem {
  const SplitItem({
    required this.id,
    required this.name,
    required this.quantity,
    required this.unitPrice,
    required this.assignedParticipantIds,
    this.paidByParticipantId,
  });

  final String id;
  final String name;
  final int quantity;
  final double unitPrice;
  final List<String> assignedParticipantIds;
  final String? paidByParticipantId;

  double get totalPrice => quantity * unitPrice;

  SplitItem copyWith({
    String? id,
    String? name,
    int? quantity,
    double? unitPrice,
    List<String>? assignedParticipantIds,
    String? paidByParticipantId,
  }) {
    return SplitItem(
      id: id ?? this.id,
      name: name ?? this.name,
      quantity: quantity ?? this.quantity,
      unitPrice: unitPrice ?? this.unitPrice,
      assignedParticipantIds:
          assignedParticipantIds ?? this.assignedParticipantIds,
      paidByParticipantId: paidByParticipantId ?? this.paidByParticipantId,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'quantity': quantity,
        'unitPrice': unitPrice,
        'assignedParticipantIds': assignedParticipantIds,
        if (paidByParticipantId != null)
          'paidByParticipantId': paidByParticipantId,
      };

  factory SplitItem.fromMap(Map<String, dynamic> map) => SplitItem(
        id: map['id'] as String,
        name: map['name'] as String,
        quantity: (map['quantity'] as num?)?.toInt() ?? 1,
        unitPrice: (map['unitPrice'] as num).toDouble(),
        assignedParticipantIds:
            (map['assignedParticipantIds'] as List<dynamic>?)
                    ?.map((e) => e.toString())
                    .toList() ??
                const [],
        paidByParticipantId: map['paidByParticipantId'] as String?,
      );
}

class SplitSession {
  const SplitSession({
    required this.id,
    required this.title,
    required this.merchant,
    required this.createdAt,
    required this.state,
    required this.tipPercent,
    required this.participants,
    required this.items,
    this.receiptPath,
  });

  final String id;
  final String title;
  final String merchant;
  final DateTime createdAt;
  final SplitReceiptState state;
  final double tipPercent;
  final List<SplitParticipant> participants;
  final List<SplitItem> items;
  final String? receiptPath;

  double get subtotal =>
      items.fold(0.0, (sum, item) => sum + item.totalPrice);

  double get tipAmount => 0.0;

  double get total => subtotal;

  bool get isConfirmed => state == SplitReceiptState.confirmado;

  int get paidCount => participants.where((p) => p.isPaid).length;

  SplitSession copyWith({
    String? id,
    String? title,
    String? merchant,
    DateTime? createdAt,
    SplitReceiptState? state,
    double? tipPercent,
    List<SplitParticipant>? participants,
    List<SplitItem>? items,
    String? receiptPath,
  }) {
    return SplitSession(
      id: id ?? this.id,
      title: title ?? this.title,
      merchant: merchant ?? this.merchant,
      createdAt: createdAt ?? this.createdAt,
      state: state ?? this.state,
      tipPercent: tipPercent ?? this.tipPercent,
      participants: participants ?? this.participants,
      items: items ?? this.items,
      receiptPath: receiptPath ?? this.receiptPath,
    );
  }

  Map<String, dynamic> toDbMap() => {
        'id': id,
        'title': title,
        'merchant': merchant,
        'created_at': createdAt.millisecondsSinceEpoch,
        'state': state.code,
        'tip_percent': tipPercent,
        'participants_json':
            jsonEncode(participants.map((p) => p.toMap()).toList()),
        'items_json': jsonEncode(items.map((i) => i.toMap()).toList()),
        'receipt_path': receiptPath,
      };

  factory SplitSession.fromDbMap(Map<String, dynamic> map) {
    final rawParticipants =
        jsonDecode(map['participants_json'] as String? ?? '[]') as List<dynamic>;
    final rawItems =
        jsonDecode(map['items_json'] as String? ?? '[]') as List<dynamic>;
    return SplitSession(
      id: map['id'] as String,
      title: map['title'] as String,
      merchant: map['merchant'] as String? ?? '',
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int),
      state: SplitReceiptState.fromCode(map['state'] as String? ?? 'EXTRAIDO'),
      tipPercent: (map['tip_percent'] as num?)?.toDouble() ?? 10.0,
      participants: rawParticipants
          .map((e) => SplitParticipant.fromMap(e as Map<String, dynamic>))
          .toList(),
      items: rawItems
          .map((e) => SplitItem.fromMap(e as Map<String, dynamic>))
          .toList(),
      receiptPath: map['receipt_path'] as String?,
    );
  }
}
