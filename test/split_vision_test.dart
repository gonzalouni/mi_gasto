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

    test('"(Yo)" se limpia y se calcula según el usuario autenticado', () {
      expect(cleanParticipantName('faridz (Yo)'), 'faridz');
      expect(cleanParticipantName('  faridz (yo) '), 'faridz');
      expect(participantDisplayName('faridz (Yo)', 'gonzalo'), 'faridz');
      expect(participantDisplayName('faridz (Yo)', 'faridz'), 'faridz (Yo)');
      expect(participantDisplayName('gonzalo', 'gonzalo'), 'gonzalo (Yo)');

      const legacy = SplitParticipant(
        id: 'p_host',
        name: 'faridz (Yo)',
        colorValue: 0xFF2E7D32,
        isHost: true,
      );
      expect(legacy.cleanName, 'faridz');
      expect(legacy.toMap()['name'], 'faridz');
      expect(
        SplitParticipant.fromMap(legacy.toMap()).name,
        'faridz',
      );
    });

    test('Fusiona participantes de Farid y Gonzalo sin duplicar "(Yo)"', () {
      const farid = SplitParticipant(
        id: 'p_host',
        name: 'faridz (Yo)',
        colorValue: 0xFF2E7D32,
        isHost: true,
      );
      const gonzaloLocal = SplitParticipant(
        id: 'local_gonzalo',
        name: 'gonzalo (Yo)',
        colorValue: 0xFF64B5F6,
      );

      final merged = mergeSessionParticipants(
        base: const [farid],
        extraParticipants: const [gonzaloLocal],
        extraNames: const ['faridz', 'gonzalo'],
        currentUsername: 'gonzalo',
      );

      expect(merged.map((p) => p.name).toList(), ['faridz', 'gonzalo']);
      expect(merged.first.id, 'p_host');
      expect(merged.first.isHost, isTrue);
      expect(merged[1].id, 'local_gonzalo');
      expect(
        merged.map((p) => p.displayName('gonzalo')).toList(),
        ['faridz', 'gonzalo (Yo)'],
      );
      expect(
        merged.map((p) => p.displayName('faridz')).toList(),
        ['faridz (Yo)', 'gonzalo'],
      );
    });

    test('Agrega al usuario autenticado si falta en la lista', () {
      final merged = mergeSessionParticipants(
        base: const [
          SplitParticipant(
            id: 'p_host',
            name: 'faridz',
            colorValue: 0xFF2E7D32,
            isHost: true,
          ),
        ],
        extraNames: const ['faridz'],
        currentUsername: 'gonzalo',
        newId: () => 'nuevo_id',
      );

      expect(merged.map((p) => p.name).toList(), ['faridz', 'gonzalo']);
      expect(merged[1].id, 'nuevo_id');
      expect(merged[1].displayName('gonzalo'), 'gonzalo (Yo)');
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

    test('Pagador no genera auto-cobro y propinas quedan en cero', () {
      final session = SplitSession(
        id: 's2',
        title: 'Almuerzo',
        merchant: '',
        createdAt: DateTime(2026, 12, 18),
        state: SplitReceiptState.extraido,
        tipPercent: 10,
        participants: const [
          SplitParticipant(id: 'angel', name: 'Angel', colorValue: 0xFF2E7D32, isHost: true),
          SplitParticipant(id: 'albert', name: 'Albert', colorValue: 0xFF64B5F6),
          SplitParticipant(id: 'carlo', name: 'Carlo', colorValue: 0xFFFFB74D),
        ],
        items: const [
          SplitItem(
            id: 'i1',
            name: 'Parrilla',
            quantity: 1,
            unitPrice: 90,
            assignedParticipantIds: ['angel', 'albert', 'carlo'],
            paidByParticipantId: 'angel',
          ),
        ],
      );

      expect(session.tipAmount, 0.0);
      expect(session.total, 90.0);

      final shares = HamiltonSplitter.calculateSessionShares(session);
      expect(shares['angel']?.tipCents, 0);
      expect(shares['angel']?.totalCents, 3000);

      final simplified = HamiltonSplitter.simplifyGroupDebts(session);
      expect(simplified.netBalanceCentsByParticipant['angel'], 6000);
      expect(simplified.netBalanceCentsByParticipant['albert'], -3000);
      expect(simplified.netBalanceCentsByParticipant['carlo'], -3000);
      expect(
        simplified.transfers.any((t) => t.fromParticipantId == 'angel'),
        isFalse,
      );
      expect(simplified.transfers.length, 2);
    });
  });
}
