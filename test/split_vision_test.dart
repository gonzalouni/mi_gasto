import 'package:flutter_test/flutter_test.dart';
import 'package:mi_gasto/split_vision/models/split_models.dart';
import 'package:mi_gasto/split_vision/utils/hamilton_splitter.dart';

void main() {
  group('SplitVision HamiltonSplitter & FSM Tests', () {
    test('Hamilton reparto exacto al centavo sin pérdida en divisiones inexactas', () {
      // S/ 100.00 (10000 centavos) entre 3 amigos con pesos iguales
      final result = HamiltonSplitter.distributeProportionally(
        10000,
        {'p1': 1, 'p2': 1, 'p3': 1},
      );

      final sum = result.values.fold<int>(0, (a, b) => a + b);
      expect(sum, 10000);
      expect(result.values.where((v) => v == 3334).length, 1);
      expect(result.values.where((v) => v == 3333).length, 2);
    });

    test('FSM permite transiciones legales y bloquea saltos ilegales', () {
      expect(
        SplitReceiptFsm.canTransition(
          SplitReceiptState.cargado,
          SplitReceiptState.procesando,
        ),
        isTrue,
      );
      expect(
        SplitReceiptFsm.canTransition(
          SplitReceiptState.extraido,
          SplitReceiptState.confirmado,
        ),
        isTrue,
      );
      // Estado CONFIRMADO es inmutable
      expect(
        SplitReceiptFsm.canTransition(
          SplitReceiptState.confirmado,
          SplitReceiptState.extraido,
        ),
        isFalse,
      );
    });

    test('Tabla de reglas de pago O(1) exige evidencia para Yape y no para Efectivo', () {
      expect(SplitPaymentRule.of('YAPE').requiresEvidence, isTrue);
      expect(SplitPaymentRule.of('PLIN').requiresEvidence, isTrue);
      expect(SplitPaymentRule.of('EFECTIVO').requiresEvidence, isFalse);
    });

    test('Simplificación de deudas reduce transferencias cruzadas al mínimo', () {
      final session = SplitSession(
        id: 's1',
        title: 'Viaje',
        merchant: '',
        createdAt: DateTime(2026, 12, 1),
        state: SplitReceiptState.extraido,
        tipPercent: 0,
        participants: const [
          SplitParticipant(id: 'a', name: 'Angel', colorValue: 0xFF2E7D32, isHost: true),
          SplitParticipant(id: 'c', name: 'Camila', colorValue: 0xFF64B5F6),
          SplitParticipant(id: 'd', name: 'Diego', colorValue: 0xFFFFB74D),
        ],
        items: const [
          SplitItem(
            id: 'i1',
            name: 'Hotel',
            quantity: 1,
            unitPrice: 90,
            assignedParticipantIds: ['a', 'c', 'd'],
            paidByParticipantId: 'a',
          ),
          SplitItem(
            id: 'i2',
            name: 'Taxi',
            quantity: 1,
            unitPrice: 30,
            assignedParticipantIds: ['a', 'c', 'd'],
            paidByParticipantId: 'c',
          ),
        ],
      );

      final simplified = HamiltonSplitter.simplifyGroupDebts(session);
      expect(simplified.netBalanceCentsByParticipant['a'], 5000);
      expect(simplified.netBalanceCentsByParticipant['c'], -1000);
      expect(simplified.netBalanceCentsByParticipant['d'], -4000);
      expect(simplified.transfers.length, 2);
      expect(simplified.savedTransfers, 2);
      expect(
        simplified.transfers.fold<int>(0, (sum, t) => sum + t.amountCents),
        5000,
      );
    });
  });
}
