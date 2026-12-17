import 'package:flutter_test/flutter_test.dart';
import 'package:mi_gasto/models/receipt.dart';
import 'package:mi_gasto/utils/receipt_categories.dart';
import 'package:mi_gasto/utils/receipt_parser.dart';

void main() {
  group('ReceiptParser', () {
    test('extrae datos e ítems de una boleta peruana', () {
      const raw = '''POLLERIA EL BUEN SABOR SAC
RUC: 20512345678
BOLETA ELECTRONICA
B001-00001234
FECHA: 15/11/2026
HORA: 13:45

1 POLLO A LA BRASA 1/4 18.00
1 CHICHA MORADA 1 LT 6.00
2 PORCION PAPAS 4.00
SUBTOTAL 24.71
IGV 18% 3.29
TOTAL A PAGAR 28.00
SON: VEINTIOCHO CON 00/100''';

      final parsed = ReceiptParser.parse(raw);

      expect(parsed.merchant, 'POLLERIA EL BUEN SABOR SAC');
      expect(parsed.ruc, '20512345678');
      expect(parsed.date, DateTime(2026, 11, 15));
      expect(parsed.total, closeTo(28.00, 0.001));
      expect(parsed.subtotal, closeTo(24.71, 0.001));
      expect(parsed.igv, closeTo(3.29, 0.001));
      expect(parsed.items, hasLength(3));
      expect(parsed.items[0].description, 'POLLO A LA BRASA 1/4');
      expect(parsed.items[0].quantity, 1);
      expect(parsed.items[0].total, closeTo(18.00, 0.001));
      expect(parsed.items[1].description, 'CHICHA MORADA');
      expect(parsed.items[1].unitPrice, closeTo(6.00, 0.001));
      expect(parsed.items[2].description, 'PORCION PAPAS');
      expect(parsed.items[2].quantity, 2);
      expect(parsed.items[2].unitPrice, closeTo(2.00, 0.001));
      expect(parsed.confidence, ReceiptConfidence.high);
      expect(parsed.warnings, isEmpty);
    });

    test('usa la suma de ítems si no encuentra total', () {
      const raw = '''FARMACIA BOTICA SALUD
RUC 10987654321
FECHA 05/05/2026
1 PARACETAMOL 5.00
2 IBUPROFENO 12.00''';

      final parsed = ReceiptParser.parse(raw);

      expect(parsed.merchant, 'FARMACIA BOTICA SALUD');
      expect(parsed.ruc, '10987654321');
      expect(parsed.total, closeTo(17.00, 0.001));
      expect(parsed.items, hasLength(2));
      expect(parsed.items[1].quantity, 2);
      expect(parsed.items[1].unitPrice, closeTo(6.00, 0.001));
      expect(parsed.confidence, ReceiptConfidence.low);
      expect(
        parsed.warnings,
        contains('No se detectó el total; se usó la suma de ítems.'),
      );
    });

    test('resta descuentos del recibo', () {
      const raw = '''RESTAURANTE EL SOL
RUC: 20123456789
FECHA: 10/10/2026
1 MENU DEL DIA 12.00
DESCUENTO -2.00
TOTAL 10.00''';

      final parsed = ReceiptParser.parse(raw);

      expect(parsed.total, closeTo(10.00, 0.001));
      expect(parsed.items, hasLength(2));
      expect(parsed.items.last.total, closeTo(-2.00, 0.001));
      expect(parsed.confidence, ReceiptConfidence.high);
    });

    test('detecta total sin ítems y avisa', () {
      const raw = '''TIENDA LA ESQUINA
RUC 10456789012
FECHA 02-12-2026
TOTAL S/ 15.50''';

      final parsed = ReceiptParser.parse(raw);

      expect(parsed.merchant, 'TIENDA LA ESQUINA');
      expect(parsed.ruc, '10456789012');
      expect(parsed.date, DateTime(2026, 12, 2));
      expect(parsed.total, closeTo(15.50, 0.001));
      expect(parsed.items, isEmpty);
      expect(parsed.confidence, ReceiptConfidence.medium);
      expect(
        parsed.warnings,
        contains('No se detectaron ítems; revisa el total manualmente.'),
      );
    });

    test('usa la fecha de respaldo cuando no detecta fecha', () {
      const raw = '''BODEGA CENTRAL
TOTAL 9.90''';
      final fallback = DateTime(2026, 1, 2);

      final parsed = ReceiptParser.parse(raw, fallbackDate: fallback);

      expect(parsed.date, fallback);
      expect(parsed.total, closeTo(9.90, 0.001));
      expect(parsed.confidence, ReceiptConfidence.low);
      expect(
        parsed.warnings,
        contains('No se detectó la fecha; se usó la fecha de hoy.'),
      );
    });
  });

  group('suggestCategoryId', () {
    test('sugiere categorías por palabras clave', () {
      expect(
        suggestCategoryId('POLLERIA EL BUEN SABOR SAC pollo a la brasa'),
        'cat_comida',
      );
      expect(suggestCategoryId('FARMACIA BOTICA SALUD'), 'cat_salud');
      expect(suggestCategoryId('UBER TRIP'), 'cat_transporte');
    });

    test('devuelve null sin coincidencias', () {
      expect(suggestCategoryId('XYZ 123'), isNull);
    });
  });
}
