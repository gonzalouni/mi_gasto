import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../../utils/formatters.dart';
import '../../widgets/app_icon.dart';
import '../models/split_models.dart';

/// Resultado confirmado por el usuario tras revisar la lectura OCR.
class OcrReviewResult {
  const OcrReviewResult({
    required this.items,
    this.merchant,
  });

  final List<SplitItem> items;
  final String? merchant;
}

class _DraftOcrItem {
  _DraftOcrItem({
    required this.id,
    required String name,
    required this.quantity,
    required double unitPrice,
  })  : nameCtrl = TextEditingController(text: name),
        priceCtrl = TextEditingController(
          text: unitPrice > 0 ? unitPrice.toStringAsFixed(2) : '',
        );

  final String id;
  final TextEditingController nameCtrl;
  final TextEditingController priceCtrl;
  int quantity;

  double get unitPrice =>
      double.tryParse(priceCtrl.text.replaceAll(',', '.').trim()) ?? 0.0;

  double get subtotal => unitPrice * quantity;

  bool get isValid => nameCtrl.text.trim().isNotEmpty && unitPrice > 0;

  void dispose() {
    nameCtrl.dispose();
    priceCtrl.dispose();
  }
}

/// Pantalla interactiva para revisar, corregir y confirmar los ítems
/// extraídos por OCR antes de agregarlos a la cuenta compartida.
class OcrReviewScreen extends StatefulWidget {
  const OcrReviewScreen({
    super.key,
    required this.receiptPath,
    required this.initialItems,
    required this.currency,
    this.initialMerchant,
    this.ocrWarning,
  });

  final String receiptPath;
  final List<SplitItem> initialItems;
  final String currency;
  final String? initialMerchant;
  final String? ocrWarning;

  @override
  State<OcrReviewScreen> createState() => _OcrReviewScreenState();
}

class _OcrReviewScreenState extends State<OcrReviewScreen> {
  static const _uuid = Uuid();

  late final TextEditingController _merchantCtrl;
  late final List<_DraftOcrItem> _drafts;
  final ScrollController _scrollCtrl = ScrollController();

  @override
  void initState() {
    super.initState();
    _merchantCtrl = TextEditingController(text: widget.initialMerchant ?? '');
    _drafts = widget.initialItems
        .map(
          (item) => _DraftOcrItem(
            id: item.id.isNotEmpty ? item.id : _uuid.v4(),
            name: item.name,
            quantity: item.quantity <= 0 ? 1 : item.quantity,
            unitPrice: item.unitPrice,
          ),
        )
        .toList();

    if (_drafts.isEmpty) {
      _drafts.add(
        _DraftOcrItem(
          id: _uuid.v4(),
          name: '',
          quantity: 1,
          unitPrice: 0,
        ),
      );
    }
  }

  @override
  void dispose() {
    _merchantCtrl.dispose();
    _scrollCtrl.dispose();
    for (final d in _drafts) {
      d.dispose();
    }
    super.dispose();
  }

  double get _totalAmount =>
      _drafts.fold<double>(0.0, (sum, item) => sum + item.subtotal);

  int get _validCount => _drafts.where((d) => d.isValid).length;

  void _addEmptyItem() {
    setState(() {
      _drafts.add(
        _DraftOcrItem(
          id: _uuid.v4(),
          name: '',
          quantity: 1,
          unitPrice: 0,
        ),
      );
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollCtrl.hasClients) return;
      _scrollCtrl.animateTo(
        _scrollCtrl.position.maxScrollExtent + 120,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  void _removeItem(int index) {
    final removed = _drafts[index];
    final backupName = removed.nameCtrl.text;
    final backupQty = removed.quantity;
    final backupPrice = removed.unitPrice;
    final backupId = removed.id;

    setState(() {
      _drafts.removeAt(index);
    });
    removed.dispose();

    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          backupName.trim().isNotEmpty
              ? 'Ítem "${backupName.trim()}" eliminado'
              : 'Ítem eliminado',
        ),
        action: SnackBarAction(
          label: 'Deshacer',
          onPressed: () {
            if (!mounted) return;
            setState(() {
              final insertAt = index.clamp(0, _drafts.length);
              _drafts.insert(
                insertAt,
                _DraftOcrItem(
                  id: backupId,
                  name: backupName,
                  quantity: backupQty,
                  unitPrice: backupPrice,
                ),
              );
            });
          },
        ),
      ),
    );
  }

  void _openFullReceiptPreview() {
    final file = File(widget.receiptPath);
    if (!file.existsSync()) return;

    showDialog<void>(
      context: context,
      barrierColor: Colors.black87,
      builder: (ctx) => Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: Stack(
          children: [
            Center(
              child: InteractiveViewer(
                minScale: 0.8,
                maxScale: 5.0,
                child: Image.file(file, fit: BoxFit.contain),
              ),
            ),
            SafeArea(
              child: Align(
                alignment: Alignment.topRight,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: IconButton.filledTonal(
                    onPressed: () => Navigator.of(ctx).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _confirmAndReturn() {
    final validItems = <SplitItem>[];
    var skippedInvalid = 0;

    for (final d in _drafts) {
      if (d.isValid) {
        validItems.add(
          SplitItem(
            id: d.id,
            name: d.nameCtrl.text.trim(),
            quantity: d.quantity,
            unitPrice: d.unitPrice,
            assignedParticipantIds: const [],
          ),
        );
      } else if (d.nameCtrl.text.trim().isNotEmpty || d.unitPrice > 0) {
        skippedInvalid++;
      }
    }

    if (validItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Completa al menos un ítem con descripción y precio mayor a 0.',
          ),
        ),
      );
      return;
    }

    if (skippedInvalid > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Hay $skippedInvalid ítem(s) incompletos. Complétalos o elimínalos antes de confirmar.',
          ),
        ),
      );
      return;
    }

    Navigator.of(context).pop(
      OcrReviewResult(
        items: validItems,
        merchant: _merchantCtrl.text.trim().isEmpty
            ? null
            : _merchantCtrl.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final receiptFile = File(widget.receiptPath);
    final hasReceiptImage = receiptFile.existsSync();

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const AppIcon('arrowLeft'),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text('Revisar boleta'),
        actions: [
          if (hasReceiptImage)
            IconButton(
              tooltip: 'Ver boleta completa',
              icon: const Icon(Icons.zoom_in_rounded),
              onPressed: _openFullReceiptPreview,
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              controller: _scrollCtrl,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                // Vista previa de boleta + comercio detectado
                if (hasReceiptImage) ...[
                  _ReceiptPreviewCard(
                    file: receiptFile,
                    onTapZoom: _openFullReceiptPreview,
                  ),
                  const SizedBox(height: 12),
                ],

                // Aviso amigable
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: widget.ocrWarning != null
                        ? scheme.errorContainer.withValues(alpha: 0.45)
                        : scheme.primaryContainer.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        widget.ocrWarning != null
                            ? Icons.info_outline_rounded
                            : Icons.auto_awesome_rounded,
                        size: 20,
                        color: widget.ocrWarning != null
                            ? scheme.error
                            : scheme.primary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          widget.ocrWarning ??
                              'Revisa los ítems leídos por el OCR. Puedes corregir nombres, cantidades o precios, eliminar los que sobren o añadir los que falten.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurface,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // Lugar / Comercio detectado (editable)
                TextField(
                  controller: _merchantCtrl,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    labelText: 'Lugar o comercio (opcional)',
                    hintText: 'Ej. Supermercado, Cine, Café...',
                    prefixIcon: const Icon(Icons.storefront_outlined, size: 20),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 16),

                // Encabezado de ítems
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Ítems detectados (${_drafts.length})',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _addEmptyItem,
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('Añadir ítem'),
                    ),
                  ],
                ),
                const SizedBox(height: 6),

                if (_drafts.isEmpty)
                  Card(
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(color: scheme.outlineVariant),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        children: [
                          Icon(
                            Icons.receipt_long_rounded,
                            size: 36,
                            color: scheme.primary,
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'No hay ítems en la lista',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Agrega los ítems manualmente viendo tu boleta arriba.',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  for (var i = 0; i < _drafts.length; i++)
                    Padding(
                      key: ValueKey(_drafts[i].id),
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _EditableOcrItemCard(
                        index: i + 1,
                        draft: _drafts[i],
                        currency: widget.currency,
                        onChanged: () => setState(() {}),
                        onIncrement: () => setState(() {
                          _drafts[i].quantity++;
                        }),
                        onDecrement: () => setState(() {
                          if (_drafts[i].quantity > 1) {
                            _drafts[i].quantity--;
                          }
                        }),
                        onDelete: () => _removeItem(i),
                      ),
                    ),

                const SizedBox(height: 6),
                OutlinedButton.icon(
                  onPressed: _addEmptyItem,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Añadir ítem faltante'),
                  style: OutlinedButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Barra inferior fija con resumen y botón de confirmación
          Container(
            decoration: BoxDecoration(
              color: scheme.surface,
              border: Border(
                top: BorderSide(color: scheme.outlineVariant),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  blurRadius: 8,
                  offset: const Offset(0, -2),
                ),
              ],
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '$_validCount ${_validCount == 1 ? 'ítem listo' : 'ítems listos'}',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          Text(
                            formatMoney(_totalAmount, widget.currency),
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: scheme.primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    FilledButton.icon(
                      onPressed: _validCount > 0 ? _confirmAndReturn : null,
                      icon: const Icon(Icons.check_rounded, size: 18),
                      label: Text(
                        'Confirmar (${_validCount > 0 ? _validCount : 0})',
                      ),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 14,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReceiptPreviewCard extends StatelessWidget {
  const _ReceiptPreviewCard({
    required this.file,
    required this.onTapZoom,
  });

  final File file;
  final VoidCallback onTapZoom;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTapZoom,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        height: 128,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: scheme.outlineVariant),
          color: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.file(
              file,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => Center(
                child: Icon(
                  Icons.receipt_long_rounded,
                  size: 36,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Colors.black.withValues(alpha: 0.55),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              left: 12,
              right: 12,
              bottom: 10,
              child: Row(
                children: [
                  const Icon(
                    Icons.zoom_in_rounded,
                    color: Colors.white,
                    size: 18,
                  ),
                  const SizedBox(width: 6),
                  const Expanded(
                    child: Text(
                      'Toca para ampliar la boleta y comparar montos',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EditableOcrItemCard extends StatelessWidget {
  const _EditableOcrItemCard({
    required this.index,
    required this.draft,
    required this.currency,
    required this.onChanged,
    required this.onIncrement,
    required this.onDecrement,
    required this.onDelete,
  });

  final int index;
  final _DraftOcrItem draft;
  final String currency;
  final VoidCallback onChanged;
  final VoidCallback onIncrement;
  final VoidCallback onDecrement;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hasError = !draft.isValid &&
        (draft.nameCtrl.text.trim().isNotEmpty || draft.unitPrice > 0);

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 12),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: hasError
              ? scheme.error.withValues(alpha: 0.7)
              : scheme.outlineVariant,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '$index',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onPrimaryContainer,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: draft.nameCtrl,
                  onChanged: (_) => onChanged(),
                  textCapitalization: TextCapitalization.sentences,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                  decoration: const InputDecoration(
                    hintText: 'Descripción del ítem',
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(vertical: 6),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Eliminar ítem',
                onPressed: onDelete,
                icon: Icon(
                  Icons.delete_outline_rounded,
                  size: 20,
                  color: scheme.error,
                ),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          const Divider(height: 12),
          Row(
            children: [
              // Stepper de cantidad
              Container(
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      onPressed: draft.quantity > 1 ? onDecrement : null,
                      icon: const Icon(Icons.remove_rounded, size: 16),
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        '${draft.quantity}',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: onIncrement,
                      icon: const Icon(Icons.add_rounded, size: 16),
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              // Precio unitario
              Expanded(
                child: TextField(
                  controller: draft.priceCtrl,
                  onChanged: (_) => onChanged(),
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(
                      RegExp(r'^\d*[.,]?\d{0,2}'),
                    ),
                  ],
                  decoration: InputDecoration(
                    labelText: 'Precio unit.',
                    prefixText: '$currency ',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                  ),
                ),
              ),
              if (draft.quantity > 1 && draft.unitPrice > 0) ...[
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      'Subtotal',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      formatMoney(draft.subtotal, currency),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
