import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';

import '../../models/transaction.dart';
import '../../providers/accounts_provider.dart';
import '../../providers/categories_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/transactions_provider.dart';
import '../../utils/formatters.dart';
import '../../widgets/app_icon.dart';
import '../models/split_models.dart';
import '../providers/split_vision_provider.dart';
import '../utils/hamilton_splitter.dart';

class SplitSessionDetailScreen extends StatefulWidget {
  const SplitSessionDetailScreen({super.key, required this.sessionId});

  final String sessionId;

  @override
  State<SplitSessionDetailScreen> createState() =>
      _SplitSessionDetailScreenState();
}

class _SplitSessionDetailScreenState extends State<SplitSessionDetailScreen> {
  String _view = 'items'; // 'items' | 'shares'

  @override
  Widget build(BuildContext context) {
    return Consumer2<SplitVisionProvider, SettingsProvider>(
      builder: (context, splitProvider, settings, _) {
        final session = splitProvider.byId(widget.sessionId);
        if (session == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Mesa no encontrada')),
            body: const Center(child: Text('La sesión ya no existe.')),
          );
        }

        final currency = settings.currency;
        final shares = _view == 'shares'
            ? HamiltonSplitter.calculateSessionShares(session)
            : const <String, ParticipantShare>{};
        final scheme = Theme.of(context).colorScheme;

        return Scaffold(
          appBar: AppBar(
            leading: IconButton(
              icon: const AppIcon('arrowLeft'),
              onPressed: () => Navigator.of(context).pop(),
            ),
            title: Text(session.title),
            actions: [
              IconButton(
                tooltip: 'Compartir resumen',
                icon: const AppIcon('upload'),
                onPressed: () => _shareSummary(
                  session,
                  HamiltonSplitter.calculateSessionShares(session),
                  currency,
                ),
              ),
              if (!session.isConfirmed)
                IconButton(
                  tooltip: 'Confirmar y cerrar mesa',
                  icon: const AppIcon('checklist'),
                  onPressed: () => _confirmCloseSession(context, session),
                ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              _SessionHeaderCard(
                session: session,
                currency: currency,
                onTipChanged: session.isConfirmed
                    ? null
                    : (tip) => splitProvider.updateTip(
                          sessionId: session.id,
                          tipPercent: tip,
                        ),
              ),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                    value: 'items',
                    label: Text('Platos (${session.items.length})'),
                    icon: const AppIcon('foodTray'),
                  ),
                  ButtonSegment(
                    value: 'shares',
                    label: Text(
                      'Cobros (${session.paidCount}/${session.participants.length})',
                    ),
                    icon: const AppIcon('wallet'),
                  ),
                ],
                selected: {_view},
                onSelectionChanged: (s) => setState(() => _view = s.first),
              ),
              const SizedBox(height: 12),
              if (_view == 'items') ...[
                _ParticipantsBar(
                  session: session,
                  onAddFriend: session.isConfirmed
                      ? null
                      : () => _showAddParticipantDialog(context, session.id),
                ),
                const SizedBox(height: 8),
                if (session.items.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        children: [
                          AppIcon('foodTray', size: 40, color: scheme.primary),
                          const SizedBox(height: 8),
                          const Text(
                            'Aún no hay platos en esta boleta',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Agrega los platos consumidos y toca los nombres de quienes compartieron cada uno.',
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  for (final item in session.items)
                    RepaintBoundary(
                      key: ValueKey(item.id),
                      child: _ItemAssignmentCard(
                        session: session,
                        item: item,
                        currency: currency,
                        onToggleParticipant: (participantId) =>
                            splitProvider.toggleParticipantOnItem(
                          sessionId: session.id,
                          itemId: item.id,
                          participantId: participantId,
                        ),
                        onDelete: session.isConfirmed
                            ? null
                            : () => splitProvider.removeItem(
                                  sessionId: session.id,
                                  itemId: item.id,
                                ),
                      ),
                    ),
              ] else ...[
                for (final participant in session.participants)
                  RepaintBoundary(
                    key: ValueKey(participant.id),
                    child: _ParticipantShareCard(
                      session: session,
                      participant: participant,
                      share: shares[participant.id] ??
                          ParticipantShare(
                            participantId: participant.id,
                            subtotalCents: 0,
                            tipCents: 0,
                            totalCents: 0,
                            itemCount: 0,
                          ),
                      currency: currency,
                      onRegisterPayment: () => _showPaymentDialog(
                        context,
                        session,
                        participant,
                        shares[participant.id]?.total ?? 0,
                        currency,
                      ),
                      onRecordInMiGasto: () => _showRecordInMiGastoDialog(
                        context,
                        session,
                        participant,
                        shares[participant.id]?.total ?? 0,
                        currency,
                      ),
                    ),
                  ),
              ],
            ],
          ),
          floatingActionButton: !session.isConfirmed && _view == 'items'
              ? FloatingActionButton.extended(
                  onPressed: () => _showAddItemDialog(context, session),
                  icon: const AppIcon('add'),
                  label: const Text('Añadir plato'),
                )
              : null,
        );
      },
    );
  }

  void _shareSummary(
    SplitSession session,
    Map<String, ParticipantShare> shares,
    String currency,
  ) {
    final buffer = StringBuffer()
      ..writeln('🧾 *SplitVision · ${session.title}*')
      ..writeln(
        session.merchant.isNotEmpty
            ? '📍 ${session.merchant}'
            : '📅 ${formatDate(session.createdAt, 'd MMM yyyy')}',
      )
      ..writeln('────────────────────');

    for (final p in session.participants) {
      final share = shares[p.id];
      final amount = formatMoney(share?.total ?? 0, currency);
      final status = p.isPaid ? '✅ Pagado (${p.paymentMethod})' : '⏳ Pendiente';
      buffer.writeln('• *${p.name}*: $amount — $status');
    }

    buffer
      ..writeln('────────────────────')
      ..writeln('Subtotal: ${formatMoney(session.subtotal, currency)}')
      ..writeln(
        'Propina (${session.tipPercent.toInt()}%): ${formatMoney(session.tipAmount, currency)}',
      )
      ..writeln('*Total Mesa: ${formatMoney(session.total, currency)}*');

    SharePlus.instance.share(
      ShareParams(
        text: buffer.toString(),
        subject: 'SplitVision · ${session.title}',
      ),
    );
  }

  Future<void> _confirmCloseSession(
    BuildContext context,
    SplitSession session,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Confirmar y cerrar cuenta'),
        content: Text(
          'La Máquina de Estados Finitos (FSM) pasará la boleta de '
          '${session.state.code} a CONFIRMADO.\n\n'
          'Una vez confirmada, los platos y montos quedan inmutables.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Confirmar FSM'),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;
    final error = await context.read<SplitVisionProvider>().transitionState(
          session.id,
          SplitReceiptState.confirmado,
        );
    if (!context.mounted) return;
    if (error != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error)));
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cuenta confirmada formalmente por la FSM.'),
        ),
      );
    }
  }

  Future<void> _showAddParticipantDialog(
    BuildContext context,
    String sessionId,
  ) async {
    final controller = TextEditingController();
    final added = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Añadir integrante a la mesa'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Nombre del amigo',
            hintText: 'Ej. Camila, Diego...',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Añadir'),
          ),
        ],
      ),
    );

    if (added == true && controller.text.trim().isNotEmpty && context.mounted) {
      await context.read<SplitVisionProvider>().addParticipant(
            sessionId: sessionId,
            name: controller.text.trim(),
          );
    }
  }

  Future<void> _showAddItemDialog(
    BuildContext context,
    SplitSession session,
  ) async {
    final nameCtrl = TextEditingController();
    final priceCtrl = TextEditingController();
    final qtyCtrl = TextEditingController(text: '1');

    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Añadir plato o bebida'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Descripción del plato',
                hintText: 'Ej. Ceviche Mixto',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: qtyCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                      labelText: 'Cant.',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: priceCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(
                        RegExp(r'^\d*[.,]?\d{0,2}'),
                      ),
                    ],
                    decoration: const InputDecoration(
                      labelText: 'Precio unitario',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );

    if (saved != true || !context.mounted) return;
    final name = nameCtrl.text.trim();
    final price =
        double.tryParse(priceCtrl.text.replaceAll(',', '.').trim()) ?? 0;
    final qty = int.tryParse(qtyCtrl.text.trim()) ?? 1;

    if (name.isEmpty || price <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Ingresa un nombre y precio válidos.')),
      );
      return;
    }

    await context.read<SplitVisionProvider>().addItem(
          sessionId: session.id,
          name: name,
          quantity: qty,
          unitPrice: price,
        );
  }

  Future<void> _showPaymentDialog(
    BuildContext context,
    SplitSession session,
    SplitParticipant participant,
    double shareAmount,
    String currency,
  ) async {
    var selectedMethod = participant.paymentMethod;
    var isPaid = participant.isPaid;
    final voucherCtrl = TextEditingController(text: participant.voucherRef);

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final rule = SplitPaymentRule.of(selectedMethod);
          return AlertDialog(
            title: Text('Pago de ${participant.name}'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Cuota calculada (Hamilton): ${formatMoney(shareAmount, currency)}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: selectedMethod,
                    decoration: const InputDecoration(
                      labelText: 'Método de pago (Tabla O(1))',
                      border: OutlineInputBorder(),
                    ),
                    items: SplitPaymentRule.table.values
                        .map(
                          (r) => DropdownMenuItem(
                            value: r.method,
                            child: Text(r.label),
                          ),
                        )
                        .toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setDialogState(() => selectedMethod = val);
                      }
                    },
                  ),
                  const SizedBox(height: 8),
                  Text(
                    rule.helperText,
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: voucherCtrl,
                    decoration: InputDecoration(
                      labelText: rule.requiresEvidence
                          ? 'Código de operación / Voucher *'
                          : 'Nota opcional',
                      hintText: rule.requiresEvidence
                          ? 'Ej. OP-938102'
                          : 'Pagado en mesa',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Marcar como pagado'),
                    value: isPaid,
                    onChanged: (v) => setDialogState(() => isPaid = v),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogCtx).pop(),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () async {
                  final err = await context
                      .read<SplitVisionProvider>()
                      .markParticipantPayment(
                        sessionId: session.id,
                        participantId: participant.id,
                        isPaid: isPaid,
                        paymentMethod: selectedMethod,
                        voucherRef: voucherCtrl.text,
                      );
                  if (!ctx.mounted) return;
                  if (err != null) {
                    ScaffoldMessenger.of(context)
                        .showSnackBar(SnackBar(content: Text(err)));
                  } else {
                    Navigator.of(dialogCtx).pop();
                  }
                },
                child: const Text('Guardar'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showRecordInMiGastoDialog(
    BuildContext context,
    SplitSession session,
    SplitParticipant participant,
    double shareAmount,
    String currency,
  ) async {
    final accounts = context.read<AccountsProvider>().accounts;
    final categories = context.read<CategoriesProvider>().byType('expense');

    if (accounts.isEmpty || categories.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Configura al menos una cuenta y categoría primero.'),
        ),
      );
      return;
    }

    var selectedAccountId = accounts.first.id;
    var selectedCategoryId = categories
        .firstWhere(
          (c) => c.id == 'cat_comida',
          orElse: () => categories.first,
        )
        .id;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Registrar en MiGasto'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Se registrará tu cuota de ${formatMoney(shareAmount, currency)} '
                'de "${session.title}" como gasto en tu balance personal.',
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: selectedAccountId,
                decoration: const InputDecoration(
                  labelText: 'Cuenta de origen',
                  border: OutlineInputBorder(),
                ),
                items: accounts
                    .map(
                      (a) => DropdownMenuItem(
                        value: a.id,
                        child: Text(a.name),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setDialogState(() => selectedAccountId = v);
                },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: selectedCategoryId,
                decoration: const InputDecoration(
                  labelText: 'Categoría',
                  border: OutlineInputBorder(),
                ),
                items: categories
                    .map(
                      (c) => DropdownMenuItem(
                        value: c.id,
                        child: Text(c.name),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setDialogState(() => selectedCategoryId = v);
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogCtx).pop(true),
              child: const Text('Registrar gasto'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || !context.mounted) return;

    final tx = AppTransaction(
      id: const Uuid().v4(),
      type: 'expense',
      amount: double.parse(shareAmount.toStringAsFixed(2)),
      accountId: selectedAccountId,
      categoryId: selectedCategoryId,
      date: DateTime.now(),
      note: 'SplitVision: ${session.title}'
          '${session.merchant.isNotEmpty ? ' (${session.merchant})' : ''}',
      createdAt: DateTime.now(),
    );

    await context.read<TransactionsProvider>().add(tx);
    if (!context.mounted) return;
    await context.read<SplitVisionProvider>().markRecordedInMiGasto(
          sessionId: session.id,
          participantId: participant.id,
        );
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Gasto registrado exitosamente en tu balance de MiGasto.'),
      ),
    );
  }
}

class _SessionHeaderCard extends StatelessWidget {
  const _SessionHeaderCard({
    required this.session,
    required this.currency,
    this.onTipChanged,
  });

  final SplitSession session;
  final String currency;
  final ValueChanged<double>? onTipChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: scheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    session.merchant.isNotEmpty
                        ? session.merchant
                        : 'Mesa grupal · ${formatDate(session.createdAt, 'd MMM')}',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: session.isConfirmed
                        ? Colors.green.shade700.withValues(alpha: 0.2)
                        : scheme.surface.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'FSM: ${session.state.code}',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              formatMoney(session.total, currency),
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: scheme.onPrimaryContainer,
                  ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Subtotal: ${formatMoney(session.subtotal, currency)}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                Expanded(
                  child: Text(
                    'Propina (${session.tipPercent.toInt()}%): '
                    '${formatMoney(session.tipAmount, currency)}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
            if (onTipChanged != null) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                children: [0.0, 5.0, 10.0, 15.0].map((tip) {
                  final selected = session.tipPercent == tip;
                  return ChoiceChip(
                    label: Text('Propina ${tip.toInt()}%'),
                    selected: selected,
                    onSelected: (_) => onTipChanged!(tip),
                  );
                }).toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ParticipantsBar extends StatelessWidget {
  const _ParticipantsBar({
    required this.session,
    this.onAddFriend,
  });

  final SplitSession session;
  final VoidCallback? onAddFriend;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final p in session.participants)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Chip(
                avatar: CircleAvatar(
                  backgroundColor: Color(p.colorValue),
                  child: Text(
                    p.name.substring(0, 1).toUpperCase(),
                    style: const TextStyle(
                      fontSize: 11,
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                label: Text(p.name),
              ),
            ),
          if (onAddFriend != null)
            ActionChip(
              avatar: const AppIcon('add', size: 16),
              label: const Text('Amigo'),
              onPressed: onAddFriend,
            ),
        ],
      ),
    );
  }
}

class _ItemAssignmentCard extends StatelessWidget {
  const _ItemAssignmentCard({
    required this.session,
    required this.item,
    required this.currency,
    required this.onToggleParticipant,
    this.onDelete,
  });

  final SplitSession session;
  final SplitItem item;
  final String currency;
  final ValueChanged<String> onToggleParticipant;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final assignedCount = item.assignedParticipantIds.length;
    final perPerson =
        assignedCount > 0 ? item.totalPrice / assignedCount : item.totalPrice;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${item.quantity}x ${item.name}',
                        style:
                            Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                      ),
                      Text(
                        '${formatMoney(perPerson, currency)} c/u · '
                        'Compartido entre $assignedCount',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                Text(
                  formatMoney(item.totalPrice, currency),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                if (onDelete != null)
                  IconButton(
                    icon: const AppIcon('trash', size: 18),
                    onPressed: onDelete,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: session.participants.map((p) {
                final isAssigned = item.assignedParticipantIds.contains(p.id);
                return FilterChip(
                  selected: isAssigned,
                  label: Text(p.name),
                  onSelected: session.isConfirmed
                      ? null
                      : (_) => onToggleParticipant(p.id),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }
}

class _ParticipantShareCard extends StatelessWidget {
  const _ParticipantShareCard({
    required this.session,
    required this.participant,
    required this.share,
    required this.currency,
    required this.onRegisterPayment,
    required this.onRecordInMiGasto,
  });

  final SplitSession session;
  final SplitParticipant participant;
  final ParticipantShare share;
  final String currency;
  final VoidCallback onRegisterPayment;
  final VoidCallback onRecordInMiGasto;

  @override
  Widget build(BuildContext context) {
    final rule = SplitPaymentRule.of(participant.paymentMethod);

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor:
                      Color(participant.colorValue).withValues(alpha: 0.2),
                  child: Text(
                    participant.name.substring(0, 1).toUpperCase(),
                    style: TextStyle(
                      color: Color(participant.colorValue),
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        participant.name,
                        style:
                            Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                      ),
                      Text(
                        'Consumo: ${formatMoney(share.subtotal, currency)} + '
                        'Propina: ${formatMoney(share.tip, currency)}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      formatMoney(share.total, currency),
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: participant.isPaid
                            ? Colors.green.withValues(alpha: 0.15)
                            : Colors.orange.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        participant.isPaid
                            ? 'Pagado (${rule.label})'
                            : 'Pendiente',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: participant.isPaid
                              ? Colors.green.shade700
                              : Colors.orange.shade800,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            if (participant.voucherRef.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                'Comprobante: ${participant.voucherRef}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (participant.isHost)
                  TextButton.icon(
                    onPressed:
                        participant.recordedInMiGasto ? null : onRecordInMiGasto,
                    icon: const AppIcon('wallet', size: 18),
                    label: Text(
                      participant.recordedInMiGasto
                          ? 'Guardado en MiGasto'
                          : 'Guardar en MiGasto',
                    ),
                  ),
                const SizedBox(width: 8),
                FilledButton.tonalIcon(
                  onPressed: onRegisterPayment,
                  icon: AppIcon(rule.icon, size: 18),
                  label: Text(
                    participant.isPaid ? 'Editar pago' : 'Validar pago',
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
