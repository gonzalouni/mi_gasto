import '../models/split_models.dart';

/// Resultado del cálculo de deuda individual por participante.
class ParticipantShare {
  const ParticipantShare({
    required this.participantId,
    required this.subtotalCents,
    required this.tipCents,
    required this.totalCents,
    required this.itemCount,
  });

  final String participantId;
  final int subtotalCents;
  final int tipCents;
  final int totalCents;
  final int itemCount;

  double get subtotal => subtotalCents / 100.0;
  double get tip => tipCents / 100.0;
  double get total => totalCents / 100.0;
}

class SimplifiedTransfer {
  const SimplifiedTransfer({
    required this.fromParticipantId,
    required this.toParticipantId,
    required this.amountCents,
  });

  final String fromParticipantId;
  final String toParticipantId;
  final int amountCents;

  double get amount => amountCents / 100.0;
}

class DebtSimplificationResult {
  const DebtSimplificationResult({
    required this.paidCentsByParticipant,
    required this.netBalanceCentsByParticipant,
    required this.transfers,
    required this.rawTransferCount,
  });

  final Map<String, int> paidCentsByParticipant;
  final Map<String, int> netBalanceCentsByParticipant;
  final List<SimplifiedTransfer> transfers;
  final int rawTransferCount;

  int get savedTransfers =>
      rawTransferCount > transfers.length ? rawTransferCount - transfers.length : 0;
}

/// Motor de reparto exacto basado en el Método de Resto Mayor de Hamilton.
///
/// Garantiza matemáticamente que la suma de las cuotas individuales en centavos
/// sea 100% idéntica al monto total de la boleta + propina, sin pérdida ni
/// creación de centavos fantasma.
class HamiltonSplitter {
  /// Distribuye un monto entero en centavos (`totalCents`) proporcionalmente a
  /// los pesos (`weights`) de cada participante usando el método de Hamilton.
  static Map<String, int> distributeProportionally(
    int totalCents,
    Map<String, int> weights,
  ) {
    final ids = weights.keys.toList();
    if (ids.isEmpty || totalCents <= 0) {
      return {for (final id in ids) id: 0};
    }

    final totalWeight = weights.values.fold<int>(0, (a, b) => a + b);
    if (totalWeight <= 0) {
      // Reparto equitativo simple si todos los pesos son 0
      final base = totalCents ~/ ids.length;
      final rem = totalCents % ids.length;
      final result = <String, int>{};
      for (var i = 0; i < ids.length; i++) {
        result[ids[i]] = base + (i < rem ? 1 : 0);
      }
      return result;
    }

    final floors = <String, int>{};
    final remainders = <MapEntry<String, double>>[];
    var sumFloors = 0;

    for (final id in ids) {
      final w = weights[id] ?? 0;
      final exactQuota = (totalCents * w) / totalWeight;
      final floorVal = exactQuota.floor();
      floors[id] = floorVal;
      sumFloors += floorVal;
      remainders.add(MapEntry(id, exactQuota - floorVal));
    }

    var missingCents = totalCents - sumFloors;
    remainders.sort((a, b) {
      final cmp = b.value.compareTo(a.value);
      return cmp != 0 ? cmp : a.key.compareTo(b.key);
    });

    for (var i = 0; i < missingCents && i < remainders.length; i++) {
      final winnerId = remainders[i].key;
      floors[winnerId] = (floors[winnerId] ?? 0) + 1;
    }

    return floors;
  }

  /// Calcula el desglose completo de una sesión de SplitVision.
  static Map<String, ParticipantShare> calculateSessionShares(
    SplitSession session,
  ) {
    final participantIds = session.participants.map((p) => p.id).toList();
    final subtotalsCents = <String, int>{
      for (final id in participantIds) id: 0,
    };
    final itemCounts = <String, int>{
      for (final id in participantIds) id: 0,
    };

    for (final item in session.items) {
      final itemCents = (item.totalPrice * 100).round();
      // Si un plato no tiene asignados aún, se reparte entre todos en la mesa
      final targets = item.assignedParticipantIds.isNotEmpty
          ? item.assignedParticipantIds
              .where((id) => subtotalsCents.containsKey(id))
              .toList()
          : participantIds;

      if (targets.isEmpty) continue;

      final equalWeights = {for (final id in targets) id: 1};
      final splitItem = distributeProportionally(itemCents, equalWeights);

      for (final entry in splitItem.entries) {
        subtotalsCents[entry.key] =
            (subtotalsCents[entry.key] ?? 0) + entry.value;
        if (entry.value > 0) {
          itemCounts[entry.key] = (itemCounts[entry.key] ?? 0) + 1;
        }
      }
    }

    final totalSubtotalCents =
        subtotalsCents.values.fold<int>(0, (a, b) => a + b);
    final totalTipCents =
        (totalSubtotalCents * (session.tipPercent / 100.0)).round();

    final tipsByParticipant =
        distributeProportionally(totalTipCents, subtotalsCents);

    final shares = <String, ParticipantShare>{};
    for (final id in participantIds) {
      final sub = subtotalsCents[id] ?? 0;
      final tip = tipsByParticipant[id] ?? 0;
      shares[id] = ParticipantShare(
        participantId: id,
        subtotalCents: sub,
        tipCents: tip,
        totalCents: sub + tip,
        itemCount: itemCounts[id] ?? 0,
      );
    }

    return shares;
  }

  /// Calcula el mínimo número de transferencias para saldar todas las deudas
  /// del grupo cuando múltiples personas pagaron distintos ítems.
  static DebtSimplificationResult simplifyGroupDebts(SplitSession session) {
    final participantIds = session.participants.map((p) => p.id).toList();
    if (participantIds.isEmpty) {
      return const DebtSimplificationResult(
        paidCentsByParticipant: {},
        netBalanceCentsByParticipant: {},
        transfers: [],
        rawTransferCount: 0,
      );
    }

    final hostId = session.participants
        .firstWhere(
          (p) => p.isHost,
          orElse: () => session.participants.first,
        )
        .id;

    final shares = calculateSessionShares(session);
    final paidSubtotalByPayer = <String, int>{
      for (final id in participantIds) id: 0,
    };
    final rawPairs = <String>{};

    for (final item in session.items) {
      final itemCents = (item.totalPrice * 100).round();
      if (itemCents <= 0) continue;

      final payerId = (item.paidByParticipantId != null &&
              paidSubtotalByPayer.containsKey(item.paidByParticipantId))
          ? item.paidByParticipantId!
          : hostId;

      paidSubtotalByPayer[payerId] =
          (paidSubtotalByPayer[payerId] ?? 0) + itemCents;

      final targets = item.assignedParticipantIds.isNotEmpty
          ? item.assignedParticipantIds
              .where((id) => paidSubtotalByPayer.containsKey(id))
              .toList()
          : participantIds;

      for (final targetId in targets) {
        if (targetId != payerId) {
          rawPairs.add('$targetId->$payerId');
        }
      }
    }

    final totalSubtotalCents =
        paidSubtotalByPayer.values.fold<int>(0, (a, b) => a + b);
    final totalTipCents =
        (totalSubtotalCents * (session.tipPercent / 100.0)).round();
    final tipByPayer =
        distributeProportionally(totalTipCents, paidSubtotalByPayer);

    final paidTotalByParticipant = <String, int>{};
    final netBalances = <String, int>{};
    final debtors = <MapEntry<String, int>>[];
    final creditors = <MapEntry<String, int>>[];

    for (final id in participantIds) {
      final paid = (paidSubtotalByPayer[id] ?? 0) + (tipByPayer[id] ?? 0);
      final consumed = shares[id]?.totalCents ?? 0;
      final net = paid - consumed;
      paidTotalByParticipant[id] = paid;
      netBalances[id] = net;

      if (net < 0) {
        debtors.add(MapEntry(id, -net));
      } else if (net > 0) {
        creditors.add(MapEntry(id, net));
      }
    }

    debtors.sort((a, b) {
      final cmp = b.value.compareTo(a.value);
      return cmp != 0 ? cmp : a.key.compareTo(b.key);
    });
    creditors.sort((a, b) {
      final cmp = b.value.compareTo(a.value);
      return cmp != 0 ? cmp : a.key.compareTo(b.key);
    });

    final transfers = <SimplifiedTransfer>[];
    var dIdx = 0;
    var cIdx = 0;
    final remDebtors = debtors.map((e) => e.value).toList();
    final remCreditors = creditors.map((e) => e.value).toList();

    while (dIdx < debtors.length && cIdx < creditors.length) {
      final owe = remDebtors[dIdx];
      final receive = remCreditors[cIdx];
      final settled = owe < receive ? owe : receive;

      if (settled > 0) {
        transfers.add(
          SimplifiedTransfer(
            fromParticipantId: debtors[dIdx].key,
            toParticipantId: creditors[cIdx].key,
            amountCents: settled,
          ),
        );
      }

      remDebtors[dIdx] -= settled;
      remCreditors[cIdx] -= settled;

      if (remDebtors[dIdx] == 0) dIdx++;
      if (remCreditors[cIdx] == 0) cIdx++;
    }

    return DebtSimplificationResult(
      paidCentsByParticipant: paidTotalByParticipant,
      netBalanceCentsByParticipant: netBalances,
      transfers: transfers,
      rawTransferCount: rawPairs.length,
    );
  }
}
