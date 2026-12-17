import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../models/receipt.dart';
import '../models/transaction.dart';
import '../providers/accounts_provider.dart';
import '../providers/budgets_provider.dart';
import '../providers/categories_provider.dart';
import '../providers/receipts_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/transactions_provider.dart';
import '../services/budget_alerts.dart';
import '../services/receipt_image_store.dart';
import '../utils/calculations.dart';
import '../utils/formatters.dart';
import '../utils/receipt_categories.dart';
import '../widgets/app_icon.dart';
import 'receipt_review_screen.dart';
import 'scan_receipt_screen.dart';

class AddTransactionScreen extends StatefulWidget {
  const AddTransactionScreen({super.key, this.existing, this.receipt});

  final AppTransaction? existing;
  final ParsedReceipt? receipt;

  @override
  State<AddTransactionScreen> createState() => _AddTransactionScreenState();
}

class _AddTransactionScreenState extends State<AddTransactionScreen> {
  final _amountController = TextEditingController();
  final _noteController = TextEditingController();

  String _type = 'expense';
  String? _categoryId;
  String? _accountId;
  String? _toAccountId;
  late DateTime _date;
  ParsedReceipt? _receiptDraft;
  bool _removeReceipt = false;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    if (existing != null) {
      _type = existing.type;
      _amountController.text = existing.amount == existing.amount.roundToDouble()
          ? existing.amount.toInt().toString()
          : existing.amount.toString();
      _noteController.text = existing.note;
      _categoryId = existing.categoryId;
      _accountId = existing.accountId;
      _toAccountId = existing.toAccountId;
      _date = existing.date;
    } else {
      _date = DateTime.now();
      final receipt = widget.receipt;
      if (receipt != null) {
        _prefillFromReceipt(
          receipt,
          suggested: suggestCategoryId(
            '${receipt.merchant} '
            '${receipt.items.map((item) => item.description).join(' ')}',
          ),
          categories: context.read<CategoriesProvider>(),
        );
      }
    }
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final symbol = kCurrencySymbols[settings.currency] ?? settings.currency;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const AppIcon('arrowLeft'),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(_isEditing ? 'Editar movimiento' : 'Nuevo movimiento'),
        actions: [
          if (_isEditing)
            IconButton(
              icon: const AppIcon('trash'),
              onPressed: _confirmDelete,
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(
                value: 'expense',
                label: Text('Gasto'),
                icon: AppIcon('arrowDown'),
              ),
              ButtonSegment(
                value: 'income',
                label: Text('Ingreso'),
                icon: AppIcon('arrowUp'),
              ),
              ButtonSegment(
                value: 'transfer',
                label: Text('Transf.'),
                icon: AppIcon('arrowSwapHorizontal'),
              ),
            ],
            selected: {_type},
            onSelectionChanged: (selection) => setState(() {
              _type = selection.first;
              _categoryId = null;
              if (_type != 'expense') {
                _receiptDraft = null;
                _removeReceipt = false;
              }
            }),
          ),
          _buildReceiptSection(settings.currency),
          const SizedBox(height: 16),
          TextField(
            controller: _amountController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'^\d*[.,]?\d{0,2}')),
            ],
            style: Theme.of(context)
                .textTheme
                .headlineMedium
                ?.copyWith(fontWeight: FontWeight.bold),
            decoration: InputDecoration(
              labelText: 'Monto',
              prefixText: '$symbol ',
            ),
          ),
          const SizedBox(height: 16),
          if (_type != 'transfer') ...[
            Text('Categoría', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Consumer<CategoriesProvider>(
              builder: (context, categories, _) {
                final options = categories.byType(_type);
                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final category in options)
                      ChoiceChip(
                        showCheckmark: false,
                        avatar: AppIcon(
                          category.icon,
                          size: 18,
                          color: Color(category.color),
                        ),
                        label: Text(category.name),
                        selected: _categoryId == category.id,
                        onSelected: (_) =>
                            setState(() => _categoryId = category.id),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 16),
          ],
          Consumer<AccountsProvider>(
            builder: (context, accounts, _) {
              return Column(
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: _accountId,
                    decoration: InputDecoration(
                      labelText:
                          _type == 'transfer' ? 'Cuenta origen' : 'Cuenta',
                      border: const OutlineInputBorder(),
                    ),
                    items: [
                      for (final account in accounts.accounts)
                        DropdownMenuItem(
                          value: account.id,
                          child: Text(account.name),
                        ),
                    ],
                    onChanged: (value) => setState(() => _accountId = value),
                  ),
                  if (_type == 'transfer') ...[
                    const SizedBox(height: 16),
                    DropdownButtonFormField<String>(
                      initialValue: _toAccountId,
                      decoration: const InputDecoration(
                        labelText: 'Cuenta destino',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        for (final account in accounts.accounts)
                          DropdownMenuItem(
                            value: account.id,
                            child: Text(account.name),
                          ),
                      ],
                      onChanged: (value) =>
                          setState(() => _toAccountId = value),
                    ),
                  ],
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const AppIcon('calendar'),
            title: Text(capitalize(formatDate(_date, "d 'de' MMMM 'de' y"))),
            trailing: const AppIcon('caretRight', size: 20),
            onTap: _pickDate,
          ),
          TextField(
            controller: _noteController,
            maxLength: 80,
            decoration: const InputDecoration(
              labelText: 'Nota (opcional)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _save,
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
  }

  Widget _buildReceiptSection(String currency) {
    if (_type != 'expense') return const SizedBox.shrink();
    final draft = _receiptDraft;
    if (draft == null) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: OutlinedButton.icon(
          onPressed: _scanReceipt,
          icon: const AppIcon('scan', size: 20),
          label: const Text('Escanear recibo'),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
          child: Row(
            children: [
              const AppIcon('receiptText', size: 28),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      draft.merchant,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      '${formatMoney(draft.total, currency)} · '
                      '${draft.items.length} ítems',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const AppIcon('edit', size: 18),
                tooltip: 'Editar recibo',
                onPressed: _editReceiptDraft,
              ),
              IconButton(
                icon: const AppIcon('closeCircle', size: 18),
                tooltip: 'Quitar recibo',
                onPressed: _clearReceipt,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _scanReceipt() async {
    final parsed = await Navigator.of(context).push<ParsedReceipt>(
      MaterialPageRoute(builder: (_) => const ScanReceiptScreen()),
    );
    if (parsed == null || !mounted) return;
    _applyReceipt(parsed);
  }

  Future<void> _editReceiptDraft() async {
    final draft = _receiptDraft;
    if (draft == null) return;
    final edited = await Navigator.of(context).push<ParsedReceipt>(
      MaterialPageRoute(builder: (_) => ReceiptReviewScreen(parsed: draft)),
    );
    if (edited == null || !mounted) return;
    _applyReceipt(edited);
  }

  void _applyReceipt(ParsedReceipt parsed) {
    final previousMerchant = _receiptDraft?.merchant;
    final categories = context.read<CategoriesProvider>();
    final suggested = suggestCategoryId(
      '${parsed.merchant} '
      '${parsed.items.map((item) => item.description).join(' ')}',
    );
    setState(() {
      _prefillFromReceipt(
        parsed,
        previousMerchant: previousMerchant,
        suggested: suggested,
        categories: categories,
      );
    });
  }

  void _prefillFromReceipt(
    ParsedReceipt parsed, {
    String? previousMerchant,
    String? suggested,
    CategoriesProvider? categories,
  }) {
    _receiptDraft = parsed;
    _removeReceipt = false;
    _type = 'expense';
    _amountController.text = parsed.total == parsed.total.roundToDouble()
        ? parsed.total.toInt().toString()
        : parsed.total.toStringAsFixed(2);
    _date = parsed.date;
    final note = _noteController.text.trim();
    if (note.isEmpty || note == previousMerchant) {
      _noteController.text = parsed.merchant;
    }
    if (suggested != null && categories?.byId(suggested) != null) {
      _categoryId = suggested;
    }
  }

  void _clearReceipt() {
    setState(() {
      _receiptDraft = null;
      _removeReceipt = true;
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null) return;
    setState(() {
      _date =
          DateTime(picked.year, picked.month, picked.day, _date.hour, _date.minute);
    });
  }

  Future<void> _save() async {
    final amount =
        double.tryParse(_amountController.text.trim().replaceAll(',', '.'));
    if (amount == null || amount <= 0) {
      _showMessage('Ingresa un monto válido');
      return;
    }
    if (_type != 'transfer' && _categoryId == null) {
      _showMessage('Elige una categoría');
      return;
    }
    if (_accountId == null) {
      _showMessage('Elige una cuenta');
      return;
    }
    if (_type == 'transfer') {
      if (_toAccountId == null) {
        _showMessage('Elige la cuenta destino');
        return;
      }
      if (_toAccountId == _accountId) {
        _showMessage('Las cuentas deben ser distintas');
        return;
      }
    }

    final transactions = context.read<TransactionsProvider>();
    final accounts = context.read<AccountsProvider>();
    final settingsProvider = context.read<SettingsProvider>();
    final currency = settingsProvider.currency;
    final budgets = context.read<BudgetsProvider>();
    final categories = context.read<CategoriesProvider>();
    final receipts = context.read<ReceiptsProvider>();
    final before = transactions.all;
    final existing = widget.existing;

    // Un movimiento puede dejar la cuenta en negativo (ej. gastaste antes de
    // registrar tu ingreso), pero solo con confirmación explícita.
    if (_type != 'income') {
      double projected = accounts.balanceOf(_accountId!);
      if (existing != null && existing.accountId == _accountId) {
        projected += existing.isIncome ? -existing.amount : existing.amount;
      }
      projected -= amount;
      if (projected < 0) {
        final proceed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Saldo en negativo'),
            content: Text('Con este movimiento la cuenta quedará en '
                '${formatMoney(projected, currency)}. ¿Continuar?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('Continuar'),
              ),
            ],
          ),
        );
        if (proceed != true || !mounted) return;
      }
    }

    final transaction = AppTransaction(
      id: existing?.id ?? const Uuid().v4(),
      type: _type,
      amount: amount,
      accountId: _accountId!,
      categoryId: _type == 'transfer' ? 'cat_transferencia' : _categoryId!,
      date: _date,
      note: _noteController.text.trim(),
      createdAt: existing?.createdAt ?? DateTime.now(),
      toAccountId: _type == 'transfer' ? _toAccountId : null,
    );
    if (existing == null) {
      await transactions.add(transaction);
    } else {
      await transactions.update(transaction);
    }
    await accounts.load();

    if (_type == 'expense') {
      final draft = _receiptDraft;
      final existingReceipt = receipts.forTransaction(transaction.id);
      if (draft != null) {
        final receipt = Receipt(
          id: existingReceipt?.id ?? const Uuid().v4(),
          transactionId: transaction.id,
          merchant: draft.merchant,
          ruc: draft.ruc,
          date: draft.date,
          subtotal: draft.subtotal,
          igv: draft.igv,
          total: draft.total,
          items: draft.items,
          rawText: draft.rawText,
          imagePath: draft.imagePath ?? existingReceipt?.imagePath,
          createdAt: existingReceipt?.createdAt ?? DateTime.now(),
        );
        if (existingReceipt == null) {
          await receipts.add(receipt);
        } else {
          await receipts.update(receipt);
        }
      } else if (_removeReceipt && existingReceipt != null) {
        final imagePath = existingReceipt.imagePath;
        await receipts.remove(existingReceipt.id);
        if (imagePath != null) {
          await ReceiptImageStore.delete(imagePath);
        }
      }
    }

    // Aviso si este gasto fue el que cruzó el 80% o el 100% del presupuesto.
    if (_type == 'expense') {
      final alerts = budgetCrossingAlerts(
        budgets: budgets.budgets,
        before: before,
        after: transactions.all,
        categoryId: _categoryId!,
        now: DateTime.now(),
        payDay: settingsProvider.payDay,
      );
      if (alerts.isNotEmpty && mounted) {
        await showBudgetAlerts(
          context,
          alerts: alerts,
          categoryName: (id) => categories.byId(id)?.name ?? '',
        );
      }
    }

    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _confirmDelete() async {
    final transactions = context.read<TransactionsProvider>();
    final accounts = context.read<AccountsProvider>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Eliminar movimiento'),
        content: const Text('¿Seguro que quieres eliminar este movimiento?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    await transactions.remove(widget.existing!.id);
    await accounts.load();
    if (mounted) Navigator.of(context).pop();
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}
