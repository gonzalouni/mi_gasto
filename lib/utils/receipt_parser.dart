import '../models/receipt.dart';

class ReceiptParser {
  static ParsedReceipt parse(String rawText, {DateTime? fallbackDate}) {
    final text = rawText.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final lines = text
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
    final upper = lines.map((line) => line.toUpperCase()).toList();
    final warnings = <String>[];

    final ruc = _detectRuc(upper);
    final merchant = _detectMerchant(lines, upper);
    final date = _detectDate(upper);
    final totalCandidate = _findTotal(upper);
    final subtotal = _findAmountForKeywords(
      upper,
      const ['SUBTOTAL', 'SUB TOTAL', 'BASE IMPONIBLE', 'OP. GRAVADAS'],
    );
    final igv = _findAmountForKeywords(
      upper,
      const ['IGV', 'IVA', 'IMPUESTO'],
    );
    final items = _detectItems(lines, upper);

    double total;
    ReceiptConfidence confidence;

    if (totalCandidate != null) {
      total = totalCandidate.value;
      if (items.isEmpty) {
        warnings.add('No se detectaron ítems; revisa el total manualmente.');
        confidence = date == null
            ? ReceiptConfidence.low
            : ReceiptConfidence.medium;
      } else {
        final itemsTotal = _sumItems(items);
        final diff = (itemsTotal - total).abs();
        final tolerance = total.abs() * 0.05 > 0.10 ? total.abs() * 0.05 : 0.10;
        if (diff <= tolerance) {
          confidence = date == null
              ? ReceiptConfidence.medium
              : ReceiptConfidence.high;
        } else {
          warnings.add('La suma de ítems no coincide con el total.');
          confidence = ReceiptConfidence.low;
        }
      }
    } else if (items.isNotEmpty) {
      total = _sumItems(items);
      warnings.add('No se detectó el total; se usó la suma de ítems.');
      confidence = ReceiptConfidence.low;
    } else {
      total = _fallbackTotal(upper) ?? 0;
      warnings.add('No se detectó el total; revisa el monto.');
      confidence = ReceiptConfidence.low;
    }

    if (date == null) {
      warnings.add('No se detectó la fecha; se usó la fecha de hoy.');
    }

    return ParsedReceipt(
      merchant: merchant,
      ruc: ruc,
      date: date ?? fallbackDate ?? DateTime.now(),
      subtotal: subtotal,
      igv: igv,
      total: total,
      items: items,
      rawText: text,
      confidence: confidence,
      warnings: warnings,
    );
  }

  static final RegExp _moneyPattern = RegExp(
    r'(?:(?:S\/\.?|S\/|\$)\s*-?\d{1,3}(?:[.,]\d{3})*(?:[.,]\d{1,2})?)|(?:-?\d{1,3}(?:[.,]\d{3})*(?:[.,]\d{1,2})(?![.,\d]))',
    caseSensitive: false,
  );

  static final RegExp _quantityPattern = RegExp(
    r'(\d+(?:[.,]\d+)?)\s*(?:x|X|UN|UND|UNI|UNID|KG|LT|L|GR|G)\b',
  );

  static const Set<String> _noiseTokens = {
    'RUC',
    'DNI',
    'BOLETA',
    'FACTURA',
    'TICKET',
    'RECIBO',
    'FECHA',
    'HORA',
    'CAJA',
    'CAJERO',
    'VENDEDOR',
    'TERMINAL',
    'SERIE',
    'NUMERO',
    'NRO',
    'CLIENTE',
    'TELEFONO',
    'TELF',
    'CEL',
    'CELULAR',
    'DIRECCION',
    'AV',
    'AVENIDA',
    'CALLE',
    'JR',
    'JIRON',
    'URB',
    'MESA',
    'ATENDIDO',
    'MOZO',
    'GRACIAS',
    'VUELVA',
    'TOTAL',
    'SUBTOTAL',
    'IGV',
    'IVA',
    'IMPUESTO',
    'DESCUENTO',
    'DSCTO',
    'CAMBIO',
    'VUELTO',
    'EFECTIVO',
    'TARJETA',
    'YAPE',
    'PLIN',
    'PAGO',
    'RECIBIDO',
    'SON',
    'REDONDEO',
    'OP',
    'OPERACION',
    'EXONERADA',
    'EXONERADAS',
    'EXONERADO',
    'EXONERADOS',
    'INAFECTA',
    'INAFECTAS',
    'INAFECTO',
    'INAFECTOS',
    'GRAVADA',
    'GRAVADAS',
    'GRAVADO',
    'GRAVADOS',
    'BASE',
    'MONEDA',
    'TIP',
    'TIPO',
    'CANT',
    'CANTIDAD',
    'PRECIO',
    'IMPORTE',
    'CODIGO',
    'COD',
    'ARTICULO',
    'DESCRIPCION',
    'UNIDAD',
    'MEDIDA',
    'PESO',
  };

  static const Set<String> _excludedTotalTokens = {
    'SUBTOTAL',
    'IGV',
    'IVA',
    'IMPUESTO',
    'DESCUENTO',
    'DSCTO',
    'VUELTO',
    'CAMBIO',
    'RECIBIDO',
    'EFECTIVO',
    'TARJETA',
    'YAPE',
    'PLIN',
    'REDONDEO',
    'OPERACION',
    'EXONERADA',
    'EXONERADAS',
    'EXONERADO',
    'EXONERADOS',
    'INAFECTA',
    'INAFECTAS',
    'INAFECTO',
    'INAFECTOS',
    'GRAVADA',
    'GRAVADAS',
    'GRAVADO',
    'GRAVADOS',
    'BASE',
  };

  static List<_AmountToken> _amountsWithPositions(String line) {
    final tokens = <_AmountToken>[];
    for (final match in _moneyPattern.allMatches(line)) {
      final value = _parseAmount(match.group(0)!);
      if (value == null) continue;
      tokens.add(_AmountToken(value: value, start: match.start));
    }
    return tokens;
  }

  static double? _parseAmount(String raw) {
    var value = raw
        .toUpperCase()
        .replaceAll(RegExp(r'S\/\.?'), '')
        .replaceAll(r'$', '')
        .trim();
    value = value.replaceAll(RegExp(r'[^0-9,.\-]'), '');
    if (value.isEmpty || value == '-' || value == '.' || value == ',') {
      return null;
    }
    final lastComma = value.lastIndexOf(',');
    final lastDot = value.lastIndexOf('.');
    String normalized;
    if (lastComma >= 0 && lastDot >= 0) {
      if (lastComma > lastDot) {
        normalized = value.replaceAll('.', '').replaceAll(',', '.');
      } else {
        normalized = value.replaceAll(',', '');
      }
    } else if (lastComma >= 0) {
      final decimals = value.length - lastComma - 1;
      normalized =
          decimals == 2 ? value.replaceAll(',', '.') : value.replaceAll(',', '');
    } else {
      normalized = value;
    }
    return double.tryParse(normalized);
  }

  static double? _looseAmount(String line) {
    final tokens = RegExp(r'-?\d+(?:[.,]\d+)*')
        .allMatches(line)
        .map((match) => match.group(0)!)
        .toList();
    double? result;
    for (final token in tokens) {
      final value = _parseAmount(token);
      if (value == null || value.abs() >= 1000000) continue;
      result = value;
    }
    return result;
  }

  static String _normalize(String line) => line
      .toUpperCase()
      .replaceAll(RegExp(r'[^A-Z0-9ÁÉÍÓÚÑ]+'), ' ')
      .trim();

  static Set<String> _tokens(String line) => _normalize(line)
      .split(' ')
      .where((token) => token.isNotEmpty)
      .toSet();

  static bool _isNoiseLine(String line) =>
      _tokens(line).any(_noiseTokens.contains);

  static bool _isDiscount(String line) =>
      line.contains('DESCUENTO') ||
      line.contains('DSCTO') ||
      line.contains('PROMO') ||
      line.contains('BONIFICACION');

  static bool _isTotalsLine(String line) {
    final normalized = _normalize(line);
    final tokens = _tokens(line);
    if (tokens.contains('SUBTOTAL') ||
        tokens.contains('IGV') ||
        tokens.contains('IVA') ||
        tokens.contains('IMPUESTO')) {
      return true;
    }
    if (tokens.contains('TOTAL')) return true;
    if (normalized.contains('SUB TOTAL')) return true;
    if (normalized.contains('OP GRAVADAS') ||
        normalized.contains('OP EXONERADAS')) {
      return true;
    }
    if (normalized.contains('A PAGAR') ||
        normalized.contains('IMPORTE TOTAL')) {
      return true;
    }
    if (normalized.startsWith('SON ') || normalized == 'SON') return true;
    return false;
  }

  static int _itemsStopIndex(List<String> upper) {
    for (var i = 0; i < upper.length; i++) {
      if (_isTotalsLine(upper[i])) return i;
    }
    return upper.length;
  }

  static List<ReceiptItem> _detectItems(
    List<String> lines,
    List<String> upper,
  ) {
    final items = <ReceiptItem>[];
    final stop = _itemsStopIndex(upper);
    var i = 0;
    while (i < stop) {
      var line = lines[i];
      var up = upper[i];
      final isDiscount = _isDiscount(up);

      if (!isDiscount && _isNoiseLine(up)) {
        i++;
        continue;
      }

      var amounts = _amountsWithPositions(line);

      if (amounts.isEmpty && !isDiscount && i + 1 < stop) {
        final next = lines[i + 1];
        final nextUp = upper[i + 1];
        final nextAmounts = _amountsWithPositions(next);
        if (nextAmounts.isNotEmpty &&
            !_isNoiseLine(nextUp) &&
            _looksLikeContinuation(next, nextAmounts)) {
          line = '$line ${next.trim()}';
          up = '$up ${nextUp.trim()}';
          amounts = _amountsWithPositions(line);
          i++;
        }
      }

      i++;

      if (amounts.isEmpty && !isDiscount) continue;
      if (amounts.isEmpty) continue;

      final description = _descriptionOf(line, amounts);
      if (description.isEmpty && !isDiscount) continue;

      final values = amounts.map((token) => token.value).toList();
      var total = values.last;
      if (isDiscount) total = -total.abs();
      if (total == 0 || total.abs() > 100000) continue;

      double quantity = 1;
      double unitPrice = total.abs();
      final quantityMatch = _quantityPattern.firstMatch(line);
      if (quantityMatch != null) {
        quantity = _parseAmount(quantityMatch.group(1)!) ?? 1;
        if (quantity <= 0) quantity = 1;
        if (values.length >= 2) {
          unitPrice = values[values.length - 2].abs();
        } else {
          unitPrice = total.abs() / quantity;
        }
      } else {
        final leadingQuantity = RegExp(
          r'^\s*(\d{1,3}(?:[.,]\d+)?)\s+[A-Za-zÁÉÍÓÚÑáéíóúñ]',
        ).firstMatch(line);
        final parsedQuantity = leadingQuantity == null
            ? null
            : _parseAmount(leadingQuantity.group(1)!);
        if (parsedQuantity != null &&
            parsedQuantity > 0 &&
            parsedQuantity <= 999) {
          quantity = parsedQuantity;
          if (values.length >= 2) {
            unitPrice = values[values.length - 2].abs();
          } else {
            unitPrice = total.abs() / quantity;
          }
        } else if (values.length >= 3) {
          quantity = values[values.length - 3];
          unitPrice = values[values.length - 2].abs();
          if (quantity <= 0) quantity = 1;
        }
      }

      if (unitPrice <= 0) unitPrice = total.abs();

      items.add(ReceiptItem(
        description: description.isEmpty ? 'Ítem' : description,
        quantity: quantity,
        unitPrice: unitPrice,
        total: total,
      ));
    }
    return items;
  }

  static bool _looksLikeContinuation(
    String line,
    List<_AmountToken> amounts,
  ) {
    final prefix = line.substring(0, amounts.first.start).trim();
    if (prefix.isEmpty) return true;
    final words = prefix.split(RegExp(r'\s+')).where((word) => word.isNotEmpty);
    if (words.length > 2) return false;
    return !_isNoiseLine(line.toUpperCase());
  }

  static String _descriptionOf(String line, List<_AmountToken> amounts) {
    var description = line.substring(0, amounts.first.start).trim();
    description = description.replaceAll(_quantityPattern, ' ');
    description = description.replaceAll(RegExp(r'^[\d\s#*.\-]+'), '');
    description = description.replaceAll(RegExp(r'\s{2,}'), ' ');
    description = description.replaceAll(RegExp(r'[.,;:\-]+$'), '').trim();
    if (description.isEmpty) return '';
    if (!RegExp(r'[A-Za-zÁÉÍÓÚÑáéíóúñ]').hasMatch(description)) return '';
    return description;
  }

  static double _sumItems(List<ReceiptItem> items) =>
      items.fold<double>(0, (sum, item) => sum + item.total);

  static _TotalCandidate? _findTotal(List<String> upper) {
    _TotalCandidate? best;
    for (var i = 0; i < upper.length; i++) {
      final line = upper[i];
      if (_isExcludedTotal(line)) continue;
      final score = _totalScore(line);
      if (score == 0) continue;
      final strict = _amountsWithPositions(line);
      final value = strict.isNotEmpty ? strict.last.value : _looseAmount(line);
      if (value == null || value <= 0) continue;
      final candidate = _TotalCandidate(value: value, score: score);
      if (best == null || candidate.score >= best.score) best = candidate;
    }
    return best;
  }

  static bool _isExcludedTotal(String line) {
    final normalized = _normalize(line);
    if (normalized.contains('SUB TOTAL')) return true;
    if (normalized.contains('BASE IMPONIBLE')) return true;
    if (normalized.contains('TOTAL ITEMS')) return true;
    if (normalized.contains('TOTAL ARTICULOS')) return true;
    if (normalized.contains('TOTAL UNIDADES')) return true;
    return _tokens(line).any(_excludedTotalTokens.contains);
  }

  static int _totalScore(String line) {
    if (RegExp(r'TOTAL\s*(A\s*)?PAGAR|IMPORTE\s*TOTAL|MONTO\s*TOTAL')
        .hasMatch(line)) {
      return 4;
    }
    if (line.contains('A PAGAR')) return 3;
    if (RegExp(r'\bTOTAL\b').hasMatch(line)) return 2;
    return 0;
  }

  static double? _findAmountForKeywords(
    List<String> upper,
    List<String> keywords,
  ) {
    for (final line in upper) {
      final normalized = _normalize(line);
      final tokens = _tokens(line);
      final matches = keywords.any((keyword) {
        final normalizedKeyword = _normalize(keyword);
        if (normalizedKeyword.contains(' ')) {
          return normalized.contains(normalizedKeyword);
        }
        return tokens.contains(normalizedKeyword);
      });
      if (!matches) continue;
      final strict = _amountsWithPositions(line);
      if (strict.isNotEmpty) return strict.last.value;
      final loose = _looseAmount(line);
      if (loose != null) return loose;
    }
    return null;
  }

  static double? _fallbackTotal(List<String> upper) {
    for (var i = upper.length - 1; i >= 0; i--) {
      if (_isNoiseLine(upper[i])) continue;
      final strict = _amountsWithPositions(upper[i]);
      if (strict.isNotEmpty) return strict.last.value;
    }
    return null;
  }

  static String _detectRuc(List<String> upper) {
    for (final line in upper) {
      if (!line.contains('RUC')) continue;
      final match = RegExp(r'\b(\d{11})\b').firstMatch(line);
      if (match != null) return match.group(1)!;
    }
    final match = RegExp(r'\b(\d{11})\b').firstMatch(upper.join(' '));
    return match?.group(1) ?? '';
  }

  static String _detectMerchant(List<String> lines, List<String> upper) {
    String? best;
    var bestScore = -1;
    final limit = lines.length < 8 ? lines.length : 8;
    for (var i = 0; i < limit; i++) {
      final line = lines[i];
      final up = upper[i];
      if (_isNoiseLine(up)) continue;
      if (RegExp(r'\d{5,}').hasMatch(up)) continue;
      final letters = RegExp(r'[A-ZÁÉÍÓÚÑ]').allMatches(up).length;
      if (letters < 3) continue;
      if (RegExp(r'^(BOLETA|FACTURA|TICKET|RECIBO)').hasMatch(up)) continue;
      var score = 10 - i;
      if (RegExp(r'S\.?A\.?C|E\.?I\.?R\.?L|S\.?A\.?').hasMatch(up)) score += 3;
      if (RegExp(
        r'RESTAURANTE|CAFE|CAFETERIA|MARKET|BODEGA|FARMACIA|GRIFO|TIENDA|PANADERIA|SUPERMERCADO|POLLERIA|CHIFA|CEVICHERIA|BAR',
      ).hasMatch(up)) {
        score += 4;
      }
      if (score > bestScore) {
        bestScore = score;
        best = line;
      }
    }
    if (best == null) return 'Comercio';
    return best.replaceAll(RegExp(r'^[\s*#\-]+'), '').trim();
  }

  static DateTime? _detectDate(List<String> upper) {
    final preferred = upper.where((line) => line.contains('FECHA')).toList();
    for (final line in [...preferred, ...upper]) {
      final parsed = _parseDateLine(line);
      if (parsed != null) return parsed;
    }
    return null;
  }

  static DateTime? _parseDateLine(String line) {
    final yearFirst =
        RegExp(r'\b(\d{4})[/-](\d{1,2})[/-](\d{1,2})\b').firstMatch(line);
    if (yearFirst != null) {
      final year = int.parse(yearFirst.group(1)!);
      final month = int.parse(yearFirst.group(2)!);
      final day = int.parse(yearFirst.group(3)!);
      final date = _buildDate(year, month, day);
      if (date != null) return date;
    }

    final dayFirst =
        RegExp(r'\b(\d{1,2})[/-](\d{1,2})[/-](\d{2,4})\b').firstMatch(line);
    if (dayFirst != null) {
      var day = int.parse(dayFirst.group(1)!);
      var month = int.parse(dayFirst.group(2)!);
      var year = int.parse(dayFirst.group(3)!);
      if (year < 100) year += 2000;
      if (month > 12 && day <= 12) {
        final swap = day;
        day = month;
        month = swap;
      }
      final date = _buildDate(year, month, day);
      if (date != null) return date;
    }

    const monthNames = {
      'ENE': 1,
      'FEB': 2,
      'MAR': 3,
      'ABR': 4,
      'MAY': 5,
      'JUN': 6,
      'JUL': 7,
      'AGO': 8,
      'SET': 9,
      'SEP': 9,
      'OCT': 10,
      'NOV': 11,
      'DIC': 12,
    };
    final monthName = RegExp(
      r'\b(\d{1,2})\s*(?:DE\s*)?(ENE|FEB|MAR|ABR|MAY|JUN|JUL|AGO|SET|SEP|OCT|NOV|DIC)[A-Z]*\.?\s*(?:DE\s*)?(\d{2,4})\b',
    ).firstMatch(line);
    if (monthName != null) {
      final day = int.parse(monthName.group(1)!);
      final month = monthNames[monthName.group(2)]!;
      var year = int.parse(monthName.group(3)!);
      if (year < 100) year += 2000;
      final date = _buildDate(year, month, day);
      if (date != null) return date;
    }

    return null;
  }

  static DateTime? _buildDate(int year, int month, int day) {
    if (year < 2000 || year > 2100) return null;
    if (month < 1 || month > 12) return null;
    if (day < 1 || day > 31) return null;
    final date = DateTime(year, month, day);
    if (date.year != year || date.month != month || date.day != day) {
      return null;
    }
    return date;
  }
}

class _AmountToken {
  const _AmountToken({required this.value, required this.start});

  final double value;
  final int start;
}

class _TotalCandidate {
  const _TotalCandidate({required this.value, required this.score});

  final double value;
  final int score;
}
