import 'dart:async';

import 'package:file_picker/file_picker.dart';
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
import '../services/split_api_client.dart';
import '../utils/hamilton_splitter.dart';
import 'ocr_review_screen.dart';
import 'smart_payment_sheet.dart';

class SplitSessionDetailScreen extends StatefulWidget {
  const SplitSessionDetailScreen({super.key, required this.sessionId});

  final String sessionId;

  @override
  State<SplitSessionDetailScreen> createState() =>
      _SplitSessionDetailScreenState();
}

class _SplitSessionDetailScreenState extends State<SplitSessionDetailScreen> {
  String _view = 'items'; // 'items' | 'shares'
  bool _scanningReceipt = false;

  @override
  Widget build(BuildContext context) {
    return Consumer2<SplitVisionProvider, SettingsProvider>(
      builder: (context, splitProvider, settings, _) {
        final session = splitProvider.byId(widget.sessionId);
        if (session == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Cuenta no encontrada')),
            body: const Center(child: Text('La cuenta ya no existe.')),
          );
        }

        final currency = settings.currency;
        final currentUsername = splitProvider.currentUsername;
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
                  currentUsername,
                ),
              ),
              if (!session.isConfirmed)
                IconButton(
                  tooltip: 'Confirmar y cerrar cuenta',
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
              ),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                    value: 'items',
                    label: Text('Ítems (${session.items.length})'),
                    icon: const AppIcon('shoppingBag'),
                  ),
                  ButtonSegment(
                    value: 'shares',
                    label: Text(
                      () {
                        final debtResult =
                            HamiltonSplitter.simplifyGroupDebts(session);
                        final debtors = session.participants
                            .where(
                              (p) => (debtResult.netBalanceCentsByParticipant[p.id] ?? 0) < 0,
                            )
                            .toList();
                        if (debtors.isEmpty) {
                          return 'Cobros (${session.paidCount}/${session.participants.length})';
                        }
                        final paidDebtors =
                            debtors.where((p) => p.isPaid).length;
                        return 'Cobros ($paidDebtors/${debtors.length})';
                      }(),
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
                  currentUsername: currentUsername,
                  onAddFriend: session.isConfirmed
                      ? null
                      : () => _showAddParticipantDialog(context, session.id),
                ),
                if (splitProvider.joinCodeFor(session.id) != null) ...[
                  const SizedBox(height: 8),
                  _GroupInviteCodeStrip(
                    code: splitProvider.joinCodeFor(session.id)!,
                    groupName: session.title,
                  ),
                ],
                if (!session.isConfirmed) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _scanningReceipt
                          ? null
                          : () => _scanReceiptForSession(context, session),
                      icon: _scanningReceipt
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const AppIcon('shoppingBag', size: 18),
                      label: Text(
                        _scanningReceipt
                            ? 'Leyendo boleta...'
                            : 'Escanear boleta (OCR)',
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                if (session.items.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        children: [
                          AppIcon('shoppingBag', size: 40, color: scheme.primary),
                          const SizedBox(height: 8),
                          const Text(
                            'Aún no hay ítems en esta cuenta',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Escanea una boleta o agrega ítems manualmente, y toca los nombres de quienes comparten cada gasto.',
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
                        currentUsername: currentUsername,
                        onToggleParticipant: (participantId) =>
                            splitProvider.toggleParticipantOnItem(
                          sessionId: session.id,
                          itemId: item.id,
                          participantId: participantId,
                        ),
                        onChangePayer: session.isConfirmed
                            ? null
                            : (payerId) => splitProvider.updateItemPayer(
                                  sessionId: session.id,
                                  itemId: item.id,
                                  payerId: payerId,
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
                _SimplifiedDebtsCard(
                  session: session,
                  result: HamiltonSplitter.simplifyGroupDebts(session),
                  currency: currency,
                  currentUsername: currentUsername,
                  onPayTransfer: (fromParticipant, toParticipant, amount) =>
                      _showPaymentDialog(
                    context,
                    session,
                    fromParticipant,
                    amount,
                    currency,
                    collector: toParticipant,
                  ),
                ),
                const SizedBox(height: 12),
                for (final participant in session.participants)
                  Builder(
                    builder: (_) {
                      final debtResult =
                          HamiltonSplitter.simplifyGroupDebts(session);
                      final netCents =
                          debtResult.netBalanceCentsByParticipant[participant.id] ?? 0;
                      SplitParticipant? collector;
                      for (final t in debtResult.transfers) {
                        if (t.fromParticipantId == participant.id) {
                          collector = session.participants
                              .where((p) => p.id == t.toParticipantId)
                              .firstOrNull;
                          break;
                        }
                      }
                      return RepaintBoundary(
                        key: ValueKey(participant.id),
                        child: _ParticipantShareCard(
                          session: session,
                          participant: participant,
                          currentUsername: currentUsername,
                          netCents: netCents,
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
                            collector: collector,
                          ),
                          onRecordInMiGasto: () => _showRecordInMiGastoDialog(
                            context,
                            session,
                            participant,
                            shares[participant.id]?.total ?? 0,
                            currency,
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ],
          ),
          floatingActionButton: !session.isConfirmed && _view == 'items'
              ? FloatingActionButton.extended(
                  onPressed: () => _showAddItemDialog(context, session),
                  icon: const AppIcon('add'),
                  label: const Text('Añadir ítem'),
                )
              : null,
        );
      },
    );
  }

  Future<void> _scanReceiptForSession(
    BuildContext context,
    SplitSession session,
  ) async {
    final splitProvider = context.read<SplitVisionProvider>();
    if (!splitProvider.hasServerConfigured) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Configura primero la URL del servidor en SplitVision para usar el escáner OCR.',
          ),
        ),
      );
      return;
    }

    final files = await FilePicker.pickFiles(type: FileType.image);
    if (files.isEmpty) return;
    final filePath = files.first.path;
    if (filePath == null || !context.mounted) return;

    setState(() => _scanningReceipt = true);
    final res = await splitProvider.scanReceiptWithBackend(filePath);
    if (!mounted) return;
    setState(() => _scanningReceipt = false);

    if (!context.mounted) return;
    final currency = context.read<SettingsProvider>().currency;
    final String? warning = !res.isSuccess
        ? (res.error ??
            'No se pudo leer la boleta automáticamente. Puedes ingresar los ítems viendo la foto arriba.')
        : res.items.isEmpty
            ? 'El OCR no detectó ítems con precio. Puedes añadirlos manualmente viendo la foto arriba.'
            : null;

    final reviewed = await Navigator.of(context).push<OcrReviewResult>(
      MaterialPageRoute(
        builder: (_) => OcrReviewScreen(
          receiptPath: filePath,
          initialItems: res.items,
          initialMerchant: res.merchant,
          currency: currency,
          ocrWarning: warning,
        ),
      ),
    );

    if (reviewed == null || reviewed.items.isEmpty || !context.mounted) return;
    await splitProvider.addItemsFromOcr(
      sessionId: session.id,
      ocrItems: reviewed.items,
      receiptPath: filePath,
      merchant: reviewed.merchant,
    );
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '${reviewed.items.length} ${reviewed.items.length == 1 ? 'ítem confirmado y agregado' : 'ítems confirmados y agregados'}.',
        ),
      ),
    );
  }

  void _shareSummary(
    SplitSession session,
    Map<String, ParticipantShare> shares,
    String currency,
    String? currentUsername,
  ) {
    final buffer = StringBuffer()
      ..writeln('🧾 *SplitVision · ${session.title}*')
      ..writeln(
        session.merchant.isNotEmpty
            ? '📍 ${session.merchant}'
            : '📅 ${formatDate(session.createdAt, 'd MMM yyyy')}',
      )
      ..writeln('────────────────────');

    final debtResult = HamiltonSplitter.simplifyGroupDebts(session);
    for (final p in session.participants) {
      final share = shares[p.id];
      final amount = formatMoney(share?.total ?? 0, currency);
      final netCents = debtResult.netBalanceCentsByParticipant[p.id] ?? 0;
      final isCreditorOrSettled = session.items.isNotEmpty && netCents >= 0;
      final status = isCreditorOrSettled
          ? (netCents > 0 ? '✅ Pagó la cuenta' : '✅ Al día')
          : (p.isPaid ? '✅ Pagado (${p.paymentMethod})' : '⏳ Pendiente');
      buffer.writeln(
        '• *${p.displayName(currentUsername)}*: $amount — $status',
      );
    }

    buffer
      ..writeln('────────────────────')
      ..writeln('*Total: ${formatMoney(session.total, currency)}*');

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
        title: const Text('Cerrar cuenta'),
        content: const Text(
          'Al cerrar la cuenta los ítems y montos quedarán bloqueados para evitar cambios accidentales.\n\n'
          '¿Deseas continuar?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Cerrar cuenta'),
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
          content: Text('Cuenta cerrada correctamente.'),
        ),
      );
    }
  }

  Future<void> _showAddParticipantDialog(
    BuildContext context,
    String sessionId,
  ) async {
    final provider = context.read<SplitVisionProvider>();
    final controller = TextEditingController();
    var inviteOnline = provider.isAuthenticated && provider.hasServerConfigured;
    var sending = false;
    var searching = false;
    List<UserSearchHit> hits = const [];
    Timer? debounce;

    Future<void> sendInvite(
      BuildContext dialogCtx,
      BuildContext ctx,
      void Function(void Function()) setDialogState,
      String query,
      String displayLabel,
    ) async {
      setDialogState(() => sending = true);
      final err = await provider.inviteFriendToGroup(
        eventId: sessionId,
        query: query,
      );
      if (!ctx.mounted) return;
      setDialogState(() => sending = false);
      Navigator.of(dialogCtx).pop();
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            err ??
                'Invitación enviada a $displayLabel. Aparecerá cuando acepte.',
          ),
        ),
      );
    }

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Añadir participante'),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (provider.isAuthenticated &&
                      provider.hasServerConfigured) ...[
                    SegmentedButton<bool>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: true,
                          label: Text('Buscar'),
                          icon: AppIcon('userSearch', size: 16),
                        ),
                        ButtonSegment(
                          value: false,
                          label: Text('Solo local'),
                          icon: AppIcon('user', size: 16),
                        ),
                      ],
                      selected: {inviteOnline},
                      onSelectionChanged: sending
                          ? null
                          : (s) => setDialogState(() {
                                inviteOnline = s.first;
                                hits = const [];
                              }),
                    ),
                    const SizedBox(height: 12),
                  ],
                  TextField(
                    controller: controller,
                    autofocus: true,
                    enabled: !sending,
                    textCapitalization: inviteOnline
                        ? TextCapitalization.none
                        : TextCapitalization.words,
                    onChanged: (value) {
                      if (!inviteOnline) return;
                      debounce?.cancel();
                      final q = value.trim();
                      if (q.length < 2) {
                        setDialogState(() {
                          hits = const [];
                          searching = false;
                        });
                        return;
                      }
                      setDialogState(() => searching = true);
                      debounce = Timer(const Duration(milliseconds: 280), () async {
                        final results = await provider.searchUsers(q);
                        if (!ctx.mounted) return;
                        setDialogState(() {
                          hits = results;
                          searching = false;
                        });
                      });
                    },
                    decoration: InputDecoration(
                      labelText: inviteOnline
                          ? 'Nombre, teléfono o DNI'
                          : 'Nombre del participante',
                      hintText: inviteOnline
                          ? 'Ej. Angel, 979234369 o DNI'
                          : 'Ej. Camila, Diego...',
                      prefixIcon: AppIcon(
                        inviteOnline ? 'search' : 'user',
                        size: 20,
                      ),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  if (searching || sending) ...[
                    const SizedBox(height: 10),
                    const LinearProgressIndicator(),
                  ],
                  if (inviteOnline && hits.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    for (final hit in hits)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: CircleAvatar(
                          radius: 16,
                          child: Text(
                            hit.displayName.isNotEmpty
                                ? hit.displayName[0].toUpperCase()
                                : '?',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                        title: Text(
                          hit.displayName,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          [
                            '@${hit.username}',
                            if (hit.phoneHint != null) 'Tel: ${hit.phoneHint}',
                          ].join(' · '),
                        ),
                        trailing: FilledButton.tonal(
                          onPressed: sending
                              ? null
                              : () => sendInvite(
                                    dialogCtx,
                                    ctx,
                                    setDialogState,
                                    hit.username,
                                    hit.displayName,
                                  ),
                          style: FilledButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                          child: const Text('Invitar'),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: sending ? null : () => Navigator.of(dialogCtx).pop(),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: sending
                  ? null
                  : () async {
                      final value = controller.text.trim();
                      if (value.isEmpty) return;

                      if (inviteOnline) {
                        await sendInvite(
                          dialogCtx,
                          ctx,
                          setDialogState,
                          value,
                          '"$value"',
                        );
                      } else {
                        await provider.addParticipant(
                          sessionId: sessionId,
                          name: value,
                        );
                        if (!dialogCtx.mounted) return;
                        Navigator.of(dialogCtx).pop();
                      }
                    },
              child: Text(inviteOnline ? 'Invitar' : 'Añadir'),
            ),
          ],
        ),
      ),
    );
    debounce?.cancel();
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
        title: const Text('Añadir ítem o gasto'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Descripción',
                hintText: 'Ej. Entradas, Compras, Transporte...',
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
    String currency, {
    SplitParticipant? collector,
  }) {
    final currentUsername =
        context.read<SplitVisionProvider>().currentUsername;
    return showSmartPaymentSheet(
      context: context,
      session: session,
      participant: participant,
      participantLabel: participant.displayName(currentUsername),
      shareAmount: shareAmount,
      currency: currency,
      collector: collector,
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
  });

  final SplitSession session;
  final String currency;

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
                        : 'Cuenta compartida · ${formatDate(session.createdAt, 'd MMM')}',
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
                    session.isConfirmed ? 'Cerrada' : 'Abierta',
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
            Text(
              'Total: ${formatMoney(session.total, currency)}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _ParticipantsBar extends StatelessWidget {
  const _ParticipantsBar({
    required this.session,
    required this.currentUsername,
    this.onAddFriend,
  });

  final SplitSession session;
  final String? currentUsername;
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
                    p.cleanName.isEmpty
                        ? '?'
                        : p.cleanName.substring(0, 1).toUpperCase(),
                    style: const TextStyle(
                      fontSize: 11,
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                label: Text(p.displayName(currentUsername)),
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

class _GroupInviteCodeStrip extends StatelessWidget {
  const _GroupInviteCodeStrip({
    required this.code,
    required this.groupName,
  });

  final String code;
  final String groupName;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          AppIcon('key', size: 16, color: scheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: InkWell(
              onTap: () async {
                await Clipboard.setData(ClipboardData(text: code));
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Código $code copiado')),
                );
              },
              child: Row(
                children: [
                  Text(
                    'Código: ',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    code,
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.4,
                      color: scheme.primary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          FilledButton.tonalIcon(
            onPressed: () {
              SharePlus.instance.share(
                ShareParams(
                  text:
                      'Únete a nuestro grupo "$groupName" en MiGasto · SplitVision.\n'
                      'Abre SplitVision → toca "Unirme con código" e ingresa: $code',
                  subject: 'Invitación a $groupName · MiGasto',
                ),
              );
            },
            style: FilledButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            ),
            icon: const AppIcon('share', size: 15),
            label: const Text('Compartir'),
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
    required this.currentUsername,
    required this.onToggleParticipant,
    this.onChangePayer,
    this.onDelete,
  });

  final SplitSession session;
  final SplitItem item;
  final String currency;
  final String? currentUsername;
  final ValueChanged<String> onToggleParticipant;
  final ValueChanged<String>? onChangePayer;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final assignedCount = item.assignedParticipantIds.length;
    final perPerson =
        assignedCount > 0 ? item.totalPrice / assignedCount : item.totalPrice;
    final defaultPayer = session.participants.firstWhere(
      (p) => p.isHost,
      orElse: () => session.participants.first,
    );
    final currentPayer = session.participants.firstWhere(
      (p) => p.id == item.paidByParticipantId,
      orElse: () => defaultPayer,
    );
    final scheme = Theme.of(context).colorScheme;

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
            if (session.participants.length > 1) ...[
              const SizedBox(height: 6),
              PopupMenuButton<String>(
                enabled: onChangePayer != null,
                onSelected: (id) => onChangePayer?.call(id),
                itemBuilder: (_) => session.participants
                    .map(
                      (p) => PopupMenuItem<String>(
                        value: p.id,
                        child: Row(
                          children: [
                            AppIcon(
                              p.id == currentPayer.id
                                  ? 'checkCircle'
                                  : 'record',
                              size: 16,
                              color: scheme.primary,
                            ),
                            const SizedBox(width: 8),
                            Text(p.displayName(currentUsername)),
                          ],
                        ),
                      ),
                    )
                    .toList(),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.secondaryContainer.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppIcon(
                        'moneyBill',
                        size: 14,
                        color: scheme.onSecondaryContainer,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Pagó: ${currentPayer.displayName(currentUsername)}',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: scheme.onSecondaryContainer,
                            ),
                      ),
                      if (onChangePayer != null) ...[
                        const SizedBox(width: 2),
                        AppIcon(
                          'arrowDown',
                          size: 16,
                          color: scheme.onSecondaryContainer,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: session.participants.map((p) {
                final isAssigned = item.assignedParticipantIds.contains(p.id);
                return FilterChip(
                  selected: isAssigned,
                  label: Text(p.displayName(currentUsername)),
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

class _SimplifiedDebtsCard extends StatelessWidget {
  const _SimplifiedDebtsCard({
    required this.session,
    required this.result,
    required this.currency,
    required this.currentUsername,
    required this.onPayTransfer,
  });

  final SplitSession session;
  final DebtSimplificationResult result;
  final String currency;
  final String? currentUsername;
  final void Function(SplitParticipant from, SplitParticipant to, double amount)
      onPayTransfer;

  SplitParticipant? _findParticipant(String id) {
    for (final p in session.participants) {
      if (p.id == id) return p;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.primaryContainer.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: scheme.primary.withValues(alpha: 0.25),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AppIcon('chartLine', size: 20, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Simplificación de deudas',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              if (result.savedTransfers > 0)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.green.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '-${result.savedTransfers} ${result.savedTransfers == 1 ? 'pago' : 'pagos'}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: Colors.green.shade800,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          if (result.transfers.isEmpty)
            Text(
              'Todos los saldos del grupo están equilibrados en ${formatMoney(0, currency)}.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            )
          else ...[
            Text(
              'Mínimo de transferencias para dejar al grupo en cero (${result.transfers.length}):',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            for (final transfer in result.transfers)
              Builder(
                builder: (_) {
                  final from = _findParticipant(transfer.fromParticipantId);
                  final to = _findParticipant(transfer.toParticipantId);
                  if (from == null || to == null) {
                    return const SizedBox.shrink();
                  }
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.surface,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 6,
                            runSpacing: 2,
                            children: [
                              Text(
                                from.displayName(currentUsername),
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              AppIcon(
                                'arrowRight',
                                size: 15,
                                color: scheme.primary,
                              ),
                              Text(
                                to.displayName(currentUsername),
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          formatMoney(transfer.amount, currency),
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: scheme.primary,
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.tonal(
                          onPressed: () =>
                              onPayTransfer(from, to, transfer.amount),
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            visualDensity: VisualDensity.compact,
                          ),
                          child: Text(
                            from.isPaid
                                ? 'Ver'
                                : from.isCurrentUser(currentUsername)
                                    ? 'Pagar'
                                    : to.isCurrentUser(currentUsername)
                                        ? 'Cobrar'
                                        : 'Registrar',
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
          ],
        ],
      ),
    );
  }
}

class _ParticipantShareCard extends StatelessWidget {
  const _ParticipantShareCard({
    required this.session,
    required this.participant,
    required this.currentUsername,
    required this.netCents,
    required this.share,
    required this.currency,
    required this.onRegisterPayment,
    required this.onRecordInMiGasto,
  });

  final SplitSession session;
  final SplitParticipant participant;
  final String? currentUsername;
  final int netCents;
  final ParticipantShare share;
  final String currency;
  final VoidCallback onRegisterPayment;
  final VoidCallback onRecordInMiGasto;

  @override
  Widget build(BuildContext context) {
    final rule = SplitPaymentRule.of(participant.paymentMethod);
    final isCreditorOrSettled = session.items.isNotEmpty && netCents >= 0;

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
                    participant.cleanName.isEmpty
                        ? '?'
                        : participant.cleanName.substring(0, 1).toUpperCase(),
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
                        participant.displayName(currentUsername),
                        style:
                            Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                      ),
                      Text(
                        'Consumo: ${formatMoney(share.subtotal, currency)}',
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
                        color: (isCreditorOrSettled || participant.isPaid)
                            ? Colors.green.withValues(alpha: 0.15)
                            : Colors.orange.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        isCreditorOrSettled
                            ? (netCents > 0 ? 'Pagó la cuenta' : 'Al día')
                            : (participant.isPaid
                                ? 'Pagado (${rule.label})'
                                : 'Pendiente'),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: (isCreditorOrSettled || participant.isPaid)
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
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (participant.isHost)
                    TextButton.icon(
                      onPressed: participant.recordedInMiGasto
                          ? null
                          : onRecordInMiGasto,
                      icon: const AppIcon('wallet', size: 18),
                      label: Text(
                        participant.recordedInMiGasto
                            ? 'Guardado en MiGasto'
                            : 'Guardar en MiGasto',
                      ),
                    ),
                  if (!isCreditorOrSettled)
                    FilledButton.tonalIcon(
                      onPressed: onRegisterPayment,
                      icon: AppIcon(rule.icon, size: 18),
                      label: Text(
                        participant.isPaid
                            ? 'Editar pago'
                            : participant.isCurrentUser(currentUsername)
                                ? 'Pagar mi parte'
                                : 'Registrar cobro',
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
