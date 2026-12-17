import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/receipt.dart';
import '../providers/settings_provider.dart';
import '../utils/formatters.dart';
import '../widgets/app_icon.dart';

class ReceiptReviewScreen extends StatefulWidget {
  const ReceiptReviewScreen({super.key, required this.parsed});

  final ParsedReceipt parsed;

  @override
  State<ReceiptReviewScreen> createState() => _ReceiptReviewScreenState();
}

class _ReceiptReviewScreenState extends State<ReceiptReviewScreen> {
  late final TextEditingController _merchantController;
  late final TextEditingController _rucController;
  late final TextEditingController _totalController;
  late DateTime _date;
  late List<ReceiptItem> _items;

  @override
  void initState() {
    super.initState();
    _merchantController =
        TextEditingController(text: widget.parsed.merchant);
    _rucController = TextEditingController(text: widget.parsed.ruc);
    _totalController =
        TextEditingController(text: _formatAmount(widget.parsed.total));
    _date = widget.parsed.date;
    _items = [...widget.parsed.items];
  }

  @override
  void dispose() {
    _merchantController.dispose();
    _rucController.dispose();
    _totalController.dispose();
    super.dispose();
  }

  String _formatAmount(double value) {
    if (value == value.roundToDouble()) return value.toInt().toString();
    return value.toStringAsFixed(2);
  }

  double? _parseNumber(String raw) =>
      double.tryParse(raw.trim().replaceAll(',', '.'));

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final currency = settings.currency;
    final symbol = kCurrencySymbols[currency] ?? currency;
    final total = _parseNumber(_totalController.text) ?? widget.parsed.total;
    final itemsTotal =
        _items.fold<double>(0, (sum, item) => sum + item.total);
    final diff = itemsTotal - total;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const AppIcon('arrowLeft'),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text('Revisar recibo'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _ConfidenceBanner(confidence: widget.parsed.confidence),
          if (widget.parsed.imagePath != null) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.file(
                File(widget.parsed.imagePath!),
                height: 180,
                width: double.infinity,
                fit: BoxFit.cover,
              ),
            ),
          ],
          const SizedBox(height: 16),
          TextField(
            controller: _merchantController,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Comercio',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _rucController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'RUC (opcional)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _totalController,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'Total',
                    prefixText: '$symbol ',
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const AppIcon('calendar'),
            title: Text(capitalize(formatDate(_date, "d 'de' MMMM 'de' y"))),
            trailing: const AppIcon('caretRight', size: 20),
            onTap: _pickDate,
          ),
          if (widget.parsed.subtotal != null || widget.parsed.igv != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                [
                  if (widget.parsed.subtotal != null)
                    'Subtotal ${formatMoney(widget.parsed.subtotal!, currency)}',
                  if (widget.parsed.igv != null)
                    'IGV ${formatMoney(widget.parsed.igv!, currency)}',
                ].join('  ·  '),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Ítems', style: Theme.of(context).textTheme.titleMedium),
              IconButton(
                icon: const AppIcon('addCircle'),
                tooltip: 'Añadir ítem',
                onPressed: () => _editItem(),
              ),
            ],
          ),
          if (_items.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('No se detectaron ítems. Puedes añadirlos a mano.'),
            )
          else
            for (var i = 0; i < _items.length; i++)
              _ItemCard(
                item: _items[i],
                currency: currency,
                onEdit: () => _editItem(item: _items[i], index: i),
                onDelete: () => setState(() => _items.removeAt(i)),
              ),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  const Expanded(child: Text('Suma de ítems')),
                  Text(
                    formatMoney(itemsTotal, currency),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ],
              ),
            ),
          ),
          if (_items.isNotEmpty && diff.abs() > 0.10)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'La suma de ítems no coincide con el total por '
                '${formatMoney(diff.abs(), currency)}.',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (widget.parsed.warnings.isNotEmpty) ...[
            const SizedBox(height: 12),
            Card(
              color: Theme.of(context)
                  .colorScheme
                  .surfaceContainerHighest
                  .withValues(alpha: 0.6),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final warning in widget.parsed.warnings)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const AppIcon('infoCircle', size: 16),
                            const SizedBox(width: 8),
                            Expanded(child: Text(warning)),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 8),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Texto detectado por OCR'),
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: SelectableText(
                  widget.parsed.rawText.isEmpty
                      ? 'Sin texto detectado.'
                      : widget.parsed.rawText,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _continue,
            icon: const AppIcon('check', size: 18),
            label: const Text('Continuar'),
          ),
        ],
      ),
    );
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) {
      setState(() => _date = picked);
    }
  }

  Future<void> _editItem({ReceiptItem? item, int? index}) async {
    final description =
        TextEditingController(text: item?.description ?? '');
    final quantity =
        TextEditingController(text: _formatAmount(item?.quantity ?? 1));
    final unitPrice =
        TextEditingController(text: _formatAmount(item?.unitPrice ?? 0));
    final total = TextEditingController(
      text: item == null ? '' : _formatAmount(item.total),
    );
    String? error;

    final result = await showDialog<ReceiptItem>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setState) => AlertDialog(
          title: Text(item == null ? 'Añadir ítem' : 'Editar ítem'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: description,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Descripción',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: quantity,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'Cantidad',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: unitPrice,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'P. unitario',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: total,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Total',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      error!,
                      style: TextStyle(
                          color: Theme.of(dialogContext).colorScheme.error),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () {
                final name = description.text.trim();
                final qty = _parseNumber(quantity.text);
                final unit = _parseNumber(unitPrice.text);
                final typedTotal = _parseNumber(total.text);
                if (name.isEmpty) {
                  setState(() => error = 'Escribe una descripción');
                  return;
                }
                if (qty == null || qty <= 0) {
                  setState(() => error = 'Ingresa una cantidad válida');
                  return;
                }
                if (unit == null || unit < 0) {
                  setState(() => error = 'Ingresa un precio válido');
                  return;
                }
                final resolvedTotal =
                    typedTotal != null && typedTotal > 0 ? typedTotal : qty * unit;
                if (resolvedTotal <= 0) {
                  setState(() => error = 'Ingresa un total válido');
                  return;
                }
                Navigator.of(dialogContext).pop(ReceiptItem(
                  description: name,
                  quantity: qty,
                  unitPrice: unit,
                  total: resolvedTotal,
                ));
              },
              child: const Text('Guardar'),
            ),
          ],
        ),
      ),
    );

    description.dispose();
    quantity.dispose();
    unitPrice.dispose();
    total.dispose();

    if (result == null || !mounted) return;
    setState(() {
      if (index == null) {
        _items.add(result);
      } else {
        _items[index] = result;
      }
    });
  }

  void _continue() {
    final total = _parseNumber(_totalController.text);
    if (total == null || total <= 0) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Ingresa un total válido')));
      return;
    }
    final merchant = _merchantController.text.trim();
    Navigator.of(context).pop(widget.parsed.copyWith(
      merchant: merchant.isEmpty ? 'Comercio' : merchant,
      ruc: _rucController.text.trim(),
      date: _date,
      total: total,
      items: List<ReceiptItem>.unmodifiable(_items),
    ));
  }
}

class _ConfidenceBanner extends StatelessWidget {
  const _ConfidenceBanner({required this.confidence});

  final ReceiptConfidence confidence;

  @override
  Widget build(BuildContext context) {
    final color = switch (confidence) {
      ReceiptConfidence.high => Colors.green.shade700,
      ReceiptConfidence.medium => Colors.orange.shade800,
      ReceiptConfidence.low => Colors.red.shade700,
    };
    final label = switch (confidence) {
      ReceiptConfidence.high => 'Confianza alta',
      ReceiptConfidence.medium => 'Confianza media',
      ReceiptConfidence.low => 'Confianza baja',
    };
    return Card(
      color: color.withValues(alpha: 0.12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            AppIcon(
              confidence == ReceiptConfidence.low ? 'infoCircle' : 'check',
              size: 20,
              color: color,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '$label. Revisa los datos antes de continuar.',
                style: TextStyle(color: color, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ItemCard extends StatelessWidget {
  const _ItemCard({
    required this.item,
    required this.currency,
    required this.onEdit,
    required this.onDelete,
  });

  final ReceiptItem item;
  final String currency;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.description),
                  Text(
                    '${item.quantity == item.quantity.roundToDouble() ? item.quantity.toInt() : item.quantity}'
                    ' × ${formatMoney(item.unitPrice, currency)}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            Text(
              formatMoney(item.total, currency),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            IconButton(
              icon: const AppIcon('edit', size: 18),
              tooltip: 'Editar',
              onPressed: onEdit,
            ),
            IconButton(
              icon: const AppIcon('trash', size: 18),
              tooltip: 'Eliminar',
              onPressed: onDelete,
            ),
          ],
        ),
      ),
    );
  }
}
