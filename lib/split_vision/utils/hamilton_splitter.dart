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
}

/// Plantillas de boletas realistas para escaneo OCR inteligente o prueba rápida.
class SplitOcrPresets {
  static List<Map<String, dynamic>> get templates => [
        {
          'title': 'Almuerzo Criollo',
          'merchant': 'Restaurante El Señorío',
          'items': [
            {'name': 'Lomo Saltado Clásico', 'qty': 1, 'price': 38.00},
            {'name': 'Ceviche de Pescado', 'qty': 1, 'price': 42.00},
            {'name': 'Ají de Gallina', 'qty': 1, 'price': 32.00},
            {'name': 'Jarra Chicha Morada 1L', 'qty': 1, 'price': 18.00},
            {'name': 'Tequeños con Guacamole', 'qty': 1, 'price': 22.00},
          ],
        },
        {
          'title': 'Noche de Pizzas & Bebidas',
          'merchant': 'La Trattoria Artesanal',
          'items': [
            {'name': 'Pizza Pepperoni Grande', 'qty': 1, 'price': 48.50},
            {'name': 'Pizza Margarita Mediana', 'qty': 1, 'price': 39.00},
            {'name': 'Pan al Ajo Especial', 'qty': 2, 'price': 14.00},
            {'name': 'Limonada Frozen Jarra', 'qty': 1, 'price': 20.00},
          ],
        },
        {
          'title': 'Café & Postres',
          'merchant': 'Cafetería San Isidro',
          'items': [
            {'name': 'Cappuccino Doble', 'qty': 2, 'price': 13.50},
            {'name': 'Cheesecake de Frutos Rojos', 'qty': 1, 'price': 18.00},
            {'name': 'Torta de Chocolate', 'qty': 1, 'price': 16.50},
            {'name': 'Croissant Jamón y Queso', 'qty': 1, 'price': 15.00},
          ],
        },
      ];
}
