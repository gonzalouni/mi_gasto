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
  });
}
