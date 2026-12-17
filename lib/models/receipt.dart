import 'dart:convert';

enum ReceiptConfidence { high, medium, low }

class ReceiptItem {
  const ReceiptItem({
    required this.description,
    this.quantity = 1,
    this.unitPrice = 0,
    required this.total,
  });

  final String description;
  final double quantity;
  final double unitPrice;
  final double total;

  Map<String, dynamic> toMap() => {
        'description': description,
        'quantity': quantity,
        'unit_price': unitPrice,
        'total': total,
      };

  factory ReceiptItem.fromMap(Map<String, dynamic> map) => ReceiptItem(
        description: map['description'] as String? ?? '',
        quantity: (map['quantity'] as num?)?.toDouble() ?? 1,
        unitPrice: (map['unit_price'] as num?)?.toDouble() ?? 0,
        total: (map['total'] as num?)?.toDouble() ?? 0,
      );

  ReceiptItem copyWith({
    String? description,
    double? quantity,
    double? unitPrice,
    double? total,
  }) =>
      ReceiptItem(
        description: description ?? this.description,
        quantity: quantity ?? this.quantity,
        unitPrice: unitPrice ?? this.unitPrice,
        total: total ?? this.total,
      );
}

class Receipt {
  const Receipt({
    required this.id,
    this.transactionId,
    required this.merchant,
    this.ruc = '',
    required this.date,
    this.subtotal,
    this.igv,
    required this.total,
    required this.items,
    this.rawText = '',
    this.imagePath,
    required this.createdAt,
  });

  final String id;
  final String? transactionId;
  final String merchant;
  final String ruc;
  final DateTime date;
  final double? subtotal;
  final double? igv;
  final double total;
  final List<ReceiptItem> items;
  final String rawText;
  final String? imagePath;
  final DateTime createdAt;

  Map<String, dynamic> toMap() => {
        'id': id,
        'transaction_id': transactionId,
        'merchant': merchant,
        'ruc': ruc,
        'receipt_date': date.millisecondsSinceEpoch,
        'subtotal': subtotal,
        'igv': igv,
        'total': total,
        'items_json': jsonEncode(items.map((item) => item.toMap()).toList()),
        'raw_text': rawText,
        'image_path': imagePath,
        'created_at': createdAt.millisecondsSinceEpoch,
      };

  factory Receipt.fromMap(Map<String, dynamic> map) {
    final items = <ReceiptItem>[];
    final rawItems = map['items_json'];
    if (rawItems is String && rawItems.isNotEmpty) {
      final decoded = jsonDecode(rawItems);
      if (decoded is List) {
        for (final item in decoded) {
          if (item is Map) {
            items.add(ReceiptItem.fromMap(Map<String, dynamic>.from(item)));
          }
        }
      }
    }
    return Receipt(
      id: map['id'] as String,
      transactionId: map['transaction_id'] as String?,
      merchant: map['merchant'] as String? ?? '',
      ruc: map['ruc'] as String? ?? '',
      date: DateTime.fromMillisecondsSinceEpoch(map['receipt_date'] as int),
      subtotal: (map['subtotal'] as num?)?.toDouble(),
      igv: (map['igv'] as num?)?.toDouble(),
      total: (map['total'] as num?)?.toDouble() ?? 0,
      items: items,
      rawText: map['raw_text'] as String? ?? '',
      imagePath: map['image_path'] as String?,
      createdAt:
          DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int),
    );
  }

  Receipt copyWith({
    String? id,
    String? transactionId,
    String? merchant,
    String? ruc,
    DateTime? date,
    double? subtotal,
    double? igv,
    double? total,
    List<ReceiptItem>? items,
    String? rawText,
    String? imagePath,
    DateTime? createdAt,
  }) =>
      Receipt(
        id: id ?? this.id,
        transactionId: transactionId ?? this.transactionId,
        merchant: merchant ?? this.merchant,
        ruc: ruc ?? this.ruc,
        date: date ?? this.date,
        subtotal: subtotal ?? this.subtotal,
        igv: igv ?? this.igv,
        total: total ?? this.total,
        items: items ?? this.items,
        rawText: rawText ?? this.rawText,
        imagePath: imagePath ?? this.imagePath,
        createdAt: createdAt ?? this.createdAt,
      );
}

class ParsedReceipt {
  const ParsedReceipt({
    required this.merchant,
    required this.ruc,
    required this.date,
    required this.total,
    required this.items,
    required this.rawText,
    required this.confidence,
    this.subtotal,
    this.igv,
    this.imagePath,
    this.warnings = const [],
  });

  final String merchant;
  final String ruc;
  final DateTime date;
  final double? subtotal;
  final double? igv;
  final double total;
  final List<ReceiptItem> items;
  final String rawText;
  final String? imagePath;
  final ReceiptConfidence confidence;
  final List<String> warnings;

  ParsedReceipt copyWith({
    String? merchant,
    String? ruc,
    DateTime? date,
    double? subtotal,
    double? igv,
    double? total,
    List<ReceiptItem>? items,
    String? rawText,
    String? imagePath,
    ReceiptConfidence? confidence,
    List<String>? warnings,
  }) =>
      ParsedReceipt(
        merchant: merchant ?? this.merchant,
        ruc: ruc ?? this.ruc,
        date: date ?? this.date,
        subtotal: subtotal ?? this.subtotal,
        igv: igv ?? this.igv,
        total: total ?? this.total,
        items: items ?? this.items,
        rawText: rawText ?? this.rawText,
        imagePath: imagePath ?? this.imagePath,
        confidence: confidence ?? this.confidence,
        warnings: warnings ?? this.warnings,
      );
}
